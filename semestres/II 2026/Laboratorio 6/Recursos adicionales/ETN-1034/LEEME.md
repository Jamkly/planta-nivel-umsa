# Verificación en Python (ETN-1034, Laboratorios 6 y 7)

`nivel_lazo.py` reproduce sin MATLAB los números de los informes: modelo no lineal del
Laboratorio 4, PI discreto del Laboratorio 6 y LQR con integrador del Laboratorio 7, con el mismo
algoritmo que la STI del PLC, saturación 0–40 Hz, resolución 0.1 Hz y retardo Modbus de 0.5 s.

    pip install numpy scipy
    python nivel_lazo.py

Imprime el punto de operación, Kc y Ti, b0 y b1, G y H, K, los polos y las tablas de desempeño
(ts, sobrepaso, IAE, error final y rango de u) de cada escalón de la secuencia
15 → 17 → 13 → 19 → 22 cm, el arranque con el tanque vacío y el efecto del ruido.
