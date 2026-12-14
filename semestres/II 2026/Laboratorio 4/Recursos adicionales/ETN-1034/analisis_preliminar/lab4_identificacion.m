%% LABORATORIO 4 - Identificacion de la planta de nivel (ETN-902 / ETN-1034)
%  Corre en MATLAB y en Octave. Ejecutar desde la carpeta lab4_analisis.
%  Genera: resultados_lab4.txt y las figuras fig1..fig4 en PNG.
clear; clc; close all;

% ------------------------------------------------------------------------
%  Datos a completar por el grupo
% ------------------------------------------------------------------------
A_TANQUE  = 1625;   % [cm^2] area del tanque superior. ESTIMADA (ver informe):
                    %        reemplazar por la medida con cinta metrica.
F_OP      = 25;     % [Hz] punto de operacion para linealizar
REAJUSTAR = false;  % true = volver a ajustar el modelo no lineal (tarda ~1 min)

if exist('diary_lab4_on', 'var') == 0
    if exist('resultados_lab4.txt', 'file'), delete('resultados_lab4.txt'); end
    diary('resultados_lab4.txt');
end

ident = leer_csv_lab4(fullfile('datos', 'L4_escalon_20261006_121610.csv'));  % 25 Hz, salida abierta
valid = leer_csv_lab4(fullfile('datos', 'L4_escalon_20261006_123706.csv'));  % 22.5 Hz, salida abierta

%% 1) Identificacion clasica: Smith y Sundaresan (escalon 0 -> 25 Hz)
on  = find(ident.f > 0);
seg = on(1):on(end);                        % tramo con el motor encendido
tt  = ident.t(seg) - ident.t(on(1));
uu  = ident.f(seg);
yy  = ident.h(seg);
y0  = median(ident.h(1:on(1)));
yss = median(yy(tt > tt(end) - 60));        % ultimo minuto = estado estacionario
dy  = yss - y0;
du  = max(uu);
K   = dy/du;

ys  = conv(yy, ones(9,1)/9, 'same');        % suavizado solo para leer tiempos
tcruce = @(p) tt(find(ys >= y0 + p*dy, 1));
t283 = tcruce(0.283); t353 = tcruce(0.353); t632 = tcruce(0.632); t853 = tcruce(0.853);

tauS = 1.5*(t632 - t283);  tdS = max(t632 - tauS, 0);
tauU = 0.67*(t853 - t353); tdU = max(1.3*t353 - 0.29*t853, 0);

fprintf('=== 1) METODOS CLASICOS - escalon 0 -> %.1f Hz (archivo %s)\n', du, ident.nombre);
fprintf('  y0 = %.2f cm, yss = %.2f cm, Dy = %.2f cm, K = Dy/Du = %.4f cm/Hz\n', y0, yss, dy, K);
fprintf('  t28.3 = %.1f s, t35.3 = %.1f s, t63.2 = %.1f s, t85.3 = %.1f s\n', t283, t353, t632, t853);
fprintf('  Smith:      tau = %.1f s, td = %.1f s\n', tauS, tdS);
fprintf('  Sundaresan: tau = %.1f s, td = %.1f s\n', tauU, tdU);

ySm = simular_fopdt(tt, uu, K, tauS, tdS, y0);
ySu = simular_fopdt(tt, uu, K, tauU, tdU, y0);
fprintf('  Ajuste sobre la misma prueba: Smith %.1f %%, Sundaresan %.1f %%\n', ...
        indice_ajuste(yy, ySm), indice_ajuste(yy, ySu));

% validacion cruzada: el modelo de 25 Hz aplicado a la prueba de 22.5 Hz
onv = find(valid.f > 0); segv = onv(1):onv(end);
ttv = valid.t(segv) - valid.t(onv(1)); uuv = valid.f(segv); yyv = valid.h(segv);
yv0 = median(valid.h(1:onv(1)));
yvS = simular_fopdt(ttv, uuv, K, tauU, tdU, yv0);
fprintf('  Validacion en 22.5 Hz (Sundaresan): ajuste %.1f %%, nivel final real %.2f cm vs modelo %.2f cm\n', ...
        indice_ajuste(yyv, yvS), yyv(end), yvS(end));
fprintf('  -> Un modelo lineal identificado con un escalon desde 0 Hz no sirve en otro punto:\n');
fprintf('     la bomba no entrega caudal bajo ~10 Hz y la descarga es de tipo Torricelli.\n\n');

figure(1);
plot(tt, yy, 'b', tt, ySm, 'r--', tt, ySu, 'g-.', 'LineWidth', 1.2); grid on;
xlabel('Tiempo desde el arranque [s]'); ylabel('Nivel [cm]');
legend('Medido (LT-101)', sprintf('Smith (\\tau = %.0f s)', tauS), ...
       sprintf('Sundaresan (\\tau = %.0f s)', tauU), 'Location', 'southeast');
title('Escalon 0 \rightarrow 25 Hz: identificacion clasica');
print('-dpng', '-r130', 'fig1_smith_sundaresan.png');

%% 2) Modelo fisico no lineal:  dh/dt = alfa (f - f0) - c sqrt(h + L)
p = [0.01026 -0.1083 0.02834 8.34 0.4];      % ajustado con las pruebas de 25 y 22.5 Hz
if REAJUSTAR
    costo = @(q) sum((simular_nivel(ident.t, ident.f, q, ident.h(1)) - ident.h).^2, 'omitnan') + ...
                 sum((simular_nivel(valid.t, valid.f, q, valid.h(1)) - valid.h).^2, 'omitnan');
    p = fminsearch(costo, p, optimset('MaxFunEvals', 2000, 'MaxIter', 2000));
end
alfa = p(1); beta = p(2); c = p(3); Ld = p(4); td = p(5); f0 = -beta/alfa;

hI = simular_nivel(ident.t, ident.f, p, ident.h(1));
hV = simular_nivel(valid.t, valid.f, p, valid.h(1));
fprintf('=== 2) MODELO FISICO NO LINEAL\n');
fprintf('  alfa = %.5f cm/(s Hz), f0 = %.2f Hz, c = %.5f cm^0.5/s, L = %.2f cm, td = %.1f s\n', ...
        alfa, f0, c, Ld, td);
fprintf('  Ajuste 25 Hz (identificacion): %.1f %%\n', indice_ajuste(ident.h, hI));
fprintf('  Ajuste 22.5 Hz (validacion):   %.1f %%\n', indice_ajuste(valid.h, hV));
fprintf('  Con A = %.0f cm^2:  q_in = %.2f (f - %.2f) cm^3/s,  k_v = %.1f cm^2.5/s\n\n', ...
        A_TANQUE, A_TANQUE*alfa, f0, A_TANQUE*c);

figure(2);
subplot(2,1,1);
plot(ident.t, ident.h, 'b', ident.t, hI, 'r--', 'LineWidth', 1.2); grid on;
ylabel('Nivel [cm]'); legend('Medido', 'Modelo no lineal', 'Location', 'northwest');
title(sprintf('Identificacion 25 Hz: ajuste %.1f %%', indice_ajuste(ident.h, hI)));
subplot(2,1,2);
plot(valid.t, valid.h, 'b', valid.t, hV, 'r--', 'LineWidth', 1.2); grid on;
xlabel('Tiempo [s]'); ylabel('Nivel [cm]'); legend('Medido', 'Modelo no lineal', 'Location', 'northwest');
title(sprintf('Validacion 22.5 Hz: ajuste %.1f %%', indice_ajuste(valid.h, hV)));
print('-dpng', '-r130', 'fig2_modelo_no_lineal.png');

%% 3) Linealizacion y espacio de estados (ETN-1034)
s0  = alfa*(F_OP - f0)/c;            % sqrt(h* + L) en el equilibrio
hs  = s0^2 - Ld;                     % nivel de equilibrio [cm]
a   = -c/(2*s0);                     % [1/s]
b   = alfa;                          % [cm/(s Hz)]
tau = -1/a;  Klin = b*tau;
Ae = a; Be = b; Ce = 1; De = 0;

fprintf('=== 3) LINEALIZACION en f* = %.1f Hz\n', F_OP);
fprintf('  Equilibrio: h* = %.2f cm\n', hs);
fprintf('  x = h - h* [cm],  u = f - f* [Hz],  y = x\n');
fprintf('  A = %.6f 1/s,  B = %.6f cm/(s Hz),  C = %d,  D = %d\n', Ae, Be, Ce, De);
fprintf('  Equivalente: G(s) = %.3f / (%.1f s + 1)  [cm/Hz]\n', Klin, tau);
fprintf('  Forma fisica: A_t dx/dt = -(k_v / (2 sqrt(h*+L))) x + (dq/df) u\n');
fprintf('                k_v = %.1f, dq/df = %.2f cm^3/(s Hz), A_t = %.0f cm^2\n\n', A_TANQUE*c, A_TANQUE*alfa, A_TANQUE);

%% 4) Discretizacion, periodo de muestreo y propiedades estructurales (adelanto Lab 5)
Tmin = tau/10; Tmax = tau/4;
Ts   = 5*ceil(Tmin/5);               % primer multiplo de 5 s dentro del rango
Ad   = exp(a*Ts); Bd = (Ad - 1)/a*b;
fprintf('=== 4) DISCRETIZACION (ZOH)\n');
fprintf('  tau/10 = %.1f s <= Ts <= tau/4 = %.1f s  ->  Ts = %d s\n', Tmin, Tmax, Ts);
fprintf('  G(z) = %.4f / (z - %.4f)\n', Bd, Ad);
fprintf('  x(k+1) = %.4f x(k) + %.4f u(k)\n', Ad, Bd);
Mc = Be; Mo = Ce;
fprintf('  rango(Mc) = %d, rango(Mo) = %d  (n = 1): controlable y observable\n\n', rank(Mc), rank(Mo));

if exist('ss', 'file') == 2 || exist('ss', 'builtin') == 5
    try
        sysc = ss(Ae, Be, Ce, De); sysd = c2d(sysc, Ts, 'zoh');
        fprintf('  (Control Toolbox) c2d confirma: Ad = %.4f, Bd = %.4f\n\n', sysd.a, sysd.b);
    catch
    end
end

%% 5) Todas las pruebas frente al modelo
lista = {'111508', 30, 'abierta, limite 20 cm'; '113136', 35, 'abierta, limite 20 cm';
         '114511', 40, 'abierta, limite 20 cm'; '115446', 20, 'cerrada';
         '120436', 25, 'cerrada'; '121610', 25, 'abierta (identificacion)';
         '123706', 22.5, 'abierta (validacion)'};
fprintf('=== 5) RESUMEN DE TODAS LAS PRUEBAS\n');
figure(3); set(gcf, 'Position', [50 50 1100 800]);
for i = 1:size(lista, 1)
    d = leer_csv_lab4(fullfile('datos', ['L4_escalon_20261006_' lista{i,1} '.csv']));
    q = p;
    if strcmp(lista{i,3}, 'cerrada'), q(3) = 0; end
    hm = simular_nivel(d.t, d.f, q, d.h(1));
    msk = true(size(d.h));
    if ~isempty(strfind(lista{i,3}, 'limite'))
        k20 = find(d.h > 19.5, 1); msk(k20:end) = false;
    end
    if strcmp(lista{i,1}, '115446'), msk(d.t > 372) = false; end
    fprintf('  %s  %4.1f Hz  salida %-26s ajuste %5.1f %%\n', lista{i,1}, lista{i,2}, ...
            lista{i,3}, indice_ajuste(d.h(msk), hm(msk)));
    subplot(4, 2, i);
    plot(d.t, d.h, 'b', d.t(msk), hm(msk), 'r--'); grid on;
    title(sprintf('%s: %.1f Hz (%s)', lista{i,1}, lista{i,2}, lista{i,3}));
end
print('-dpng', '-r110', 'fig3_todas_las_pruebas.png');
fprintf('\n  Pruebas de 30, 35 y 40 Hz: el nivel se corta en ~20 cm con la bomba encendida\n');
fprintf('  y la corriente baja; no es equilibrio fisico (algo externo limita el nivel).\n');
fprintf('  Pruebas cerradas: el modelo sin descarga sobrestima un poco el caudal.\n');

diary off;
