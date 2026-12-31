"""Relevo: serra com erosão, morros de mata, margem de lago e trilha."""
import numpy as np
from numba import njit
from scipy.ndimage import distance_transform_edt, gaussian_filter


@njit(cache=True)
def _h(i, j, s):
    n = (i * 374761393 + j * 668265263 + s * 1274126177) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1103515245) & 0xFFFFFFFF
    n = ((n ^ (n >> 16)) * 69069) & 0xFFFFFFFF
    return ((n ^ (n >> 15)) & 0xFFFFFF) / 16777215.0


@njit(cache=True)
def _grad(x, y, s):
    """Ruído de gradiente (Perlin), de -1 a 1."""
    i, j = int(np.floor(x)), int(np.floor(y))
    a, b = x - i, y - j
    u, v = a * a * a * (a * (a * 6 - 15) + 10), b * b * b * (b * (b * 6 - 15) + 10)
    r = 0.0
    for di in range(2):
        for dj in range(2):
            t = _h(i + di, j + dj, s) * 6.283185307
            d = np.cos(t) * (a - di) + np.sin(t) * (b - dj)
            r += d * (u if di else 1 - u) * (v if dj else 1 - v)
    return r * 1.45


@njit(cache=True)
def _fbm(X, Y, s, oit, gan, lac, crista):
    out = np.empty(X.size)
    x, y = X.ravel(), Y.ravel()
    for q in range(x.size):
        a, f, r, peso, tot = 1.0, 1.0, 0.0, 1.0, 0.0
        for o in range(oit):
            n = _grad(x[q] * f + 13.7 * o, y[q] * f - 7.1 * o, s + o)
            if crista:
                n = (1 - abs(n)) ** 2
                r += a * n * peso
                peso = min(1.0, max(0.0, n * 1.6))
            else:
                r += a * n
            tot += a
            a *= gan
            f *= lac
        out[q] = r / tot
    return out


def fbm(X, Y, s=0, oit=6, gan=0.5, lac=2.03):
    X, Y = np.broadcast_arrays(np.asarray(X, float), np.asarray(Y, float))
    return _fbm(X, Y, s, oit, gan, lac, False).reshape(X.shape)


def crista(X, Y, s=0, oit=7, gan=0.5, lac=2.03):
    X, Y = np.broadcast_arrays(np.asarray(X, float), np.asarray(Y, float))
    return _fbm(X, Y, s, oit, gan, lac, True).reshape(X.shape)


@njit(cache=True)
def _copas(X, Y, passo, s):
    """Topo arredondado das árvores mais próximas (0 a 1) e o tom de cada uma."""
    out, tom = np.empty(X.size), np.empty(X.size)
    x, y = X.ravel() / passo, Y.ravel() / passo
    for q in range(x.size):
        i, j = int(np.floor(x[q])), int(np.floor(y[q]))
        m, c = 0.0, 0.5
        for a in range(i - 1, i + 2):
            for b in range(j - 1, j + 2):
                px, py = a + 0.15 + 0.7 * _h(a, b, s), b + 0.15 + 0.7 * _h(a, b, s + 9)
                r = 0.62 + 0.34 * _h(a, b, s + 21)
                d = ((x[q] - px) ** 2 + (y[q] - py) ** 2) / (r * r)
                if d < 1:
                    h = np.sqrt(1 - d) * (0.7 + 0.5 * _h(a, b, s + 33))
                    if h > m:
                        m, c = h, _h(a, b, s + 47)
        out[q], tom[q] = m, c
    return out, tom


def copas(X, Y, passo, s=0):
    a, b = _copas(np.asarray(X, float), np.asarray(Y, float), passo, s)
    return a.reshape(X.shape), b.reshape(X.shape)


@njit(cache=True)
def erode(H, gotas, seed, cel, forca=1.0):
    """Erosão por gotas de chuva: abre vales e afia as cristas."""
    np.random.seed(seed)
    ny, nx = H.shape
    for _ in range(gotas):
        x, y = np.random.rand() * (nx - 3) + 1, np.random.rand() * (ny - 3) + 1
        dx = dy = 0.0
        v, agua, sed = 1.0, 1.0, 0.0
        for _ in range(64):
            i, j = int(y), int(x)
            fx, fy = x - j, y - i
            h00, h01, h10, h11 = H[i, j], H[i, j + 1], H[i + 1, j], H[i + 1, j + 1]
            gx = (h01 - h00) * (1 - fy) + (h11 - h10) * fy
            gy = (h10 - h00) * (1 - fx) + (h11 - h01) * fx
            h = h00 * (1 - fx) * (1 - fy) + h01 * fx * (1 - fy) + h10 * (1 - fx) * fy + h11 * fx * fy
            dx, dy = dx * 0.08 - gx * 0.92, dy * 0.08 - gy * 0.92
            m = np.sqrt(dx * dx + dy * dy)
            if m < 1e-9:
                break
            dx, dy = dx / m, dy / m
            x2, y2 = x + dx, y + dy
            if x2 < 1 or y2 < 1 or x2 >= nx - 2 or y2 >= ny - 2:
                break
            a, b = int(y2), int(x2)
            f2, g2 = x2 - b, y2 - a
            h2 = H[a, b] * (1 - f2) * (1 - g2) + H[a, b + 1] * f2 * (1 - g2) + H[a + 1, b] * (1 - f2) * g2 + H[a + 1, b + 1] * f2 * g2
            dh = h2 - h
            cap = max(-dh, 0.004 * cel) * v * agua * 5.0
            if sed > cap or dh > 0:
                q = min(dh, sed) if dh > 0 else (sed - cap) * 0.30
                sed -= q
            else:
                q = -min((cap - sed) * 0.32 * forca, -dh)
                sed -= q
            H[i, j] += q * (1 - fx) * (1 - fy)
            H[i, j + 1] += q * fx * (1 - fy)
            H[i + 1, j] += q * (1 - fx) * fy
            H[i + 1, j + 1] += q * fx * fy
            v = min(np.sqrt(max(v * v + max(-dh, 0.0) / cel * 6, 0.02)), 4.0)
            agua *= 0.985
            x, y = x2, y2
    return H


def serra(dist, larg, fundo, alto, seed, nx=1400, ny=420, perfil=None, rocha=0.5, gotas=0.55, dente=0.5):
    """Uma linha de serra a [dist] metros, com [larg] de largura e [fundo] de
    profundidade. [dente] afia a crista em agulhas de pedra."""
    x = np.linspace(-larg / 2, larg / 2, nx)
    y = np.linspace(0, fundo, ny)
    X, Y = np.meshgrid(x, y)
    e = alto * 2.3
    wx, wy = fbm(X / e, Y / e, seed + 50, 4), fbm(X / e, Y / e, seed + 60, 4)
    r = crista(X / e + 0.30 * wx + seed, Y / e + 0.30 * wy, seed, 8, 0.50)
    r = np.clip((r - np.percentile(r, 1)) / (np.percentile(r, 99.5) - np.percentile(r, 1)), 0, 1.15)
    # Sobe da frente para trás; a crista principal corre a 3/4 do fundo.
    t = np.clip(Y / fundo, 0, 1)
    onde = 0.74 + 0.10 * fbm(X / (alto * 3.0), Y * 0 + 1.7, seed + 15, 3)
    env = np.where(t < onde, (t / onde) ** 1.25, np.clip(1 - (np.maximum(t - onde, 0) / (1.08 - onde)) ** 1.6, 0, 1))
    big = 0.80 + 0.42 * fbm(X / (alto * 3.4) + 3.3, Y * 0 + 0.7, seed + 5, 3)
    if perfil is not None:
        px, ph = np.array(perfil).T
        big = big * np.interp(x / larg + 0.5, px, ph)[None, :]
    H = env * big * alto * (0.52 + 0.48 * r)
    # Agulhas: só lá em cima.
    ag = crista(X / (alto * 0.30) + 5, Y / (alto * 0.42), seed + 31, 5, 0.55)
    H = H + dente * alto * 0.20 * (ag - 0.45) * np.clip((env * big - 0.72) * 3.2, 0, 1)
    H = np.maximum(H, 0)
    cel = x[1] - x[0]
    H = erode(H, int(nx * ny * gotas), seed, cel, 0.35)
    H = 0.8 * H + 0.2 * gaussian_filter(H, 0.7)
    gy, gx = np.gradient(H, y[1] - y[0], cel)
    ang = np.hypot(gx, gy)
    n = fbm(X / 260, Y / 260, seed + 9, 5)
    alt = H / alto
    verde = np.array([0.024, 0.056, 0.022]) * (1 + 0.35 * n[..., None])
    campo = np.array([0.080, 0.098, 0.040])
    pedra = np.array([0.165, 0.152, 0.140]) * (1 + 0.35 * n[..., None])
    kc = np.clip((alt - 0.60 + 0.25 * n) * 5, 0, 1)[..., None] * 0.75
    kp = np.clip((ang - 0.95 + 0.45 * n + 1.1 * (alt - 0.62)) * 2.4, 0, 1)[..., None] * rocha
    cor = verde * (1 - kc) + campo * kc
    cor = cor * (1 - kp) + pedra * kp
    return x, y + dist, H, cor


def paredao(x, z, seed, camada=2.6, recuo=0.62, musgo=0.5):
    """Parede de pedra vista de frente, em camadas que recuam para o alto. Devolve
    quanto cada ponto recua (m), a cor e onde há beiral (0 a 1)."""
    X, Z = np.meshgrid(x, z)
    w = 1.7 * fbm(X / 8.5, Z / 6.5, seed, 4) + 0.55 * fbm(X / 2.4, Z / 2.4, seed + 3, 4)
    c = (Z + w) / camada
    i, f = np.floor(c), c - np.floor(c)
    Y = (i + suave(0.66, 1.0, f)) * recuo
    Y = Y - 1.35 * fbm(X / 3.6, Z / 3.0, seed + 7, 6, 0.52)
    Y = Y + 0.62 * (crista(X / 2.6, Z / 5.2, seed + 11, 5) - 0.5) ** 2 * 2.2
    Y = Y + 0.10 * fbm(X / 0.55, Z / 0.45, seed + 13, 4)
    dz = np.gradient(Y, z[1] - z[0], axis=0)
    beiral = suave(0.75, 1.9, gaussian_filter(dz, 1.2))
    n, n2 = fbm(X / 2.6, Z / 2.6, seed + 17, 5), fbm(X / 0.42, Z / 5.5, seed + 19, 4)
    cor = np.array([0.150, 0.134, 0.116]) * (1 + 0.55 * n[..., None])
    oc = np.clip(fbm(X / 4.4, Z / 3.6, seed + 23, 4) * 1.8, 0, 1)[..., None] * 0.55
    cor = cor * (1 - oc) + np.array([0.215, 0.150, 0.088]) * oc
    cor = cor * (1 - 0.50 * np.clip(n2 * 1.9 + 0.05, 0, 1))[..., None]  # lágrimas de água
    k = np.clip(beiral * 1.3 + 1.5 * fbm(X / 1.7, Z / 1.5, seed + 29, 5) - 0.42 + musgo * 0.45, 0, 1)[..., None] * 0.86
    cor = cor * (1 - k) + np.array([0.052, 0.088, 0.020]) * (1 + 0.5 * n[..., None]) * k
    return Y, cor, beiral


@njit(cache=True)
def _verte(cobre, cai):
    """Quanto de água chega a cada queda: a que passa pela borda do patamar de cima."""
    ny, nx = cobre.shape
    W = np.zeros((ny, nx))
    for j in range(nx):
        w = cobre[ny - 1, j]
        for i in range(ny - 1, -1, -1):
            if cai[i, j] < 0.25:
                w = 0.80 * w + 0.20 * cobre[i, j]
            W[i, j] = w
    return W


@njit(cache=True)
def _espuma_abaixo(F, k):
    """A espuma de cada queda segue rio abaixo e some aos poucos."""
    ny, nx = F.shape
    E = F.copy()
    for i in range(ny - 2, -1, -1):
        for j in range(1, nx - 1):
            v = (0.2 * E[i + 1, j - 1] + 0.6 * E[i + 1, j] + 0.2 * E[i + 1, j + 1]) * k
            if v > E[i, j]:
                E[i, j] = v
    return E


def cascata(x, y, passos, quebra, meio, meia, seed, blocos=0.62):
    """Rio que desce uma escada irregular de pedra, de trás (y grande) para a frente.
    Devolve a pedra, a superfície da água, quanto ela cai (0 a 1), quanto há de água
    branca e o nível de cada ponto."""
    X, Y = np.meshgrid(x, y)
    cel = y[1] - y[0]
    q = Y + 2.7 * fbm(X / 6.0, Y / 9.0, seed, 3) + 1.35 * fbm(X / 2.1, Y / 3.0, seed + 1, 4) + 0.35 * fbm(X / 0.8, Y / 0.9, seed + 2, 3)
    larg = 0.26 + 1.15 * np.clip(fbm(X / 3.1, Y / 4.0, seed + 3, 3) + 0.18, 0, 1)
    S = np.zeros_like(X)
    for k, (h, b) in enumerate(zip(passos, quebra)):
        # Cada degrau tem altura própria ao longo dele: onde um baixa, o outro sobe.
        jeito = 0.62 * fbm(X / 4.2, X * 0 + 9.1 * k, seed + 5, 3)
        tilt = (0.10, -0.13, 0.07, -0.09, 0.12, 0.02)[k % 6]
        S = S + h * (1 + jeito) * suave(-larg, larg * 0.6, q - b - tilt * (X - meio(b)))
    S = S + 0.016 * np.maximum(Y - quebra[0], 0)
    c, tom = copas(X, Y, 2.3, seed + 7)
    c2, tom2 = copas(X + 11, Y - 5, 1.15, seed + 8)
    dentro = np.abs(X - meio(Y)) / meia(Y)
    bloco = np.where(tom < 0.30, c * 1.15, 0) + np.where(tom2 < 0.26, c2 * 0.62, 0)
    pedra = S + blocos * bloco * (0.55 + 0.75 * np.clip(dentro, 0, 1.2)) + 0.17 * fbm(X / 0.85, Y / 0.85, seed + 9, 5) + 0.85 * np.maximum(dentro - 0.80, 0) ** 1.2 * 3.0 - 0.10
    gy = np.gradient(gaussian_filter(S, 1.0), cel, axis=0)
    cai = suave(0.40, 1.25, gy)
    # A água passa onde a pedra da borda é baixa; o resto do degrau fica seco.
    alto = pedra - S
    cobre = np.clip((0.13 - alto) / 0.22, 0, 1) * (1 - suave(0.74, 1.02, dentro + 0.16 * fbm(X / 1.6, Y / 1.6, seed + 13, 3)))
    D = np.clip(gaussian_filter(_verte(cobre, cai), (1.0, 1.8)) * 1.25 - 0.10, 0, 1)
    dens = np.clip(0.86 * D**0.65, 0, 0.90)
    branca = dens * cai
    solta = _espuma_abaixo(branca, float(np.exp(-cel / 0.95)))
    branca = np.maximum(branca, solta * 0.86 * (1 - cai * 0.3))
    agua = S + 0.055 + 0.06 * D * cai + 0.05 * solta * fbm(X / 0.5, Y / 0.5, seed + 12, 4)
    # Fora do leito, e no poço em que o rio chega, a superfície some para baixo.
    agua = agua - 1.6 * np.maximum(dentro - 0.98, 0) - 0.5 * suave(0.10, 0.0, S)
    # O leito mergulha no barranco dos dois lados.
    pedra = pedra - 5.0 * np.maximum(dentro - 1.10, 0)
    pedra = pedra - 1.5 * suave(0.10, 0.0, S) * suave(0.2, 1.4, gaussian_filter((S < 0.05).astype(float), 1.0) * 1.5)
    return dict(pedra=pedra, agua=agua, cai=cai, branca=branca, nivel=S, gotas=D, dentro=dentro)


def morros(x0, x1, y0, y1, alto, seed, nx=1500, ny=420, copa=7.0, ipes=0.0):
    """Morros cobertos de mata, com o topo de cada árvore."""
    x = np.linspace(x0, x1, nx)
    y = y0 * (y1 / y0) ** np.linspace(0, 1, ny)
    X, Y = np.meshgrid(x, y)
    e = alto * 5.5
    b = 0.5 + 0.75 * fbm(X / e + seed, Y / e, seed, 4, 0.45)
    t = np.clip((Y - y0) / (y1 - y0), 0, 1)
    base = alto * np.clip(b, 0, 2) * np.sin(np.clip(t * 1.3, 0, 1) * np.pi / 2)
    c, tom = copas(X, Y, copa, seed)
    c2, tom2 = copas(X + 31, Y - 17, copa * 0.55, seed + 5)
    topo = np.maximum(c * copa * 1.15, c2 * copa * 0.72)
    tt = np.where(c * 1.15 > c2 * 0.72, tom, tom2)
    H = base + topo
    esc = np.array([0.020, 0.050, 0.018])
    cla = np.array([0.075, 0.125, 0.030])
    cor = esc + (cla - esc) * (tt**1.6)[..., None]
    cor = cor * (0.40 + 0.75 * np.clip(np.maximum(c, c2), 0, 1))[..., None]
    if ipes > 0:
        k = tt > 1 - ipes
        cor[k] = np.array([0.72, 0.44, 0.03]) * 0.8
        k = (tt < ipes * 0.8) & (c > 0.05)
        cor[k] = np.array([0.42, 0.13, 0.34]) * 0.8
    return x, y, H, cor


def margem(terra, cel):
    """Distância até a margem: positiva em terra, negativa na água."""
    return (distance_transform_edt(terra) - distance_transform_edt(~terra)) * cel


def perto_da_curva(X, Y, pts):
    """Distância até uma curva e a posição (0 a 1) ao longo dela."""
    pts = np.asarray(pts, float)
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))])
    return _perto(X.ravel(), Y.ravel(), pts, s / s[-1], X.shape)


@njit(cache=True)
def _perto_n(x, y, P, s):
    d, u = np.empty(len(x)), np.empty(len(x))
    for q in range(len(x)):
        m, um = 1e18, 0.0
        for i in range(len(P) - 1):
            ax, ay = P[i, 0], P[i, 1]
            bx, by = P[i + 1, 0] - ax, P[i + 1, 1] - ay
            t = ((x[q] - ax) * bx + (y[q] - ay) * by) / (bx * bx + by * by)
            t = min(1.0, max(0.0, t))
            e = (x[q] - ax - t * bx) ** 2 + (y[q] - ay - t * by) ** 2
            if e < m:
                m, um = e, s[i] + (s[i + 1] - s[i]) * t
        d[q], u[q] = np.sqrt(m), um
    return d, u


def _perto(x, y, P, s, forma):
    d, u = _perto_n(x, y, P, s)
    return d.reshape(forma), u.reshape(forma)


def curva(pts, n=160):
    """Curva suave (Catmull-Rom) pelos pontos."""
    P = np.asarray(pts, float)
    P = np.concatenate([[2 * P[0] - P[1]], P, [2 * P[-1] - P[-2]]])
    out = []
    k = len(P) - 3
    for t in np.linspace(0, k, n, endpoint=True):
        i = min(int(t), k - 1)
        u = t - i
        a, b, c, d = P[i], P[i + 1], P[i + 2], P[i + 3]
        out.append(0.5 * (2 * b + (c - a) * u + (2 * a - 5 * b + 4 * c - d) * u**2 + (3 * b - a - 3 * c + d) * u**3))
    return np.array(out)


def suave(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


class Campo:
    """Amostra uma grade regular em pontos quaisquer (bilinear)."""

    def __init__(self, x, y, z):
        self.x0, self.y0, self.dx, self.dy, self.z = x[0], y[0], x[1] - x[0], y[1] - y[0], z

    def __call__(self, px, py):
        from scipy.ndimage import map_coordinates

        px, py = np.asarray(px, float), np.asarray(py, float)
        r = map_coordinates(self.z, [np.atleast_1d((py - self.y0) / self.dy), np.atleast_1d((px - self.x0) / self.dx)], order=1, mode="nearest")
        return r if px.ndim else float(r[0])
