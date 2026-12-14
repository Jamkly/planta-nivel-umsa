-- =====================================================================
-- LAB 5 (ETN-1000) - Datos maestros, calentador y catálogo de alarmas
-- Ejecutar después de estructura_telemetria.sql y datosmaestros.sql
-- =====================================================================
BEGIN;

-- 1. Alinear instrumentos con la planta real
UPDATE dispositivos_campo SET nombre_disp='Sensor ultrasónico de nivel',
  fabricante='Allen-Bradley', codigo='873P-DCAC1S-D5', unidad='cm' WHERE tag_isa='LT-101';
UPDATE dispositivos_campo SET nombre_disp='Caudalímetro (solo indicación)',
  fabricante='Burkert', codigo='Type 8035', unidad='L/s' WHERE tag_isa='FT-101';
UPDATE dispositivos_campo SET tag_isa='SC-101', nombre_disp='Variador de frecuencia',
  fabricante='Allen-Bradley', codigo='PowerFlex 4M', unidad='Hz' WHERE tag_isa='FCV-101';
UPDATE dispositivos_campo SET tag_isa='P-101', nombre_disp='Motor-bomba centrífuga',
  fabricante='Pentax', codigo='CMT 100/00', unidad='Hz' WHERE tag_isa='PUMP-101';

-- 2. Instrumentos faltantes (incluye temperatura y calentador)
INSERT INTO dispositivos_campo
  (tag_isa,nombre_disp,estado_disp,fabricante,codigo,unidad,tipo_disp,planta_id_planta)
SELECT v.tag, v.nom, 'OPERATIVO', v.fab, v.cod, v.uni, v.tipo, p.id_planta
FROM (VALUES
 ('PT-101','Transmisor de presión hidrostática','Endress+Hauser','Cerabar T-PMC131','mbar','SENSOR'),
 ('IT-101','Corriente del motor','Allen-Bradley','PowerFlex d003','A','SENSOR'),
 ('LSH-101','Interruptor de nivel alto','Endress+Hauser','FTL20-0024','0/1','SENSOR'),
 ('TT-101','Temperatura del agua (RTD Pt100)','Endress+Hauser','TST487','°C','SENSOR'),
 ('EH-101','Calentador eléctrico','Por confirmar','Por confirmar','0/1','ACTUADOR')
) AS v(tag,nom,fab,cod,uni,tipo)
CROSS JOIN (SELECT id_planta FROM planta WHERE nombre_planta='Planta de Nivel ETN-1000') p
ON CONFLICT (tag_isa) DO NOTHING;

INSERT INTO sensores (dispositivos_campo_id_disp, rango_min, rango_max)
SELECT d.id_disp, v.mn, v.mx
FROM (VALUES ('LT-101',0.0,36.5),('FT-101',0.0,1.5),('PT-101',0.0,200.0),
             ('IT-101',0.0,8.0),('LSH-101',0.0,1.0),('TT-101',-50.0,300.0)) AS v(tag,mn,mx)
JOIN dispositivos_campo d ON d.tag_isa=v.tag
ON CONFLICT (dispositivos_campo_id_disp)
DO UPDATE SET rango_min=EXCLUDED.rango_min, rango_max=EXCLUDED.rango_max;

INSERT INTO actuadores (dispositivos_campo_id_disp, tiempo_funcionamiento, estado_accionamiento)
SELECT id_disp, 0, 0 FROM dispositivos_campo WHERE tag_isa='EH-101'
ON CONFLICT DO NOTHING;
UPDATE actuadores SET tiempo_funcionamiento=0, estado_accionamiento=0
 WHERE dispositivos_campo_id_disp IN
   (SELECT id_disp FROM dispositivos_campo WHERE tag_isa IN ('SC-101','P-101'));

-- 3. Límites: falla de señal (BADPV), LL/L/H/HH y banda muerta
DROP TABLE IF EXISTS limites_seguridad;
CREATE TABLE limites_seguridad (
  dispositivos_campo_id_disp INTEGER PRIMARY KEY
    REFERENCES dispositivos_campo(id_disp) ON DELETE RESTRICT ON UPDATE CASCADE,
  falla_min   DOUBLE PRECISION NOT NULL,
  lim_ll      DOUBLE PRECISION NOT NULL,
  lim_l       DOUBLE PRECISION,
  lim_h       DOUBLE PRECISION,
  lim_hh      DOUBLE PRECISION NOT NULL,
  falla_max   DOUBLE PRECISION NOT NULL,
  banda_muerta DOUBLE PRECISION NOT NULL DEFAULT 0 CHECK (banda_muerta >= 0),
  validado    BOOLEAN NOT NULL DEFAULT FALSE,
  justificacion VARCHAR(200) NOT NULL,
  CONSTRAINT chk_orden_limites CHECK (falla_min <= lim_ll AND lim_ll < lim_hh AND lim_hh <= falla_max)
);

INSERT INTO limites_seguridad
SELECT d.id_disp, v.fmin, v.ll, v.l::float8, v.h::float8, v.hh, v.fmax, v.db, v.val, v.just
FROM (VALUES
 ('LT-101', -5.08,-1.0, NULL, 30.0, 33.0, 47.98, 0.5, TRUE,  'HH: paro a 33 cm. Falla: NE43 (3.6 y 21 mA) con calibración Lab 4'),
 ('PT-101', -5.0, -1.0, NULL, 24.5, 27.5, 212.5, 0.5, TRUE,  '24.5 y 27.5 mbar equivalen a 30 y 33 cm. Falla: NE43'),
 ('SC-101',  0.0,  0.0, NULL, NULL, 40.0, 50.0,  0.0, TRUE,  'Máximo aprobado 40 Hz; el variador admite 50 Hz'),
 ('P-101',   0.0,  0.0, NULL, NULL, 40.0, 50.0,  0.0, TRUE,  'Misma frecuencia del variador'),
 ('IT-101',  0.0,  0.0, NULL, 3.4,  4.0,  8.0,   0.1, TRUE,  'H: nominal 3.4 A. HH: paro a 4 A'),
 ('FT-101',  0.0,  0.0, NULL, NULL, 1.5,  3.0,   0.05,FALSE, 'HH: placa 90 L/min'),
 ('LSH-101', 0.0,  0.0, NULL, NULL, 0.5,  1.0,   0.0, FALSE, '1 = nivel alto. Verificar polaridad'),
 ('TT-101', -50.0, 0.0, NULL, 45.0, 55.0, 300.0, 1.0, FALSE, 'PROVISIONAL: tubería PVC (máx. 60 °C). Falla: rango del Pt100'),
 ('EH-101',  0.0,  0.0, NULL, NULL, 1.0,  1.0,   0.0, FALSE, 'Orden del calentador: 0 apagado, 1 encendido')
) AS v(tag,fmin,ll,l,h,hh,fmax,db,val,just)
JOIN dispositivos_campo d ON d.tag_isa=v.tag;

-- 4. Ciclo de vida de la alarma (ISA-18.2), en 3FN
--    tipo_alarma guarda la clase; la prioridad y la descripción se derivan
--    en la vista v_alarmas (no se almacenan).
ALTER TABLE registro_alertas
  DROP COLUMN IF EXISTS clase_alarma,
  DROP COLUMN IF EXISTS prioridad;
ALTER TABLE registro_alertas
  ADD COLUMN IF NOT EXISTS ocurrencias INTEGER NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS time_ultima TIMESTAMPTZ(3),
  ADD COLUMN IF NOT EXISTS time_retorno TIMESTAMPTZ(3),
  ADD COLUMN IF NOT EXISTS time_reconocimiento TIMESTAMPTZ(3),
  ADD COLUMN IF NOT EXISTS reconocida_por VARCHAR(20)
      REFERENCES operadores(matricula) ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TABLE registro_alertas
  DROP CONSTRAINT IF EXISTS chk_alarma_estado,
  DROP CONSTRAINT IF EXISTS chk_alarma_tipo;
ALTER TABLE registro_alertas
  ADD CONSTRAINT chk_alarma_estado CHECK (estado IN
    ('ACTIVA_NO_RECONOCIDA','ACTIVA_RECONOCIDA','RETORNO_NO_RECONOCIDO','NORMAL')) NOT VALID,
  ADD CONSTRAINT chk_alarma_tipo CHECK (tipo_alarma IN
    ('LL','L','H','HH','BADPV','INTERLOCK','SISTEMA')) NOT VALID;

-- Una sola alarma ACTIVA por dispositivo y tipo (una fila por episodio)
DROP INDEX IF EXISTS uq_alarma_abierta;
CREATE UNIQUE INDEX uq_alarma_abierta
  ON registro_alertas (dispositivos_campo_id_disp, tipo_alarma)
  WHERE estado IN ('ACTIVA_NO_RECONOCIDA','ACTIVA_RECONOCIDA');

CREATE OR REPLACE VIEW v_alarmas AS
SELECT a.id_alarma, d.tag_isa, d.nombre_disp, a.tipo_alarma,
       CASE WHEN a.tipo_alarma IN ('LL','HH','INTERLOCK') THEN 'CRITICA'
            WHEN a.tipo_alarma IN ('BADPV','SISTEMA')     THEN 'ALTA'
            ELSE 'MEDIA' END AS prioridad,
       a.estado, a.valor_detectado, a.ocurrencias, a.time_alarma,
       a.time_retorno, a.reconocida_por
  FROM registro_alertas a
  JOIN dispositivos_campo d ON d.id_disp = a.dispositivos_campo_id_disp;

-- 5. Modos de operación (ISA-88) más mantenimiento
ALTER TABLE manipulada DROP CONSTRAINT IF EXISTS chk_modo_operacion;
ALTER TABLE manipulada ADD CONSTRAINT chk_modo_operacion CHECK (modo_operacion IN
  ('MANUAL','SEMIAUTOMATICO','AUTOMATICO','MANTENIMIENTO')) NOT VALID;

COMMIT;
