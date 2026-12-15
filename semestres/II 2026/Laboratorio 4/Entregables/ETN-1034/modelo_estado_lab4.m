%% ETN-1034 - LABORATORIO 4: modelo de la planta de nivel en espacio de estados
%  Lazo abierto. Modelo no lineal (fisico) y modelo lineal (A, B, C, D) en
%  Simulink, comparados con los escalones del 12/11/2026. MATLAB R2016a.
%
%  Como usarlo: abrir este archivo en MATLAB y pulsar Run (o F5).
%  La primera vez arma el modelo Simulink modelo_estado_lab4.slx con
%  construir_modelo_lab4.m. Despues se puede abrir el .slx y simular a mano
%  (ver la seccion 6 y el archivo LEEME.md).
clear; clc; close all;
root = fileparts(mfilename('fullpath'));
cd(root);
tel = fullfile(root, '..', 'ETN-902', 'Telemetria');      % CSV de los ensayos
if exist('resultados_modelo_estado.txt', 'file'), delete('resultados_modelo_estado.txt'); end
diary('resultados_modelo_estado.txt');

%% 1) Parametros (informe, Tabla de parametros). kf, k0, c y H: minimos cuadrados con los
%     escalones de 26 y 28 Hz (24 Hz reservado). Ta: arranques del variador a 0.5 s.
kf = 0.008445213651723226;   % [cm/(s Hz)]  caudal de la bomba por cada Hz
k0 = -0.0681422620998784;    % [cm/s]       perdida fija de la bomba (umbral -k0/kf = 8.1 Hz)
c  = 0.027960059737448313;   % [cm^0.5/s]   coeficiente de descarga
H  = 8.878927558349073;      % [cm]         carga equivalente bajo el cero del sensor
Ta = 1.77;                   % [s]          constante de tiempo del variador + motor
%
%  Modelo no lineal:  dh/dt  = max(kf*fm + k0, 0) - c*sqrt(h + H)
%                     dfm/dt = (u - fm)/Ta,        y = h
%  Estados: x1 = h (nivel [cm]), x2 = fm (frecuencia del motor [Hz]); entrada u [Hz]

%% 2) Punto de equilibrio (dx/dt = 0)
ubar = 26;                                  % [Hz] punto de operacion
fbar = ubar;                                % el motor gira a la consigna
hbar = ((kf*ubar + k0)/c)^2 - H;            % entrada = salida
fprintf('=== Punto de equilibrio\n  ubar = %.1f Hz,  fbar = %.1f Hz,  hbar = %.2f cm\n\n', ubar, fbar, hbar);

%% 3) Linealizacion (jacobiano en el equilibrio): variables de desviacion
%     dx = x - xbar,  du = u - ubar
A = [-c/(2*sqrt(hbar + H))  kf;
      0                    -1/Ta];
B = [0; 1/Ta];
C = [1 0];
D = 0;
tauh = -1/A(1,1);
fprintf('=== Matrices del modelo lineal (%.0f Hz)\n', ubar);
disp('A ='); disp(A); disp('B ='); disp(B); disp('C ='); disp(C); disp('D ='); disp(D);
fprintf('  Autovalores de A: %.6f y %.6f 1/s  (A es triangular: son la diagonal)\n', eig(A));
fprintf('  tau_h = %.1f s (tanque),  tau_a = %.2f s (motor)\n', tauh, Ta);
sys = ss(A, B, C, D);
G = tf(sys);
fprintf('  G(s) = C (sI - A)^-1 B:\n'); disp(zpk(G));
fprintf('  Ganancia estatica = kf*tau_h = %.3f cm/Hz\n', dcgain(G));
pc = poly(A);
fprintf('  Polinomio caracteristico: s^2 + %.6f s + %.7f\n', pc(2), pc(3));
Mc = ctrb(A, B);  Mo = obsv(A, C);
fprintf('  rank(Mc) = %d,  rank(Mo) = %d  ->  controlable y observable (n = 2)\n\n', rank(Mc), rank(Mo));

%% 4) Modelo Simulink
if ~exist(fullfile(root, 'modelo_estado_lab4.slx'), 'file')
    construir_modelo_lab4;                  % arma el .slx la primera vez
end
mdl = 'modelo_estado_lab4';
load_system(fullfile(root, [mdl '.slx']));

%% 5) Validacion: escalones del 12/11/2026 frente al modelo (salida del tanque abierta)
ens = {'escalon_24Hz_20261112_203628.csv', 24;     % reservado (no se uso en el ajuste)
       'escalon_26Hz_20261112_210037.csv', 26;
       'escalon_28Hz_20261112_212740.csv', 28};
fprintf('=== Validacion con los escalones de noviembre\n');
fprintf('  Ensayo        RMSE NL   FIT NL   Nivel final medido / modelo\n');
figure('Color', 'w', 'Position', [60 200 1250 380]);
for j = 1:size(ens, 1)
    [t, y, u, y0] = leer_ensayo_lab4(fullfile(tel, ens{j,1}));
    entrada = [t u];  h0 = max(y0, 0);  f0 = 0;  tfin = t(end);   % variables que usa el .slx
    out = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
    r   = out.get('registro');
    yn  = interp1(r.time, r.signals.values(:,1), t);            % no lineal
    yl  = interp1(r.time, r.signals.values(:,2), t);            % lineal (26 Hz)
    RMSE = sqrt(mean((y - yn).^2));
    FIT  = 100*(1 - norm(y - yn)/norm(y - mean(y)));
    fprintf('  0 -> %2d Hz   %5.2f cm   %5.1f %%   %5.2f / %5.2f cm\n', ens{j,2}, RMSE, FIT, ...
            mean(y(t >= t(end) - 60)), yn(end));
    subplot(1, 3, j);
    plot(t, y, '.', 'Color', [.6 .6 .6], 'MarkerSize', 4); hold on; grid on;
    plot(t, yn, 'b', 'LineWidth', 1.6);
    plot(t, yl, 'r--', 'LineWidth', 1.2);
    xlabel('Tiempo desde el escalon [s]'); ylabel('Nivel [cm]');
    title(sprintf('0 \\rightarrow %d Hz: FIT %.1f %%', ens{j,2}, FIT));
    if j == 1, legend('Medido', 'No lineal', 'Lineal (26 Hz)', 'Location', 'southeast'); end
    if j == 2, r26 = r; end
end
print('-dpng', '-r200', fullfile(root, 'fig_validacion_noviembre.png'));
fprintf('  (El lineal se dibuja como referencia: el escalon 0 -> f es un cambio grande,\n');
fprintf('   fuera de su zona de validez. El escalon de 24 Hz no se uso en el ajuste.)\n\n');

%% 6) Lineal frente a no lineal: escalones pequenos desde el equilibrio
%  Para hacerlo a mano en Simulink: en la ventana de comandos escribir
%     du = 1; entrada = [0 ubar+du; 3000 ubar+du]; h0 = hbar; f0 = ubar; tfin = 2000;
%  y pulsar Run en el modelo. Las dos curvas del Scope deben casi coincidir.
dus = [1 -1 2.5 -2.5];  col = {'b', 'b', 'r', 'r'};  hl = zeros(1, 4);
fprintf('=== Lineal frente a no lineal (desde el equilibrio, 2000 s)\n');
figure('Color', 'w'); hold on; grid on;
for k = 1:numel(dus)
    entrada = [0 ubar+dus(k); 3000 ubar+dus(k)];  h0 = hbar;  f0 = ubar;  tfin = 2000;
    out = sim(mdl, 'ReturnWorkspaceOutputs', 'on');
    r   = out.get('registro');
    hl(k) = plot(r.time, r.signals.values(:,1) - hbar, col{k}, 'LineWidth', 1.5);
    plot(r.time, r.signals.values(:,2) - hbar, [col{k} '--'], 'LineWidth', 1.2);
    fprintf('  du = %+4.1f Hz:  dh no lineal = %+6.2f cm,  dh lineal = %+6.2f cm\n', dus(k), ...
            r.signals.values(end,1) - hbar, r.signals.values(end,2) - hbar);
end
xlabel('Tiempo [s]'); ylabel('\deltah [cm]');
title('Lineal (--) frente a no lineal (-)'); legend(hl([1 3]), '\deltau = \pm1 Hz', '\deltau = \pm2.5 Hz', 'Location', 'east');
print('-dpng', '-r200', fullfile(root, 'fig_lineal_vs_no_lineal.png'));

%% 7) Los dos estados en el ensayo de 26 Hz
figure('Color', 'w', 'Position', [100 100 1000 380]);
subplot(1, 2, 1); plot(r26.time, r26.signals.values(:,3), 'b', 'LineWidth', 1.5); grid on;
xlim([0 20]); xlabel('Tiempo [s]'); ylabel('f_m [Hz]'); title('x_2 = f_m: estado rapido (motor)');
subplot(1, 2, 2); plot(r26.time, r26.signals.values(:,1), 'b', 'LineWidth', 1.5); grid on;
xlabel('Tiempo [s]'); ylabel('h [cm]'); title('x_1 = h: estado lento (nivel)');
print('-dpng', '-r200', fullfile(root, 'fig_estados_26Hz.png'));

diary off;
fprintf('\nListo. Resultados en resultados_modelo_estado.txt y figuras fig_*.png\n');
