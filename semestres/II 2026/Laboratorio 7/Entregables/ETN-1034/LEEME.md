# Laboratorio 7 — ETN-1034: LQR con acción integral

MATLAB R2016a con Control System Toolbox y Simulink. Ejecutar desde esta carpeta. Conviene
correr antes `disenio_pi_lab6.m` del Laboratorio 6 (este script toma de ahí el PI para comparar;
si no lo encuentra usa Kc = 2.29 Hz/cm y Ti = 388 s).

## Orden de ejecución

1. `disenio_lqr_lab7.m` — discretización (G, H), controlabilidad y observabilidad, pesos de
   Bryson, K con `dlqr`, estudio de sensibilidad, forma sin integrador (u = -Kx + Kr r),
   simulaciones y márgenes. Genera `lqr_polos.png`, `lqr_sin_integrador.png`,
   `lqr_respuesta_escalones.png`, `lqr_arranque_vacio.png` y `diseno_lqr.mat`.
2. `construir_lazo_lqr.m` — construye y simula `lazo_lqr.slx`. Genera `lazo_lqr_escalones.png`,
   `lazo_lqr_arranque.png`, `diagrama_lazo_lqr.png`, `diagrama_lqr_integrador.png` y
   `diagrama_planta_no_lineal.png`.
3. En la planta: el ladder es el mismo del Laboratorio 6 (`ladder_control_sti.txt`) con
   `B3:0/9 = 1`. Registrar con
   `python registro_lazo.py --nombre lqr --secuencia "15@0,17@300,13@1200,19@2100,22@3000" --duracion 3900`.
4. `comparar_ensayo.m` — con el CSV del ensayo (la figura se renombra `ensayo_lqr.png`).

Las figuras se copian a `Laboratorio 7/Latex/Graficos/` con el mismo nombre.

## Valores del diseño

K = [9.810 0.3661 -0.20207] (Bryson: 2 cm, 14 Hz, 60 cm·s, 14 Hz), Ts = 1 s,
polos |z| = 0.455 y 0.967 (par), margen de fase 87.7°.
