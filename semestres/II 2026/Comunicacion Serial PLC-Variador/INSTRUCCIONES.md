# Comunicación Modbus RTU PLC – variador: qué falta y cómo enviarlo

El informe ya está armado en `Latex/MODBUS.tex`. Tiene la teoría de RS-485 y Modbus, los pines (PLC mini-DIN 1/8 ↔ variador RJ45 4/5), los parámetros del variador, el canal 0 del PLC, el mapa de registros y el programa piloto. Falta la evidencia de la planta. Pueden mandarla por el chat, en un Word rápido o subirla a `Latex/Graficos/`.

## 1. Antes de tocar nada
- [ ] Anotar los valores actuales de P106, P108, C302–C306 del variador (para poder volver atrás).
- [ ] Confirmar que el PLC responde por Ethernet (ver la carpeta "IP del PLC"). Cuando el canal 0 pasa a Modbus, ya no se puede programar por cable serie.

## 2. Cable
- [ ] Foto del UTP pelado con el orden de colores antes de crimpar el RJ45.
- [ ] Foto del lado del PLC (mini-DIN o cable 1763-NC01).
- [ ] Foto de la prueba de continuidad pin a pin con el multímetro.
- [ ] Anotar los colores usados para cada señal.

## 3. Configuración
- [ ] Fotos de la pantalla del variador con C302 = 4, C303 = 1, C304 = 0, C305 = 5.0, C306 = 0, P106 = 5, P108 = 5.
- [ ] Captura de Channel Configuration → Channel 0 en RSLogix 500.

## 4. Programa piloto (solo lectura)
- [ ] Capturas de cada renglón y de la ventana Setup de la MSG.
- [ ] Captura de la tabla N10 en línea: bit "Preparado" en 1 y frecuencia leída.
- [ ] Si hubo errores: código del bloque MG y qué se cambió para resolverlo (por ejemplo, invertir A/B, dirección 8448 vs 8449).

## 5. Control de velocidad
- [ ] Capturas de los renglones de escritura (comando y referencia).
- [ ] Prueba de marcha/paro desde el PLC (foto o video corto).
- [ ] Tabla: referencia escrita vs. frecuencia leída en 20, 25 y 30 Hz.
- [ ] Prueba de seguridad: desconectar el cable con el motor girando y verificar la falla F081.

Al terminar, en `MODBUS.tex` se cambia `\guiastrue` por `\guiasfalse`. GitHub compila el PDF solo (`MODBUS.pdf` en esta carpeta).
