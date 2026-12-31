"""Plantas do PACE: árvores, palmeiras, capim, flores e pedras, geradas por código.

Cada função devolve uma Malha (vértices, faces, material e cor por vértice), em
metros, com o pé em (0, 0, 0) e o alto em +z. Nada aqui depende do Blender.
"""
import numpy as np
from numba import njit

CASCA, FOLHA, FLOR, PEDRA, MADEIRA, PENA, FOLHAO = 0, 1, 2, 3, 4, 5, 6


class Malha:
    """Junta pedaços de geometria: triângulos e quadriláteros."""

    def __init__(self):
        self.v, self.c, self.t, self.q, self.mt, self.mq, self.n = [], [], [], [], [], [], 0

    def junta(self, v, cor, tri=None, quad=None, mat=FOLHA):
        v = np.asarray(v, np.float32)
        cor = np.broadcast_to(np.asarray(cor, np.float32), (len(v), 3))
        self.v.append(v)
        self.c.append(cor)
        if tri is not None and len(tri):
            self.t.append(np.asarray(tri, np.int32) + self.n)
            self.mt.append(np.full(len(tri), mat, np.int32))
        if quad is not None and len(quad):
            self.q.append(np.asarray(quad, np.int32) + self.n)
            self.mq.append(np.full(len(quad), mat, np.int32))
        self.n += len(v)
        return self

    def pronta(self):
        z3, z4 = np.zeros((0, 3), np.int32), np.zeros((0, 4), np.int32)
        return dict(
            v=np.concatenate(self.v) if self.v else np.zeros((0, 3), np.float32),
            c=np.concatenate(self.c) if self.c else np.zeros((0, 3), np.float32),
            t=np.concatenate(self.t) if self.t else z3,
            q=np.concatenate(self.q) if self.q else z4,
            mt=np.concatenate(self.mt) if self.mt else np.zeros(0, np.int32),
            mq=np.concatenate(self.mq) if self.mq else np.zeros(0, np.int32),
        )


def _une(a):
    n = np.linalg.norm(a, axis=-1, keepdims=True)
    return a / np.maximum(n, 1e-9)


# --------------------------------------------------------------------------- galhos


@njit(cache=True)
def _cresce(A, tronco, D, di, dk, sobe, seed, maxn):
    """Colonização do espaço: os galhos crescem para onde há copa a preencher."""
    np.random.seed(seed)
    na = len(A)
    P = np.empty((maxn, 3), np.float64)
    pai = np.full(maxn, -1, np.int64)
    n = len(tronco)
    P[:n] = tronco
    for i in range(1, n):
        pai[i] = i - 1
    vivo = np.ones(na, np.bool_)
    perto = np.full(na, -1, np.int64)
    dist = np.full(na, 1e18)
    novo0 = 0
    acum = np.zeros((maxn, 3))
    conta = np.zeros(maxn, np.int64)
    for _ in range(600):
        for a in range(na):
            if not vivo[a]:
                continue
            for j in range(novo0, n):
                d = (P[j, 0] - A[a, 0]) ** 2 + (P[j, 1] - A[a, 1]) ** 2 + (P[j, 2] - A[a, 2]) ** 2
                if d < dist[a]:
                    dist[a] = d
                    perto[a] = j
            if dist[a] < dk * dk:
                vivo[a] = False
        acum[:n] = 0
        conta[:n] = 0
        algum = False
        for a in range(na):
            if vivo[a] and dist[a] < di * di:
                j = perto[a]
                d = np.sqrt(dist[a])
                for c in range(3):
                    acum[j, c] += (A[a, c] - P[j, c]) / d
                conta[j] += 1
                algum = True
        if not algum:
            break
        novo0 = n
        fim = n
        for j in range(fim):
            if conta[j] == 0 or n >= maxn:
                continue
            v = acum[j] / conta[j]
            v = v + (np.random.rand(3) - 0.5) * 0.42
            v[2] += sobe
            m = np.sqrt((v * v).sum())
            if m < 1e-6:
                continue
            q = P[j] + v / m * D
            # Não refaz um galho que já saiu daqui para o mesmo lado.
            rep = False
            for k in range(max(0, novo0 - 1), n):
                if pai[k] == j and ((P[k] - q) ** 2).sum() < (0.35 * D) ** 2:
                    rep = True
                    break
            if rep:
                continue
            P[n] = q
            pai[n] = j
            n += 1
        if n == novo0 or n >= maxn:
            break
    return P[:n].copy(), pai[:n].copy()


@njit(cache=True)
def _raios(pai, ponta, exp):
    n = len(pai)
    r = np.zeros(n)
    filhos = np.zeros(n, np.int64)
    for i in range(n - 1, 0, -1):
        if filhos[i] == 0:
            r[i] = ponta**exp
        r[pai[i]] += r[i]
        filhos[pai[i]] += 1
    if filhos[0] == 0:
        r[0] = ponta**exp
    return r ** (1 / exp), filhos


def _principal(pai, r):
    """Filho mais grosso de cada nó (-1 = ponta)."""
    n = len(pai)
    prin = np.full(n, -1, np.int64)
    for i in np.argsort(r[1:]) + 1:
        prin[pai[i]] = i
    return prin


def tubo(m, P, R, lados, cor, mat=CASCA, ruga=0.0, seed=0):
    """Tubo que passa por P com raios R; fecha na ponta."""
    P, R = np.asarray(P, float), np.asarray(R, float)
    k = len(P)
    if k < 2:
        return
    T = _une(np.gradient(P, axis=0))
    ref = np.array([1.0, 0, 0]) if abs(T[0, 0]) < 0.8 else np.array([0, 1.0, 0])
    N = np.zeros_like(P)
    N[0] = _une(np.cross(T[0], ref))
    for i in range(1, k):
        v = N[i - 1] - T[i] * (N[i - 1] @ T[i])
        N[i] = v / max(np.linalg.norm(v), 1e-9)
    B = np.cross(T, N)
    a = np.linspace(0, 2 * np.pi, lados, endpoint=False)
    rr = R[:, None]
    if ruga:
        g = np.random.default_rng(seed)
        rr = rr * (1 + ruga * np.sin(a[None, :] * 3 + g.random() * 6) + ruga * (g.random((k, lados)) - 0.5))
    V = P[:, None] + rr[..., None] * (np.cos(a)[None, :, None] * N[:, None] + np.sin(a)[None, :, None] * B[:, None])
    V = V.reshape(-1, 3)
    i, j = np.meshgrid(np.arange(k - 1), np.arange(lados), indexing="ij")
    j2 = (j + 1) % lados
    q = np.stack([i * lados + j, i * lados + j2, (i + 1) * lados + j2, (i + 1) * lados + j], -1).reshape(-1, 4)
    m.junta(V, cor, quad=q, mat=mat)


def _lenho(m, P, pai, r, prin, minimo, cor, seed, base=1.0):
    """Tronco e galhos, cadeia por cadeia."""
    n = len(P)
    # Suaviza os cotovelos.
    S = P.copy()
    for _ in range(2):
        ok = (pai >= 0) & (prin >= 0)
        S[ok] = 0.5 * S[ok] + 0.25 * (S[pai[ok]] + S[prin[ok]])
    inicio = [0] + [i for i in range(1, n) if prin[pai[i]] != i]
    g = np.random.default_rng(seed)
    for i in inicio:
        if r[i] < minimo:
            continue
        c = [] if i == 0 else [pai[i]]
        j = i
        while j >= 0 and r[j] >= minimo * 0.6:
            c.append(j)
            j = prin[j]
        if len(c) < 2:
            continue
        R = r[c].copy()
        if i != 0:
            R[0] = min(R[0], R[1] * 1.25)
        else:
            z = S[c][:, 2]
            R = R * (1 + 0.55 * base * np.exp(-z / 0.45))  # sapopema no pé
        lados = int(np.clip(4 + R[0] * 60, 4, 14))
        tubo(m, S[c], R, lados, cor * (0.9 + 0.2 * g.random()), ruga=0.10 if R[0] > 0.05 else 0, seed=seed + int(i))
    return S


# --------------------------------------------------------------------------- folhas


def folhas(m, base, eixo, normal, comp, larg, cor, mat=FOLHA, dobra=0.22, curva=0.25):
    """Folhas de verdade: duas metades dobradas na nervura, com a ponta caída."""
    n = len(base)
    if n == 0:
        return
    eixo = _une(eixo)
    lado = _une(np.cross(eixo, normal))
    nor = np.cross(lado, eixo)
    c, l = np.broadcast_to(comp, n)[:, None], np.broadcast_to(larg, n)[:, None]
    a = base + eixo * c * 0.38
    b = base + eixo * c * 0.74 - nor * c * curva * 0.35
    t = base + eixo * c - nor * c * curva
    ab = nor * l * dobra
    V = np.stack([base, a - lado * l * 0.5 + ab, b - lado * l * 0.36 + ab, t, b + lado * l * 0.36 + ab, a + lado * l * 0.5 + ab], 1).reshape(-1, 3)
    i = np.arange(n)[:, None] * 6
    q = np.concatenate([i + np.array([[0, 1, 2, 3]]), i + np.array([[0, 3, 4, 5]])])
    m.junta(V, np.repeat(np.broadcast_to(cor, (n, 3)), 6, 0), quad=q, mat=mat)


def folha_larga(m, base, eixo, normal, comp, larg, cor, cai=0.45, mat=FOLHAO):
    """Uma folha grande em coração, curva e com a nervura funda."""
    k, l = 9, 7
    eixo = _une(np.asarray(eixo, float))
    lado = _une(np.cross(eixo, normal))
    nor = np.cross(lado, eixo)
    u, v = np.linspace(0, 1, k), np.linspace(-1, 1, l)
    w = larg / 2 * np.interp(u, [0, 0.10, 0.28, 0.5, 0.78, 1], [0.30, 0.86, 1.0, 0.86, 0.42, 0.0])
    P = base + (u[:, None, None] * comp - 0.05 * comp * np.abs(v)[None, :, None] * (1 - u)[:, None, None]) * eixo
    P = P + (w[:, None] * v[None])[..., None] * lado
    P = P + ((0.20 * w[:, None] * np.abs(v)[None] ** 1.2) - cai * comp * u[:, None] ** 2 * 0.62)[..., None] * nor
    i, j = np.meshgrid(np.arange(k - 1), np.arange(l - 1), indexing="ij")
    q = np.stack([i * l + j, i * l + j + 1, (i + 1) * l + j + 1, (i + 1) * l + j], -1).reshape(-1, 4)
    c = np.asarray(cor) * (0.86 + 0.30 * (1 - np.abs(v)))[None, :, None] * np.ones((k, l, 1))
    m.junta(P.reshape(-1, 3), c.reshape(-1, 3), quad=q, mat=mat)


def _mistura(g, n, paleta, pesos=None):
    paleta = np.asarray(paleta, float)
    i = g.choice(len(paleta), n, p=pesos)
    j = g.choice(len(paleta), n, p=pesos)
    t = g.random((n, 1))
    return paleta[i] * (1 - t) + paleta[j] * t


# Cores em luz linear (refletância).
VERDES = dict(
    mata=[(0.046, 0.088, 0.017), (0.068, 0.122, 0.022), (0.098, 0.160, 0.030)],
    claro=[(0.110, 0.178, 0.030), (0.150, 0.225, 0.040), (0.195, 0.270, 0.055)],
    escuro=[(0.027, 0.056, 0.014), (0.040, 0.076, 0.018), (0.056, 0.098, 0.024)],
    oliva=[(0.085, 0.112, 0.030), (0.112, 0.142, 0.040), (0.145, 0.172, 0.055)],
)
AMARELO = [(0.80, 0.44, 0.012), (0.88, 0.55, 0.020), (0.92, 0.66, 0.050)]
ROSA = [(0.66, 0.16, 0.34), (0.78, 0.28, 0.46), (0.86, 0.46, 0.60)]
ROXO = [(0.24, 0.05, 0.34), (0.34, 0.09, 0.44), (0.46, 0.18, 0.54)]
BRANCO = [(0.80, 0.78, 0.72), (0.86, 0.84, 0.80)]


def arvore(seed, alto=9.0, tronco=2.6, copa=None, folha="mata", comp=0.13, densa=1.0, pontos=2600, D=0.24, flor=None, cobre=0.0, galho=0.016, casca=(0.16, 0.115, 0.080), inclina=0.0, por_no=9, flat=0.0):
    """Árvore de copa. [copa]: lista de (cx, cy, cz, rx, ry, rz) em frações da altura."""
    g = np.random.default_rng(seed)
    m = Malha()
    copa = copa or [(0, 0, 0.66, 0.40, 0.40, 0.30), (0.18, 0.08, 0.56, 0.26, 0.26, 0.20), (-0.20, -0.06, 0.58, 0.26, 0.26, 0.20)]
    copa = np.array(copa, float) * alto
    vol = copa[:, 3] * copa[:, 4] * copa[:, 5]
    qual = g.choice(len(copa), pontos, p=vol / vol.sum())
    u = _une(g.normal(size=(pontos, 3))) * (g.random((pontos, 1)) ** (1 / 4.2))  # mais perto da casca da copa
    if flat:
        u[:, 2] = np.where(u[:, 2] < 0, u[:, 2] * (1 - flat), u[:, 2])
    A = copa[qual, :3] + u * copa[qual, 3:]
    A = A[A[:, 2] > tronco * 0.86]
    # Tronco com uma leve curva.
    k = max(int(tronco / D), 3)
    t = np.linspace(0, 1, k)
    jeito = g.normal(size=2) * 0.05 * tronco
    T = np.stack([jeito[0] * np.sin(t * 2.4) + inclina * tronco * t**1.5, jeito[1] * np.sin(t * 3.1), t * tronco], 1)
    P, pai = _cresce(A, T, D, max(D * 9, alto * 0.34), D * 1.9, 0.10, seed, 16000)
    # A ponta fina cresce com a árvore.
    r, filhos = _raios(pai, galho, 2.35)
    prin = _principal(pai, r)
    S = _lenho(m, P, pai, r, prin, galho * 1.12, np.array(casca), seed)
    # Folhas nas pontas e nos galhos finos.
    fino = np.where((r < galho * 2.7) & (np.arange(len(P)) > len(T)))[0]
    centro = (copa[:, :3] * vol[:, None]).sum(0) / vol.sum()
    nf = max(1, int(por_no * densa))
    i = np.repeat(fino, nf)
    n = len(i)
    ori = S[pai[i]] + (S[i] - S[pai[i]]) * g.random((n, 1))
    fora = _une(ori - centro)
    rumo = _une(_une(S[i] - S[pai[i]]) * 0.5 + fora * 0.6 + g.normal(size=(n, 3)) * 0.75)
    pos = ori + rumo * comp * (0.3 + 1.1 * g.random((n, 1)))
    normal = _une(np.array([0, 0, 1.0]) * 0.9 + fora * 0.55 + g.normal(size=(n, 3)) * 0.55)
    rumo[:, 2] -= 0.22
    com = comp * (0.72 + 0.56 * g.random(n))
    # Tons por ramo, e mais claro na casca da copa.
    ramo = g.random(len(P))[i, None]
    casca_copa = np.clip(np.linalg.norm((pos - centro) / (copa[:, 3:].max(0)), axis=1), 0, 1.2)[:, None]
    cor = _mistura(g, n, VERDES[folha]) * (0.72 + 0.34 * ramo) * (0.70 + 0.42 * casca_copa)
    if flor is None or cobre < 1:
        some = np.ones(n, bool) if flor is None else g.random(n) > cobre * 0.92
        folhas(m, pos[some], rumo[some], normal[some], com[some], com[some] * 0.46, cor[some])
    if flor is not None:
        # Cachos de flor nas pontas, uma bola de pétalas em cada.
        cachos = fino[g.random(len(fino)) < 0.25 + 0.75 * cobre]
        q = int(20 * densa)
        i = np.repeat(cachos, q)
        n = len(i)
        d = _une(g.normal(size=(n, 3)))
        pos = S[i] + d * (comp * 1.25) * (0.40 + 0.65 * g.random((n, 1))) + np.array([0, 0, comp * 0.3])
        tom = g.random(len(P))[i, None]
        cor = _mistura(g, n, flor) * (0.82 + 0.26 * tom)
        folhas(m, pos, d + g.normal(size=(n, 3)) * 0.4, d + np.array([0, 0, 0.6]), comp * 0.62, comp * 0.60, cor, mat=FLOR, dobra=0.1, curva=0.35)
    return m.pronta()


def ipe(seed, cor=AMARELO, alto=7.5, cobre=0.97, **k):
    g = np.random.default_rng(seed + 5)
    j = lambda a, b: a + (b - a) * g.random()
    copa = [(0, 0, 0.70, j(0.30, 0.36), j(0.30, 0.36), 0.25)]
    for i in range(5):  # nuvens de flor em volta do miolo
        az = i * 1.2566 + g.random()
        copa.append((0.27 * np.cos(az), 0.27 * np.sin(az), j(0.53, 0.66), j(0.17, 0.23), j(0.17, 0.23), j(0.12, 0.17)))
    a = dict(tronco=alto * 0.27, copa=copa, comp=0.12, pontos=3600, D=alto * 0.027, flor=cor, cobre=cobre, por_no=4, folha="claro", galho=0.0125, casca=(0.20, 0.155, 0.115))
    a.update(k)
    return arvore(seed, alto=alto, **a)


def araucaria(seed, alto=15.0):
    """Pinheiro-do-paraná: tronco reto e copa em taça, a marca da Mantiqueira."""
    g = np.random.default_rng(seed)
    m = Malha()
    z = np.linspace(0, alto, 26)
    x = 0.10 * np.sin(z / alto * 3 + g.random() * 6)
    r = np.interp(z, [0, alto * 0.08, alto * 0.8, alto], [0.40, 0.31, 0.20, 0.06]) * alto / 15
    tubo(m, np.stack([x, x * 0.4, z], 1), r, 10, np.array([0.13, 0.095, 0.070]), ruga=0.08, seed=seed)
    andares = 9
    for a in range(andares):
        f = a / (andares - 1)
        h = alto * (0.56 + 0.43 * f)
        # Galhos ralos embaixo, a taça larga no alto.
        comp = alto * 0.40 * np.interp(f, [0, 0.12, 0.30, 0.62, 1], [0.34, 0.52, 1.0, 0.86, 0.30])
        n = (3 if a == 0 else 5 if a == 1 else 9) + int(3 * g.random())
        for i in range(n):
            az = 2 * np.pi * (i + 0.6 * g.random()) / n + a * 0.7
            c = comp * (0.82 + 0.3 * g.random())
            t = np.linspace(0, 1, 9)
            cai = -0.10 + 0.05 * f
            dx, dz = c * t, c * (cai * np.sin(t * np.pi * 0.7) + (0.34 + 0.25 * f) * t**3)
            P = np.stack([np.cos(az) * dx, np.sin(az) * dx, h + dz], 1)
            tubo(m, P, 0.045 * (1 - 0.6 * t) * alto / 15, 5, np.array([0.12, 0.085, 0.060]))
            # Tufos de grimpa na metade de fora, como escovas.
            for k in range(20):
                u = 0.52 + 0.48 * (k / 19) ** 0.7
                p = np.array([np.interp(u, t, P[:, q]) for q in range(3)])
                nb = 15
                d = _une(g.normal(size=(nb, 3)) + np.array([np.cos(az), np.sin(az), 0.9]) * 0.7)
                L = 0.50 * (0.6 + 0.6 * g.random(nb)) * alto / 15
                folhas(m, np.repeat(p[None], nb, 0) + d * 0.03, d, _une(g.normal(size=(nb, 3)) + np.array([0, 0, 1])), L, L * 0.17,
                       _mistura(g, nb, VERDES["escuro"]) * (0.8 + 0.5 * u), dobra=0.3, curva=-0.12)
    return m.pronta()


def palmeira(seed, alto=11.0, folhas_n=17, comp=3.0, grossa=0.17, verde="mata", anel=True, palmito=1.05):
    """Palmeira: estipe com anéis, palmito verde e folhas em pluma."""
    g = np.random.default_rng(seed)
    m = Malha()
    z = np.linspace(0, alto, 40)
    curva = 0.25 * (z / alto) ** 2 * (g.random() - 0.3)
    r = grossa * np.interp(z / alto, [0, 0.05, 0.35, 0.6, 1], [1.45, 1.12, 1.12, 0.96, 0.72]) * (1 + (0.035 * np.sin(z * 14) if anel else 0))
    tubo(m, np.stack([curva, curva * 0.3, z], 1), r, 14, np.array([0.36, 0.32, 0.27]))
    top = np.array([curva[-1], curva[-1] * 0.3, alto])
    t = np.linspace(0, 1, 8)
    tubo(m, top + np.outer(t * palmito, [0, 0, 1]), grossa * np.interp(t, [0, 0.2, 1], [0.80, 0.86, 0.30]), 10, np.array([0.14, 0.27, 0.07]), mat=FOLHA)
    top = top + np.array([0, 0, palmito * 0.9])
    for i in range(folhas_n):
        az = 2.399963 * i + 0.3 * g.random()
        e = np.interp(i / (folhas_n - 1), [0, 1], [-0.35, 1.35]) + 0.12 * g.normal()
        c = comp * (0.85 + 0.25 * g.random())
        t = np.linspace(0, 1, 22)
        ang = e - 1.45 * t**1.35 * (0.75 + 0.4 * g.random())
        ds = c / 21
        dr = np.concatenate([[0], np.cumsum(np.cos(ang[:-1]) * ds)])
        dz = np.concatenate([[0], np.cumsum(np.sin(ang[:-1]) * ds)])
        R = np.array([np.cos(az), np.sin(az), 0])
        P = top + dr[:, None] * R + dz[:, None] * np.array([0, 0, 1])
        tubo(m, P, 0.030 * (1 - 0.8 * t), 4, np.array([0.16, 0.25, 0.07]), mat=FOLHA)
        nl = 58
        u = np.linspace(0.07, 0.995, nl)
        B = np.stack([np.interp(u, t, P[:, k]) for k in range(3)], 1)
        Tg = _une(np.stack([np.interp(u, t, np.gradient(P[:, k])) for k in range(3)], 1))
        lado = np.array([-np.sin(az), np.cos(az), 0])
        tom = _mistura(g, 1, VERDES[verde])[0] * (1.1 + 0.3 * g.random())
        for s in (-1, 1):
            q = u + g.normal(size=nl) * 0.004
            L = c * 0.27 * np.sin(np.clip(q, 0, 1) * np.pi * 0.93 + 0.18) ** 0.6 * (0.9 + 0.2 * g.random(nl))
            eixo = _une(s * lado[None] * 1.0 + Tg * 0.62 + np.array([0, 0, 0.18]) + g.normal(size=(nl, 3)) * 0.05)
            folhas(m, B, eixo, _une(np.cross(eixo, Tg) * -s + np.array([0, 0, 0.3])), L, 0.050 * c / 3, tom * (0.85 + 0.3 * g.random((nl, 1))), dobra=0.35, curva=0.34)
    return m.pronta()


def arbusto(seed, larg=0.8, alto=0.7, folha="mata", flor=None, cobre=0.25, comp=0.075, n=2600):
    """Moita arredondada, com ou sem flor."""
    g = np.random.default_rng(seed)
    m = Malha()
    bolhas = [(g.normal() * larg * 0.30, g.normal() * larg * 0.30, alto * (0.35 + 0.25 * g.random()), larg * (0.32 + 0.2 * g.random())) for _ in range(7)]
    b = np.array(bolhas)
    q = g.integers(0, len(b), n)
    d = _une(g.normal(size=(n, 3)) + np.array([0, 0, 0.35]))
    pos = b[q, :3] + d * b[q, 3:] * np.array([1, 1, 0.8]) * (0.75 + 0.35 * g.random((n, 1)))
    pos[:, 2] = np.abs(pos[:, 2])
    cor = _mistura(g, n, VERDES[folha]) * (0.62 + 0.5 * np.clip(pos[:, 2:] / alto, 0, 1.2))
    folhas(m, pos, d + g.normal(size=(n, 3)) * 0.6, d + np.array([0, 0, 0.8]) + g.normal(size=(n, 3)) * 0.4, comp * (0.7 + 0.6 * g.random(n)), comp * 0.45, cor)
    if flor is not None:
        k = int(n * cobre)
        i = g.integers(0, n, k)
        nf = 6
        i = np.repeat(i, nf)
        dd = _une(d[i] + g.normal(size=(len(i), 3)) * 0.9)
        folhas(m, pos[i] + d[i] * comp * 0.5, dd, d[i] + dd * 0.2, comp * 0.52, comp * 0.42, _mistura(g, len(i), flor), mat=FLOR, dobra=0.05, curva=0.2)
    for i in range(6):
        a = g.random() * 6.28
        P = np.stack([np.linspace(0, np.cos(a) * larg * 0.3, 5), np.linspace(0, np.sin(a) * larg * 0.3, 5), np.linspace(0, alto * 0.6, 5)], 1)
        tubo(m, P, np.linspace(0.02, 0.008, 5), 5, np.array([0.14, 0.10, 0.07]))
    return m.pronta()


def _laminas(m, g, pe, az, alto, larg, curva, cor, seg=4, ponta=None, mat=FOLHA):
    """Lâminas de capim que vergam para [az]."""
    n = len(pe)
    t = np.linspace(0, 1, seg + 1)
    d = np.stack([np.cos(az), np.sin(az), np.zeros(n)], 1)
    lado = np.stack([-np.sin(az), np.cos(az), np.zeros(n)], 1)
    V, C = [], []
    for k, u in enumerate(t):
        c = pe + d * (curva * alto * u**2)[:, None]
        c[:, 2] += alto * u * (1 - 0.30 * curva * u)
        w = larg * (1 - u**1.6) if k < seg else np.zeros(n)
        cc = cor * (0.52 + 0.58 * u)
        if ponta is not None:
            cc = cc * (1 - u**2 * 0.6) + np.asarray(ponta) * u**2 * 0.6
        V += [c - lado * w[:, None] / 2, c + lado * w[:, None] / 2]
        C += [cc, cc]
    V, C = np.stack(V, 1).reshape(-1, 3), np.stack(C, 1).reshape(-1, 3)
    i = np.arange(n)[:, None] * (2 * (seg + 1))
    q = np.concatenate([i + np.array([[2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2]]) for k in range(seg)])
    m.junta(V, C, quad=q, mat=mat)


CAPIM = [(0.075, 0.150, 0.026), (0.100, 0.185, 0.032), (0.135, 0.210, 0.044), (0.060, 0.125, 0.024)]


def capim(seed, raio=0.16, alto=0.14, n=70, seco=0.12, larg=0.006, curva=0.55):
    """Touceira de grama."""
    g = np.random.default_rng(seed)
    m = Malha()
    a, r = g.random(n) * 6.283, raio * np.sqrt(g.random(n))
    pe = np.stack([np.cos(a) * r, np.sin(a) * r, np.zeros(n)], 1)
    h = alto * (0.45 + 0.75 * g.random(n)) * (1 - 0.35 * r / raio)
    cor = _mistura(g, n, CAPIM)
    s = g.random(n) < seco
    cor[s] = _mistura(g, s.sum(), [(0.32, 0.27, 0.10), (0.24, 0.23, 0.08)])
    _laminas(m, g, pe, a + g.normal(size=n) * 0.9, h, larg * (0.7 + 0.7 * g.random(n)), curva * (0.4 + 0.9 * g.random(n)), cor)
    return m.pronta()


def capim_alto(seed, alto=0.9, n=60, espiga=True):
    """Capim de beira de trilha, com pendão."""
    g = np.random.default_rng(seed)
    m = Malha()
    a, r = g.random(n) * 6.283, 0.13 * np.sqrt(g.random(n))
    pe = np.stack([np.cos(a) * r, np.sin(a) * r, np.zeros(n)], 1)
    _laminas(m, g, pe, a + g.normal(size=n) * 0.6, alto * (0.5 + 0.6 * g.random(n)), np.full(n, 0.011), 0.35 + 0.5 * g.random(n), _mistura(g, n, CAPIM), seg=6, ponta=(0.30, 0.27, 0.10))
    if espiga:
        for i in range(9):
            az, h = g.random() * 6.28, alto * (1.05 + 0.35 * g.random())
            t = np.linspace(0, 1, 7)
            c = 0.22 * h * t**2.2
            P = np.stack([np.cos(az) * c, np.sin(az) * c, h * t * (1 - 0.06 * t)], 1)
            tubo(m, P, np.full(7, 0.0022), 3, np.array([0.30, 0.27, 0.11]), mat=FOLHA)
            k = 26
            u = 0.76 + 0.24 * g.random(k)
            B = np.stack([np.interp(u, t, P[:, q]) for q in range(3)], 1)
            d = _une(g.normal(size=(k, 3)) * 0.7 + np.array([np.cos(az) * 0.4, np.sin(az) * 0.4, 1.0]))
            folhas(m, B, d, _une(g.normal(size=(k, 3))), 0.045, 0.010, np.array([0.46, 0.36, 0.18]) * (0.8 + 0.5 * g.random((k, 1))))
    return m.pronta()


def taboa(seed, alto=1.5, n=26):
    """Taboa da beira do lago, com a espiga marrom."""
    g = np.random.default_rng(seed)
    m = Malha()
    a, r = g.random(n) * 6.283, 0.17 * np.sqrt(g.random(n))
    pe = np.stack([np.cos(a) * r, np.sin(a) * r, np.zeros(n)], 1)
    _laminas(m, g, pe, a, alto * (0.6 + 0.5 * g.random(n)), np.full(n, 0.019), 0.12 + 0.35 * g.random(n), _mistura(g, n, [(0.060, 0.125, 0.030), (0.090, 0.165, 0.040)]), seg=7)
    for i in range(5):
        x, y, h = g.normal() * 0.11, g.normal() * 0.11, alto * (0.92 + 0.22 * g.random())
        v = np.array([g.normal() * 0.05, g.normal() * 0.05, 1])
        P = np.array([x, y, 0]) + np.outer(np.linspace(0, h, 6), v)
        tubo(m, P, np.full(6, 0.0055), 4, np.array([0.12, 0.20, 0.06]), mat=FOLHA)
        t = np.linspace(0, 1, 7)
        Q = np.array([x, y, 0]) + v * (h * 0.80) + np.outer(t * 0.20, v)
        tubo(m, Q, 0.0165 * np.array([0.3, 0.9, 1, 1, 1, 0.9, 0.3]), 8, np.array([0.13, 0.055, 0.024]))
    return m.pronta()


def florzinhas(seed, cor=BRANCO, alto=0.24, raio=0.16, n=13):
    """Flores do campo: hastes finas, cinco ou seis pétalas."""
    g = np.random.default_rng(seed)
    m = Malha()
    for i in range(n):
        a, r = g.random() * 6.28, raio * np.sqrt(g.random())
        p, h = np.array([np.cos(a) * r, np.sin(a) * r, 0]), alto * (0.6 + 0.6 * g.random())
        q = p + np.array([g.normal() * 0.03, g.normal() * 0.03, h])
        tubo(m, np.stack([p, (p + q) / 2 + g.normal(size=3) * 0.006, q]), np.full(3, 0.0018), 3, np.array([0.09, 0.16, 0.04]), mat=FOLHA)
        k = 6
        az = np.arange(k) / k * 6.283 + g.random()
        d = np.stack([np.cos(az), np.sin(az), np.full(k, 0.25)], 1)
        tam = 0.021 * (0.8 + 0.5 * g.random())
        folhas(m, np.repeat(q[None], k, 0), d, np.array([0, 0, 1.0]) + d * 0, tam, tam * 0.75, _mistura(g, k, cor), mat=FLOR, dobra=0.05, curva=0.12)
        folhas(m, np.repeat(q[None] + np.array([[0, 0, 0.003]]), 4, 0), np.stack([np.cos(az[:4] * 1.5), np.sin(az[:4] * 1.5), np.full(4, 0.6)], 1), np.array([0, 0, 1.0]) + d[:4] * 0, tam * 0.35, tam * 0.35, np.array([0.80, 0.50, 0.03]), mat=FLOR)
    return m.pronta()


def samambaia(seed, raio=0.55, n=13, verde="claro", folios=26, fino=0.30):
    """Samambaia: folhas em arco, com os folíolos menores na ponta."""
    g = np.random.default_rng(seed)
    m = Malha()
    for i in range(n):
        az = 2.399963 * i + 0.4 * g.random()
        c = raio * (0.75 + 0.45 * g.random())
        t = np.linspace(0, 1, 14)
        ang = 1.15 - 0.25 * g.random() - 1.75 * t**1.2
        ds = c / 13
        dr = np.concatenate([[0], np.cumsum(np.cos(ang[:-1]) * ds)])
        dz = np.concatenate([[0], np.cumsum(np.sin(ang[:-1]) * ds)])
        R = np.array([np.cos(az), np.sin(az), 0])
        C = dr[:, None] * R + dz[:, None] * np.array([0, 0, 1])
        tubo(m, C, 0.0045 * (1 - 0.8 * t), 3, np.array([0.12, 0.16, 0.05]), mat=FOLHA)
        nl = folios
        u = np.linspace(0.12, 0.99, nl)
        B = np.stack([np.interp(u, t, C[:, k]) for k in range(3)], 1)
        Tg = _une(np.stack([np.interp(u, t, np.gradient(C[:, k])) for k in range(3)], 1))
        lado = np.array([-np.sin(az), np.cos(az), 0])
        tom = _mistura(g, 1, VERDES[verde])[0] * (0.8 + 0.4 * g.random())
        for s in (-1, 1):
            L = c * 0.26 * np.sin(np.pi * u**0.75) ** 0.8 + 0.008
            e = _une(s * lado[None] + Tg * 0.35 + g.normal(size=(nl, 3)) * 0.04)
            folhas(m, B, e, _une(np.cross(e, Tg) * -s), L, L * fino + 0.004, tom * (0.8 + 0.4 * g.random((nl, 1))), dobra=0.2, curva=0.25)
    return m.pronta()


def vitoria_regia(seed, raio=0.30, flor=False):
    """Vitória-régia: prato com a borda virada, nervuras e o corte da folha. [flor]
    pode ser um número: o tamanho dela."""
    g = np.random.default_rng(seed)
    m = Malha()
    n, k = 44, 9
    a = np.linspace(0.10, 2 * np.pi - 0.10, n)
    r = np.array([0.02, 0.25, 0.5, 0.72, 0.88, 0.97, 1.0, 1.005, 0.985]) * raio
    z = np.array([0.0, 0.002, 0.002, 0.003, 0.004, 0.007, 0.020, 0.034, 0.040]) * (raio / 0.30)
    ond = 1 + 0.02 * np.sin(a * 5 + g.random() * 6)
    V = np.stack([np.cos(a)[:, None] * r * ond[:, None], np.sin(a)[:, None] * r * ond[:, None], np.broadcast_to(z, (n, k))], -1).reshape(-1, 3)
    c0, c1 = np.array([0.100, 0.200, 0.035]), np.array([0.070, 0.135, 0.030])
    ner = 0.5 + 0.5 * np.cos(a * 11)[:, None]
    C = c0 * (0.70 + 0.45 * ner[..., None]) * np.ones((n, k, 1))
    C[:, 6:] = np.array([0.150, 0.075, 0.045])  # borda avermelhada
    C[:, 0] = c1
    i, j = np.meshgrid(np.arange(n - 1), np.arange(k - 1), indexing="ij")
    q = np.stack([i * k + j, (i + 1) * k + j, (i + 1) * k + j + 1, i * k + j + 1], -1).reshape(-1, 4)
    m.junta(V, C.reshape(-1, 3) * (0.85 + 0.3 * g.random()), quad=q, mat=FOLHA)
    if flor:
        for cam, (np_, inc, tam) in enumerate(((10, 0.35, 0.10), (9, 0.75, 0.085), (7, 1.15, 0.065))):
            az = np.arange(np_) / np_ * 6.283 + cam * 0.4
            d = np.stack([np.cos(az) * np.cos(inc), np.sin(az) * np.cos(inc), np.full(np_, np.sin(inc))], 1)
            folhas(m, np.zeros((np_, 3)) + np.array([raio * 0.2, -raio * 0.1, 0.03]), d, _une(np.array([0, 0, 1.0]) - d * 0.3), tam * float(flor), tam * 0.42 * float(flor), _mistura(g, np_, [(0.86, 0.60, 0.70), (0.90, 0.78, 0.82)]), mat=FLOR, dobra=0.25, curva=-0.12)
    return m.pronta()


CEREJA = [(0.84, 0.44, 0.55), (0.90, 0.60, 0.68), (0.93, 0.76, 0.80)]


def cerejeira(seed, alto=5.2, cor=CEREJA):
    """Cerejeira em flor: copa larga e baixa, em nuvens."""
    g = np.random.default_rng(seed + 11)
    copa = [(0.02, 0, 0.72, 0.36, 0.36, 0.20)]
    for i in range(7):
        az = i * 0.8976 + 0.5 * g.random()
        r = 0.36 + 0.12 * g.random()
        copa.append((r * np.cos(az), r * np.sin(az), 0.52 + 0.16 * g.random(), 0.17 + 0.07 * g.random(), 0.17 + 0.07 * g.random(), 0.10 + 0.05 * g.random()))
    return arvore(seed, alto=alto, tronco=alto * 0.22, copa=copa, comp=0.098, pontos=5600, D=alto * 0.027, flor=cor, cobre=0.99, por_no=5, densa=1.25, folha="claro", galho=0.0105, casca=(0.115, 0.080, 0.066))


def _fio(g, p, fora, comp, passo=0.045, solta=0.42):
    """Ramo fino que sai para [fora] e pende: a curva de um chorão ou de um cipó."""
    n = max(int(comp / passo), 4)
    s = np.arange(n) * passo
    k = np.exp(-s / solta)  # quanto ainda vai para o lado
    d = fora[None] * k[:, None] + np.array([0, 0, -1.0]) * (1 - 0.82 * k)[:, None]
    d = _une(d + 0.05 * np.stack([np.sin(s * 2.1 + g.random() * 6), np.cos(s * 1.7 + g.random() * 6), s * 0], 1))
    return p + np.concatenate([[np.zeros(3)], np.cumsum(d[:-1] * passo, 0)])


def chorao(seed, alto=7.5, raio=2.7, fios=300, chao=0.5, folha=0.115):
    """Salgueiro-chorão: galhos em arco e cortinas de ramos até perto da água."""
    g = np.random.default_rng(seed)
    m = Malha()
    e = alto / 7.5
    t = np.linspace(0, 1, 12)
    jeito = g.normal(size=2) * 0.16
    T = np.stack([jeito[0] * np.sin(t * 2.3) * 1.8, jeito[1] * np.sin(t * 2.9) * 1.8, t * alto * 0.40], 1)
    casca = np.array([0.150, 0.118, 0.085])
    tubo(m, T, np.interp(t, [0, 0.10, 0.3, 1], [0.42, 0.29, 0.25, 0.20]) * e, 15, casca, ruga=0.12, seed=seed)
    arcos = []
    for i in range(11):
        az = i * 2.39996 + 0.35 * g.random()
        r, h = raio * (0.40 + 0.55 * g.random()), alto * (0.80 + 0.20 * g.random())
        q = T[int(7 + 4 * g.random())]
        R_ = np.array([np.cos(az), np.sin(az), 0])
        u = np.linspace(0, 1, 16)
        P = q + (r * u**0.85)[:, None] * R_ + np.stack([0 * u, 0 * u, (h - q[2]) * np.sin(np.minimum(u * 1.18, 1.0) * np.pi / 2) - 0.10 * alto * np.maximum(u - 0.72, 0) ** 1.2 * 4], 1)
        P[1:] += np.cumsum(g.normal(size=(15, 3)) * 0.018 * e, 0)
        tubo(m, P, np.interp(u, [0, 1], [0.105, 0.018]) * e, 8, casca * (0.9 + 0.2 * g.random()), ruga=0.08, seed=seed + i)
        arcos.append(P)
        for k in range(3):  # galhos de segunda ordem
            j = int(5 + 9 * g.random())
            a2 = az + g.normal() * 0.9
            R2 = np.array([np.cos(a2), np.sin(a2), 0])
            v = np.linspace(0, 1, 9)
            Q = P[j] + (raio * 0.36 * v)[:, None] * R2 + np.stack([0 * v, 0 * v, alto * 0.085 * np.sin(v * np.pi * 0.72)], 1)
            tubo(m, Q, np.interp(v, [0, 1], [0.030, 0.009]) * e, 6, casca * 0.95)
            arcos.append(Q)
    B, D, tons = [], [], []
    for i in range(fios):
        A = arcos[int(g.integers(0, len(arcos)))]
        u = (0.30 + 0.70 * g.random()) * (len(A) - 1)
        j = min(int(u), len(A) - 2)
        p = A[j] + (A[j + 1] - A[j]) * (u - j)
        fora = _une(np.array([p[0] - T[-1, 0], p[1] - T[-1, 1], 0.25]) + g.normal(size=3) * np.array([0.7, 0.7, 0.2]))
        fim = chao + alto * 0.34 * g.random() ** 1.7
        C = _fio(g, p, fora * 0.9, max(p[2] - fim, 0.6) * 1.02 + 0.25, solta=0.22 + 0.30 * g.random())
        C = C[C[:, 2] > fim - 0.05]
        if len(C) < 5:
            continue
        tubo(m, C[::4], np.interp(np.linspace(0, 1, len(C[::4])), [0, 1], [0.0062, 0.0022]), 3, np.array([0.20, 0.205, 0.060]), mat=FOLHA)
        d = _une(np.gradient(C, axis=0))
        q = 2
        B.append(np.repeat(C, q, 0)), D.append(np.repeat(d, q, 0)), tons.append(np.full(len(C) * q, g.random()))
    B, D, tons = np.concatenate(B), np.concatenate(D), np.concatenate(tons)[:, None]
    n = len(B)
    eixo = _une(D * 0.95 + g.normal(size=(n, 3)) * 0.46)
    cor = _mistura(g, n, [(0.120, 0.180, 0.030), (0.165, 0.225, 0.042), (0.215, 0.262, 0.060)]) * (0.66 + 0.46 * tons) * (0.72 + 0.36 * np.clip(B[:, 2:] / alto, 0, 1))
    folhas(m, B + g.normal(size=(n, 3)) * 0.012, eixo, _une(g.normal(size=(n, 3)) + np.array([0, 0, 0.5])), folha * (0.7 + 0.6 * g.random(n)), folha * 0.17, cor, dobra=0.3, curva=0.18)
    return m.pronta()


def pendente(seed, comp=1.6, n=9, larg=0.5):
    """Cipó e trepadeira que descem de um beiral de pedra."""
    g = np.random.default_rng(seed)
    m = Malha()
    for i in range(n):
        p = np.array([(g.random() - 0.5) * larg, 0.05 * g.random(), 0.04 * g.random()])
        C = _fio(g, p, np.array([g.normal() * 0.25, -0.8, 0.25]), comp * (0.35 + 0.75 * g.random()), passo=0.04, solta=0.07)
        tubo(m, C[::3], np.full(len(C[::3]), 0.004), 3, np.array([0.12, 0.12, 0.05]), mat=FOLHA)
        B = np.repeat(C, 2, 0)
        k = len(B)
        e = _une(g.normal(size=(k, 3)) * 0.8 + np.array([0, -0.5, -0.5]))
        folhas(m, B, e, _une(np.array([0, -0.8, 0.7]) + g.normal(size=(k, 3)) * 0.4), 0.052 * (0.6 + 0.8 * g.random(k)), 0.030, _mistura(g, k, VERDES["claro"]) * (0.6 + 0.5 * g.random((k, 1))), dobra=0.15, curva=0.25)
    return m.pronta()


def samambaiacu(seed, alto=2.6, copa=1.75, n=15):
    """Samambaiaçu: o xaxim da Mata Atlântica, com a coroa de folhas."""
    g = np.random.default_rng(seed)
    m = Malha()
    z = np.linspace(-0.1, alto, 16)
    x = 0.16 * np.sin(z * 0.8 + g.random() * 6)
    tubo(m, np.stack([x, x * 0.5, z], 1), np.interp(z / alto, [0, 0.12, 0.5, 1], [0.135, 0.085, 0.066, 0.070]), 11, np.array([0.066, 0.042, 0.028]), ruga=0.34, seed=seed)
    top = np.array([x[-1], x[-1] * 0.5, alto - 0.04])
    for i in range(n):
        az = 2.399963 * i + 0.35 * g.random()
        nova = i / (n - 1)
        c = copa * (0.92 + 0.25 * g.random()) * (1 - 0.25 * nova)
        t = np.linspace(0, 1, 20)
        ang = np.interp(nova, [0, 1], [0.55, 1.35]) - 1.75 * t**1.5 * (0.75 + 0.35 * g.random())
        ds = c / 19
        dr = np.concatenate([[0], np.cumsum(np.cos(ang[:-1]) * ds)])
        dz = np.concatenate([[0], np.cumsum(np.sin(ang[:-1]) * ds)])
        R_ = np.array([np.cos(az), np.sin(az), 0])
        C = top + (0.05 + dr)[:, None] * R_ + dz[:, None] * np.array([0, 0, 1])
        tubo(m, C, 0.0105 * (1 - 0.85 * t), 4, np.array([0.105, 0.110, 0.040]), mat=FOLHA)
        lado = np.array([-np.sin(az), np.cos(az), 0])
        tom = _mistura(g, 1, VERDES["mata"])[0] * (1.0 + 0.45 * nova)
        # Cada folha é uma pena de penas: folíolos com seus próprios dentes.
        nl = 24
        u = np.linspace(0.13, 0.985, nl)
        B = np.stack([np.interp(u, t, C[:, k]) for k in range(3)], 1)
        Tg = _une(np.stack([np.interp(u, t, np.gradient(C[:, k])) for k in range(3)], 1))
        N = _une(np.cross(lado, Tg))
        for s_ in (-1, 1):
            L = c * 0.245 * np.sin(np.pi * u**0.80) ** 0.75 + 0.012
            e = _une(s_ * lado[None] + Tg * 0.42 - np.array([0, 0, 0.16]) + g.normal(size=(nl, 3)) * 0.03)
            q = 11
            w = np.linspace(0.06, 0.97, q)
            b2 = (B[:, None] + e[:, None] * (L[:, None] * w)[..., None]).reshape(-1, 3)
            e2 = np.repeat(e, q, 0)
            for s2 in (-1, 1):
                l2 = (L[:, None] * 0.21 * np.sin(np.pi * (0.10 + 0.86 * w))[None] ** 0.7).ravel() + 0.004
                d2 = _une(s2 * np.repeat(Tg, q, 0) + e2 * 0.5)
                folhas(m, b2, d2, np.repeat(N, q, 0) + g.normal(size=(len(b2), 3)) * 0.15, l2, l2 * 0.42, tom * (0.8 + 0.4 * g.random((len(b2), 1))), dobra=0.15, curva=0.2)
    return m.pronta()


def bananeira(seed, alto=2.5, n=10):
    """Bananeira do mato: folhas largas com a nervura clara e rasgos na borda."""
    g = np.random.default_rng(seed)
    m = Malha()
    t = np.linspace(0, 1, 9)
    tubo(m, np.stack([0.05 * t, 0 * t, t * alto * 0.52 - 0.05], 1), np.interp(t, [0, 1], [0.095, 0.055]), 12, np.array([0.165, 0.185, 0.070]), mat=FOLHA)
    top = np.array([0.05, 0, alto * 0.50])
    for i in range(n):
        az = 2.399963 * i + 0.4 * g.random()
        e = np.interp(i / max(n - 1, 1), [0, 1], [0.55, 1.42])
        c = alto * (0.58 + 0.20 * g.random())
        k = 44
        u = np.linspace(0, 1, k)
        ang = e - 1.55 * u**1.7 * (0.6 + 0.6 * g.random())
        ds = c / (k - 1)
        r_ = np.concatenate([[0], np.cumsum(np.cos(ang[:-1]) * ds)])
        h_ = np.concatenate([[0], np.cumsum(np.sin(ang[:-1]) * ds)])
        R_, L_ = np.array([np.cos(az), np.sin(az), 0]), np.array([-np.sin(az), np.cos(az), 0])
        C = top + r_[:, None] * R_ + h_[:, None] * np.array([0, 0, 1])
        tubo(m, C, 0.021 * (1 - 0.82 * u), 5, np.array([0.24, 0.29, 0.10]), mat=FOLHA)
        w = 0.27 * alto / 2.5 * np.sin(np.clip((u - 0.16) / 0.84, 0, 1) * np.pi) ** 0.55
        nor = np.stack([-np.sin(ang), np.cos(ang)], 1)
        N = nor[:, :1] * R_ + nor[:, 1:] * np.array([0, 0, 1])
        tom = _mistura(g, 1, [(0.080, 0.150, 0.026), (0.130, 0.205, 0.036)])[0]
        for s in (-1, 1):
            cai = 0.30 + 0.35 * g.random()
            # Tiras: onde a folha rasgou, cada pedaço cai um pouco diferente.
            faixa = np.cumsum(g.random(k) < 0.10)
            q = cai + (g.random(faixa.max() + 1) * 0.45)[faixa]
            borda = C + s * L_ * w[:, None] - N * (w * q * 0.55)[:, None]
            meio = C + s * L_ * (w * 0.52)[:, None] - N * (w * q * 0.10)[:, None]
            V = np.stack([C, meio, borda], 1).reshape(-1, 3)
            jj = np.arange(k - 1)[np.diff(faixa) == 0]
            Q = np.concatenate([np.stack([jj * 3 + a, jj * 3 + a + 1, jj * 3 + a + 4, jj * 3 + a + 3], 1) for a in (0, 1)])
            cor = tom * (0.85 + 0.3 * (np.arange(k) % 2))[:, None]
            m.junta(V, np.repeat(cor, 3, 0) * np.tile([[1.25], [1.0], [0.88]], (k, 1)), quad=Q, mat=FOLHAO)
    return m.pronta()


LAVANDA = [(0.215, 0.105, 0.430), (0.310, 0.175, 0.560), (0.430, 0.290, 0.680)]


def lavanda(seed, raio=0.42, alto=0.62, hastes=170):
    """Touceira de lavanda: folhas cinzentas embaixo, espigas roxas em leque."""
    g = np.random.default_rng(seed)
    m = Malha()
    n = 420
    d = _une(g.normal(size=(n, 3)) + np.array([0, 0, 0.55]))
    d[:, 2] = np.abs(d[:, 2])
    pos = d * np.array([raio * 0.72, raio * 0.72, alto * 0.44]) * (0.35 + 0.65 * g.random((n, 1)))
    folhas(m, pos, _une(d + np.array([0, 0, 0.7]) + g.normal(size=(n, 3)) * 0.25), g.normal(size=(n, 3)), 0.12 * (0.7 + 0.6 * g.random(n)), 0.012, _mistura(g, n, [(0.105, 0.140, 0.070), (0.150, 0.180, 0.100)]) * (0.55 + 0.6 * pos[:, 2:] / alto), dobra=0.1, curva=0.1)
    # Hastes em leque, a espiga na ponta.
    az, q = g.random(hastes) * 6.283, np.sqrt(g.random(hastes))
    inc = q * 0.74 + g.normal(size=hastes) * 0.06
    h = alto * (0.80 + 0.30 * g.random(hastes)) * (1 - 0.10 * q)
    e = np.stack([np.cos(az) * np.sin(inc), np.sin(az) * np.sin(inc), np.cos(inc)], 1)
    pe = np.stack([np.cos(az) * q * raio * 0.35, np.sin(az) * q * raio * 0.35, np.full(hastes, 0.02)], 1)
    top = pe + e * h[:, None]
    lado = _une(np.cross(e, np.array([0, 0, 1.0]) + g.normal(size=(hastes, 3)) * 0.3))
    V = np.stack([pe - lado * 0.0022, pe + lado * 0.0022, top + lado * 0.0016, top - lado * 0.0016], 1).reshape(-1, 3)
    i = np.arange(hastes)[:, None] * 4
    m.junta(V, np.array([0.115, 0.160, 0.065]), quad=i + np.array([[0, 1, 2, 3]]), mat=FOLHA)
    k = 9  # verticilos de flor
    u = np.linspace(0, 1, k)
    b = np.repeat(top, k, 0) + np.repeat(e, k, 0) * (np.tile(u, hastes) * 0.088 - 0.030)[:, None]
    giro = g.normal(size=(len(b), 3))
    f = _une(np.cross(np.repeat(e, k, 0), giro) + np.repeat(e, k, 0) * 0.75)
    tam = np.tile(0.022 * np.sin(np.pi * (0.18 + 0.74 * u)) ** 0.6, hastes)
    cor = _mistura(g, len(b), LAVANDA) * np.repeat(0.78 + 0.44 * g.random((hastes, 1)), k, 0)
    folhas(m, b, f, np.repeat(e, k, 0), tam, tam * 0.95, cor, mat=FLOR, dobra=0.12, curva=0.1)
    folhas(m, b, -f + np.repeat(e, k, 0) * 1.3, np.repeat(e, k, 0), tam, tam * 0.95, cor * 0.88, mat=FLOR, dobra=0.12, curva=0.1)
    return m.pronta()


def girassol(seed, alto=1.55, flor=0.145):
    """Girassol: haste, folhas em coração e a flor virada para -y."""
    g = np.random.default_rng(seed)
    m = Malha()
    t = np.linspace(0, 1, 10)
    curva = 0.05 * np.sin(t * 2.4 + g.random() * 6)
    P = np.stack([curva, -0.10 * t**4, alto * t], 1)
    tubo(m, P, np.interp(t, [0, 1], [0.017, 0.011]), 7, np.array([0.125, 0.185, 0.050]), mat=FOLHA)
    for i in range(11):
        h = 0.16 + 0.74 * i / 10
        az = 2.399963 * i + 0.4 * g.random()
        b = np.array([np.interp(h, t, P[:, q]) for q in range(3)])
        r = np.array([np.cos(az), np.sin(az), 0.32])
        c = 0.26 * (1 - 0.35 * abs(h - 0.45)) * (0.85 + 0.3 * g.random())
        p2 = b + _une(r) * 0.10
        tubo(m, [b, p2], [0.006, 0.005], 4, np.array([0.12, 0.18, 0.05]), mat=FOLHA)
        d = _une(np.array([np.cos(az), np.sin(az), -0.10]))
        cor = _mistura(g, 1, [(0.060, 0.125, 0.022), (0.095, 0.170, 0.030)])[0]
        folha_larga(m, p2, d, np.array([0, 0, 1.0]), c, c * 0.84, cor)
    # Capítulo: disco escuro e duas voltas de pétalas.
    c = P[-1] + np.array([0, -0.035, 0.02])
    n = _une(np.array([g.normal() * 0.10, -1.0, 0.24 + g.normal() * 0.10]))
    a1 = _une(np.cross(n, [0, 0, 1.0]))
    a2 = np.cross(a1, n)
    k = 20
    a = np.linspace(0, 2 * np.pi, k, endpoint=False)
    rr, zz = np.array([0.0, 0.35, 0.7, 0.95, 1.0]) * flor * 0.50, np.array([0.010, 0.016, 0.020, 0.012, -0.004])
    V, C = [], []
    for j in range(5):
        V.append(c + n * zz[j] + rr[j] * (np.cos(a)[:, None] * a1 + np.sin(a)[:, None] * a2))
        C.append(np.broadcast_to(np.array([(0.055, 0.030, 0.010), (0.045, 0.022, 0.008), (0.085, 0.045, 0.012), (0.17, 0.090, 0.018), (0.10, 0.06, 0.015)][j]), (k, 3)))
    i, j = np.meshgrid(np.arange(4), np.arange(k), indexing="ij")
    q = np.stack([i * k + j, i * k + (j + 1) % k, (i + 1) * k + (j + 1) % k, (i + 1) * k + j], -1).reshape(-1, 4)
    m.junta(np.concatenate(V), np.concatenate(C), quad=q, mat=PENA)
    for volta, (np_, tam, abre) in enumerate(((22, 1.0, 0.10), (20, 0.92, 0.32))):
        a = np.arange(np_) / np_ * 6.283 + volta * 0.15 + g.normal(size=np_) * 0.05
        d = np.cos(a)[:, None] * a1 + np.sin(a)[:, None] * a2
        b = c + d * flor * 0.46
        folhas(m, b, _une(d + n * abre + g.normal(size=(np_, 3)) * 0.06), n[None] + d * 0, flor * 0.72 * tam * (0.85 + 0.3 * g.random(np_)), flor * 0.27, _mistura(g, np_, [(0.82, 0.46, 0.012), (0.90, 0.58, 0.020), (0.92, 0.66, 0.040)]), mat=FLOR, dobra=0.12, curva=0.12)
    s = 10  # sépalas atrás
    a = np.arange(s) / s * 6.283
    d = np.cos(a)[:, None] * a1 + np.sin(a)[:, None] * a2
    folhas(m, c - n * 0.012 + d * flor * 0.20, _une(d - n * 0.15), n[None] + d * 0, flor * 0.55, flor * 0.26, np.array([0.085, 0.150, 0.030]), dobra=0.1, curva=0.1)
    return m.pronta()


def coqueiro(seed, alto=8.0, pende=0.22, para=0.0, folhas_n=19, comp=3.1):
    """Coqueiro da praia: estipe curvo que se inclina para [para] (radianos), cocos e folhas em pluma."""
    g = np.random.default_rng(seed)
    m = Malha()
    t = np.linspace(0, 1, 44)
    x = alto * pende * (0.35 * t + 1.15 * t * (1 - t) + 0.65 * t**2 * (1 - t))
    z = alto * t * (1 - 0.05 * pende * t)
    r = 0.150 * np.interp(t, [0, 0.03, 0.12, 0.5, 1], [2.0, 1.45, 1.02, 0.90, 0.72]) * (1 + 0.030 * np.sin(z * 17))
    ca, sa = np.cos(para), np.sin(para)
    tubo(m, np.stack([x * ca, x * sa, z], 1), r, 13, np.array([0.30, 0.255, 0.205]), ruga=0.03, seed=seed)
    top = np.array([x[-1] * ca, x[-1] * sa, z[-1]])
    for i in range(9):
        a = i * 0.698 + g.random() * 0.4
        c = top + np.array([np.cos(a) * 0.20, np.sin(a) * 0.20, -0.16 - 0.12 * g.random()])
        v, f = _esfera(2)
        m.junta(c + v * np.array([0.105, 0.105, 0.130]), np.array([(0.22, 0.26, 0.06), (0.34, 0.26, 0.06), (0.24, 0.13, 0.045)][i % 3]) * (0.8 + 0.4 * g.random()), tri=f, mat=PENA)
    for i in range(folhas_n):
        az = 2.399963 * i + 0.3 * g.random()
        e = np.interp(i / (folhas_n - 1), [0, 1], [-0.55, 1.30]) + 0.12 * g.normal()
        c = comp * (0.85 + 0.25 * g.random())
        u = np.linspace(0, 1, 22)
        ang = e - 1.55 * u**1.3 * (0.75 + 0.4 * g.random())
        ds = c / 21
        dr = np.concatenate([[0], np.cumsum(np.cos(ang[:-1]) * ds)])
        dz = np.concatenate([[0], np.cumsum(np.sin(ang[:-1]) * ds)])
        R_ = np.array([np.cos(az), np.sin(az), 0])
        P = top + dr[:, None] * R_ + dz[:, None] * np.array([0, 0, 1])
        seca = i < 2
        tubo(m, P, 0.027 * (1 - 0.8 * u), 4, np.array([0.30, 0.26, 0.09]) if not seca else np.array([0.26, 0.17, 0.08]), mat=FOLHA)
        nl = 64
        q = np.linspace(0.10, 0.995, nl)
        B = np.stack([np.interp(q, u, P[:, k]) for k in range(3)], 1)
        Tg = _une(np.stack([np.interp(q, u, np.gradient(P[:, k])) for k in range(3)], 1))
        lado = np.array([-np.sin(az), np.cos(az), 0])
        tom = (np.array([0.24, 0.165, 0.070]) if seca else _mistura(g, 1, [(0.075, 0.130, 0.024), (0.120, 0.180, 0.034), (0.155, 0.200, 0.040)])[0]) * (0.9 + 0.3 * g.random())
        for s in (-1, 1):
            L = c * 0.255 * np.sin(np.clip(q, 0, 1) * np.pi * 0.90 + 0.22) ** 0.55 * (0.9 + 0.2 * g.random(nl))
            eixo = _une(s * lado[None] + Tg * 0.55 + np.array([0, 0, -0.34]) + g.normal(size=(nl, 3)) * 0.05)
            folhas(m, B, eixo, _une(np.cross(eixo, Tg) * -s + np.array([0, 0, 0.3])), L, 0.044 * c / 3, tom * (0.85 + 0.3 * g.random((nl, 1))), dobra=0.35, curva=0.36)
    return m.pronta()


FLAMBOIA = [(0.72, 0.085, 0.012), (0.82, 0.150, 0.018), (0.88, 0.250, 0.030)]


def flamboia(seed, alto=6.6):
    """Flamboyant: copa de guarda-sol, larga e baixa, coberta de flor vermelha."""
    g = np.random.default_rng(seed + 3)
    copa = [(0.0, 0, 0.80, 0.40, 0.40, 0.13)]
    for i in range(8):
        az = i * 0.7854 + 0.4 * g.random()
        r = 0.44 + 0.16 * g.random()
        copa.append((r * np.cos(az), r * np.sin(az), 0.66 + 0.11 * g.random(), 0.22, 0.22, 0.085 + 0.03 * g.random()))
    return arvore(seed, alto=alto, tronco=alto * 0.40, copa=copa, comp=0.105, pontos=5200, D=alto * 0.030, flor=FLAMBOIA, cobre=0.80, por_no=6, folha="claro", galho=0.0125, casca=(0.185, 0.150, 0.120), flat=0.3)


def caida(seed, cor, n=5):
    """Pétalas ou folhas caídas no chão, um punhado espalhado."""
    g = np.random.default_rng(seed)
    m = Malha()
    a, r = g.random(n) * 6.283, 0.16 * np.sqrt(g.random(n))
    pe = np.stack([np.cos(a) * r, np.sin(a) * r, 0.004 + 0.006 * g.random(n)], 1)
    d = np.stack([np.cos(a * 3.7), np.sin(a * 3.7), 0.25 * g.random(n)], 1)
    folhas(m, pe, d, np.array([0, 0, 1.0]) + g.normal(size=(n, 3)) * 0.3, 0.030 + 0.022 * g.random(n), 0.024, _mistura(g, n, cor), mat=FLOR, dobra=0.2, curva=0.2)
    return m.pronta()


# --------------------------------------------------------------------------- pedra


def _esfera(sub):
    import itertools

    f = (1 + 5**0.5) / 2
    v = np.array([(-1, f, 0), (1, f, 0), (-1, -f, 0), (1, -f, 0), (0, -1, f), (0, 1, f), (0, -1, -f), (0, 1, -f), (f, 0, -1), (f, 0, 1), (-f, 0, -1), (-f, 0, 1)], float)
    t = np.array([(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)])
    v = _une(v)
    for _ in range(sub):
        e, nt, vv = {}, [], list(v)

        def meio(a, b):
            k = (min(a, b), max(a, b))
            if k not in e:
                p = vv[a] + vv[b]
                e[k] = len(vv)
                vv.append(p / np.linalg.norm(p))
            return e[k]

        for a, b, c in t:
            x, y, z = meio(a, b), meio(b, c), meio(c, a)
            nt += [(a, x, z), (b, y, x), (c, z, y), (x, y, z)]
        v, t = np.array(vv), np.array(nt)
    return v, t


@njit(cache=True)
def _h3(i, j, k, s):
    n = (i * 374761393 + j * 668265263 + k * 2147483647 + s * 1274126177) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1103515245) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0


@njit(cache=True)
def ruido3(P, s):
    """Ruído de valor suave, de 0 a 1."""
    out = np.empty(len(P))
    for q in range(len(P)):
        x, y, z = P[q, 0], P[q, 1], P[q, 2]
        i, j, k = int(np.floor(x)), int(np.floor(y)), int(np.floor(z))
        a, b, c = x - i, y - j, z - k
        a, b, c = a * a * a * (a * (a * 6 - 15) + 10), b * b * b * (b * (b * 6 - 15) + 10), c * c * c * (c * (c * 6 - 15) + 10)
        r = 0.0
        for di in range(2):
            for dj in range(2):
                for dk in range(2):
                    w = (a if di else 1 - a) * (b if dj else 1 - b) * (c if dk else 1 - c)
                    r += w * _h3(i + di, j + dj, k + dk, s)
        out[q] = r
    return out


def fbm3(P, s, oit=5, lac=2.03, gan=0.5):
    P = np.asarray(P, float)
    r, a, tot = np.zeros(len(P)), 1.0, 0.0
    for o in range(oit):
        r += a * ruido3(P * lac**o + o * 17.3, s + o)
        tot += a
        a *= gan
    return r / tot


def pedra(seed, tam=0.5, chata=0.62, sub=4, cor=(0.215, 0.195, 0.170), molha=0.0, limo=0.7):
    """[molha]: até que altura (0 a 1) a água escurece a pedra; [limo]: quanto de musgo."""
    g = np.random.default_rng(seed)
    v, t = _esfera(sub)
    # Planos de corte dão faces de rocha; o ruído quebra as quinas.
    for _ in range(9):
        n = _une(g.normal(size=3))
        d = v @ n
        lim = 0.62 + 0.25 * g.random()
        v = v - np.outer(np.maximum(d - lim, 0) * 0.92, n)
    v = v * (0.80 + 0.40 * fbm3(v * 1.6 + 9, seed, 4)[:, None]) * (0.955 + 0.09 * fbm3(v * 9 + 3, seed + 7, 3)[:, None])
    v = v * np.array([1.0 + 0.4 * g.random(), 0.8 + 0.3 * g.random(), chata]) * tam
    v[:, 2] += tam * chata * 0.42
    musgo = np.clip(fbm3(v * 5 / tam, seed + 3, 4) * 2.2 - 1.0, 0, 1)[:, None] * np.clip(v[:, 2:] / tam, 0, 1)
    c = np.array(cor) * (0.72 + 0.56 * fbm3(v * 7 / tam, seed + 11, 4)[:, None])
    c = c * (1 - limo * musgo) + np.array([0.085, 0.125, 0.035]) * limo * musgo
    if molha:
        h = (v[:, 2:] - v[:, 2].min()) / np.ptp(v[:, 2]) + 0.16 * (fbm3(v * 6 / tam, seed + 21, 3)[:, None] - 0.5)
        c = c * (1 - 0.62 * np.clip((molha - h) / 0.10, 0, 1))
    m = Malha()
    m.junta(v, c, tri=t, mat=PEDRA)
    return m.pronta()


if __name__ == "__main__":
    import time

    for nome, f in dict(arvore=lambda: arvore(3), ipe=lambda: ipe(2), araucaria=lambda: araucaria(1), palmeira=lambda: palmeira(1), arbusto=lambda: arbusto(1), capim=lambda: capim(1), alto=lambda: capim_alto(1), taboa=lambda: taboa(1), flor=lambda: florzinhas(1), pedra=lambda: pedra(1)).items():
        t = time.time()
        m = f()
        print(f"{nome:10s} {len(m['v']):7d} vértices {len(m['q']):7d} quads {len(m['t']):6d} tri  {time.time() - t:5.1f} s  alto {m['v'][:, 2].max():.2f}")
