"""Nuvens em volume, para o céu vivo do app.

Cada uma sai com a luz separada: vermelho = quanto recebe de sol, verde = quanto
recebe do céu, alfa = espessura. O app tinge as duas com as cores da hora.
"""
import sys

import cv2
import numpy as np
from numba import njit, prange

from plantas import _h3


@njit(cache=True, fastmath=True)
def _n3(x, y, z, s):
    i, j, k = int(np.floor(x)), int(np.floor(y)), int(np.floor(z))
    a, b, c = x - i, y - j, z - k
    a, b, c = a * a * (3 - 2 * a), b * b * (3 - 2 * b), c * c * (3 - 2 * c)
    r = 0.0
    for di in range(2):
        for dj in range(2):
            for dk in range(2):
                r += (a if di else 1 - a) * (b if dj else 1 - b) * (c if dk else 1 - c) * _h3(i + di, j + dj, k + dk, s)
    return r


@njit(cache=True, fastmath=True)
def _fbm(x, y, z, s, o):
    r, a, t = 0.0, 0.5, 0.0
    for q in range(o):
        r += a * _n3(x, y, z, s + q)
        t += a
        a *= 0.5
        x, y, z = x * 2.03 + 1.7, y * 2.03 + 9.2, z * 2.03 + 3.1
    return r / t


@njit(cache=True, fastmath=True)
def _dens(x, y, z, B, s, o):
    """Densidade num ponto: bolhas sobre uma base plana, corroídas por ruído."""
    m = -1.0
    for i in range(len(B)):
        dx, dy, dz = (x - B[i, 0]) / B[i, 3], (y - B[i, 1]) / B[i, 3], (z - B[i, 2]) / B[i, 3]
        d = 1.0 - np.sqrt(dx * dx + dy * dy + dz * dz)
        if d > m:
            m = d
    if m < -0.55:
        return 0.0
    n = _fbm(x * 3.4, y * 3.4, z * 3.4, s, o)
    f = _fbm(x * 13.0, y * 13.0, z * 13.0, s + 40, 3)
    # Base achatada, com fiapos: o ar quente condensa sempre na mesma altura.
    b = min(max((y + 0.05 + (n - 0.5) * 0.22) * 9.0, 0.0), 1.0)
    v = m * 1.25 + (n - 0.55) * 2.5 + (f - 0.5) * 0.75
    return min(max(v * 1.9, 0.0), 1.0) * b


@njit(parallel=True, cache=True, fastmath=True)
def _rende(w, h, larg, alt, B, s, sol, fundo, sig):
    out = np.zeros((h, w, 3), np.float32)
    n = 72
    dz = 2 * fundo / n
    for j in prange(h):
        y = alt * (1 - (j + 0.5) / h) - 0.18 * alt
        for i in range(w):
            x = larg * ((i + 0.5) / w - 0.5)
            T, L, C = 1.0, 0.0, 0.0
            jit = _h3(i, j, 7, 3)
            for k in range(n):
                z = -fundo + (k + jit) * dz
                d = _dens(x, y, z, B, s, 5)
                if d <= 0.002:
                    continue
                # Caminho até o sol e até o céu acima.
                t = 0.0
                for q in range(7):
                    p = 0.045 * (q + 0.5) * (1 + 0.55 * q)
                    t += _dens(x + sol[0] * p, y + sol[1] * p, z + sol[2] * p, B, s, 3) * 0.045 * (1 + 1.1 * q)
                u = 0.0
                for q in range(3):
                    u += _dens(x, y + 0.10 * (q + 0.6), z, B, s, 2) * 0.10
                # Duas exponenciais: a luz que atravessa e a que se espalha.
                luz = 0.72 * np.exp(-sig * 0.62 * t) + 0.28 * np.exp(-sig * 0.13 * t)
                po = 1 - np.exp(-sig * 1.6 * d * 0.12)  # miolo claro, borda com contorno
                ceu = np.exp(-sig * 0.22 * u) * (0.62 + 0.38 * min(max((y + 0.1) / (alt * 0.7), 0.0), 1.0))
                a = 1 - np.exp(-sig * d * dz)
                L += T * a * luz * (0.55 + 0.45 * po)
                C += T * a * ceu
                T *= 1 - a
                if T < 0.01:
                    break
            A = 1 - T
            out[j, i, 2] = A
            if A > 1e-4:
                out[j, i, 0] = L / A
                out[j, i, 1] = C / A
    return out


def cumulo(seed, w, h, larg, bolhas, sol=(0.45, 0.72, -0.52)):
    """Couve-flor: bolhas grandes, cada uma com filhas menores na parte de cima."""
    g = np.random.default_rng(seed)
    alt = larg * h / w
    B = []
    for i in range(bolhas):
        u = (i + 0.5) / bolhas * 2 - 1 + g.normal() * 0.08
        r = (0.33 - 0.19 * abs(u) ** 1.6) * (0.80 + 0.45 * g.random()) * alt
        c = np.array([u * larg * 0.33, r * 0.42 + g.random() * r * 0.35, g.normal() * 0.14 * alt])
        B.append((*c, r))
        for _ in range(7):
            d = g.normal(size=3) * np.array([1.0, 0.8, 0.8]) + np.array([0, 0.75, -0.25])
            d /= np.linalg.norm(d)
            q = r * (0.42 + 0.22 * g.random())
            e = c + d * r * 0.82
            B.append((*e, q))
            for _ in range(3):
                f = d + g.normal(size=3) * 0.7
                f /= np.linalg.norm(f)
                B.append((*(e + f * q * 0.85), q * 0.48))
    s = np.array(sol, float)
    return _rende(w, h, larg, alt, np.array(B), seed * 13, s / np.linalg.norm(s), alt * 0.55, 17.0)


def _f2(X, Y, s, o=6):
    r, a, t = np.zeros_like(X), 0.5, 0.0
    P = np.stack([X.ravel(), Y.ravel()], 1)
    for q in range(o):
        r += a * _lote(P * 2.03**q + 7.7 * q, s + q).reshape(X.shape)
        t += a
        a *= 0.5
    return r / t


@njit(parallel=True, cache=True)
def _lote(P, s):
    out = np.empty(len(P))
    for i in prange(len(P)):
        out[i] = _n3(P[i, 0], P[i, 1], 0.37, s)
    return out


def cirro(seed, w, h):
    """Véu alto e fino, penteado pelo vento."""
    x, y = np.meshgrid(np.linspace(0, 1, w), np.linspace(0, 1, h))
    e = 0.05 * _f2(x * 3, y * 2, seed + 60, 4)
    fio = _f2(x * 3.2 + y * 1.6, (y + e - 0.16 * np.sin(x * 2.2 + seed)) * 15, seed, 6)
    gr = _f2(x * 2.2 + 4, y * 2.6, seed + 20, 4)
    env = np.clip(1 - (np.abs(x - 0.5) / 0.5) ** 1.8, 0, 1) ** 1.4 * np.clip(1 - (np.abs(y - 0.5) / 0.5) ** 2.0, 0, 1)
    a = np.clip((fio - 0.42) * 2.3, 0, 1) * np.clip((gr - 0.34) * 3, 0, 1) * env * 0.80
    return np.dstack([0.80 + 0.20 * fio, 0.75 + 0.25 * fio, a]).astype(np.float32)


def manto(seed, w, h):
    """Teto de nuvens de chuva; emenda nas laterais."""
    x, y = np.meshgrid(np.arange(w) / w, np.arange(h) / h)
    an = x * 2 * np.pi
    # Ruído num cilindro: a borda direita encontra a esquerda.
    P = np.stack([np.cos(an) * 0.80, np.sin(an) * 0.80, y * 2.1], -1).reshape(-1, 3)

    def f(k, s, o):
        r, a, t = np.zeros(len(P)), 0.5, 0.0
        for q in range(o):
            r += a * _lote3(P * k * 2.03**q + 5.1 * q, s + q)
            t += a
            a *= 0.52
        return (r / t).reshape(h, w)

    b = f(1.6, seed, 7)
    c = f(3.4, seed + 30, 6)
    bojo = np.clip((0.62 * b + 0.38 * c - 0.36) * 3.0, 0, 1)
    gy = cv2.Sobel(cv2.GaussianBlur(bojo.astype(np.float32), (0, 0), 3), cv2.CV_32F, 0, 1, ksize=5)
    gy = gy / (np.abs(gy).max() + 1e-6)
    ceu = np.clip(0.60 + 0.34 * bojo + 0.55 * gy, 0, 1)
    a = np.clip(bojo * 1.35, 0, 1) * np.clip((1 - y) / 0.42, 0, 1) ** 0.8
    return np.dstack([ceu, ceu, a]).astype(np.float32)


@njit(parallel=True, cache=True)
def _lote3(P, s):
    out = np.empty(len(P))
    for i in prange(len(P)):
        out[i] = _n3(P[i, 0], P[i, 1], P[i, 2], s)
    return out


def guarda(nome, im, q=82):
    from PIL import Image

    a = im[..., 2:3]
    rg = im[..., :2]
    # Preenche a cor onde não há nuvem, para a borda não escurecer.
    m = (a > 0.02).astype(np.float32)
    k = (0, 0), 9
    fill = cv2.GaussianBlur(rg * m, *k) / np.maximum(cv2.GaussianBlur(m, *k), 1e-3)[..., None]
    rg = np.where(a > 0.02, rg, np.clip(fill, 0, 1))
    x = np.dstack([rg, np.zeros_like(a), a])
    Image.fromarray((x * 255 + 0.5).clip(0, 255).astype(np.uint8), "RGBA").save(f"{sys.argv[1]}/{nome}.webp", "WEBP", quality=q, method=6, alpha_quality=q + 4, exact=True)


def lua(n=224):
    """Lua cheia como se vê do hemisfério sul: mares, crateras com raios e a
    borda um pouco mais escura. A fase quem recorta é o app."""
    q = 3
    y, x = np.meshgrid(np.linspace(-1, 1, n * q), np.linspace(-1, 1, n * q), indexing="ij")
    r = np.sqrt(x * x + y * y)
    # O mapa é o do norte, de cabeça para baixo.
    X, Y = -x, y
    d1, d2 = _f2(X * 4 + 7, Y * 4 + 3, 80, 5), _f2(X * 4 + 19, Y * 4 + 11, 90, 5)
    U, V = X + 0.30 * (d1 - 0.5), Y + 0.30 * (d2 - 0.5)
    mares = np.zeros_like(X)
    for a, b, ra, rb, f in (
        (-0.28, 0.52, 0.31, 0.28, 1.0), (0.27, 0.46, 0.19, 0.18, 1.0), (0.49, 0.14, 0.23, 0.17, 1.0), (0.81, 0.29, 0.080, 0.105, 0.95), (0.75, -0.08, 0.115, 0.18, 0.8),
        (0.54, -0.27, 0.10, 0.10, 0.8), (0.00, 0.83, 0.42, 0.055, 0.6), (-0.66, 0.22, 0.22, 0.42, 0.85), (-0.58, -0.40, 0.115, 0.11, 0.95), (-0.26, -0.34, 0.21, 0.15, 0.8),
        (-0.38, -0.16, 0.16, 0.12, 0.7), (0.07, 0.23, 0.08, 0.07, 0.6),
    ):
        k = np.sqrt(((U - a) / ra) ** 2 + ((V - b) / rb) ** 2)
        mares += (1 - mares) * f * np.clip((1.42 - k) / 0.72, 0, 1) ** 1.3
    luz = 0.92 - 0.33 * mares * (0.80 + 0.40 * d1) + 0.13 * (_f2(X * 9, Y * 9, 70, 5) - 0.5) + 0.07 * (_f2(X * 26, Y * 26, 75, 4) - 0.5)
    g = np.random.default_rng(4)
    for a, b, t, f in ((-0.13, -0.68, 0.055, 0.30), (-0.33, 0.17, 0.040, 0.22), (-0.60, 0.14, 0.024, 0.20), (-0.67, 0.40, 0.022, 0.24), (0.55, -0.11, 0.018, 0.10), (0.30, -0.53, 0.03, 0.10)):
        k = np.hypot(X - a, Y - b)
        az = np.arctan2(Y - b, X - a)
        raio = 0.5 + 0.5 * np.sin(az * 7 + 3 * np.sin(az * 3 + a * 9) + b * 20)
        luz += f * np.exp(-((k / t) ** 2)) + f * 0.55 * raio * np.exp(-k / (t * 5.5))
    for _ in range(150):
        a, b = g.uniform(-0.9, 0.9, 2)
        if a * a + b * b > 0.8:
            continue
        t = 0.010 + 0.030 * g.random() ** 3
        k = np.hypot(X - a, Y - b) / t
        luz += 0.05 * np.exp(-((k - 1.0) ** 2) * 6) - 0.045 * np.exp(-(k**2) * 1.6)
    luz *= 1 - 0.20 * np.clip(r, 0, 1) ** 4
    cor = np.stack([luz * 1.00, luz * 0.985, luz * 0.925], -1)
    alfa = np.clip((1 - r) * n * q / 2 / 2.2, 0, 1)
    im = np.dstack([np.clip(cor, 0, 1) * alfa[..., None], alfa])
    im = cv2.resize(im.astype(np.float32), (n, n), interpolation=cv2.INTER_AREA)
    im[..., :3] /= np.maximum(im[..., 3:], 1e-3)
    from PIL import Image

    Image.fromarray((np.clip(im, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(f"{sys.argv[1]}/lua.webp", "WEBP", quality=88, method=6)


if __name__ == "__main__":
    guarda("nuvem0", cumulo(3, 900, 380, 3.0, 6))
    guarda("nuvem1", cumulo(8, 820, 400, 2.6, 5))
    guarda("nuvem2", cumulo(14, 1000, 320, 3.7, 8))
    guarda("nuvem3", cumulo(21, 560, 280, 2.3, 4))
    guarda("cirro0", cirro(4, 1000, 300))
    guarda("cirro1", cirro(9, 900, 360))
    guarda("manto", manto(5, 1080, 480), 72)
    lua()
