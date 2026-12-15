# Comunicación Modbus RTU PLC – variador

El informe está terminado (`Latex/MODBUS.tex`, compilado como `MODBUS.pdf`): cable, configuración, programa piloto de lectura (MG11:0) y programa de escritura (MG11:1 y MG11:2) probado a 20, 25 y 30 Hz.

## Programas del PLC
Van en `Recursos adicionales/Programas PLC/`:
- `LECTURA.RSS`: programa piloto (lectura de P101–P105).
- `ESCRITURA.RSS`: programa de marcha, paro y frecuencia por Modbus.
- `ESCRITURA_reporte.pdf`: reporte de RSLogix 500 del programa de escritura.

## Opcional
- Prueba de pérdida de comunicación: desconectar el RJ45 con el motor girando y medir el tiempo hasta la falla F081 (debería ser ≈ 5 s).
- Poner N10:20 y N10:21 en 0 y comprobar que no vuelven a subir.
