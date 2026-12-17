% DISENIO_LQR_LAB7  Realimentacion de estados optima (LQR) con accion integral
%   para la planta de nivel (ETN-1034, Laboratorio 7). MATLAB R2016a.
%   1) Discretizacion de A, B con retenedor de orden cero (Ts de la STI).
%   2) Controlabilidad del sistema aumentado con el integrador y observabilidad.
%   3) Pesos Q y R por la regla de Bryson y ganancia K con dlqr.
%   4) Sensibilidad a los pesos (tabla) y justificacion de la eleccion.
%   5) Forma de la guia u = -Kx + Kr r sin integrador: error con planta perturbada.
%   6) Simulacion no lineal (0-40 Hz, 0.1 Hz, retardo Modbus) frente al PI del Lab 6.
%   7) Margenes del lazo abierto en la entrada de la planta.
%   Salidas: figuras lqr_*.png y diseno_lqr.mat (para construir_lazo_lqr.m).
clear; clc; close all;
root = fileparts(mfilename('fullpath'));
P = parametros_planta();
Ts = P.Ts;

%% 1. Discretizacion
fprintf('=== 1. Discretizacion (ZOH, Ts = %g s) ===\n', Ts);
sysc = ss(P.A, P.B, P.C, P.D);
sysd = c2d(sysc, Ts, 'zoh');
G = sysd.A; H = sysd.B;
Mx = expm([P.A P.B; zeros(1,3)]*Ts);
fprintf('G =\n'); disp(G); fprintf('H =\n'); disp(H);
fprintf('Comprobacion con expm: |G - G_expm| = %.2e, |H - H_expm| = %.2e\n', norm(G - Mx(1:2,1:2)), norm(H - Mx(1:2,3)));
fprintf('Polos: eig(G) = [%.6f %.6f];  exp(eig(A)Ts) = [%.6f %.6f]\n', sort(eig(G)), sort(exp(eig(P.A)*Ts)));

%% 2. Controlabilidad y observabilidad
fprintf('\n=== 2. Controlabilidad y observabilidad ===\n');
Ga = [G zeros(2,1); -Ts*P.C 1];
Ha = [H; 0];
fprintf('rango ctrb(G,H) = %d de 2;  rango ctrb(Ga,Ha) = %d de 3\n', rank(ctrb(G,H)), rank(ctrb(Ga,Ha)));
fprintf('rango obsv(G,C) con C = [1 0] (solo nivel) = %d de 2\n', rank(obsv(G,P.C)));

%% 3. Regla de Bryson
fprintf('\n=== 3. Pesos por la regla de Bryson ===\n');
hmax = 2;                 % cm, desviacion de nivel aceptable en un transitorio
fmax = P.umax - P.ub;     % Hz, rango de frecuencia disponible sobre el punto de operacion
vmax = 60;                % cm*s, error acumulado aceptable (2 cm durante 30 s)
dumax = P.umax - P.ub;    % Hz, accion de control maxima disponible
Q = diag([1/hmax^2 1/fmax^2 1/vmax^2]);
R = 1/dumax^2;
[K, S, pz] = dlqr(Ga, Ha, Q, R);
fprintf('Q = diag(%.4g, %.4g, %.4g),  R = %.4g\n', diag(Q), R);
fprintf('K = [K1 K2 K3] = [%.4f %.4f %.5f]\n', K);
fprintf('Polos de lazo cerrado |z| = '); fprintf('%.4f  ', abs(pz)); fprintf('\n');
fprintf('Constantes de tiempo equivalentes -Ts/ln|z| = '); fprintf('%.1f s  ', -Ts./log(abs(pz))); fprintf('\n');

%% 4. Sensibilidad a los pesos
fprintf('\n=== 4. Sensibilidad a hmax y vmax (fmax = umax = %g Hz) ===\n', dumax);
seq = [0 15; 60 17; 960 13; 1860 19; 2760 22]; T = 3660;
tramos = [60 960 15 17; 960 1860 17 13; 1860 2760 13 19; 2760 3660 19 22];
casos = [1 30; 1 60; 2 30; 2 60; 3 60; 2 120];
fprintf(' hmax  vmax |   K1      K2      K3     | ts medio  Mp max  u max  sigma_u\n');
for j = 1:size(casos,1)
    Qj = diag([1/casos(j,1)^2 1/fmax^2 1/casos(j,2)^2]);
    Kj = dlqr(Ga, Ha, Qj, R);
    oj = sim_lazo_nivel(P, struct('tipo','LQR','K',Kj), seq, T, 15, P.ueq(15));
    ts = 0; mp = 0;
    for i = 1:size(tramos,1)
        mm = metricas_tramo(oj, tramos(i,1), tramos(i,2), tramos(i,3), tramos(i,4), Ts);
        ts = ts + mm.ts/size(tramos,1); mp = max(mp, mm.Mp);
    end
    oR = sim_lazo_nivel(P, struct('tipo','LQR','K',Kj), [0 20], 1500, 20, P.ueq(20), struct('ruido',P.ruido,'cuantizar',false));
    marca = ''; if casos(j,1) == hmax && casos(j,2) == vmax, marca = '  <- elegido'; end
    fprintf(' %4g  %4g | %7.3f %7.4f %8.5f | %6.0f s %6.1f %% %6.1f %6.2f Hz%s\n', casos(j,:), Kj, ts, mp, max(oj(:,5)), std(oR(300:end,5)), marca);
end

%% 5. Forma de la guia sin integrador: u = -K x + Kr r
fprintf('\n=== 5. Sin integrador (u = -Kx + Kr r) ===\n');
K0 = dlqr(G, H, diag([1/hmax^2 1/fmax^2]), R);
Kr = 1/(P.C*((eye(2) - G + H*K0)\H));
fprintf('K0 = [%.4f %.4f], Kr = %.4f\n', K0, Kr);
Pp = P; Pp.c = 1.05*P.c;                        % planta con 5 %% mas descarga
f15p = (Pp.c*sqrt(15 + P.H) - P.k0)/P.kf;
c0 = struct('tipo','LQR0','K',K0,'Kr',Kr); cI = struct('tipo','LQR','K',K);
o0n = sim_lazo_nivel(P, c0, seq, T, 15, P.ueq(15));
o0p = sim_lazo_nivel(P, c0, seq, T, 15, f15p, struct('planta', Pp));
oIp = sim_lazo_nivel(P, cI, seq, T, 15, f15p, struct('planta', Pp));
fprintf('Error final [cm] por escalon:     ');  fprintf('%5d->%-3d', tramos(:,3:4)'); fprintf('\n');
etiq = {'sin integrador, planta nominal', 'sin integrador, c + 5 %', 'con integrador, c + 5 %'};
oo = {o0n, o0p, oIp};
for j = 1:3
    fprintf('%-32s', etiq{j});
    for i = 1:size(tramos,1)
        mm = metricas_tramo(oo{j}, tramos(i,1), tramos(i,2), tramos(i,3), tramos(i,4), Ts); fprintf('%+9.3f', mm.ess);
    end
    fprintf('\n');
end
figure('Name','Sin integrador','Position',[80 80 900 420]);
plot(o0p(:,1)/60, o0p(:,2), 'k--', o0p(:,1)/60, o0p(:,3), 'r', oIp(:,1)/60, oIp(:,3), 'b', 'LineWidth', 1.3);
grid on; xlabel('Tiempo [min]'); ylabel('Nivel [cm]');
legend('Referencia', 'u = -Kx + K_r r (sin integrador)', 'LQR con integrador', 'Location', 'southeast');
title('Planta con 5 % mas de descarga que el modelo');
print(gcf, '-dpng', '-r200', fullfile(root, 'lqr_sin_integrador.png'));

%% 6. Simulacion no lineal y comparacion con el PI del Lab 6
fprintf('\n=== 6. Simulacion no lineal ===\n');
fpi = fullfile(root, '..', '..', '..', 'Laboratorio 6', 'Entregables', 'ETN-1034', 'diseno_pi.mat');
if exist(fpi, 'file'), dpi = load(fpi); Kc = dpi.Kc; Ti = dpi.Ti; else Kc = 2.29; Ti = 388; end
cP = struct('tipo','PI','Kc',Kc,'Ti',Ti);
o  = sim_lazo_nivel(P, cI, seq, T, 15, P.ueq(15));
oP = sim_lazo_nivel(P, cP, seq, T, 15, P.ueq(15));
fprintf('%-10s | %-26s | %-26s\n', 'Escalon', 'LQR: ts  Mp  u', 'PI Lab 6: ts  Mp  u');
for i = 1:size(tramos,1)
    m  = metricas_tramo(o,  tramos(i,1), tramos(i,2), tramos(i,3), tramos(i,4), Ts);
    mP = metricas_tramo(oP, tramos(i,1), tramos(i,2), tramos(i,3), tramos(i,4), Ts);
    fprintf('%2d -> %2d cm | %4.0f s %4.1f %% [%4.1f,%4.1f] | %4.0f s %4.1f %% [%4.1f,%4.1f]\n', tramos(i,3), tramos(i,4), ...
        m.ts, m.Mp, m.umin, m.umax, mP.ts, mP.Mp, mP.umin, mP.umax);
end
figure('Name','Escalones','Position',[80 80 900 650]);
subplot(2,1,1);
plot(o(:,1)/60, o(:,2), 'k--', o(:,1)/60, o(:,3), 'b', oP(:,1)/60, oP(:,3), 'r', 'LineWidth', 1.3);
grid on; ylabel('Nivel [cm]'); legend('Referencia', 'LQR con integrador', sprintf('PI Lab 6 (Kc=%.2f, Ti=%d s)', Kc, Ti), 'Location', 'southeast');
title('Lazo cerrado simulado: planta no lineal, Ts = 1 s, 0-40 Hz, 0.1 Hz, retardo 0.5 s');
subplot(2,1,2); stairs(o(:,1)/60, o(:,5), 'b'); hold on; stairs(oP(:,1)/60, oP(:,5), 'r');
grid on; ylabel('Consigna u [Hz]'); xlabel('Tiempo [min]'); legend('LQR', 'PI');
print(gcf, '-dpng', '-r200', fullfile(root, 'lqr_respuesta_escalones.png'));

oV  = sim_lazo_nivel(P, cI, [0 15], 900, 0, 0);
oVP = sim_lazo_nivel(P, cP, [0 15], 900, 0, 0);
i90 = find(oV(:,3) >= 13.5, 1);
fprintf('Arranque desde vacio a 15 cm: t90 = %.0f s, nivel maximo %.2f cm (PI: %.2f cm)\n', oV(i90,1), max(oV(:,3)), max(oVP(:,3)));
figure('Name','Arranque','Position',[80 80 900 600]);
subplot(2,1,1); plot(oV(:,1), oV(:,2), 'k--', oV(:,1), oV(:,3), 'b', oVP(:,1), oVP(:,3), 'r', 'LineWidth', 1.3);
grid on; ylabel('Nivel [cm]'); legend('Referencia', 'LQR', 'PI', 'Location', 'southeast');
title('Arranque con el tanque vacio (referencia 15 cm)');
subplot(2,1,2); stairs(oV(:,1), oV(:,5), 'b'); hold on; stairs(oVP(:,1), oVP(:,5), 'r');
grid on; ylabel('u [Hz]'); xlabel('Tiempo [s]');
print(gcf, '-dpng', '-r200', fullfile(root, 'lqr_arranque_vacio.png'));

figure('Name','Polos','Position',[80 80 600 560]);
th = linspace(0, 2*pi, 400); plot(cos(th), sin(th), 'k:'); hold on;
pa = eig(Ga);
plot(real(pa), imag(pa), 'kx', 'MarkerSize', 12, 'LineWidth', 2);
plot(real(pz), imag(pz), 'bo', 'MarkerSize', 10, 'LineWidth', 2);
axis equal; axis([0.3 1.1 -0.4 0.4]); grid on;
legend('Circulo unitario', 'Lazo abierto (Ga)', 'Lazo cerrado (Ga - Ha K)', 'Location', 'southwest');
title('Polos del sistema aumentado en el plano z');
print(gcf, '-dpng', '-r200', fullfile(root, 'lqr_polos.png'));

%% 7. Margenes con el lazo abierto en la entrada de la planta
Lz = ss(Ga, Ha, K, 0, Ts);
[Gm, Pm, Wcg, Wcp] = margin(Lz);
fprintf('\n=== 7. Margenes (lazo abierto en la entrada) ===\n');
fprintf('Margen de fase %.1f grados en %.4f rad/s; margen de ganancia %.1f\n', Pm, Wcp, Gm);

%% 8. Valores para el PLC
fprintf('\n=== 8. Constantes para la tabla F13 del PLC ===\n');
fprintf('F13:28 K1 = %.3f   F13:29 K2 = %.4f   F13:30 K3 = %.5f\n', K);
save(fullfile(root, 'diseno_lqr.mat'), 'P', 'G', 'H', 'Ga', 'Ha', 'Q', 'R', 'K', 'pz', 'K0', 'Kr', 'hmax', 'fmax', 'vmax', 'Pm', 'Gm');
