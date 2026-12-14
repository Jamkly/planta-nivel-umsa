# Comunicación Modbus RTU PLC – variador: qué falta

El informe está en `Latex/MODBUS.tex`. Ya tiene el cable, la configuración de los dos equipos, el canal 0, el mapa de registros y el programa piloto con sus resultados (MSG MG11:0, lectura de P101–P105 en N10:30–N10:34, todo coincide). Lo pendiente es la etapa de escritura.

## Hecho
- [x] Cable mini-DIN (pines 1 y 8) ↔ RJ45 (pines 4 y 5), con fotos.
- [x] Canal 0 en Modbus RTU Master, 19200, 8-N-1 (captura).
- [x] Programa piloto: MSG MG11:0, disparo con S:4/6, lectura de P101–P105 (capturas de la MSG, de N10 y del ladder).
- [x] Desfase de direcciones confirmado: en la MSG se escribe registro + 1.

## Falta (etapa de escritura) — seguir la sección 8 del PDF, pasos 1 a 5
- [ ] Paso 1: anotar P106, P108, P109, P110, C304, C305 antes de cambiar; foto con P106 = 5, P108 = 5, C304 = 0, C305 = 5.0; apagar y encender el variador.
- [ ] Paso 3: captura de la Setup Screen de MG11:1 (escritura) y MG11:2 (lectura de estado).
- [ ] Paso 4: capturas de los 15 renglones en línea.
- [ ] Prueba 1: marcha y paro con B3:0/2 (anotar N10:0).
- [ ] Prueba 2: N10:12 = 200, 250, 300 → captura de N10 y foto de d001 en cada una.
- [ ] Prueba 3: desconectar el RJ45 con el motor a 20 Hz → tiempo hasta F081, foto de F081, captura de la MSG con error.

Con esos datos se llenan los campos en rojo de la sección "Pruebas y resultados" y la última conclusión. Al terminar, en `MODBUS.tex` cambiar `\guiastrue` por `\guiasfalse`. GitHub compila el PDF solo (`MODBUS.pdf` en esta carpeta).
