# Comunicación Modbus RTU PLC – variador: qué falta

El informe está en `Latex/MODBUS.tex`. Ya tiene el cable, la configuración de los dos equipos, el canal 0, el mapa de registros y el programa piloto con sus resultados (MSG MG11:0, lectura de P101–P105 en N10:30–N10:34, todo coincide). Lo pendiente es la etapa de escritura.

## Hecho
- [x] Cable mini-DIN (pines 1 y 8) ↔ RJ45 (pines 4 y 5), con fotos.
- [x] Canal 0 en Modbus RTU Master, 19200, 8-N-1 (captura).
- [x] Programa piloto: MSG MG11:0, disparo con S:4/6, lectura de P101–P105 (capturas de la MSG, de N10 y del ladder).
- [x] Desfase de direcciones confirmado: en la MSG se escribe registro + 1.

## Falta (etapa de escritura)
- [ ] Anotar y fotografiar P106 y P108 antes de cambiarlos (hoy P108 = 3).
- [ ] Fotos de la pantalla del variador con C304 = 0, C305 = 5.0, P106 = 5, P108 = 5.
- [ ] Captura de la MSG de escritura MG11:1 (comando 16, N10:10, 2 elementos, dirección 8193) y de sus renglones.
- [ ] Prueba de marcha/paro desde el PLC (foto o video corto).
- [ ] Tabla: referencia escrita vs. frecuencia leída (d001) en 20, 25 y 30 Hz.
- [ ] Prueba de seguridad: desconectar el cable con el motor girando y verificar la falla F081.

Con esos datos se llenan los campos en rojo de la sección "Pruebas y resultados" y la última conclusión. Al terminar, en `MODBUS.tex` cambiar `\guiastrue` por `\guiasfalse`. GitHub compila el PDF solo (`MODBUS.pdf` en esta carpeta).
