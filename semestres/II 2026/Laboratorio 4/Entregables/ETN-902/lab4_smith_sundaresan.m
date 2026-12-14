%% LABORATORIO 4 - Identificacion por Smith y Sundaresan (ETN-902)
%  Planta de nivel UMSA. Reproduce la Tabla de modelos del informe.
%  Ejecutar desde cualquier carpeta. Compatible con R2016a.
%  Ajuste sobre los mismos registros de identificacion; no validacion independiente.
clear; clc; close all;

root = fileparts(mfilename('fullpath'));
archivos = {'Telemetria/L4_escalon_20261006_123706.csv', ...   % 0 -> 22.5 Hz
            'Telemetria/L4_escalon_20261006_121610.csv'};      % 0 -> 25 Hz
p = [0.283 0.353 0.632 0.853];          % porcentajes de los dos metodos

for j = 1:numel(archivos)
    archivo = fullfile(root, archivos{j});
    d = readtable(archivo);
    assert(all(ismember({'evento','t_s','nivel_cm','f_ref_Hz'}, d.Properties.VariableNames)), ...
        'Columnas requeridas ausentes: %s', archivo);
    assert(all(isfinite(d.t_s)) && all(diff(d.t_s)>0) && all(isfinite(d.nivel_cm)), ...
        'Tiempo o nivel invalido: %s', archivo);
    ev = d.evento;  if ~iscell(ev), ev = cellstr(num2str(ev)); end
    i0 = find(~cellfun(@isempty, strfind(ev, 'escalon')), 1);   % instante del escalon
    ip = find(~cellfun(@isempty, strfind(ev, 'paro')), 1);      % paro de la bomba
    assert(~isempty(i0) && ~isempty(ip) && i0>1 && ip>i0, ...
        'Eventos de escalon/paro o linea base invalidos: %s', archivo);
    du = d.f_ref_Hz(i0);                                        % amplitud del escalon [Hz]

    t  = d.t_s - d.t_s(i0);                 % tiempo desde el escalon [s]
    y  = d.nivel_cm;                        % nivel ultrasonico [cm]
    y0 = mean(y(t < 0));                    % nivel antes del escalon
    ix = t >= 0 & t < t(ip);                % tramo con la bomba encendida
    t  = t(ix);  y = y(ix);
    yf = mean(y(t >= t(end) - 60));         % regimen: promedio del ultimo minuto
    dy = yf - y0;
    assert(isfinite(du) && du>0 && isfinite(dy) && dy>0, ...
        'Amplitud de escalon o respuesta invalida: %s', archivo);
    K  = dy/du;                             % ganancia [cm/Hz]

    ys = movmean(y, 5);                     % media movil de 2.5 s para leer los cruces
    tx = zeros(1, 4);
    for k = 1:4
        ic = find(ys >= y0 + p(k)*dy, 1);
        assert(~isempty(ic), 'Cruce %.1f %% ausente: %s', 100*p(k), archivo);
        tx(k) = t(ic);
    end
    % Smith:      tau = 1.5 (t63.2 - t28.3),   td = t63.2 - tau
    % Sundaresan: tau = 0.67 (t85.3 - t35.3),  td = 1.3 t35.3 - 0.29 t85.3
    tau = [1.5*(tx(3) - tx(1)),  0.67*(tx(4) - tx(2))];
    td  = [tx(3) - tau(1),       1.3*tx(2) - 0.29*tx(4)];

    assert(all(isfinite(tau)) && all(tau>0) && norm(y-mean(y))>0, ...
        'Constante de tiempo o variacion de nivel invalida: %s', archivo);
    fprintf('\nEnsayo %s  (0 -> %.1f Hz)\n', archivos{j}, du);
    fprintf('  y0 = %.2f cm   yinf = %.2f cm   K = %.3f cm/Hz\n', y0, yf, K);
    fprintf('  t28.3 = %.1f  t35.3 = %.1f  t63.2 = %.1f  t85.3 = %.1f s\n', tx);

    figure; plot(t, y, '.', 'Color', [.6 .6 .6]); hold on; grid on
    metodo = {'Smith', 'Sundaresan'};
    for m = 1:2
        tdm = max(td(m), 0);                % un td negativo se toma como 0
        ym  = y0 + dy*(1 - exp(-max(t - tdm, 0)/tau(m)));
        RMSE = sqrt(mean((y - ym).^2));
        FIT  = 100*(1 - norm(y - ym)/norm(y - mean(y)));
        fprintf('  %-10s tau = %6.1f s  td calculado = %6.2f s  td adoptado = %6.2f s  RMSE = %.2f cm  FIT = %.1f %%\n', ...
                metodo{m}, tau(m), td(m), tdm, RMSE, FIT);
        plot(t, ym, 'LineWidth', 1.5)
    end
    plot(tx, y0 + p*dy, 'ko', 'MarkerFaceColor', 'k')
    xlabel('Tiempo desde el escalon [s]'); ylabel('Nivel [cm]');
    title(sprintf('Escalon 0 \\rightarrow %.1f Hz', du));
    legend('Datos', 'Smith', 'Sundaresan', 'Puntos 28.3/35.3/63.2/85.3 %', 'Location', 'southeast')
end
