% ETN-902 | Respuesta natural al escalon unitario (modelo nominal).
% Este script analiza el modelo, NO simula un PI ni una corrida fisica a 1 Hz.
% Compatible con versiones anteriores a exportgraphics (p. ej., R2016a).
clear; clc; close all;

K = 0.743;          % cm/Hz, ensayo 0 -> 26 Hz (noviembre 2026)
tau = 340.1;        % s
G = tf(K, [tau 1]);

t = 0:1:2000;       % s
[y, t] = step(G, t);
tr = tau * log(9);        % subida 10-90 %
test = -tau * log(0.02);  % establecimiento al 2 %

figure('Color','w');
plot(t, y, 'LineWidth', 1.8); hold on;
plot([t(1) t(end)], [K K], '--', 'LineWidth', 1);
plot([tau tau], [0 K], ':', 'LineWidth', 1);
grid on;
xlabel('Tiempo (s)');
ylabel('Cambio de nivel (cm)');
title('Modelo nominal: respuesta al escalon unitario en lazo abierto');
legend('Respuesta', 'Valor final K', 'Constante de tiempo', 'Location', 'southeast');
axis([0 2000 0 0.8]);

fprintf('G(s) = %.3f / (%.1f s + 1)\n', K, tau);
fprintf('Polo continuo: %.7f 1/s\n', -1/tau);
fprintf('Tiempo de subida 10-90: %.2f s\n', tr);
fprintf('Establecimiento 2%%: %.2f s\n', test);
fprintf('Sobreimpulso: 0%% (primer orden monotono)\n');

base = fileparts(mfilename('fullpath'));
destino = fullfile(base, '..', '..', 'Latex', 'Graficos', 'lazo_abierto.png');
print(gcf, destino, '-dpng', '-r200');
