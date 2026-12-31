"""Os cenários do PACE: o lago, o parque, a serra e a estrada do pedal."""
import math

import numpy as np

import estudio as E
import plantas as P
import relevo as R

EIXO = 0.5  # tangente de meia largura da câmera (53 graus)


def _nuvem(g, n, x0, x1, y0, y1, folga=1.0):
    """Pontos no chão à vista da câmera."""
    y = y0 + (y1 - y0) * np.sqrt(g.random(n) * (1 - (y0 / y1) ** 2) + (y0 / y1) ** 2) if y0 > 0 else y1 * np.sqrt(g.random(n))
    x = (g.random(n) * 2 - 1) * (np.maximum(y, 0) * EIXO * 1.08 + folga)
    k = (x > x0) & (x < x1)
    return x[k], y[k]


def _caixa(m, c, dims, giro=0.0, incl=0.0, cor=(0.20, 0.145, 0.10), g=None):
    """Tábua ou viga: caixa com quinas levemente quebradas."""
    d = np.array(dims, float) / 2
    v = np.array([(sx, sy, sz) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)], float) * d
    if g is not None:
        v += g.normal(size=v.shape) * 0.004
    ca, sa, ci, si = math.cos(giro), math.sin(giro), math.cos(incl), math.sin(incl)
    v = v @ np.array([[1, 0, 0], [0, ci, si], [0, -si, ci]])
    v = v @ np.array([[ca, sa, 0], [-sa, ca, 0], [0, 0, 1]]) + np.array(c)
    q = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    m.junta(v, np.array(cor) * (1 if g is None else 0.75 + 0.5 * g.random()), quad=q, mat=P.MADEIRA)


def pier(m, a, b, larg=1.5, alto=0.42, seed=1):
    """Deque de madeira entrando no lago."""
    g = np.random.default_rng(seed)
    a, b = np.array(a, float), np.array(b, float)
    L = np.linalg.norm(b - a)
    d = (b - a) / L
    giro = math.atan2(d[1], d[0])
    lado = np.array([-d[1], d[0]])
    n = int(L / 0.155)
    for i in range(n):
        p = a + d * (i + 0.5) * L / n
        _caixa(m, (p[0], p[1], alto + g.normal() * 0.004), (0.135, larg + g.normal() * 0.03, 0.035), giro + g.normal() * 0.008, g=g, cor=(0.235, 0.185, 0.140))
    for s in (-1, 1):
        for i in range(int(L / 1.9) + 1):
            p = a + d * min(i * 1.9 + 0.1, L - 0.08) + lado * s * larg * 0.46
            m_h = 0.95 if i % 2 == 0 or i == int(L / 1.9) else 0.0
            P.tubo(m, [(p[0], p[1], -0.9), (p[0], p[1], alto + 0.05 + m_h * 0.35)], [0.062, 0.058], 9, np.array([0.17, 0.125, 0.090]), mat=P.MADEIRA)
        q = (a + b) / 2 + lado * s * larg * 0.42
        _caixa(m, (q[0], q[1], alto - 0.075), (L, 0.07, 0.11), giro, g=g, cor=(0.17, 0.125, 0.09))


def canoa(m, pos, giro=0.0, comp=3.6, cor=(0.30, 0.055, 0.030)):
    """Canoa de madeira parada na água."""
    n, k = 26, 11
    t = np.linspace(-1, 1, n)
    larg = 0.40 * (1 - np.abs(t) ** 2.6) ** 0.9 + 0.012
    borda = 0.30 + 0.26 * np.abs(t) ** 3.2
    quilha = -0.13 + 0.24 * np.abs(t) ** 4
    ca, sa = math.cos(giro), math.sin(giro)
    for fora in (1, 0):
        a = np.linspace(-1, 1, k)
        V = []
        for i in range(n):
            w, h0, h1 = larg[i] * (1 if fora else 0.93), quilha[i] + (0 if fora else 0.035), borda[i]
            y = np.sin(a * np.pi / 2) * w
            z = h0 + (h1 - h0) * np.abs(a) ** 2.3
            V.append(np.stack([np.full(k, t[i] * comp / 2 * (1 if fora else 0.985)), y, z], 1))
        V = np.concatenate(V)
        V = np.stack([V[:, 0] * ca - V[:, 1] * sa + pos[0], V[:, 0] * sa + V[:, 1] * ca + pos[1], V[:, 2] + pos[2]], 1)
        i, j = np.meshgrid(np.arange(n - 1), np.arange(k - 1), indexing="ij")
        q = np.stack([i * k + j, i * k + j + 1, (i + 1) * k + j + 1, (i + 1) * k + j], -1).reshape(-1, 4)
        m.junta(V, np.array(cor) if fora else np.array([0.26, 0.18, 0.115]), quad=q, mat=P.MADEIRA)
    g = np.random.default_rng(4)
    for x in (-0.9, 0.1, 1.0):
        _caixa(m, (pos[0] + x * ca, pos[1] + x * sa, pos[2] + 0.23), (0.20, 0.72, 0.025), giro, g=g, cor=(0.30, 0.21, 0.13))
    return m


_CAPI = {}


def _capi_forma(pasta):
    """Corpo da capivara: volumes unidos com suavidade, como em argila."""
    if pasta in _CAPI:
        return _CAPI[pasta]
    from skimage.measure import marching_cubes

    h = 0.011
    gx, gy, gz = np.arange(-0.72, 1.02, h), np.arange(-0.30, 0.30, h), np.arange(-0.03, 0.88, h)
    X, Y, Z = np.meshgrid(gx, gy, gz, indexing="ij")

    def elip(c, r, incl=0.0):
        x, y, z = X - c[0], Y - c[1], Z - c[2]
        ci, si = math.cos(incl), math.sin(incl)
        x, z = x * ci + z * si, -x * si + z * ci
        k = np.sqrt((x / r[0]) ** 2 + (y / r[1]) ** 2 + (z / r[2]) ** 2)
        return (k - 1) * min(r)

    def capsula(a, b, ra, rb):
        a, b = np.array(a, float), np.array(b, float)
        d = b - a
        t = np.clip(((X - a[0]) * d[0] + (Y - a[1]) * d[1] + (Z - a[2]) * d[2]) / (d @ d), 0, 1)
        return np.sqrt((X - a[0] - t * d[0]) ** 2 + (Y - a[1] - t * d[1]) ** 2 + (Z - a[2] - t * d[2]) ** 2) - (ra + (rb - ra) * t)

    def une(p, q, k):
        t = np.clip(0.5 + 0.5 * (q - p) / k, 0, 1)
        return q * (1 - t) + p * t - k * t * (1 - t)

    f = elip((0.02, 0, 0.385), (0.50, 0.205, 0.215))
    f = une(f, elip((-0.30, 0, 0.365), (0.25, 0.200, 0.225)), 0.10)  # garupa
    f = une(f, elip((0.33, 0, 0.415), (0.23, 0.175, 0.200), 0.2), 0.10)  # ombro
    if pasta:
        # Cabeça baixa, comendo.
        f = une(f, capsula((0.42, 0, 0.42), (0.62, 0, 0.30), 0.150, 0.105), 0.08)
        f = une(f, elip((0.70, 0, 0.225), (0.185, 0.088, 0.098), -0.72), 0.05)
        f = une(f, elip((0.795, 0, 0.130), (0.070, 0.078, 0.076), -0.72), 0.045)
        orelha, olho, nariz = (0.595, 0.345), (0.700, 0.262), (0.838, 0.088)
    else:
        f = une(f, capsula((0.40, 0, 0.46), (0.56, 0, 0.60), 0.155, 0.110), 0.08)
        f = une(f, elip((0.70, 0, 0.635), (0.190, 0.090, 0.100), -0.10), 0.05)
        f = une(f, elip((0.835, 0, 0.605), (0.074, 0.080, 0.086), -0.05), 0.045)
        orelha, olho, nariz = (0.560, 0.735), (0.700, 0.690), (0.900, 0.632)
    for sg in (-1, 1):
        f = une(f, elip((orelha[0], sg * 0.072, orelha[1]), (0.026, 0.014, 0.036), 0.3), 0.012)
        # Patas: duas de cada lado, levemente fora de passo.
        for q, (x, dx) in enumerate(((-0.33, 0.03 * sg), (0.34, -0.03 * sg))):
            f = une(f, capsula((x + dx * 0.3, sg * 0.115, 0.27), (x + dx, sg * 0.118, 0.055), 0.088 if q == 0 else 0.074, 0.042), 0.045)
            f = une(f, elip((x + dx + 0.028, sg * 0.118, 0.022), (0.062, 0.040, 0.026)), 0.02)
    v, t, n, _ = marching_cubes(f, 0.0, spacing=(h, h, h))
    v = v + np.array([gx[0], gy[0], gz[0]])
    pelo = P.fbm3(v * np.array([10, 40, 40]) + 5, 3, 4)
    luz = np.clip((v[:, 2] - 0.05) / 0.5, 0, 1)
    cor = np.array([0.175, 0.098, 0.046]) * (0.62 + 0.62 * pelo)[:, None] * (0.70 + 0.42 * luz)[:, None]
    cor[v[:, 2] < 0.05] *= 0.45
    foc = np.exp(-(((v[:, 0] - nariz[0]) ** 2 + (v[:, 2] - nariz[1]) ** 2) / 0.070**2))[:, None]
    cor = cor * (1 - 0.62 * foc)
    for sg in (-1, 1):
        d = np.sqrt((v[:, 0] - olho[0]) ** 2 + (v[:, 1] - sg * 0.080) ** 2 + (v[:, 2] - olho[1]) ** 2)
        cor[d < 0.019] = (0.006, 0.005, 0.004)
    # Pelo curto e deitado para trás.
    g = np.random.default_rng(5)
    i = g.integers(0, len(t), 15000)
    w = g.dirichlet((1, 1, 1), len(i))
    pv = (v[t[i]] * w[..., None]).sum(1)
    pn = -P._une((n[t[i]] * w[..., None]).sum(1))
    if ((pv - np.array([0, 0, 0.36])) * pn).sum() < 0:
        pn = -pn
    pc = (cor[t[i]] * w[..., None]).sum(1) * (0.75 + 0.6 * g.random((len(i), 1)))
    ok = pv[:, 2] > 0.06
    m = P.Malha()
    m.junta(v, cor, tri=t[:, ::-1], mat=P.PENA)
    P.folhas(m, pv[ok], P._une(pn[ok] * 0.55 + np.array([-0.9, 0, -0.35]) + g.normal(size=(ok.sum(), 3)) * 0.12), pn[ok], 0.030 * (0.7 + 0.6 * g.random(ok.sum())), 0.0045, pc[ok], mat=P.PENA, dobra=0, curva=0.1)
    _CAPI[pasta] = m.pronta()
    return _CAPI[pasta]


def capivara(m, pos, giro=0.0, tam=1.0, pasta=True):
    """Capivara de pé ou pastando, com o pé em [pos]."""
    f = _capi_forma(pasta)
    ca, sa = math.cos(giro), math.sin(giro)
    v = f["v"] * tam
    v = np.stack([v[:, 0] * ca - v[:, 1] * sa + pos[0], v[:, 0] * sa + v[:, 1] * ca + pos[1], v[:, 2] + pos[2]], 1)
    m.junta(v, f["c"], tri=f["t"], quad=f["q"], mat=P.PENA)


def garca(m, pos, giro=0.0, tam=1.0, pesca=False):
    """Garça-branca parada na beira d'água."""
    ca, sa = math.cos(giro), math.sin(giro)

    def fio(pts, r, cor, lados=10, mat=P.PENA):
        c = R.curva(pts, 26) if len(pts) > 2 else np.array(pts, float)
        rr = np.interp(np.linspace(0, 1, len(c)), np.linspace(0, 1, len(r)), r)
        c = c * tam
        w = np.stack([c[:, 0] * ca - c[:, 1] * sa + pos[0], c[:, 0] * sa + c[:, 1] * ca + pos[1], c[:, 2] + pos[2]], 1)
        P.tubo(m, w, rr * tam, lados, np.array(cor), mat=mat)

    branco, preto, bico = (0.86, 0.86, 0.84), (0.030, 0.028, 0.026), (0.75, 0.42, 0.05)
    fio([(-0.36, 0, 0.50), (-0.18, 0, 0.60), (0.02, 0, 0.66), (0.16, 0, 0.70)], [0.004, 0.058, 0.098, 0.105, 0.090, 0.040], branco, 14)
    if pesca:
        fio([(0.13, 0, 0.70), (0.26, 0, 0.72), (0.34, 0, 0.62), (0.40, 0, 0.50)], [0.050, 0.026, 0.020, 0.020, 0.028, 0.026], branco)
        fio([(0.40, 0, 0.505), (0.475, 0, 0.375)], [0.014, 0.002], bico, 6)
    else:
        fio([(0.12, 0, 0.70), (0.22, 0, 0.80), (0.17, 0, 0.93), (0.16, 0, 1.04), (0.23, 0, 1.10)], [0.055, 0.030, 0.021, 0.019, 0.026, 0.025], branco)
        fio([(0.225, 0, 1.10), (0.375, 0, 1.075)], [0.015, 0.002], bico, 6)
    fio([(0.02, 0.030, 0.60), (0.035, 0.032, 0.32), (0.015, 0.032, 0.0)], [0.013, 0.008, 0.008], preto, 6)
    fio([(0.00, -0.030, 0.60), (-0.02, -0.032, 0.32), (-0.03, -0.032, 0.0)], [0.013, 0.008, 0.008], preto, 6)


def _flora(d=1.0):
    """Plantas usadas em vários cenários. [d] reduz a quantidade de folhas nos testes."""
    f = {}
    f["capim"] = [E.malha(f"capim{i}", P.capim(i, raio=0.17, alto=(0.10, 0.14, 0.18, 0.12)[i], n=int(95 * d), seco=0.10)) for i in range(4)]
    f["relva"] = [E.malha(f"relva{i}", P.capim(20 + i, raio=0.30, alto=0.24, n=int(120 * d), larg=0.010, seco=0.12)) for i in range(3)]
    f["alto"] = [E.malha(f"alto{i}", P.capim_alto(i, alto=(0.75, 0.95, 0.6)[i])) for i in range(3)]
    f["taboa"] = [E.malha(f"taboa{i}", P.taboa(i, alto=(1.35, 1.6, 1.15)[i])) for i in range(3)]
    f["branca"] = [E.malha("branca", P.florzinhas(1, P.BRANCO, alto=0.24))]
    f["amarela"] = [E.malha("amarela", P.florzinhas(2, P.AMARELO, alto=0.26))]
    f["lilas"] = [E.malha("lilas", P.florzinhas(3, P.ROXO, alto=0.30))]
    f["rosa"] = [E.malha("rosa", P.florzinhas(4, P.ROSA, alto=0.27))]
    f["pedra"] = [E.malha(f"pedra{i}", P.pedra(i, 0.5), suave=True) for i in range(4)]
    f["petala"] = [E.malha(f"petala{i}", P.caida(i, c)) for i, c in enumerate((P.AMARELO, P.AMARELO, [(0.26, 0.13, 0.045), (0.36, 0.20, 0.06)]))]
    f["seixo"] = [E.malha(f"seixo{i}", P.pedra(10 + i, 0.03, 0.6, 2, cor=(0.22, 0.165, 0.115)), suave=True) for i in range(3)]
    return f


# Copas largas de árvore de parque, em lóbulos (frações da altura).
COPAS = [
    [(0.02, 0, 0.70, 0.30, 0.30, 0.24), (0.30, 0.06, 0.56, 0.24, 0.24, 0.17), (-0.30, -0.04, 0.58, 0.24, 0.24, 0.18), (0.05, 0.28, 0.58, 0.24, 0.24, 0.18), (-0.06, -0.28, 0.55, 0.23, 0.23, 0.17), (0.18, -0.16, 0.76, 0.20, 0.20, 0.15), (-0.18, 0.14, 0.78, 0.19, 0.19, 0.14)],
    [(0, 0, 0.64, 0.36, 0.36, 0.30), (0.26, 0.10, 0.52, 0.24, 0.24, 0.19), (-0.28, 0.02, 0.50, 0.25, 0.25, 0.20), (0.02, -0.26, 0.52, 0.25, 0.25, 0.20)],
    [(-0.04, 0, 0.72, 0.27, 0.27, 0.25), (0.27, -0.06, 0.60, 0.23, 0.23, 0.18), (-0.29, 0.08, 0.55, 0.25, 0.25, 0.17), (0.08, 0.25, 0.52, 0.24, 0.24, 0.17), (0.10, -0.24, 0.48, 0.22, 0.22, 0.14)],
]


def _bosque(d=1.0):
    """Árvores inteiras, para perto e para longe."""
    f = {}
    f["grande"] = [E.malha(f"grande{i}", P.arvore(30 + i, alto=(10.0, 9.0, 9.5)[i], tronco=(2.4, 2.0, 2.6)[i], folha=("mata", "claro", "escuro")[i], pontos=int(6800 * d), por_no=int(17 * d) + 1, comp=0.105, D=0.21, galho=0.0125, copa=COPAS[i])) for i in range(3)]
    f["amarelo"] = [E.malha(f"amarelo{i}", P.ipe(40 + i, P.AMARELO)) for i in range(2)]
    f["rosa"] = [E.malha(f"iperosa{i}", P.ipe(50 + i, P.ROSA)) for i in range(2)]
    f["roxo"] = [E.malha("quaresmeira", P.ipe(60, P.ROXO, alto=5.5, cobre=0.6, folha="escuro"))]
    f["palma"] = [E.malha(f"palma{i}", P.palmeira(i, alto=(10.5, 12.0)[i], comp=2.7)) for i in range(2)]
    return f


def _longe(d=1.0):
    """Árvores com menos folhas, maiores, para a outra margem."""
    v = [P.arvore(70 + i, alto=13, tronco=3.0, folha=("mata", "claro", "escuro", "mata", "oliva")[i], pontos=int(1500 * d), por_no=6, comp=0.44, D=0.44, galho=0.03) for i in range(5)]
    f = [E.malha(f"longe{i}", m) for i, m in enumerate(v)]
    a = E.malha("longeamarelo", P.ipe(80, P.AMARELO, alto=11, comp=0.36, pontos=700, D=0.42, galho=0.03, por_no=3))
    r = E.malha("longerosa", P.ipe(81, P.ROSA, alto=11, comp=0.36, pontos=700, D=0.42, galho=0.03, por_no=3))
    p = E.malha("longepalma", P.palmeira(9, alto=13, comp=3.6, folhas_n=14))
    return dict(mata=f, amarelo=[a], rosa=[r], palma=[p])


def _outra_margem(g, dist=280.0, meia=190.0, d=1.0, ipes=0.06):
    """Mata da outra margem: árvores inteiras na beira e morros atrás."""
    f = _longe(d)
    n = 420
    x = (g.random(n) * 2 - 1) * meia * 1.15
    y = dist + 6 + 60 * g.random(n) ** 1.5 + 0.05 * np.abs(x)
    z = 0.4 + (y - dist) * 0.10
    q = g.random(n)
    pos = np.stack([x, y, z], 1)
    k1, k2, k3 = q < ipes, (q >= ipes) & (q < ipes * 1.7), (q >= ipes * 1.7) & (q < ipes * 1.7 + 0.05)
    E.espalha("mataL", f["mata"], pos[~(k1 | k2 | k3)], 1.0, 1)
    E.espalha("ipeL", f["amarelo"], pos[k1] - [0, 12, 0], 0.95, 2)
    E.espalha("rosaL", f["rosa"], pos[k2] - [0, 10, 0], 0.9, 3)
    E.espalha("palmaL", f["palma"], pos[k3] - [0, 8, 0], 0.95, 4)
    # Praia estreita de capim e a encosta.
    x, y, H, c = R.morros(-900, 900, dist, 1500, 78, 11, nx=1500, ny=360, copa=9.5, ipes=0.003)
    sobe = np.clip((y - dist) / 40, 0, 1)[:, None]
    E.objeto("encosta", E.malha("encosta", E.grade(x, y, H * sobe + 0.15, c), ["chao"], suave=True))
    x, y, H, c = R.morros(-3200, 3200, 1500, 4200, 235, 23, nx=1700, ny=300, copa=17, ipes=0.0)
    E.objeto("morro", E.malha("morro", E.grade(x, y, H, c), ["chao"], suave=True))


def _serras(seed=7, alto=1.0, perto=True):
    if perto:
        x, y, H, c = R.serra(2900, 8000, 2600, 560 * alto, seed + 3, nx=1300, ny=300, rocha=0.12, dente=0.0)
        E.objeto("serra1", E.malha("serra1", E.grade(x, y, H, c), ["serra"], suave=True))
    x, y, H, c = R.serra(5200, 15000, 5200, 2250 * alto, seed, nx=1700, ny=460, rocha=0.85, dente=1.0,
                         perfil=[(0, 0.80), (0.20, 0.92), (0.33, 0.74), (0.42, 1.02), (0.52, 0.80), (0.62, 1.16), (0.72, 0.94), (1, 0.80)])
    E.objeto("serra2", E.malha("serra2", E.grade(x, y, H, c), ["serra"], suave=True))


def _agua_plano(terra=None, x=(-1500, 1500), y=(3, 1520), cor=(0.0045, 0.020, 0.022)):
    """Espelho d'água; perto da margem o fundo aparece mais claro."""
    if terra is None:
        gx, gy = np.linspace(*x, 40), np.linspace(*y, 40)
        fundo = np.broadcast_to(np.array(cor), (40, 40, 3))
    else:
        gx = np.unique(np.concatenate([np.linspace(x[0], -60, 20), np.linspace(-60, 60, 400), np.linspace(60, x[1], 20)]))
        gy = np.unique(np.concatenate([np.linspace(y[0], 90, 300), np.geomspace(90, y[1], 40)]))
        X, Y = np.meshgrid(gx, gy)
        dentro = (np.abs(X) < 60) & (Y < 88)
        prof = np.where(dentro, np.clip(-terra(X, Y), 0, 50), 50)
        k = np.exp(-prof / 1.1)[..., None]
        fundo = np.array(cor) * (1 - k) + np.array([0.060, 0.062, 0.030]) * k
    m = E.grade(gx, gy, np.zeros((len(gy), len(gx))), (0, 0, 0))
    E.objeto("agua", E.malha("agua", m, ["agua"], extra=dict(fundo=("FLOAT_COLOR", np.asarray(fundo).reshape(-1, 3)))))


def _trilha_cor(d, meia, X, Y, base, seed=3, terra=(0.255, 0.150, 0.082)):
    """Cor do chão: terra batida no meio, barranco e gramado para fora."""
    n = R.fbm(X * 1.3, Y * 1.3, seed, 5)
    n2 = R.fbm(X * 5, Y * 5, seed + 9, 4)
    borda = meia * (1 + 0.16 * n + 0.07 * n2)
    k = 1 - R.suave(0.86, 1.10, d / borda)
    t = np.array(terra) * (1 + 0.22 * n + 0.10 * n2)[..., None]
    trilho = np.exp(-((d / meia - 0.42) / 0.16) ** 2)[..., None]  # dois rastros mais claros
    t = t * (0.90 + 0.22 * trilho)
    folha = np.array([0.105, 0.075, 0.040])
    b = np.exp(-((d / meia - 1.0) / 0.12) ** 2)[..., None]
    t = t * (1 - 0.45 * b) + folha * 0.45 * b
    return base * (1 - k[..., None]) + t * k[..., None], k


class Terreno:
    """Chão com trilha: relevo, cores e as contas de distância usadas pelo plantio."""

    def __init__(self, x, y, H, m, trilha, meia, seed=3, terra=(0.255, 0.150, 0.082), grama=(0.052, 0.080, 0.024), mat="chao", funda=0.07):
        X, Y = np.meshgrid(x, y)
        self.tr, self.meia = trilha, meia
        self.larg = np.interp(Y, *np.array(meia).T)
        dt, _ = R.perto_da_curva(X, Y, trilha)
        H = H - funda * R.suave(0, 0.35, np.clip(1 - dt / (self.larg * 1.25), 0, 1))
        base = np.array(grama) * (1 + 0.35 * R.fbm(X / 1.8, Y / 1.8, 31 + seed, 5))[..., None]
        cor, _ = _trilha_cor(dt, self.larg, X, Y, base, seed, terra)
        molhado = np.zeros_like(H)
        if m is not None:
            praia = np.exp(-np.maximum(m, 0) / 0.42)[..., None]
            cor = cor * (1 - praia) + np.array([0.115, 0.082, 0.050]) * praia
            molhado = np.exp(-np.maximum(m, 0) / 0.20)
            cor = cor * (1 - 0.45 * molhado[..., None])
        E.objeto("chao", E.malha("chao", E.grade(x, y, H, cor), [mat], suave=True, extra=dict(molhado=("FLOAT", molhado))))
        self.alt, self.dtr = R.Campo(x, y, H), R.Campo(x, y, dt / self.larg)
        self.mar = R.Campo(x, y, m if m is not None else np.full_like(H, 99.0))

    clareiras = ()

    def livre(self, a, b):
        """Fora das clareiras, onde o capim fica baixo para os bichos aparecerem."""
        k = np.ones(len(a), bool)
        for x, y, r in self.clareiras:
            k &= (a - x) ** 2 + (b - y) ** 2 > r * r
        return k

    def no(self, px, py, dz=0.0):
        return np.stack([px, py, self.alt(px, py) + dz], 1)

    def um(self, me, px, py, esc=1.0, giro=0.0, nome="planta"):
        E.objeto(nome, me, (px, py, self.alt(px, py) - 0.06), (0, 0, giro), esc)

    def gramado(self, g, f, det=1.0, perto=(0.7, 17), longe=(10, 80), x=45, alto=0.62, flores=(), franja=34, livre=2.2):
        """Grama miúda perto, maior ao longe, franja caindo na trilha, capim alto e flores."""
        a, b = _nuvem(g, int(34000 * det), -x, x, *perto)
        k = (self.mar(a, b) > 0.35) & (self.dtr(a, b) > 0.92 + 0.26 * g.random(len(a))) & (self.livre(a, b) | (g.random(len(a)) < 0.25))
        E.espalha("grama", f["capim"], self.no(a[k], b[k], -0.012), 1.0, 1, tomba=0.12)
        a, b = _nuvem(g, int(30000 * det), -x, x, *longe)
        k = (self.mar(a, b) > 0.4) & (self.dtr(a, b) > 1.06 + 0.3 * g.random(len(a))) & self.livre(a, b)
        E.espalha("relva", f["relva"], self.no(a[k], b[k], -0.02), 1.0 + b[k] / 90, 2, tomba=0.12)
        tr = self.tr
        q = np.repeat(np.arange(len(tr)), franja)
        s = g.choice([-1, 1], len(q)) * (0.98 + 0.20 * g.random(len(q)))
        n = P._une(np.stack([-np.gradient(tr[:, 1]), np.gradient(tr[:, 0])], 1))
        a, b = (tr[q] + n[q] * (s * np.interp(tr[q, 1], *np.array(self.meia).T))[:, None] + g.normal(size=(len(q), 2)) * 0.10).T
        k = (b > 0.4) & (b < 45) & (self.mar(a, b) > 0.4)
        E.espalha("franja", f["relva"], self.no(a[k], b[k], -0.02), 0.62 + b[k] / 80, 21, tomba=0.15)
        if alto:
            a, b = _nuvem(g, 5200, -x, x, 1.6, 60)
            n = R.fbm(a / 2.2, b / 2.2, 41, 3)
            k = (self.mar(a, b) > 0.5) & (self.dtr(a, b) > 1.5) & (n > 0.10 + 0.25 * (np.abs(a) < livre)) & self.livre(a, b)
            E.espalha("alto", f["alto"], self.no(a[k], b[k], -0.03), alto, 3, tomba=0.08)
        for i, (nome, lim) in enumerate(flores):
            a, b = _nuvem(g, 5200, -30, 30, 1.3, 34)
            n = R.fbm(a / 1.5 + 9 * i, b / 1.5, 51 + i, 3)
            k = (self.mar(a, b) > 0.8) & (self.dtr(a, b) > 1.12) & (n > lim) & self.livre(a, b)
            E.espalha(nome, f[nome], self.no(a[k], b[k]), 1.0 + b[k] / 40, 4 + i, tomba=0.1)

    def caminho(self, g, f, petala=None, chance=0.16, seixos=6500, ate=28):
        """Seixos e folhas secas; [petala] = (x, y, raio) embaixo dos ipês."""
        a, b = _nuvem(g, seixos, -4, 14, 0.9, ate)
        k = self.dtr(a, b) < 1.02
        E.espalha("seixo", f["seixo"], self.no(a[k], b[k], -0.004), 0.16 + 0.42 * g.random(k.sum()) ** 3, 11)
        a, b = _nuvem(g, 5200, -5, 14, 0.9, ate)
        p = np.full(len(a), chance)
        for px, py, pr in petala or ():
            p += (1 - chance) * np.exp(-((a - px) ** 2 + (b - py) ** 2) / pr**2)
        k = (self.dtr(a, b) < 1.25) & (g.random(len(a)) < p)
        E.espalha("petala", f["petala"], self.no(a[k], b[k], 0.006), 1.0, 22, tomba=0.25)


def _moitas():
    return [E.malha("moita1", P.arbusto(1, 0.9, 0.8, "mata", P.ROSA, 0.10)), E.malha("moita2", P.arbusto(2, 1.0, 0.7, "claro")), E.malha("moita3", P.arbusto(3, 0.8, 0.9, "escuro", P.BRANCO, 0.08))]


def lago(det=1.0):
    """A trilha desce até o lago e segue pela margem direita; serra ao fundo."""
    g = np.random.default_rng(11)
    cel = 0.09
    x, y = np.arange(-46, 46, cel), np.arange(-3, 84, cel)
    X, Y = np.meshgrid(x, y)
    px = [-60, -30, -14, -6, 0, 1.6, 3.4, 5.4, 7.6, 11, 16, 23, 31, 46]
    py = [15.5, 16.5, 17.5, 18.6, 19.6, 20.6, 23.5, 28, 34, 41, 47, 53, 58, 63]
    ys = np.interp(X, px, py) + 0.9 * R.fbm(X / 6, Y / 6, 4, 4) + 0.35 * R.fbm(X / 1.3, Y / 1.3, 5, 3)
    terra = Y < ys
    terra |= ((X + 33) / 19) ** 2 + ((Y - 66) / 8.5) ** 2 < 1 + 0.35 * R.fbm(X / 7, Y / 7, 8, 4)
    m = R.margem(terra, cel)
    tr = R.curva([(0.15, -4), (0.0, 1), (0.30, 6), (0.15, 10.5), (1.0, 15), (3.6, 19.5), (6.6, 25.5), (9.2, 32), (13, 38.5), (19, 44), (28, 50), (40, 55)], 240)
    baixada = 3.15 * (1 - R.suave(1.5, 19.5, Y)) * np.clip(m / 4, 0, 1)
    solo = np.where(m > 0, 0.30 * (1 - np.exp(-np.maximum(m, 0) / 0.55)) + 0.055 * np.minimum(np.maximum(m, 0), 22), 0.42 * m)
    ond = 0.16 * R.fbm(X / 4.2, Y / 4.2, 21, 4) + 0.035 * R.fbm(X / 0.7, Y / 0.7, 22, 4)
    c = Terreno(x, y, solo + baixada + ond * np.clip(m / 1.5, 0, 1), m, tr, [(0, 0.88), (5, 0.84), (14, 0.92), (30, 1.0), (60, 1.0)])
    alt, mar = c.alt, c.mar
    _agua_plano(mar)

    f = _flora(det)
    bichos = ((-2.45, 9.0), (-4.35, 10.0), (-1.45, 8.55))
    c.clareiras = [(a + dx, b - 0.25, 0.75) for a, b in bichos for dx in (-0.4, 0.4)]
    c.gramado(g, f, det, flores=(("branca", 0.30), ("amarela", 0.32), ("lilas", 0.30), ("rosa", 0.42)))
    c.caminho(g, f, petala=[(4.6, 14.8, 5.5)])
    # Taboas na margem, em moitas.
    a = (g.random(9000) * 2 - 1) * 45
    b = 13 + 60 * g.random(9000)
    n = R.fbm(a / 3.0, b / 3.0, 61, 3)
    k = (np.abs(mar(a, b) + 0.12) < 0.42) & (n > 0.02) & (np.abs(a) < b * EIXO * 1.1 + 2) & ~((a > -4.6) & (a < 0.6) & (b < 26)) & (c.dtr(a, b) > 1.5)
    E.espalha("taboa", f["taboa"], np.stack([a, b, np.maximum(alt(a, b), -0.12)], 1)[k], 0.86, 9, tomba=0.05)
    p = np.array([(-0.9, 19.0, 0.9), (0.25, 20.1, 0.62), (1.55, 20.6, 0.85), (-6.2, 18.2, 1.25), (4.6, 26.0, 0.9), (-1.75, 3.0, 0.40), (2.05, 6.2, 0.52), (2.55, 6.7, 0.34), (-2.2, 9.0, 0.46), (7.0, 32.6, 1.0), (-3.0, 5.2, 0.30)])
    E.espalha("pedra", f["pedra"], c.no(p[:, 0], p[:, 1], -0.05), p[:, 2], 10)

    w = _bosque(det)
    c.um(w["grande"][0], -6.3, 11.6, 0.92, 0.4)
    c.um(w["grande"][2], -10.5, 14.6, 0.95, 2.0)
    c.um(w["grande"][1], -15.5, 14.8, 1.0, 4.0)
    c.um(w["amarelo"][0], 5.9, 15.8, 1.0, 0.9)
    c.um(w["grande"][1], 11.6, 22.5, 0.86, 1.2)
    c.um(w["grande"][2], 17.0, 31, 1.0, 3.1)
    c.um(w["grande"][0], 22.5, 39, 1.05, 5.0)
    c.um(w["rosa"][0], 14.6, 43.6, 1.0, 2.2)
    c.um(w["palma"][0], 20.5, 49.5, 0.92, 0.3)
    c.um(w["palma"][1], 24.5, 52.5, 0.92, 1.3)
    c.um(w["roxo"][0], 9.4, 28.4, 0.85, 0.2)
    # Península da esquerda.
    c.um(w["grande"][1], -27, 65.5, 1.0, 0.7)
    c.um(w["grande"][0], -34, 67, 1.05, 2.9)
    c.um(w["amarelo"][1], -21.0, 64.0, 1.0, 0.3)
    c.um(w["palma"][0], -29.5, 62.5, 0.85, 0.3)
    c.um(w["rosa"][1], -24.0, 67.0, 1.0, 1.3)
    p = np.array([(-3.6, 8.0), (-4.4, 12.9), (-6.4, 13.0), (4.4, 12.2), (5.2, 13.6), (7.4, 18.0), (8.9, 20.0), (-7.4, 15.6), (10.5, 25.6), (12.4, 31), (15.8, 36.5), (-24, 61.5), (-19, 63), (-31, 61.0)])
    E.espalha("moita", _moitas(), c.no(p[:, 0], p[:, 1], -0.05), 0.95, 12)

    mm = P.Malha()
    pier(mm, (-2.15, 18.2), (-3.35, 29.5), larg=1.45)
    canoa(mm, (-1.55, 25.6, 0.0), giro=1.42, comp=3.7)
    for (a, b), gi, t, ps in zip(bichos, (0.10, 2.95, 0.05), (1.0, 0.95, 0.50), (False, True, False)):
        capivara(mm, (a, b, alt(a, b) + 0.02), gi, t, ps)
    garca(mm, (-6.8, 21.2, -0.10), 0.5, 1.05)
    garca(mm, (0.9, 23.2, -0.12), 2.6, 1.0, pesca=True)
    E.objeto("bichos", E.malha("bichos", mm.pronta(), suave=True))

    _outra_margem(g, d=det)
    _serras()
    olho = alt(0.0, 0.0) + 1.62
    E.nevoa((0, 0, olho), 60, 9000)
    E.camera((0.0, 0.0, olho))
    return E.luzes()


def gramado(det=1.0):
    """Gramado aberto à beira do lago, sem trilha: o chão da retrospectiva e do
    backup, onde o app desenha por cima."""
    g = np.random.default_rng(81)
    cel = 0.09
    x, y = np.arange(-60, 60, cel), np.arange(-3, 62, cel)
    X, Y = np.meshgrid(x, y)
    px = [-60, -40, -22, -10, 0, 9, 20, 34, 48, 60]
    py = [26, 25, 27.5, 30.5, 32.5, 31.5, 28.0, 29, 34, 40]
    m = R.margem(Y < np.interp(X, px, py) + 1.2 * R.fbm(X / 7, Y / 7, 4, 4) + 0.35 * R.fbm(X / 1.3, Y / 1.3, 5, 3), cel)
    solo = np.where(m > 0, 0.26 * (1 - np.exp(-np.maximum(m, 0) / 0.55)) + 0.026 * np.minimum(np.maximum(m, 0), 32), 0.42 * m)
    ond = 0.11 * R.fbm(X / 5, Y / 5, 21, 4) + 0.02 * R.fbm(X / 0.7, Y / 0.7, 22, 3)
    c = Terreno(x, y, solo + ond * np.clip(m / 1.5, 0, 1), m, R.curva([(400, -4), (400, 40), (400, 90)], 12), [(0, 0.5), (90, 0.5)])
    _agua_plano(c.mar)
    f = _flora(det)
    c.gramado(g, f, det * 1.25, perto=(0.5, 19), longe=(5, 60), alto=0, flores=(("branca", 0.36), ("amarela", 0.38), ("lilas", 0.40)))
    a = (g.random(9000) * 2 - 1) * 40
    b = 22 + 22 * g.random(9000)
    n = R.fbm(a / 3.0, b / 3.0, 61, 3)
    k = (np.abs(c.mar(a, b) + 0.12) < 0.42) & (n > 0.06) & (np.abs(a) > 3.5)
    E.espalha("taboa", f["taboa"], np.stack([a, b, np.maximum(c.alt(a, b), -0.12)], 1)[k], 0.86, 9, tomba=0.05)
    w = _bosque(det)
    for q, i, a, b, t, r in (("amarelo", 0, -12.6, 26.0, 0.95, 0.4), ("grande", 1, -17.2, 25.0, 0.92, 2.2), ("rosa", 0, 12.4, 26.6, 0.95, 1.1), ("grande", 0, 16.8, 25.6, 0.92, 3.0), ("palma", 0, -21, 25.5, 0.8, 1.0)):
        c.um(w[q][i], a, b, t, r)
    mm = P.Malha()
    garca(mm, (-6.2, 32.4, -0.10), 0.5, 1.05)
    garca(mm, (5.4, 33.2, -0.12), 2.6, 1.0, pesca=True)
    garca(mm, (7.0, 33.6, -0.12), 0.2, 1.0)
    E.objeto("bichos", E.malha("bichos", mm.pronta(), suave=True))
    _outra_margem(g, d=det)
    _serras()
    olho = c.alt(0.0, 0.0) + 1.62
    E.nevoa((0, 0, olho), 60, 9000)
    E.camera((0.0, 0.0, olho))
    return E.luzes()


def banco(m, pos, giro=0.0, larg=1.55):
    """Banco de praça em madeira, sem ferragem à mostra."""
    g = np.random.default_rng(8)
    ca, sa = math.cos(giro), math.sin(giro)

    def t(x, y, z, dims, incl=0.0, cor=(0.25, 0.165, 0.10)):
        _caixa(m, (pos[0] + x * ca - y * sa, pos[1] + x * sa + y * ca, pos[2] + z), dims, giro, incl, cor, g)

    for i in range(4):
        t(0, -0.05 - i * 0.115, 0.45, (larg, 0.095, 0.035))
    for i in range(3):
        t(0, 0.075 + i * 0.030, 0.58 + i * 0.125, (larg, 0.030, 0.095), -0.22)
    for s in (-1, 1):
        t(s * larg * 0.40, -0.06, 0.22, (0.07, 0.07, 0.46), cor=(0.12, 0.085, 0.06))
        t(s * larg * 0.40, -0.40, 0.22, (0.07, 0.07, 0.46), cor=(0.12, 0.085, 0.06))
        t(s * larg * 0.40, 0.09, 0.62, (0.06, 0.045, 0.46), -0.22, (0.12, 0.085, 0.06))
        t(s * larg * 0.40, -0.23, 0.415, (0.06, 0.46, 0.05), cor=(0.12, 0.085, 0.06))


def parque(det=1.0):
    """Alameda de ipês floridos com o tapete de pétalas e o lago à direita."""
    g = np.random.default_rng(21)
    cel = 0.10
    x, y = np.arange(-46, 46, cel), np.arange(-3, 96, cel)
    X, Y = np.meshgrid(x, y)
    # Lago à direita, depois da primeira fila de árvores.
    lag = ((X - 25) / 18.5) ** 2 + ((Y - 38) / 17.5) ** 2 - 0.30 * R.fbm(X / 9, Y / 9, 14, 4)
    m = R.margem(lag > 1, cel)
    tr = R.curva([(0.1, -4), (0.0, 2), (-0.25, 8), (-0.2, 14), (0.5, 20), (1.6, 27), (2.0, 34), (0.6, 42), (-3.0, 50), (-9, 58), (-18, 64)], 240)
    solo = np.where(m > 0, 0.30 * (1 - np.exp(-np.maximum(m, 0) / 0.6)) + 0.022 * np.minimum(np.maximum(m, 0), 30), 0.42 * m)
    solo = solo + 0.9 * R.suave(3, 26, -X) * R.suave(0, 40, Y) + 0.035 * np.maximum(Y - 40, 0) * (X < 12)
    ond = 0.13 * R.fbm(X / 5.0, Y / 5.0, 21, 4) + 0.03 * R.fbm(X / 0.7, Y / 0.7, 22, 4)
    c = Terreno(x, y, solo + ond * np.clip(m / 1.5, 0, 1), m, tr, [(0, 0.98), (6, 0.96), (20, 1.05), (60, 1.1)], seed=5)
    alt, mar = c.alt, c.mar
    _agua_plano(mar)
    f = _flora(det)
    c.gramado(g, f, det, perto=(0.7, 20), longe=(12, 92), alto=0, flores=(("branca", 0.34), ("lilas", 0.42)))
    ipes = [(-4.2, 9.6, "amarelo", 0, 0.98), (4.5, 10.8, "rosa", 0, 0.96), (-4.5, 15.6, "rosa", 1, 1.0), (4.8, 17.2, "amarelo", 1, 1.02), (-4.3, 21.8, "amarelo", 0, 1.0), (6.3, 24.0, "rosa", 1, 1.0),
            (-3.6, 28.4, "rosa", 0, 1.0), (-3.4, 35.0, "amarelo", 1, 1.02), (6.2, 47.0, "amarelo", 0, 1.05), (-6.4, 43.0, "rosa", 1, 1.0), (1.6, 53.5, "rosa", 0, 1.0)]
    w = _bosque(det)
    for i, (a, b, cor, v, esc) in enumerate(ipes):
        c.um(w[cor][v], a, b, esc, i * 1.7)
    # Tapete de pétalas embaixo de cada um.
    for cor, fl in (("amarelo", P.AMARELO), ("rosa", P.ROSA)):
        ms = [E.malha(f"tapete {cor}{i}", P.caida(30 + i, fl, 9)) for i in range(3)]
        a, b = _nuvem(g, 26000, -14, 16, 1.6, 60)
        p = np.zeros(len(a))
        for (px, py, q, _, _) in ipes:
            if q == cor:
                p = np.maximum(p, np.exp(-(((a - px) ** 2 + (b - py) ** 2) / 3.1**2) ** 1.3))
        k = (g.random(len(a)) < p * 0.9) & (mar(a, b) > 0.2)
        E.espalha(f"tapete {cor}", ms, c.no(a[k], b[k], 0.012 + 0.05 * (c.dtr(a[k], b[k]) > 1)), 1.0 + b[k] / 40, 40, tomba=0.3)
    c.caminho(g, f, chance=0.10)
    # Taboas e pedras do lago.
    a, b = 4 + 40 * g.random(9000), 18 + 44 * g.random(9000)
    n = R.fbm(a / 3.0, b / 3.0, 61, 3)
    k = (np.abs(mar(a, b) + 0.12) < 0.42) & (n > 0.10)
    E.espalha("taboa", f["taboa"], np.stack([a, b, np.maximum(alt(a, b), -0.12)], 1)[k], 0.86, 9, tomba=0.05)
    p = np.array([(8.6, 27.5, 0.9), (7.6, 31.0, 1.2), (9.6, 25.8, 0.6), (-2.6, 5.0, 0.30), (2.9, 7.4, 0.42)])
    E.espalha("pedra", f["pedra"], c.no(p[:, 0], p[:, 1], -0.05), p[:, 2], 10)
    # Mata em volta do gramado.
    n = 74
    a, b = np.concatenate([-12 - 30 * g.random(n), (g.random(n) * 2 - 1) * 46]), np.concatenate([16 + 66 * g.random(n), 62 + 30 * g.random(n)])
    k = (mar(a, b) > 2) & (c.dtr(a, b) > 3.4)
    E.espalha("mata", w["grande"], c.no(a[k], b[k], -0.1), 1.0, 44)
    for (a, b, e) in ((10.5, 58, 0.95), (13.5, 60, 1.05), (17, 59, 0.9)):
        c.um(w["palma"][int(a) % 2], a, b, e, a)
    p = np.array([(-7.4, 12.4), (-8.2, 18.2), (8.0, 14.2), (9.4, 20.6), (-9.0, 25), (-8.0, 33), (7.4, 21.2)])
    E.espalha("moita", _moitas(), c.no(p[:, 0], p[:, 1], -0.05), 0.95, 12)
    mm = P.Malha()
    banco(mm, (-2.35, 12.7, alt(-2.35, 12.7)), giro=1.42)
    banco(mm, (-2.0, 25.2, alt(-2.0, 25.2)), giro=1.5)
    capivara(mm, (3.15, 13.9, alt(3.15, 13.9)), 2.75, 1.0, pasta=True)
    capivara(mm, (4.75, 14.6, alt(4.75, 14.6)), 0.35, 0.95, pasta=False)
    capivara(mm, (2.55, 12.9, alt(2.55, 12.9)), 0.3, 0.48, pasta=False)
    garca(mm, (11.2, 29.2, -0.10), 2.8, 1.05)
    garca(mm, (14.0, 33.0, -0.10), 2.2, 1.0, pesca=True)
    E.objeto("bichos", E.malha("bichos", mm.pronta(), suave=True))
    x, y, H, cc = R.morros(-900, 900, 96, 1500, 60, 11, nx=1500, ny=380, copa=9.0, ipes=0.003)
    E.objeto("encosta", E.malha("encosta", E.grade(x, y, H * np.clip((y - 96) / 60, 0, 1)[:, None] + 1.4, cc), ["chao"], suave=True))
    x, y, H, cc = R.morros(-3200, 3200, 1500, 4200, 235, 23, nx=1700, ny=300, copa=17, ipes=0.0)
    E.objeto("morro", E.malha("morro", E.grade(x, y, H, cc), ["chao"], suave=True))
    _serras()
    olho = alt(0.0, 0.0) + 1.62
    E.nevoa((0, 0, olho), 60, 9000)
    E.camera((0.0, 0.0, olho))
    return E.luzes()


def _hortensia(seed, cores):
    """Moita de hortênsia: folhas largas e bolas de flor."""
    g = np.random.default_rng(seed)
    m = P.Malha()
    n = 900
    d = P._une(g.normal(size=(n, 3)) + np.array([0, 0, 0.3]))
    pos = d * np.array([0.60, 0.60, 0.52]) * (0.80 + 0.25 * g.random((n, 1))) + np.array([0, 0, 0.42])
    pos[:, 2] = np.abs(pos[:, 2])
    P.folhas(m, pos, d + g.normal(size=(n, 3)) * 0.5, d + np.array([0, 0, 0.9]), 0.13 * (0.7 + 0.5 * g.random(n)), 0.085, P._mistura(g, n, P.VERDES["mata"]) * (0.6 + 0.5 * pos[:, 2:]))
    k = 34
    c = P._une(g.normal(size=(k, 3)) + np.array([0, 0, 0.75])) * np.array([0.64, 0.64, 0.56]) + np.array([0, 0, 0.46])
    for i in range(k):
        if c[i, 2] < 0.18:
            continue
        q = 80
        e = P._une(g.normal(size=(q, 3)))
        r = 0.088 * (0.75 + 0.4 * g.random())
        cor = P._mistura(g, 1, cores)[0] * (0.85 + 0.3 * g.random((q, 1)))
        P.folhas(m, c[i] + e * r, np.cross(e, g.normal(size=(q, 3))), e, 0.036, 0.034, cor, mat=P.FLOR, dobra=0.05, curva=0.1)
    return m.pronta()


AZUL = [(0.105, 0.170, 0.560), (0.165, 0.245, 0.660), (0.290, 0.300, 0.700)]


def serra(det=1.0):
    """Trilha no alto da Mantiqueira: araucárias, hortênsias e o mar de nuvens."""
    g = np.random.default_rng(31)
    cel = 0.10
    x, y = np.arange(-46, 46, cel), np.arange(-3, 72, cel)
    X, Y = np.meshgrid(x, y)
    tr = R.curva([(0.1, -4), (0.0, 2), (0.35, 7), (0.25, 11.5), (-0.9, 15.6), (-3.4, 18.6), (-7.6, 20.4), (-13, 21.4), (-21, 22.5), (-34, 23)], 240)
    # Lombada do morro: o chão cai para o vale depois de 27 m.
    beira = 22 + 2.4 * R.fbm(X / 14, Y * 0, 3, 3) + 0.10 * np.abs(X)
    cai = np.maximum(Y - beira, 0)
    H = -0.030 * Y - 0.0074 * np.maximum(Y, 0) ** 2 * np.clip(1.15 - np.abs(X) / 30, 0.25, 1) + 1.5 * np.exp(-(((X - 12) / 6.5) ** 2 + ((Y - 17) / 9) ** 2)) + 1.6 * np.exp(-(((X + 14) / 7) ** 2 + ((Y - 15) / 9) ** 2)) - 0.030 * cai**2.05
    H = H + 0.16 * R.fbm(X / 4.4, Y / 4.4, 21, 4) + 0.035 * R.fbm(X / 0.7, Y / 0.7, 22, 4)
    c = Terreno(x, y, H, None, tr, [(0, 0.86), (6, 0.82), (20, 0.95), (60, 1.0)], seed=7, terra=(0.270, 0.165, 0.095), grama=(0.075, 0.088, 0.028))
    alt = c.alt
    f = _flora(det)
    c.gramado(g, f, det, longe=(10, 50), alto=0.72, livre=1.6, flores=(("branca", 0.26), ("amarela", 0.24), ("lilas", 0.22), ("rosa", 0.34)))
    c.caminho(g, f, chance=0.06)
    h = [E.malha(f"hortensia{i}", _hortensia(i, c2)) for i, c2 in enumerate((AZUL, [(0.36, 0.22, 0.62), (0.50, 0.34, 0.70)], AZUL))]
    p = np.array([(1.75, 6.4, 0.62), (2.35, 7.5, 0.80), (3.1, 8.4, 0.95), (2.2, 9.7, 0.80), (3.4, 10.6, 1.0), (2.5, 12.2, 0.95), (3.9, 13.2, 1.1), (1.6, 14.9, 0.95), (2.9, 15.6, 1.1), (4.8, 11.6, 0.9),
                  (-2.0, 8.8, 0.70), (-2.9, 9.8, 0.85), (-3.7, 11.0, 0.95), (-4.4, 12.6, 1.0), (-5.0, 14.6, 1.05), (1.0, 17.0, 1.0), (2.2, 18.4, 1.0)])
    E.espalha("hortensia", h, c.no(p[:, 0], p[:, 1], -0.06), p[:, 2], 12)
    a = [E.malha(f"araucaria{i}", P.araucaria(i, alto=(13, 11, 15)[i])) for i in range(3)]
    for (px, py, e, i) in ((-8.0, 15.8, 0.70, 0), (-12.4, 20.5, 0.80, 2), (-17, 25, 0.9, 0), (9.0, 17.6, 0.60, 1), (12.6, 21.2, 0.74, 2), (11.0, 25.6, 0.66, 0), (17.5, 27, 0.9, 1), (-4.6, 25.4, 0.44, 1)):
        c.um(a[i], px, py, e, px)
    p = np.array([(4.6, 7.2, 0.9), (5.6, 8.6, 1.5), (-3.4, 6.6, 0.7), (-3.4, 16.4, 0.9), (4.4, 19.8, 1.5), (6.4, 21.0, 2.0), (-8.0, 22.8, 1.3), (0.6, 21.4, 1.1), (-1.55, 4.4, 0.34)])
    E.espalha("pedra", f["pedra"], c.no(p[:, 0], p[:, 1], -0.08), p[:, 2], 10)
    # Vale: morros de mata embaixo, com a névoa entre eles.
    olho = alt(0.0, 0.0) + 1.62
    for (y0, y1, al, z0, sd, cp) in ((330, 1500, 175, -330, 11, 11.0), (1500, 4000, 420, -400, 23, 20.0)):
        x, y, H, cc = R.morros(-y1 * 0.85, y1 * 0.85, y0, y1, al, sd, nx=1500, ny=360, copa=cp, ipes=0.0)
        E.objeto(f"vale{sd}", E.malha(f"vale{sd}", E.grade(x, y, H + z0, cc), ["chao"], suave=True))
    x, y, H, cc = R.serra(3900, 11000, 3200, 900, 13, nx=1400, ny=330, rocha=0.25, dente=0.2)
    E.objeto("serra1", E.malha("serra1", E.grade(x, y, H - 420, cc), ["serra"], suave=True))
    x, y, H, cc = R.serra(7200, 20000, 6200, 2350, 29, nx=1700, ny=460, rocha=0.8, dente=0.9, perfil=[(0, 0.9), (0.22, 1.0), (0.36, 0.82), (0.47, 1.14), (0.58, 0.84), (0.7, 1.02), (1, 0.86)])
    E.objeto("serra2", E.malha("serra2", E.grade(x, y, H - 520, cc), ["serra"], suave=True))
    # Piso do mar de nuvens, para nenhum buraco aparecer entre os morros.
    v = np.linspace(-9000, 9000, 60), np.geomspace(240, 9000, 60)
    E.objeto("piso", E.malha("piso", E.grade(*v, np.full((60, 60), -430.0), (0.5, 0.5, 0.5)), ["chao"]))
    E.nevoa((0, 0, olho), 60, 9000, topo=-215.0, forte=1.0)
    E.camera((0.0, 0.0, olho))
    return E.luzes()


def _pastos(g, y0, det=1.0, base=1.4):
    """Mar de morros: pasto claro, capões de mata e árvores soltas."""
    x, y = np.linspace(-900, 900, 900), np.geomspace(y0, 1700, 420)
    X, Y = np.meshgrid(x, y)
    sobe = R.suave(y0, y0 + 260, Y)
    H = base + sobe * (26 * (0.9 + 1.2 * R.fbm(X / 210, Y / 210, 71, 4, 0.42)) + 46 * R.suave(400, 1500, Y))
    n = R.fbm(X / 60, Y / 60, 73, 5)
    cor = np.array([0.105, 0.150, 0.036]) * (1 + 0.30 * n[..., None]) + np.array([0.05, 0.02, 0.0]) * np.clip(R.fbm(X / 130, Y / 130, 74, 4), 0, 1)[..., None]
    E.objeto("pasto", E.malha("pasto", E.grade(x, y, H, cor), ["chao"], suave=True))
    # A grade em y é geométrica: amostra por interpolação própria.
    alt = lambda a, b: R.Campo(x, np.arange(len(y)), H)(a, np.interp(b, y, np.arange(len(y))))
    f = _longe(det)
    q = 5200
    b = y0 + 6 + (1250 - y0) * g.random(q) ** 1.5
    a = (g.random(q) * 2 - 1) * (b * EIXO * 1.15 + 12)
    mata = R.fbm(a / 95, b / 95, 77, 4)
    k = (mata > 0.13) | (g.random(q) < 0.035)
    a, b = a[k], b[k]
    pos = np.stack([a, b, alt(a, b) - 0.3], 1)
    t = g.random(len(a))
    E.espalha("capao", f["mata"], pos[t > 0.05], 0.92, 71)
    E.espalha("capao ipe", f["amarelo"], pos[t < 0.022], 0.9, 72)
    E.espalha("capao rosa", f["rosa"], pos[(t >= 0.022) & (t < 0.034)], 0.9, 73)
    E.espalha("capao palma", f["palma"], pos[(t >= 0.034) & (t < 0.05)], 0.9, 74)


def _cerca(m, pts, alt, g, cor=(0.20, 0.155, 0.115)):
    """Cerca de sítio: mourões e duas varas."""
    for i, (a, b) in enumerate(pts):
        z = alt(a, b)
        P.tubo(m, [(a, b, z - 0.2), (a + g.normal() * 0.02, b, z + 1.05 + g.normal() * 0.04)], [0.066, 0.060], 8, np.array(cor) * (0.8 + 0.4 * g.random()), mat=P.MADEIRA)
        if i:
            a0, b0 = pts[i - 1]
            z0 = alt(a0, b0)
            for h in (0.48, 0.90):
                P.tubo(m, [(a0, b0, z0 + h), ((a + a0) / 2, (b + b0) / 2, (z + z0) / 2 + h - 0.02), (a, b, z + h)], [0.036, 0.034, 0.036], 6, np.array(cor) * (0.85 + 0.3 * g.random()), mat=P.MADEIRA)


def _pista(tr, L, ht, x, y, n=700):
    """Fita de asfalto com faixas ao longo de [tr]; devolve o eixo e a normal dele."""
    s = np.linspace(0, 1, n)
    C = np.stack([np.interp(s, L / L[-1], tr[:, q]) for q in range(2)], 1)
    nor = P._une(np.stack([-np.gradient(C[:, 1]), np.gradient(C[:, 0])], 1))
    lat = np.array([-2.30, -2.14, -2.05, -1.0, -0.16, -0.06, 0.06, 0.16, 1.0, 2.05, 2.14, 2.30])
    V = C[:, None] + nor[:, None] * lat[None, :, None]
    zc = np.interp(s, L / L[-1], ht(np.clip(tr[:, 0], x[0], x[-1]), np.clip(tr[:, 1], 0, y[-1])))
    Z = zc[:, None] + 0.085 - 0.012 * np.abs(lat)[None]
    asf, am, br = np.array([0.060, 0.062, 0.066]), np.array([0.62, 0.40, 0.045]), np.array([0.60, 0.60, 0.57])
    vv, vc, qq = [], [], []
    base = 0
    for j in range(len(lat) - 1):
        borda = j in (1, 9)
        eixo = j == 5
        a = np.stack([np.concatenate([V[:, j], Z[:, j : j + 1]], 1), np.concatenate([V[:, j + 1], Z[:, j + 1 : j + 2]], 1)], 1).reshape(-1, 3)
        q = np.arange(n - 1)[:, None] * 2 + np.array([[0, 1, 3, 2]])
        cc = np.broadcast_to(asf, (len(a), 3)).copy()
        if borda:
            cc[:] = br
        if eixo:
            trac = ((s * L[-1]) % 6.0 < 3.4)
            cc[np.repeat(trac, 2)] = am
        vv.append(a), vc.append(cc), qq.append(q + base)
        base += len(a)
    md = dict(v=np.concatenate(vv).astype(np.float32), c=np.concatenate(vc), q=np.concatenate(qq), t=np.zeros((0, 3), np.int32), mt=np.zeros(0, np.int32), mq=np.zeros(sum(len(z) for z in qq), np.int32))
    E.objeto("pista", E.malha("pista", md, ["asfalto"], suave=False))
    return C, nor


def estrada(det=1.0):
    """Estrada do pedal: asfalto que desce em curvas até o lago, no meio dos campos."""
    g = np.random.default_rng(41)
    cel = 0.12
    x, y = np.arange(-62, 62, cel), np.arange(-3, 120, cel)
    X, Y = np.meshgrid(x, y)
    lag = ((X + 25) / 23) ** 2 + ((Y - 66) / 25) ** 2 - 0.30 * R.fbm(X / 12, Y / 12, 14, 4)
    m = R.margem(lag > 1, cel)
    tr = R.curva([(0.9, -6), (0.9, 2), (1.2, 9), (1.5, 17), (1.0, 26), (1.2, 35), (3.4, 45), (8.0, 55), (13.5, 64), (18, 73), (20, 84), (16, 96), (7, 106), (-8, 113)], 320)
    desce = 7.4 * (1 - R.suave(3, 50, Y))
    H = np.where(m > 0, 0.30 * (1 - np.exp(-np.maximum(m, 0) / 0.6)) + 0.030 * np.minimum(np.maximum(m, 0), 60), 0.42 * m) + desce * np.clip(m / 8, 0, 1)
    H = H + (0.30 * R.fbm(X / 9, Y / 9, 21, 4) + 0.03 * R.fbm(X / 0.8, Y / 0.8, 22, 4)) * np.clip(m / 2, 0, 1)
    # Aterro: a pista corta o morro na horizontal.
    dt, u = R.perto_da_curva(X, Y, tr)
    ht = R.Campo(x, y, R.gaussian_filter(H, 14))
    L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(tr, axis=0), axis=1))])
    hu = np.interp(u, L / L[-1], ht(np.clip(tr[:, 0], x[0], x[-1]), np.clip(tr[:, 1], 0, y[-1])))
    k = 1 - R.suave(2.9, 7.0, dt)
    H = H * (1 - k) + (hu + 0.05) * k
    c = Terreno(x, y, H, m, tr, [(0, 2.7), (60, 2.7), (120, 2.7)], seed=9, terra=(0.215, 0.135, 0.080), funda=0.0)
    alt, mar = c.alt, c.mar
    C, nor = _pista(tr, L, ht, x, y)
    _agua_plano(mar, y=(3, 118))
    f = _flora(det)
    c.gramado(g, f, det, perto=(0.7, 20), longe=(12, 115), x=60, alto=0.8, livre=0, flores=(("branca", 0.30), ("amarela", 0.24), ("lilas", 0.32)))
    w = _bosque(det)
    for (a, b, cor, v, e) in ((-8.6, 14.6, "amarelo", 0, 1.0), (9.6, 15.5, "grande", 0, 0.92), (15.5, 21, "grande", 2, 1.0), (-13.5, 22, "rosa", 0, 1.0), (13, 33, "grande", 1, 1.0), (19, 44, "rosa", 1, 1.05), (24, 52, "grande", 0, 1.05), (-6.6, 34, "roxo", 0, 1.0),
                              (30, 66, "grande", 2, 1.1), (4.5, 82, "amarelo", 1, 1.1), (30, 88, "grande", 1, 1.1), (-3, 102, "grande", 0, 1.1), (-15, 108, "rosa", 0, 1.1), (36, 78, "palma", 0, 1.0), (39, 84, "palma", 1, 1.0)):
        c.um(w[cor][v], a, b, e, a)
    mm = P.Malha()
    for d in (4.0, -4.2):
        q = np.arange(10, 470, 17)
        pts = [(C[i, 0] + nor[i, 0] * d, C[i, 1] + nor[i, 1] * d) for i in q]
        pts = [p for p in pts if p[1] > 2.4 and abs(p[0]) < 60 and p[1] < 100]
        _cerca(mm, pts, alt, g)
    for (a, b, gi, ps) in ((-9.5, 45.5, 0.4, False), (-12.5, 43.6, 2.6, True), (-15.0, 44.4, 0.2, False)):
        garca(mm, (a, b, -0.1), gi, 1.1, pesca=ps)
    E.objeto("bichos", E.malha("bichos", mm.pronta(), suave=True))
    _pastos(g, 116, det)
    # Arvoredo baixo na divisa, onde o terreno encontra o pasto.
    q = 260
    a, b = (g.random(q) * 2 - 1) * 74, 113 + 7 * g.random(q)
    k = (np.abs(a - np.interp(b, tr[:, 1], tr[:, 0])) > 6) & (R.fbm(a / 11, a * 0 + 3.3, 91, 3) > -0.12)
    E.espalha("divisa", [E.malha(f"divisa{i}", P.arbusto(20 + i, 2.4, 2.0, ("mata", "claro", "escuro")[i], comp=0.17, n=1500)) for i in range(3)], np.stack([a[k], b[k], np.full(k.sum(), 0.6)], 1), 1.0, 92)
    x, y, H, cc = R.morros(-3200, 3200, 1500, 4200, 260, 27, nx=1700, ny=300, copa=17, ipes=0.0)
    E.objeto("morro", E.malha("morro", E.grade(x, y, H, cc), ["chao"], suave=True))
    _serras(seed=7)
    olho = alt(0.0, 0.0) + 1.75
    E.nevoa((0, 0, olho), 60, 9000)
    E.camera((0.0, 0.0, olho))
    return E.luzes()


# ---------------------------------------------------------------------------
# O caminho do Início, visto de lado: três faixas que andam em ritmos diferentes.
# 1 unidade do app = 1/60 m na trilha e 1/20 m no campo.
# ---------------------------------------------------------------------------

QUARESMA = [(0.23, 0.075, 0.30), (0.30, 0.11, 0.38), (0.40, 0.20, 0.46)]
TRILHA_U, TRILHA_PX, PEDACO = 60.0, 3.6, 500  # unidades por metro, pontos por unidade, largura de cada pedaço
# De lado, o sol raso corre ao longo da trilha e o sol alto vem de trás da câmera.
LADO = dict(solD=(74, 16), solA=(128, 52), solE=(-74, 14), lua=(62, 38))
FOLGA = 24  # pontos a mais de cada lado, para emendar sem costura


def _plano(anc, orto, larg, acima, abaixo, desce):
    """Câmera sem perspectiva, com [anc] na linha [acima]."""
    t = math.radians(desce)
    d = 60.0
    return E.camera((anc[0], anc[1] - d * math.cos(t), anc[2] + d * math.sin(t)), larg=larg, acima=acima, abaixo=abaixo, orto=orto, desce=desce)


def _placa(m, pos, linhas, larg=1.12):
    """Placa de madeira na entrada da trilha: uma tábua para cada linha."""
    import bpy

    g = np.random.default_rng(6)
    x, y, z = pos
    for s in (-1, 1):
        P.tubo(m, [(x + s * larg * 0.36, y, z - 0.2), (x + s * larg * 0.36 + 0.01, y, z + 1.42)], [0.050, 0.045], 9, np.array([0.17, 0.12, 0.085]), mat=P.MADEIRA)
    fonte = bpy.data.fonts.load(__file__.rsplit("/tool/", 1)[0] + "/assets/fonts/ArchivoWide-Bold.ttf")
    mt = E._material("tinta", lambda k: E._principled(k, (0.86, 0.84, 0.76), 0.6, 0.2))
    for i, t in enumerate(linhas):
        h = z + 1.235 - i * 0.232
        giro = (0.012, -0.008)[i % 2]
        _caixa(m, (x, y - 0.058, h), (larg * (1.0 - 0.06 * (i % 2)), 0.036, 0.215), 0.0, g=g, cor=(0.215, 0.135, 0.080))
        c = bpy.data.curves.new(f"letreiro{i}", "FONT")
        c.font, c.body, c.size, c.align_x, c.align_y, c.extrude = fonte, t, 0.178, "CENTER", "CENTER", 0.003
        c.materials.append(mt)
        E.objeto(f"letreiro{i}", c, (x, y - 0.082, h - 0.004), (math.pi / 2, giro, 0))


NA_FRENTE = ("beira", "pende", "taboa", "regia", "pedrab")


def trilha(det=1.0, parte=0, frente=False):
    """A trilha à beira d'água, em pedaços de 500 unidades. [frente]: só as
    plantas da margem, que passam na frente de quem corre."""
    g = np.random.default_rng(51)
    u = 1 / TRILHA_U
    x0, x1 = (parte * PEDACO - 60) * u - 2.2, ((parte + 1) * PEDACO + 60) * u + 2.2
    vis = lambda a, m=0.0: (np.asarray(a) > x0 - m) & (np.asarray(a) < x1 + m)
    LONGE = 11.0  # com o sol raso, a sombra de uma árvore atravessa vários metros
    cel = 0.03
    x, y = np.arange(x0 - 12.5, x1 + 12.5, cel), np.arange(-4.6, 3.6, cel)
    X, Y = np.meshgrid(x, y)
    # Margem recortada; o riacho corta a trilha embaixo da pontinha.
    borda = -3.38 + 0.20 * R.fbm(X / 1.7, Y * 0 + 0.3, 4, 4) + 0.07 * R.fbm(X / 0.35, Y / 0.35, 5, 3)
    rio = np.abs(X - (21.0 + 0.12 * np.sin(Y * 1.1) + 1.5 * R.suave(0.2, 3.4, Y))) / (0.60 - 0.36 * R.suave(-0.4, 2.2, Y) + 0.08 * R.fbm(X / 0.8, Y / 0.8, 6, 3))
    m = Y - borda
    H = np.where(m > 0, 0.125 * (1 - np.exp(-np.maximum(m, 0) / 0.10)), 0.9 * m)
    H = H + 0.055 * R.fbm(X / 1.3, Y / 1.3, 21, 4) + 0.018 * R.fbm(X / 0.3, Y / 0.3, 22, 4)
    H = H + 0.16 * R.suave(0.1, 2.6, Y) * (1 + 0.6 * R.fbm(X / 2.3, Y / 2.3, 23, 3))
    H = np.where(rio < 1.7, H - 0.42 * (1 - R.suave(0.55, 1.7, rio)), H)
    d = np.abs(Y + 1.62 + 0.10 * R.fbm(X / 3.1, Y * 0, 8, 3))
    meia = 1.12
    base = np.array([0.050, 0.074, 0.023]) * (1 + 0.35 * R.fbm(X / 0.9, Y / 0.9, 31, 5))[..., None]
    cor, _ = _trilha_cor(d, meia, X, Y, base, 3)
    lodo = np.exp(-np.maximum(m, 0) / 0.09)[..., None]
    cor = cor * (1 - lodo) + np.array([0.060, 0.044, 0.028]) * lodo
    leito = (1 - R.suave(0.7, 1.5, rio))[..., None]
    cor = cor * (1 - leito) + np.array([0.085, 0.070, 0.050]) * leito
    molhado = np.maximum(np.exp(-np.maximum(m, 0) / 0.07), leito[..., 0] * 0.8)
    H = H - 0.030 * (1 - R.suave(0.75, 1.05, d / meia)) * (rio > 1.6)
    # Só até onde o gramado esconde a emenda com o campo.
    if not frente:
        E.objeto("chao", E.malha("chao", E.grade(x, y, H, cor), ["chao"], suave=True, extra=dict(molhado=("FLOAT", molhado))))
    alt, dtr, mar, crr = R.Campo(x, y, H), R.Campo(x, y, d / meia), R.Campo(x, y, m), R.Campo(x, y, rio)
    no = lambda a, b, dz=0.0: np.stack([a, b, alt(a, b) + dz], 1)
    f = _flora(det)
    miudo = [E.malha(f"miudo{i}", P.capim(60 + i, raio=0.10, alto=(0.075, 0.10, 0.13)[i], n=int(70 * det), larg=0.0045, seco=0.10)) for i in range(3)]

    def semeia(n, y0, y1):
        a, b = x0 - 0.3 + (x1 - x0 + 0.6) * g.random(n), y0 + (y1 - y0) * g.random(n)
        return a, b

    # Mesmo sorteio por metro em qualquer pedaço: a semente muda com a posição.
    def por_metro(n, y0, y1, sd):
        A, B = [], []
        for q in range(int(math.floor(x0)) - 1, int(math.ceil(x1)) + 1):
            h = np.random.default_rng(1000 * sd + q + 500)
            A.append(q + h.random(n)), B.append(y0 + (y1 - y0) * h.random(n))
        return np.concatenate(A), np.concatenate(B)

    def sorte(a, sd):
        return R.fbm(a * 91.7 + sd, a * 0 + sd * 3.1, sd, 1) * 0.5 + 0.5

    def poe(nome, plantas, a, b, tam, sd, dz=0.0, tomba=0.1, z=None, verga=0.0, longe=0.0):
        """Giro e tamanho saem da posição, para os pedaços emendarem."""
        if frente and nome not in NA_FRENTE:
            return
        k = vis(a, longe)
        a, b = a[k], b[k]
        if len(a) == 0:
            return
        h = np.modf(np.abs(np.sin(a * 127.1 + b * 311.7 + sd) * 43758.5453))[0]
        h2 = np.modf(h * 917.3)[0]
        tam = np.broadcast_to(tam, len(k))[k] if np.ndim(tam) else np.full(len(a), tam)
        for i, me in enumerate(plantas):
            q = (h2 * len(plantas)).astype(int) == i
            if q.any():
                gi = np.zeros((q.sum(), 3))
                gi[:, 2] = h[q] * 6.283
                gi[:, 0], gi[:, 1] = verga + (np.modf(h[q] * 57.3)[0] - 0.5) * 2 * tomba, (np.modf(h[q] * 91.1)[0] - 0.5) * 2 * tomba
                if verga:
                    gi[:, 2] = (h[q] - 0.5) * 1.2
                chao = no(a[q], b[q], dz) if z is None else np.stack([a[q], b[q], np.full(q.sum(), z)], 1)
                E.espalha(f"{nome}{i}", [me], chao, tam[q] * (0.8 + 0.4 * np.modf(h[q] * 33.3)[0]) / 1.0, sd, giro=gi, fixo=True)

    a, b = por_metro(330, -3.45, 3.2, 1)
    k = (mar(a, b) > 0.02) & (dtr(a, b) > 0.95 + 0.25 * sorte(a + b, 2)) & (crr(a, b) > 1.35)
    poe("miudo", miudo, a[k], b[k], 1.0, 1, -0.008, 0.15)
    a, b = por_metro(95, 0.15, 3.3, 2)
    k = (dtr(a, b) > 1.35) & (crr(a, b) > 1.5)
    poe("capim", f["capim"], a[k], b[k], 0.95, 2, -0.01, 0.12)
    a, b = por_metro(26, 0.7, 3.3, 3)
    n = R.fbm(a / 1.4, b / 1.4, 41, 3)
    k = (n > 0.02) & (crr(a, b) > 1.9)
    poe("relva", f["relva"], a[k], b[k], 0.95, 3, -0.02, 0.12)
    a, b = por_metro(16, 1.2, 3.3, 4)
    k = (R.fbm(a / 1.9, b / 1.9, 43, 3) > 0.06) & (crr(a, b) > 2.2)
    poe("alto", f["alto"], a[k], b[k], 0.50, 4, -0.02, 0.06)
    # Capim da margem debruçado na água.
    a, b = por_metro(52, -3.62, -2.95, 5)
    k = (np.abs(mar(a, b) - 0.06) < 0.09) & (crr(a, b) > 1.5)
    poe("beira", miudo + f["capim"][:2], a[k], b[k], 1.15, 5, -0.012, 0.34)
    # Tufos que pendem do barranco para a água.
    a, b = por_metro(44, -3.75, -3.0, 19)
    k = (np.abs(mar(a, b) + 0.02) < 0.055) & (crr(a, b) > 1.4) & (R.fbm(a / 0.9, a * 0 + 5.5, 65, 3) > -0.22)
    poe("pende", f["capim"][1:3] + miudo[1:], a[k], b[k], 1.30, 19, 0.02, 0.18, verga=0.85)
    for i, (nome, lim, y0, y1) in enumerate((("branca", 0.20, 0.0, 2.6), ("amarela", 0.22, 0.0, 2.6), ("lilas", 0.22, 0.2, 2.8), ("rosa", 0.30, 0.0, 2.4), ("branca", 0.34, -3.3, -2.8))):
        a, b = por_metro(30, y0, y1, 6 + i)
        k = (R.fbm(a / 1.1 + 9 * i, b / 1.1, 51 + i, 3) > lim) & (dtr(a, b) > 1.12) & (crr(a, b) > 1.6) & (mar(a, b) > 0.05)
        poe(f"flor{i}", f[nome], a[k], b[k], 0.92, 6 + i, 0.0, 0.1)
    a, b = por_metro(62, -2.8, -0.45, 12)
    k = (dtr(a, b) < 1.0) & (crr(a, b) > 1.7)
    poe("seixo", f["seixo"], a[k], b[k], 0.14 + 0.36 * sorte(a[k] * 3, 5) ** 3, 12, -0.003)
    a, b = por_metro(16, -2.9, 0.2, 13)
    k = crr(a, b) > 1.7
    poe("folhaseca", f["petala"][2:], a[k], b[k], 0.80, 13, 0.004, 0.25)
    # Taboas: moitas na água, deixando livre onde ficam os números.
    a, b = por_metro(46, -3.75, -3.30, 14)
    k = (R.fbm(a / 1.5, a * 0 + 4.4, 61, 3) > 0.17) & (mar(a, b) < 0.02) & (mar(a, b) > -0.30) & (np.abs(a - 21) > 1.0)
    poe("taboa", f["taboa"], a[k], b[k], 0.46, 14, 0.0, 0.05)
    # Pedras na linha d'água, em grupos, e no gramado.
    a, b = por_metro(7, -3.66, -3.22, 15)
    k = R.fbm(a / 1.15, a * 0 + 2.2, 63, 3) > 0.16
    poe("pedrab", f["pedra"], a[k], b[k], 0.12 + 0.46 * sorte(a[k] * 5, 7) ** 2.4, 15, -0.05)
    a, b = por_metro(1, 0.4, 2.4, 16)
    k = (sorte(a, 9) > 0.52) & (crr(a, b) > 2.2)
    poe("pedra", f["pedra"], a[k], b[k], 0.35 + 0.75 * sorte(a[k], 11), 16, -0.05)
    p = np.array([(20.05, -2.6, 0.5), (20.2, -0.1, 0.6), (21.9, -2.9, 0.6), (21.8, 0.3, 0.7), (20.75, -3.1, 0.34), (21.3, 0.9, 0.5), (20.6, 1.5, 0.6), (21.15, -3.55, 0.40)])
    poe("riacho", f["pedra"], p[:, 0], p[:, 1], p[:, 2] * 0.8, 17, -0.02)

    # Moitas floridas, samambaias e hortênsias ao longo do gramado.
    mo = _moitas()
    ho = [E.malha(f"hortensia{i}", _hortensia(i, c2)) for i, c2 in enumerate((AZUL, [(0.36, 0.22, 0.62), (0.50, 0.34, 0.70)]))]
    sa = [E.malha(f"samambaia{i}", P.samambaia(i, verde=("claro", "mata", "claro")[i])) for i in range(3)]
    p = np.array([(0.35, 1.9, 1.0), (1.1, 2.5, 1.2), (3.6, 1.6, 0.9), (4.4, 2.2, 1.1), (5.6, 1.9, 0.9), (8.6, 2.3, 1.0), (11.3, 2.5, 1.1), (14.7, 2.4, 1.0), (20.1, 2.5, 1.0), (19.6, 1.9, 0.9), (22.7, 2.1, 1.0), (24.0, 2.6, 1.1), (27.4, 2.4, 1.0), (29.2, 2.6, 1.1), (33.4, 2.3, 0.9), (38.6, 2.2, 1.1), (39.6, 1.8, 0.9)])
    poe("moita", mo, p[:, 0], p[:, 1], p[:, 2], 21, -0.05, longe=LONGE)
    p = np.array([(4.0, 0.95, 0.72), (4.75, 1.25, 0.88), (5.45, 0.90, 0.70), (6.2, 1.5, 0.9), (9.3, 1.2, 0.8), (32.6, 1.1, 0.85), (33.3, 0.85, 0.72), (36.0, 1.3, 0.95), (36.8, 0.95, 0.75), (23.3, 1.1, 0.78), (28.0, 1.2, 0.8)])
    poe("hortensia", ho, p[:, 0], p[:, 1], p[:, 2], 22, -0.05, longe=LONGE)
    p = np.array([(0.15, 0.55, 0.9), (0.75, 0.95, 1.1), (1.35, 0.60, 0.8), (6.75, 0.6, 0.9), (7.95, 0.85, 1.1), (8.5, 0.5, 0.8), (19.7, 0.6, 1.0), (20.0, 1.1, 1.1), (22.2, 0.7, 1.0), (22.5, 1.25, 1.1), (34.9, 0.6, 0.9), (39.0, 0.7, 1.0), (7.3, 1.5, 1.2), (14.55, 0.8, 0.8)])
    poe("samambaia", sa, p[:, 0], p[:, 1], p[:, 2], 23, -0.02, longe=LONGE)

    def um(nome, faz, px, py, esc=1.0, giro=0.0, raio=LONGE):
        if x0 - raio < px < x1 + raio and not frente:
            E.objeto(nome, E.malha(nome, faz()), (px, py, alt(px, py) - 0.05), (0, 0, giro), esc)

    # Arvoretas de copa solta, com os galhos saindo de baixo.
    def solta(sd, h):
        q = np.random.default_rng(sd)
        c = [(0.03, 0, 0.66, 0.26, 0.24, 0.22)]
        for i in range(6):
            az = i * 1.05 + q.random()
            c.append((0.30 * np.cos(az), 0.24 * np.sin(az), 0.44 + 0.34 * q.random(), 0.15 + 0.09 * q.random(), 0.15 + 0.07 * q.random(), 0.09 + 0.08 * q.random()))
        return dict(copa=c, tronco=h * 0.20, comp=0.064, galho=0.0052, pontos=2900)

    um("ipe1", lambda: P.ipe(140, P.AMARELO, alto=2.55, **solta(140, 2.55)), 10.35, 1.55, 1.0, 0.4)
    um("ipe2", lambda: P.ipe(151, P.ROSA, alto=2.45, **solta(151, 2.45)), 13.95, 1.75, 1.0, 1.4)
    um("ipe3", lambda: P.ipe(142, P.AMARELO, alto=2.50, **solta(142, 2.50)), 23.6, 1.6, 1.0, 2.4)
    um("quaresma", lambda: P.ipe(161, QUARESMA, alto=2.25, cobre=0.34, folha="mata", **{**solta(161, 2.25), "por_no": 7}), 6.95, 2.1, 1.0, 0.9)
    um("manaca", lambda: P.arvore(171, alto=2.35, tronco=0.6, folha="mata", comp=0.070, pontos=2600, D=0.066, galho=0.0060, por_no=9), 19.05, 2.1, 1.0, 0.3)
    um("ipe4", lambda: P.ipe(153, P.ROSA, alto=2.50, **solta(153, 2.50)), 34.4, 1.7, 1.0, 3.3)
    # Baixas o bastante para não chegar à saudação do Início.
    for i, (px, py, h, e) in enumerate(((25.4, 1.7, 1.28, 0.92), (26.6, 2.2, 1.30, 0.86), (28.7, 1.9, 1.22, 0.90), (37.6, 1.9, 1.28, 0.90))):
        um(f"palma{i}", lambda: P.palmeira(20 + i, alto=h, folhas_n=15, comp=1.12, grossa=0.085, anel=True, palmito=0.34), px, py, e, i * 1.3)

    # Pétalas embaixo dos ipês, inclusive na trilha.
    for cor, fl, xs in (("am", P.AMARELO, (10.35, 23.6)), ("ro", P.ROSA, (13.95, 34.4))):
        a, b = por_metro(170, -2.9, 2.9, 24 + (cor == "ro"))
        pr = np.zeros(len(a))
        for q in xs:
            pr = np.maximum(pr, np.exp(-(((a - q) / 1.25) ** 2 + ((b - 0.6) / 1.9) ** 2)))
        k = sorte(a * 1.7 + b, 25) < pr * 0.75
        poe("chaope" + cor, [E.malha(f"chaope {cor}{i}", P.caida(35 + i, fl, 7)) for i in range(2)], a[k], b[k], 0.62, 26, 0.012, 0.3)

    mm = P.Malha()
    if vis(2.35, LONGE) and not frente:
        _placa(mm, (2.35, 0.62, alt(2.35, 0.62)), ("Trilha", "do Guará"))
    for px, gi in ((12.75, 0.02), (35.4, -0.03)):
        if vis(px, LONGE):
            banco(mm, (px, 0.72, alt(px, 0.72)), gi, 1.45)
    # Tronco caído com cogumelos.
    if vis(7.6, LONGE):
        P.tubo(mm, [(6.7, 1.02, 0.20), (7.4, 1.10, 0.22), (8.35, 1.28, 0.24)], [0.155, 0.165, 0.140], 16, np.array([0.150, 0.110, 0.080]), mat=P.CASCA, ruga=0.12, seed=3)
        for i in range(7):
            a = 6.95 + 0.18 * i
            z = 0.36 + 0.02 * math.sin(i * 2)
            P.tubo(mm, [(a, 1.02, z), (a, 1.00, z + 0.045), (a, 1.0, z + 0.055), (a, 1.0, z + 0.075)], [0.008, 0.008, 0.042 - 0.004 * (i % 3), 0.004], 10, np.array([0.62, 0.30, 0.13]), mat=P.FLOR)
    # Pontinha de tábuas sobre o riacho, com guarda-corpo só atrás.
    if vis(21, LONGE):
        h = np.random.default_rng(9)
        z = 0.155
        for i in range(17):
            a = 19.86 + i * 0.142
            _caixa(mm, (a, -1.62, z + 0.05 * math.sin(math.pi * i / 16) + h.normal() * 0.003), (0.128, 2.02 + h.normal() * 0.03, 0.042), h.normal() * 0.01, g=h, cor=(0.250, 0.180, 0.120))
        for s in (-2.45, -0.80):
            _caixa(mm, (21.0, s, z - 0.06), (2.35, 0.09, 0.12), g=h, cor=(0.16, 0.115, 0.08))
        for a in (19.95, 21.0, 22.05):
            P.tubo(mm, [(a, -0.56, -0.2), (a, -0.56, 0.98)], [0.044, 0.040], 9, np.array([0.18, 0.125, 0.085]), mat=P.MADEIRA)
        for q in (0.55, 0.92):
            P.tubo(mm, [(19.85, -0.57, q + 0.01), (21.0, -0.57, q + 0.04), (22.15, -0.57, q + 0.01)], [0.030, 0.029, 0.030], 8, np.array([0.21, 0.150, 0.10]), mat=P.MADEIRA)
    for px, py, gi, t, ps in ((15.55, 0.72, 0.10, 0.92, True), (17.55, 0.95, 3.02, 0.90, False), (16.62, 0.28, 0.05, 0.46, False), (18.30, 0.35, 2.9, 0.44, False)):
        if vis(px, LONGE):
            capivara(mm, (px, py, alt(px, py)), gi, t, ps)
    if mm.n and not frente:
        E.objeto("feitos", E.malha("feitos", mm.pronta(), suave=False))
    gg = P.Malha()
    for px, py, gi, ps in ((18.55, -3.62, 2.9, True), (9.0, -3.60, 0.2, False), (28.35, -3.62, 0.3, False)):
        if x0 - 2 < px < x1 + 2:
            garca(gg, (px, py, -0.16), gi, 0.62, ps)
    if gg.n:
        E.objeto("garcas", E.malha("garcas", gg.pronta(), suave=True))
    # Vitórias-régias perto da margem.
    vr = [E.malha(f"regia{i}", P.vitoria_regia(i, (0.24, 0.17, 0.20, 0.28)[i], flor=i in (0, 3))) for i in range(4)]
    a, b = por_metro(3, -4.35, -3.78, 31)
    k = (R.fbm(a / 1.7, a * 0 + 8.8, 71, 3) > 0.05) & (np.abs(a - 21) > 0.9)
    poe("regia", vr, a[k], b[k], 0.72, 31, tomba=0.0, z=-0.13)
    # Água do riacho.
    if x0 - 2 < 21 < x1 + 2 and not frente:
        gx, gy = np.linspace(20.1, 21.9, 12), np.linspace(-3.42, 3.3, 30)
        me = E.malha("riacho", E.grade(gx, gy, np.full((30, 12), -0.115), (0, 0, 0)), ["agua"], extra=dict(fundo=("FLOAT_COLOR", np.full((360, 3), [0.030, 0.040, 0.030]))))
        E.objeto("agua riacho", me)
    # O lago da frente é pintado pelo app (com o reflexo vivo): aqui ele recorta.
    me = E.bpy.data.meshes.new("corte")
    me.from_pydata([(x0 - 2, -9, -0.13), (x1 + 2, -9, -0.13), (x1 + 2, -2.6, -0.13), (x0 - 2, -2.6, -0.13)], [], [(0, 1, 2, 3)])
    me.materials.append(E.vazado())
    E.objeto("corte", me)
    E.nevoa((0, -60, 0), 1e6, 9000)
    lar = PEDACO * TRILHA_PX + 2 * FOLGA
    _plano(((parte + 0.5) * PEDACO * u, 0.0, 0.0), lar / TRILHA_PX * u, int(lar), int((20 if frente else 200) * TRILHA_PX), int(76 * TRILHA_PX), 11.0)
    return E.luzes(**LADO)


CAMPO_U, CAMPO_PX, CAMPO_L = 20.0, 3.0, 1360


def campo(det=1.0):
    """O campo atrás da trilha: gramado, bosque, ipês, palmeiras e um braço do lago."""
    g = np.random.default_rng(61)
    u = 1 / CAMPO_U
    L = CAMPO_L * u
    cel = 0.09
    x, y = np.arange(-3, L + 3, cel), np.arange(-3, 27, cel)
    X, Y = np.meshgrid(x, y)
    lag = ((X - 27.5) / 10.5) ** 2 + ((Y - 11.5) / 6.4) ** 2 - 0.32 * R.fbm(X / 4, Y / 4, 14, 4)
    m = R.margem(lag > 1, cel)
    H = np.where(m > 0, 0.16 * (1 - np.exp(-np.maximum(m, 0) / 0.4)) + 0.016 * np.minimum(np.maximum(m, 0), 12), 0.42 * m)
    H = H + (0.22 * R.fbm(X / 5, Y / 5, 21, 4) + 0.55 * R.suave(8, 26, Y) * (0.8 + R.fbm(X / 11, Y / 11, 22, 3))) * np.clip(m / 2, 0, 1)
    H = np.maximum(H, -0.5)
    cor = np.array([0.082, 0.118, 0.030]) * (1 + 0.32 * R.fbm(X / 2.4, Y / 2.4, 31, 5))[..., None]
    praia = np.exp(-np.maximum(m, 0) / 0.30)[..., None]
    cor = cor * (1 - praia) + np.array([0.105, 0.078, 0.048]) * praia
    E.objeto("chao", E.malha("chao", E.grade(x, y, H, cor), ["chao"], suave=True, extra=dict(molhado=("FLOAT", np.exp(-np.maximum(m, 0) / 0.2)))))
    alt, mar = R.Campo(x, y, H), R.Campo(x, y, m)
    gx, gy = np.linspace(12, 43, 160), np.linspace(2, 21, 90)
    GX, GY = np.meshgrid(gx, gy)
    k = np.exp(-np.clip(-mar(GX, GY), 0, 50) / 0.8)[..., None]
    fundo = np.array([0.0060, 0.024, 0.026]) * (1 - k) + np.array([0.055, 0.058, 0.030]) * k
    E.objeto("agua", E.malha("agua", E.grade(gx, gy, np.zeros((90, 160)), (0, 0, 0)), ["agua"], extra=dict(fundo=("FLOAT_COLOR", fundo.reshape(-1, 3)))))
    no = lambda a, b, dz=0.0: np.stack([a, b, alt(a, b) + dz], 1)
    f = _flora(det)
    n = int(62000 * det)
    a, b = x[0] + (x[-1] - x[0]) * g.random(n), -2.8 + 28 * g.random(n)
    k = mar(a, b) > 0.15
    E.espalha("relva", f["relva"], no(a[k], b[k], -0.02), 0.80, 2, tomba=0.12)
    for i, nome in enumerate(("branca", "amarela", "lilas", "rosa")):
        a, b = x[0] + (x[-1] - x[0]) * g.random(5200), -2.5 + 20 * g.random(5200)
        k = (mar(a, b) > 0.4) & (R.fbm(a / 2.2 + 9 * i, b / 2.2, 51 + i, 3) > 0.26)
        E.espalha(nome, f[nome], no(a[k], b[k]), 1.5, 4 + i, tomba=0.1)
    a, b = 14 + 27 * g.random(9000), 3 + 17 * g.random(9000)
    k = (np.abs(mar(a, b) + 0.10) < 0.30) & (R.fbm(a / 2.2, b / 2.2, 61, 3) > 0.12)
    E.espalha("taboa", f["taboa"], np.stack([a, b, np.maximum(alt(a, b), -0.1)], 1)[k], 0.62, 9, tomba=0.05)
    w = _bosque(det)
    ar = [E.malha(f"araucaria{i}", P.araucaria(i, alto=(12, 14)[i])) for i in range(2)]
    # Mais longe, menor: a faixa não tem perspectiva própria.
    esc = lambda b: 1.0 - 0.45 * np.clip(b / 25, 0, 1)

    def um(me, a, b, t, giro):
        E.objeto("arvore", me, (a, b, alt(a, b) - 0.08), (0, 0, giro), t * float(esc(b)))

    pl = [  # x, y, espécie, qual, tamanho
        (0.6, 7, "grande", 0, 0.66), (4.4, 10, "grande", 2, 0.70), (8.2, 6.0, "grande", 1, 0.62), (11.6, 14, "amarelo", 0, 0.92), (14.6, 19, "grande", 0, 0.74), (17.4, 21, "rosa", 0, 0.95),
        (21.5, 21.5, "grande", 2, 0.78), (26, 22.5, "grande", 1, 0.76), (30, 22, "amarelo", 1, 0.95), (34, 22.5, "grande", 0, 0.80), (38, 20.5, "rosa", 1, 0.95), (41.0, 9.5, "amarelo", 0, 0.88), (43.6, 15, "grande", 2, 0.72), (46.4, 8.0, "rosa", 0, 0.88),
        (50.6, 16, "grande", 1, 0.74), (64.4, 14, "grande", 0, 0.70), (67.5, 8, "grande", 1, 0.64),
    ]
    for i, (a, b, c, v, t) in enumerate(pl):
        um(w[c][v], a, b, t, i * 1.7)
    for i, (a, b, t) in enumerate(((47.8, 14, 0.58), (52.8, 9, 0.49), (54.4, 13, 0.55), (56.2, 7.5, 0.47), (57.6, 12, 0.56))):
        um(w["palma"][i % 2], a, b, t, i * 2.1)
    for i, (a, b, t) in enumerate(((59.8, 16, 0.56), (62.0, 10, 0.50), (65.8, 18, 0.57))):
        um(ar[i % 2], a, b, t, i * 2.1)
    # Capões baixos no fim do gramado; entre eles aparece a serra.
    q = 420
    a, b = x[0] + (x[-1] - x[0]) * g.random(q), 21.0 + 5 * g.random(q)
    k = R.fbm(a / 7.5, a * 0 + 1.3, 79, 3) > 0.10
    lg = _longe(det)
    E.espalha("fundo", lg["mata"], no(a[k], b[k], -0.2), 0.19, 71)
    a, b = x[0] + (x[-1] - x[0]) * g.random(120), 2 + 21 * g.random(120)
    k = (mar(a, b) > 0.8) & (R.fbm(a / 6, b / 6, 78, 3) > 0.02)
    E.espalha("moita", _moitas(), no(a[k], b[k], -0.05), 0.95 * esc(b[k]), 12)
    p = np.array([(18.2, 6.4, 1.0), (21.0, 5.0, 1.3), (36.5, 6.4, 1.1), (39.2, 8.5, 1.4), (60.5, 6, 1.6), (63.2, 5.2, 1.2)])
    E.espalha("pedra", f["pedra"], no(p[:, 0], p[:, 1], -0.08), p[:, 2], 10)
    mm = P.Malha()
    for (a, b, gi, ps, t) in ((22.6, 4.9, 0.3, True, 1.0), (24.0, 4.4, 2.9, False, 0.95), (21.6, 4.6, 0.2, False, 0.5)):
        capivara(mm, (a, b, alt(a, b)), gi, t, ps)
    for (a, b, gi, ps) in ((28.5, 6.2, 0.4, False), (31.8, 6.8, 2.6, True), (33.0, 6.4, 0.2, False), (19.5, 9.0, 0.5, False)):
        garca(mm, (a, b, -0.1), gi, 1.15, ps)
    E.objeto("bichos", E.malha("bichos", mm.pronta(), suave=True))
    E.nevoa((L / 2, -60, 0), 60, 420)
    _plano((L / 2, 0.0, 0.0), L, int(CAMPO_L * CAMPO_PX), int(168 * CAMPO_PX), int(14 * CAMPO_PX), 7.0)
    return E.luzes(**LADO)


FUNDO_L, FUNDO_PX = 600, 3.0


def fundo(det=1.0):
    """Serra e mata ao longe, do tamanho da vista da frente."""
    g = np.random.default_rng(71)
    f = _longe(det)
    n = 900
    a, b = (g.random(n) * 2 - 1) * 330, 255 + 90 * g.random(n) ** 1.4
    pos = np.stack([a, b, 0.4 + (b - 255) * 0.10], 1)
    q = g.random(n)
    E.espalha("mataL", f["mata"], pos[q > 0.10], 1.0, 1)
    E.espalha("ipeL", f["amarelo"], pos[q < 0.03], 0.95, 2)
    E.espalha("rosaL", f["rosa"], pos[(q >= 0.03) & (q < 0.05)], 0.9, 3)
    E.espalha("palmaL", f["palma"], pos[(q >= 0.05) & (q < 0.10)], 0.95, 4)
    x, y, H, c = R.morros(-1700, 1700, 280, 1500, 88, 11, nx=2200, ny=360, copa=9.5, ipes=0.003)
    E.objeto("encosta", E.malha("encosta", E.grade(x, y, H * np.clip((y - 280) / 40, 0, 1)[:, None] + 0.15, c), ["chao"], suave=True))
    x, y, H, c = R.morros(-5200, 5200, 1500, 4200, 250, 23, nx=2200, ny=300, copa=17, ipes=0.0)
    E.objeto("morro", E.malha("morro", E.grade(x, y, H, c), ["chao"], suave=True))
    x, y, H, c = R.serra(2900, 14000, 2600, 600, 10, nx=1900, ny=300, rocha=0.12, dente=0.0)
    E.objeto("serra1", E.malha("serra1", E.grade(x, y, H, c), ["serra"], suave=True))
    x, y, H, c = R.serra(5200, 26000, 5200, 2150, 7, nx=2600, ny=460, rocha=0.85, dente=1.0,
                         perfil=[(0, 0.8), (0.30, 0.86), (0.40, 0.74), (0.45, 1.02), (0.51, 0.80), (0.57, 1.14), (0.63, 0.92), (0.72, 1.0), (1, 0.80)])
    E.objeto("serra2", E.malha("serra2", E.grade(x, y, H, c), ["serra"], suave=True))
    v = np.linspace(-9000, 9000, 40), np.geomspace(200, 9000, 40)
    E.objeto("piso", E.malha("piso", E.grade(*v, np.zeros((40, 40)), (0.05, 0.08, 0.025)), ["chao"]))
    E.nevoa((0, 0, 5.0), 60, 9000)
    lar = int(FUNDO_L * FUNDO_PX)
    E.camera((0, 0, 5.0), hfov=2 * math.degrees(math.atan(FUNDO_L / 2 / 360)), larg=lar, acima=int(128 * FUNDO_PX), abaixo=int(10 * FUNDO_PX))
    return E.luzes()


def so_serra(det=1.0):
    """Prova rápida da serra sozinha, refletida na água."""
    _agua_plano(y=(3, 2900))
    _serras()
    E.nevoa((0, 0, 5.0), 60, 9000)
    E.camera((0, 0, 5.0), acima=430, abaixo=170)
    return E.luzes()


def regias(det=1.0):
    """Vitórias-régias de perto, para a água que aparece atrás do vidro translúcido:
    um grupo de quatro e duas soltas, lado a lado na mesma imagem."""
    pecas = [
        # x, y, raio, giro, flor, semente
        (0.28, 0.12, 0.235, 0.9, False, 1), (0.66, -0.20, 0.245, 5.5, 1.25, 0), (1.03, 0.21, 0.275, 2.3, False, 2), (1.58, -0.04, 0.315, 4.2, 1.35, 3),
        (2.22, 0.0, 0.265, 5.0, 1.25, 5), (2.85, 0.0, 0.25, 2.9, False, 6),
    ]
    for i, (x, y, r, giro, flor, s) in enumerate(pecas):
        E.objeto(f"regia{i}", E.malha(f"regia{i}", P.vitoria_regia(s, r, flor=flor), suave=True), (x, y, 0.004 * i), (0, 0, giro))
    E.nevoa((0, -60, 0), 1e6, 9000)
    _plano((1.6, 0.0, 0.0), 3.2, 1280, 220, 200, 23.0)
    return E.luzes(**LADO)


CENAS = dict(lago=lago, parque=parque, serra=serra, estrada=estrada, gramado=gramado, campo=campo, fundo=fundo, so_serra=so_serra, regias=regias)
for _i in range(5):
    CENAS[f"trilha{_i}"] = lambda det=1.0, i=_i: trilha(det, i)
    CENAS[f"frente{_i}"] = lambda det=1.0, i=_i: trilha(det, i, True)
