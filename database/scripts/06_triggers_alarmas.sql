-- =====================================================================
-- LAB 5 (ETN-1000) - Funciones, triggers y procedimientos
-- =====================================================================

-- Activa una alarma o actualiza la que ya está abierta
DROP FUNCTION IF EXISTS activar_alarma(INTEGER, VARCHAR, VARCHAR, VARCHAR, DOUBLE PRECISION);
CREATE OR REPLACE FUNCTION activar_alarma(
  p_disp INTEGER, p_tipo VARCHAR, p_valor DOUBLE PRECISION)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO registro_alertas (tipo_alarma, estado, time_alarma,
        time_ultima, valor_detectado, dispositivos_campo_id_disp)
  VALUES (p_tipo, 'ACTIVA_NO_RECONOCIDA', clock_timestamp(),
        clock_timestamp(), p_valor, p_disp)
  ON CONFLICT (dispositivos_campo_id_disp, tipo_alarma)
     WHERE estado IN ('ACTIVA_NO_RECONOCIDA','ACTIVA_RECONOCIDA')
  DO UPDATE SET
     ocurrencias = registro_alertas.ocurrencias + 1,
     time_ultima = clock_timestamp();

  -- H y L solo avisan; las demás detienen la planta
  IF p_tipo NOT IN ('H','L') THEN
    UPDATE planta SET estado_planta = FALSE
     WHERE estado_planta AND id_planta =
       (SELECT planta_id_planta FROM dispositivos_campo WHERE id_disp = p_disp);
  END IF;
END;
$$;

-- Retorno a normal de un tipo de alarma
DROP FUNCTION IF EXISTS retornar_alarma(INTEGER, VARCHAR);
CREATE OR REPLACE FUNCTION retornar_alarma(p_disp INTEGER, p_tipo VARCHAR)
RETURNS VOID LANGUAGE sql AS $$
  UPDATE registro_alertas
     SET estado = CASE estado WHEN 'ACTIVA_RECONOCIDA' THEN 'NORMAL'
                              ELSE 'RETORNO_NO_RECONOCIDO' END,
         time_retorno = clock_timestamp()
   WHERE dispositivos_campo_id_disp = p_disp AND tipo_alarma = p_tipo
     AND estado IN ('ACTIVA_NO_RECONOCIDA','ACTIVA_RECONOCIDA');
$$;

-- Trigger 1: filtro de límites (incluye la temperatura TT-101)
CREATE OR REPLACE FUNCTION verificar_limites_variables()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
  d  INTEGER := NEW.dispositivos_campo_id_disp;
  v  DOUBLE PRECISION := NEW.valor;
  tag VARCHAR(45);
  x  limites_seguridad%ROWTYPE;
BEGIN
  SELECT tag_isa INTO tag FROM dispositivos_campo WHERE id_disp = d;
  IF NOT FOUND THEN RETURN NEW; END IF;   -- lo rechaza la llave foránea

  SELECT * INTO x FROM limites_seguridad WHERE dispositivos_campo_id_disp = d;
  IF NOT FOUND THEN
    PERFORM activar_alarma(d, 'SISTEMA', v);
    RETURN NULL;
  END IF;

  -- Señal inválida (NaN es mayor que todo en PostgreSQL)
  IF v < x.falla_min OR v > x.falla_max THEN
    PERFORM activar_alarma(d, 'BADPV', v);
    RAISE WARNING '% señal inválida: %', tag, v;
    RETURN NULL;
  END IF;
  PERFORM retornar_alarma(d, 'BADPV');

  -- Retornos con banda muerta
  IF v <= x.lim_hh - x.banda_muerta THEN PERFORM retornar_alarma(d, 'HH'); END IF;
  IF v >= x.lim_ll + x.banda_muerta THEN PERFORM retornar_alarma(d, 'LL'); END IF;
  IF v <= x.lim_h  - x.banda_muerta THEN PERFORM retornar_alarma(d, 'H');  END IF;
  IF v >= x.lim_l  + x.banda_muerta THEN PERFORM retornar_alarma(d, 'L');  END IF;

  -- Críticos: alarma y bloqueo del dato
  IF v > x.lim_hh THEN
    PERFORM activar_alarma(d, 'HH', v);
    RAISE WARNING '% MUY ALTO: %', tag, v;
    RETURN NULL;
  ELSIF v < x.lim_ll THEN
    PERFORM activar_alarma(d, 'LL', v);
    RAISE WARNING '% MUY BAJO: %', tag, v;
    RETURN NULL;
  END IF;

  -- Preventivos: alarma, pero el dato se guarda
  IF v > x.lim_h THEN
    PERFORM activar_alarma(d, 'H', v);
  ELSIF v < x.lim_l THEN
    PERFORM activar_alarma(d, 'L', v);
  END IF;
  RETURN NEW;
END;
$$;

-- Trigger 2: enclavamiento del calentador
CREATE OR REPLACE FUNCTION verificar_calentador()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
  d INTEGER := NEW.dispositivos_campo_id_disp;
  v_planta INTEGER;
  v_activa BOOLEAN;
  v_nivel  DOUBLE PRECISION;
  c_nivel_min CONSTANT DOUBLE PRECISION := 5.0;  -- PROVISIONAL (cm)
BEGIN
  SELECT p.id_planta, p.estado_planta INTO v_planta, v_activa
    FROM dispositivos_campo dc JOIN planta p ON p.id_planta = dc.planta_id_planta
   WHERE dc.id_disp = d AND dc.tag_isa = 'EH-101';
  IF NOT FOUND THEN RETURN NEW; END IF;

  IF NEW.valor = 0 THEN                    -- apagar siempre se permite
    PERFORM retornar_alarma(d, 'INTERLOCK');
    RETURN NEW;
  END IF;

  SELECT h.valor INTO v_nivel
    FROM historico_telemetria h
    JOIN dispositivos_campo dc ON dc.id_disp = h.dispositivos_campo_id_disp
   WHERE dc.tag_isa = 'LT-101' AND dc.planta_id_planta = v_planta
     AND h.time_stamp BETWEEN NEW.time_stamp - INTERVAL '5 seconds' AND NEW.time_stamp
   ORDER BY h.time_stamp DESC, h.id_lectura DESC
   LIMIT 1;

  IF NOT v_activa OR v_nivel IS NULL OR v_nivel < c_nivel_min THEN
    PERFORM activar_alarma(d, 'INTERLOCK', NEW.valor);
    RAISE WARNING 'Calentador bloqueado (planta activa: %, nivel: %)', v_activa, v_nivel;
    RETURN NULL;
  END IF;
  RETURN NEW;
END;
$$;

-- Se ejecutan en orden alfabético: primero el enclavamiento
DROP TRIGGER IF EXISTS trg_interlock_calentador ON historico_telemetria;
CREATE TRIGGER trg_interlock_calentador BEFORE INSERT ON historico_telemetria
  FOR EACH ROW EXECUTE FUNCTION verificar_calentador();
DROP TRIGGER IF EXISTS trg_verificar_limites_variables ON historico_telemetria;
CREATE TRIGGER trg_verificar_limites_variables BEFORE INSERT ON historico_telemetria
  FOR EACH ROW EXECUTE FUNCTION verificar_limites_variables();

CREATE OR REPLACE PROCEDURE reconocer_alarma(p_id BIGINT, p_matricula VARCHAR)
LANGUAGE plpgsql AS $$
BEGIN
  UPDATE registro_alertas
     SET estado = CASE estado WHEN 'ACTIVA_NO_RECONOCIDA' THEN 'ACTIVA_RECONOCIDA'
                              ELSE 'NORMAL' END,
         reconocida_por = p_matricula, time_reconocimiento = clock_timestamp()
   WHERE id_alarma = p_id
     AND estado IN ('ACTIVA_NO_RECONOCIDA','RETORNO_NO_RECONOCIDO');
  IF NOT FOUND THEN RAISE EXCEPTION 'Alarma % inexistente o ya reconocida', p_id; END IF;
END;
$$;

-- El rearme exige que ninguna condición crítica siga presente
DROP PROCEDURE IF EXISTS rearmar_planta(INTEGER, VARCHAR);
CREATE PROCEDURE rearmar_planta(p_planta INTEGER, p_matricula VARCHAR)
LANGUAGE plpgsql AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM operadores WHERE matricula = p_matricula) THEN
    RAISE EXCEPTION 'Operador % no registrado', p_matricula;
  END IF;
  IF EXISTS (SELECT 1 FROM registro_alertas a
             JOIN dispositivos_campo d ON d.id_disp = a.dispositivos_campo_id_disp
             WHERE d.planta_id_planta = p_planta AND a.estado LIKE 'ACTIVA%'
               AND a.tipo_alarma NOT IN ('H','L')) THEN
    RAISE EXCEPTION 'Rearme rechazado: hay condiciones de falla presentes';
  END IF;
  UPDATE registro_alertas a
     SET estado = 'NORMAL', reconocida_por = p_matricula, time_reconocimiento = clock_timestamp()
    FROM dispositivos_campo d
   WHERE d.id_disp = a.dispositivos_campo_id_disp AND d.planta_id_planta = p_planta
     AND a.estado = 'RETORNO_NO_RECONOCIDO';
  UPDATE planta SET estado_planta = TRUE WHERE id_planta = p_planta;
END;
$$;
