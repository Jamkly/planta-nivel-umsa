function P = parametros_planta()
% PARAMETROS_PLANTA  Datos de la planta de nivel usados en la Fase 3 (ETN-1034).
%   Parametros identificados en el Laboratorio 4 con los ensayos del 12/11/2026
%   (minimos cuadrados con los escalones de 26 y 28 Hz; 24 Hz reservado).
%   Modelo no lineal:
%     dh/dt = max(kf*f + k0, 0) - c*sqrt(h + H)
%     df/dt = (u - f)/ta
%   h [cm] nivel, f [Hz] frecuencia del motor, u [Hz] consigna al variador.
%   Compatible con MATLAB R2016a.

P.kf = 0.008445213651723226;   % cm/(s*Hz)
P.k0 = -0.0681422620998784;    % cm/s
P.c  = 0.027960059737448313;   % cm^0.5/s
P.H  = 8.878927558349073;      % cm
P.ta = 1.77;                   % s, constante del variador (arranques a 0.5 s)

% Punto de operacion (Laboratorios 4 y 5)
P.ub = 26;                                    % Hz
P.hb = ((P.kf*P.ub + P.k0)/P.c)^2 - P.H;      % cm (20.45)

% Linealizacion (Laboratorio 4, tarea 5)
P.a11 = -P.c/(2*sqrt(P.hb + P.H));            % 1/s
P.A = [P.a11 P.kf; 0 -1/P.ta];
P.B = [0; 1/P.ta];
P.C = [1 0];
P.D = 0;
P.K   = P.kf/(-P.a11);                        % cm/Hz, ganancia estatica
P.tau = -1/P.a11;                             % s, constante del tanque

% Implementacion en el PLC
P.Ts      = 1;      % s, periodo de la interrupcion STI
P.retardo = 0.5;    % s, retardo maximo de la escritura Modbus (ciclo de MSG)
P.umin    = 0;      % Hz
P.umax    = 40;     % Hz, frecuencia maxima del variador (P105)
P.dq      = 0.1;    % Hz, resolucion de la referencia Modbus (Hz x 10)
P.rmin    = 3;      % cm, limites de la referencia en el PLC
P.rmax    = 22;     % cm (techo fisico de 24-25 cm desde 30 Hz)
P.ruido   = 0.03;   % cm, desviacion estandar del nivel en reposo (Lab 4)

% Escalado del nivel en el PLC (cuentas I:1.0 -> cm)
P.N0    = 2798;                  % cuentas a 0 cm
P.Nmax  = 13038;                 % cuentas a 33 cm
P.escala = 33/(P.Nmax - P.N0);   % cm/cuenta

% Frecuencia de equilibrio del modelo no lineal para un nivel r [cm]
P.ueq = @(r) (P.c*sqrt(r + P.H) - P.k0)/P.kf;
end
