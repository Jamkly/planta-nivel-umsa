# -*- coding: utf-8 -*-
"""
mapa_equilibrio.py  -  Curva de equilibrio ALTURA vs FRECUENCIA (planta de nivel)

  1) Verificar la calibracion del sensor ultrasonico con la cinta metrica
     (varios puntos, ajuste lineal crudo -> cm, dice a que crudo corresponde 0 cm).
  2) Mapeo automatico: pone el variador en f1, espera solo a que el nivel se
     estabilice, guarda la altura de equilibrio, pasa a f2 ... hasta 40 Hz.
  3) Analisis: grafica h_eq(f) y busca el tramo de frecuencias donde la curva es
     lineal (ajuste por minimos cuadrados con criterio de R^2 y residuo maximo).

Usa la misma configuracion (config_prueba.json) que prueba_escalon.py; si los
pones en la misma carpeta comparten IP, puerto COM y calibracion. Funciona solo.

Uso:
  python mapa_equilibrio.py            menu
  python mapa_equilibrio.py --sim      prueba el programa sin planta (tiempo acelerado)
  python mapa_equilibrio.py --analizar datos/mapa_XXXX_equilibrios.csv
"""

import argparse
import csv
import math
import queue
import random
import threading
import time
from datetime import datetime
from pathlib import Path

# ===========================================================================
#  Comunicacion con PLC y variador (copiado de prueba_escalon.py para que este
#  programa funcione solo, sin depender de otro archivo)
# ===========================================================================
import json
import os
import sys

try:
    from pycomm3 import CIPDriver, SLCDriver
except ImportError:
    print("Falta pycomm3. Ejecuta:  pip install -r requirements.txt")
    sys.exit(1)

try:
    from pymodbus.client import ModbusSerialClient
except ImportError:
    ModbusSerialClient = None

try:
    from serial.tools import list_ports
except ImportError:
    list_ports = None

CARPETA = Path(__file__).resolve().parent
ARCHIVO_CONFIG = CARPETA / "config_prueba.json"
CARPETA_DATOS = CARPETA / "datos"

# ---------------------------------------------------------------------------
#  Valores por defecto (se guardan en config_prueba.json al configurar)
# ---------------------------------------------------------------------------
POR_DEFECTO = {
    "plc_ip": "",
    # Informe 2022: el ultrasonico entra al canal 1 del modulo 1762-IF2OF2.
    # El modulo esta en el slot 1  ->  I:1.1 (canal 0 = I:1.0). VERIFICAR con
    # la opcion "Explorar" del menu.
    "nivel_dir": "I:1.1",
    # Formato de datos del modulo 1762-IF2OF2:
    #   "pid"          -> 4-20 mA = 3277..16384  (el que usaron en 2022)
    #   "proporcional" -> 0-20 mA = 0..32760
    "formato": "pid",
    # Calibracion nivel <-> corriente (Lab 1):  I[mA] = 0.3928*h[cm] + 3.485
    "cal_mA_por_cm": 0.3928,
    "cal_offset_mA": 3.485,
    # Variador PowerFlex 4M (deben coincidir con C302 y C303)
    "vfd_puerto": "COM2",
    "vfd_baudios": 19200,
    "vfd_nodo": 1,
    # 0 = las direcciones Modbus se usan tal cual dice el manual (8192, 8193, 1, 39...).
    # Si escribiste el arranque en 8192 y funciono, deja 0. Si no, prueba -1.
    "vfd_offset": 0,
    "ts": 0.5,
    # Limites de seguridad
    "nivel_max_cm": 33.0,
    "corriente_max_A": 4.0,
    "frec_max_Hz": 40.0,
}

# Registros Modbus del PowerFlex 4M (manual 22F-UM001C, apendice C)
REG_COMANDO = 8192      # bit0 parar, bit1 arrancar, bit3 borrar fallo
REG_REFERENCIA = 8193   # Hz x 10
REG_ESTADO = 8448
REG_D001 = 1            # d001..d005 : frec. salida, frec. comando, corriente, tension, bus CC
REG_P101 = 101          # P101 volt placa (Pxxx esta en el registro xxx, igual que en el dashboard)
REG_P102 = 102          # P102 Hz placa
REG_P109 = 109          # tiempo de aceleracion 1  (x0.1 s)
REG_P110 = 110          # tiempo de desaceleracion 1 (x0.1 s)


# ---------------------------------------------------------------------------
#  Utilidades de consola
# ---------------------------------------------------------------------------
def titulo(t):
    print()
    print("=" * 70)
    print("  " + t)
    print("=" * 70)


def preguntar(texto, defecto=None):
    sufijo = f" [{defecto}]" if defecto not in (None, "") else ""
    r = input(f"  {texto}{sufijo}: ").strip()
    return r if r else ("" if defecto is None else str(defecto))


def si_no(texto, defecto="s"):
    r = preguntar(texto + " (s/n)", defecto).lower()
    return r.startswith("s") or r.startswith("y")


def limpiar_pantalla():
    os.system("cls" if os.name == "nt" else "clear")


def cargar_config():
    cfg = dict(POR_DEFECTO)
    if ARCHIVO_CONFIG.exists():
        try:
            cfg.update(json.loads(ARCHIVO_CONFIG.read_text(encoding="utf-8")))
        except Exception:
            pass
    return cfg


def guardar_config(cfg):
    ARCHIVO_CONFIG.write_text(json.dumps(cfg, indent=2, ensure_ascii=False), encoding="utf-8")


# ---------------------------------------------------------------------------
#  Conversiones del nivel
# ---------------------------------------------------------------------------
def crudo_a_mA(crudo, formato):
    if crudo is None:
        return None
    if formato == "proporcional":
        return crudo * 20.0 / 32760.0
    return 4.0 + (crudo - 3277) * 16.0 / (16384 - 3277)


def mA_a_cm(mA, cfg):
    if mA is None:
        return None
    return (mA - cfg["cal_offset_mA"]) / cfg["cal_mA_por_cm"]


# ---------------------------------------------------------------------------
#  PLC (solo lectura)
# ---------------------------------------------------------------------------
def conectar_plc(cfg):
    if not cfg["plc_ip"]:
        print("  [X] Falta la IP del PLC. Usa la opcion 2 (Configurar).")
        return None
    try:
        plc = SLCDriver(cfg["plc_ip"])
        plc.open()
        return plc
    except Exception as e:
        print(f"  [X] No pude conectar con el PLC en {cfg['plc_ip']}: {e}")
        print("      - Verifica el cable de red y que tu laptop este en la misma red")
        print("        (ejemplo: PLC 192.168.1.10 -> laptop 192.168.1.50, mascara 255.255.255.0).")
        print("      - Prueba en una consola:  ping " + cfg["plc_ip"])
        return None


def leer_plc(plc, direccion):
    tag = plc.read(direccion)
    if tag.error:
        raise RuntimeError(tag.error)
    return tag.value


# ---------------------------------------------------------------------------
#  Variador (Modbus RTU)
# ---------------------------------------------------------------------------
class Variador:
    def __init__(self, cfg):
        self.cfg = cfg
        self.off = int(cfg["vfd_offset"])
        self.nodo = int(cfg["vfd_nodo"])
        self.cli = ModbusSerialClient(
            port=cfg["vfd_puerto"], baudrate=int(cfg["vfd_baudios"]),
            bytesize=8, parity="N", stopbits=1, timeout=0.6, retries=1,
        )

    def conectar(self):
        return self.cli.connect()

    def _llamar(self, fn, *args, **kw):
        # pymodbus cambio el nombre del argumento entre versiones
        for clave in ("device_id", "slave", "unit"):
            try:
                return fn(*args, **{clave: self.nodo}, **kw)
            except TypeError:
                continue
        raise RuntimeError("version de pymodbus no soportada")

    def leer(self, reg, cantidad=1):
        r = self._llamar(self.cli.read_holding_registers, reg + self.off, count=cantidad)
        if r.isError():
            raise RuntimeError(str(r))
        return r.registers

    def escribir(self, reg, valor):
        r = self._llamar(self.cli.write_register, reg + self.off, int(valor) & 0xFFFF)
        if r.isError():
            raise RuntimeError(str(r))

    def arrancar(self):
        self.escribir(REG_COMANDO, 0b1000)   # borrar fallo latente (F81, etc.)
        time.sleep(0.2)
        self.escribir(REG_COMANDO, 0b0010)   # arrancar

    def parar(self):
        self.escribir(REG_COMANDO, 0b0001)

    def referencia(self, hz):
        self.escribir(REG_REFERENCIA, round(hz * 10))

    def mediciones(self):
        d = self.leer(REG_D001, 5)
        return {"f_out": d[0] / 10.0, "f_cmd": d[1] / 10.0, "i_A": d[2] / 100.0,
                "v_out": d[3] / 10.0, "v_bus": float(d[4])}

    def cerrar(self):
        try:
            self.cli.close()
        except Exception:
            pass


def conectar_variador(cfg, obligatorio=False):
    if ModbusSerialClient is None:
        print("  [!] Falta pymodbus: no se usara el variador.")
        return None
    if not cfg["vfd_puerto"]:
        return None
    v = Variador(cfg)
    if not v.conectar():
        print(f"  [X] No pude abrir {cfg['vfd_puerto']}. Esta enchufado el convertidor USB-RS485?")
        print("      Cierra el dashboard u otro programa que use ese puerto.")
        return None
    try:
        # Los parametros Pxxx pueden estar en el registro xxx o desplazados segun el
        # firmware/convertidor: se prueba hasta encontrar P101 y P102 con valores de motor.
        v.dp = None
        for dp in (0, -1, -70, -71, 1):
            try:
                p101, p102 = v.leer(101 + dp, 2)
            except Exception:
                continue
            if 100 <= p101 <= 460 and 40 <= p102 <= 70:
                v.dp = dp
                break
        if v.dp is None:
            v.leer(1, 1)   # si ni esto responde, salta a la excepcion
            print("  [!] El variador responde, pero no encontre P101/P102. Se asume que Pxxx esta en el registro xxx.")
            v.dp = 0
        else:
            print(f"  [OK] Variador responde: P101 = {p101} V, P102 = {p102} Hz  (parametros en registro P{v.dp:+d})")
    except Exception as e:
        print(f"  [X] El variador no responde: {e}")
        print("      Revisa baudios (C302), nodo (C303; de fabrica es 100) y prueba invertir los hilos A/B.")
        v.cerrar()
        return None
    return v



def configurar(cfg):
    titulo("CONFIGURAR")
    cfg["plc_ip"] = preguntar("IP del PLC MicroLogix 1100", cfg["plc_ip"])
    cfg["nivel_dir"] = preguntar("Direccion del nivel en el PLC (ej. I:1.1, I:1.0, N7:0)", cfg["nivel_dir"])
    if cfg["nivel_dir"].upper().startswith("I:"):
        cfg["formato"] = preguntar("Formato del modulo: pid (3277-16384) o proporcional (0-32760)", cfg["formato"]).lower()
    if list_ports:
        puertos = [p.device + " - " + p.description for p in list_ports.comports()]
        if puertos:
            print("  Puertos serie disponibles:")
            for p in puertos:
                print("     " + p)
    cfg["vfd_puerto"] = preguntar("Puerto COM del convertidor USB-RS485 (vacio = sin variador)", cfg["vfd_puerto"])
    if cfg["vfd_puerto"]:
        cfg["vfd_baudios"] = int(preguntar("Baudios (igual a C302 del variador)", cfg["vfd_baudios"]))
        cfg["vfd_nodo"] = int(preguntar("Nodo Modbus (igual a C303)", cfg["vfd_nodo"]))
        cfg["vfd_offset"] = int(preguntar("Offset de direcciones (0 o -1)", cfg["vfd_offset"]))
    cfg["ts"] = float(preguntar("Periodo de muestreo Ts en segundos", cfg["ts"]))
    guardar_config(cfg)
    print("  [OK] Configuracion guardada en config_prueba.json")



def hilo_teclado(cola):
    while True:
        try:
            cola.put(input())
        except EOFError:
            break




import types as _types
pe = _types.SimpleNamespace(**{k: v for k, v in globals().items() if not k.startswith('__')})
# ===========================================================================

CARPETA_DATOS = pe.CARPETA_DATOS

# Parametros del mapeo (se pueden cambiar en el menu y quedan en config_prueba.json)
MAPA_DEFECTO = {
    "mapa_version": 2,
    "mapa_modo": "completo",    # "completo": pasa de frecuencia solo cuando el nivel MEDIDO ya oscila
                                #             alrededor de un valor fijo (recomendado)
                                # "rapido": extrapola con un ajuste exponencial (mas corto, menos seguro)
    "mapa_frecuencias": "18:32:2, 36, 40",  # inicio:fin:paso, separados por comas
    "mapa_ts": 1.0,             # s entre muestras
    "mapa_t_min": 150,          # s minimos en cada frecuencia antes de evaluar
    "mapa_t_max": 1800,         # s maximos por frecuencia (si no se estabiliza: 'timeout')
    "mapa_ventana": 120,        # s de la ventana que se revisa (se parte en dos mitades de 60 s)
    "mapa_deriva_max": 0.10,    # cm/min: pendiente maxima de la ventana
    "mapa_dif_max": 0.15,       # cm: diferencia maxima entre el promedio de la 1a y la 2a mitad
    "mapa_confirmaciones": 3,   # evaluaciones seguidas (cada 10 s) que deben cumplirlo
    "mapa_promedio": 60,        # s finales que se promedian para dar h_eq
    "rapido_t_min": 90,         # s minimos por punto en modo rapido
    "rapido_n_tau": 1.0,        # hay que ver al menos esta cantidad de constantes de tiempo
    "rapido_tolerancia": 0.15,  # cm: las ultimas 3 predicciones de h_eq deben diferir menos que esto
    "mapa_vuelta": False,       # True: tambien baja de 40 Hz al inicio (histeresis)
    "lin_r2_min": 0.99,         # criterio de linealidad
    "lin_res_max": 0.5,         # cm, residuo maximo permitido en el tramo lineal
    "lin_puntos_min": 4,
}

# Registros de parametros del PowerFlex 4M (misma regla que prueba_escalon: Pxxx -> xxx-70)
REG_P106 = 106  # Start Source   (5 = Comm Port)
REG_P108 = 108  # Speed Reference (5 = Comm Port)


# ---------------------------------------------------------------------------
#  Utilidades
# ---------------------------------------------------------------------------
def cfg_completa():
    cfg = pe.cargar_config()
    if cfg.get("mapa_version") != MAPA_DEFECTO["mapa_version"]:
        # criterio nuevo: se reemplazan los parametros de mapeo guardados por versiones anteriores
        for k, v in MAPA_DEFECTO.items():
            if k.startswith(("mapa_", "rapido_")):
                cfg[k] = v
    for k, v in MAPA_DEFECTO.items():
        cfg.setdefault(k, v)
    for k, v in ESC_DEFECTO.items():
        cfg.setdefault(k, v)
    return cfg


def lista_frecuencias(texto):
    out = []
    for tramo in texto.replace(";", ",").split(","):
        tramo = tramo.strip()
        if not tramo:
            continue
        if ":" in tramo:
            a, b, p = (float(x) for x in tramo.split(":"))
            n = int(round((b - a) / p))
            out += [round(a + i * p, 2) for i in range(n + 1)]
        else:
            out.append(float(tramo))
    vistos, limpio = set(), []
    for f in out:
        if f not in vistos:
            vistos.add(f)
            limpio.append(f)
    return limpio


def ajuste_lineal(x, y):
    """Minimos cuadrados y = m x + b. Devuelve m, b, R^2, residuo maximo."""
    n = len(x)
    mx, my = sum(x) / n, sum(y) / n
    sxx = sum((xi - mx) ** 2 for xi in x)
    if sxx == 0:
        return 0.0, my, 0.0, float("inf")
    m = sum((xi - mx) * (yi - my) for xi, yi in zip(x, y)) / sxx
    b = my - m * mx
    res = [yi - (m * xi + b) for xi, yi in zip(x, y)]
    ss_res = sum(r * r for r in res)
    ss_tot = sum((yi - my) ** 2 for yi in y)
    r2 = 1 - ss_res / ss_tot if ss_tot > 0 else 0.0
    return m, b, r2, max(abs(r) for r in res)


def guardar_xlsx(ruta_csv):
    """Copia el CSV a .xlsx si openpyxl esta instalado (para abrirlo directo en Excel)."""
    try:
        from openpyxl import Workbook
    except ImportError:
        return None
    wb = Workbook()
    ws = wb.active
    with open(ruta_csv, encoding="utf-8") as fh:
        for fila in csv.reader(fh):
            conv = []
            for v in fila:
                try:
                    conv.append(float(v))
                except ValueError:
                    conv.append(v)
            ws.append(conv)
    destino = ruta_csv.with_suffix(".xlsx")
    wb.save(destino)
    return destino


# ---------------------------------------------------------------------------
#  1) Verificar calibracion del sensor
# ---------------------------------------------------------------------------
def verificar_calibracion(cfg):
    pe.titulo("VERIFICAR CALIBRACION DEL SENSOR DE NIVEL (cinta metrica)")
    if not cfg["nivel_dir"].upper().startswith("I:"):
        print("  La direccion del nivel no es la entrada analogica cruda (I:x.y). Cambiala en Configurar.")
        return
    plc = pe.conectar_plc(cfg)
    if not plc:
        return
    print("  Con la bomba APAGADA y la valvula de salida CERRADA, deja el agua a una altura,")
    print("  mide con la cinta y escribe el valor. Repite en 4 a 6 alturas (ej. 2, 5, 10, 15, 20, 25 cm).")
    print("  Enter vacio para terminar.\n")
    puntos = []
    try:
        while True:
            txt = pe.preguntar(f"Punto {len(puntos) + 1}: altura con la cinta [cm]", "")
            if not txt:
                break
            try:
                h = float(txt.replace(",", "."))
            except ValueError:
                print("  [X] Escribe un numero.")
                continue
            crudos = []
            for _ in range(25):
                crudos.append(pe.leer_plc(plc, cfg["nivel_dir"]))
                time.sleep(0.2)
            media = sum(crudos) / len(crudos)
            desv = math.sqrt(sum((c - media) ** 2 for c in crudos) / len(crudos))
            n7 = None
            try:
                n7 = pe.leer_plc(plc, "N7:0")
            except Exception:
                pass
            mA = pe.crudo_a_mA(media, cfg["formato"])
            puntos.append((h, media, desv, mA, n7))
            extra = "" if n7 is None else f" | N7:0 = {n7}"
            print(f"     crudo = {media:.0f} (+/-{desv:.0f})  ~ {mA:.3f} mA  -> calibracion actual: "
                  f"{pe.mA_a_cm(mA, cfg):.2f} cm{extra}")
    finally:
        plc.close()

    if len(puntos) < 3:
        print("  [!] Hacen falta al menos 3 puntos para el ajuste.")
        return
    hs = [p[0] for p in puntos]
    cr = [p[1] for p in puntos]
    a, b, r2, _ = ajuste_lineal(cr, hs)          # h = a*crudo + b
    crudo0 = -b / a
    print()
    print("  " + "-" * 66)
    print(f"  {'cinta [cm]':>10} {'crudo':>8} {'mA':>7} {'ajuste [cm]':>12} {'error [cm]':>11}")
    for h, c, _, mA, _ in puntos:
        est = a * c + b
        print(f"  {h:10.1f} {c:8.0f} {mA:7.3f} {est:12.2f} {est - h:11.2f}")
    print("  " + "-" * 66)
    print(f"  Ajuste: h[cm] = {a:.6f} * crudo {b:+.3f}     R^2 = {r2:.5f}")
    print(f"  0 cm corresponde a crudo = {crudo0:.0f}  (~ {pe.crudo_a_mA(crudo0, cfg['formato']):.2f} mA)")
    print(f"  1 cm = {1 / a:.1f} cuentas.   Crudo 4096 = {a * 4096 + b:.2f} cm")
    if r2 < 0.998:
        print("  [!] R^2 bajo: revisa el punto con mas error (oleaje, zona ciega del sensor o mala lectura).")

    CARPETA_DATOS.mkdir(exist_ok=True)
    ruta = CARPETA_DATOS / f"calibracion_{datetime.now():%Y%m%d_%H%M%S}.csv"
    with open(ruta, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["altura_cinta_cm", "crudo_medio", "crudo_desv", "mA", "N7_0", "altura_ajuste_cm"])
        for h, c, d, mA, n7 in puntos:
            w.writerow([h, round(c, 1), round(d, 1), round(mA, 4), "" if n7 is None else n7, round(a * c + b, 3)])
    print(f"  [OK] Puntos guardados en {ruta}")

    if pe.si_no("Usar esta calibracion en los programas (config_prueba.json)", "s"):
        # se guarda en el mismo formato que usa prueba_escalon: I[mA] = m*h + off
        i0 = pe.crudo_a_mA((0 - b) / a, cfg["formato"])
        i30 = pe.crudo_a_mA((30 - b) / a, cfg["formato"])
        cfg["cal_mA_por_cm"] = (i30 - i0) / 30.0
        cfg["cal_offset_mA"] = i0
        pe.guardar_config(cfg)
        print(f"  [OK] Guardada: I = {cfg['cal_mA_por_cm']:.4f}*h + {cfg['cal_offset_mA']:.3f}")


# ---------------------------------------------------------------------------
#  Planta real y simulada (misma interfaz)
# ---------------------------------------------------------------------------
class PlantaReal:
    def __init__(self, cfg):
        self.cfg = cfg
        self.plc = self.vfd = None

    def abrir(self):
        self.plc = pe.conectar_plc(self.cfg)
        if not self.plc:
            return False
        try:
            pe.leer_plc(self.plc, self.cfg["nivel_dir"])
        except Exception as e:
            print(f"  [X] No pude leer {self.cfg['nivel_dir']}: {e}")
            return False
        self.vfd = pe.conectar_variador(self.cfg)
        if not self.vfd:
            print("  [X] Sin variador no se puede hacer el mapeo automatico.")
            return False
        try:
            p106 = self.vfd.leer(106 + self.vfd.dp)[0]
            p108 = self.vfd.leer(108 + self.vfd.dp)[0]
            print(f"  Variador: P106 = {p106}, P108 = {p108}")
            if p106 != 5 or p108 != 5:
                print("  [!] Para que el programa mande la frecuencia, el variador debe estar en modo")
                print("      comunicacion: P106 = 5, P108 = 5 y el puente 01-11 puesto.")
                if not pe.si_no("Seguir de todos modos", "n"):
                    return False
        except Exception as e:
            print(f"  [!] No pude leer P106/P108 ({e}). Revisa que esten en 5.")
        return True

    def nivel(self):
        crudo = pe.leer_plc(self.plc, self.cfg["nivel_dir"])
        if self.cfg["nivel_dir"].upper().startswith("I:"):
            return crudo, pe.mA_a_cm(pe.crudo_a_mA(crudo, self.cfg["formato"]), self.cfg)
        return crudo, float(crudo)

    def arrancar(self):
        self.vfd.arrancar()

    def parar(self):
        try:
            self.vfd.parar()
        except Exception as e:
            print(f"  [X] No pude parar por Modbus ({e}). USA EL PARO FISICO.")

    def frecuencia(self, hz):
        self.vfd.referencia(hz)

    def variador(self):
        try:
            return self.vfd.mediciones()
        except Exception:
            return {}

    def tiempo(self):
        return time.perf_counter()

    def esperar(self, dt):
        time.sleep(dt)

    def cerrar(self):
        if self.vfd:
            self.vfd.cerrar()
        if self.plc:
            self.plc.close()


class PlantaSim:
    """Modelo del Lab 4 con saturacion de caudal (para probar el programa, no es la planta)."""
    ALFA, BETA, C, L = 0.01026, -0.1083, 0.02834, 8.34
    QMAX = 0.16

    def __init__(self, cfg):
        self.h, self.f, self.t, self.on = 2.0, 0.0, 0.0, False

    def abrir(self):
        print("  [SIM] Planta simulada, tiempo acelerado.")
        return True

    def nivel(self):
        h = self.h + random.gauss(0, 0.08)
        return round(4096 + h * 400), h

    def arrancar(self):
        self.on = True

    def parar(self):
        self.on = False

    def frecuencia(self, hz):
        self.f = hz

    def variador(self):
        f = self.f if self.on else 0.0
        return {"f_out": f, "f_cmd": self.f, "i_A": 1.0 + 0.05 * f, "v_out": 5.5 * f, "v_bus": 320}

    def tiempo(self):
        return self.t

    def esperar(self, dt):
        pasos = max(1, int(dt / 0.1))
        for _ in range(pasos):
            f = self.f if self.on else 0.0
            q = max(0.0, self.ALFA * f + self.BETA)
            q = self.QMAX * math.tanh(q / self.QMAX)
            self.h += (q - self.C * math.sqrt(max(self.h, 0) + self.L)) * dt / pasos
            self.h = max(0.0, self.h)
        self.t += dt

    def cerrar(self):
        pass


# ---------------------------------------------------------------------------
#  2) Mapeo automatico
# ---------------------------------------------------------------------------
def ajuste_exponencial(ts, hs):
    """Ajusta h(t) = h_inf + B*exp(-t/tau) (respuesta de primer orden).
    Para cada tau de una grilla, h_inf y B salen por minimos cuadrados lineales;
    se queda el tau con menor error. Devuelve h_inf, B, tau, rmse."""
    mejor = None
    tau = 15.0
    while tau <= 2000:
        x = [math.exp(-t / tau) for t in ts]
        m, b, _, _ = ajuste_lineal(x, hs)          # h = m*x + b  ->  B = m, h_inf = b
        sse = sum((hi - (m * xi + b)) ** 2 for xi, hi in zip(x, hs))
        if mejor is None or sse < mejor[0]:
            mejor = (sse, b, m, tau)
        tau *= 1.06
    sse, h_inf, B, tau = mejor
    return h_inf, B, tau, math.sqrt(sse / len(hs))


def deriva_cm_min(ts, hs):
    """Pendiente (cm/min) de la recta que mejor ajusta la ventana."""
    m, _, _, _ = ajuste_lineal(ts, hs)
    return m * 60.0


def esperar_equilibrio(planta, cfg, f, t_mapa0, w_serie, cola):
    ts = float(cfg["mapa_ts"])
    t_ini = planta.tiempo()
    tiempos, alturas, corrientes, fsal = [], [], [], []
    ok_seguidos, ultima_eval = 0, 0.0
    dif = float("inf")
    fallas_plc, sobrecorriente = 0, 0
    deriva = float("nan")
    estado = "ok"
    ultimo_print = -99.0
    rapido = cfg.get("mapa_modo", "completo") == "rapido"
    predicciones, tau_fit, h_pred = [], float("nan"), None

    while True:
        planta.esperar(ts)
        t = planta.tiempo() - t_ini
        try:
            crudo, h = planta.nivel()
            fallas_plc = 0
        except Exception as e:
            fallas_plc += 1
            if fallas_plc >= 5:
                print(f"  [X] 5 lecturas fallidas del PLC ({e}).")
                return None, "error_plc"
            continue
        med = planta.variador()
        tiempos.append(t)
        alturas.append(h)
        if med:
            corrientes.append(med["i_A"])
            fsal.append(med["f_out"])
        w_serie.writerow([round(planta.tiempo() - t_mapa0, 2), datetime.now().isoformat(timespec="seconds"),
                          f, med.get("f_out", ""), med.get("i_A", ""), crudo, round(h, 3)])

        # seguridad
        if h >= cfg["nivel_max_cm"]:
            print(f"  [X] Nivel {h:.1f} cm >= {cfg['nivel_max_cm']} cm: se detiene el mapeo.")
            estado = "rebalse"
            break
        if med and med["i_A"] > cfg["corriente_max_A"]:
            sobrecorriente += 1
            if sobrecorriente >= 3:
                print(f"  [X] Corriente {med['i_A']:.2f} A: se detiene el mapeo.")
                estado = "sobrecorriente"
                break
        else:
            sobrecorriente = 0

        # comandos de teclado
        while not cola.empty():
            c = cola.get().strip().lower()
            if c == "s":
                print("  >> Aceptado a mano (se pasa a la siguiente frecuencia).")
                estado = "manual"
            elif c == "q":
                print("  >> Terminar.")
                estado = "cancelado"
        if estado in ("manual", "cancelado"):
            break

        # modo rapido: se ajusta una exponencial y se acepta la h_inf predicha
        # cuando ya paso ~1 tau y las ultimas predicciones coinciden
        if rapido and t >= cfg["rapido_t_min"] and t - ultima_eval >= 10:
            ultima_eval = t
            idx = [i for i, ti in enumerate(tiempos) if ti >= 5]   # se salta el retardo inicial
            h_inf, B, tau_fit, rmse = ajuste_exponencial([tiempos[i] for i in idx], [alturas[i] for i in idx])
            k = next(i for i, ti in enumerate(tiempos) if ti >= t - 60)
            deriva = deriva_cm_min(tiempos[k:], alturas[k:])
            predicciones.append(h_inf)
            ultimas = predicciones[-3:]
            estable = len(ultimas) == 3 and max(ultimas) - min(ultimas) <= cfg["rapido_tolerancia"]
            if abs(deriva) <= cfg["mapa_deriva_max"] and t >= cfg["rapido_t_min"] + 30:
                break                                          # ya esta plano: se usa lo medido
            if estable and t >= cfg["rapido_n_tau"] * tau_fit and tau_fit < 1900:
                h_pred = sum(ultimas) / 3
                estado = "extrapolado"
                break

        # criterio de equilibrio: deriva pequena en la ventana, varias veces seguidas
        if not rapido and t >= cfg["mapa_t_min"] and t - ultima_eval >= 10 and tiempos[-1] - tiempos[0] >= cfg["mapa_ventana"]:
            ultima_eval = t
            k = next(i for i, ti in enumerate(tiempos) if ti >= t - cfg["mapa_ventana"])
            deriva = deriva_cm_min(tiempos[k:], alturas[k:])
            # el nivel "oscila alrededor de un valor": la pendiente es casi nula Y el promedio
            # de la primera mitad de la ventana es casi igual al de la segunda mitad
            mitad = t - cfg["mapa_ventana"] / 2
            a1 = [h_ for t_, h_ in zip(tiempos[k:], alturas[k:]) if t_ < mitad]
            a2 = [h_ for t_, h_ in zip(tiempos[k:], alturas[k:]) if t_ >= mitad]
            dif = abs(sum(a2) / len(a2) - sum(a1) / len(a1)) if a1 and a2 else float("inf")
            cumple = abs(deriva) <= cfg["mapa_deriva_max"] and dif <= cfg["mapa_dif_max"]
            ok_seguidos = ok_seguidos + 1 if cumple else 0
            if ok_seguidos >= cfg["mapa_confirmaciones"]:
                break
        if t >= cfg["mapa_t_max"]:
            estado = "timeout"
            break

        if t - ultimo_print >= 15:
            ultimo_print = t
            txt_d = "" if math.isnan(deriva) else f" | deriva {deriva:+.3f} cm/min"
            if not rapido and not math.isnan(deriva):
                txt_d += f" | dif. mitades {dif:.2f} cm | estable {ok_seguidos}/{cfg['mapa_confirmaciones']}"
            if rapido and predicciones:
                txt_d += f" | prediccion {predicciones[-1]:.2f} cm (tau {tau_fit:.0f} s)"
            print(f"     f={f:5.1f} Hz  t={t:6.0f} s  nivel={h:6.2f} cm{txt_d}")

    k = next((i for i, ti in enumerate(tiempos) if ti >= tiempos[-1] - cfg["mapa_promedio"]), 0) if tiempos else 0
    ult = alturas[k:] or [float("nan")]
    h_eq = sum(ult) / len(ult)
    h_std = math.sqrt(sum((x - h_eq) ** 2 for x in ult) / len(ult))
    h_final = alturas[-1] if alturas else float("nan")
    if h_pred is not None:
        h_eq = h_pred
    fila = {
        "f_ref_Hz": f,
        "f_salida_Hz": round(sum(fsal[k:]) / len(fsal[k:]), 2) if fsal[k:] else "",
        "corriente_A": round(sum(corrientes[k:]) / len(corrientes[k:]), 3) if corrientes[k:] else "",
        "h_eq_cm": round(h_eq, 3),
        "h_desv_cm": round(h_std, 3),
        "deriva_cm_min": "" if math.isnan(deriva) else round(deriva, 4),
        "tiempo_s": round(tiempos[-1] if tiempos else 0, 1),
        "h_ultima_cm": round(h_final, 3),
        "tau_s": "" if math.isnan(tau_fit) else round(tau_fit, 1),
        "estado": estado,
    }
    return fila, estado


def mapear(cfg, sim=False):
    pe.titulo("MAPEO AUTOMATICO  h_eq vs f" + ("  [SIMULACION]" if sim else ""))
    freqs = lista_frecuencias(cfg["mapa_frecuencias"])
    if cfg.get("mapa_vuelta"):
        freqs = freqs + list(reversed(freqs[:-1]))
    fmax = cfg["frec_max_Hz"]
    if any(f > fmax for f in freqs):
        print(f"  [!] Hay frecuencias mayores a frec_max_Hz = {fmax}. Se omiten.")
        freqs = [f for f in freqs if f <= fmax]
    print(f"  Frecuencias ({len(freqs)}): " + ", ".join(f"{f:g}" for f in freqs))
    if cfg.get("mapa_modo", "completo") == "rapido":
        print("  Modo RAPIDO: en cada punto ajusta una exponencial y extrapola la altura final.")
        print(f"  Duracion estimada: {len(freqs) * 4 / 60:.1f} a {len(freqs) * 7 / 60:.1f} h.")
    else:
        print("  Modo COMPLETO: pasa a la siguiente frecuencia cuando, en los ultimos "
              f"{cfg['mapa_ventana']} s, la pendiente es <= {cfg['mapa_deriva_max']} cm/min y los promedios")
        print(f"  de las dos mitades difieren <= {cfg['mapa_dif_max']} cm, {cfg['mapa_confirmaciones']} veces seguidas (cada 10 s).")
        print(f"  Duracion estimada: {len(freqs) * 8 / 60:.1f} a {len(freqs) * 12 / 60:.1f} h.")
    print("  IMPORTANTE: la valvula de salida debe quedar FIJA en la misma apertura todo el mapeo.")
    valvula = "simulada" if sim else pe.preguntar("Apertura de la valvula de salida (para anotarla)", "100%")
    if not sim and not pe.si_no("Empezar", "s"):
        return None

    planta = PlantaSim(cfg) if sim else PlantaReal(cfg)
    if not planta.abrir():
        planta.cerrar()
        return None

    CARPETA_DATOS.mkdir(exist_ok=True)
    base = CARPETA_DATOS / f"mapa_{datetime.now():%Y%m%d_%H%M%S}{'_sim' if sim else ''}"
    ruta_serie, ruta_eq = Path(f"{base}_serie.csv"), Path(f"{base}_equilibrios.csv")
    fs = open(ruta_serie, "w", newline="", encoding="utf-8")
    fe = open(ruta_eq, "w", newline="", encoding="utf-8")
    w_serie = csv.writer(fs)
    w_serie.writerow(["t_s", "fecha_hora", "f_ref_Hz", "f_salida_Hz", "corriente_A", "nivel_crudo", "nivel_cm"])
    campos = ["f_ref_Hz", "f_salida_Hz", "corriente_A", "h_eq_cm", "h_desv_cm", "deriva_cm_min", "tiempo_s",
              "h_ultima_cm", "tau_s", "estado"]
    w_eq = csv.DictWriter(fe, fieldnames=campos)
    w_eq.writeheader()

    cola = queue.Queue()
    if not sim:
        threading.Thread(target=pe.hilo_teclado, args=(cola,), daemon=True).start()
        print("\n  Comandos (Enter):  s = aceptar el valor actual y pasar a la siguiente   q = terminar")
        print("  Ctrl+C tambien detiene todo y guarda lo medido.\n")

    t0 = planta.tiempo()
    try:
        planta.frecuencia(freqs[0])
        planta.arrancar()
        for i, f in enumerate(freqs, 1):
            planta.frecuencia(f)
            print(f"  [{i}/{len(freqs)}] -> {f:g} Hz")
            fila, estado = esperar_equilibrio(planta, cfg, f, t0, w_serie, cola)
            if fila:
                w_eq.writerow(fila)
                fe.flush()
                fs.flush()
                print(f"  [{i}/{len(freqs)}] {f:5.1f} Hz  ->  h_eq = {fila['h_eq_cm']:6.2f} cm "
                      f"(+/-{fila['h_desv_cm']:.2f})  en {fila['tiempo_s']:.0f} s  [{estado}]")
            if estado in ("rebalse", "sobrecorriente", "error_plc", "cancelado"):
                break
    except KeyboardInterrupt:
        print("\n  Interrumpido con Ctrl+C.")
    finally:
        planta.parar()
        planta.cerrar()
        fs.close()
        fe.close()

    print(f"\n  [OK] Serie completa:   {ruta_serie}")
    print(f"  [OK] Equilibrios:      {ruta_eq}")
    xl = guardar_xlsx(ruta_eq)
    if xl:
        print(f"  [OK] Excel:            {xl}")
    (Path(f"{base}_notas.txt")).write_text(
        f"Fecha: {datetime.now():%Y-%m-%d %H:%M}\nValvula de salida: {valvula}\n"
        f"Frecuencias: {cfg['mapa_frecuencias']}\nCriterio: deriva <= {cfg['mapa_deriva_max']} cm/min "
        f"en {cfg['mapa_ventana']} s x{cfg['mapa_confirmaciones']}\n"
        f"Calibracion: I = {cfg['cal_mA_por_cm']}*h + {cfg['cal_offset_mA']}\n", encoding="utf-8")
    return ruta_eq


# ---------------------------------------------------------------------------
#  3) Analisis: tramo lineal
# ---------------------------------------------------------------------------
def analizar(ruta_eq, cfg):
    ruta_eq = Path(ruta_eq)
    pe.titulo("ANALISIS DE LA CURVA DE EQUILIBRIO")
    filas = []
    with open(ruta_eq, encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            if r["estado"] in ("ok", "extrapolado", "timeout", "manual") and r["h_eq_cm"]:
                filas.append((float(r["f_ref_Hz"]), float(r["h_eq_cm"]), float(r["h_desv_cm"] or 0), r["estado"]))
    if len(filas) < cfg["lin_puntos_min"]:
        print(f"  [!] Solo hay {len(filas)} punto(s) de equilibrio: hacen falta {cfg['lin_puntos_min']} para buscar")
        print("      el tramo lineal. Igual se genera la grafica de altura vs tiempo.")
        try:
            import matplotlib
            matplotlib.use("Agg")
            import matplotlib.pyplot as plt
            grafica_tiempo(ruta_eq, filas, plt)
        except ImportError:
            print("  [!] Falta matplotlib (pip install matplotlib).")
        return
    # si hubo ida y vuelta se analiza cada f por separado (subida/bajada)
    subida = []
    for fl in filas:
        if subida and fl[0] < subida[-1][0]:
            break
        subida.append(fl)
    bajada = filas[len(subida):]
    pts = sorted(subida)
    f = [p[0] for p in pts]
    h = [p[1] for p in pts]

    mejor = None
    n, nmin = len(pts), int(cfg["lin_puntos_min"])
    for i in range(n):
        if h[i] < 1.0:                                     # zona muerta: la bomba aun no levanta agua
            continue
        for j in range(i + nmin - 1, n):
            m, b, r2, rmax = ajuste_lineal(f[i:j + 1], h[i:j + 1])
            if m <= 0.1:                                   # tramos planos (bomba sin caudal o saturada)
                continue
            if r2 >= cfg["lin_r2_min"] and rmax <= cfg["lin_res_max"]:
                clave = (f[j] - f[i], j - i, r2)
                if mejor is None or clave > mejor[0]:
                    mejor = (clave, i, j, m, b, r2, rmax)

    print(f"  {'f [Hz]':>7} {'h_eq [cm]':>10} {'dh/df [cm/Hz]':>14}  estado")
    ganancias = []
    for k, (fk, hk, _, est) in enumerate(pts):
        g = ""
        if k > 0:
            gk = (hk - h[k - 1]) / (fk - f[k - 1])
            ganancias.append(((fk + f[k - 1]) / 2, gk))
            g = f"{gk:14.3f}"
        print(f"  {fk:7.1f} {hk:10.2f} {g:>14}  {est}")

    resumen = []
    if mejor:
        _, i, j, m, b, r2, rmax = mejor
        f_op = (f[i] + f[j]) / 2
        resumen = [
            f"Tramo lineal: {f[i]:g} Hz a {f[j]:g} Hz  ({j - i + 1} puntos)",
            f"  h_eq = {m:.3f} * f {b:+.2f}  [cm]   R^2 = {r2:.4f}   residuo max = {rmax:.2f} cm",
            f"  Ganancia estatica K = {m:.3f} cm/Hz",
            f"  Rango de nivel: {m * f[i] + b:.1f} a {m * f[j] + b:.1f} cm",
            f"  Punto de operacion sugerido (centro del tramo): {f_op:.1f} Hz -> {m * f_op + b:.1f} cm",
        ]
    else:
        resumen = ["No se encontro un tramo que cumpla R^2 >= "
                   f"{cfg['lin_r2_min']} y residuo <= {cfg['lin_res_max']} cm con {nmin} puntos o mas.",
                   "Prueba bajar lin_r2_min o subir lin_res_max en Configurar."]
    print()
    for linea in resumen:
        print("  " + linea)
    (ruta_eq.parent / (ruta_eq.stem + "_resumen.txt")).write_text("\n".join(resumen) + "\n", encoding="utf-8")

    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        print("  [!] Falta matplotlib (pip install matplotlib): no se genera la grafica.")
        return
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(9, 8), sharex=True,
                                   gridspec_kw={"height_ratios": [3, 1.4]})
    ax1.errorbar(f, h, yerr=[p[2] for p in pts], fmt="o", color="#1f5fa8", ecolor="#9db8d9",
                 capsize=3, label="Equilibrio medido (subida)")
    malos = [p for p in pts if p[3] in ("timeout", "manual")]
    if malos:
        ax1.plot([p[0] for p in malos], [p[1] for p in malos], "o", mfc="none", mec="#d62728", ms=10,
                 label="Sin estabilizar del todo (timeout / manual)")
    if bajada:
        ax1.plot([p[0] for p in bajada], [p[1] for p in bajada], "s", color="#ff7f0e", ms=5,
                 label="Equilibrio medido (bajada)")
    if mejor:
        _, i, j, m, b, r2, _ = mejor
        ax1.axvspan(f[i], f[j], color="#2ca02c", alpha=0.10, label="Tramo lineal")
        xs = [f[i], f[j]]
        ax1.plot(xs, [m * x + b for x in xs], "-", color="#2ca02c", lw=2,
                 label=f"h = {m:.2f} f {b:+.1f}   (R² = {r2:.3f})")
        ax2.axvspan(f[i], f[j], color="#2ca02c", alpha=0.10)
        ax2.axhline(m, color="#2ca02c", lw=1, ls="--")
    ax1.set_ylabel("Altura de equilibrio [cm]")
    ax1.set_title("Curva de equilibrio de la planta de nivel")
    ax1.grid(alpha=0.3)
    ax1.legend(fontsize=9, loc="upper left")
    if ganancias:
        ax2.bar([g[0] for g in ganancias], [g[1] for g in ganancias],
                width=min(0.8, min(f[k + 1] - f[k] for k in range(len(f) - 1)) * 0.8), color="#7f7f7f")
    ax2.set_ylabel("dh/df [cm/Hz]")
    ax2.set_xlabel("Frecuencia [Hz]")
    ax2.grid(alpha=0.3)
    fig.tight_layout()
    png = ruta_eq.parent / (ruta_eq.stem + "_curva.png")
    fig.savefig(png, dpi=140)
    print(f"\n  [OK] Grafica: {png}")
    grafica_tiempo(ruta_eq, filas, plt)


def grafica_tiempo(ruta_eq, filas, plt):
    """Nivel vs tiempo arriba y la escalera de frecuencias (escalones) abajo."""
    ruta_serie = Path(str(ruta_eq).replace("_equilibrios.csv", "_serie.csv"))
    if not ruta_serie.exists():
        return
    t, h, fref, fsal = [], [], [], []
    with open(ruta_serie, encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            try:
                t.append(float(r["t_s"]) / 60.0)
                h.append(float(r["nivel_cm"]))
                fref.append(float(r["f_ref_Hz"]))
                fsal.append(float(r["f_salida_Hz"]) if r["f_salida_Hz"] else float("nan"))
            except (ValueError, KeyError):
                continue
    if not t:
        return
    # instante final de cada escalon y su h_eq, para marcarlo sobre la curva
    fin = {}
    for ti, fi in zip(t, fref):
        fin[fi] = ti
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(12, 7), sharex=True,
                                   gridspec_kw={"height_ratios": [3, 1.3]})
    ax1.plot(t, h, color="#1f5fa8", lw=1, label="Nivel medido")
    primero = True
    for fq, heq, _, est in filas:
        if fq in fin:
            ax1.plot(fin[fq], heq, "o", color="#d62728", ms=6,
                     label="Altura de equilibrio (extrapolada / medida)" if primero else None)
            ax1.annotate(f"{fq:g} Hz", (fin[fq], heq), textcoords="offset points", xytext=(-4, 8),
                         ha="right", fontsize=8, color="#555555")
            primero = False
    ax1.set_ylabel("Altura [cm]")
    ax1.set_title("Mapeo de equilibrios: altura en el tiempo y escalones de frecuencia")
    ax1.grid(alpha=0.3)
    ax1.legend(fontsize=9, loc="upper left")
    ax2.step(t, fref, where="post", color="#ff7f0e", lw=1.8, label="Referencia (escalon)")
    ax2.plot(t, fsal, color="#7f7f7f", lw=0.8, alpha=0.8, label="Frecuencia de salida")
    ax2.set_ylabel("Frecuencia [Hz]")
    ax2.set_xlabel("Tiempo [min]")
    ax2.grid(alpha=0.3)
    ax2.legend(fontsize=9, loc="upper left")
    fig.tight_layout()
    png = ruta_eq.parent / (ruta_eq.stem + "_tiempo.png")
    fig.savefig(png, dpi=140)
    print(f"  [OK] Grafica en el tiempo: {png}")


# ---------------------------------------------------------------------------
#  4) Escalones desde 0 (para identificar un modelo de primer orden por frecuencia)
# ---------------------------------------------------------------------------
ESC_DEFECTO = {
    "esc_frecuencias": "24, 26, 28",
    "esc_h0_max": 1.5,        # cm: antes de cada escalon el tanque debe bajar de esto
    "esc_vaciado_max": 1500,  # s maximos esperando que se vacie
    "esc_base": 30,           # s de linea base con la bomba parada antes del escalon
    "esc_t_max": 2700,        # s maximos por escalon
}


def nivel_estable(tiempos, alturas, cfg):
    """Mismo criterio que el mapeo completo: pendiente pequena y mitades iguales."""
    t = tiempos[-1]
    k = next(i for i, ti in enumerate(tiempos) if ti >= t - cfg["mapa_ventana"])
    tv, hv = tiempos[k:], alturas[k:]
    deriva = deriva_cm_min(tv, hv)
    mitad = t - cfg["mapa_ventana"] / 2
    a1 = [h for ti, h in zip(tv, hv) if ti < mitad]
    a2 = [h for ti, h in zip(tv, hv) if ti >= mitad]
    dif = abs(sum(a2) / len(a2) - sum(a1) / len(a1)) if a1 and a2 else float("inf")
    return abs(deriva) <= cfg["mapa_deriva_max"] and dif <= cfg["mapa_dif_max"], deriva, dif


def un_escalon(planta, cfg, f, ruta, cola):
    """Vacia, toma linea base con la bomba parada y aplica el escalon 0 -> f hasta el equilibrio."""
    ts = float(cfg["mapa_ts"])
    fh = open(ruta, "w", newline="", encoding="utf-8")
    w = csv.writer(fh)
    w.writerow(["t_s", "fase", "f_ref_Hz", "f_salida_Hz", "corriente_A", "nivel_crudo", "nivel_cm"])
    estado = "ok"
    try:
        # 1) vaciado
        planta.parar()
        print(f"  Vaciando el tanque hasta < {cfg['esc_h0_max']} cm (bomba parada)...")
        t0 = planta.tiempo()
        tv, hv = [], []
        while True:
            planta.esperar(ts)
            t = planta.tiempo() - t0
            crudo, h = planta.nivel()
            tv.append(t)
            hv.append(h)
            if len(tv) % 15 == 0:
                print(f"     vaciando  t={t:5.0f} s  nivel={h:6.2f} cm")
            if t > 60 and h < cfg["esc_h0_max"] and t - tv[0] >= cfg["mapa_ventana"] and nivel_estable(tv, hv, cfg)[0]:
                break
            if t > 60 and h < cfg["esc_h0_max"] and t >= 240:
                break
            if t >= cfg["esc_vaciado_max"]:
                print(f"  [!] No bajo de {cfg['esc_h0_max']} cm; se arranca desde {h:.2f} cm.")
                break
            if not cola.empty() and cola.get().strip().lower() == "q":
                return "cancelado"
        # 2) linea base
        print(f"  Linea base {cfg['esc_base']} s...")
        tb = planta.tiempo()
        while planta.tiempo() - tb < cfg["esc_base"]:
            planta.esperar(ts)
            crudo, h = planta.nivel()
            w.writerow([round(planta.tiempo() - tb - cfg["esc_base"], 2), "base", 0, 0, "", crudo, round(h, 3)])
        # 3) escalon
        print(f"  ESCALON 0 -> {f:g} Hz")
        planta.frecuencia(f)
        planta.arrancar()
        te = planta.tiempo()
        tv, hv = [], []
        ultimo = -99
        ok = 0
        ultima_eval = 0
        while True:
            planta.esperar(ts)
            t = planta.tiempo() - te
            crudo, h = planta.nivel()
            med = planta.variador()
            w.writerow([round(t, 2), "escalon", f, med.get("f_out", ""), med.get("i_A", ""), crudo, round(h, 3)])
            tv.append(t)
            hv.append(h)
            if h >= cfg["nivel_max_cm"]:
                print(f"  [X] Nivel {h:.1f} cm >= {cfg['nivel_max_cm']} cm: se corta este escalon.")
                estado = "nivel_max"
                break
            if med and med["i_A"] > cfg["corriente_max_A"]:
                print(f"  [X] Corriente {med['i_A']:.2f} A: se corta.")
                estado = "sobrecorriente"
                break
            cmd = ""
            while not cola.empty():
                cmd = cola.get().strip().lower()
            if cmd == "s":
                print("  >> Escalon terminado a mano.")
                estado = "manual"
                break
            if cmd == "q":
                estado = "cancelado"
                break
            txt = ""
            if t >= cfg["mapa_t_min"] and t - ultima_eval >= 10 and t >= cfg["mapa_ventana"]:
                ultima_eval = t
                cumple, deriva, dif = nivel_estable(tv, hv, cfg)
                ok = ok + 1 if cumple else 0
                txt = f" | deriva {deriva:+.3f} cm/min | dif {dif:.2f} cm | estable {ok}/{cfg['mapa_confirmaciones']}"
                if ok >= cfg["mapa_confirmaciones"]:
                    break
            if t - ultimo >= 15:
                ultimo = t
                print(f"     f={f:g} Hz  t={t:6.0f} s  nivel={h:6.2f} cm{txt}")
            if t >= cfg["esc_t_max"]:
                estado = "timeout"
                break
    finally:
        planta.parar()
        fh.close()
    return estado


def graficar_escalones(rutas):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        print("  [!] Falta matplotlib: no se generan graficas.")
        return
    datos = []
    for r in rutas:
        t, h, fref = [], [], []
        with open(r, encoding="utf-8") as fh:
            for fila in csv.DictReader(fh):
                t.append(float(fila["t_s"]) / 60)
                h.append(float(fila["nivel_cm"]))
                fref.append(float(fila["f_ref_Hz"]))
        f = max(fref) if fref else 0
        datos.append((r, f, t, h, fref))
        fig, (a1, a2) = plt.subplots(2, 1, figsize=(10, 6), sharex=True, gridspec_kw={"height_ratios": [3, 1.2]})
        a1.plot(t, h, color="#1f5fa8", lw=1)
        a1.set_ylabel("Altura [cm]")
        a1.set_title(f"Respuesta al escalon 0 -> {f:g} Hz (desde tanque vacio)")
        a1.grid(alpha=0.3)
        a2.step(t, fref, where="post", color="#ff7f0e", lw=1.8)
        a2.set_ylabel("Frecuencia [Hz]")
        a2.set_xlabel("Tiempo [min]")
        a2.grid(alpha=0.3)
        fig.tight_layout()
        png = Path(r).with_suffix(".png")
        fig.savefig(png, dpi=140)
        plt.close(fig)
        print(f"  [OK] {png}")
    if len(datos) > 1:
        fig, ax = plt.subplots(figsize=(10, 5.5))
        for _, f, t, h, _ in datos:
            ax.plot(t, h, lw=1.2, label=f"{f:g} Hz")
        ax.axvline(0, color="#999999", lw=0.8, ls="--")
        ax.set_xlabel("Tiempo desde el escalon [min]")
        ax.set_ylabel("Altura [cm]")
        ax.set_title("Escalones desde 0: comparacion")
        ax.grid(alpha=0.3)
        ax.legend()
        fig.tight_layout()
        png = Path(rutas[0]).parent / f"escalones_comparacion_{datetime.now():%Y%m%d_%H%M%S}.png"
        fig.savefig(png, dpi=140)
        print(f"  [OK] {png}")


def escalones(cfg, sim=False):
    pe.titulo("ESCALONES DESDE 0" + ("  [SIMULACION]" if sim else ""))
    freqs = lista_frecuencias(cfg["esc_frecuencias"])
    print(f"  Frecuencias: {', '.join(f'{f:g}' for f in freqs)}")
    print(f"  Para cada una: vacia (< {cfg['esc_h0_max']} cm), toma {cfg['esc_base']} s de linea base y aplica")
    print("  el escalon hasta que el nivel quede estable (mismo criterio que el mapeo completo).")
    print(f"  Duracion estimada: {len(freqs) * 30 / 60:.1f} a {len(freqs) * 45 / 60:.1f} h. Valvula de salida FIJA.")
    if not sim:
        cfg["esc_frecuencias"] = pe.preguntar("Frecuencias", cfg["esc_frecuencias"])
        freqs = lista_frecuencias(cfg["esc_frecuencias"])
        pe.guardar_config(cfg)
        if not pe.si_no("Empezar", "s"):
            return []
    planta = PlantaSim(cfg) if sim else PlantaReal(cfg)
    if not planta.abrir():
        planta.cerrar()
        return []
    cola = queue.Queue()
    if not sim:
        threading.Thread(target=pe.hilo_teclado, args=(cola,), daemon=True).start()
        print("\n  Comandos (Enter):  s = dar por terminado el escalon actual   q = terminar todo\n")
    CARPETA_DATOS.mkdir(exist_ok=True)
    sello = datetime.now().strftime("%Y%m%d_%H%M%S") + ("_sim" if sim else "")
    rutas = []
    try:
        for i, f in enumerate(freqs, 1):
            print(f"\n  ===== Escalon {i}/{len(freqs)}: 0 -> {f:g} Hz =====")
            ruta = CARPETA_DATOS / f"escalon_{f:g}Hz_{sello}.csv"
            estado = un_escalon(planta, cfg, f, ruta, cola)
            rutas.append(ruta)
            print(f"  [OK] {ruta}  [{estado}]")
            if estado in ("cancelado", "sobrecorriente"):
                break
    except KeyboardInterrupt:
        print("\n  Interrumpido con Ctrl+C.")
    finally:
        planta.parar()
        planta.cerrar()
    if rutas:
        graficar_escalones([str(r) for r in rutas])
        print("\n  Para MATLAB: copia los escalon_*.csv a la carpeta de ident_escalones.m (subcarpeta datos).")
    return rutas


# ---------------------------------------------------------------------------
#  Explorar las entradas del PLC (para confirmar cual es el sensor de nivel)
# ---------------------------------------------------------------------------
# pycomm3 no conoce cuantas palabras ocupa cada slot y lee "I:s.p" como la palabra s+p
# del archivo de entradas. Por eso se recorre el archivo palabra por palabra (I:0.0, I:0.1, ...):
# la del modulo 1762-IF2OF2 (I:1.0 en RSLogix) aparece mas adelante, despues de las del CPU.
EXPLORAR = [f"I:0.{k}" for k in range(20)] + ["N7:0", "N7:1", "N7:2", "N7:3", "N7:4", "N7:5"]


def candidata(validas, minimo, maximo):
    """Entrada que mas cambia, solo entre las que tienen valores de una senal analogica
    4-20 mA (0..17000). Asi se descartan palabras de estado que saltan a -32768."""
    analog = [d for d in validas if d.startswith("I:") and minimo[d] >= 0 and maximo[d] <= 17000]
    pool = analog or validas
    return max(pool, key=lambda d: maximo[d] - minimo[d])


def explorar_entradas(cfg):
    pe.titulo("EXPLORAR ENTRADAS DEL PLC")
    plc = pe.conectar_plc(cfg)
    if not plc:
        return
    print("  Mueve tu mano (o una tabla) DEBAJO del sensor ultrasonico, acercandola y alejandola.")
    print("  La direccion que mas cambie se marca con <<< : esa es la del nivel.")
    print("  Ctrl+C para terminar.")
    time.sleep(3)
    existe, minimo, maximo, actual = {}, {}, {}, {}
    for d in EXPLORAR:
        try:
            v = pe.leer_plc(plc, d)
            existe[d] = isinstance(v, (int, float))
            if existe[d]:
                minimo[d] = maximo[d] = actual[d] = v
        except Exception:
            existe[d] = False
    validas = [d for d in EXPLORAR if existe[d]]
    if not validas:
        print("  [X] No pude leer ninguna direccion.")
        plc.close()
        return
    try:
        while True:
            for d in validas:
                try:
                    v = pe.leer_plc(plc, d)
                except Exception:
                    continue
                actual[d] = v
                minimo[d] = min(minimo[d], v)
                maximo[d] = max(maximo[d], v)
            rangos = {d: maximo[d] - minimo[d] for d in validas}
            top = candidata(validas, minimo, maximo)
            pe.limpiar_pantalla()
            print("  EXPLORAR ENTRADAS  -  " + datetime.now().strftime("%H:%M:%S") + "   (Ctrl+C para terminar)")
            print("  " + "-" * 66)
            print(f"   {'direccion':10} {'actual':>8} {'min':>8} {'max':>8} {'variacion':>10}   mA (si es 4-20)")
            for d in validas:
                v = actual[d]
                ma = ""
                if d.startswith("I:") and isinstance(v, int) and 3000 < v < 17000:
                    ma = f"{pe.crudo_a_mA(v, cfg['formato']):6.2f} mA"
                marca = "   <<< CAMBIA" if d == top and rangos[d] > 50 else ""
                print(f"   {d:10} {v:8} {minimo[d]:8} {maximo[d]:8} {rangos[d]:10}   {ma}{marca}")
            no = [d for d in EXPLORAR if not existe[d]]
            if no:
                print("\n   No existen en este PLC: " + ", ".join(no))
            print(f"\n   Direccion configurada ahora para el nivel: {cfg['nivel_dir']}")
            print("   (I:0.k aqui es la palabra k del archivo de entradas; en RSLogix el modulo se ve como I:1.x)")
            time.sleep(0.5)
    except KeyboardInterrupt:
        pass
    finally:
        plc.close()
    rangos = {d: maximo[d] - minimo[d] for d in validas}
    top = candidata(validas, minimo, maximo)
    print()
    if rangos[top] <= 50:
        print("  [!] Ninguna entrada cambio de forma clara. Mueve la mano mas cerca/lejos del sensor")
        print("      (no mas cerca de 15 cm de la cara del sensor) y repite.")
        return
    print(f"  La que mas cambio fue {top} (de {minimo[top]} a {maximo[top]}).")
    if top != cfg["nivel_dir"] and pe.si_no(f"Usar {top} como direccion del nivel", "s"):
        cfg["nivel_dir"] = top
        pe.guardar_config(cfg)
        print(f"  [OK] Guardado: nivel en {top}")
    elif top == cfg["nivel_dir"]:
        print("  [OK] Coincide con la direccion configurada.")


# ---------------------------------------------------------------------------
#  Configuracion del mapeo y menu
# ---------------------------------------------------------------------------
def configurar_mapa(cfg):
    pe.titulo("PARAMETROS DEL MAPEO")
    cfg["mapa_modo"] = pe.preguntar("Modo: rapido (~1 h) o completo (~3-4 h)", cfg["mapa_modo"]).lower()
    cfg["mapa_frecuencias"] = pe.preguntar("Frecuencias (inicio:fin:paso, separadas por comas)", cfg["mapa_frecuencias"])
    for clave, txt in [("mapa_t_min", "Tiempo minimo por punto [s]"),
                       ("mapa_t_max", "Tiempo maximo por punto [s]"),
                       ("mapa_ventana", "Ventana para medir la deriva [s]"),
                       ("mapa_deriva_max", "Deriva maxima para equilibrio [cm/min]"),
                       ("mapa_confirmaciones", "Evaluaciones seguidas que deben cumplir"),
                       ("lin_r2_min", "R^2 minimo del tramo lineal"),
                       ("lin_res_max", "Residuo maximo del tramo lineal [cm]")]:
        cfg[clave] = type(MAPA_DEFECTO[clave])(float(pe.preguntar(txt, cfg[clave])))
    cfg["mapa_vuelta"] = pe.si_no("Medir tambien bajando (histeresis)", "s" if cfg["mapa_vuelta"] else "n")
    pe.guardar_config(cfg)
    print("  [OK] Guardado.")


def ultimo_mapa():
    archivos = sorted(CARPETA_DATOS.glob("mapa_*_equilibrios.csv"))
    return archivos[-1] if archivos else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sim", action="store_true", help="probar con planta simulada")
    ap.add_argument("--analizar", help="analizar un archivo *_equilibrios.csv y salir")
    ap.add_argument("--explorar", action="store_true", help="ver en vivo las entradas del PLC")
    ap.add_argument("--escalones", action="store_true", help="escalones desde 0 (24, 26, 28 Hz)")
    args = ap.parse_args()
    cfg = cfg_completa()

    if args.explorar:
        explorar_entradas(cfg)
        input("\n  Enter para salir...")
        return
    if args.analizar:
        analizar(args.analizar, cfg)
        return
    if args.escalones:
        escalones(cfg, sim=args.sim)
        if not args.sim:
            input("\n  Enter para salir...")
        return
    if args.sim:
        ruta = mapear(cfg, sim=True)
        if ruta:
            analizar(ruta, cfg)
        return

    while True:
        pe.titulo("CURVA DE EQUILIBRIO  h vs f  -  PLANTA DE NIVEL")
        print(f"  PLC: {cfg['plc_ip'] or '(sin IP)'}  nivel: {cfg['nivel_dir']}  variador: {cfg['vfd_puerto'] or '(no)'}")
        print(f"  Calibracion: I = {cfg['cal_mA_por_cm']:.4f}*h + {cfg['cal_offset_mA']:.3f}")
        print(f"  Frecuencias: {cfg['mapa_frecuencias']}\n")
        print("   1) Verificar calibracion del sensor (cinta metrica)")
        print("   2) MAPEO AUTOMATICO hasta 40 Hz")
        print("   3) Analizar el ultimo mapeo (o uno anterior)")
        print("   4) Parametros del mapeo")
        print("   5) Configurar PLC / variador (igual que prueba_escalon)")
        print("   6) Explorar entradas del PLC (confirmar cual es el nivel)")
        print("   7) ESCALONES DESDE 0 (24, 26, 28 Hz) para identificar en MATLAB")
        print("   0) Salir")
        op = input("\n  Opcion: ").strip()
        if op == "1":
            verificar_calibracion(cfg)
        elif op == "2":
            ruta = mapear(cfg)
            if ruta:
                analizar(ruta, cfg)
        elif op == "3":
            defecto = ultimo_mapa()
            ruta = pe.preguntar("Archivo *_equilibrios.csv", str(defecto) if defecto else "")
            if ruta:
                analizar(ruta, cfg)
        elif op == "4":
            configurar_mapa(cfg)
        elif op == "5":
            pe.configurar(cfg)
        elif op == "6":
            explorar_entradas(cfg)
        elif op == "7":
            escalones(cfg)
        elif op == "0":
            break


if __name__ == "__main__":
    main()
