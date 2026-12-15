function [t, y, u, y0, tp] = leer_ensayo_lab4(archivo, f)
% Lee un CSV de octubre y arma la consigna del ensayo.
%   t  : tiempo desde el escalon [s]       y : nivel ultrasonico [cm]
%   u  : consigna al variador [Hz] (f desde el escalon hasta el paro, luego 0)
%   y0 : nivel antes del escalon [cm]      tp: instante del paro [s]
d  = readtable(archivo);
ev = d.evento;  if ~iscell(ev), ev = cellstr(num2str(ev)); end
i0 = find(~cellfun(@isempty, strfind(ev, 'escalon')), 1);
ip = find(~cellfun(@isempty, strfind(ev, 'paro')), 1);
t  = d.t_s - d.t_s(i0);
y  = d.nivel_cm;
y0 = mean(y(t < 0));
tp = t(ip);
ix = t >= 0;
t  = t(ix);  y = y(ix);
u  = f*(t < tp);
end
