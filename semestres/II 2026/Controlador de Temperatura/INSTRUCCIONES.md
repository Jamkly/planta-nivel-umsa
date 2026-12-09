# Controlador de temperatura — qué falta y cómo enviarlo

El informe ya está armado en `Latex/TEMPERATURA.tex`. Tiene la teoría, la configuración del 900-TC16, el enclavamiento por nivel y la lógica del PLC. Lo que falta son datos y fotos de la planta. Pueden mandarlos por el chat, en un Word rápido o subirlos a `Latex/Graficos/`.

## 1. Sensores
- [ ] Foto del termopar TC12 montado en el tanque.
- [ ] Foto de la etiqueta del termopar con el código de pedido completo.
- [ ] Foto del cabezal del termopar abierto (bornes y colores).
- [ ] Las mismas tres fotos para la Pt100.
- [ ] Anotar qué sensor queda conectado al 900-TC16 (solo admite uno).

## 2. Controlador 900-TC16
- [ ] Foto del frente encendido.
- [ ] Foto de la etiqueta lateral con el número de catálogo completo (define si tiene salida de relé o de tensión, salida de transferencia 4-20 mA o comunicación).
- [ ] Foto de la bornera trasera con el cableado.
- [ ] Foto de cada pantalla configurada y su valor: `in-t`, `cntl`, `hys`, setpoint, alarma 1, salida de transferencia.

## 3. Potencia
- [ ] Foto del SSR DA4840 en su disipador y de su placa (corriente nominal).
- [ ] Foto de la resistencia instalada.
- [ ] Calibre del termomagnético y del cable de la rama de la resistencia.

## 4. Enclavamiento y PLC
- [ ] Confirmar qué salida del PLC se usa como permisivo (se propone O:0/5).
- [ ] Capturas de cada renglón del ladder en RSLogix 500.
- [ ] Captura de la tabla de datos en línea con la temperatura escalada.

## 5. Ensayo
- [ ] CSV del calentamiento con ON/OFF (tiempo, temperatura, estado de la resistencia) cada 5 s durante unos 30 min.
- [ ] Notas: setpoint, histéresis, nivel del tanque y hora del ensayo.

Al terminar, se reemplazan los recuadros y en `TEMPERATURA.tex` se cambia `\guiastrue` por `\guiasfalse`. GitHub compila el PDF solo (`TEMPERATURA.pdf` en esta carpeta).
