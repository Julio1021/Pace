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

# A cor funda do lago em cada hora.
AGUA = dict(noite="071A26", aurora="2B2A48", nascer="24414E", dia="0F4650", por="38273F", anoitecer="1F1833", nublado="0F4650")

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
        for q in ("z", "d", "agua", "campo"):
            if q in c:
                d[q] = c[q].pixels.astype(np.float32)
    return d


# De lado, o sol raso deixa a frente das plantas na sombra: mais luz do céu.
LADO = dict(
    aurora=dict(exp=2.25), nascer=dict(exp=1.42, domo=(0.40, 0.52, 0.72), solD=(2.0, 1.26, 0.62)), dia=dict(exp=1.20),
    por=dict(exp=1.52, domo=(0.38, 0.36, 0.56), solE=(1.9, 0.92, 0.36)), anoitecer=dict(exp=2.1), noite=dict(exp=3.1), nublado=dict(exp=1.65),
)
FRENTE = dict(aurora=dict(exp=1.85), nascer=dict(exp=1.25), anoitecer=dict(exp=1.65), noite=dict(exp=2.35))
# A alameda fecha o céu: com o sol baixo, o chão pede mais luz.
PARQUE = dict(por=dict(exp=1.55, domo=(0.34, 0.33, 0.52)), nascer=dict(exp=1.42, domo=(0.34, 0.45, 0.64)), anoitecer=dict(exp=2.0), aurora=dict(exp=2.1))


# Os lugares novos: no fundo da mata e embaixo das cerejeiras a luz baixa chega menos.
LUGAR = dict(
    cachoeira=dict(aurora=dict(exp=2.7, domo=(0.26, 0.31, 0.50)), nascer=dict(exp=1.55, domo=(0.34, 0.46, 0.66)), por=dict(exp=1.55, domo=(0.33, 0.32, 0.52)), anoitecer=dict(exp=2.8), noite=dict(exp=2.05)),
    cascata=dict(aurora=dict(exp=2.4), nascer=dict(exp=1.50, domo=(0.32, 0.44, 0.64)), por=dict(exp=1.55, domo=(0.33, 0.32, 0.52)), anoitecer=dict(exp=2.4), noite=dict(exp=2.15)),
    cerejeiras=dict(aurora=dict(exp=2.15), nascer=dict(exp=1.60, domo=(0.34, 0.45, 0.64)), por=dict(exp=1.62, domo=(0.34, 0.33, 0.52)), anoitecer=dict(exp=2.15), noite=dict(exp=2.45)),
    patos=dict(aurora=dict(exp=2.0), nascer=dict(exp=1.25), anoitecer=dict(exp=1.9), noite=dict(exp=2.35)),
    lavanda=dict(aurora=dict(exp=2.15), nascer=dict(exp=1.25), anoitecer=dict(exp=2.15), noite=dict(exp=2.35)),
    girassois=dict(aurora=dict(exp=2.25), nascer=dict(exp=1.30), por=dict(exp=1.25), anoitecer=dict(exp=2.25), noite=dict(exp=2.35)),
)


def ajuste(cena, hora):
    if cena in LUGAR:
        return LUGAR[cena].get(hora)
    if cena.startswith(("trilha", "frente", "campo", "regias")):
        return LADO.get(hora)
    return (PARQUE if cena == "parque" else {}).get(hora) or FRENTE.get(hora)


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
    cor = tot / np.maximum(a, 0.10)[..., None] * h["exp"]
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


def enche(img, a):
    """Leva a cor da borda para dentro do transparente: comprime melhor e não deixa halo."""
    m = (a > 0.35).astype(np.float32)
    if m.min() > 0:
        return img
    out, peso = img * m[..., None], m
    acc, tot = out.copy(), peso.copy()
    for s in (2, 6, 18, 60):
        b = cv2.GaussianBlur(out, (0, 0), s)
        p = cv2.GaussianBlur(peso, (0, 0), s)
        k = (tot < 0.5) & (p > 1e-3)
        acc[k] = (b[k] / p[k][:, None])
        tot[k] = 1
    return np.where(m[..., None] > 0, img, acc)


def foco(img, y0):
    """O chão bem perto da câmera sai de foco aos poucos (fica embaixo dos botões)."""
    H = img.shape[0]
    pb = np.stack([img] + [cv2.GaussianBlur(img, (0, 0), s) for s in (0.9, 1.8, 3.0)])
    t = np.clip((np.arange(H) - y0) / (H - y0), 0, 1) * 3
    i = np.minimum(t.astype(int), 2)
    f = (t - i)[:, None, None].astype(np.float32)
    y = np.arange(H)
    return pb[i, y] * (1 - f) + pb[i + 1, y] * f


HORAS = ("aurora", "nascer", "dia", "por", "anoitecer", "noite", "nublado")
QUALIDADE = dict(fundo=78, campo=70, regias=82)


# O que se mexe em cada lugar novo: "queda" (água que cai, com névoa no pé), "mar" (vai e
# vem na areia) ou "campo" (o vento nas flores). Os lagos usam o mapa de água de sempre.
VIVO = dict(cachoeira="queda", cascata="queda", praia="mar", litoral="mar", lavanda="campo", girassois="campo")
MAPA = dict(queda=(540, 1050), mar=(270, 525), campo=(270, 525))
VEL = 160.0  # unidades (1/360 da largura) por segundo que valem 1 no mapa


def ruido(alt, larg, seed, escala=(60, 30), oit=4):
    """Nuvem macia, de 0 a 1."""
    g = np.random.default_rng(seed)
    r, a, tot = np.zeros((alt, larg), np.float32), 1.0, 0.0
    ex, ey = escala
    for _ in range(oit):
        q = g.random((max(int(alt / ey) + 3, 3), max(int(larg / ex) + 3, 3))).astype(np.float32)
        r += a * cv2.resize(q, (larg, alt), interpolation=cv2.INTER_CUBIC)
        tot += a
        a, ex, ey = a * 0.5, ex / 2.1, ey / 2.1
    r /= tot
    return np.clip((r - r.min()) / (r.max() - r.min()), 0, 1)


def agua_viva(pasta, d, tam):
    """Por onde a água corre: força, velocidade na imagem (unidades por segundo) e a
    névoa de cada pé de queda, tudo no tamanho do mapa."""
    from scipy.ndimage import binary_dilation, binary_erosion, gaussian_filter as borra, minimum_filter

    L, A = tam
    e = L // 270
    H, W = d["alfa"].shape
    z = np.load(f"{pasta}/corre.npz")
    x, y = z["x"] / 1080 * L, z["y"] / 2100 * A
    px, py = (z["x"] / 1080 * W).astype(int), (z["y"] / 2100 * H).astype(int)
    k = (px >= 0) & (py >= 0) & (px < W) & (py < H) & (z["k"] > 0.02)
    # Quanto de cada quadradinho do mapa está tapado por uma pedra, uma folha, um barco ou
    # pela ponte, na frente da água mais próxima dali.
    perto = np.full((A, L), 1e9)
    np.minimum.at(perto, (y[k].astype(int).clip(0, A - 1), x[k].astype(int).clip(0, L - 1)), z["d"][k])
    perto = minimum_filter(perto, 4 * e + 1)
    p2 = cv2.resize(perto.astype(np.float32), (W, H), interpolation=cv2.INTER_NEAREST)
    aberto = 1 - cv2.resize(((p2 < 1e8) & (d["d"] < p2 * 0.985 - 0.45)).astype(np.float32), tam, interpolation=cv2.INTER_AREA)
    k[k] &= d["d"][py[k], px[k]] > z["d"][k] * 0.985 - 0.45
    x, y, f, vx, vy = x[k], y[k], z["k"][k], z["vx"][k] / 3, z["vy"][k] / 3
    i, j = np.floor(y).astype(int).clip(0, A - 1), np.floor(x).astype(int).clip(0, L - 1)
    n, F, X, Y = (np.zeros((A, L)) for _ in range(4))
    np.add.at(n, (i, j), 1), np.add.at(F, (i, j), f), np.add.at(X, (i, j), vx * f), np.add.at(Y, (i, j), vy * f)
    # Os vãos entre os pontos se enchem com a média dos vizinhos, cada vez mais de longe, sem
    # passar da borda da água: a rocha ao lado da queda não anda junto com ela.
    forca, vx, vy, falta = np.zeros((A, L)), np.zeros((A, L)), np.zeros((A, L)), np.ones((A, L), bool)
    tem = (n > 0).astype(float)
    for s in (1.1, 2.4, 5.0, 9.0)[: 3 + (e > 1)]:
        t = borra(tem, s)
        r = int(np.ceil(2 * s))
        o = np.hypot(*np.mgrid[-r : r + 1, -r : r + 1]) <= r + 0.3
        q = falta & (t > 0.10) & binary_erosion(binary_dilation(tem > 0, o), o, border_value=1)
        forca[q] = (borra(F, s) / (borra(n, s) + 1e-9))[q]
        fb = borra(F, s) + 1e-9
        vx[q], vy[q] = (borra(X, s) / fb)[q], (borra(Y, s) / fb)[q]
        falta &= ~q
    # Perto de uma folha ou de um barco a água sossega: nada deles é arrastado.
    # Na praia, até a ponta de uma folha conta: ali ela passaria na frente da espuma.
    ini, faixa, volta = (0.45, 0.35, 5) if e > 1 else (0.86, 0.12, 7)
    forca = forca * borra(np.clip((minimum_filter(aberto, volta) - ini) / faixa, 0, 1), 0.8)
    forca = borra(np.clip(forca, 0, 1), 0.7)
    return forca, borra(vx, 3.0 * e), borra(vy, 3.0 * e), folga(forca, 360 / L, cv2.resize(d["d"], tam, interpolation=cv2.INTER_NEAREST)), (z["bruma"] if "bruma" in z else np.zeros((0, 4)))


def folga(forca, unidade, fundo):
    """Quanto a água ainda corre para cima e para baixo de cada ponto (o menor dos dois),
    em unidades: perto da borda e do pé da queda o app encurta o passo. Num degrau, onde a
    distância até quem olha ([fundo]) salta, a conta recomeça: a beira dele fica parada."""
    tem, salto = forca > 0.42, np.zeros(forca.shape, bool)
    salto[1:] = np.abs(np.diff(fundo, axis=0)) > 0.25
    o = np.full(forca.shape, 1e9)
    for q in (1, -1):
        c, v = np.zeros(forca.shape[1]), np.zeros(forca.shape)
        for i in range(len(forca))[::q]:
            v[i] = c = np.where(tem[i], np.where(salto[min(i + (q < 0), len(forca) - 1)], 0, c) + unidade, 0)
        o = np.minimum(o, v)
    return o


def bruma(focos, alt, larg):
    """Névoa em volta do pé da água: [focos] = (x, y, raio, força) em pontos da imagem."""
    m = np.zeros((alt, larg), np.float32)
    e = larg / 1080
    Y, X = np.mgrid[0:alt, 0:larg].astype(np.float32)
    for x, y, r, f in focos:
        a, b = (X - x * e) / (r * e), (Y - y * e) / (r * e)
        # Sobe mais do que se espalha para baixo.
        q = np.hypot(a / 1.25, np.where(b < 0, b / 1.15, b / 0.42))
        m = 1 - (1 - m) * (1 - f * np.exp(-1.6 * q * q))
    return m


def exporta(origem, cena, saida, horas=HORAS):
    from PIL import Image

    d = le(f"{origem}/{cena}")
    tot = 0
    vivo, corre = VIVO.get(cena), None
    if vivo in ("queda", "mar") and os.path.exists(f"{origem}/{cena}/corre.npz"):
        corre = agua_viva(f"{origem}/{cena}", d, MAPA[vivo])
    if vivo == "queda":
        H, W = d["alfa"].shape
        foco_ = bruma(corre[4], H, W)
        nev = foco_ * (0.30 + 0.70 * ruido(H, W, 7, (W / 7, W / 11)))
        branca = cv2.resize(corre[0].astype(np.float32), (W, H)) > 0.7
    for h in horas:
        img, a = monta(d, h, ajuste(cena, h))
        a = np.clip((a - 0.02) / 0.96, 0, 1)
        if vivo == "queda":
            # A névoa tem a cor da própria água branca naquela hora.
            q = img[branca]
            q = q[q.sum(1) > np.percentile(q.sum(1), 70)].mean(0)
            if h == "dia":
                # O ponto mais branco da queda, longe das bordas: dele o app tira a cor da névoa.
                c = cv2.GaussianBlur((img.sum(-1) / 3 * (corre[0].max() > 0) * branca).astype(np.float32), (0, 0), 0.016 * W)
                i, j = np.unravel_index(c.argmax(), c.shape)
                print(f"  água mais branca em ({j / W:.3f}, {i / H:.3f})")
            t = (nev * 0.55)[..., None]
            img = img * (1 - t) + np.clip(q * 1.02, 0, 1) * t
            a = 1 - (1 - a) * (1 - t[..., 0])
        if cena.startswith(("trilha", "frente")):
            if "agua" in d and d["agua"].max() > 0:
                # A boca do riacho se dissolve no lago pintado pelo app.
                ult = np.where((d["agua"] > 0.5).any(1))[0].max()
                k = np.clip((ult - np.arange(len(a))) / 26, 0, 1)[:, None]
                a = np.where(d["agua"] > 0.5, a * k, a)
            img, a = img[:, 22:-22], a[:, 22:-22]
        elif cena == "gramado":
            img, a = foco(img, 1240)[440:1700], a[440:1700]
        elif cena == "regias":
            # Só a faixa em que elas estão, no tamanho em que aparecem.
            m = cv2.resize(np.dstack([img * a[..., None], a])[70:350], (896, 196), interpolation=cv2.INTER_AREA)
            # A sombra delas na água vem junto, macia e um pouco abaixo.
            som = cv2.GaussianBlur(np.roll(m[..., 3], 7, 0), (0, 0), 5) * 0.52 * (1 - m[..., 3])
            a = m[..., 3] + som
            img = (m[..., :3] + hexa(AGUA[h]) * 0.22 * som[..., None]) / np.maximum(a, 1e-3)[..., None]
        elif cena not in ("campo", "fundo"):
            img = foco(img, 1240 * img.shape[0] // 2100)
        img = enche(img, a)
        x = (np.dstack([img, a[..., None]]) * 255 + 0.5).clip(0, 255).astype(np.uint8)
        p = f"{saida}/{cena}_{h}.webp"
        Image.fromarray(x, "RGBA").save(p, "WEBP", quality=QUALIDADE.get(cena, 72), method=6, alpha_quality=84, exact=True)
        tot += os.path.getsize(p)
    # Onde a imagem ondula: água, ou o mar de nuvens no vale.
    if cena in ("lago", "parque", "estrada", "serra", "patos", "cerejeiras"):
        m = d["agua"] if cena != "serra" else np.clip((-70 - d["z"]) / 60, 0, 1) * np.clip((-d["z"] < 900), 0, 1) * (d["d"] < 5200)
        m = cv2.resize(cv2.GaussianBlur((m * d["alfa"]).astype(np.float32), (0, 0), 2.0), (270, int(m.shape[0] / 4)), interpolation=cv2.INTER_AREA)
        x = np.zeros((*m.shape, 4), np.uint8)
        x[..., 3] = (m * 255).clip(0, 255)
        Image.fromarray(x, "RGBA").save(f"{saida}/{cena}_mapa.webp", "WEBP", lossless=True, method=6, exact=True)
    if vivo:
        L, A = MAPA[vivo]
        agua = cv2.resize(cv2.GaussianBlur((d["agua"] * d["alfa"]).astype(np.float32), (0, 0), 2.0), (L, A), interpolation=cv2.INTER_AREA) if vivo != "campo" else np.zeros((A, L))
        x = np.zeros((A, L * 2, 3), np.float32)
        x[:, L:, :2] = 0.5
        x[:, :L, 0] = agua
        if corre is not None:
            x[:, :L, 1] = corre[0]
            for q in (0, 1):
                x[:, L:, q] = 0.5 + np.clip(corre[1 + q] / VEL, -1, 1) / 2 * (corre[0] > 0.004)
            x[:, L:, 2] = np.clip(corre[3] / 64, 0, 1)
        if vivo == "queda":
            x[:, :L, 2] = bruma(corre[4], A, L)
        if vivo == "campo":
            x[:, :L, 2] = cv2.resize(cv2.GaussianBlur(d["campo"].astype(np.float32), (0, 0), 1.5), (L, A), interpolation=cv2.INTER_AREA)
        Image.fromarray((x * 255 + 0.5).clip(0, 255).astype(np.uint8), "RGB").save(f"{saida}/{cena}_vivo.webp", "WEBP", lossless=True, method=6)
    print(f"{cena}: {tot / 1024:.0f} KB")


GRADE = 24  # quadradinhos na largura da imagem


def trechos(saida, dart):
    """Escreve em [dart] os retângulos de cada imagem que se mexem, tirados do mapa: o app só
    pinta ali, e o resto da tela não custa nada."""
    from PIL import Image

    linhas = []
    for cena in sorted(VIVO):
        m = np.array(Image.open(f"{saida}/{cena}_vivo.webp").convert("RGB")).astype(int)
        A, L = m.shape[0], m.shape[1] // 2
        # Um ponto de folga: entre dois pontos do mapa, o app usa a média deles.
        m = cv2.dilate((m[:, :L].max(-1) > 1).astype(np.uint8), np.ones((3, 3), np.uint8)) > 0
        k = L / GRADE
        q = int(np.ceil(A / k))
        abertos, prontos = {}, []
        for j in range(q + 1):
            cheio = [j < q and m[int(j * k) : int(np.ceil((j + 1) * k)), int(i * k) : int(np.ceil((i + 1) * k))].any() for i in range(GRADE)]
            faixas, i = set(), 0
            while i < GRADE:
                if cheio[i]:
                    f = i
                    while f + 1 < GRADE and (cheio[f + 1] or (f + 2 < GRADE and cheio[f + 2])):
                        f += 1
                    faixas.add((i, f + 1))
                    i = f
                i += 1
            for f in [f for f in abertos if f not in faixas]:
                prontos.append((f[0], abertos.pop(f), f[1], j))
            for f in faixas:
                abertos.setdefault(f, j)
        prontos.sort(key=lambda r: (r[1], r[0]))
        area = sum((c - a) * (d - b) for a, b, c, d in prontos) / GRADE / q
        print(f"{cena}: {len(prontos)} trechos, {area:.0%} da imagem")
        linhas.append(f"  '{cena}': [" + ", ".join(str(v) for r in prontos for v in r) + "],")
    with open(dart, "w") as f:
        f.write("// Gerado por tool/cenarios/acabamento.py a partir dos mapas *_vivo.webp: não mude à mão.\n\n")
        f.write("/// Trechos de cada paisagem em que há o que mexer: esquerda, alto, direita e pé, em\n")
        f.write(f"/// quadradinhos de 1/$aliveGrid da largura da imagem.\nconst aliveGrid = {GRADE};\n")
        f.write("const aliveParts = <String, List<int>>{\n" + "\n".join(linhas) + "\n};\n")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description="Exporta as imagens do app: python acabamento.py <pasta dos EXR> <assets/cenas> [cena ...]")
    p.add_argument("origem")
    p.add_argument("saida")
    p.add_argument("cenas", nargs="*")
    o = p.parse_args(sys.argv[1:])
    os.makedirs(o.saida, exist_ok=True)
    for c in o.cenas or sorted(x for x in os.listdir(o.origem) if os.path.isdir(f"{o.origem}/{x}") and not x.startswith(".")):
        exporta(o.origem, c, o.saida)
    if all(os.path.exists(f"{o.saida}/{c}_vivo.webp") for c in VIVO):
        trechos(o.saida, f"{o.saida}/../../lib/ui/world/alive.dart")
