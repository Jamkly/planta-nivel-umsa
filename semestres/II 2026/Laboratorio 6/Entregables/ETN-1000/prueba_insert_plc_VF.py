from datetime import datetime, timezone

import psycopg2
from pycomm3 import SLCDriver

PLC_IP = "192.168.1.30"
DIRECCION = "N10:11"     # frecuencia en décimas de Hz (N10:12 es copia)
TAG_ISA = "SC-101"       # variador registrado en dispositivos_campo
TIPO_VALOR = "MV"        # variable manipulada

DB_CONFIG = {
    "host": "localhost",
    "port": 5432,
    "dbname": "plantanivel",
    "user": "postgres",
    "password": "CONTRASEÑA DE LA BASE DA DATOS",
}

def s16(v):
    return v - 65536 if v > 32767 else v

# 1) Leer la frecuencia desde el PLC
with SLCDriver(PLC_IP, timeout=2) as plc:
    tag = plc.read(DIRECCION)

if tag is None or tag.error or tag.value is None:
    raise RuntimeError(f"Error leyendo {DIRECCION}: {getattr(tag, 'error', 'sin valor')}")

# 2) Convertir décimas de Hz -> Hz
frec_hz = s16(int(tag.value) & 0xFFFF) / 10
ts = datetime.now(timezone.utc)
print(f"Leído de {DIRECCION}: {tag.value} = frecuencia del variador: {frec_hz:.1f}[hz]")

# 3) Insertar en historico_telemetria
conn = psycopg2.connect(**DB_CONFIG)
try:
    with conn:
        with conn.cursor() as cur:
            cur.execute("SELECT id_disp FROM dispositivos_campo WHERE tag_isa = %s", (TAG_ISA,))
            fila = cur.fetchone()
            if fila is None:
                raise RuntimeError(f"No existe el dispositivo {TAG_ISA}: ejecuta primero el INSERT del paso 1.")
            id_disp = fila[0]

            cur.execute(
                """
                INSERT INTO historico_telemetria
                    (time_stamp, valor, tipo_valor, dispositivos_campo_id_disp)
                VALUES (%s, %s, %s, %s)
                """,
                (ts, frec_hz, TIPO_VALOR, id_disp),
            )
            filas = cur.rowcount

    print("Filas insertadas (rowcount):", filas)
    if filas == 0:
        print("El trigger descartó la fila: revisa registro_alertas.")
finally:
    conn.close()