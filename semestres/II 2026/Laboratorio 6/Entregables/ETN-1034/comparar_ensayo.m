% COMPARAR_ENSAYO  Ensayo en la planta frente a la simulacion con el mismo controlador.
%   1) Registrar el ensayo con registro_lazo.py (CSV en la carpeta datos/).
%   2) Escribir abajo el nombre del CSV y ejecutar este script. MATLAB R2016a.
%   Toma del CSV la secuencia de referencias, el nivel inicial y las constantes que
%   tenia el PLC (Kc, Ti o K1, K2, K3), simula el lazo con sim_lazo_nivel.m y
%   compara: figura ensayo_<nombre>.png y tabla de ts, Mp, IAE y error final.
clear; clc; close all;
archivo = 'datos/ensayo_AAAAMMDD_HHMMSS.csv';   % <-- cambiar
root = fileparts(mfilename('fullpath'));
P = parametros_planta();
d = readtable(fullfile(root, archivo));
d = d(d.marcha == 1, :);                       % solo el tramo con el control en marcha
t = d.t_s - d.t_s(1); r = d.r_cm; h = d.h_cm; u = d.u_Hz; f = d.f_Hz;
if strcmp(d.controlador{1}, 'LQR')
    ctrl = struct('tipo', 'LQR', 'K', [d.K1(1) d.K2(1) d.K3(1)]);
    txt = sprintf('LQR K = [%.3f %.4f %.5f]', ctrl.K);
else
    ctrl = struct('tipo', 'PI', 'Kc', d.Kc(1), 'Ti', d.Ti(1));
    txt = sprintf('PI Kc = %.2f Hz/cm, Ti = %.0f s', ctrl.Kc, ctrl.Ti);
end
ic = [1; find(diff(r) ~= 0) + 1];               % cambios de referencia
seq = [t(ic) r(ic)];
o = sim_lazo_nivel(P, ctrl, seq, t(end) + 1, h(1), f(1));
ex = [t r h f u];                               % mismo formato que o

fprintf('Ensayo %s (%s)\n', archivo, txt);
fprintf('%-11s | %-30s | %-30s\n', 'Escalon', 'Planta: ts  Mp  IAE  ess', 'Simulacion: ts  Mp  IAE  ess');
lim = [seq(:,1); t(end) + 1];
for j = 2:size(seq,1)
    me = metricas_tramo(ex, lim(j), lim(j+1), seq(j-1,2), seq(j,2), P.Ts);
    ms = metricas_tramo(o,  lim(j), lim(j+1), seq(j-1,2), seq(j,2), P.Ts);
    fprintf('%4.1f->%4.1f | %4.0f s %5.1f %% %5.0f %+6.2f | %4.0f s %5.1f %% %5.0f %+6.2f\n', ...
        seq(j-1,2), seq(j,2), me.ts, me.Mp, me.IAE, me.ess, ms.ts, ms.Mp, ms.IAE, ms.ess);
end

figure('Name','Ensayo','Position',[80 80 900 650]);
subplot(2,1,1);
plot(t/60, r, 'k--', t/60, h, '.', 'Color', [0 0.45 0.74]); hold on;
plot(o(:,1)/60, o(:,3), 'r', 'LineWidth', 1.3);
grid on; ylabel('Nivel [cm]'); legend('Referencia', 'Planta', 'Simulacion', 'Location', 'southeast');
title(['Lazo cerrado: ' txt]);
subplot(2,1,2);
stairs(t/60, u, 'b'); hold on; plot(t/60, f, 'Color', [0.3 0.7 0.3]); stairs(o(:,1)/60, o(:,5), 'r');
grid on; ylabel('Frecuencia [Hz]'); xlabel('Tiempo [min]');
legend('u planta', 'f planta (Modbus)', 'u simulacion');
[~, nombre] = fileparts(archivo);
print(gcf, '-dpng', '-r200', fullfile(root, ['ensayo_' nombre '.png']));
