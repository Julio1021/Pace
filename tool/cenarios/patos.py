"""Patos do PACE, modelados como em argila: volumes unidos com suavidade.

Os que descansam na margem entram na paisagem; os que nadam vão como malhas leves para
o app (assets/cenas/patos.bin), que os move, ilumina e reflete na água ao vivo.
"""
import math

import numpy as np

import plantas as P

LARANJA, OLHO = (0.78, 0.27, 0.025), (0.008, 0.007, 0.006)


def _campo(h, lim):
    gx, gy, gz = (np.arange(a, b, h) for a, b in lim)
    return (gx, gy, gz), np.meshgrid(gx, gy, gz, indexing="ij")


class _Argila:
    """Campo de distância em que se somam elipses e cápsulas."""

    def __init__(self, h, lim):
        self.h, (self.eixos, (self.X, self.Y, self.Z)) = h, _campo(h, lim)
        self.f = np.full(self.X.shape, 9.0)

    def elip(self, c, r, incl=0.0, gira=0.0):
        x, y, z = self.X - c[0], self.Y - c[1], self.Z - c[2]
        if gira:
            cg, sg = math.cos(gira), math.sin(gira)
            x, y = x * cg + y * sg, -x * sg + y * cg
        if incl:
            ci, si = math.cos(incl), math.sin(incl)
            x, z = x * ci + z * si, -x * si + z * ci
        k = np.sqrt((x / r[0]) ** 2 + (y / r[1]) ** 2 + (z / r[2]) ** 2)
        g = np.sqrt((x / r[0] ** 2) ** 2 + (y / r[1] ** 2) ** 2 + (z / r[2] ** 2) ** 2) + 1e-6
        return k * (k - 1) / g

    def tubo(self, pts, r):
        d = np.full(self.X.shape, 9.0)
        for (a, b), (ra, rb) in zip(zip(pts[:-1], pts[1:]), zip(r[:-1], r[1:])):
            a, b = np.array(a, float), np.array(b, float)
            v = b - a
            t = np.clip(((self.X - a[0]) * v[0] + (self.Y - a[1]) * v[1] + (self.Z - a[2]) * v[2]) / (v @ v), 0, 1)
            d = np.minimum(d, np.sqrt((self.X - a[0] - t * v[0]) ** 2 + (self.Y - a[1] - t * v[1]) ** 2 + (self.Z - a[2] - t * v[2]) ** 2) - (ra + (rb - ra) * t))
        return d

    def junta(self, q, k=0.03):
        t = np.clip(0.5 + 0.5 * (self.f - q) / k, 0, 1)
        self.f = self.f * (1 - t) + q * t - k * t * (1 - t)
        return self

    def tira(self, q, k=0.01):
        t = np.clip(0.5 - 0.5 * (self.f + q) / k, 0, 1)
        self.f = self.f * (1 - t) - q * t + k * t * (1 - t)
        return self

    def pele(self):
        from skimage.measure import marching_cubes

        v, t, n, _ = marching_cubes(self.f, 0.0, spacing=(self.h,) * 3)
        v = v + np.array([e[0] for e in self.eixos])
        return v, t[:, ::-1]


def _curva(pts, n=26):
    from relevo import curva

    return curva(pts, n)


def _espelho(cor, x, z, asa):
    """A faixa azul da asa, com um fio branco de cada lado."""
    u, w = (x + 0.112) / 0.034, (z - 0.134 - 0.25 * (x + 0.112)) / 0.0135
    d = np.maximum(np.abs(u), np.abs(w))
    k = (np.clip((1.45 - d) / 0.2, 0, 1) * asa)[:, None]
    cor = cor * (1 - 0.75 * k) + np.array([0.60, 0.59, 0.56]) * 0.75 * k
    k = (np.clip((1.0 - d) / 0.3, 0, 1) * asa)[:, None]
    return cor * (1 - k) + np.array([0.022, 0.062, 0.230]) * k


# O pescoço de cada pose: da base, no peito, até a cabeça.
POSES = dict(
    nada=[(0.150, 0, 0.150), (0.205, 0, 0.205), (0.212, 0, 0.275), (0.205, 0, 0.335), (0.228, 0, 0.375)],
    olha=[(0.150, 0, 0.150), (0.196, 0, 0.220), (0.192, 0, 0.305), (0.190, 0, 0.385), (0.212, 0, 0.430)],
    dorme=[(0.150, 0, 0.150), (0.185, 0, 0.190), (0.165, 0, 0.225), (0.110, 0, 0.240), (0.060, 0, 0.235)],
)


def pato(tipo="branco", pose="nada", pe=False, h=0.0085):
    """Pato adulto: 58 cm do bico à cauda, com a linha d'água em z = 0.05. [tipo]:
    branco, macho (cabeça verde) ou femea (parda). [pe]: em pé, com as pernas."""
    q = _Argila(h, ((-0.42, 0.44), (-0.20, 0.20), (-0.26 if pe else -0.04, 0.54)))
    # Corpo em barco: peito cheio, dorso liso, cauda que sobe.
    q.f = q.elip((-0.02, 0, 0.115), (0.245, 0.122, 0.108))
    q.junta(q.elip((0.120, 0, 0.112), (0.120, 0.106, 0.108)), 0.06)
    q.junta(q.elip((-0.175, 0, 0.140), (0.125, 0.082, 0.070), 0.22), 0.06)
    q.junta(q.elip((-0.300, 0, 0.196), (0.085, 0.050, 0.016), 0.52), 0.035)
    if tipo == "macho":  # as duas penas enroladas da cauda
        q.junta(q.tubo([(-0.262, 0, 0.198), (-0.292, 0, 0.236), (-0.274, 0, 0.262), (-0.252, 0, 0.250)], [0.013, 0.012, 0.010, 0.006]), 0.012)
    # Asas dobradas, com as pontas se cruzando sobre a cauda.
    for s in (-1, 1):
        q.junta(q.elip((-0.030, s * 0.098, 0.150), (0.170, 0.030, 0.066), 0.10, s * 0.10), 0.012)
        q.junta(q.elip((-0.205, s * 0.052, 0.188), (0.110, 0.016, 0.026), 0.16, s * 0.24), 0.012)
    pesc = _curva(POSES[pose], 14)
    q.junta(q.tubo(pesc, np.interp(np.linspace(0, 1, 14), [0, 0.3, 0.7, 1], [0.076, 0.050, 0.039, 0.040])), 0.045)
    c = pesc[-1]
    if pose == "dorme":  # cabeça virada, bico nas penas
        cab, bic, giro = c + np.array([-0.005, 0, 0.012]), c + np.array([-0.085, 0.022, -0.012]), math.pi - 0.25
    else:
        cab, bic, giro = c + np.array([0.022, 0, 0.018]), c + np.array([0.106, 0, 0.000]), 0.0
    q.junta(q.elip(cab, (0.060, 0.042, 0.047), -0.12, giro), 0.022)
    # Bico: chato e largo na ponta.
    fr = np.array([math.cos(giro), math.sin(giro), 0])
    q.junta(q.elip(bic, (0.050, 0.0235, 0.0125), 0.12, giro), 0.010)
    q.junta(q.elip(bic + fr * 0.022, (0.026, 0.0275, 0.0085), 0.10, giro), 0.010)
    q.junta(q.elip(bic - fr * 0.028 + np.array([0, 0, 0.007]), (0.030, 0.0170, 0.0165), 0.35, giro), 0.010)
    if pe:
        for s in (-1, 1):
            dx = 0.030 * s
            q.junta(q.elip((-0.010 + dx * 0.4, s * 0.060, 0.030), (0.045, 0.034, 0.055)), 0.03)
            q.junta(q.tubo([(-0.006 + dx * 0.5, s * 0.060, 0.010), (dx, s * 0.062, -0.150)], [0.016, 0.0115]), 0.012)
            q.junta(q.elip((dx + 0.034, s * 0.064, -0.158), (0.060, 0.040, 0.0100)), 0.012)
    v, t = q.pele()
    # Penas: cor por região.
    x, y, z = v.T
    g1, g2 = P.fbm3(v * 26 + 3, 5, 4), P.fbm3(v * np.array([40, 60, 60]) + 9, 7, 3)
    d_bic = np.linalg.norm((v - bic) * np.array([1, 1, 1.4]), axis=1)
    ant = (v - cab) @ fr
    e_bico = (ant > 0.046) & (np.abs(z - bic[2]) < 0.034) & (d_bic < 0.085)
    e_perna = pe & (z < 0.012) & (np.hypot(np.abs(y) - 0.062, 0) < 0.05) & (x > -0.12) & (x < 0.13)
    alto = np.clip((z - 0.05) / 0.15, 0, 1)[:, None]
    # Altura no pescoço: 0 na base, 1 na cabeça.
    dp = np.linalg.norm(v[:, None] - pesc[None], axis=2)
    s_p = np.linspace(0, 1, 14)[dp.argmin(1)]
    no_p = (dp.min(1) < 0.085) & (z > 0.17)
    cabeca = np.linalg.norm(v - cab, axis=1) < 0.075
    asa = (np.abs(y) > 0.066) & (z > 0.095) & (x < 0.13) & (x > -0.30)
    if tipo == "branco":
        cor = np.array([0.80, 0.785, 0.735]) * (0.84 + 0.16 * alto) * (0.93 + 0.12 * g2[:, None])
        bico, perna = np.array(LARANJA), np.array([0.74, 0.25, 0.02])
    elif tipo == "macho":
        cor = np.array([0.46, 0.45, 0.43]) * (0.80 + 0.34 * g2[:, None])
        dorso = np.clip((z - 0.165) / 0.03, 0, 1)[:, None] * (~no_p)[:, None]
        cor = cor * (1 - dorso) + np.array([0.150, 0.118, 0.090]) * (0.8 + 0.4 * g1[:, None]) * dorso
        peito = np.clip((x - 0.095) / 0.035, 0, 1)[:, None]
        cor = cor * (1 - peito) + np.array([0.130, 0.048, 0.026]) * (0.85 + 0.3 * g2[:, None]) * peito
        cor[(x < -0.215) & (z < 0.225)] = (0.014, 0.014, 0.017)
        cor[(x < -0.300) & (np.abs(y) > 0.010)] = (0.60, 0.59, 0.56)
        cor = _espelho(cor, x, z, asa)
        verde = (no_p & (s_p > 0.42)) | cabeca
        cor[verde] = np.array([0.008, 0.090, 0.046]) * (0.8 + 0.5 * g2[verde, None])
        anel = no_p & (s_p > 0.35) & (s_p <= 0.42) & ~cabeca
        cor[anel] = (0.74, 0.73, 0.70)
        bico, perna = np.array([0.56, 0.47, 0.060]), np.array([0.70, 0.24, 0.02])
    else:
        man = np.clip((g1 - 0.42) * 6, 0, 1)[:, None]
        cor = np.array([0.255, 0.170, 0.092]) * (1 - man) + np.array([0.075, 0.046, 0.026]) * man
        cor = cor * (0.85 + 0.35 * alto)
        cor = _espelho(cor, x, z, asa)
        cor[cabeca | (no_p & (s_p > 0.5))] = np.array([0.215, 0.150, 0.088])
        bico, perna = np.array([0.42, 0.20, 0.035]), np.array([0.66, 0.23, 0.03])
    cor = cor.copy()
    cor[e_bico] = bico * (0.88 + 0.2 * g2[e_bico, None])
    if pe:
        cor[e_perna] = perna
    lat = np.array([-fr[1], fr[0], 0])
    for s in (-1, 1):
        o = cab + fr * 0.022 + lat * s * 0.036 + np.array([0, 0, 0.012])
        cor[np.linalg.norm(v - o, axis=1) < 0.0095] = OLHO
    return v, t, np.clip(cor, 0, 1)


def patinho(pe=False, h=0.0045):
    """Filhote: bolinha de penugem amarela, com a máscara parda."""
    q = _Argila(h, ((-0.13, 0.15), (-0.07, 0.07), (-0.085 if pe else -0.015, 0.20)))
    q.f = q.elip((-0.012, 0, 0.045), (0.076, 0.050, 0.046))
    q.junta(q.elip((-0.078, 0, 0.058), (0.030, 0.020, 0.018), 0.5), 0.025)
    q.junta(q.tubo([(0.036, 0, 0.068), (0.052, 0, 0.100)], [0.032, 0.028]), 0.02)
    q.junta(q.elip((0.060, 0, 0.120), (0.034, 0.029, 0.030)), 0.014)
    q.junta(q.elip((0.099, 0, 0.113), (0.020, 0.0120, 0.0066), 0.08), 0.007)
    for s in (-1, 1):
        q.junta(q.elip((-0.012, s * 0.047, 0.055), (0.036, 0.010, 0.018), 0.15), 0.010)
        if pe:
            q.junta(q.tubo([(0.0, s * 0.024, 0.006), (0.006, s * 0.026, -0.048)], [0.0065, 0.0048]), 0.006)
            q.junta(q.elip((0.018, s * 0.027, -0.051), (0.021, 0.014, 0.0042)), 0.005)
    v, t = q.pele()
    x, y, z = v.T
    g1 = P.fbm3(v * 60 + 3, 5, 4)[:, None]
    cor = np.array([0.80, 0.545, 0.115]) * (0.82 + 0.34 * g1)
    pardo = np.clip((z - 0.076) / 0.012, 0, 1) * np.clip((0.03 - x) / 0.02, 0, 1) + np.clip((z - 0.137) / 0.008, 0, 1)
    cor = cor * (1 - 0.72 * np.clip(pardo, 0, 1)[:, None]) + np.array([0.16, 0.095, 0.038]) * 0.72 * np.clip(pardo, 0, 1)[:, None]
    cor[(x > 0.086) & (z > 0.10)] = (0.33, 0.17, 0.055)
    if pe:
        cor[z < 0.002] = (0.45, 0.22, 0.05)
    for s in (-1, 1):
        cor[np.linalg.norm(v - np.array([0.070, s * 0.0265, 0.124]), axis=1) < 0.0058] = OLHO
    return v, t, np.clip(cor, 0, 1)


def malha(v, t, c):
    m = P.Malha()
    m.junta(v, c, tri=t, mat=P.PENA)
    return m.pronta()


def poe(m, feito, pos, giro=0.0, tam=1.0, baixo=0.0):
    """Junta um pato à malha [m], no chão em [pos]. [baixo]: quanto as pernas somem."""
    v, t, c = feito
    ca, sa = math.cos(giro), math.sin(giro)
    v = v * tam
    v = np.stack([v[:, 0] * ca - v[:, 1] * sa + pos[0], v[:, 0] * sa + v[:, 1] * ca + pos[1], v[:, 2] + pos[2] - baixo], 1)
    m.junta(v, c, tri=t, mat=P.PENA)


if __name__ == "__main__":
    for n, f in (("branco", lambda: pato()), ("macho", lambda: pato("macho")), ("femea em pé", lambda: pato("femea", "olha", True)), ("filhote", patinho)):
        v, t, c = f()
        print(f"{n:12s} {len(v)} vértices, {len(t)} triângulos, {v.min(0).round(3)} a {v.max(0).round(3)}")
