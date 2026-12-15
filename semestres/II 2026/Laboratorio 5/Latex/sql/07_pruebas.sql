-- LAB 5 - Tarea 23. Termina en ROLLBACK: no deja datos en la base.
SET client_min_messages = error;
BEGIN;

CREATE FUNCTION pg_temp.inyectar(p_tag TEXT, p_valor DOUBLE PRECISION) RETURNS TEXT
LANGUAGE plpgsql AS $$
DECLARE n INT;
BEGIN
  INSERT INTO historico_telemetria (valor, tipo_valor, dispositivos_campo_id_disp)
  SELECT p_valor, CASE WHEN tipo_disp='ACTUADOR' THEN 'MV' ELSE 'PV' END, id_disp
    FROM dispositivos_campo WHERE tag_isa = p_tag;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN CASE WHEN n = 1 THEN 'GUARDADO' ELSE 'BLOQUEADO' END;
END $$;

CREATE TEMP TABLE r (n SERIAL, prueba TEXT, obtenido TEXT, esperado TEXT);

CREATE FUNCTION pg_temp.caso(p_desc TEXT, p_tag TEXT, p_valor DOUBLE PRECISION, p_esp TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE res TEXT; cl TEXT; act BOOLEAN;
BEGIN
  -- cada caso arranca limpio
  DELETE FROM registro_alertas;
  UPDATE planta SET estado_planta = TRUE;
  res := pg_temp.inyectar(p_tag, p_valor);
  SELECT coalesce(string_agg(tipo_alarma, ',' ORDER BY tipo_alarma), '-') INTO cl FROM registro_alertas;
  SELECT bool_and(estado_planta) INTO act FROM planta;
  INSERT INTO r (prueba, obtenido, esperado)
  VALUES (p_desc, res || ' ' || cl || CASE WHEN act THEN ' activa' ELSE ' detenida' END, p_esp);
END $$;

DO $$ BEGIN
  -- primero, antes de que exista alguna lectura de nivel reciente
  PERFORM pg_temp.caso('Calentador sin dato de nivel', 'EH-101', 1, 'BLOQUEADO INTERLOCK detenida');
  PERFORM pg_temp.caso('Nivel normal',          'LT-101', 17.5,  'GUARDADO - activa');
  PERFORM pg_temp.caso('Nivel alto (aviso)',    'LT-101', 31,    'GUARDADO H activa');
  PERFORM pg_temp.caso('Desborde',              'LT-101', 34,    'BLOQUEADO HH detenida');
  PERFORM pg_temp.caso('Nivel muy bajo',        'LT-101', -3,    'BLOQUEADO LL detenida');
  PERFORM pg_temp.caso('Lazo de nivel roto',    'LT-101', -16,   'BLOQUEADO BADPV detenida');
  PERFORM pg_temp.caso('Valor NaN',             'LT-101', 'NaN', 'BLOQUEADO BADPV detenida');
  PERFORM pg_temp.caso('Sobrefrecuencia',       'SC-101', 45,    'BLOQUEADO HH detenida');
  PERFORM pg_temp.caso('Sobrecorriente',        'IT-101', 5.1,   'BLOQUEADO HH detenida');
  PERFORM pg_temp.caso('Temperatura normal',    'TT-101', 25,    'GUARDADO - activa');
  PERFORM pg_temp.caso('Temperatura alta',      'TT-101', 48,    'GUARDADO H activa');
  PERFORM pg_temp.caso('Sobretemperatura',      'TT-101', 60,    'BLOQUEADO HH detenida');
  PERFORM pg_temp.caso('RTD abierto',           'TT-101', 850,   'BLOQUEADO BADPV detenida');
END $$;

DO $$ BEGIN
  PERFORM pg_temp.inyectar('LT-101', 2);
  PERFORM pg_temp.caso('Calentador con nivel 2 cm', 'EH-101', 1, 'BLOQUEADO INTERLOCK detenida');
  PERFORM pg_temp.inyectar('LT-101', 15);
  PERFORM pg_temp.caso('Calentador con nivel 15 cm', 'EH-101', 1, 'GUARDADO - activa');
END $$;

SELECT n, prueba, obtenido, CASE WHEN obtenido = esperado THEN 'PASA' ELSE 'FALLA' END AS veredicto
  FROM r ORDER BY n;

-- Ciclo de vida de una alarma (ISA-18.2)
DELETE FROM registro_alertas;
UPDATE planta SET estado_planta = TRUE;
SELECT pg_temp.inyectar('TT-101', 60), pg_temp.inyectar('TT-101', 61);
SELECT 'falla presente' AS paso, estado, ocurrencias FROM registro_alertas WHERE tipo_alarma='HH';
SELECT pg_temp.inyectar('TT-101', 30);
SELECT 'volvió a normal' AS paso, estado, ocurrencias FROM registro_alertas WHERE tipo_alarma='HH';
CALL rearmar_planta(1, '1878783');
SELECT 'rearmada' AS paso, a.estado, a.reconocida_por, p.estado_planta
  FROM registro_alertas a, planta p WHERE a.tipo_alarma='HH';

ROLLBACK;
