% ETN-1034 - Laboratorio 5. MATLAB R2016a.
clear; clc; close all;
root=fileparts(mfilename('fullpath'));
folder=fullfile(root,'..','ETN-902','Telemetria');
if ~exist(folder,'dir'), folder=uigetdir(root,'Seleccione la carpeta Telemetria'); end
assert(ischar(folder),'No se selecciono carpeta.');
p=[0.008445213651723226 -0.0681422620998784 0.027960059737448313 8.878927558349073];
Ta=1.77; ubar=26; hbar=((p(1)*ubar+p(2))/p(3))^2-p(4);
A=[-p(3)/(2*sqrt(hbar+p(4))) p(1);0 -1/Ta]; B=[0;1/Ta]; C=[1 0]; D=0;
Mc=ctrb(A,B); disp(A); disp(B); disp(eig(A));
fprintf('hbar=%.9f; rank Mc=%d; cond Mc=%.9f\n',hbar,rank(Mc),cond(Mc));
Cs={C,C,[0 1],eye(2)}; labels={'Nivel','Presion proporcional normalizada','Frecuencia','Ambos'};
for j=1:4, Mo=obsv(A,Cs{j}); fprintf('%s: rank=%d cond=%.9g\n',labels{j},rank(Mo),cond(Mo)); end
T=diag([10 1]); fprintf('Escalado: cond Mc=%.9f; cond Mo=%.9f\n',cond(ctrb(T*A/T,T*B)),cond(obsv(T*A/T,C/T)));
F=[24 26 28]; names={'escalon_24Hz_20261112_203628.csv','escalon_26Hz_20261112_210037.csv','escalon_28Hz_20261112_212740.csv'};
for j=1:3
 fid=fopen(fullfile(folder,names{j}),'r'); assert(fid>=0,'CSV no encontrado');
 d=textscan(fid,'%f%s%f%f%f%f%f','Delimiter',',','HeaderLines',1,'EmptyValue',NaN); fclose(fid);
 base=strcmp(d{2},'base'); ix=strcmp(d{2},'escalon');
 h0=mean(d{7}(base)); t=d{1}(ix); u=d{3}(ix); y=d{7}(ix); fm=d{4}(ix);
 tt=[0;t]; uu=[u(1);u]; x=[h0;0]; xl=x-[hbar;ubar]; yn=zeros(size(t)); yl=yn; fn=yn;
 for i=1:numel(t)
  dt=tt(i+1)-tt(i); N=ceil(dt/0.5); z=dt/N; v=uu(i);
  E=expm([A B;zeros(1,3)]*dt); xl=E(1:2,1:2)*xl+E(1:2,3)*(v-ubar);
  for k=1:N
   fmid=v+(x(2)-v)*exp(-z/(2*Ta)); q=max(p(1)*fmid+p(2),0);
   dh=q-p(3)*sqrt(x(1)+p(4)); hm=max(0,x(1)+z*dh/2);
   x(1)=max(0,x(1)+z*(q-p(3)*sqrt(hm+p(4)))); x(2)=v+(x(2)-v)*exp(-z/Ta);
  end
  yn(i)=x(1); fn(i)=x(2); yl(i)=xl(1)+hbar;
 end
 fit=@(v) 100*(1-norm(y-v)/norm(y-mean(y))); rmse=@(v) sqrt(mean((y-v).^2));
 fprintf('%d Hz: FIT NL %.6f; LIN %.6f; RMSE NL %.6f; LIN %.6f\n',F(j),fit(yn),fit(yl),rmse(yn),rmse(yl));
 ensayos(j)=struct('t',t,'u',u,'y',y,'fm',fm,'h0',h0,'yn',yn,'yl',yl,'fn',fn,'entrada',[tt uu]); %#ok<SAGROW>
 fig=figure('Color','w'); plot(t,y,'Color',[.55 .55 .55]); hold on; plot(t,yn,'b','LineWidth',1.5); plot(t,yl,'r--','LineWidth',1.5); grid on; xlabel('Tiempo [s]'); ylabel('Nivel [cm]'); legend('Medicion','No lineal','Lineal','Location','best'); title(sprintf('ETN-1034: %d Hz',F(j))); print(fig,fullfile(root,sprintf('estado_%dHz.png',F(j))),'-dpng','-r300'); savefig(fig,fullfile(root,sprintf('estado_%dHz.fig',F(j))));
end
save(fullfile(root,'datos_estado.mat'),'p','Ta','ubar','hbar','A','B','C','D','ensayos','F');
