function [t, y, u, y0] = leer_ensayo_lab4(archivo)
% Lee un CSV de los escalones del 12/11/2026 y arma la consigna del ensayo.
%   t  : tiempo desde el escalon [s]     y : nivel ultrasonico [cm]
%   u  : consigna al variador [Hz]       y0: nivel promedio antes del escalon [cm]
d    = readtable(archivo);
base = strcmp(d.fase, 'base');
ix   = strcmp(d.fase, 'escalon');
y0   = mean(d.nivel_cm(base));
t    = d.t_s(ix);
y    = d.nivel_cm(ix);
u    = d.f_ref_Hz(ix);
t    = [0; t];  y = [y0; y];  u = [u(1); u];   % arranca exactamente en el escalon
end
