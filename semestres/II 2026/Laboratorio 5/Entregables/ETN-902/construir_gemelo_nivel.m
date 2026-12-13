function construir_gemelo_nivel
% ETN-902, Laboratorio 5. MATLAB/Simulink R2016a.
% Ejecutar desde la carpeta ETN902. No requiere Control System Toolbox.
root=fileparts(mfilename('fullpath'));
mdl='gemelo_nivel'; Ts=40;
f=[24 26 28]; K=[.519779064 .743012806 .907238788];
tau=[373.388586 340.101933 345.831638]; td=[61.011861 0 3.282070];
files=dir(fullfile(root,'Telemetria','*.csv'));
assert(numel(files)==3,'Se requieren los tres CSV en Telemetria');
if bdIsLoaded(mdl), close_system(mdl,0); end
assert(~exist(fullfile(root,[mdl '.slx']),'file'),'Ya existe gemelo_nivel.slx; renombrelo antes de regenerar');
load_system('simulink'); new_system(mdl); open_system(mdl);
set_param(mdl,'Solver','ode45','MaxStep','0.5','StopTime','1400','ReturnWorkspaceOutputs','on');
for i=1:3
    ix=find(~cellfun('isempty',strfind({files.name},sprintf('_%dHz_',f(i)))));
    assert(numel(ix)==1,'CSV ausente o ambiguo');
    d=readtable(fullfile(root,'Telemetria',files(ix).name));
    h0=mean(d.nivel_cm(strcmp(d.fase,'base')));
    s=[mdl '/Ensayo_' num2str(f(i)) 'Hz'];
    add_block('simulink/Ports & Subsystems/Subsystem',s,'Position',[80 40+140*(i-1) 240 130+140*(i-1)]);
    delete_line(s,'In1/1','Out1/1'); delete_block([s '/In1']); delete_block([s '/Out1']);
    a=exp(-Ts/tau(i)); m=floor(td(i)/Ts); r=td(i)-m*Ts;
    b0=K(i)*(1-exp(-(Ts-r)/tau(i))); b1=K(i)*(exp(-(Ts-r)/tau(i))-a);
    blk(s,'Sources/Step','Entrada',[25 110 65 140],'Time','0','Before','0','After',num2str(f(i)),'SampleTime','0');
    prev='Entrada';
    if td(i)>0
        blk(s,'Continuous/Transport Delay','Retardo',[110 35 180 75],'DelayTime',num2str(td(i),16),'InitialOutput','0');
        wire(s,prev,'Retardo'); prev='Retardo';
    end
    blk(s,'Continuous/Transfer Fcn','Gs',[225 35 325 75],'Numerator',mat2str(K(i),16),'Denominator',mat2str([tau(i) 1],16)); wire(s,prev,'Gs');
    blk(s,'Discrete/Zero-Order Hold','Muestreo',[110 175 180 215],'SampleTime','40'); wire(s,'Entrada','Muestreo');
    % G(z)=(b0*z+b1)/(z^(m+1)*(z-a)); cancel zero for integer delay.
    if abs(b1)<1e-14, num=b0; den=[1 -a zeros(1,m)]; else, num=[b0 b1]; den=[1 -a zeros(1,m+1)]; end
    blk(s,'Discrete/Discrete Transfer Fcn','Gz',[225 175 325 215],'Numerator',mat2str(num,16),'Denominator',mat2str(den,16),'SampleTime','40'); wire(s,'Muestreo','Gz');
    blk(s,'Math Operations/Bias','Nivel_continuo',[375 35 435 75],'Bias',num2str(h0,16)); wire(s,'Gs','Nivel_continuo');
    blk(s,'Math Operations/Bias','Nivel_discreto',[375 175 435 215],'Bias',num2str(h0,16)); wire(s,'Gz','Nivel_discreto');
    blk(s,'Signal Routing/Mux','Comparacion',[485 85 490 165],'Inputs','2');
    add_line(s,'Nivel_continuo/1','Comparacion/1','autorouting','on'); add_line(s,'Nivel_discreto/1','Comparacion/2','autorouting','on');
    blk(s,'Sinks/Scope','Scope',[540 105 580 145]); wire(s,'Comparacion','Scope');
    blk(s,'Sinks/To Workspace','Registro_c',[480 15 610 45],'VariableName',sprintf('hc%d',f(i)),'SaveFormat','Structure With Time'); wire(s,'Nivel_continuo','Registro_c');
    blk(s,'Sinks/To Workspace','Registro_d',[480 205 610 235],'VariableName',sprintf('hd%d',f(i)),'SaveFormat','Structure With Time'); wire(s,'Nivel_discreto','Registro_d');
end
save_system(mdl,fullfile(root,[mdl '.slx']));
out=sim(mdl);
fprintf('\nVerificacion Simulink (error maximo frente a solucion analitica):\n');
for i=1:3
    ix=find(~cellfun('isempty',strfind({files.name},sprintf('_%dHz_',f(i)))));
    d=readtable(fullfile(root,'Telemetria',files(ix).name)); h0=mean(d.nivel_cm(strcmp(d.fase,'base')));
    for branch={'c','d'}
        v=out.get(sprintf('h%s%d',branch{1},f(i))); t=v.time(:); y=v.signals.values(:);
        if strcmp(branch{1},'d'), keep=abs(t/Ts-round(t/Ts))<1e-8; t=t(keep); y=y(keep); end
        ref=h0+K(i)*f(i)*(1-exp(-max(t-td(i),0)/tau(i)));
        assert(~isempty(t),'Registro vacio');
        fprintf('%d Hz, rama %s: %.8g cm\n',f(i),branch{1},max(abs(y-ref)));
    end
end
open_system(mdl); fprintf('Modelo guardado en %s\n',root);
end
function blk(s,lib,name,pos,varargin)
add_block(['simulink/' lib],[s '/' name],'Position',pos,varargin{:});
end
function wire(s,a,b)
add_line(s,[a '/1'],[b '/1'],'autorouting','on');
end
