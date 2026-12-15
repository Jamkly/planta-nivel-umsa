# ETN-1034 · Laboratorio 4 — Modelo en espacio de estados (lazo abierto)

Reproduce los resultados ETN-1034 del informe del Lab 4: parámetros, equilibrio a 26 Hz, matrices A, B, C, D, G(s), controlabilidad/observabilidad, validación con los escalones del 12/11/2026 y la comparación lineal vs. no lineal.

## Archivos
| Archivo | Qué es |
|---|---|
| `modelo_estado_lab4.m` | Script principal. Abrirlo y pulsar **Run**. |
| `construir_modelo_lab4.m` | Arma `modelo_estado_lab4.slx` (lo llama el principal la primera vez). |
| `leer_ensayo_lab4.m` | Lee un CSV de los escalones y arma la consigna del ensayo. |
| `modelo_estado_lab4.slx` | Modelo Simulink (se crea al correr el script). |

Los CSV se leen de `../ETN-902/Telemetria`.

## El modelo Simulink
- **Consigna** (From Workspace, variable `entrada` = [t u]): la frecuencia pedida al variador.
- **Modelo no lineal** (cian): dos integradores, *Frecuencia* (f_m) y *Nivel* (h).
  `dfm/dt = (u − fm)/Ta`, `dh/dt = max(kf·fm + k0, 0) − c·√(h + H)`.
- **Modelo lineal** (verde): `Bias −ubar` → `State-Space (A, B, C, D)` con `X0 = [h0−hbar; f0−ubar]` → `Bias +hbar`.
- **Scopes**: *Nivel* (no lineal y lineal) y *Frecuencia motor*. **Registro** guarda todo en `registro`.

## Simular a mano (para mostrar en clase)
Después de correr el script una vez (deja las variables en el workspace):

```matlab
du = 1; entrada = [0 ubar+du; 3000 ubar+du]; h0 = hbar; f0 = ubar; tfin = 2000;
```
y pulsar **Run** en `modelo_estado_lab4.slx`. Partiendo del equilibrio (20.45 cm a 26 Hz), las dos curvas del Scope *Nivel* casi coinciden. Valores finales esperados (régimen):

| du | dh no lineal | dh lineal | error del lineal |
|---|---|---|---|
| +1 Hz | +3.36 cm | +3.27 cm | −2.7 % |
| −1 Hz | −3.18 cm | −3.27 cm | +2.9 % |
| +2.5 Hz | +8.75 cm | +8.18 cm | −6.5 % |
| −2.5 Hz | −7.61 cm | −8.18 cm | +7.5 % |

A los 2000 s el no lineal está un poco por debajo de esos valores (aún no termina de llegar).

Para un ensayo real: `[t,y,u,y0] = leer_ensayo_lab4('../ETN-902/Telemetria/escalon_26Hz_20261112_210037.csv'); entrada = [t u]; h0 = y0; f0 = 0; tfin = t(end);`

## Resultados esperados (validación)
| Ensayo | Uso | RMSE | FIT |
|---|---|---|---|
| 0 → 24 Hz | reservado | ≈ 1.52 cm | ≈ 57.8 % |
| 0 → 26 Hz | ajuste | ≈ 0.17 cm | ≈ 96.5 % |
| 0 → 28 Hz | ajuste | ≈ 0.28 cm | ≈ 95.6 % |

Pueden diferir en décimas según el solver.
