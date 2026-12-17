# -*- coding: utf-8 -*-
"""
nivel_lazo.py - Verificacion en Python de los controladores de la Fase 3 (ETN-1034).

Simula la planta de nivel NO lineal (parametros del Laboratorio 4) en lazo cerrado con
el MISMO algoritmo que ejecuta la interrupcion STI del PLC (PI del Lab 6 o LQR con
integrador del Lab 7). Es el equivalente de sim_lazo_nivel.m; sirve para comprobar los
numeros del informe sin MATLAB.

Uso:  python nivel_lazo.py           (imprime las tablas de diseno del Lab 6 y Lab 7)
"""
import numpy as np
import scipy.linalg as la

# ---------------- Planta (Laboratorio 4, ensayos del 12/11/2026) ----------------
kf, k0, c, H = 0.008445213651723226, -0.0681422620998784, 0.027960059737448313, 8.878927558349073
ta = 1.77                      # s, constante del variador
ub = 26.0                      # Hz, punto de operacion
hb = ((kf*ub + k0)/c)**2 - H   # 20.45 cm
a11 = -c/(2*np.sqrt(hb + H))
A = np.array([[a11, kf], [0.0, -1/ta]]); B = np.array([[0.0], [1/ta]]); C = np.array([[1.0, 0.0]])
K_dc = kf/(-a11); tau1 = -1/a11
Ts = 1.0                       # s, periodo de la STI
ret_modbus = 0.5               # s, retardo maximo de escritura Modbus
umin, umax, dq = 0.0, 40.0, 0.1


def u_eq(r):
    """Frecuencia de equilibrio del modelo no lineal para el nivel r [cm]."""
    return (c*np.sqrt(r + H) - k0)/kf


def disc(Ts=Ts):
    M = la.expm(np.block([[A, B], [np.zeros((1, 3))]])*Ts)
    return M[:2, :2], M[:2, 2:]


# ---------------- Controladores (identicos a la STI del PLC) ----------------
class PI:
    def __init__(self, Kc, Ti):
        self.Kc, self.Ti = Kc, Ti
        self.q = Kc*Ts/(2*Ti)

    def iniciar(self, r, h, f):
        self.I = u_eq(r) - ub
        self.e1 = r - h

    def paso(self, r, h, f):
        e = r - h
        It = self.I + self.q*(e + self.e1)
        u = ub + self.Kc*e + It
        us = min(max(u, umin), umax)
        bloq = (u > umax and e > 0) or (u < umin and e < 0)
        if not bloq:
            self.I = It
        self.e1 = e
        return us


class LQRI:
    def __init__(self, K):
        self.K1, self.K2, self.K3 = K

    def iniciar(self, r, h, f):
        ue = u_eq(r)
        self.v = (ub - ue - self.K1*(r - hb) - self.K2*(ue - ub))/self.K3

    def paso(self, r, h, f):
        e = r - h
        u = ub - self.K1*(h - hb) - self.K2*(f - ub) - self.K3*self.v
        us = min(max(u, umin), umax)
        bloq = (u > umax and e > 0) or (u < umin and e < 0)
        if not bloq:
            self.v = self.v + Ts*e
        return us


def simular(ctrl, seq, T, h0, f0, ruido=0.0, retardo=ret_modbus, cuantizar=True, seed=1, dt=0.01):
    """seq: lista [(t, r)]; devuelve columnas t, r, h, f, u (una fila por periodo Ts)."""
    rng = np.random.default_rng(seed)
    h, f = h0, f0
    nk = int(round(Ts/dt)); nd = int(round(retardo/dt))
    cola = [f0]*(nd + 1); u = f0; out = []
    r = seq[0][1]; ctrl.iniciar(r, h, f)
    for n in range(int(round(T/dt))):
        t = n*dt
        for (ti, ri) in seq:
            if t >= ti - 1e-9:
                r = ri
        if n % nk == 0:
            hm = h + ruido*rng.standard_normal()
            fm = np.floor(f*10 + 0.5)/10 if cuantizar else f
            u = ctrl.paso(r, hm, fm)
            if cuantizar:
                u = np.floor(u*10 + 0.5)/10
            out.append((t, r, h, f, u))
        cola.append(u); ua = cola.pop(0)
        qin = max(kf*f + k0, 0.0)
        h = max(h + dt*(qin - c*np.sqrt(h + H)), 0.0)
        f = f + dt*(ua - f)/ta
    return np.array(out)


def metricas(o, t0, t1, r0, r1):
    m = (o[:, 0] >= t0) & (o[:, 0] < t1)
    t, r, h, f, u = o[m].T; t = t - t0
    dy = r1 - r0; e = h - r1
    fuera = np.where(np.abs(e) > 0.02*abs(dy))[0]
    ts = t[fuera[-1]] + Ts if len(fuera) else 0.0
    mp = max(0.0, np.max(np.sign(dy)*(h - r1)))/abs(dy)*100
    return dict(ts=ts, Mp=mp, IAE=np.sum(np.abs(h - r1))*Ts, ess=np.mean(e[t >= t[-1] - 60]),
                umin=u.min(), umax=u.max())


SEQ = [(0, 15), (60, 17), (960, 13), (1860, 19), (2760, 22)]
TRAMOS = [(60, 960, 15, 17), (960, 1860, 17, 13), (1860, 2760, 13, 19), (2760, 3660, 19, 22)]


def tabla(ctrl, nombre):
    o = simular(ctrl, SEQ, 3660, 15.0, u_eq(15.0))
    print(nombre)
    for tr in TRAMOS:
        m = metricas(o, *tr)
        print('   %2d -> %2d cm: ts=%4.0f s  Mp=%4.1f %%  IAE=%5.0f  ess=%+.3f  u=[%.1f, %.1f] Hz'
              % (tr[2], tr[3], m['ts'], m['Mp'], m['IAE'], m['ess'], m['umin'], m['umax']))
    oe = simular(ctrl, [(0, 15)], 1200, 0.0, 0.0)
    t, r, h, f, u = oe.T
    print('   arranque desde vacio -> 15 cm: t90=%.0f s, h max=%.2f cm' % (t[np.argmax(h >= 13.5)], h.max()))
    on = simular(ctrl, [(0, 20)], 1500, 20.0, u_eq(20.0), ruido=0.03, cuantizar=False)
    print('   ruido 0.03 cm en regimen: desv. estandar de u = %.2f Hz' % np.std(on[300:, 4]))
    return o, oe


def lqr_bryson(hmax, fmax, vmax, umx, Ts=Ts):
    G, Hd = disc(Ts)
    Ga = np.block([[G, np.zeros((2, 1))], [-Ts*C, np.eye(1)]]); Ha = np.vstack([Hd, [[0.0]]])
    Q = np.diag([1/hmax**2, 1/fmax**2, 1/vmax**2]); R = np.array([[1/umx**2]])
    P = la.solve_discrete_are(Ga, Ha, Q, R)
    K = np.linalg.solve(R + Ha.T@P@Ha, Ha.T@P@Ga).ravel()
    return K, np.linalg.eigvals(Ga - Ha@K.reshape(1, 3)), Ga, Ha, Q, R


if __name__ == '__main__':
    print('Punto de operacion: ub=%.1f Hz, hb=%.3f cm, a11=%.6f 1/s, K=%.3f cm/Hz, tau=%.1f s' % (ub, hb, a11, K_dc, tau1))
    # ---- Lab 6: PI (SIMC con regla de la mitad, Ti = tau) ----
    th0 = Ts/2 + ret_modbus
    tau1p = tau1 + ta/2; thp = th0 + ta/2
    tc = 50.0
    Kc = round(tau1p/(K_dc*(tc + thp)), 2); Ti = float(round(tau1p))
    print('\nLab 6  PI: tau1''=%.1f s, theta=%.3f s, tc=%.0f s -> Kc=%.3f Hz/cm, Ti=%.1f s' % (tau1p, thp, tc, Kc, Ti))
    print('       b0=%.5f  b1=%.5f' % (Kc*(1 + Ts/(2*Ti)), -Kc*(1 - Ts/(2*Ti))))
    tabla(PI(Kc, Ti), 'PI disenado (Kc=%.2f, Ti=%.0f s)' % (Kc, Ti))
    tabla(PI(2.00*40/33, 180.0), 'PI experimental del bloque PID (Kc=2.00 PLC = 2.42 Hz/cm, Ti=3.0 min)')
    # ---- Lab 7: LQR con integrador (regla de Bryson) ----
    G, Hd = disc()
    print('\nLab 7  G=', G.round(6).tolist(), ' H=', Hd.ravel().round(6).tolist())
    K, p, *_ = lqr_bryson(2.0, 14.0, 60.0, 14.0)
    print('       K=[%.4f %.4f %.5f]  polos |z|=%s  tau equiv=%s s' % (K[0], K[1], K[2], np.round(np.abs(p), 4),
          np.round(-Ts/np.log(np.abs(p)), 1)))
    tabla(LQRI(K), 'LQR con integrador')
