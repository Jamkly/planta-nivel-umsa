# Diseño del controlador de nivel — ETN-902

Documento técnico independiente, siguiendo la organización de **Comunicacion Serial PLC-Variador**.

- Fuente principal: `Latex/CONTROLADOR.tex`.
- Capítulos: `Latex/Capitulos/DISENO.tex`.
- PDF esperado por el compilador del repositorio: `CONTROLADOR.pdf`.
- Recursos posteriores: `Recursos adicionales/MATLAB/`, `Simulink/` y `PLC/`.

**Importante:** los parámetros del modelo 0→26 Hz son preliminares para diseño en torno al equilibrio; no se deben publicar ganancias PI como definitivas antes de validar pequeña señal, saturación y tiempo de muestreo.

Para editar en TeXstudio abra `Latex/CONTROLADOR.tex` y compile con pdfLaTeX. El workflow `compilar-informes.yml` también compila los documentos bajo `semestres/` al actualizar `main`.
