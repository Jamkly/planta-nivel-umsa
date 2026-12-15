% Arma modelo_estado_lab4.slx (lazo abierto). Lo llama modelo_estado_lab4.m.
% Usa variables del workspace: kf k0 c H Ta A B C D ubar hbar entrada h0 f0 tfin
root = fileparts(mfilename('fullpath'));
m = 'modelo_estado_lab4';
if bdIsLoaded(m), close_system(m, 0); end
new_system(m); open_system(m);
set_param(m, 'Solver', 'ode45', 'MaxStep', '0.1', 'StopTime', 'tfin');
n = [m '/Modelo no lineal'];  l = [m '/Modelo lineal'];
add_block('built-in/Subsystem', n, 'Position', [320 60 550 140], 'BackgroundColor', 'cyan');
add_block('built-in/Subsystem', l, 'Position', [320 200 550 260], 'BackgroundColor', 'green');
add_block('built-in/Inport',  [n '/u_Hz'],  'Position', [25 103 55 117]);
add_block('built-in/Outport', [n '/h_cm'],  'Position', [1030 103 1060 117]);
add_block('built-in/Outport', [n '/fm_Hz'], 'Position', [1030 183 1060 197]);
add_block('built-in/Inport',  [l '/u_Hz'],  'Position', [25 103 55 117]);
add_block('built-in/Outport', [l '/h_cm'],  'Position', [690 103 720 117]);
% Entrada: tabla [t u] (consigna del ensayo o un escalon)
add_block('simulink/Sources/From Workspace', [m '/Consigna'], 'VariableName', 'entrada', ...
    'OutputAfterFinalValue', 'Holding final value', 'Interpolate', 'off', 'Position', [40 150 200 190]);
% --- Subsistema no lineal: dfm/dt = (u - fm)/Ta ; dh/dt = max(kf fm + k0, 0) - c sqrt(h + H)
add_block('simulink/Math Operations/Sum', [n '/Error motor'], 'Inputs', '+-', 'IconShape', 'rectangular', 'Position', [130 90 160 130]);
add_block('simulink/Math Operations/Gain', [n '/Inversa Ta'], 'Gain', '1/Ta', 'Position', [210 90 270 130]);
add_block('simulink/Continuous/Integrator', [n '/Frecuencia'], 'InitialCondition', 'f0', 'Position', [330 90 375 130]);
add_block('simulink/Math Operations/Gain', [n '/Ganancia caudal'], 'Gain', 'kf', 'Position', [435 90 495 130]);
add_block('simulink/Math Operations/Bias', [n '/Offset caudal'], 'Bias', 'k0', 'Position', [555 90 615 130]);
add_block('simulink/Discontinuities/Saturation', [n '/Entrada hidraulica'], 'LowerLimit', '0', 'UpperLimit', 'inf', 'Position', [675 90 735 130]);
add_block('simulink/Math Operations/Sum', [n '/Balance'], 'Inputs', '+-', 'IconShape', 'rectangular', 'Position', [805 90 835 130]);
add_block('simulink/Continuous/Integrator', [n '/Nivel'], 'InitialCondition', 'h0', 'LimitOutput', 'on', ...
    'LowerSaturationLimit', '0', 'UpperSaturationLimit', 'inf', 'Position', [895 90 945 130]);
add_block('simulink/Math Operations/Bias', [n '/Carga hidraulica'], 'Bias', 'H', 'Orientation', 'left', 'Position', [780 270 850 310]);
add_block('simulink/Math Operations/Sqrt', [n '/Raiz carga'], 'Orientation', 'left', 'Position', [640 270 700 310]);
add_block('simulink/Math Operations/Gain', [n '/Descarga'], 'Gain', 'c', 'Orientation', 'left', 'Position', [500 270 560 310]);
% --- Subsistema lineal: variables de desviacion alrededor de (ubar, hbar)
add_block('simulink/Math Operations/Bias', [l '/Desviacion entrada'], 'Bias', '-ubar', 'Position', [130 90 230 130]);
add_block('simulink/Continuous/State-Space', [l '/State Space'], 'A', 'A', 'B', 'B', 'C', 'C', 'D', 'D', ...
    'X0', '[h0-hbar; f0-ubar]', 'Position', [300 80 440 140]);
add_block('simulink/Math Operations/Bias', [l '/Nivel absoluto'], 'Bias', 'hbar', 'Position', [510 90 610 130]);
% --- Salidas
add_block('simulink/Signal Routing/Mux', [m '/Niveles'], 'Inputs', '2', 'Position', [680 90 690 260]);
add_block('simulink/Signal Routing/Mux', [m '/Registro mux'], 'Inputs', '3', 'Position', [840 230 850 330]);
add_block('simulink/Sinks/Scope', [m '/Nivel'], 'Position', [800 150 850 190]);
add_block('simulink/Sinks/Scope', [m '/Frecuencia motor'], 'Position', [800 40 850 80]);
add_block('simulink/Sinks/To Workspace', [m '/Registro'], 'VariableName', 'registro', ...
    'SaveFormat', 'Structure With Time', 'Position', [920 260 1060 300]);
LN = {'u_Hz/1','Error motor/1'; 'Error motor/1','Inversa Ta/1'; 'Inversa Ta/1','Frecuencia/1';
      'Frecuencia/1','Ganancia caudal/1'; 'Ganancia caudal/1','Offset caudal/1';
      'Offset caudal/1','Entrada hidraulica/1'; 'Entrada hidraulica/1','Balance/1';
      'Balance/1','Nivel/1'; 'Nivel/1','h_cm/1'; 'Nivel/1','Carga hidraulica/1';
      'Carga hidraulica/1','Raiz carga/1'; 'Raiz carga/1','Descarga/1'; 'Descarga/1','Balance/2';
      'Frecuencia/1','Error motor/2'; 'Frecuencia/1','fm_Hz/1'};
LL = {'u_Hz/1','Desviacion entrada/1'; 'Desviacion entrada/1','State Space/1';
      'State Space/1','Nivel absoluto/1'; 'Nivel absoluto/1','h_cm/1'};
LT = {'Consigna/1','Modelo no lineal/1'; 'Consigna/1','Modelo lineal/1';
      'Modelo no lineal/1','Niveles/1'; 'Modelo lineal/1','Niveles/2'; 'Niveles/1','Nivel/1';
      'Modelo no lineal/1','Registro mux/1'; 'Modelo lineal/1','Registro mux/2';
      'Modelo no lineal/2','Registro mux/3'; 'Modelo no lineal/2','Frecuencia motor/1';
      'Registro mux/1','Registro/1'};
for i = 1:size(LN,1), add_line(n, LN{i,1}, LN{i,2}, 'autorouting', 'on'); end
for i = 1:size(LL,1), add_line(l, LL{i,1}, LL{i,2}, 'autorouting', 'on'); end
for i = 1:size(LT,1), add_line(m, LT{i,1}, LT{i,2}, 'autorouting', 'on'); end
save_system(m, fullfile(root, [m '.slx']));
print(['-s' m], '-dpng', '-r200', fullfile(root, 'diagrama_modelo_lab4.png'));
print(['-s' n], '-dpng', '-r200', fullfile(root, 'diagrama_no_lineal_lab4.png'));
print(['-s' l], '-dpng', '-r200', fullfile(root, 'diagrama_lineal_lab4.png'));
