-- 1. Registrar la Planta de Nivel
INSERT INTO planta (nombre_planta, estado_planta) 
VALUES ('Planta de Nivel', TRUE);

-- 2. Registrar Lista de Operadores de la Escuadra
INSERT INTO operadores (matricula, ci, username, nombres, ap_paterno, ap_materno, celular) 
VALUES 
    ('1878783', '6849201', 'estudiante1', 'Israel', 'Mamani', 'Pari', '65566774'),
    ('1812345', '7912405', 'estudiante2', 'Williams', 'Quispe', 'Mamani', '72019483');

-- 3. Registrar Lista de Dispositivos de Campo (Norma ISA-S5.1)
INSERT INTO dispositivos_campo (tag_isa, nombre_disp, estado_disp, fabricante, codigo, unidad, tipo_disp, planta_id_planta)
VALUES 
    ('LT-101', 'Transmisor de Nivel Ultrasónico', 'OPERATIVO', 'Endress+Hauser', 'FMU30-AA', 'cm', 'SENSOR', 1),
    ('FT-101', 'Caudalímetro de Entrada', 'OPERATIVO', 'Siemens', 'SITRANS-FM', 'L/min', 'SENSOR', 1),
    ('FCV-101', 'Válvula Proporcional de Entrada', 'OPERATIVO', 'Festo', 'VPPX-6L', '%', 'ACTUADOR', 1),
    ('PUMP-101', 'Bomba Centrífuga Principal', 'OPERATIVO', 'Grundfos', 'CR1-3', '%', 'ACTUADOR', 1);

-- 4. Registrar Características Técnicas de Sensores y Actuadores
INSERT INTO sensores (dispositivos_campo_id_disp, rango_min, rango_max) 
VALUES 
    (1, 0.0, 100.0), -- LT-101 (Medición de nivel: 0 a 100 cm)
    (2, 0.0, 50.0);  -- FT-101 (Medición de caudal: 0 a 50 L/min)

INSERT INTO actuadores (dispositivos_campo_id_disp, tiempo_funcionamiento, estado_accionamiento) 
VALUES 
    (3, 120.5, 45.0), -- FCV-101 (Apertura inicial al 45%)
    (4, 340.0, 60.0); -- PUMP-101 (Potencia inicial al 60%)
