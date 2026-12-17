function o = sim_lazo_nivel(P, ctrl, seq, T, h0, f0, opc)
% SIM_LAZO_NIVEL  Lazo cerrado: planta de nivel NO lineal + algoritmo del PLC.
%   o = sim_lazo_nivel(P, ctrl, seq, T, h0, f0, opc)
%   P    : estructura de parametros_planta
%   ctrl : controlador
%          ctrl.tipo = 'PI'   con ctrl.Kc [Hz/cm] y ctrl.Ti [s]
%          ctrl.tipo = 'LQR'  con ctrl.K = [K1 K2 K3] (con integrador)
%          ctrl.tipo = 'LQR0' con ctrl.K = [K1 K2] y ctrl.Kr (sin integrador)
%   seq  : [t r] referencias (cm) a partir del instante t (s)
%   T    : duracion (s);  h0, f0: nivel y frecuencia iniciales
%   opc  : (opcional) .ruido [cm], .retardo [s], .cuantizar (true/false),
%          .semilla, .planta (estructura con kf,k0,c,H,ta distintos)
%   o    : columnas [t r h f u], una fila por periodo Ts
%
%   El algoritmo de cada periodo es el MISMO que ejecuta la interrupcion STI
%   (archivo ladder_control_sti.txt). La planta se integra con Euler, dt = 0.01 s.

if nargin < 7, opc = struct(); end
if ~isfield(opc,'ruido'),     opc.ruido = 0;            end
if ~isfield(opc,'retardo'),   opc.retardo = P.retardo;  end
if ~isfield(opc,'cuantizar'), opc.cuantizar = true;     end
if ~isfield(opc,'semilla'),   opc.semilla = 1;          end
if ~isfield(opc,'planta'),    opc.planta = P;           end
Q = opc.planta;

dt = 0.01; nk = round(P.Ts/dt); nd = round(opc.retardo/dt);
rng(opc.semilla);
h = h0; f = f0; u = f0; cola = f0*ones(1, nd+1);
N = round(T/dt); o = zeros(ceil(N/nk), 5); k = 0;

% Inicializacion: igual que el PLC en la primera STI con marcha
r = seq(1,2); ue = P.ueq(r);
switch ctrl.tipo
    case 'PI'
        q = ctrl.Kc*P.Ts/(2*ctrl.Ti); I = ue - P.ub; e1 = r - h;
    case 'LQR'
        K1 = ctrl.K(1); K2 = ctrl.K(2); K3 = ctrl.K(3);
        v = (P.ub - ue - K1*(r - P.hb) - K2*(ue - P.ub))/K3;
    case 'LQR0'
        K1 = ctrl.K(1); K2 = ctrl.K(2);
end

for n = 0:N-1
    t = n*dt;
    i = find(seq(:,1) <= t + 1e-9, 1, 'last'); r = seq(i,2);
    if mod(n, nk) == 0
        hm = h + opc.ruido*randn;
        if opc.cuantizar, fm = floor(f*10 + 0.5)/10; else fm = f; end
        e = r - hm;
        switch ctrl.tipo
            case 'PI'
                It = I + q*(e + e1);
                uc = P.ub + ctrl.Kc*e + It;
            case 'LQR'
                uc = P.ub - K1*(hm - P.hb) - K2*(fm - P.ub) - K3*v;
            case 'LQR0'
                uc = P.ub - K1*(hm - P.hb) - K2*(fm - P.ub) + ctrl.Kr*(r - P.hb);
        end
        us = min(max(uc, P.umin), P.umax);
        bloq = (uc > P.umax && e > 0) || (uc < P.umin && e < 0);
        switch ctrl.tipo
            case 'PI'
                if ~bloq, I = It; end
                e1 = e;
            case 'LQR'
                if ~bloq, v = v + P.Ts*e; end
        end
        if opc.cuantizar, u = floor(us*10 + 0.5)/10; else u = us; end
        k = k + 1; o(k,:) = [t r h f u];
    end
    ua = cola(1); cola = [cola(2:end) u];
    qin = max(Q.kf*f + Q.k0, 0);
    h = max(h + dt*(qin - Q.c*sqrt(h + Q.H)), 0);
    f = f + dt*(ua - f)/Q.ta;
end
o = o(1:k,:);
end
