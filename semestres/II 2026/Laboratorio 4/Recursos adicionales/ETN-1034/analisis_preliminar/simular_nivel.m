function h = simular_nivel(t, f, p, h0)
% SIMULAR_NIVEL  Modelo fisico no lineal del tanque superior (salida abierta).
%
%   dh/dt = alfa*(f(t-td) - f0) - c*sqrt(h + L),   h >= 0
%
%   p = [alfa beta c L td]   con  f0 = -beta/alfa
%     alfa [cm/(s*Hz)] : ganancia de la bomba dividida por el area del tanque
%     beta [cm/s]      : termino independiente de la bomba (zona muerta)
%     c    [cm^0.5/s]  : coeficiente de descarga dividido por el area
%     L    [cm]        : altura equivalente del tramo de descarga bajo el cero
%     td   [s]         : retardo de transporte
%   t, f : vectores de tiempo [s] y frecuencia aplicada [Hz] (muestreo libre)
%   h0   : nivel inicial [cm]

alfa = p(1); beta = p(2); c = p(3); L = p(4); td = p(5);
h = zeros(size(t));
h(1) = max(h0, 0);
for k = 2:numel(t)
    dt = t(k) - t(k-1);
    fd = interp1(t, f, t(k-1) - td, 'previous', 0);
    u  = max(alfa*fd + beta, 0);          % caudal de entrada / area  [cm/s]
    hk = h(k-1);
    if hk > 0
        sal = c*sqrt(hk + L);              % caudal de salida / area   [cm/s]
    else
        sal = 0;
    end
    h(k) = max(hk + dt*(u - sal), 0);
end
end
