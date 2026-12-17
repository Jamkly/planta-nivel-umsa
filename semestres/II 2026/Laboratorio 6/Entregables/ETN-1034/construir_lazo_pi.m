% CONSTRUIR_LAZO_PI  Modelo Simulink del lazo de nivel con el PI discreto del PLC.
%   Ejecutar despues de disenio_pi_lab6.m (usa diseno_pi.mat). MATLAB R2016a.
%   Crea lazo_pi.slx con:
%     - Planta no lineal (Lab 4) con salidas nivel y frecuencia del motor.
%     - Muestreo Ts (ZOH), PI discreto en forma posicional con integracion
%       trapezoidal y anti-windup por integracion condicionada (igual que la STI).
%     - Saturacion 0-40 Hz, resolucion 0.1 Hz y retardo de escritura Modbus.
%   Simula la secuencia de referencias del diseno y el arranque con tanque vacio,
%   compara con sim_lazo_nivel.m y guarda las figuras lazo_pi_*.png.
clear; clc; close all;
root = fileparts(mfilename('fullpath'));
load(fullfile(root, 'diseno_pi.mat'));
kf = P.kf; k0 = P.k0; c = P.c; H = P.H; ta = P.ta;
ub = P.ub; Ts = P.Ts; umin = P.umin; umax = P.umax; dq = P.dq; retardo = P.retardo;
% Caso 1: escalones desde el equilibrio en 15 cm
seq_pi = [0 15; 60 17; 960 13; 1860 19; 2760 22]; Tfin = 3660;
h0 = 15; f0 = P.ueq(15); I0 = P.ueq(15) - ub; e10 = 0;

m = 'lazo_pi';
if bdIsLoaded(m), close_system(m, 0); end
new_system(m); open_system(m);
set_param(m, 'Solver', 'ode45', 'MaxStep', '0.1', 'StopTime', 'Tfin');

% ---------------- Planta no lineal ----------------
pl = [m '/Planta no lineal'];
add_block('built-in/Subsystem', pl, 'Position', [560 95 700 175], 'BackgroundColor', 'cyan');
add_block('built-in/Inport',  [pl '/u_Hz'], 'Position', [25 103 55 117]);
add_block('built-in/Outport', [pl '/h_cm'], 'Position', [1030 103 1060 117]);
add_block('built-in/Outport', [pl '/f_Hz'], 'Position', [1030 203 1060 217]);
add_block('simulink/Math Operations/Sum', [pl '/Error motor'], 'Inputs', '+-', 'IconShape', 'rectangular', 'Position', [130 90 160 130]);
add_block('simulink/Math Operations/Gain', [pl '/Inversa ta'], 'Gain', '1/ta', 'Position', [210 90 270 130]);
add_block('simulink/Continuous/Integrator', [pl '/Frecuencia'], 'InitialCondition', 'f0', 'Position', [330 90 375 130]);
add_block('simulink/Math Operations/Gain', [pl '/Ganancia caudal'], 'Gain', 'kf', 'Position', [435 90 495 130]);
add_block('simulink/Math Operations/Bias', [pl '/Offset caudal'], 'Bias', 'k0', 'Position', [555 90 615 130]);
add_block('simulink/Discontinuities/Saturation', [pl '/Caudal no negativo'], 'LowerLimit', '0', 'UpperLimit', 'inf', 'Position', [675 90 735 130]);
add_block('simulink/Math Operations/Sum', [pl '/Balance'], 'Inputs', '+-', 'IconShape', 'rectangular', 'Position', [805 90 835 130]);
add_block('simulink/Continuous/Integrator', [pl '/Nivel'], 'InitialCondition', 'h0', 'LimitOutput', 'on', ...
          'LowerSaturationLimit', '0', 'UpperSaturationLimit', 'inf', 'Position', [895 90 945 130]);
add_block('simulink/Math Operations/Bias', [pl '/Carga hidraulica'], 'Bias', 'H', 'Position', [780 270 850 310], 'Orientation', 'left');
add_block('simulink/Math Operations/Sqrt', [pl '/Raiz carga'], 'Position', [640 270 700 310], 'Orientation', 'left');
add_block('simulink/Math Operations/Gain', [pl '/Descarga'], 'Gain', 'c', 'Position', [500 270 560 310], 'Orientation', 'left');
LP = {'u_Hz/1','Error motor/1'; 'Error motor/1','Inversa ta/1'; 'Inversa ta/1','Frecuencia/1';
      'Frecuencia/1','Error motor/2'; 'Frecuencia/1','Ganancia caudal/1'; 'Frecuencia/1','f_Hz/1';
      'Ganancia caudal/1','Offset caudal/1'; 'Offset caudal/1','Caudal no negativo/1';
      'Caudal no negativo/1','Balance/1'; 'Balance/1','Nivel/1'; 'Nivel/1','h_cm/1';
      'Nivel/1','Carga hidraulica/1'; 'Carga hidraulica/1','Raiz carga/1'; 'Raiz carga/1','Descarga/1';
      'Descarga/1','Balance/2'};
for i = 1:size(LP,1), add_line(pl, LP{i,1}, LP{i,2}, 'autorouting', 'on'); end

% ---------------- PI discreto (STI) ----------------
pc = [m '/PI discreto STI'];
add_block('built-in/Subsystem', pc, 'Position', [250 90 400 180], 'BackgroundColor', 'yellow');
add_block('built-in/Inport',  [pc '/r_cm'], 'Position', [20 83 50 97]);
add_block('built-in/Inport',  [pc '/h_cm'], 'Position', [20 143 50 157]);
add_block('built-in/Outport', [pc '/u_Hz'], 'Position', [1010 113 1040 127]);
add_block('simulink/Math Operations/Sum', [pc '/Error'], 'Inputs', '+-', 'IconShape', 'rectangular', 'Position', [100 100 130 140]);
add_block('simulink/Discrete/Unit Delay', [pc '/Error anterior'], 'SampleTime', 'Ts', 'Position', [180 200 220 240]);
add_block('simulink/Math Operations/Sum', [pc '/Suma errores'], 'Inputs', '++', 'IconShape', 'rectangular', 'Position', [270 190 300 230]);
add_block('simulink/Math Operations/Gain', [pc '/q'], 'Gain', 'q', 'Position', [340 190 390 230]);
add_block('simulink/Math Operations/Sum', [pc '/I tentativa'], 'Inputs', '++', 'IconShape', 'rectangular', 'Position', [450 190 480 230]);
add_block('simulink/Discrete/Unit Delay', [pc '/Integral anterior'], 'SampleTime', 'Ts', 'Position', [450 300 490 340], 'Orientation', 'left');
add_block('simulink/Math Operations/Gain', [pc '/Kc'], 'Gain', 'Kc', 'Position', [340 100 390 140]);
add_block('simulink/Sources/Constant', [pc '/ub'], 'Value', 'ub', 'Position', [450 40 490 70]);
add_block('simulink/Math Operations/Sum', [pc '/u calculada'], 'Inputs', '+++', 'IconShape', 'rectangular', 'Position', [560 80 590 160]);
add_block('simulink/Discontinuities/Saturation', [pc '/Saturacion 0-40 Hz'], 'LowerLimit', 'umin', 'UpperLimit', 'umax', 'Position', [880 100 940 140]);
add_block('simulink/Logic and Bit Operations/Compare To Constant', [pc '/u mayor umax'], 'relop', '>', 'const', 'umax', 'Position', [660 230 720 260]);
add_block('simulink/Logic and Bit Operations/Compare To Constant', [pc '/u menor umin'], 'relop', '<', 'const', 'umin', 'Position', [660 290 720 320]);
add_block('simulink/Logic and Bit Operations/Compare To Constant', [pc '/e positivo'], 'relop', '>', 'const', '0', 'Position', [660 350 720 380]);
add_block('simulink/Logic and Bit Operations/Compare To Constant', [pc '/e negativo'], 'relop', '<', 'const', '0', 'Position', [660 410 720 440]);
add_block('simulink/Logic and Bit Operations/Logical Operator', [pc '/Satura arriba'], 'Operator', 'AND', 'Inputs', '2', 'Position', [780 240 810 280]);
add_block('simulink/Logic and Bit Operations/Logical Operator', [pc '/Satura abajo'], 'Operator', 'AND', 'Inputs', '2', 'Position', [780 330 810 370]);
add_block('simulink/Logic and Bit Operations/Logical Operator', [pc '/Bloquear integral'], 'Operator', 'OR', 'Inputs', '2', 'Position', [850 280 880 320]);
add_block('simulink/Signal Routing/Switch', [pc '/Integracion condicionada'], 'Criteria', 'u2 ~= 0', 'Position', [600 290 640 350], 'Orientation', 'left');
ud = {[pc '/Error anterior'], 'e10'; [pc '/Integral anterior'], 'I0'};
for i = 1:2
    try, set_param(ud{i,1}, 'InitialCondition', ud{i,2}); catch, set_param(ud{i,1}, 'X0', ud{i,2}); end
end
LC = {'r_cm/1','Error/1'; 'h_cm/1','Error/2'; 'Error/1','Error anterior/1'; 'Error/1','Suma errores/1';
      'Error anterior/1','Suma errores/2'; 'Suma errores/1','q/1'; 'q/1','I tentativa/1'; 'Integral anterior/1','I tentativa/2';
      'Error/1','Kc/1'; 'ub/1','u calculada/1'; 'Kc/1','u calculada/2'; 'I tentativa/1','u calculada/3';
      'u calculada/1','Saturacion 0-40 Hz/1'; 'Saturacion 0-40 Hz/1','u_Hz/1';
      'u calculada/1','u mayor umax/1'; 'u calculada/1','u menor umin/1'; 'Error/1','e positivo/1'; 'Error/1','e negativo/1';
      'u mayor umax/1','Satura arriba/1'; 'e positivo/1','Satura arriba/2'; 'u menor umin/1','Satura abajo/1'; 'e negativo/1','Satura abajo/2';
      'Satura arriba/1','Bloquear integral/1'; 'Satura abajo/1','Bloquear integral/2';
      'Integral anterior/1','Integracion condicionada/1'; 'Bloquear integral/1','Integracion condicionada/2';
      'I tentativa/1','Integracion condicionada/3'; 'Integracion condicionada/1','Integral anterior/1'};
for i = 1:size(LC,1), add_line(pc, LC{i,1}, LC{i,2}, 'autorouting', 'on'); end

% ---------------- Lazo ----------------
add_block('simulink/Sources/From Workspace', [m '/Referencia'], 'VariableName', 'seq_pi', 'Interpolate', 'off', ...
          'OutputAfterFinalValue', 'Holding final value', 'Position', [20 95 110 125]);
add_block('simulink/Discrete/Zero-Order Hold', [m '/Muestreo r'], 'SampleTime', 'Ts', 'Position', [150 95 185 125]);
add_block('simulink/Discrete/Zero-Order Hold', [m '/Muestreo h (STI)'], 'SampleTime', 'Ts', 'Position', [150 225 185 255], 'Orientation', 'left');
add_block('simulink/Discontinuities/Quantizer', [m '/Resolucion 0.1 Hz'], 'QuantizationInterval', 'dq', 'Position', [430 115 470 145]);
add_block('simulink/Continuous/Transport Delay', [m '/Escritura Modbus'], 'DelayTime', 'retardo', 'InitialOutput', 'f0', 'Position', [490 115 530 145]);
add_block('simulink/Signal Routing/Mux', [m '/Senales'], 'Inputs', '4', 'Position', [800 60 810 240]);
add_block('simulink/Sinks/Scope', [m '/Scope'], 'Position', [870 70 910 110]);
add_block('simulink/Sinks/To Workspace', [m '/Registro'], 'VariableName', 'sim_pi', 'SaveFormat', 'Structure With Time', ...
          'SampleTime', 'Ts', 'Position', [870 180 960 210]);
LT = {'Referencia/1','Muestreo r/1'; 'Muestreo r/1','PI discreto STI/1'; 'Muestreo h (STI)/1','PI discreto STI/2';
      'PI discreto STI/1','Resolucion 0.1 Hz/1'; 'Resolucion 0.1 Hz/1','Escritura Modbus/1';
      'Escritura Modbus/1','Planta no lineal/1'; 'Planta no lineal/1','Muestreo h (STI)/1';
      'Referencia/1','Senales/1'; 'Planta no lineal/1','Senales/2'; 'Planta no lineal/2','Senales/3';
      'Resolucion 0.1 Hz/1','Senales/4'; 'Senales/1','Scope/1'; 'Senales/1','Registro/1'};
for i = 1:size(LT,1), add_line(m, LT{i,1}, LT{i,2}, 'autorouting', 'on'); end
save_system(m, fullfile(root, [m '.slx']));

% ---------------- Simulacion 1: escalones ----------------
out = sim(m, 'ReturnWorkspaceOutputs', 'on'); s1 = out.get('sim_pi');
ctrl = struct('tipo','PI','Kc',Kc,'Ti',Ti);
o = sim_lazo_nivel(P, ctrl, seq_pi, Tfin, h0, f0);
hs = interp1(s1.time, s1.signals.values(:,2), o(:,1));
fprintf('Diferencia maxima Simulink - sim_lazo_nivel: %.3f cm\n', max(abs(hs - o(:,3))));
figure('Name','Simulink escalones','Position',[80 80 900 650]);
subplot(2,1,1); plot(s1.time/60, s1.signals.values(:,1), 'k--', s1.time/60, s1.signals.values(:,2), 'b', 'LineWidth', 1.3);
grid on; ylabel('Nivel [cm]'); legend('Referencia', 'Nivel (Simulink)', 'Location', 'southeast');
title(sprintf('lazo\\_pi.slx: PI discreto Kc = %.2f Hz/cm, Ti = %d s, Ts = %g s', Kc, Ti, Ts));
subplot(2,1,2); stairs(s1.time/60, s1.signals.values(:,4), 'b'); hold on;
plot(s1.time/60, s1.signals.values(:,3), 'r'); grid on;
ylabel('Frecuencia [Hz]'); xlabel('Tiempo [min]'); legend('Consigna u', 'Frecuencia del motor f');
print(gcf, '-dpng', '-r200', fullfile(root, 'lazo_pi_escalones.png'));

% ---------------- Simulacion 2: arranque con tanque vacio ----------------
seq_pi = [0 15]; Tfin = 900; h0 = 0; f0 = 0; I0 = P.ueq(15) - ub; e10 = 15;
out = sim(m, 'ReturnWorkspaceOutputs', 'on'); s2 = out.get('sim_pi');
figure('Name','Simulink arranque','Position',[80 80 900 600]);
subplot(2,1,1); plot(s2.time, s2.signals.values(:,1), 'k--', s2.time, s2.signals.values(:,2), 'b', 'LineWidth', 1.3);
grid on; ylabel('Nivel [cm]'); title('lazo\_pi.slx: arranque con el tanque vacio');
subplot(2,1,2); stairs(s2.time, s2.signals.values(:,4), 'b'); hold on; plot(s2.time, s2.signals.values(:,3), 'r');
grid on; ylabel('Frecuencia [Hz]'); xlabel('Tiempo [s]'); legend('Consigna u', 'Frecuencia f');
print(gcf, '-dpng', '-r200', fullfile(root, 'lazo_pi_arranque.png'));

% ---------------- Diagramas ----------------
open_system(m);
print(['-s' m], '-dpng', '-r300', fullfile(root, 'diagrama_lazo_pi.png'));
print(['-s' pc], '-dpng', '-r300', fullfile(root, 'diagrama_pi_discreto.png'));
print(['-s' pl], '-dpng', '-r300', fullfile(root, 'diagrama_planta_no_lineal.png'));
