# -*- coding: utf-8 -*-
"""
registro_lazo.py - Registro del lazo cerrado de nivel desde el PLC MicroLogix 1100.

Lee por Ethernet (pycomm3, mismo metodo que mapa_equilibrio.py) las variables que
calcula la interrupcion STI del PLC y las guarda en un CSV, una fila por periodo.
Opcionalmente escribe una secuencia de referencias en N12:5 para que todos los
ensayos sean iguales y comparables con la simulacion (comparar_ensayo.m).

Direcciones leidas (ver ladder_control_sti.txt):
  F13:0 h [cm]   F13:1 f [Hz]   F13:2 r [cm]   F13:3 e [cm]
  F13:5 I del PI   F13:6 v del LQR   F13:7 u calculada   F13:8 u saturada [Hz]
  F13:25 Kc  F13:26 Ti  F13:28..30 K1 K2 K3
  N10:3 frecuencia leida del variador (Hz x 10)   N10:11 referencia enviada (Hz x 10)
  N12:5 referencia [cm]   B3:0/2 marcha   B3:0/9 controlador (0 = PI, 1 = LQR)

Uso (Windows, en esta carpeta):
  pip install pycomm3
  python registro_lazo.py                       solo registra (Ctrl+C para terminar)
  python registro_lazo.py --secuencia "15@0,17@300,13@1200,19@2100,22@3000" --duracion 3900
        escribe N12:5 = 15 cm al inicio, 17 cm a los 300 s, etc.
  python registro_lazo.py --ip 192.168.1.30 --nombre pi_escalones

El CSV queda en la carpeta datos/ con columnas:
  t_s, hora, marcha, controlador, r_cm, h_cm, f_Hz, u_Hz, u_calc_Hz, e_cm,
  I_PI, v_LQR, N10_3, N10_11, Kc, Ti, K1, K2, K3
"""
import argparse
import csv
import sys
import time
from datetime import datetime
from pathlib import Path

try:
    from pycomm3 import SLCDriver
except ImportError:
    print("Falta pycomm3. Ejecuta:  pip install pycomm3")
    sys.exit(1)

CARPETA = Path(__file__).resolve().parent / "datos"
ETIQUETAS = ["F13:0{9}", "F13:25{2}", "F13:28{3}", "N10:3", "N10:11", "N12:5", "B3:0/2", "B3:0/9"]


def leer(plc):
    t = plc.read(*ETIQUETAS)
    if any(x.error for x in t):
        raise IOError("; ".join(str(x.error) for x in t if x.error))
    v = {nombre: x.value for nombre, x in zip(ETIQUETAS, t)}
    f13 = v["F13:0{9}"]
    pi = v["F13:25{2}"]
    lq = v["F13:28{3}"]
    return dict(h=f13[0], f=f13[1], r=f13[2], e=f13[3], I=f13[5], v=f13[6], uc=f13[7], u=f13[8],
                Kc=pi[0], Ti=pi[1], K1=lq[0], K2=lq[1], K3=lq[2],
                n103=v["N10:3"], n1011=v["N10:11"], n125=v["N12:5"],
                marcha=int(bool(v["B3:0/2"])), lqr=int(bool(v["B3:0/9"])))


def secuencia(texto):
    pasos = []
    for item in texto.split(","):
        r, t = item.split("@")
        pasos.append((float(t), int(round(float(r)))))
    return sorted(pasos)


def main():
    ap = argparse.ArgumentParser(description="Registro del lazo cerrado de nivel")
    ap.add_argument("--ip", default="192.168.1.30", help="IP del PLC (por defecto 192.168.1.30)")
    ap.add_argument("--periodo", type=float, default=1.0, help="periodo de registro en s (1.0 = Ts)")
    ap.add_argument("--duracion", type=float, default=0, help="duracion en s (0 = hasta Ctrl+C)")
    ap.add_argument("--secuencia", default="", help='referencias "r@t,r@t,..." escritas en N12:5')
    ap.add_argument("--nombre", default="ensayo", help="prefijo del archivo CSV")
    a = ap.parse_args()

    pasos = secuencia(a.secuencia) if a.secuencia else []
    CARPETA.mkdir(exist_ok=True)
    archivo = CARPETA / f"{a.nombre}_{datetime.now():%Y%m%d_%H%M%S}.csv"
    cols = ["t_s", "hora", "marcha", "controlador", "r_cm", "h_cm", "f_Hz", "u_Hz", "u_calc_Hz", "e_cm",
            "I_PI", "v_LQR", "N10_3", "N10_11", "Kc", "Ti", "K1", "K2", "K3"]
    print(f"Conectando con el PLC {a.ip} ...")
    with SLCDriver(a.ip) as plc, open(archivo, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh); w.writerow(cols)
        print(f"Guardando en {archivo}\nCtrl+C para terminar.\n")
        print("   t[s]  marcha ctrl   r[cm]   h[cm]   u[Hz]   f[Hz]")
        t0 = time.perf_counter(); k = 0; ip = 0; errores = 0
        try:
            while True:
                t = time.perf_counter() - t0
                if a.duracion and t > a.duracion:
                    break
                while ip < len(pasos) and t >= pasos[ip][0]:
                    plc.write(("N12:5", pasos[ip][1]))
                    print(f"  >> referencia N12:5 = {pasos[ip][1]} cm")
                    ip += 1
                try:
                    d = leer(plc)
                except Exception as ex:          # se registra el fallo y se sigue
                    errores += 1
                    print(f"  [!] lectura fallida ({ex})")
                else:
                    ctrl = "LQR" if d["lqr"] else "PI"
                    w.writerow([f"{t:.2f}", datetime.now().strftime("%H:%M:%S"), d["marcha"], ctrl,
                                f"{d['r']:.3f}", f"{d['h']:.3f}", f"{d['f']:.2f}", f"{d['u']:.2f}",
                                f"{d['uc']:.3f}", f"{d['e']:.3f}", f"{d['I']:.4f}", f"{d['v']:.4f}",
                                d["n103"], d["n1011"], d["Kc"], d["Ti"], d["K1"], d["K2"], d["K3"]])
                    fh.flush()
                    if k % 5 == 0:
                        print(f"{t:7.0f}  {d['marcha']:5d}  {ctrl:4s} {d['r']:7.2f} {d['h']:7.2f}"
                              f" {d['u']:7.2f} {d['f']:7.2f}")
                k += 1
                espera = t0 + k*a.periodo - time.perf_counter()
                if espera > 0:
                    time.sleep(espera)
        except KeyboardInterrupt:
            pass
    print(f"\nListo: {k} muestras, {errores} lecturas fallidas. Archivo: {archivo}")


if __name__ == "__main__":
    main()
