function m = metricas_tramo(o, t0, t1, r0, r1, Ts)
% METRICAS_TRAMO  Indices de desempeno de un escalon de referencia r0 -> r1.
%   o: columnas [t r h f u]; se analiza el tramo t0 <= t < t1.
%   ts : tiempo de establecimiento al 2 % del cambio de referencia [s]
%   Mp : sobrepaso [%];  IAE: integral del error absoluto [cm*s]
%   ess: error medio en el ultimo minuto [cm];  umin, umax: rango de u [Hz]
sel = o(:,1) >= t0 & o(:,1) < t1;
t = o(sel,1) - t0; h = o(sel,3); u = o(sel,5);
dy = r1 - r0; e = h - r1;
fuera = find(abs(e) > 0.02*abs(dy));
if isempty(fuera), m.ts = 0; else m.ts = t(fuera(end)) + Ts; end
m.Mp = max(0, max(sign(dy)*(h - r1)))/abs(dy)*100;
m.IAE = sum(abs(h - r1))*Ts;
m.ess = mean(e(t >= t(end) - 60));
m.umin = min(u); m.umax = max(u);
end
