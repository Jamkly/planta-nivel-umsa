% LAB 4 - ETN-1034. Modelo de dos estados, campana octubre 2026.
% MATLAB R2016a. Parametros publicados, sin reajuste.
clear; clc; close all;
root=fileparts(mfilename('fullpath'));
data=fullfile(root,'..','ETN-902','Telemetria');
kf=0.008446; k0=-0.07084; c=0.02591; H=11.11; ta=1.77;
% Modelo fisico: caudal de entrada no negativo y fondo impermeable.
% Sin saturacion superior: se conserva el alcance del Lab 4.
q=@(h,f) max(0,kf*f+k0)-c*sqrt(max(h,0)+H);
F=@(x,u) [max(q(x(1),x(2)), -max(x(1),0)/0.05); (u-x(2))/ta];
% Integracion RK4 con proyeccion de nivel en cada paso.
% Paso interno <= 0.05 s; entrada constante entre muestras.
C=[1 0]; D=0; B=[0;1/ta];
fprintf('Equilibrios y matrices (parametros publicados)\n');
for ubar=[20 22.5 25]
    hbar=((kf*ubar+k0)/c)^2-H;
    A=[-c/(2*sqrt(hbar+H)),kf;0,-1/ta];
    fprintf('\nu=%.1f Hz h=%.6f cm tau_h=%.6f s K=%.6f cm/Hz\n',ubar,hbar,-1/A(1,1),-kf/A(1,1));
    disp(A); disp(B); disp(C); disp(D);
    fprintf('Polos: %.9f %.9f; rango controlabilidad=%d; observabilidad=%d\n',eig(A),rank([B A*B]),rank([C;C*A]));
end
ids={'123706','121610','111508','113136','114511'};
freq=[22.5 25 30 35 40];
figure(1);
for j=1:numel(ids)
    d=readtable(fullfile(data,['L4_escalon_20261006_' ids{j} '.csv']));
    t=d.t_s; y=d.nivel_cm;
    i0=find(~cellfun('isempty',strfind(d.evento,'escalon:')),1);
    ip=find(strcmp(d.evento,'paro;'),1);
    assert(~isempty(i0)&&~isempty(ip)&&ip>i0&&i0>1,'Eventos invalidos');
    assert(all(isfinite(t))&&all(diff(t)>0)&&all(isfinite(y)),'Datos invalidos');
    u=zeros(size(t)); u(i0:ip-1)=d.f_ref_Hz(i0:ip-1);
    assert(all(isfinite(u)),'Consigna invalida');
    x=[max(0,mean(y(1:i0-1)));d.f_salida_Hz(1)];
    X=zeros(numel(t),2); X(1,:)=x';
    for i=2:numel(t)
        n=ceil((t(i)-t(i-1))/0.05); dt=(t(i)-t(i-1))/n;
        for k=1:n
            a=F(x,u(i-1)); b=F(x+dt*a/2,u(i-1));
            e=F(x+dt*b/2,u(i-1)); g=F(x+dt*e,u(i-1));
            x=x+dt*(a+2*b+2*e+g)/6; x(1)=max(0,x(1));
        end
        X(i,:)=x';
    end
    idx=i0:ip-1; allidx=i0:numel(t);
    fprintf('\nEnsayo %s %.1f Hz\n',ids{j},freq(j));
    fprintf('Llenado: RMSE=%.4f cm FIT=%.4f %%\n',sqrt(mean((y(idx)-X(idx,1)).^2)),100*(1-norm(y(idx)-X(idx,1))/norm(y(idx)-mean(y(idx)))));
    fprintf('Llenado y vaciado: RMSE=%.4f cm FIT=%.4f %%\n',sqrt(mean((y(allidx)-X(allidx,1)).^2)),100*(1-norm(y(allidx)-X(allidx,1))/norm(y(allidx)-mean(y(allidx)))));
    fprintf('Nivel ultima muestra antes del paro: medido=%.4f modelo=%.4f cm\n',y(ip-1),X(ip-1,1));
    subplot(3,2,j); plot(t-t(i0),y,'.','Color',[.65 .65 .65]); hold on;
    plot(t-t(i0),X(:,1),'b','LineWidth',1.5); grid on;
    title(sprintf('%.1f Hz',freq(j))); xlabel('Tiempo desde escalon [s]'); ylabel('Nivel [cm]');
    legend('Datos','Modelo NL','Location','best');
end
% Comparacion local: perturbaciones alrededor de 22.5 Hz.
ubar=22.5; hbar=((kf*ubar+k0)/c)^2-H;
A=[-c/(2*sqrt(hbar+H)),kf;0,-1/ta];
tt=(0:1:2000)'; figure(2);
for j=1:4
    du=[1 -1 2.5 -2.5]; v=du(j);
    [~,xn]=ode45(@(t,x) F(x,ubar+v),tt,[hbar;ubar],odeset('RelTol',1e-8,'AbsTol',1e-9));
    [~,xl]=ode45(@(t,x) A*x+B*v,tt,[0;0],odeset('RelTol',1e-8,'AbsTol',1e-9));
    hn=((kf*(ubar+v)+k0)/c)^2-H-hbar;
    hl=-kf/A(1,1)*v;
    fprintf('du=%+.1f Hz: dh_NL=%.6f dh_L=%.6f error relativo=%+.4f %%\n',v,hn,hl,100*(hl-hn)/hn);
    subplot(2,2,j); plot(tt,xn(:,1)-hbar,'b',tt,xl(:,1),'r--','LineWidth',1.5);
    grid on; xlabel('Tiempo [s]'); ylabel('Desviacion de nivel [cm]');
    title(sprintf('du=%+.1f Hz',v)); legend('No lineal','Lineal','Location','best');
end
