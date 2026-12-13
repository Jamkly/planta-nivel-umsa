% Laboratorio 5 - ETN-902. MATLAB R2016a. Control System Toolbox opcional.
% Ajuste sobre registros originales, sin filtrado. No es validacion independiente.
clear; clc; close all;
root=fileparts(mfilename('fullpath')); Ts=40;
f=[24 26 28]; files=dir(fullfile(root,'Telemetria','*.csv'));
assert(numel(files)==3,'Se requieren tres CSV originales');
for i=1:3
    ix=find(~cellfun('isempty',strfind({files.name},sprintf('_%dHz_',f(i)))));
    assert(numel(ix)==1,'CSV ambiguo o ausente');
    d=readtable(fullfile(root,'Telemetria',files(ix).name));
    base=strcmp(d.fase,'base'); step=strcmp(d.fase,'escalon');
    h0=mean(d.nivel_cm(base)); t=d.t_s(step); y=d.nivel_cm(step);
    assert(all(diff(t)>0)&&all(isfinite(y)),'Datos invalidos');
    % Transformacion positiva; retardo puede ser exactamente cero.
    response=@(p,t) h0+f(i)*exp(p(1))*(1-exp(-max(t-abs(p(3)),0)/exp(p(2))));
    cost=@(p) sum((response(p,t)-y).^2);
    opts=optimset('MaxIter',5000,'MaxFunEvals',10000,'TolX',1e-10,'TolFun',1e-10);
    p=fminsearch(cost,[log(.7),log(330),10],opts);
    p0=fminsearch(@(q) cost([q(:).' 0]),p(1:2),opts); p0=[p0(:).' 0];
    if cost(p0)<cost(p), p=p0; end
    K=exp(p(1)); tau=exp(p(2)); td=abs(p(3));

    yh=response(p,t); fit=100*(1-norm(y-yh)/norm(y-mean(y))); rmse=sqrt(mean((y-yh).^2));
    % Exact ZOH recurrence with fractional delay. Compare only within observed interval.
    a=exp(-Ts/tau); m=floor(td/Ts); r=td-m*Ts;
    b0=K*(1-exp(-(Ts-r)/tau)); b1=K*(exp(-(Ts-r)/tau)-a);
    tk=(0:Ts:t(end))'; x=zeros(size(tk));
    for k=1:numel(tk)-1
        x(k+1)=a*x(k)+b0*f(i)*(k-1>=m)+b1*f(i)*(k-2>=m);
    end
    valid=tk>=t(1); yd=interp1(t,y,tk(valid)); zd=h0+x(valid);
    fitd=100*(1-norm(yd-zd)/norm(yd-mean(yd)));
    fprintf('%d Hz: K=%.9f tau=%.6f td=%.6f FIT=%.3f RMSE=%.4f FITd=%.3f\n',f(i),K,tau,td,fit,rmse,fitd);
    fprintf('ZOH: a=%.9f b0=%.9f b1=%.9f m=%d\n',a,b0,b1,m);
    if exist('tf','file') && exist('c2d','file')
        try
            G=tf(K,[tau 1],'InputDelay',td); Gz=c2d(G,Ts,'zoh');
            disp(G); disp(Gz);
        catch ME
            fprintf('Toolbox no disponible: %s\n',ME.message);
        end
    end
    figure('Color','w'); plot(t,y,'.',t,yh,'-',tk,h0+x,'o'); grid on;
    xlabel('Tiempo [s]'); ylabel('Nivel [cm]'); legend('Experimental','Continuo','ZOH','Location','best'); title(sprintf('Ensayo %d Hz',f(i)));
    print(gcf,fullfile(root,sprintf('comparacion_%dHz.png',f(i))),'-dpng','-r180');
end
