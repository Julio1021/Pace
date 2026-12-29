"""Prepara as ondas do lago que segue atrás do vidro translúcido (shaders/agua.frag).

    python3 tool/cenarios/ondas.py assets/cenas/ondas.webp

À esquerda, um azulejo de 256 x 256 sem emenda, feito de ondas de verdade (um espectro de
vento sorteado e somado): a inclinação da água para os lados (R) e para quem olha (G), e a
altura (B). À direita, o ruído de 64 x 64 que o lago usa junto da margem. Cada um tem uma
volta de folga em volta, porque a placa de vídeo mistura os pontos vizinhos.
"""
import math
import sys

import numpy as np
from PIL import Image

N = 256


def campo(seed, longo, curto, lado):
    """Altura e inclinações de um pedaço de água que se repete sem emenda. Ondas entre N /
    [curto] e N / [longo] pontos; [lado] deita as cristas."""
    r = np.random.default_rng(seed)
    f = np.fft.fftfreq(N) * N
    kx, ky = np.meshgrid(f, f)
    k = np.hypot(kx, ky)
    k[0, 0] = 1
    p = np.exp(-((longo / k) ** 2)) / k**3.4 * np.exp(-((k / curto) ** 2)) * ((np.abs(ky) / k) ** lado + 0.02)
    p[0, 0] = 0
    h = np.fft.ifft2((r.normal(size=(N, N)) + 1j * r.normal(size=(N, N))) * np.sqrt(p)).real
    t = np.fft.fft2(h)
    sx, sy = np.fft.ifft2(1j * kx * t).real, np.fft.ifft2(1j * ky * t).real
    return h / h.std(), sx / sy.std(), sy / sy.std()


def folga(a):
    return np.pad(a, ((1, 1), (1, 1), (0, 0)), mode="wrap")


def hash01(i):
    """O mesmo número sorteado de lib/ui/world/noise.dart."""
    v = math.sin(i * 127.1 + 11.7) * 43758.5453
    return v - math.floor(v)


def main(saida):
    h, sx, sy = campo(7, 3.2, 26, 5)
    dentro = lambda v, m: np.clip(0.5 + 0.5 * v / m, 0, 1)
    ondas = folga(np.stack([dentro(sx, 2.2), dentro(sy, 3.6), dentro(h, 3.2)], -1))
    grao = folga(np.repeat(np.array([[hash01(y * 64 + x) for x in range(64)] for y in range(64)])[..., None], 3, -1))
    folha = np.zeros((N + 2, N + 2 + 66, 3))
    folha[:, : N + 2] = ondas
    folha[:66, N + 2 :] = grao
    Image.fromarray((folha * 255 + 0.5).astype(np.uint8)).save(saida, lossless=True, quality=100, method=6, exact=True)


if __name__ == "__main__":
    main(sys.argv[1])
