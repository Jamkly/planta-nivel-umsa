# ETN-1034 · Laboratorio 4 — Modelo en espacio de estados (lazo abierto)

Reproduce los resultados ETN-1034 del informe del Lab 4: parámetros, equilibrio a 25 Hz, matrices A, B, C, D, G(s), controlabilidad/observabilidad, validación con los ensayos de octubre y la comparación lineal vs. no lineal.

## Archivos
| Archivo | Qué es |
|---|---|
| `modelo_estado_lab4.m` | Script principal. Abrirlo y pulsar **Run**. |
| `construir_modelo_lab4.m` | Arma `modelo_estado_lab4.slx` (lo llama el principal la primera vez). |
| `leer_ensayo_lab4.m` | Lee un CSV de octubre y arma la consigna del ensayo. |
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
y pulsar **Run** en `modelo_estado_lab4.slx`. Partiendo del equilibrio (18.21 cm), las dos curvas del Scope *Nivel* casi coinciden. Valores finales esperados:

| du | dh no lineal | dh lineal |
|---|---|---|
| +1 Hz | +3.6 cm | +3.5 cm |
| −1 Hz | −3.4 cm | −3.5 cm |
| +2.5 Hz | +9.5 cm | +8.8 cm |
| −2.5 Hz | −8.2 cm | −8.8 cm |

Para un ensayo real: `[t,y,u,y0] = leer_ensayo_lab4('../ETN-902/Telemetria/L4_escalon_20261006_121610.csv', 25); entrada = [t u]; h0 = y0; f0 = 0; tfin = t(end);`

## Resultados esperados (validación, desde el escalón hasta el final del archivo)
| Ensayo | RMSE | FIT |
|---|---|---|
| 0 → 22.5 Hz | ≈ 0.68 cm | ≈ 77 % |
| 0 → 25 Hz | ≈ 1.15 cm | ≈ 78 % |
| 0 → 30 Hz | ≈ 3.2 cm | ≈ 53 % (el tanque real se satura en ≈ 20 cm) |

Pueden diferir en décimas según el solver.
