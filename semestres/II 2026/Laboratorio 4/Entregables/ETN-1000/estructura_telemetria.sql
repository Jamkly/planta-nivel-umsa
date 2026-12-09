-- ---------------------------------------------------------------------
-- 1. operadores
-- ---------------------------------------------------------------------
CREATE TABLE operadores (
    matricula   VARCHAR(20) NOT NULL,
    ci          VARCHAR(20) NOT NULL,
    username    VARCHAR(50) NOT NULL,
    nombres     VARCHAR(50) NOT NULL,
    ap_paterno  VARCHAR(50),
    ap_materno  VARCHAR(50),
    celular     VARCHAR(20),
    CONSTRAINT pk_operadores          PRIMARY KEY (matricula),
    CONSTRAINT uq_operadores_ci       UNIQUE (ci),
    CONSTRAINT uq_operadores_username UNIQUE (username)
);

-- ---------------------------------------------------------------------
-- 2. planta
--    estado_planta es BOOLEAN: la guía 5 (tarea 22) exige que el trigger
--    cambie el "estado lógico de operación" de la planta a falso.
-- ---------------------------------------------------------------------
CREATE TABLE planta (
    id_planta      INTEGER GENERATED ALWAYS AS IDENTITY,
    nombre_planta  VARCHAR(50) NOT NULL,
    estado_planta  BOOLEAN     NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_planta PRIMARY KEY (id_planta)
);

-- ---------------------------------------------------------------------
-- 3. manipulada  (operador <-> planta, sesiones de operación)
-- ---------------------------------------------------------------------
CREATE TABLE manipulada (
    id_operacion          INTEGER GENERATED ALWAYS AS IDENTITY,
    tin_operacion         TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    tout_operacion        TIMESTAMPTZ,
    modo_operacion        VARCHAR(20) NOT NULL,
    operadores_matricula  VARCHAR(20) NOT NULL,
    planta_id_planta      INTEGER     NOT NULL,
    CONSTRAINT pk_manipulada PRIMARY KEY (id_operacion),
    CONSTRAINT chk_manipulada_tiempos
        CHECK (tout_operacion IS NULL OR tout_operacion >= tin_operacion),
    CONSTRAINT fk_manipulada_operadores
        FOREIGN KEY (operadores_matricula)
        REFERENCES operadores (matricula)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_manipulada_planta
        FOREIGN KEY (planta_id_planta)
        REFERENCES planta (id_planta)
        ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX idx_manipulada_operadores ON manipulada (operadores_matricula);
CREATE INDEX idx_manipulada_planta     ON manipulada (planta_id_planta);

-- ---------------------------------------------------------------------
-- 4. dispositivos_campo  (supertipo: sensor / actuador)
-- ---------------------------------------------------------------------
CREATE TABLE dispositivos_campo (
    id_disp           INTEGER GENERATED ALWAYS AS IDENTITY,
    tag_isa           VARCHAR(45)  NOT NULL,
    nombre_disp       VARCHAR(45)  NOT NULL,
    estado_disp       VARCHAR(45)  NOT NULL,
    fabricante        VARCHAR(100),
    codigo            VARCHAR(45),
    unidad            VARCHAR(20),
    tipo_disp         VARCHAR(20)  NOT NULL,
    planta_id_planta  INTEGER      NOT NULL,
    CONSTRAINT pk_dispositivos_campo PRIMARY KEY (id_disp),
    CONSTRAINT uq_dispositivos_tag_isa UNIQUE (tag_isa),
    CONSTRAINT chk_tipo_disp CHECK (tipo_disp IN ('SENSOR', 'ACTUADOR')),
    CONSTRAINT fk_dispositivos_planta
        FOREIGN KEY (planta_id_planta)
        REFERENCES planta (id_planta)
        ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX idx_dispositivos_planta ON dispositivos_campo (planta_id_planta);

-- ---------------------------------------------------------------------
-- 5. sensores  (subtipo)
-- ---------------------------------------------------------------------
CREATE TABLE sensores (
    rango_min                   DOUBLE PRECISION NOT NULL,
    rango_max                   DOUBLE PRECISION NOT NULL,
    dispositivos_campo_id_disp  INTEGER          NOT NULL,
    CONSTRAINT pk_sensores PRIMARY KEY (dispositivos_campo_id_disp),
    CONSTRAINT chk_sensores_rango CHECK (rango_min < rango_max),
    CONSTRAINT fk_sensores_dispositivos
        FOREIGN KEY (dispositivos_campo_id_disp)
        REFERENCES dispositivos_campo (id_disp)
        ON DELETE RESTRICT ON UPDATE CASCADE
);

-- ---------------------------------------------------------------------
-- 6. actuadores  (subtipo)
-- ---------------------------------------------------------------------
CREATE TABLE actuadores (
    tiempo_funcionamiento       DOUBLE PRECISION NOT NULL,
    estado_accionamiento        DOUBLE PRECISION NOT NULL,
    dispositivos_campo_id_disp  INTEGER          NOT NULL,
    CONSTRAINT pk_actuadores PRIMARY KEY (dispositivos_campo_id_disp),
    CONSTRAINT chk_actuadores_tiempo CHECK (tiempo_funcionamiento >= 0),
    CONSTRAINT fk_actuadores_dispositivos
        FOREIGN KEY (dispositivos_campo_id_disp)
        REFERENCES dispositivos_campo (id_disp)
        ON DELETE RESTRICT ON UPDATE CASCADE
);

-- ---------------------------------------------------------------------
-- 7. historico_telemetria  (antes "Lectura"; nombre exigido por guías 5-8)
-- ---------------------------------------------------------------------
CREATE TABLE historico_telemetria (
    id_lectura                  INTEGER GENERATED ALWAYS AS IDENTITY,
    time_stamp                  TIMESTAMPTZ(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    valor                       DOUBLE PRECISION NOT NULL,
    tipo_valor                  VARCHAR(10)      NOT NULL,
    dispositivos_campo_id_disp  INTEGER          NOT NULL,
    CONSTRAINT pk_historico_telemetria PRIMARY KEY (id_lectura),
    CONSTRAINT fk_historico_dispositivos
        FOREIGN KEY (dispositivos_campo_id_disp)
        REFERENCES dispositivos_campo (id_disp)
        ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX idx_historico_disp_time
    ON historico_telemetria (dispositivos_campo_id_disp, time_stamp DESC);

-- ---------------------------------------------------------------------
-- 8. registro_alertas  (antes "Alarmas"; nombre exigido por guía 5)
--    Cambios respecto a Fase 1 (necesarios para el trigger del Lab 5):
--    * lectura_id_lectura ahora admite NULL: si el trigger BLOQUEA el
--      INSERT, la lectura nunca existe y no habría a qué referenciar.
--    * valor_detectado y dispositivos_campo_id_disp guardan qué dato
--      violó el límite y en qué dispositivo.
-- ---------------------------------------------------------------------
CREATE TABLE registro_alertas (
    id_alarma                   BIGINT GENERATED ALWAYS AS IDENTITY,
    tipo_alarma                 VARCHAR(45)      NOT NULL,
    estado                      VARCHAR(45)      NOT NULL,
    time_alarma                 TIMESTAMPTZ(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    valor_detectado             DOUBLE PRECISION,
    dispositivos_campo_id_disp  INTEGER          NOT NULL,
    lectura_id_lectura          INTEGER,
    CONSTRAINT pk_registro_alertas PRIMARY KEY (id_alarma),
    CONSTRAINT uq_alertas_lectura  UNIQUE (lectura_id_lectura),   -- 1:1 con lectura
    CONSTRAINT fk_alertas_dispositivos
        FOREIGN KEY (dispositivos_campo_id_disp)
        REFERENCES dispositivos_campo (id_disp)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_alertas_lectura
        FOREIGN KEY (lectura_id_lectura)
        REFERENCES historico_telemetria (id_lectura)
        ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX idx_alertas_estado ON registro_alertas (estado, time_alarma DESC);
CREATE INDEX idx_alertas_disp   ON registro_alertas (dispositivos_campo_id_disp);

-- ---------------------------------------------------------------------
-- 9. establecen  (operador modifica setpoint de un actuador)
-- ---------------------------------------------------------------------
CREATE TABLE establecen (
    id_accion                               INTEGER GENERATED ALWAYS AS IDENTITY,
    fecha_modificacion                      TIMESTAMPTZ(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    setpoint                                DOUBLE PRECISION NOT NULL,
    setpoint_anterior                       DOUBLE PRECISION NOT NULL,
    actuadores_dispositivos_campo_id_disp   INTEGER          NOT NULL,
    operadores_matricula                    VARCHAR(20)      NOT NULL,
    CONSTRAINT pk_establecen PRIMARY KEY (id_accion),
    CONSTRAINT fk_establecen_actuadores
        FOREIGN KEY (actuadores_dispositivos_campo_id_disp)
        REFERENCES actuadores (dispositivos_campo_id_disp)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_establecen_operadores
        FOREIGN KEY (operadores_matricula)
        REFERENCES operadores (matricula)
        ON DELETE RESTRICT ON UPDATE CASCADE
);
CREATE INDEX idx_establecen_actuadores ON establecen (actuadores_dispositivos_campo_id_disp);
CREATE INDEX idx_establecen_operadores ON establecen (operadores_matricula);

-- ---------------------------------------------------------------------
-- 10. Verificación rápida (evidencia para el registro de ejecución)
--     En psql:  \dt   y   \d historico_telemetria
-- ---------------------------------------------------------------------
SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'public'
ORDER BY table_name;

SELECT conname, conrelid::regclass AS tabla, confdeltype AS on_delete, confupdtype AS on_update
FROM pg_constraint
WHERE contype = 'f'
ORDER BY conrelid::regclass::text;
-- confdeltype 'r' = RESTRICT, confupdtype 'c' = CASCADE
