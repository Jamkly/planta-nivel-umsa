%% LABORATORIO 4 - Identificacion por Smith y Sundaresan (ETN-902)
%  Planta de nivel UMSA. Reproduce las Tablas de la tarea 3 del informe con los
%  escalones del 12/11/2026. Ejecutar desde esta carpeta (Entregables/ETN-902).
%  Compatible con R2016a.
clear; clc; close all;

archivos = {'Telemetria/escalon_24Hz_20261112_203628.csv', ...   % 0 -> 24 Hz
            'Telemetria/escalon_26Hz_20261112_210037.csv', ...   % 0 -> 26 Hz (modelo elegido)
            'Telemetria/escalon_28Hz_20261112_212740.csv'};      % 0 -> 28 Hz
p = [0.283 0.353 0.632 0.853];          % porcentajes de los dos metodos

for j = 1:numel(archivos)
    d    = readtable(archivos{j});
    base = strcmp(d.fase, 'base');                % bomba detenida
    ix   = strcmp(d.fase, 'escalon');             % desde el escalon
    du   = max(d.f_ref_Hz(ix));                   % amplitud del escalon [Hz]

    y0 = mean(d.nivel_cm(base));                  % nivel antes del escalon
    t  = d.t_s(ix);  y = d.nivel_cm(ix);          % t = 0 en el escalon
    yf = mean(y(t >= t(end) - 60));               % regimen: ultimo minuto del registro
    dy = yf - y0;
    K  = dy/du;                                   % ganancia [cm/Hz]

    ys = movmean(y, 5);                           % media movil de ~5 s para leer los cruces
    tx = zeros(1, 4);
    for k = 1:4
        tx(k) = t(find(ys >= y0 + p(k)*dy, 1));
    end
    % Smith:      tau = 1.5 (t63.2 - t28.3),   td = t63.2 - tau
    % Sundaresan: tau = 0.67 (t85.3 - t35.3),  td = 1.3 t35.3 - 0.29 t85.3
    tau = [1.5*(tx(3) - tx(1)),  0.67*(tx(4) - tx(2))];
    td  = [tx(3) - tau(1),       1.3*tx(2) - 0.29*tx(4)];

    fprintf('\nEnsayo %s  (0 -> %.0f Hz)\n', archivos{j}, du);
    fprintf('  y0 = %.2f cm   yinf = %.2f cm   K = %.3f cm/Hz   duracion = %.0f s\n', y0, yf, K, t(end));
    fprintf('  t28.3 = %.1f  t35.3 = %.1f  t63.2 = %.1f  t85.3 = %.1f s\n', tx);

    figure; plot(t, y, '.', 'Color', [.6 .6 .6]); hold on; grid on
    metodo = {'Smith', 'Sundaresan'};
    for m = 1:2
        tdm = max(td(m), 0);                % un td negativo se toma como 0
        ym  = y0 + dy*(1 - exp(-max(t - tdm, 0)/tau(m)));
        RMSE = sqrt(mean((y - ym).^2));
        FIT  = 100*(1 - norm(y - ym)/norm(y - mean(y)));
        fprintf('  %-10s tau = %6.1f s  td = %6.2f s  RMSE = %.2f cm  FIT = %.1f %%\n', ...
                metodo{m}, tau(m), td(m), RMSE, FIT);
        plot(t, ym, 'LineWidth', 1.5)
    end
    plot(tx, y0 + p*dy, 'ko', 'MarkerFaceColor', 'k')
    xlabel('Tiempo desde el escalon [s]'); ylabel('Nivel [cm]');
    title(sprintf('Escalon 0 \\rightarrow %.0f Hz', du));
    legend('Datos', 'Smith', 'Sundaresan', 'Puntos 28.3/35.3/63.2/85.3 %', 'Location', 'southeast')
end
fprintf('\nModelo elegido (26 Hz, Sundaresan): G(s) = 0.735 e^(-2.4 s) / (331.7 s + 1)\n');
