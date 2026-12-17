% DISENIO_PI_LAB6  Diseno del controlador PI discreto de nivel (ETN-1034, Lab 6).
%   1) Lazo abierto: modelo linealizado y ensayo del 12/11/2026 a 26 Hz.
%   2) Periodo de muestreo de la interrupcion STI.
%   3) Sintonia SIMC (Skogestad) con la regla de la mitad y criterios para tau_c.
%   4) Discretizacion (Tustin), ecuacion de diferencias, lugar de las raices y margenes.
%   5) Simulacion con la planta NO lineal, saturacion 0-40 Hz, resolucion 0.1 Hz
%      y retardo Modbus: PI disenado frente al PI experimental del bloque PID.
%   Salidas: figuras pi_*.png y diseno_pi.mat (las usa construir_lazo_pi.m).
%   MATLAB R2016a + Control System Toolbox. Ejecutar desde esta carpeta.
clear; clc; close all;
root = fileparts(mfilename('fullpath'));
P = parametros_planta();

%% 1. Lazo abierto
fprintf('=== 1. Lazo abierto ===\n');
fprintf('Punto de operacion: u = %.1f Hz, h = %.3f cm\n', P.ub, P.hb);
G = ss(P.A, P.B, P.C, P.D);
disp('Funcion de transferencia linealizada G(s) = dh/du [cm/Hz]:'); zpk(G)
fprintf('K = %.3f cm/Hz,  tau = %.1f s,  ta = %.2f s\n', P.K, P.tau, P.ta);
inf_la = stepinfo(G);
fprintf('Escalon lineal: tiempo de subida %.0f s, establecimiento (2%%) %.0f s\n', ...
        inf_la.RiseTime, inf_la.SettlingTime);

% Ensayo 0 -> 26 Hz del Laboratorio 4 frente al modelo no lineal en lazo abierto
dir26 = fullfile(root,'..','..','..','Laboratorio 4','Entregables','ETN-902','Telemetria');
csv26 = dir(fullfile(dir26,'escalon_26Hz_*.csv'));
figure('Name','Lazo abierto','Position',[80 80 900 420]);
if ~isempty(csv26)
    d = readtable(fullfile(dir26, csv26(1).name));
    i0 = find(strcmp(d.fase,'escalon'), 1);
    te = d.t_s(i0:end) - d.t_s(i0); ye = d.nivel_cm(i0:end); h0e = mean(d.nivel_cm(1:i0-1));
    dt = 0.01; tt = 0:dt:te(end); hh = zeros(size(tt)); h = h0e; f = 0;
    for n = 1:numel(tt)
        hh(n) = h;
        h = max(h + dt*(max(P.kf*f + P.k0,0) - P.c*sqrt(h + P.H)), 0);
        f = f + dt*(26 - f)/P.ta;
    end
    plot(te/60, ye, '.', 'Color', [0.6 0.6 0.6]); hold on;
    plot(tt/60, hh, 'b', 'LineWidth', 1.5);
    legend('Medido (12/11/2026)', 'Modelo no lineal (Lab 4)', 'Location', 'southeast');
    title('Respuesta en lazo abierto: escalon 0 \rightarrow 26 Hz');
else
    step(G*1); title('Respuesta lineal a +1 Hz (no se encontro el CSV del Lab 4)');
end
grid on; xlabel('Tiempo [min]'); ylabel('Nivel [cm]');
print(gcf, '-dpng', '-r200', fullfile(root, 'pi_lazo_abierto.png'));

%% 2. Periodo de muestreo
fprintf('\n=== 2. Periodo de muestreo ===\n');
tc_ref = 50;   % constante de lazo cerrado de referencia (ver seccion 3)
fprintf('Regla wc*Ts = 0.15 a 0.5 (Astrom-Wittenmark): Ts <= %.1f a %.1f s\n', 0.15*tc_ref, 0.5*tc_ref);
fprintf('Regla ws >= 20 wb (Franklin-Powell-Workman): Ts <= %.1f s\n', 2*pi*tc_ref/20);
fprintf('Cota inferior: ciclo Modbus escritura+lectura ~%.1f s\n', P.retardo);
fprintf('Se elige Ts = %.1f s (tambien sirve al LQR del Lab 7, ta = %.2f s)\n', P.Ts, P.ta);

%% 3. Sintonia SIMC con la regla de la mitad
fprintf('\n=== 3. Sintonia PI (SIMC) ===\n');
th0   = P.Ts/2 + P.retardo;     % retardo del retenedor + escritura Modbus
tau1p = P.tau + P.ta/2;          % regla de la mitad
thp   = th0 + P.ta/2;
fprintf('Modelo de primer orden equivalente: K = %.3f, tau1 = %.1f s, theta = %.3f s\n', P.K, tau1p, thp);
dr_max = 5;                                   % cm, mayor escalon de referencia previsto
Kc_act = (P.umax - P.ub)/dr_max;              % accion proporcional inicial <= rango disponible
Kc_rui = P.dq/P.ruido;                        % ruido del nivel no debe mover la salida > 0.1 Hz
tc_act = tau1p/(P.K*Kc_act) - thp;
tc_rui = tau1p/(P.K*Kc_rui) - thp;
fprintf('Criterio actuador: Kc <= %.2f Hz/cm -> tau_c >= %.1f s\n', Kc_act, tc_act);
fprintf('Criterio ruido:    Kc <= %.2f Hz/cm -> tau_c >= %.1f s\n', Kc_rui, tc_rui);
fprintf('Criterio robustez SIMC: tau_c >= theta = %.2f s\n', thp);
tc = 10*ceil(max([tc_act tc_rui thp])/10);
Kc = tau1p/(P.K*(tc + thp));
Ti_simc = min(tau1p, 4*(tc + thp));
Ti = tau1p;                                   % servo: cancela el polo del tanque
Kc = round(Kc*100)/100; Ti = round(Ti);
fprintf('tau_c elegido = %d s\n', tc);
fprintf('Kc = %.2f Hz/cm,  Ti = %d s (%.2f min)   [SIMC con Ti = min(tau1, 4(tc+theta)) = %.0f s]\n', ...
        Kc, Ti, Ti/60, Ti_simc);

%% 4. Discretizacion, ecuacion de diferencias, lugar de las raices y margenes
fprintf('\n=== 4. Discretizacion ===\n');
s = tf('s');
Cs = Kc*(1 + 1/(Ti*s));
Cz = c2d(Cs, P.Ts, 'tustin');
[nz, dz] = tfdata(Cz, 'v');
b0 = nz(1); b1 = nz(2); q = Kc*P.Ts/(2*Ti);
fprintf('D(z) = (%.5f %+.5f z^-1)/(1 - z^-1)\n', b0, b1);
fprintf('u(k) = u(k-1) + %.5f e(k) %+.5f e(k-1)\n', b0, b1);
fprintf('Forma posicional en el PLC: I(k) = I(k-1) + q[e(k)+e(k-1)], q = %.6f; u = ub + Kc e + I\n', q);
Gd = G; Gd.InputDelay = th0;
[Gm, Pm, Wcg, Wcp] = margin(Cs*Gd);
fprintf('Margen de fase %.1f grados en %.4f rad/s; margen de ganancia %.1f (%.1f dB)\n', ...
        Pm, Wcp, Gm, 20*log10(Gm));
figure('Name','Margenes','Position',[80 80 800 600]); margin(Cs*Gd); grid on;
print(gcf, '-dpng', '-r200', fullfile(root, 'pi_bode_margenes.png'));

Gz = c2d(G, P.Ts, 'zoh');
Lz = c2d(tf([Ti 1],[Ti 0]), P.Ts, 'tustin')*Gz;     % D(z)/Kc * G(z)
pcl = pole(feedback(Kc*Lz, 1));
fprintf('Polos de lazo cerrado (z): '); fprintf('%.4f  ', pcl); fprintf('  -> tau equivalentes: '); fprintf('%.1f s  ', -P.Ts./log(abs(pcl))); fprintf('\n');
figure('Name','Lugar de las raices','Position',[80 80 760 600]);
rlocus(Lz); hold on; plot(real(pcl), imag(pcl), 'rs', 'MarkerSize', 10, 'LineWidth', 2);
zgrid; axis([0.4 1.05 -0.3 0.3]); title(sprintf('Lugar de las raices de D(z)G(z); cuadrados: Kc = %.2f', Kc));
print(gcf, '-dpng', '-r200', fullfile(root, 'pi_lugar_raices.png'));

%% 5. Simulacion no lineal: PI disenado frente al PI experimental
fprintf('\n=== 5. Simulacion con la planta no lineal ===\n');
seq = [0 15; 60 17; 960 13; 1860 19; 2760 22]; T = 3660;
tramos = [60 960 15 17; 960 1860 17 13; 1860 2760 13 19; 2760 3660 19 22];
ctrl  = struct('tipo','PI','Kc',Kc,'Ti',Ti);
ctrlE = struct('tipo','PI','Kc',2.00*40/33,'Ti',180);   % bloque PID: Kc = 2.00 (cuentas), Ti = 3.00 min
o  = sim_lazo_nivel(P, ctrl,  seq, T, 15, P.ueq(15));
oE = sim_lazo_nivel(P, ctrlE, seq, T, 15, P.ueq(15));
fprintf('%-10s | %-28s | %-28s\n', 'Escalon', 'PI disenado: ts  Mp  u', 'PI experimental: ts  Mp  u');
for j = 1:size(tramos,1)
    m  = metricas_tramo(o,  tramos(j,1), tramos(j,2), tramos(j,3), tramos(j,4), P.Ts);
    mE = metricas_tramo(oE, tramos(j,1), tramos(j,2), tramos(j,3), tramos(j,4), P.Ts);
    fprintf('%2d -> %2d cm | %4.0f s %4.1f %% [%4.1f,%4.1f] | %4.0f s %4.1f %% [%4.1f,%4.1f]\n', ...
        tramos(j,3), tramos(j,4), m.ts, m.Mp, m.umin, m.umax, mE.ts, mE.Mp, mE.umin, mE.umax);
end
figure('Name','Escalones','Position',[80 80 900 650]);
subplot(2,1,1);
plot(o(:,1)/60, o(:,2), 'k--', o(:,1)/60, o(:,3), 'b', oE(:,1)/60, oE(:,3), 'r', 'LineWidth', 1.3);
grid on; ylabel('Nivel [cm]');
legend('Referencia', sprintf('PI disenado (Kc=%.2f, Ti=%d s)', Kc, Ti), 'PI experimental (Kc=2.42, Ti=180 s)', 'Location', 'southeast');
title('Lazo cerrado simulado: planta no lineal, Ts = 1 s, 0-40 Hz, 0.1 Hz, retardo 0.5 s');
subplot(2,1,2);
stairs(o(:,1)/60, o(:,5), 'b'); hold on; stairs(oE(:,1)/60, oE(:,5), 'r');
grid on; ylabel('Consigna u [Hz]'); xlabel('Tiempo [min]'); legend('PI disenado', 'PI experimental');
print(gcf, '-dpng', '-r200', fullfile(root, 'pi_respuesta_escalones.png'));

% Arranque con el tanque vacio
oV  = sim_lazo_nivel(P, ctrl,  [0 15], 900, 0, 0);
oVE = sim_lazo_nivel(P, ctrlE, [0 15], 900, 0, 0);
i90 = find(oV(:,3) >= 13.5, 1);
fprintf('Arranque desde vacio a 15 cm: t90 = %.0f s, nivel maximo %.2f cm (experimental: %.2f cm)\n', ...
        oV(i90,1), max(oV(:,3)), max(oVE(:,3)));
figure('Name','Arranque','Position',[80 80 900 600]);
subplot(2,1,1); plot(oV(:,1), oV(:,2), 'k--', oV(:,1), oV(:,3), 'b', oVE(:,1), oVE(:,3), 'r', 'LineWidth', 1.3);
grid on; ylabel('Nivel [cm]'); legend('Referencia', 'PI disenado', 'PI experimental', 'Location', 'southeast');
title('Arranque con el tanque vacio (referencia 15 cm)');
subplot(2,1,2); stairs(oV(:,1), oV(:,5), 'b'); hold on; stairs(oVE(:,1), oVE(:,5), 'r');
grid on; ylabel('u [Hz]'); xlabel('Tiempo [s]');
print(gcf, '-dpng', '-r200', fullfile(root, 'pi_arranque_vacio.png'));

% Efecto del ruido del sensor en regimen (20 cm)
oR = sim_lazo_nivel(P, ctrl, [0 20], 1500, 20, P.ueq(20), struct('ruido', P.ruido, 'cuantizar', false));
fprintf('Ruido %.2f cm: desviacion estandar de u = %.2f Hz (resolucion del variador %.1f Hz)\n', ...
        P.ruido, std(oR(300:end,5)), P.dq);

%% 6. Valores para el PLC
fprintf('\n=== 6. Constantes para la tabla F13 del PLC ===\n');
fprintf('F13:20 ub = %.1f   F13:22 Ts = %.1f   F13:23 umax = %.1f   F13:24 umin = %.1f\n', P.ub, P.Ts, P.umax, P.umin);
fprintf('F13:25 Kc = %.2f   F13:26 Ti = %d\n', Kc, Ti);
save(fullfile(root, 'diseno_pi.mat'), 'P', 'Kc', 'Ti', 'q', 'b0', 'b1', 'tc', 'th0', 'tau1p', 'thp', 'Pm', 'Gm', 'Wcp');
