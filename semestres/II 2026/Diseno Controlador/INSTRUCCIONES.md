# Diseño del controlador de nivel — ETN-902

Informe técnico y **guía de repaso**: cada fórmula incluye su origen, interpretación y utilidad. Los cálculos del PI se presentan como **ejercicio preliminar**, no como una implementación validada en el PLC.

## Editar y compilar

1. Abra en TeXstudio `semestres/II 2026/Diseno Controlador/Latex/CONTROLADOR.tex`.
2. Compile desde esa carpeta usando **pdfLaTeX** (dos pasadas para actualizar el índice).
3. El archivo principal incluye `Latex/Graficos/Capitulos/DISENO.tex`. **Esa es la ruta correcta de este repositorio.**
4. Las figuras de comparación se toman de `Laboratorio 5/Entregables/ETN-902`. El gráfico de lazo abierto se produce mediante `Recursos adicionales/MATLAB/lazo_abierto.m` y, si aún no existe, se dibuja automáticamente en LaTeX.

El PDF de la rama `main` (`CONTROLADOR.pdf`) corresponde a la versión previa hasta que se compile y actualice. Este cambio modifica el fuente LaTeX y **no** reemplaza automáticamente el PDF existente.

## Qué incluye la revisión

- Balance de masa, linealización y FOPDT.
- Obtención de K, tau, tiempo muerto, RMSE y FIT; resultados experimentales de noviembre.
- Derivación de tiempos de respuesta y análisis de estabilidad en lazo abierto.
- Discretización exacta con ZOH y ecuación en diferencias.
- Ecuación recursiva del PI y ejercicio de asignación de polos, separados del diseño validado.
- Límites de validez del modelo nominal (arranque desde cero frente a pequeñas variaciones) y verificaciones pendientes.

**Advertencia:** no utilizar los coeficientes didácticos del PI directamente en la planta sin validar el modelo incremental, el escalado del sensor, el tiempo de ejecución, la saturación, el anti-windup y las protecciones eléctricas e hidráulicas.
