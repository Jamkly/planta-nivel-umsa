# IP del PLC: qué falta y cómo enviarlo

El informe ya está armado en `Latex/IP_PLC.tex`. Explica por qué se borra la IP, cómo asignarla con BOOTP/DHCP Server de Rockwell desde Windows 10 (sin máquina virtual) y cómo dejarla fija en el programa. Faltan las capturas reales. Pueden mandarlas por el chat, en un Word rápido o subirlas a `Latex/Graficos/`.

Nota: Windows 10 no trae servidor DHCP propio. Se usa la herramienta gratuita "BOOTP/DHCP Server" de Rockwell (viene con RSLinx o se descarga aparte).

## Capturas y fotos
- [ ] Etiqueta del PLC con la dirección MAC.
- [ ] Propiedades TCP/IPv4 de la laptop (IP 192.168.1.77).
- [ ] BOOTP/DHCP Server: configuración inicial, Request History con la MAC, ventana New Entry con 192.168.1.30 y confirmación de "Disable BOOTP/DHCP".
- [ ] `ping 192.168.1.30` respondiendo.
- [ ] RSLinx (RSWho) mostrando el MicroLogix 1100.
- [ ] RSLogix 500 → Channel Configuration → Chan. 1 con BOOTP y DHCP desmarcados.
- [ ] Fotos del menú LCD del PLC hasta la pantalla de la IP (anotar las teclas).
- [ ] Prueba final: apagar y encender el PLC y volver a hacer ping.

Al terminar, en `IP_PLC.tex` se cambia `\guiastrue` por `\guiasfalse`. GitHub compila el PDF solo (`IP_PLC.pdf` en esta carpeta).
