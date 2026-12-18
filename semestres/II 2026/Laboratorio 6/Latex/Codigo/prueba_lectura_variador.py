from pycomm3 import SLCDriver

IP = "192.168.1.30"
TAG = "N10:11"     # frecuencia en decimas de Hz (N10:12 es copia)

def s16(v):
    return v - 65536 if v > 32767 else v

try:
    with SLCDriver(IP, timeout=2) as plc:
        r = plc.read(TAG)
        if r.error:
            print(f"Error de lectura: {r.error}")
        else:
            hz = s16(r.value & 0xFFFF) / 10
            print(f"frecuencia del variador: {hz:.1f}[hz]")
except Exception as e:
    print(f"No se pudo conectar al PLC: {e}")
