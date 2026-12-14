function y = simular_fopdt(t, u, K, tau, td, y0)
% SIMULAR_FOPDT  Respuesta de G(s) = K e^(-td s)/(tau s + 1) a la entrada u(t).
%   Integracion de Euler sobre la malla de tiempo del CSV (no uniforme).
y  = zeros(size(t));
y(1) = y0;
ud = interp1(t, u, t - td, 'previous', 0);
for k = 2:numel(t)
    dt = t(k) - t(k-1);
    y(k) = y(k-1) + dt*(K*ud(k-1) - (y(k-1) - y0))/tau;
end
end
