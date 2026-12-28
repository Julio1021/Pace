"""Acabamento: mistura as luzes de cada render nas horas do dia e dá o traço de pintura.

As cores de cada hora acompanham as do céu do app (lib/ui/world/sky.dart).
"""
import argparse
import os
import sys

import cv2
import numpy as np
import OpenEXR

LUZES = ("domo", "faixa", "brilhoD", "brilhoE", "solD", "solA", "solE", "lua", "nevoa")


def hexa(c):
    c = np.array([int(c[i : i + 2], 16) for i in (0, 2, 4)]) / 255
    return c


def linear(c):
    c = np.asarray(c, float)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def srgb(x):
    x = np.clip(x, 0, 1)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * x ** (1 / 2.4) - 0.055)


# Céu do app em cada hora: alto, meio, horizonte.
CEU = dict(
    noite=("07111D", "0F2A3C", "2A5667"),
    aurora=("28406F", "A8748F", "F7B98C"),
    nascer=("3F74AE", "A4C6D4", "FBE0B4"),
    dia=("2B78B8", "7EBCE2", "E0F0EC"),
    por=("3A4684", "C8737C", "FFBE85"),
    anoitecer=("1B2150", "7C4474", "F08F6E"),
    nublado=("5C7189", "93A6B6", "CBD6DC"),
)

# Quanto (e de que cor) cada luz entra em cada hora, em luz linear.
HORA = dict(
    aurora=dict(exp=1.60, domo=(0.20, 0.25, 0.46), faixa=(0.62, 0.38, 0.40), brilhoD=(1.05, 0.50, 0.28), nevoa=(0.36, 0.27, 0.40), sat=1.10),
    nascer=dict(exp=1.15, domo=(0.26, 0.38, 0.58), faixa=(0.62, 0.52, 0.42), brilhoD=(0.95, 0.62, 0.32), solD=(1.55, 0.98, 0.48), nevoa=(0.42, 0.46, 0.52), sat=1.10),
    dia=dict(exp=1.12, domo=(0.36, 0.52, 0.80), faixa=(0.50, 0.58, 0.64), solA=(1.18, 1.06, 0.86), nevoa=(0.24, 0.42, 0.62), sat=1.12),
    por=dict(exp=1.15, domo=(0.26, 0.26, 0.46), faixa=(0.66, 0.36, 0.34), brilhoE=(1.25, 0.56, 0.24), solE=(1.55, 0.72, 0.26), nevoa=(0.46, 0.26, 0.34), sat=1.12),
    anoitecer=dict(exp=1.25, domo=(0.12, 0.13, 0.32), faixa=(0.34, 0.17, 0.26), brilhoE=(0.95, 0.34, 0.20), nevoa=(0.20, 0.12, 0.24), sat=1.10),
    noite=dict(exp=1.70, domo=(0.045, 0.085, 0.165), faixa=(0.040, 0.085, 0.115), lua=(0.20, 0.29, 0.42), nevoa=(0.035, 0.085, 0.125), sat=1.0),
    nublado=dict(exp=1.75, domo=(0.62, 0.70, 0.80), faixa=(0.50, 0.56, 0.62), nevoa=(0.40, 0.47, 0.54), sat=0.92),
)


def le(pasta):
    """Todas as luzes de um cenário, em float32 (cor já multiplicada pelo alfa)."""
    d = {}
    for n in LUZES:
        p = f"{pasta}/{n}.exr"
        if not os.path.exists(p):
            continue
        c = OpenEXR.File(p, separate_channels=True).channels()
        d[n] = np.stack([c[q].pixels for q in "RGB"], -1).astype(np.float32)
        if "A" in c:
            d["alfa"] = np.clip(c["A"].pixels, 0, 1).astype(np.float32)
    if os.path.exists(f"{pasta}/geo.exr"):
        c = OpenEXR.File(f"{pasta}/geo.exr", separate_channels=True).channels()
        for q in ("z", "d", "agua"):
            d[q] = c[q].pixels.astype(np.float32)
    return d


# Cor do mar de nuvens no vale.
NUVEM = dict(
    aurora=(0.62, 0.44, 0.50), nascer=(0.98, 0.86, 0.72), dia=(0.86, 0.95, 1.04), por=(0.96, 0.62, 0.52),
    anoitecer=(0.36, 0.24, 0.36), noite=(0.070, 0.115, 0.165), nublado=(0.62, 0.68, 0.74),
)
TETO = 2.2


def curva_filme(x):
    """Curva de filme: sombras com cor, luz que não estoura."""
    a, b, c, d, e = 2.51, 0.03, 2.43, 0.59, 0.14
    y = np.clip((x * (a * x + b)) / (x * (c * x + d) + e), 0, 1)
    return y


def monta(d, hora, ajuste=None):
    """Imagem da hora, sRGB sem pré-multiplicar, e o alfa."""
    h = dict(HORA[hora])
    h.update(ajuste or {})
    tot = None
    for n in LUZES:
        if n in h and n in d:
            x = d[n]
            if n in ("solD", "solA", "solE", "lua"):
                # O reflexo do sol na água brilha sem virar mancha branca.
                x = TETO * (1 - np.exp(-x / TETO))
            x = x * np.array(h[n], np.float32)
            if n == "nevoa" and "z" in d and d["z"].min() < -150:
                # Mar de nuvens: branco, da luz do céu, e não azul como o ar.
                k = np.clip((-95 - d["z"]) / 130, 0, 1)[..., None] * np.clip(d["d"] / 900, 0, 1)[..., None]
                x = x * (1 - k) + d[n] * np.array(NUVEM[hora], np.float32) * k
            tot = x if tot is None else tot + x
    a = d["alfa"]
    cor = tot / np.maximum(a, 1e-3)[..., None] * h["exp"]
    cor = np.maximum(cor, 0)
    # Um pouco do brilho passa para os vizinhos dos canais: evita cor chapada.
    y = curva_filme(cor * 0.72)
    l = (y * np.array([0.2126, 0.7152, 0.0722])).sum(-1, keepdims=True)
    y = np.clip(l + (y - l) * h["sat"], 0, 1)
    return srgb(y).astype(np.float32), a


def ceu(hora, larg, alt, horizonte):
    """Céu simples do app, para conferir o conjunto."""
    t, m, b = (hexa(c) for c in CEU[hora])
    y = np.clip(np.arange(alt) / horizonte, 0, 1)
    p = [0, 0.22, 0.62, 1]
    c = [t, t + (m - t) * 0.16, m, b]
    g = np.stack([np.interp(y, p, [k[i] for k in c]) for i in range(3)], -1)
    return np.broadcast_to(g[:, None], (alt, larg, 3)).astype(np.float32)


def pinta(img, raio=4, passos=1, nitidez=8.0):
    """Pincel: filtro de Kuwahara em oito setores, que une as folhas em manchas
    de cor e mantém as bordas."""
    h, w = img.shape[:2]
    out = img
    for _ in range(passos):
        n = 8
        k = 2 * raio + 1
        yy, xx = np.mgrid[-raio : raio + 1, -raio : raio + 1].astype(np.float32)
        rr = np.hypot(xx, yy)
        ang = np.arctan2(yy, xx)
        g = np.exp(-(rr**2) / (2 * (raio * 0.55) ** 2)) * (rr <= raio + 0.3)
        soma, peso = np.zeros_like(out), np.zeros((h, w, 1), np.float32)
        lum2 = out * out
        for s in range(n):
            d = np.angle(np.exp(1j * (ang - s * 2 * np.pi / n)))
            m = g * np.clip(1.15 - np.abs(d) / (np.pi / n) * 0.75, 0, 1)
            m[raio, raio] = g[raio, raio] * 0.5
            m = (m / m.sum()).astype(np.float32)
            med = cv2.filter2D(out, -1, m, borderType=cv2.BORDER_REFLECT)
            var = np.maximum(cv2.filter2D(lum2, -1, m, borderType=cv2.BORDER_REFLECT) - med * med, 0).sum(-1, keepdims=True)
            q = 1.0 / (1.0 + (255.0 * np.sqrt(var)) ** nitidez * 1e-7 ** (nitidez / 8))
            soma += med * q
            peso += q
        out = soma / np.maximum(peso, 1e-12)
    return out


def sobre(fundo, img, a):
    return fundo * (1 - a[..., None]) + img * a[..., None]


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("pasta")
    p.add_argument("saida")
    p.add_argument("--horas", default="aurora,nascer,dia,por,anoitecer,noite,nublado")
    p.add_argument("--horizonte", type=float, default=760 / 2100)
    p.add_argument("--extra", type=float, default=0.42, help="céu acima da imagem, em alturas de horizonte")
    p.add_argument("--raio", type=int, default=0)
    o = p.parse_args(sys.argv[1:])
    d = le(o.pasta)
    cols = []
    for h in o.horas.split(","):
        img, a = monta(d, h)
        if o.raio:
            img = pinta(img, o.raio)
        H, W = a.shape
        hz = int(H * o.horizonte)
        ex = int(hz * o.extra)
        c = ceu(h, W, H + ex, hz + ex)
        c[ex:] = sobre(c[ex:], img, a)
        cols.append(c[: int(hz + ex + W * 1.25)])
        cols.append(np.full((cols[-1].shape[0], 8, 3), 0.5, np.float32))
    s = np.concatenate(cols[:-1], 1)
    cv2.imwrite(o.saida, (s[..., ::-1] * 255 + 0.5).astype(np.uint8))
