-- =====================================================================
-- auditoria_lab6.sql  -  Laboratorio 6 (ETN-1000)
-- Auditoria de insercion del middleware (tarea 39) y evidencia de latencia (tarea 41).
-- Ejecutar en pgAdmin / psql sobre la base plantanivel. SOLO LECTURA, salvo la
-- prueba de la seccion 8, que termina en ROLLBACK.
-- Ajuste la ventana de tiempo de la corrida a auditar en cada consulta
-- (por defecto: ultima hora).
-- =====================================================================

-- 1) Resumen por dispositivo y tipo en la ventana auditada --------------
SELECT dispositivos_campo_id_disp AS id_disp, tipo_valor,
       count(*)                         AS filas,
       min(time_stamp)                  AS primera,
       max(time_stamp)                  AS ultima,
       round(min(valor)::numeric, 3)    AS v_min,
       round(avg(valor)::numeric, 3)    AS v_prom,
       round(max(valor)::numeric, 3)    AS v_max
FROM historico_telemetria
WHERE time_stamp > now() - interval '1 hour'
GROUP BY 1, 2
ORDER BY 1, 2;

-- 2) DUPLICADOS: misma variable con el mismo instante (debe devolver 0 filas)
SELECT dispositivos_campo_id_disp AS id_disp, tipo_valor, time_stamp, count(*) AS repeticiones
FROM historico_telemetria
WHERE time_stamp > now() - interval '1 hour'
GROUP BY 1, 2, 3
HAVING count(*) > 1;

-- 3) TRUNCADOS / INCOMPLETOS: campos nulos o valores no finitos (debe devolver 0 filas)
SELECT id_lectura, time_stamp, valor, tipo_valor, dispositivos_campo_id_disp
FROM historico_telemetria
WHERE time_stamp > now() - interval '1 hour'
  AND (valor IS NULL OR time_stamp IS NULL OR tipo_valor IS NULL
       OR dispositivos_campo_id_disp IS NULL
       OR valor IN ('NaN'::float8, 'Infinity'::float8, '-Infinity'::float8));

-- 4) PERIODO REAL entre muestras consecutivas de cada variable ---------------
WITH d AS (
  SELECT dispositivos_campo_id_disp AS id_disp, tipo_valor, time_stamp,
         extract(epoch FROM time_stamp
                 - lag(time_stamp) OVER (PARTITION BY dispositivos_campo_id_disp, tipo_valor
                                         ORDER BY time_stamp)) AS dt_s
  FROM historico_telemetria
  WHERE time_stamp > now() - interval '1 hour'
)
SELECT id_disp, tipo_valor,
       count(dt_s)                                                  AS intervalos,
       round(avg(dt_s)::numeric, 3)                                 AS dt_medio_s,
       round((percentile_cont(0.95) WITHIN GROUP (ORDER BY dt_s))::numeric, 3) AS dt_p95_s,
       round(max(dt_s)::numeric, 3)                                 AS dt_max_s,
       count(*) FILTER (WHERE dt_s > 2.0)                           AS huecos_mayores_2s
FROM d
GROUP BY 1, 2
ORDER BY 1, 2;

-- 5) TASA DE INSERCION por minuto ---------------------------------------------
SELECT date_trunc('minute', time_stamp) AS minuto, count(*) AS filas
FROM historico_telemetria
WHERE time_stamp > now() - interval '1 hour'
GROUP BY 1
ORDER BY 1;

-- 6) ALARMAS generadas durante la corrida (lecturas descartadas por el trigger)
SELECT tipo_alarma, estado, count(*) AS alarmas, sum(ocurrencias) AS ocurrencias_totales
FROM registro_alertas
GROUP BY 1, 2
ORDER BY 1, 2;
-- Detalle: SELECT * FROM registro_alertas ORDER BY id_alarma DESC LIMIT 20;

-- 7) HORA LOCAL (Bolivia, UTC-4) para las capturas del informe -------------------
SELECT id_lectura,
       time_stamp AT TIME ZONE 'America/La_Paz' AS hora_local,
       time_stamp AT TIME ZONE 'UTC'            AS hora_utc,
       valor, tipo_valor, dispositivos_campo_id_disp
FROM historico_telemetria
ORDER BY id_lectura DESC
LIMIT 10;

-- 8) LATENCIA DE ESCRITURA incluyendo el trigger (no deja datos: termina en ROLLBACK)
--    Reemplace 1 por el id_disp de LT-101. "Execution Time" incluye el trigger.
BEGIN;
EXPLAIN (ANALYZE, TIMING ON)
INSERT INTO historico_telemetria (time_stamp, valor, tipo_valor, dispositivos_campo_id_disp)
VALUES (now(), 17.5, 'PV', 1);
ROLLBACK;

-- 9) (Opcional) Indice para consultas por variable y tiempo ----------------------
-- CREATE INDEX IF NOT EXISTS idx_hist_disp_tipo_tiempo
--   ON historico_telemetria (dispositivos_campo_id_disp, tipo_valor, time_stamp DESC);

-- 10) (Opcional, cambia el esquema: consultarlo con el grupo antes de ejecutar)
--     Impide fisicamente duplicados si el middleware se lanza dos veces.
-- CREATE UNIQUE INDEX IF NOT EXISTS uq_hist_variable_instante
--   ON historico_telemetria (dispositivos_campo_id_disp, tipo_valor, time_stamp);

-- 11) Cuadre middleware <-> base de datos: el numero de filas de la ventana debe
--     coincidir con "guardadas" de resumen_corrida.json
SELECT count(*) AS filas_en_bd
FROM historico_telemetria
WHERE time_stamp BETWEEN timestamptz '2026-12-16 00:00:00-04'   -- <- inicio de la corrida
                     AND timestamptz '2026-12-16 23:59:59-04';  -- <- fin de la corrida
