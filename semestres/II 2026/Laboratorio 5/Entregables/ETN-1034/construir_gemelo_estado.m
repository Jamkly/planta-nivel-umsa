% Ejecutar despues de gemelo_lab5_1034.m. MATLAB R2016a.
root=fileparts(mfilename('fullpath')); load(fullfile(root,'datos_estado.mat'));
m='gemelo_estado'; if bdIsLoaded(m), close_system(m,0); end
new_system(m); open_system(m);
set_param(m,'Solver','ode45','MaxStep','0.1','StopTime','ensayos(caso).t(end)');
% El modelo utiliza un ensayo por ejecucion; cambiar caso a 1, 2 o 3.
kf=p(1); k0=p(2); c=p(3); H=p(4); assignin('base','caso',2); assignin('base','ensayos',ensayos);
% Crear subsistemas directamente, sin mover bloques ya cableados.
n=[m '/Modelo no lineal']; l=[m '/Modelo lineal'];
add_block('built-in/Subsystem',n,'Position',[320 60 550 120],'BackgroundColor','cyan');
add_block('built-in/Subsystem',l,'Position',[320 180 550 240],'BackgroundColor','green');
add_block('built-in/Inport',[n '/u_Hz'],'Position',[25 103 55 117]);
add_block('built-in/Outport',[n '/h_cm'],'Position',[1030 103 1060 117]);
add_block('built-in/Inport',[l '/u_Hz'],'Position',[25 103 55 117]);
add_block('built-in/Outport',[l '/h_cm'],'Position',[690 103 720 117]);
add_block('simulink/Sources/From Workspace',[m '/Referencia CSV'],'VariableName','ensayos(caso).entrada','OutputAfterFinalValue','Holding final value','Interpolate','off','Position',[30 150 210 190]);
add_block('simulink/Math Operations/Sum',[n '/Error motor'],'Inputs','+-','Position',[130 90 160 130],'IconShape','rectangular');
add_block('simulink/Math Operations/Gain',[n '/Inversa Ta'],'Gain','1/Ta','Position',[210 90 270 130]);
add_block('simulink/Continuous/Integrator',[n '/Frecuencia'],'InitialCondition','0','Position',[330 90 375 130]);
add_block('simulink/Math Operations/Gain',[n '/Ganancia caudal'],'Gain','kf','Position',[435 90 495 130]);
add_block('simulink/Math Operations/Bias',[n '/Offset caudal'],'Bias','k0','Position',[555 90 615 130]);
add_block('simulink/Discontinuities/Saturation',[n '/Entrada hidraulica'],'LowerLimit','0','UpperLimit','inf','Position',[675 90 735 130]);
add_block('simulink/Math Operations/Sum',[n '/Balance'],'Inputs','+-','Position',[805 90 835 130],'IconShape','rectangular');
add_block('simulink/Continuous/Integrator',[n '/Nivel'],'InitialCondition','ensayos(caso).h0','LimitOutput','on','LowerSaturationLimit','0','UpperSaturationLimit','inf','Position',[895 90 945 130]);
add_block('simulink/Math Operations/Bias',[n '/Carga hidraulica'],'Bias','H','Position',[780 270 850 310],'Orientation','left');
add_block('simulink/Math Operations/Sqrt',[n '/Raiz carga'],'Position',[640 270 700 310],'Orientation','left');
add_block('simulink/Math Operations/Gain',[n '/Descarga'],'Gain','c','Position',[500 270 560 310],'Orientation','left');
add_block('simulink/Math Operations/Bias',[l '/Desviacion entrada'],'Bias','-ubar','Position',[130 90 230 130]);
add_block('simulink/Continuous/State-Space',[l '/State Space'],'A','A','B','B','C','C','D','D','X0','[ensayos(caso).h0-hbar;-ubar]','Position',[300 80 440 140]);
add_block('simulink/Math Operations/Bias',[l '/Nivel absoluto'],'Bias','hbar','Position',[510 90 610 130]);
add_block('simulink/Sources/From Workspace',[m '/Nivel medido'],'VariableName','[ensayos(caso).t ensayos(caso).y]','Position',[310 290 550 330]);
add_block('simulink/Signal Routing/Mux',[m '/Comparacion'],'Inputs','3','Position',[700 90 710 310]);
add_block('simulink/Sinks/Scope',[m '/Scope'],'Position',[810 130 860 170]);
add_block('simulink/Sinks/To Workspace',[m '/Registro'],'VariableName','estado_sim','SaveFormat','Structure With Time','Position',[810 230 950 270]);
LN={'u_Hz/1','Error motor/1';'Error motor/1','Inversa Ta/1';'Inversa Ta/1','Frecuencia/1';'Frecuencia/1','Ganancia caudal/1';'Ganancia caudal/1','Offset caudal/1';'Offset caudal/1','Entrada hidraulica/1';'Entrada hidraulica/1','Balance/1';'Balance/1','Nivel/1';'Nivel/1','h_cm/1';'Nivel/1','Carga hidraulica/1';'Carga hidraulica/1','Raiz carga/1';'Raiz carga/1','Descarga/1';'Descarga/1','Balance/2';'Frecuencia/1','Error motor/2'};
LL={'u_Hz/1','Desviacion entrada/1';'Desviacion entrada/1','State Space/1';'State Space/1','Nivel absoluto/1';'Nivel absoluto/1','h_cm/1'};
LT={'Referencia CSV/1','Modelo no lineal/1';'Referencia CSV/1','Modelo lineal/1';'Modelo no lineal/1','Comparacion/1';'Modelo lineal/1','Comparacion/2';'Nivel medido/1','Comparacion/3';'Comparacion/1','Scope/1';'Comparacion/1','Registro/1'};
for i=1:size(LN,1), add_line(n,LN{i,1},LN{i,2},'autorouting','on'); end
for i=1:size(LL,1), add_line(l,LL{i,1},LL{i,2},'autorouting','on'); end
for i=1:size(LT,1), add_line(m,LT{i,1},LT{i,2},'autorouting','on'); end
labels={'Nivel no lineal','Nivel lineal','Nivel medido'};
ports=get_param([m '/Comparacion'],'PortHandles');
for j=1:3, lh=get_param(ports.Inport(j),'Line'); set_param(lh,'Name',labels{j}); end
save_system(m,fullfile(root,[m '.slx']));
for caso=1:3
 out=sim(m,'ReturnWorkspaceOutputs','on'); s=out.get('estado_sim'); e=ensayos(caso); v=interp1(s.time,s.signals.values,e.t); fit=@(x)100*(1-norm(e.y-x)/norm(e.y-mean(e.y))); fprintf('%d Hz Simulink: FIT NL %.6f LIN %.6f\n',F(caso),fit(v(:,1)),fit(v(:,2))); fprintf('Diferencia maxima MATLAB-Simulink NL %.6g LIN %.6g cm\n',max(abs(v(:,1)-e.yn)),max(abs(v(:,2)-e.yl)));
end
caso=2; open_system(m); print(['-s' m],'-dpng','-r300',fullfile(root,'diagrama_gemelo_estado.png'));

print(['-s' m '/Modelo no lineal'],'-dpng','-r300',fullfile(root,'diagrama_estado_no_lineal.png'));
print(['-s' m '/Modelo lineal'],'-dpng','-r300',fullfile(root,'diagrama_estado_lineal.png'));
