#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Middleware de telemetria en tiempo real - Laboratorio 6 (ETN-1000)
Planta de nivel UMSA:  PLC MicroLogix 1100 (EtherNet/IP) -> JSON -> PostgreSQL (plantanivel)

Que hace en cada ciclo:
  1. Lee las direcciones del PLC en UNA sola peticion (SOLO LECTURA, nunca escribe).
  2. Convierte a unidades de ingenieria y arma un paquete JSON.
  3. Inserta cada lectura con una sentencia parametrizada (un commit por fila).
     Si el trigger BEFORE INSERT del Lab 5 descarta la fila (INSERT 0 0) lo registra
     como BLOQUEADA_POR_TRIGGER y continua.
  4. Mide la latencia de lectura del PLC y de escritura en la base de datos.

Uso:
  py middleware_telemetria_lab6.py --diagnostico                 (lee direcciones, no toca la BD)
  py middleware_telemetria_lab6.py --modo SIMULADO --ciclos 30 --falla-cada 10
  py middleware_telemetria_lab6.py --modo PLC --periodo 1.0
  (Ctrl+C para detener; al final imprime el resumen y escribe resumen_corrida.json)

Contrasena de PostgreSQL: variable de entorno PGPASSWORD (no escribirla en el codigo):
  PowerShell:  $env:PGPASSWORD = "mi_clave"

Dependencias:  py -m pip install pycomm3 psycopg2-binary tzdata
"""

import argparse
import json
import math
import os
import random
import statistics
import sys
import time
from datetime import datetime, timedelta, timezone

import psycopg2

try:
    from zoneinfo import ZoneInfo
    TZ_LOCAL = ZoneInfo("America/La_Paz")
except Exception:                       # Windows sin 'tzdata': Bolivia es UTC-4 fijo (sin horario de verano)
    TZ_LOCAL = timezone(timedelta(hours=-4), "America/La_Paz")

# =========================================================================
# 1. CONFIGURACION
# =========================================================================
PLC_IP = "192.168.1.30"          # Channel 1 Ethernet del MicroLogix 1100 (reporte RSLogix)
PERIODO_S = 1.0                  # periodo de muestreo / insercion [s]
MAX_FALLOS_PLC = 5               # lecturas fallidas consecutivas antes de detenerse
USAR_HORA_LOCAL = True           # True: America/La_Paz (-04) | False: UTC
ESTADO_CADA = 10                 # cada cuantos ciclos consultar planta.estado_planta
DIR_NIVEL = "I:0.6"              # direccion verificada en prueba. El Ladder la llama I:1.0 (LT).
                                 # Confirmar con --diagnostico y cambiar con --dir-nivel I:1.0

DB_CONFIG = {
    "host": os.environ.get("PGHOST", "localhost"),
    "port": int(os.environ.get("PGPORT", "5432")),
    "dbname": os.environ.get("PGDATABASE", "plantanivel"),
    "user": os.environ.get("PGUSER", "postgres"),
    "password": os.environ.get("PGPASSWORD", "CAMBIAR_PASSWORD"),
}

# Calibracion del ultrasonico (Lab 4): h[cm] = (I[mA] - 3.415) / 0.3788
# Modulo 1762-IF2OF2 en 4-20 mA: 3277..16384 cuentas.
CAL_PENDIENTE = 0.3788
CAL_OFFSET = 3.415
ADC_MIN, ADC_MAX = 3277.0, 16384.0

# id_disp de dispositivos_campo. CONFIRMAR con:  SELECT id_disp, tag_isa FROM dispositivos_campo;
ID_LT101 = 1
ID_SC101 = 2

DIAG_DIRECCIONES = ["I:0.6", "I:1.0", "I:1.1", "N7:0", "N7:1", "N7:2",
                    "N7:3", "N7:4", "N7:5", "O:1.0"]


# =========================================================================
# 2. CONVERSIONES A UNIDADES DE INGENIERIA
# =========================================================================
def cuentas_a_nivel_cm(cuentas):
    """Cuentas del 1762-IF2OF2 -> corriente [mA] -> nivel [cm] (calibracion Lab 4)."""
    i_ma = 4.0 + 16.0 * (float(cuentas) - ADC_MIN) / (ADC_MAX - ADC_MIN)
    return (i_ma - CAL_OFFSET) / CAL_PENDIENTE


def mm_a_cm(valor_mm):
    return float(valor_mm) / 10.0


def identidad(valor):
    return float(valor)


# =========================================================================
# 3. VARIABLES A CAPTURAR
#    insertar=False -> se lee y queda en el JSON (verificacion cruzada) pero no va a la BD
# =========================================================================
def definir_variables(dir_nivel):
    return [
        dict(nombre="nivel_cm", tag="LT-101", direccion=dir_nivel, conv=cuentas_a_nivel_cm,
             unidad="cm", tipo_valor="PV", id_disp=ID_LT101, insertar=True,
             sim=lambda t: 17.5 + 2.0 * math.sin(t / 20.0) + random.gauss(0, 0.05)),
        dict(nombre="altura_plc_cm", tag="LT-101", direccion="N7:0", conv=mm_a_cm,
             unidad="cm", tipo_valor="PV", id_disp=ID_LT101, insertar=False,
             sim=lambda t: 17.5),
        dict(nombre="consigna_cm", tag="LT-101", direccion="N7:2", conv=cuentas_a_nivel_cm,
             unidad="cm", tipo_valor="SP", id_disp=ID_LT101, insertar=True,
             sim=lambda t: 14.5),
        dict(nombre="frecuencia_cmd_Hz", tag="SC-101", direccion="N7:5", conv=identidad,
             unidad="Hz", tipo_valor="MV", id_disp=ID_SC101, insertar=True,
             sim=lambda t: 26.0),
    ]


SQL_INSERT = """
INSERT INTO historico_telemetria (time_stamp, valor, tipo_valor, dispositivos_campo_id_disp)
VALUES (%s, %s, %s, %s)
"""


# =========================================================================
# 4. CONEXIONES
# =========================================================================
def ahora():
    return datetime.now(TZ_LOCAL) if USAR_HORA_LOCAL else datetime.now(timezone.utc)


def conectar_db():
    conn = psycopg2.connect(**DB_CONFIG)
    conn.autocommit = True      # un commit por fila: un rechazo no afecta a las demas
    return conn


def abrir_plc():
    from pycomm3 import SLCDriver
    plc = SLCDriver(PLC_IP)
    plc.open()
    return plc


def validar_dispositivos(cur, variables):
    """Comprueba que cada id_disp exista y (si se puede) que su etiqueta coincida."""
    ids = sorted({v["id_disp"] for v in variables if v["insertar"]})
    try:
        cur.execute("SELECT id_disp, tag_isa FROM dispositivos_campo WHERE id_disp = ANY(%s)", (ids,))
        filas = {r[0]: (r[1] or "").strip().upper() for r in cur.fetchall()}
        con_tag = True
    except psycopg2.Error:
        cur.execute("SELECT id_disp FROM dispositivos_campo WHERE id_disp = ANY(%s)", (ids,))
        filas = {r[0]: None for r in cur.fetchall()}
        con_tag = False
    ok = True
    for v in variables:
        if not v["insertar"]:
            continue
        if v["id_disp"] not in filas:
            print("[CONFIG] id_disp=%s (%s) NO existe en dispositivos_campo" % (v["id_disp"], v["tag"]))
            ok = False
        elif con_tag and filas[v["id_disp"]] != v["tag"].upper():
            print("[CONFIG] id_disp=%s es '%s' en la BD pero el script espera '%s'"
                  % (v["id_disp"], filas[v["id_disp"]], v["tag"]))
            ok = False
    if not con_tag:
        print("[CONFIG] aviso: no se pudo leer tag_isa; solo se verifico que los id_disp existan.")
    return ok


def estado_planta(cur):
    try:
        cur.execute("SELECT estado_planta FROM planta LIMIT 1")
        fila = cur.fetchone()
        return None if fila is None else bool(fila[0])
    except psycopg2.Error:
        return None


# =========================================================================
# 5. LECTURA DEL PLC
# =========================================================================
def leer_plc(plc, variables):
    """Una sola peticion para todas las direcciones. Devuelve la lista de valores crudos."""
    res = plc.read(*[v["direccion"] for v in variables])
    if not isinstance(res, (list, tuple)):
        res = [res]
    crudos = []
    for v, r in zip(variables, res):
        if r is None or r.error or r.value is None:
            raise IOError("lectura fallida en %s: %s" % (v["direccion"], getattr(r, "error", "sin valor")))
        crudos.append(r.value)
    return crudos


def diagnostico():
    """Lectura puntual (solo lectura) de las direcciones candidatas. No toca la BD."""
    plc = abrir_plc()
    print("[PLC] conectado a %s. Leyendo direcciones candidatas...\n" % PLC_IP)
    valores = {}
    for d in DIAG_DIRECCIONES:
        r = plc.read(d)
        valores[d] = None if (r is None or r.error) else r.value
        print("  %-6s -> valor=%-8s error=%s" % (d, valores[d], getattr(r, "error", None)))
    a, b = valores.get("I:0.6"), valores.get("I:1.0")
    if a is not None and b is not None:
        print("\n  I:0.6 = %s | I:1.0 = %s | diferencia = %s cuentas" % (a, b, abs(a - b)))
        print("  (si la diferencia es de pocas cuentas, ambas direcciones apuntan a la misma entrada)")
        print("  nivel con I:1.0 -> %.2f cm" % cuentas_a_nivel_cm(b))
    if valores.get("I:1.0") is not None and valores.get("N7:0") is not None:
        print("  N7:0 (escalado por el PLC) = %s mm | middleware = %.1f mm"
              % (valores["N7:0"], cuentas_a_nivel_cm(valores["I:1.0"]) * 10))
    plc.close()


# =========================================================================
# 6. BUCLE PRINCIPAL
# =========================================================================
def percentil(datos, p):
    if not datos:
        return 0.0
    s = sorted(datos)
    return s[min(len(s) - 1, int(round(p * (len(s) - 1))))]


def resumen_lat(nombre, datos):
    if not datos:
        return {}
    return {nombre + "_media_ms": round(statistics.mean(datos), 3),
            nombre + "_p95_ms": round(percentil(datos, 0.95), 3),
            nombre + "_max_ms": round(max(datos), 3)}


def main():
    global PERIODO_S
    ap = argparse.ArgumentParser(description="Middleware PLC -> JSON -> PostgreSQL (Lab 6)")
    ap.add_argument("--modo", choices=["PLC", "SIMULADO"], default="PLC")
    ap.add_argument("--periodo", type=float, default=PERIODO_S)
    ap.add_argument("--ciclos", type=int, default=0, help="0 = hasta Ctrl+C")
    ap.add_argument("--falla-cada", type=int, default=0, help="SIMULADO: nivel de 40 cm cada N ciclos")
    ap.add_argument("--dir-nivel", default=DIR_NIVEL)
    ap.add_argument("--diagnostico", action="store_true")
    ap.add_argument("--sin-validar", action="store_true", help="omite la validacion de id_disp")
    ap.add_argument("--log", default="paquetes_json.log")
    args = ap.parse_args()
    PERIODO_S = args.periodo

    if args.diagnostico:
        diagnostico()
        return 0

    variables = definir_variables(args.dir_nivel)
    plc = None
    if args.modo == "PLC":
        plc = abrir_plc()
        print("[PLC] conectado a %s en modo SOLO LECTURA" % PLC_IP)
    else:
        print("[MODO] SIMULADO (sin PLC fisico)")

    conn = conectar_db()
    cur = conn.cursor()
    print("[DB] conectado a %s@%s:%s | periodo %.2f s | Ctrl+C para detener"
          % (DB_CONFIG["dbname"], DB_CONFIG["host"], DB_CONFIG["port"], PERIODO_S))
    if not args.sin_validar and not validar_dispositivos(cur, variables):
        print("[CONFIG] corrija id_disp (SELECT id_disp, tag_isa FROM dispositivos_campo;) y reintente.")
        return 1

    stats = dict(ciclos=0, guardadas=0, bloqueadas_trigger=0, errores_db=0,
                 descartadas_no_numericas=0, fallos_plc=0, ciclos_con_sobrepaso=0)
    lat_plc, lat_db = [], []
    fallos_seguidos = 0
    planta_ok = None
    t0 = time.monotonic()
    inicio = ahora()
    codigo = 0

    try:
        with open(args.log, "a", encoding="utf-8") as log:
            while args.ciclos == 0 or stats["ciclos"] < args.ciclos:
                ini = time.monotonic()
                ts = ahora()
                n = stats["ciclos"] + 1

                # ---- 1) lectura ----
                crudos = [None] * len(variables)
                t_plc = 0.0
                try:
                    if args.modo == "PLC":
                        a = time.perf_counter()
                        crudos = leer_plc(plc, variables)
                        t_plc = (time.perf_counter() - a) * 1000.0
                        lat_plc.append(t_plc)
                    fallos_seguidos = 0
                except Exception as exc:
                    fallos_seguidos += 1
                    stats["fallos_plc"] += 1
                    print("[PLC] error (%d/%d): %s" % (fallos_seguidos, MAX_FALLOS_PLC, exc))
                    if fallos_seguidos >= MAX_FALLOS_PLC:
                        print("[PLC] demasiados fallos consecutivos: se detiene el middleware.")
                        codigo = 2
                        break
                    try:                                    # intento de reconexion
                        plc.close()
                        plc = abrir_plc()
                        print("[PLC] reconectado")
                    except Exception as e2:
                        print("[PLC] reconexion fallida: %s" % e2)
                    time.sleep(max(0.0, PERIODO_S - (time.monotonic() - ini)))
                    continue

                if ESTADO_CADA and (n == 1 or n % ESTADO_CADA == 0):
                    planta_ok = estado_planta(cur)
                    if planta_ok is False:
                        print("[PLANTA] estado_planta = FALSE (detenida logicamente por el trigger)."
                              " Rearmar: CALL rearmar_planta(...)")

                paquete = {
                    "id_paquete": n,
                    "timestamp": ts.isoformat(),
                    "zona_horaria": str(TZ_LOCAL if USAR_HORA_LOCAL else timezone.utc),
                    "modo": args.modo,
                    "plc_ip": PLC_IP if args.modo == "PLC" else None,
                    "periodo_s": PERIODO_S,
                    "latencia_plc_ms": round(t_plc, 3),
                    "estado_planta": planta_ok,
                    "lecturas": [],
                }

                # ---- 2) conversion + insercion parametrizada ----
                for v, crudo in zip(variables, crudos):
                    if args.modo == "SIMULADO":
                        valor = v["sim"](ini - t0)
                        if args.falla_cada and n % args.falla_cada == 0 and v["nombre"] == "nivel_cm":
                            valor = 40.0
                        crudo = None
                    else:
                        valor = v["conv"](crudo)
                    lec = {"tag": v["tag"], "variable": v["nombre"], "direccion": v["direccion"],
                           "valor_crudo": crudo, "valor": None, "unidad": v["unidad"],
                           "tipo_valor": v["tipo_valor"], "id_disp": v["id_disp"],
                           "resultado": "PENDIENTE", "latencia_db_ms": None}
                    paquete["lecturas"].append(lec)

                    if not math.isfinite(valor):
                        lec["resultado"] = "DESCARTADA_NO_NUMERICA"
                        stats["descartadas_no_numericas"] += 1
                        continue
                    lec["valor"] = round(valor, 4)
                    if not v["insertar"]:
                        lec["resultado"] = "SOLO_LOG"
                        continue

                    for intento in (1, 2):                  # 2do intento solo tras reconectar
                        try:
                            a = time.perf_counter()
                            cur.execute(SQL_INSERT, (ts, lec["valor"], v["tipo_valor"], v["id_disp"]))
                            lec["latencia_db_ms"] = round((time.perf_counter() - a) * 1000.0, 3)
                            lat_db.append(lec["latencia_db_ms"])
                            if cur.rowcount == 1:
                                lec["resultado"] = "GUARDADA"
                                stats["guardadas"] += 1
                            else:                           # trigger BEFORE devolvio NULL: INSERT 0 0
                                lec["resultado"] = "BLOQUEADA_POR_TRIGGER"
                                stats["bloqueadas_trigger"] += 1
                                print("[DB] BLOQUEADA %s (%s) = %s %s  (INSERT 0 0)"
                                      % (v["tag"], v["direccion"], lec["valor"], v["unidad"]))
                            break
                        except psycopg2.Error as e:
                            if conn.closed and intento == 1:
                                try:
                                    conn = conectar_db()
                                    cur = conn.cursor()
                                    print("[DB] conexion perdida: reconectado, reintentando")
                                    continue
                                except psycopg2.Error:
                                    pass
                            lec["resultado"] = "ERROR_DB"
                            stats["errores_db"] += 1
                            print("[DB] error en %s: %s" % (v["tag"], str(e).strip()))
                            break

                stats["ciclos"] += 1
                log.write(json.dumps(paquete, ensure_ascii=False) + "\n")
                log.flush()
                print("[%s] %s" % (ts.strftime("%H:%M:%S"), " | ".join(
                    "%s=%s%s [%s]" % (l["variable"], l["valor"], l["unidad"], l["resultado"])
                    for l in paquete["lecturas"])))

                # ---- 3) mantener el periodo ----
                resto = PERIODO_S - (time.monotonic() - ini)
                if resto < 0:
                    stats["ciclos_con_sobrepaso"] += 1
                time.sleep(max(0.0, resto))

    except KeyboardInterrupt:
        print("\n[INFO] detenido por el usuario (Ctrl+C)")
    finally:
        resumen = {"inicio": inicio.isoformat(), "fin": ahora().isoformat(), "modo": args.modo,
                   "periodo_s": PERIODO_S, **stats, **resumen_lat("lat_plc", lat_plc),
                   **resumen_lat("lat_db", lat_db)}
        print("[RESUMEN]", json.dumps(resumen, ensure_ascii=False))
        with open("resumen_corrida.json", "w", encoding="utf-8") as f:
            json.dump(resumen, f, ensure_ascii=False, indent=2)
        for obj in (cur, conn):
            try:
                obj.close()
            except Exception:
                pass
        if plc is not None:
            try:
                plc.close()
            except Exception:
                pass
    return codigo


if __name__ == "__main__":
    sys.exit(main())
