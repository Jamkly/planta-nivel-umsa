import time
from pycomm3 import SLCDriver

IP = "192.168.1.30"
PERIODO = 0.3
LATIDO_S = 2.0
ARCHIVOS = ["N7", "N9", "N10", "N11", "N12", "F8", "B3"]
MAX_ELEM = 60

def hora_ms():
    t = time.time()
    return time.strftime("%H:%M:%S", time.localtime(t)) + f".{int((t % 1) * 1000):03d}"

def s16(v):
    return v - 65536 if v > 32767 else v

def tamano_archivo(plc, arch):
    n = 0
    for i in range(MAX_ELEM):
        r = plc.read(f"{arch}:{i}")
        if r.error:
            break
        n += 1
    return n

with SLCDriver(IP, timeout=2) as plc:
    print(f"{hora_ms()} | Conectado a {IP}. Detectando archivos...\n")
    tams = {}
    for a in ARCHIVOS:
        n = tamano_archivo(plc, a)
        if n:
            tams[a] = n
            print(f"  {a}: {n} elementos")
    if not tams:
        raise SystemExit("No se pudo leer ningun archivo.")
    print("\nMonitoreando cambios. Ctrl+C para salir.\n")
    previo = {}
    t_latido = 0
    try:
        while True:
            t0 = time.perf_counter()
            for a, n in tams.items():
                r = plc.read(f"{a}:0{{{n}}}")
                if r.error:
                    continue
                vals = r.value if isinstance(r.value, list) else [r.value]
                ant = previo.get(a)
                if ant:
                    for i, (x, y) in enumerate(zip(ant, vals)):
                        if x != y:
                            if a.startswith("F"):
                                print(f"{hora_ms()} | {a}:{i}  {x} -> {y}")
                            else:
                                y16 = y & 0xFFFF
                                print(f"{hora_ms()} | {a}:{i}  {x} -> {y}  "
                                      f"(0x{y16:04X}, /10 = {s16(y16)/10:.1f})")
                previo[a] = vals
            if time.time() - t_latido > LATIDO_S:
                print(f"{hora_ms()} | ... activo")
                t_latido = time.time()
            time.sleep(max(0, PERIODO - (time.perf_counter() - t0)))
    except KeyboardInterrupt:
        print("\nFin.")
