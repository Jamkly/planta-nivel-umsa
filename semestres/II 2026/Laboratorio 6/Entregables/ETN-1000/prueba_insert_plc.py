from datetime import datetime, timezone

import psycopg2
from pycomm3 import SLCDriver

PLC_IP = "192.168.1.30"
DIRECCION = "I:0.6"
ID_DISP = 1          # id_disp de LT-101
TIPO_VALOR = "PV"

DB_CONFIG = {
    "host": "localhost",
    "port": 5432,
    "dbname": "plantanivel",
    "user": "postgres",
    "password": "CONTRASEÑA DE LA BASE DA DATOS",
}

# 1) Leer el sensor desde el PLC
with SLCDriver(PLC_IP) as plc:
    tag = plc.read(DIRECCION)

if tag is None or tag.error or tag.value is None:
    raise RuntimeError(f"Error leyendo {DIRECCION}: {getattr(tag, 'error', 'sin valor')}")

# 2) Convertir cuentas -> mA -> cm (calibración del Laboratorio 4)
cuentas = float(tag.value)
ma = 4 + 16 * (cuentas - 3277) / (16384 - 3277)
nivel_cm = (ma - 3.415) / 0.3788
ts = datetime.now(timezone.utc)
print(f"Leído de {DIRECCION}: {cuentas:.0f} cuentas = {ma:.2f} mA = {nivel_cm:.2f} cm")

# 3) Insertar en historico_telemetria
conn = psycopg2.connect(**DB_CONFIG)
try:
    with conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                INSERT INTO historico_telemetria
                    (time_stamp, valor, tipo_valor, dispositivos_campo_id_disp)
                VALUES (%s, %s, %s, %s)
                """,
                (ts, nivel_cm, TIPO_VALOR, ID_DISP),
            )
            filas = cur.rowcount

    print("Filas insertadas (rowcount):", filas)
    if filas == 0:
        print("El trigger descartó la fila: revisa registro_alertas.")
finally:
    conn.close()