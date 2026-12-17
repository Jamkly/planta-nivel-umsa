# Laboratorio 6 — ETN-1034: control PI discreto en la interrupción STI

MATLAB R2016a con Control System Toolbox y Simulink. Ejecutar desde esta carpeta.

## Orden de ejecución

1. `disenio_pi_lab6.m` — lazo abierto, periodo de muestreo, sintonía SIMC, discretización,
   lugar de las raíces, márgenes y simulaciones con la planta no lineal.
   Genera `pi_lazo_abierto.png`, `pi_lugar_raices.png`, `pi_bode_margenes.png`,
   `pi_respuesta_escalones.png`, `pi_arranque_vacio.png` y `diseno_pi.mat`.
2. `construir_lazo_pi.m` — construye `lazo_pi.slx`, lo simula y lo compara con
   `sim_lazo_nivel.m`. Genera `lazo_pi_escalones.png`, `lazo_pi_arranque.png`,
   `diagrama_lazo_pi.png`, `diagrama_pi_discreto.png` y `diagrama_planta_no_lineal.png`.
3. En la planta: cargar el ladder de `ladder_control_sti.txt` y registrar el ensayo con
   `python registro_lazo.py --nombre pi --secuencia "15@0,17@300,13@1200,19@2100,22@3000" --duracion 3900`
   (CSV en `datos/`).
4. `comparar_ensayo.m` — escribir el nombre del CSV al inicio; genera `ensayo_<nombre>.png`
   y la tabla planta frente a simulación.

Las figuras `.png` se copian a `Laboratorio 6/Latex/Graficos/` con el mismo nombre; el informe
las toma de ahí (la del ensayo se renombra `ensayo_pi.png`).

## Funciones comunes

- `parametros_planta.m` — parámetros del Laboratorio 4, punto de operación (26 Hz, 20.455 cm),
  linealización, Ts = 1 s, saturación 0–40 Hz, resolución 0.1 Hz, retardo Modbus 0.5 s.
- `sim_lazo_nivel.m` — planta no lineal + el mismo algoritmo que la STI (PI, LQR o LQR sin integrador).
- `metricas_tramo.m` — tiempo de establecimiento al 2 %, sobrepaso, IAE y error final.

## Valores del diseño

Kc = 2.29 Hz/cm, Ti = 388 s, Ts = 1 s, ū = 26 Hz. Verificación en Python:
`Laboratorio 6/Recursos adicionales/ETN-1034/nivel_lazo.py`.
