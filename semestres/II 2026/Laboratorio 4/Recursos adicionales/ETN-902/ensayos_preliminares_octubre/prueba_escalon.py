# -*- coding: utf-8 -*-
"""
prueba_escalon.py  -  Laboratorio 4, planta de nivel (ETN-902 / ETN-1034)

Graba en un CSV, cada Ts segundos:
  - el NIVEL, leido del PLC MicroLogix 1100 por Ethernet (EtherNet/IP).
    SOLO LECTURA: el script nunca escribe nada en el PLC.
  - la FRECUENCIA, tension y corriente del variador PowerFlex 4M por
    Modbus RTU (RS-485), y los escalones que tu ordenas desde el teclado.

No necesita RSLogix, RSLinx ni la maquina virtual.

Uso:  python prueba_escalon.py   (o doble clic en INICIAR_PRUEBA.bat)
"""

import csv
import json
import os
import queue
import sys
import threading
import time
from datetime import datetime
from pathlib import Path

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
    "vfd_puerto": "COM3",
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
REG_P101 = 31           # P101 volt placa (manual: decimal 39 = P109, por lo tanto P101 = 31)
REG_P102 = 32           # P102 Hz placa
REG_P109 = 39           # tiempo de aceleracion 1  (x0.1 s)
REG_P110 = 40           # tiempo de desaceleracion 1 (x0.1 s)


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
        p101, p102 = v.leer(REG_P101, 2)
        print(f"  [OK] Variador responde: P101 (volt placa) = {p101} V, P102 (Hz placa) = {p102} Hz")
        if not (100 <= p101 <= 460 and 40 <= p102 <= 70):
            print("  [!] Esos valores no parecen de un motor. Revisa 'vfd_offset' en Configurar (0 o -1).")
    except Exception as e:
        print(f"  [X] El variador no responde: {e}")
        print("      Revisa baudios (C302), nodo (C303; de fabrica es 100) y prueba invertir los hilos A/B.")
        v.cerrar()
        return None
    return v


# ---------------------------------------------------------------------------
#  1) Buscar el PLC
# ---------------------------------------------------------------------------
def buscar_plc(cfg):
    titulo("BUSCAR EL PLC EN LA RED")
    print("  Buscando equipos EtherNet/IP (unos segundos)...")
    try:
        equipos = CIPDriver.discover()
    except Exception as e:
        equipos = []
        print(f"  [!] Error buscando: {e}")
    if not equipos:
        print("  No se encontro ningun equipo. Revisa el cable y la IP de tu laptop.")
        print("  La IP del PLC tambien se ve en su pantallita (menu de configuracion Ethernet)")
        print("  o en la configuracion de comunicacion del PanelView.")
        return
    for i, e in enumerate(equipos, 1):
        print(f"   {i}) {e.get('ip_address', '?'):16}  {e.get('product_name', '?')}")
    sel = preguntar("Numero del MicroLogix 1100 (Enter para no elegir)", "")
    if sel.isdigit() and 1 <= int(sel) <= len(equipos):
        cfg["plc_ip"] = equipos[int(sel) - 1].get("ip_address", "")
        guardar_config(cfg)
        print(f"  [OK] IP guardada: {cfg['plc_ip']}")


# ---------------------------------------------------------------------------
#  2) Configurar
# ---------------------------------------------------------------------------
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


# ---------------------------------------------------------------------------
#  3) Explorar direcciones del PLC
# ---------------------------------------------------------------------------
CANDIDATOS = ["I:0.4", "I:0.5", "I:1.0", "I:1.1", "I:1.2", "I:1.3",
              "N7:0{20}", "F8:0{10}", "N10:0{10}", "N11:0{10}"]


def explorar(cfg):
    plc = conectar_plc(cfg)
    if not plc:
        return
    print()
    print("  Pon una tabla o tu mano DEBAJO del sensor ultrasonico, a distintas alturas.")
    print("  La direccion cuyo valor cambie (marcada con *) es la del nivel.")
    print("  Ctrl+C para volver al menu.")
    time.sleep(3)
    iniciales = {}
    try:
        while True:
            filas = []
            for cand in CANDIDATOS:
                base = cand.split("{")[0]
                try:
                    val = leer_plc(plc, cand)
                except Exception:
                    filas.append((base, "no existe en este PLC", ""))
                    continue
                valores = val if isinstance(val, list) else [val]
                tipo, num, elem = (base[0], base.split(":")[0][1:], base.split(":")[1])
                for i, v in enumerate(valores):
                    if isinstance(val, list):
                        nombre = f"{base.split(':')[0]}:{int(elem) + i}"
                    else:
                        nombre = base
                    marca = ""
                    if nombre in iniciales and v != iniciales[nombre]:
                        marca = "*"
                    iniciales.setdefault(nombre, v)
                    extra = ""
                    if nombre.startswith("I:") and isinstance(v, int) and 0 < v < 33000:
                        extra = f"  ~ {crudo_a_mA(v, cfg['formato']):.2f} mA si es 4-20 mA"
                    filas.append((nombre, v, marca + extra))
            limpiar_pantalla()
            print("  EXPLORAR PLC  -  " + datetime.now().strftime("%H:%M:%S") + "   (Ctrl+C para salir)")
            print("  " + "-" * 60)
            for nombre, v, nota in filas:
                print(f"   {nombre:10} {str(v):>12}   {nota}")
            time.sleep(1.0)
    except KeyboardInterrupt:
        pass
    finally:
        plc.close()
    nueva = preguntar("Direccion del nivel que encontraste (Enter para dejar " + cfg["nivel_dir"] + ")", "")
    if nueva:
        cfg["nivel_dir"] = nueva
        guardar_config(cfg)
        print(f"  [OK] Direccion del nivel guardada: {nueva}")


# ---------------------------------------------------------------------------
#  4) Calibrar con la cinta metrica
# ---------------------------------------------------------------------------
def promedio_mA(plc, cfg, n=10):
    vals = []
    for _ in range(n):
        vals.append(crudo_a_mA(leer_plc(plc, cfg["nivel_dir"]), cfg["formato"]))
        time.sleep(0.2)
    return sum(vals) / len(vals)


def calibrar(cfg):
    titulo("CALIBRAR NIVEL CON LA CINTA METRICA (2 puntos)")
    if not cfg["nivel_dir"].upper().startswith("I:"):
        print("  La direccion del nivel no es una entrada analogica cruda (I:x.y).")
        print("  Si el PLC ya entrega centimetros, no hace falta calibrar.")
        return
    plc = conectar_plc(cfg)
    if not plc:
        return
    try:
        print(f"  Calibracion actual: I = {cfg['cal_mA_por_cm']:.4f}*h + {cfg['cal_offset_mA']:.3f}")
        h1 = float(preguntar("Punto 1: nivel medido con la cinta [cm]"))
        i1 = promedio_mA(plc, cfg)
        print(f"     lectura: {i1:.3f} mA")
        print("  Cambia el nivel al menos 8 cm (llenando o vaciando) y espera que se calme.")
        h2 = float(preguntar("Punto 2: nivel medido con la cinta [cm]"))
        i2 = promedio_mA(plc, cfg)
        print(f"     lectura: {i2:.3f} mA")
        if abs(h2 - h1) < 3:
            print("  [X] Los dos niveles estan muy cerca. Repite con mas diferencia.")
            return
        m = (i2 - i1) / (h2 - h1)
        b = i1 - m * h1
        print(f"  Nueva calibracion: I = {m:.4f}*h + {b:.3f}")
        if si_no("Guardarla"):
            cfg["cal_mA_por_cm"], cfg["cal_offset_mA"] = m, b
            guardar_config(cfg)
            print("  [OK] Guardada.")
    except ValueError:
        print("  [X] Escribe solo numeros (usa punto decimal).")
    finally:
        plc.close()


# ---------------------------------------------------------------------------
#  5) PRUEBA ESCALON
# ---------------------------------------------------------------------------
def hilo_teclado(cola):
    while True:
        try:
            cola.put(input())
        except EOFError:
            break


def prueba(cfg):
    titulo("PRUEBA ESCALON")
    plc = conectar_plc(cfg)
    if not plc:
        return
    try:
        leer_plc(plc, cfg["nivel_dir"])
        print(f"  [OK] PLC conectado, leyendo el nivel en {cfg['nivel_dir']}")
    except Exception as e:
        print(f"  [X] No pude leer {cfg['nivel_dir']}: {e}. Usa la opcion 3 (Explorar).")
        plc.close()
        return

    vfd = conectar_variador(cfg)
    if not vfd:
        if not si_no("Seguir SIN variador? (tendras que anotar los escalones con 'm')", "n"):
            plc.close()
            return

    rampas_originales = None
    if vfd and si_no("Poner rampas de 2 s (P109/P110) para que el escalon sea limpio?", "s"):
        try:
            rampas_originales = vfd.leer(REG_P109, 2)
            if all(0 <= r <= 6000 for r in rampas_originales):
                vfd.escribir(REG_P109, 20)
                vfd.escribir(REG_P110, 20)
                print(f"  [OK] Rampas: antes {rampas_originales[0]/10:.1f} s / {rampas_originales[1]/10:.1f} s -> ahora 2.0 s"
                      " (se restauran al salir)")
            else:
                print("  [!] Valores raros en P109/P110, no los toco.")
                rampas_originales = None
        except Exception as e:
            print(f"  [!] No pude cambiar las rampas: {e}")
            rampas_originales = None

    CARPETA_DATOS.mkdir(exist_ok=True)
    nombre = CARPETA_DATOS / f"L4_escalon_{datetime.now():%Y%m%d_%H%M%S}.csv"
    f = open(nombre, "w", newline="", encoding="utf-8")
    w = csv.writer(f)
    w.writerow(["t_s", "fecha_hora", "f_ref_Hz", "f_salida_Hz", "f_comando_Hz",
                "tension_salida_V", "corriente_A", "nivel_crudo", "nivel_mA", "nivel_cm", "evento"])

    print()
    print("  GRABANDO en " + str(nombre))
    print("  Escribe un comando y presiona Enter:")
    print("     a        arrancar el motor")
    print("     30       (cualquier numero) cambiar la frecuencia a esos Hz  <- ESCALON")
    print("     p        parar el motor")
    print("     m texto  dejar una marca en el CSV (ej. 'm valvula 50%')")
    print("     q        terminar y guardar")
    print(f"  Paro automatico si nivel > {cfg['nivel_max_cm']} cm o corriente > {cfg['corriente_max_A']} A.")
    print()

    cola = queue.Queue()
    threading.Thread(target=hilo_teclado, args=(cola,), daemon=True).start()

    ts = float(cfg["ts"])
    t0 = time.perf_counter()
    proxima = t0
    f_ref = None
    fallas_plc = 0
    sobrecorriente = 0
    ultimo_print = 0.0
    filas = 0
    seguir = True

    def parar_motor(motivo):
        nonlocal f_ref
        if vfd:
            try:
                vfd.parar()
            except Exception as e:
                print(f"  [X] No pude parar por Modbus ({e}). USA EL PARO FISICO.")
        return motivo

    try:
        while seguir:
            evento = ""
            # --- comandos del teclado ---
            while not cola.empty():
                cmd = cola.get().strip()
                if not cmd:
                    continue
                low = cmd.lower()
                try:
                    if low == "q":
                        seguir = False
                        evento += "fin;"
                    elif low == "a":
                        if vfd:
                            vfd.arrancar()
                        evento += "arranque;"
                        print("  >> ARRANQUE")
                    elif low == "p":
                        evento += parar_motor("paro;")
                        print("  >> PARO")
                    elif low.startswith("m"):
                        evento += "marca:" + cmd[1:].strip().replace(",", " ") + ";"
                        print("  >> marca guardada")
                    else:
                        hz = float(cmd.replace(",", "."))
                        if hz < 0 or hz > cfg["frec_max_Hz"]:
                            print(f"  [!] Rechazado: fuera de 0..{cfg['frec_max_Hz']} Hz")
                        else:
                            if vfd:
                                vfd.referencia(hz)
                            evento += f"escalon:{f_ref}->{hz}Hz;"
                            f_ref = hz
                            print(f"  >> REFERENCIA {hz} Hz")
                except ValueError:
                    print("  [?] Comando no reconocido")
                except Exception as e:
                    print(f"  [X] Error enviando el comando: {e}")

            # --- espera al siguiente instante de muestreo ---
            ahora = time.perf_counter()
            if ahora < proxima:
                time.sleep(min(proxima - ahora, 0.05))
                if evento:
                    pass
                else:
                    continue
            proxima += ts
            if proxima < time.perf_counter():          # si nos atrasamos, no acumular
                proxima = time.perf_counter() + ts
            t = time.perf_counter() - t0

            # --- nivel (PLC) ---
            crudo = mA = cm = None
            try:
                crudo = leer_plc(plc, cfg["nivel_dir"])
                if cfg["nivel_dir"].upper().startswith("I:"):
                    mA = crudo_a_mA(crudo, cfg["formato"])
                    cm = mA_a_cm(mA, cfg)
                else:
                    cm = float(crudo)
                fallas_plc = 0
            except Exception as e:
                fallas_plc += 1
                if fallas_plc == 5:
                    evento += parar_motor("PARO_AUTO_sin_lectura_PLC;")
                    print(f"  [X] 5 lecturas fallidas del PLC ({e}). Motor detenido por seguridad.")

            # --- variador ---
            med = {}
            if vfd:
                try:
                    med = vfd.mediciones()
                except Exception:
                    med = {}

            # --- seguridad ---
            if cm is not None and cm >= cfg["nivel_max_cm"] and "PARO_AUTO_nivel" not in evento:
                evento += parar_motor("PARO_AUTO_nivel;")
                print(f"  [X] Nivel {cm:.1f} cm >= {cfg['nivel_max_cm']} cm: MOTOR DETENIDO")
            if med.get("i_A") is not None and med["i_A"] > cfg["corriente_max_A"]:
                sobrecorriente += 1
                if sobrecorriente == 3:
                    evento += parar_motor("PARO_AUTO_corriente;")
                    print(f"  [X] Corriente {med['i_A']:.2f} A: MOTOR DETENIDO")
            else:
                sobrecorriente = 0

            # --- guardar fila ---
            def r(x, n):
                return "" if x is None else round(x, n)
            w.writerow([round(t, 3), datetime.now().isoformat(timespec="milliseconds"),
                        "" if f_ref is None else f_ref,
                        r(med.get("f_out"), 1), r(med.get("f_cmd"), 1),
                        r(med.get("v_out"), 1), r(med.get("i_A"), 2),
                        "" if crudo is None else crudo, r(mA, 3), r(cm, 2), evento])
            f.flush()
            filas += 1

            if t - ultimo_print >= 2.0:
                ultimo_print = t
                txt_n = "---" if cm is None else f"{cm:5.1f} cm"
                txt_f = "" if not med else f"| f={med['f_out']:4.1f} Hz | I={med['i_A']:4.2f} A "
                print(f"  t={t:7.1f} s {txt_f}| nivel={txt_n}")
    except KeyboardInterrupt:
        print("\n  Interrumpido con Ctrl+C.")
    finally:
        f.close()
        if vfd:
            if si_no("Detener el motor ahora?", "s"):
                parar_motor("")
            if rampas_originales:
                try:
                    vfd.escribir(REG_P109, rampas_originales[0])
                    vfd.escribir(REG_P110, rampas_originales[1])
                    print("  [OK] Rampas P109/P110 restauradas.")
                except Exception as e:
                    print(f"  [!] No pude restaurar las rampas ({e}). Ponlas a mano: "
                          f"P109={rampas_originales[0]/10:.1f} s, P110={rampas_originales[1]/10:.1f} s")
            vfd.cerrar()
        plc.close()

    print()
    print(f"  [OK] {filas} muestras guardadas en:")
    print(f"       {nombre}")
    graficar(nombre)


def graficar(nombre):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        return
    t, n, fo = [], [], []
    with open(nombre, encoding="utf-8") as fh:
        for fila in csv.DictReader(fh):
            if fila["nivel_cm"]:
                t.append(float(fila["t_s"]))
                n.append(float(fila["nivel_cm"]))
                fo.append(float(fila["f_salida_Hz"]) if fila["f_salida_Hz"] else float("nan"))
    if not t:
        return
    fig, ax1 = plt.subplots(figsize=(10, 5))
    ax1.plot(t, n, color="tab:blue", label="Nivel [cm]")
    ax1.set_xlabel("Tiempo [s]")
    ax1.set_ylabel("Nivel [cm]", color="tab:blue")
    ax1.grid(alpha=0.3)
    ax2 = ax1.twinx()
    ax2.step(t, fo, where="post", color="tab:orange", label="Frecuencia [Hz]")
    ax2.set_ylabel("Frecuencia [Hz]", color="tab:orange")
    plt.title("Prueba escalon - planta de nivel")
    png = nombre.with_suffix(".png")
    fig.tight_layout()
    fig.savefig(png, dpi=130)
    print(f"  [OK] Grafica rapida: {png}")


# ---------------------------------------------------------------------------
#  Menu
# ---------------------------------------------------------------------------
def main():
    cfg = cargar_config()
    while True:
        titulo("PRUEBA ESCALON - PLANTA DE NIVEL (Lab 4)")
        print(f"  PLC: {cfg['plc_ip'] or '(sin IP)'}   nivel en: {cfg['nivel_dir']}   "
              f"variador: {cfg['vfd_puerto'] or '(no)'}   Ts: {cfg['ts']} s")
        print()
        print("   1) Buscar el PLC en la red")
        print("   2) Configurar")
        print("   3) Explorar el PLC (encontrar donde esta el nivel)")
        print("   4) Calibrar el nivel con la cinta metrica")
        print("   5) PRUEBA ESCALON (graba el CSV)")
        print("   0) Salir")
        op = input("\n  Opcion: ").strip()
        if op == "1":
            buscar_plc(cfg)
        elif op == "2":
            configurar(cfg)
        elif op == "3":
            explorar(cfg)
        elif op == "4":
            calibrar(cfg)
        elif op == "5":
            prueba(cfg)
        elif op == "0":
            break


if __name__ == "__main__":
    main()
