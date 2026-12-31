"""Mais lugares do PACE: cachoeiras, lagos com patos, cerejeiras, lavanda, praia e as
estradas do girassol e do litoral. Usa as peças de cenas.py."""
import math

import bpy
import numpy as np

import estudio as E
import plantas as P
import relevo as R
from cenas import AZUL, EIXO, Terreno, _agua_plano, _bosque, _caixa, _cerca, _flora, _hortensia, _longe, _moitas, _nuvem, _outra_margem, _pastos, _pista, _serras, banco, canoa, capivara, garca

# ---------------------------------------------------------------------------
# Peças da mata e da água que cai
# ---------------------------------------------------------------------------


class Parede:
    """Paredão de pedra: a malha, e as contas para a água e as plantas."""

    def __init__(self, x, z, onde, topo, seed, musgo=0.5, **k):
        """[onde](x): a que distância ele fica; [topo](x): a altura dele."""
        Y, cor, bei = R.paredao(x, z, seed, musgo=musgo, **k)
        self.y0 = onde(x)
        Y = Y + self.y0[None]
        self.x, self.z, self.topo = x, z, topo
        self.campo, self.beiral = R.Campo(x, z, Y), R.Campo(x, z, bei)
        self.Y, self.cor = Y, cor

    def monta(self, molhado=None):
        """Põe a parede na cena, cortada na altura do topo."""
        x, z, Y, cor = self.x, self.z, self.Y, self.cor
        T = self.topo(x)[None]
        X, Z = np.meshgrid(x, z)
        # Acima do topo a pedra deita para trás, em vez de seguir subindo.
        passa = np.maximum(Z - T, 0)
        ZZ, YY = np.minimum(Z, T) + 0.12 * passa, Y + passa * 2.2
        m = np.zeros_like(Z) if molhado is None else molhado(X, Z)
        cor = cor * (1 - 0.55 * m[..., None])
        d = E.grade(x, z, YY, cor)
        d["v"] = np.stack([X, YY, ZZ], -1).reshape(-1, 3)
        E.objeto("parede", E.malha("parede", d, ["rocha"], suave=True, extra=dict(molhado=("FLOAT", m))))

    def __call__(self, x, z):
        return self.campo(x, z)


def queda(par, xc, z0, z1, l0, l1, seed, camadas=5, torto=0.30, salto=0.55, denso=0.72, vel=5.5, nome="queda", foge=0.10):
    """Véu d'água descendo pela parede [par], de z0 a z1, com largura de l0 a l1."""
    nu, nv = 110, 300
    v, u = np.linspace(0, 1, nv), np.linspace(-1, 1, nu)
    z = z0 + (z1 - z0) * v
    alto = z0 - z1
    larg = l0 + (l1 - l0) * v**0.8
    meio = xc + torto * R.fbm(z / 4.0, z * 0 + seed, seed + 1, 3) - torto * R.fbm(np.array([z0 / 4.0]), np.array([float(seed)]), seed + 1, 3)[0]
    U, Z = np.meshgrid(u, z)
    X = meio[:, None] + U * larg[:, None] / 2 * (1 + 0.16 * R.fbm(U * 1.3 + seed, Z / 3.1, seed + 2, 3))
    pedra = par(X.ravel(), Z.ravel()).reshape(X.shape)
    dz = alto / (nv - 1)
    Y = pedra - 0.05
    Y[0] = pedra[0] - 0.10
    for i in range(1, nv):  # a água só volta para a pedra devagar
        Y[i] = np.minimum(pedra[i] - 0.05, Y[i - 1] + foge * dz)
    Y = Y - salto * np.sqrt(np.clip(v * 3.0, 0, 1))[:, None] * (1 - np.abs(U) ** 3 * 0.5)
    for c in range(camadas):
        f = c / max(camadas - 1, 1)
        dy = 0.035 + 0.20 * f * np.sqrt(v)[:, None] + 0.10 * R.fbm(X * 1.7 + 5 * c, Z / 2.4, seed + 10 + c, 4) * np.sqrt(v)[:, None]
        dens = denso * (1.0 - 0.42 * f) * np.clip((1 - np.abs(U) ** (3.2 - 1.2 * f)) * 1.7, 0, 1)
        dens = dens * np.interp(v, [0, 0.03, 0.12, 1], [0.35, 0.95, 1.0, 0.95])[:, None]
        V = np.stack([X * (1 + 0.0) + 0.05 * c * U, Y - dy, Z], -1).reshape(-1, 3)
        i, j = np.meshgrid(np.arange(nv - 1), np.arange(nu - 1), indexing="ij")
        a = i * nu + j
        q = np.stack([a, a + 1, a + nu + 1, a + nu], -1).reshape(-1, 4)
        fio = np.stack([(U * larg.mean() / 2 + 20 + 40 * c), np.broadcast_to((v * alto)[:, None], X.shape), dens], -1).reshape(-1, 3)
        md = dict(v=V, c=np.ones((len(V), 3)), q=q, t=np.zeros((0, 3), np.int32), mt=np.zeros(0, np.int32), mq=np.zeros(len(q), np.int32))
        E.objeto(f"{nome}{c}", E.malha(f"{nome}{c}", md, ["queda"], suave=True, extra=dict(fio=("FLOAT_VECTOR", fio))))
    E.corre(np.stack([X, Y - 0.1, Z], -1)[::2, ::2], (0, 0, -vel), np.clip((1 - np.abs(U) ** 3) * 1.6, 0, 1)[::2, ::2].ravel())
    return meio[-1], float(Y[-1, nu // 2])


def espuma(c, raio, forca=0.8, seed=1, z=0.02, estica=1.0, anel=0.0):
    """Mancha de espuma na água, em volta de [c]."""
    n = 90
    a = np.linspace(-1, 1, n)
    A, B = np.meshgrid(a, a)
    X, Y = c[0] + A * raio, c[1] + B * raio * estica
    r = np.hypot(A, B) + 0.30 * R.fbm(X / 1.3, Y / 1.3, seed, 4)
    d = forca * np.clip(1 - np.abs(r - anel) / (1 - anel), 0, 1) ** 0.8
    Z = z + 0.05 * d * R.fbm(X * 1.4, Y * 1.4, seed + 5, 4)
    for i in range(2):
        m = E.grade(a, a, Z + 0.02 * i, (1, 1, 1))
        m["v"] = np.stack([X, Y, Z + 0.02 * i], -1).reshape(-1, 3)
        fio = np.stack([X - c[0] + 20 + 40 * i, Y - c[1], d * (1 - 0.3 * i)], -1).reshape(-1, 3)
        E.objeto(f"espuma{seed}{i}", E.malha(f"espuma{seed}{i}", m, ["espuma"], suave=True, extra=dict(fio=("FLOAT_VECTOR", fio))))


def _mata(d=1.0):
    """Plantas do chão da mata e das pedras."""
    f = {}
    f["samambaia"] = [E.malha(f"sam{i}", P.samambaia(i, raio=(0.60, 0.72, 0.52, 0.80)[i], n=(13, 15, 11, 14)[i], verde=("claro", "mata", "claro", "mata")[i])) for i in range(4)]
    f["xaxim"] = [E.malha(f"xaxim{i}", P.samambaiacu(i, alto=(2.9, 1.9, 3.6)[i], copa=(1.9, 1.6, 2.1)[i])) for i in range(3)]
    f["banana"] = [E.malha(f"banana{i}", P.bananeira(i, alto=(2.7, 2.2, 3.1)[i]), suave=True) for i in range(3)]
    f["pende"] = [E.malha(f"pende{i}", P.pendente(i, comp=(1.5, 2.3, 1.0)[i], larg=0.8)) for i in range(3)]
    f["maria"] = [E.malha(f"maria{i}", P.arbusto(60 + i, 0.55, 0.34, "claro", c, 0.055, comp=0.060, n=1500)) for i, c in enumerate((P.ROSA, P.BRANCO, [(0.72, 0.10, 0.12), (0.80, 0.20, 0.16)]))]
    f["moita"] = [E.malha("moitam1", P.arbusto(71, 1.0, 0.9, "mata", comp=0.10)), E.malha("moitam2", P.arbusto(72, 1.1, 0.8, "escuro", comp=0.12)), E.malha("moitam3", P.arbusto(73, 0.9, 1.0, "claro", comp=0.09))]
    return f


def _rochas(cor=(0.118, 0.106, 0.092), n=6, sub=5, molha=0.46):
    """Pedras de rio: quinas gastas, musgo em cima e a faixa molhada na linha d'água."""
    return [E.malha(f"rocha{i}", P.pedra(30 + i, 0.5, (0.72, 0.62, 0.85, 0.55, 0.70, 0.95)[i % 6], sub, cor=cor, molha=molha, limo=0.92), suave=True) for i in range(n)]


def _ponte(m, a, b, alt, larg=1.5, sobe=0.10, seed=2, cor=(0.235, 0.175, 0.125), corrimao=True, arco=0.0):
    """Ponte de tábuas de [a] até [b], com guarda-corpo dos dois lados. [arco]: quanto
    ela se ergue no meio."""
    g = np.random.default_rng(seed)
    a, b = np.array(a, float), np.array(b, float)
    L = np.linalg.norm(b - a)
    d = (b - a) / L
    lado = np.array([-d[1], d[0]])
    giro = math.atan2(d[1], d[0])
    za, zb = alt
    z = lambda s: za + (zb - za) * s + sobe + arco * math.sin(math.pi * s)
    n = int(L / 0.150)
    for i in range(n):
        s = (i + 0.5) / n
        p = a + d * L * s
        inc = math.atan2(z(s + 0.01) - z(s - 0.01), 0.02 * L)
        # A tábua é transversal: a inclinação do arco gira em torno do comprimento dela.
        _tabua(m, (p[0], p[1], z(s) + g.normal() * 0.003), d, lado, inc, (0.136, larg + g.normal() * 0.03, 0.045), g, cor)
    for s_ in (-1, 1):
        q = lado * s_ * larg * 0.44
        eixo = [(*(a + d * L * s + q), z(s) - 0.085) for s in np.linspace(0, 1, 12)]
        P.tubo(m, eixo, [0.075] * 12, 8, np.array(cor) * 0.62, mat=P.MADEIRA)
        if not corrimao:
            continue
        q = lado * s_ * larg * 0.485
        k = max(int(L / 1.15), 2)
        for i in range(k + 1):
            s = i / k
            p = a + d * L * s + q
            P.tubo(m, [(p[0], p[1], z(s) - 0.25), (p[0], p[1], z(s) + 1.02)], [0.050, 0.044], 9, np.array(cor) * (0.72 + 0.25 * g.random()), mat=P.MADEIRA)
        for h, r in ((0.52, 0.030), (0.98, 0.040)):
            eixo = [(*(a + d * L * s + q), z(s) + h) for s in np.linspace(0, 1, 14)]
            P.tubo(m, eixo, [r] * 14, 8, np.array(cor) * (0.85 + 0.2 * g.random()), mat=P.MADEIRA)


def _tabua(m, c, d, lado, inc, dims, g, cor):
    """Tábua atravessada, inclinada ao longo do caminho [d]."""
    e1 = np.array([d[0] * math.cos(inc), d[1] * math.cos(inc), math.sin(inc)])
    e2 = np.array([lado[0], lado[1], 0.0])
    e3 = np.cross(e1, e2)
    h = np.array(dims, float) / 2
    v = np.array([(sx, sy, sz) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)], float) * h + g.normal(size=(8, 3)) * 0.004
    v = v @ np.stack([e1, e2, e3]) + np.array(c)
    q = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    m.junta(v, np.array(cor) * (0.72 + 0.56 * g.random()), quad=q, mat=P.MADEIRA)


def _degraus(m, tr, alt, meia, ys, g, cor=(0.120, 0.082, 0.052)):
    """Troncos atravessados na trilha, segurando a terra."""
    for y in ys:
        i = int(np.argmin(np.abs(tr[:, 1] - y)))
        t = P._une(np.array(tr[min(i + 1, len(tr) - 1)] - tr[max(i - 1, 0)]))
        n = np.array([-t[1], t[0]])
        w = meia * (0.98 + 0.16 * g.random())
        a, b = tr[i] - n * w, tr[i] + n * w
        z = max(alt(*a), alt(*b), alt(*tr[i])) - 0.012
        P.tubo(m, [(*a, z), (*((a + b) / 2), z + 0.010), (*b, z + g.normal() * 0.012)], [0.046, 0.051, 0.045], 10, np.array(cor) * (0.8 + 0.4 * g.random()), mat=P.CASCA, ruga=0.10, seed=int(y * 10))


def _de_frente(g, n, solto=0.35):
    """Giro de quem fica de frente para a câmera, com um pouco de variação."""
    r = np.zeros((n, 3))
    r[:, 2] = g.normal(size=n) * solto
    return r


def _alto(me):
    """Altura de uma planta já pronta."""
    if "alto" not in me:
        v = np.empty(len(me.vertices) * 3, np.float32)
        me.vertices.foreach_get("co", v)
        me["alto"] = float(v[2::3].max())
    return me["alto"]


class Vista:
    """Quem olha: de onde, e até que altura uma copa cabe na imagem."""

    def __init__(self, c, olho=1.62, folga=62):
        self.c, self.olho, self.folga = c, c.alt(0.0, 0.0) + olho, folga

    def teto(self, b):
        return self.olho + (760 - self.folga) / 1083.0 * np.asarray(b, float)

    def um(self, me, a, b, e=1.0, giro=0.0, nome="arvore"):
        """Planta uma árvore, menor se a copa fosse passar do alto da imagem."""
        z = float(self.c.alt(a, b))
        e = min(e, float(self.teto(b) - z) / _alto(me))
        E.objeto(nome, me, (a, b, z - 0.06), (0, 0, giro), e)

    def cabe(self, me, z, b, e):
        """O mesmo, para muitas de uma vez."""
        return np.minimum(e, (self.teto(b) - z) / max(_alto(q) for q in me) / 1.12)


def _muitos_transparentes(n=40):
    bpy.context.scene.cycles.transparent_max_bounces = n


# Na mata fechada a luz baixa vem de lado: do fundo ela não passaria do paredão.
DE_LADO = dict(solD=(104, 28), solA=(140, 46), solE=(-104, 26), lua=(138, 44))


def cachoeira(det=1.0):
    """O véu na mata: a trilha desce em degraus até a ponte, com a queda ao fundo."""
    g = np.random.default_rng(101)
    _muitos_transparentes()
    cel = 0.08
    x, y = np.arange(-24, 24, cel), np.arange(-3, 34, cel)
    X, Y = np.meshgrid(x, y)
    fx = -3.1
    # Poço na frente da parede; o riacho sai pela direita, por baixo da ponte.
    poco = ((X + 2.6) / 7.6) ** 2 + ((Y - 20.0) / 6.4) ** 2 - 0.34 * R.fbm(X / 4.5, Y / 4.5, 14, 4)
    rio = R.curva([(-2.0, 15.5), (0.2, 12.6), (2.2, 10.9), (5.0, 9.7), (9.0, 8.8), (16, 8.0), (26, 7.5)], 160)
    dr, _ = R.perto_da_curva(X, Y, rio)
    agua = (poco < 1) | (dr < 1.55 + 0.35 * R.fbm(X / 1.6, Y / 1.6, 15, 3))
    m = R.margem(~agua, cel)
    tr = R.curva([(0.05, -4), (0.0, 1), (0.10, 4.4), (0.55, 7.6), (1.35, 10.6), (2.45, 13.9), (4.2, 17.2), (6.8, 20.0), (10.5, 22.0), (16, 23.5)], 240)
    # O chão desce até a água; do outro lado sobe de novo, e as laterais fecham o vale.
    desce = 2.75 * (1 - R.suave(0.5, 8.6, Y)) ** 1.15
    lados = 0.34 * np.maximum(-X - 6.5, 0) ** 1.12 + 0.30 * np.maximum(X - 5.5, 0) ** 1.10 * R.suave(10.5, 15, Y) + 0.22 * np.maximum(X - 4.0, 0) * (1 - R.suave(5, 8, Y))
    alem = 0.16 * np.maximum(Y - 13.5, 0) * R.suave(1.0, 4.0, X)
    seco = 0.72 * (1 - np.exp(-np.maximum(m, 0) / 0.75))
    H = np.where(m > 0, seco + (desce + lados + alem) * np.clip(m / 2.2, 0, 1), np.maximum(0.55 * m, -1.6))
    H = H + (0.17 * R.fbm(X / 2.6, Y / 2.6, 21, 4) + 0.04 * R.fbm(X / 0.6, Y / 0.6, 22, 4)) * np.clip(m / 0.8, 0.3, 1)
    c = Terreno(x, y, H, m, tr, [(0, 0.80), (6, 0.72), (12, 0.70), (30, 0.72)], seed=13, terra=(0.205, 0.128, 0.076), grama=(0.050, 0.056, 0.022))
    alt, mar = c.alt, c.mar

    # Água: esmeralda no poço, clara na beira.
    gx, gy = np.linspace(-14, 24, 520), np.linspace(5.0, 27.5, 330)
    GX, GY = np.meshgrid(gx, gy)
    prof = np.clip(-mar(GX, GY), 0, 9)
    k = np.exp(-prof / 0.95)[..., None]
    fundo = np.array([0.0060, 0.050, 0.043]) * (1 - k) + np.array([0.070, 0.092, 0.046]) * k
    pe = np.hypot((GX - fx) / 1.25, GY - 25.0)
    agito = np.clip(np.exp(-pe / 3.0) * 1.1 + 0.30 * np.exp(-np.hypot(GX - 2.4, GY - 11) / 2.6), 0, 1)
    E.objeto("agua", E.malha("agua", E.grade(gx, gy, 0.05 * agito * R.fbm(GX * 1.1, GY * 1.1, 44, 3) - 0.10 * np.maximum(GX - 1.5, 0) ** 0.9, (0, 0, 0)), ["agua"], suave=True,
                             extra=dict(fundo=("FLOAT_COLOR", fundo.reshape(-1, 3)), agito=("FLOAT", agito))))

    # O paredão em anfiteatro.
    onde = lambda a: 26.4 - 0.030 * (a - fx) ** 2 - 0.55 * np.abs(R.fbm(np.asarray(a) / 5.0, np.asarray(a) * 0 + 2.2, 33, 3)) + 0.9 * np.exp(-(((a - fx) / 1.9) ** 2))
    topo = lambda a: 15.4 + 0.50 * np.maximum(np.abs(a - fx) - 1.2, 0) ** 0.75 + 0.8 * R.fbm(np.asarray(a) / 3.0, np.asarray(a) * 0 + 5.1, 35, 3) * np.clip(np.abs(a - fx) / 3, 0, 1)
    par = Parede(np.arange(-21, 17, 0.055), np.arange(-1.6, 21.5, 0.055), onde, topo, 37)
    par.monta(lambda a, b: np.exp(-np.maximum(np.abs(a - fx) - 1.2 - 0.12 * (15.5 - b), 0) / 0.8) * 0.95 + 0.85 * np.exp(-np.maximum(b, 0) / 0.5) * 0.6)
    bx, by = queda(par, fx, 15.45, 0.0, 2.3, 5.9, 41)
    E.BRUMA += [(bx, by - 0.6, 0.4, 5.6, 0.92), (bx - 2.6, by - 1.4, 0.2, 3.8, 0.50), (bx + 2.8, by - 1.2, 0.2, 3.8, 0.50), (bx, by - 0.4, 3.2, 3.4, 0.42)]
    # Um fio menor, à direita, que escorre pela pedra.
    queda(par, 2.7, 16.2, 0.1, 0.42, 1.15, 47, camadas=3, salto=0.10, denso=0.58, vel=4.0, nome="fio", torto=0.6)
    espuma((bx, by - 0.5), 3.3, 1.0, 3, estica=0.62)
    espuma((bx, by - 1.7), 5.2, 0.52, 4, estica=0.60)
    espuma((2.7, par(np.array([2.7]), np.array([0.2]))[0] - 0.5), 1.1, 0.75, 5, estica=0.6)

    f, w, mt = _flora(det), _bosque(det), _mata(det)
    # Pedras do poço e do riacho.
    rc = _rochas()
    p = np.array([(-7.6, 17.2, 2.1), (-8.9, 20.0, 2.8), (-6.0, 14.7, 1.35), (-4.6, 13.9, 0.95), (-7.7, 23.6, 2.6), (2.7, 23.2, 2.5), (4.6, 21.4, 2.0), (3.7, 18.6, 1.4), (0.4, 24.8, 1.5), (-5.6, 25.0, 1.4),
                  (-2.9, 13.5, 0.75), (-1.6, 12.4, 0.9), (0.0, 14.6, 1.0), (-0.9, 13.6, 0.55), (0.2, 11.4, 0.62), (3.5, 11.6, 0.95), (3.9, 9.4, 0.80), (2.2, 9.2, 0.5), (4.9, 10.8, 0.6), (5.9, 8.4, 0.9), (-3.6, 17.2, 0.8), (1.6, 17.4, 0.7), (-0.6, 22.6, 0.9)])
    z = np.maximum(alt(p[:, 0], p[:, 1]), -0.22) - 0.10 * p[:, 2]
    E.espalha("rochas", rc, np.stack([p[:, 0], p[:, 1], z], 1), p[:, 2], 10)
    # Seixos e pedras miúdas na beira.
    a, b = (g.random(5200) * 2 - 1) * 11, 7 + 17 * g.random(5200)
    k = np.abs(mar(a, b) - 0.05) < 0.42
    E.espalha("beira", rc, np.stack([a, b, np.maximum(alt(a, b), -0.10) - 0.02], 1)[k], 0.13 + 0.38 * g.random(k.sum()) ** 2.2, 14)

    # Chão da mata: samambaias, flores, folhas; grama só junto da trilha.
    c.gramado(g, f, det * 0.62, perto=(0.7, 13), longe=(6, 24), x=22, alto=0.0, flores=(("branca", 0.42), ("lilas", 0.44)), livre=0)
    a, b = _nuvem(g, 2600, -20, 20, 1.2, 25)
    k = (mar(a, b) > 0.35) & (c.dtr(a, b) > 1.45) & (g.random(len(a)) < 0.30 + 0.5 * np.clip(np.abs(a) / 8, 0, 1))
    E.espalha("samambaia", mt["samambaia"], c.no(a[k], b[k], -0.02), 0.62 + 0.55 * g.random(k.sum()), 15, tomba=0.10)
    a, b = _nuvem(g, 700, -9, 9, 1.6, 20)
    k = (mar(a, b) > 0.35) & (c.dtr(a, b) > 1.25) & (c.dtr(a, b) < 4.2) & (R.fbm(a / 1.6, b / 1.6, 57, 3) > -0.02)
    E.espalha("maria", mt["maria"], c.no(a[k], b[k], -0.05), 0.72 + 0.4 * g.random(k.sum()), 16)
    a, b = _nuvem(g, 420, -20, 20, 5, 26)
    k = (mar(a, b) > 0.8) & (c.dtr(a, b) > 3.0) & (np.abs(a) > 3.2) & ~((np.abs(a) < 7.4) & (b < 17.5))
    E.espalha("moita", mt["moita"], c.no(a[k], b[k], -0.1), 0.9 + 0.6 * g.random(k.sum()), 17)
    c.caminho(g, f, chance=0.30, seixos=5200, ate=16)
    p = np.array([(-3.9, 9.6, 1, 0.92), (-5.4, 12.0, 0, 1.0), (4.6, 13.6, 0, 0.95), (6.2, 16.6, 2, 1.0), (-8.4, 13.6, 2, 0.95), (3.9, 7.4, 1, 0.85), (8.6, 14.6, 1, 1.1), (-10.8, 17.6, 0, 1.0)])
    for a, b, i, e in p:
        c.um(mt["xaxim"][int(i)], a, b, e, a * 2)
    for a, b, i, e in ((5.4, 12.6, 0, 0.95), (6.9, 13.6, 1, 1.05), (-6.7, 10.6, 2, 0.92), (-7.7, 11.6, 0, 1.0), (8.4, 18.6, 2, 1.1), (-9.6, 15.2, 1, 1.1), (5.9, 19.2, 0, 1.0)):
        c.um(mt["banana"][i], a, b, e, a * 1.3)
    # Árvores: fecham os lados e coroam a parede, abrindo um V sobre a queda.
    vi = Vista(c)
    for a, b, i, e, gi in ((-6.6, 9.0, 0, 0.92, 0.4), (-10.6, 12.0, 2, 1.0, 2.0), (-13.8, 16.0, 1, 1.05, 4.0), (7.6, 9.4, 1, 0.86, 1.2), (9.2, 13.4, 2, 1.0, 3.1), (11.6, 17.0, 0, 1.1, 5.0), (15.0, 21.0, 1, 1.1, 0.6), (-16.5, 21.5, 0, 1.1, 1.6), (10.6, 21.6, 1, 0.95, 2.2)):
        vi.um(w["grande"][i], a, b, e, gi)
    a = np.concatenate([fx - 2.2 - 17 * g.random(34) ** 1.1, fx + 2.6 + 16 * g.random(34) ** 1.1])
    b = onde(a) + 4.8 + 7.0 * g.random(len(a))
    e = 0.50 + 0.46 * np.clip((np.abs(a - fx) - 2) / 7, 0, 1) + 0.12 * g.random(len(a))
    e = vi.cabe(w["grande"], topo(a) - 0.5, b, e)
    E.espalha("coroa", w["grande"], np.stack([a, b, topo(a) - 0.5], 1), e, 18)
    # Beirais da pedra: samambaia, capim e cipó.
    a, z = -19 + 34 * g.random(6400), 0.6 + 19 * g.random(6400)
    k = (par.beiral(a, z) > 0.42) & (z < topo(a) + 0.4) & (np.abs(a - fx) > 1.8 + 0.13 * (15.5 - z)) & (np.abs(a - 2.7) > 0.7)
    pos = np.stack([a, par(a, z) - 0.10, z], 1)[k]
    q = g.random(k.sum())
    E.espalha("bsam", mt["samambaia"], pos[q < 0.30], 0.62 + 0.5 * g.random((q < 0.30).sum()), 19, tomba=0.35)
    E.espalha("bcap", f["relva"], pos[(q >= 0.30) & (q < 0.72)], 1.15, 20, tomba=0.35)
    q3 = (q >= 0.72) & (q < 0.86)
    E.espalha("bpen", mt["pende"], pos[q3] - [0, 0.12, 0], 0.8 + 0.5 * g.random(q3.sum()), 21, giro=_de_frente(g, q3.sum()))
    a = np.linspace(-20, 16, 210) + g.normal(size=210) * 0.1
    k = np.abs(a - fx) > 1.35
    e = 0.45 + 0.75 * np.clip(0.5 + 1.3 * R.fbm(a / 1.9, a * 0 + 1.0, 39, 3), 0, 1)
    E.espalha("borda", mt["moita"] + mt["samambaia"], np.stack([a, onde(a) + 2.9 + 0.9 * g.random(210), topo(a) - 0.22], 1)[k], e[k], 22)
    k &= g.random(210) < 0.55
    E.espalha("bordap", mt["pende"], np.stack([a, par(a, topo(a) - 0.2) - 0.25, topo(a) + 0.02], 1)[k], 1.1, 23, giro=_de_frente(g, k.sum()))

    mm = P.Malha()
    _ponte(mm, (0.62, 8.1), (2.05, 13.0), (alt(0.62, 8.1), alt(2.05, 13.0)), larg=1.42, sobe=0.12, arco=0.10)
    _degraus(mm, tr, alt, 0.74, (3.6, 4.5, 5.35, 6.15, 6.9, 7.6), g)
    # Tronco caído na beira do poço.
    P.tubo(mm, [(-6.2, 12.6, 0.55), (-4.6, 13.2, 0.42), (-2.7, 14.6, 0.10)], [0.24, 0.22, 0.17], 14, np.array([0.115, 0.085, 0.058]), mat=P.CASCA, ruga=0.12, seed=3)
    garca(mm, (-5.3, 16.3, 0.02), 0.5, 0.95)
    E.objeto("feitos", E.malha("feitos", mm.pronta(), suave=False))
    olho = alt(0.0, 0.0) + 1.62
    E.nevoa((0, 0, olho), 14, 900)
    E.camera((0.0, 0.0, olho))
    return E.luzes(**DE_LADO)


def cascata(det=1.0):
    """O rio que desce em escada, largo e claro, com a serra atrás; a trilha sobe ao lado."""
    g = np.random.default_rng(111)
    _muitos_transparentes()
    cel = 0.09
    x, y = np.arange(-30, 30, cel), np.arange(-3, 66, cel)
    X, Y = np.meshgrid(x, y)
    passos = [1.05, 1.70, 0.90, 2.25, 1.50, 2.9]
    quebra = [18.6, 21.6, 25.2, 28.6, 33.6, 39.4]
    meio = lambda b: np.interp(b, [6, 19, 30, 40, 66], [-4.0, -3.4, -2.2, -1.2, 0.5])
    meia = lambda b: np.interp(b, [6, 17, 19, 30, 40, 66], [8.0, 7.6, 7.2, 6.2, 5.2, 4.6])
    # O rio num relevo próprio, mais fino que o do terreno.
    rx, ry = np.arange(-13.5, 7.0, 0.045), np.arange(16.0, 60, 0.045)
    rio = R.cascata(rx, ry, passos, quebra, meio, meia, 63)
    poco = ((X + 4.0) / 8.4) ** 2 + ((Y - 13.4) / 6.0) ** 2 - 0.30 * R.fbm(X / 4.5, Y / 4.5, 14, 4)
    sai = R.curva([(-6, 11.5), (-9.5, 9.0), (-14, 7.6), (-30, 6.5)], 80)
    ds, _ = R.perto_da_curva(X, Y, sai)
    leito = (np.abs(X - meio(Y)) < meia(Y) * (1 + 0.16 * R.fbm(X / 3, Y / 3, 16, 4))) & (Y > 15)
    m = R.margem(~((poco < 1) | (ds < 1.7) | leito), cel)
    # O barranco sobe junto com a escada.
    larga = sum(h * R.suave(-3.2, 2.6, Y - quebra[k]) for k, h in enumerate(passos)) + 0.016 * np.maximum(Y - quebra[0], 0)
    fundo = np.where(Y > 17.2, larga - 2.6, np.maximum(0.55 * m, -1.7))
    perto = 2.35 * (1 - R.suave(1.0, 8.4, Y))
    fora = np.maximum(m, 0)
    H = np.where(m > 0, larga + 0.55 * (1 - np.exp(-fora / 0.6)) + (perto + 0.20 * np.maximum(fora - 3.0, 0) ** 1.12) * np.clip(fora / 2.2, 0, 1), fundo)
    H = H + (0.17 * R.fbm(X / 2.8, Y / 2.8, 21, 4) + 0.04 * R.fbm(X / 0.6, Y / 0.6, 22, 4)) * np.clip(m / 0.8, 0, 1)
    tr = R.curva([(0.05, -4), (0.0, 1), (0.35, 5.0), (1.9, 8.6), (4.4, 12.2), (6.5, 16.4), (7.0, 21.0), (6.6, 26.5), (6.3, 32), (6.6, 39), (8.0, 47), (12, 58)], 260)
    # A trilha corta o barranco em nível, sem degrau de lado.
    dt, u = R.perto_da_curva(X, Y, tr)
    ht = R.Campo(x, y, R.gaussian_filter(H, 9))
    L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(tr, axis=0), axis=1))])
    hu = np.interp(u, L / L[-1], ht(tr[:, 0], np.clip(tr[:, 1], 0, y[-1])))
    k = (1 - R.suave(0.8, 2.3, dt)) * (m > 0.05)
    H = H * (1 - k) + hu * k
    c = Terreno(x, y, H, m, tr, [(0, 0.82), (8, 0.74), (30, 0.78), (60, 0.8)], seed=17, terra=(0.225, 0.140, 0.084), grama=(0.056, 0.072, 0.024))
    alt, mar = c.alt, c.mar
    # A pedra do leito, com musgo fora da água, e o rio por cima.
    RX, RY = np.meshgrid(rx, ry)
    seco = np.clip((rio["pedra"] - rio["agua"] + 0.02) * 5, 0, 1) * (1 - 0.8 * rio["gotas"] * rio["cai"])
    n = R.fbm(RX / 1.7, RY / 1.7, 71, 5)[..., None]
    cor = np.array([0.112, 0.098, 0.082]) * (1 + 0.55 * n)
    mus = np.clip(R.fbm(RX / 1.1, RY / 1.1, 73, 5) * 1.8 + 0.95 * seco - 0.40, 0, 1)[..., None] * 0.88
    cor = (cor * (1 - mus) + np.array([0.052, 0.088, 0.020]) * mus) * (0.42 + 0.58 * seco[..., None])
    E.objeto("leito", E.malha("leito", E.grade(rx, ry, rio["pedra"], cor), ["rocha"], suave=True, extra=dict(molhado=("FLOAT", 1 - 0.9 * seco))))
    pas = (ry[-1] - RY) + (rio["agua"].max() - rio["agua"])
    E.objeto("rio", E.malha("rio", dict(E.grade(rx, ry, rio["agua"], (1, 1, 1)), v=np.stack([RX, RY - 0.12 * rio["cai"], rio["agua"]], -1).reshape(-1, 3)), ["corredeira"], suave=True, extra=dict(
        fio=("FLOAT_VECTOR", np.stack([RX + 60, pas, rio["branca"]], -1)), cai=("FLOAT", rio["cai"]), agito=("FLOAT", np.full(RX.shape, 0.26)), fundo=("FLOAT_COLOR", np.broadcast_to(np.array([0.030, 0.052, 0.032]), (RX.size, 3))))))
    dz = -np.gradient(rio["agua"], 0.045, axis=0)
    v = np.stack([0 * dz, 0 * dz - 1.0, np.maximum(dz, -4)], -1)
    v = v / np.linalg.norm(v, axis=-1, keepdims=True) * (1.3 + 2.9 * rio["cai"])[..., None]
    # Nas quedas o rio é quase de pé: pontos também entre uma linha da grade e a outra.
    pt, fo = np.stack([RX, RY - 0.12 * rio["cai"], rio["agua"]], -1), np.maximum(rio["branca"], 0.30) * (rio["agua"] > rio["pedra"] - 0.10)
    i, j = np.where((rio["cai"][:-1] > 0.08) & (np.arange(RX.shape[1])[None] % 2 == 0))
    for u in (0.0, 0.25, 0.5, 0.75):
        E.corre(pt[i, j] * (1 - u) + pt[i + 1, j] * u, v[i, j], fo[i, j])
    E.corre(pt[::4, ::4].reshape(-1, 3), v[::4, ::4].reshape(-1, 3), fo[::4, ::4].ravel())

    gx, gy = np.linspace(-30, 8, 460), np.linspace(5.0, 19.6, 260)
    GX, GY = np.meshgrid(gx, gy)
    k = np.exp(-np.clip(-mar(GX, GY), 0, 9) / 0.95)[..., None]
    fun = np.array([0.0080, 0.062, 0.052]) * (1 - k) + np.array([0.086, 0.110, 0.054]) * k
    # Onde o último degrau encontra o poço.
    pe = lambda a: np.interp(a, rx, ry[np.argmax(rio["nivel"] > 0.12, axis=0)])
    agito = np.clip(np.exp(-np.maximum(pe(gx)[None] - GY, 0) / 2.2) * 0.9 * (np.abs(GX - meio(18)) < 8), 0, 1)
    E.objeto("agua", E.malha("agua", E.grade(gx, gy, 0.05 * agito * R.fbm(GX * 1.1, GY * 1.1, 44, 3), (0, 0, 0)), ["agua"], suave=True, extra=dict(fundo=("FLOAT_COLOR", fun.reshape(-1, 3)), agito=("FLOAT", agito))))
    gota = np.array([rio["gotas"][:80, int((a + 13.5) / 0.045)].mean() for a in np.linspace(-9.4, 2.6, 9)])
    for i, a in enumerate(np.linspace(-9.4, 2.6, 9)):
        b, k = float(pe(a)), float(np.clip(gota[i] / (gota.max() + 1e-9) * 1.4, 0.25, 1))
        espuma((a, b - 0.45), 1.25 + 0.4 * g.random(), 0.95 * k, 80 + i, estica=0.55)
        espuma((a + 0.4, b - 1.4), 1.9, 0.44 * k, 90 + i, estica=0.62)
        E.BRUMA.append((a, b - 0.6, 0.10, 1.5 + 0.9 * k, 0.50 * k))
    # Respingo onde cada queda do meio toca o patamar de baixo.
    for j in range(20, len(rx) - 10, 22):
        q = rio["cai"][:, j] > 0.5
        for i in np.where(q[1:] & ~q[:-1])[0]:
            k = float(rio["branca"][i + 2 : i + 10, j].max())
            if k > 0.45 and rio["nivel"][i, j] > 0.3:
                E.BRUMA.append((rx[j], ry[i] - 0.25, rio["agua"][i, j] + 0.12, 0.72, 0.34 * k))

    f, w, mt = _flora(det), _bosque(det), _mata(det)
    rc = _rochas()
    # Tufos nas pedras secas do meio do rio, e as pedras da beira.
    i, j = np.where((seco > 0.55) & (rio["dentro"] < 1.15))
    q = g.integers(0, len(i), 900)
    i, j = i[q], j[q]
    ps = np.stack([rx[j], ry[i], rio["pedra"][i, j] - 0.02], 1)
    t = g.random(len(ps))
    E.espalha("tufo", f["capim"], ps[t < 0.55], 1.7, 25, tomba=0.25)
    E.espalha("tufos", mt["samambaia"], ps[t > 0.86], 0.55, 26, tomba=0.25)
    a, b = (g.random(9000) * 2 - 1) * 14, 7 + 44 * g.random(9000)
    k = np.abs(mar(a, b) - 0.05) < 0.40
    E.espalha("beira", rc, np.stack([a, b, np.maximum(alt(a, b), -0.10) - 0.03], 1)[k], 0.16 + 0.72 * g.random(k.sum()) ** 3, 14)
    p = np.array([(1.9, 12.6, 1.15), (2.9, 14.6, 1.6), (0.7, 10.6, 0.8), (-0.6, 8.6, 0.62), (-3.4, 7.6, 0.85), (-10.6, 14.5, 2.0), (-9.8, 17.0, 1.7), (3.9, 17.2, 1.5), (-6.4, 9.6, 0.7), (-2.2, 11.6, 0.55)])
    E.espalha("rochas", rc, np.stack([p[:, 0], p[:, 1], np.maximum(alt(p[:, 0], p[:, 1]), -0.2) - 0.1 * p[:, 2]], 1), p[:, 2], 10)

    c.gramado(g, f, det * 0.85, perto=(0.7, 16), longe=(8, 58), x=30, alto=0.55, flores=(("branca", 0.32), ("amarela", 0.36), ("lilas", 0.36), ("rosa", 0.42)), livre=1.8)
    a, b = _nuvem(g, 2400, -26, 26, 1.2, 50)
    k = (mar(a, b) > 0.3) & (c.dtr(a, b) > 1.5) & (g.random(len(a)) < 0.16 + 0.5 * np.exp(-np.maximum(mar(a, b), 0) / 1.6))
    E.espalha("samambaia", mt["samambaia"], c.no(a[k], b[k], -0.02), 0.66 + 0.6 * g.random(k.sum()), 15, tomba=0.10)
    # O barranco junto do leito, bem vestido.
    a, b = (g.random(5200) * 2 - 1) * 13, 17 + 40 * g.random(5200)
    k = (mar(a, b) > 0.05) & (mar(a, b) < 1.7) & (c.dtr(a, b) > 1.35) & (g.random(len(a)) < 0.62)
    E.espalha("barranco", mt["samambaia"] + mt["moita"][:2] + f["relva"], c.no(a[k], b[k], -0.06), 0.72 + 0.55 * g.random(k.sum()), 27, tomba=0.12)
    a, b = _nuvem(g, 900, -9, 12, 1.6, 30)
    k = (mar(a, b) > 0.35) & (c.dtr(a, b) > 1.3) & (c.dtr(a, b) < 4.5) & (R.fbm(a / 1.6, b / 1.6, 57, 3) > 0.06)
    E.espalha("maria", mt["maria"], c.no(a[k], b[k], -0.05), 0.72 + 0.4 * g.random(k.sum()), 16)
    a, b = _nuvem(g, 620, -28, 28, 9, 60)
    k = (mar(a, b) > 1.4) & (c.dtr(a, b) > 3.0)
    E.espalha("moita", mt["moita"], c.no(a[k], b[k], -0.1), 0.95 + 0.7 * g.random(k.sum()), 17)
    ho = [E.malha(f"hortensia{i}", _hortensia(i, c2)) for i, c2 in enumerate((AZUL, [(0.36, 0.22, 0.62), (0.50, 0.34, 0.70)], AZUL))]
    p = np.array([(3.6, 8.4, 0.72), (4.6, 9.4, 0.88), (5.9, 11.0, 0.95), (7.4, 13.2, 1.0), (8.3, 15.4, 1.0), (8.7, 18.0, 1.05), (-1.9, 5.7, 0.62), (-2.9, 6.3, 0.72), (8.6, 21.0, 1.0), (8.3, 24.2, 1.0)])
    E.espalha("hortensia", ho, c.no(p[:, 0], p[:, 1], -0.06), p[:, 2], 12)
    c.caminho(g, f, chance=0.12, ate=30)
    vi = Vista(c)
    qr = [E.malha(f"quaresma{i}", P.ipe(60 + i, P.ROXO, alto=5.5, cobre=0.62, folha="escuro")) for i in range(2)]
    ma = [E.malha("manaca", P.ipe(64, [(0.62, 0.20, 0.44), (0.80, 0.50, 0.68), (0.88, 0.82, 0.86)], alto=5.2, cobre=0.66, folha="mata"))]
    for a, b, me, e, gi in ((-8.8, 10.4, qr[0], 0.95, 0.4), (-12.6, 14.0, w["grande"][0], 0.95, 2.0), (-12.2, 20.0, w["grande"][2], 0.90, 4.0), (-11.6, 24.6, ma[0], 1.05, 0.3), (-10.6, 30.0, w["grande"][1], 0.85, 1.0), (-9.6, 36.5, qr[1], 1.0, 2.6), (-9.2, 43.5, w["grande"][0], 0.72, 3.3),
                            (9.2, 11.6, ma[0], 0.95, 1.2), (12.2, 16.0, w["grande"][1], 1.0, 3.1), (11.8, 22.0, w["grande"][0], 0.95, 5.0), (10.6, 28.0, qr[0], 1.1, 0.6), (11.4, 34.0, w["grande"][2], 0.90, 1.6), (10.6, 41.0, ma[0], 1.05, 2.2), (11.8, 47.0, w["grande"][1], 0.75, 0.2)):
        vi.um(me, a, b, e, gi)
    for a, b, i, e in ((-7.4, 8.6, 1, 0.9), (-10.4, 17.4, 0, 1.0), (6.4, 9.0, 1, 0.8), (9.9, 19.0, 2, 1.0), (9.6, 25.4, 0, 1.0), (-9.4, 27.0, 2, 1.0)):
        vi.um(mt["xaxim"][i], a, b, e, a * 2)
    n = 90
    a, b = np.concatenate([-11.5 - 16 * g.random(n), 11.5 + 16 * g.random(n)]), 20 + 42 * g.random(2 * n)
    z = alt(a, b) - 0.1
    E.espalha("mata", w["grande"], np.stack([a, b, z], 1), vi.cabe(w["grande"], z, b, 0.72 + 0.3 * g.random(2 * n)), 44)

    mm = P.Malha()
    garca(mm, (-7.2, 13.4, -0.06), 0.4, 1.0)
    E.objeto("bichos", E.malha("bichos", mm.pronta(), suave=True))
    # Morros de mata e a serra, bem acima do último degrau.
    xx, yy, HH, cc = R.morros(-900, 900, 150, 1400, 96, 19, nx=1500, ny=360, copa=9.0, ipes=0.002)
    E.objeto("encosta", E.malha("encosta", E.grade(xx, yy, HH + 6, cc), ["chao"], suave=True))
    _serras(seed=9, alto=1.75)
    E.nevoa((0, 0, vi.olho), 30, 6500)
    E.camera((0.0, 0.0, vi.olho))
    return E.luzes(solD=(84, 25), solA=(124, 50), solE=(-84, 23), lua=(126, 44))


def _casinha(m, pos, giro=0.0, larg=0.95):
    """Casinha dos patos, sobre estacas no lago, com a rampa que desce até a água."""
    g = np.random.default_rng(17)
    ca, sa = math.cos(giro), math.sin(giro)

    def t(x, y, z, dims, incl=0.0, cor=(0.26, 0.17, 0.10), gira=0.0):
        _caixa(m, (pos[0] + x * ca - y * sa, pos[1] + x * sa + y * ca, pos[2] + z), dims, giro + gira, incl, cor, g)

    f = larg * 0.85
    for i in range(9):  # tablado
        t((i - 4) * 0.165, 0, 0.30, (0.150, f + 0.55, 0.035), cor=(0.225, 0.165, 0.115))
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * 0.62, sy * (f / 2 + 0.16)
            P.tubo(m, [(pos[0] + x * ca - y * sa, pos[1] + x * sa + y * ca, -0.9), (pos[0] + x * ca - y * sa, pos[1] + x * sa + y * ca, pos[2] + 0.30)], [0.045, 0.043], 8, np.array([0.15, 0.11, 0.08]), mat=P.MADEIRA)
    for i in range(6):  # paredes de tábua
        for sy in (-1, 1):
            t(0, sy * f / 2, 0.37 + i * 0.095, (larg, 0.025, 0.090), cor=(0.42, 0.245, 0.120))
        for sx in (-1, 1):
            t(sx * larg / 2, 0, 0.37 + i * 0.095, (0.025, f, 0.090), cor=(0.40, 0.235, 0.115))
    for sy in (-1, 1):  # oitões
        for i in range(5):
            t(0, sy * f / 2, 0.93 + i * 0.075, (larg * (1 - (i + 0.5) / 5.4), 0.025, 0.074), cor=(0.42, 0.245, 0.120))
    # Porta em arco, escura.
    t(0.0, -f / 2 - 0.014, 0.52, (0.30, 0.012, 0.36), cor=(0.020, 0.014, 0.010))
    P.tubo(m, [(pos[0] + (-f / 2 - 0.026) * -sa, pos[1] + (-f / 2 - 0.026) * ca, pos[2] + 0.70), (pos[0] + (-f / 2 - 0.004) * -sa, pos[1] + (-f / 2 - 0.004) * ca, pos[2] + 0.70)], [0.15, 0.15], 20, np.array([0.020, 0.014, 0.010]), mat=P.MADEIRA)
    # Telhado de tabuinhas, em duas águas.
    ang = math.atan2(0.40, larg / 2)
    L = math.hypot(0.40, larg / 2) + 0.14
    for sx in (-1, 1):
        for i in range(6):
            u = (i + 0.5) / 6 * L
            x, z = sx * (larg / 2 + 0.115 - u * math.cos(ang)), 0.895 - 0.085 + u * math.sin(ang) + 0.012 * (i % 2)
            c = np.array([x, 0.0, z])
            e1 = np.array([-sx * math.cos(ang), 0, math.sin(ang)])
            _placa3(m, pos, giro, c, e1, (L / 6 * 1.25, f + 0.24, 0.024), np.array([0.205, 0.075, 0.045]) * (0.8 + 0.4 * g.random()))
    # Rampa.
    c = np.array([0.0, -(f / 2 + 0.28 + 0.40), 0.145])
    e2 = P._une(np.array([0, -0.80, -0.34]))
    _placa3(m, pos, giro, c, np.array([1.0, 0, 0]), (0.26, 0.92, 0.028), np.array([0.23, 0.165, 0.11]), e2)


def _placa3(m, pos, giro, c, e1, dims, cor, e2=(0, 1.0, 0)):
    """Tábua em qualquer posição: [e1] e [e2] são os eixos do comprimento e da largura."""
    e1, e2 = np.array(e1, float), np.array(e2, float)
    e3 = np.cross(e1, e2)
    h = np.array(dims, float) / 2
    v = np.array([(sx, sy, sz) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)], float) * h
    v = v @ np.stack([e1, e2, e3]) + c
    ca, sa = math.cos(giro), math.sin(giro)
    v = np.stack([v[:, 0] * ca - v[:, 1] * sa + pos[0], v[:, 0] * sa + v[:, 1] * ca + pos[1], v[:, 2] + pos[2]], 1)
    m.junta(v, cor, quad=[(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)], mat=P.MADEIRA)


def _casa(m, pos, giro=0.0, comp=9.0, fundo=5.5, alto=2.9):
    """Casa de sítio: paredes caiadas, janelas azuis e telhado de barro."""
    g = np.random.default_rng(23)

    def p(c, dims, cor, e1=(1, 0, 0), e2=(0, 1, 0)):
        _placa3(m, pos, giro, np.array(c, float), e1, dims, np.array(cor), e2)

    cal, azul = (0.74, 0.72, 0.66), (0.045, 0.125, 0.300)
    p((0, 0, alto / 2), (comp, fundo, alto), cal)
    p((0, 0, 0.18), (comp + 0.04, fundo + 0.04, 0.36), azul)
    h = 1.55
    for i in range(7):  # oitões
        w = fundo * (1 - (i + 0.5) / 7)
        p((0, 0, alto + (i + 0.5) * h / 7), (comp, w, h / 7), cal)
    for x in (-3.2, -1.1, 3.2):
        p((x, -fundo / 2 - 0.03, 1.55), (1.05, 0.06, 1.15), azul)
        p((x, -fundo / 2 - 0.05, 1.55), (0.78, 0.06, 0.90), (0.030, 0.035, 0.040))
    p((1.1, -fundo / 2 - 0.03, 1.05), (1.05, 0.06, 2.10), azul)
    ang = math.atan2(h, fundo / 2)
    L = math.hypot(h, fundo / 2) + 0.65
    for s in (-1, 1):
        for i in range(10):
            u = (i + 0.5) / 10 * L
            c = (0, s * (fundo / 2 + 0.52 - u * math.cos(ang)), alto - 0.32 + u * math.sin(ang) + 0.03 * (i % 2))
            p(c, (L / 10 * 1.2, comp + 0.9, 0.10), np.array([0.34, 0.115, 0.058]) * (0.82 + 0.36 * g.random()), e1=(0, -s * math.cos(ang), math.sin(ang)), e2=(1, 0, 0))


def patos(det=1.0):
    """O lago do parque: chorões na margem, a casinha dos patos e o flamboyant em flor."""
    import patos as PT

    g = np.random.default_rng(121)
    cel = 0.09
    x, y = np.arange(-46, 46, cel), np.arange(-3, 84, cel)
    X, Y = np.meshgrid(x, y)
    px = [-60, -30, -14, -8, -4.2, -2.0, -0.6, 0.8, 2.6, 5.4, 9.2, 14.5, 22, 32, 46]
    py = [4.0, 4.6, 5.6, 6.1, 6.2, 6.4, 7.3, 9.4, 13.4, 19, 27, 37, 48, 60, 72]
    ys = np.interp(X, px, py) + 0.8 * R.fbm(X / 6, Y / 6, 4, 4) + 0.28 * R.fbm(X / 1.3, Y / 1.3, 5, 3)
    terra = Y < ys
    terra |= ((X + 10.2) / 6.6) ** 2 + ((Y - 15.6) / 2.7) ** 2 < 1 + 0.35 * R.fbm(X / 3, Y / 3, 8, 4)
    terra |= ((X + 9.5) / 7.0) ** 2 + ((Y - 46) / 3.0) ** 2 < 1 + 0.35 * R.fbm(X / 4, Y / 4, 9, 4)
    m = R.margem(terra, cel)
    tr = R.curva([(0.20, -4), (0.25, 1), (0.60, 5), (1.9, 9.6), (4.2, 14.6), (7.4, 21), (11.7, 29), (17.5, 38.5), (26, 50), (40, 63)], 240)
    solo = np.where(m > 0, 0.24 * (1 - np.exp(-np.maximum(m, 0) / 0.5)) + 0.040 * np.minimum(np.maximum(m, 0), 24), 0.42 * m)
    baixada = 0.62 * (1 - R.suave(0.5, 6.0, Y)) * np.clip(m / 3, 0, 1)
    ond = 0.12 * R.fbm(X / 4.6, Y / 4.6, 21, 4) + 0.026 * R.fbm(X / 0.7, Y / 0.7, 22, 4)
    c = Terreno(x, y, solo + baixada + ond * np.clip(m / 1.5, 0, 1), m, tr, [(0, 0.88), (6, 0.84), (20, 0.95), (60, 1.0)], seed=23)
    alt, mar = c.alt, c.mar
    _agua_plano(mar, cor=(0.0060, 0.024, 0.022))
    f, w, mt = _flora(det), _bosque(det), _mata(det)
    descanso = ((-2.05, 5.20, 0.30, 1.0, "branco", "olha"), (0.02, 6.95, 2.45, 1.0, "macho", "nada"), (-1.30, 5.62, 2.2, 0.96, "femea", "nada"), (-0.55, 6.10, -0.25, 1.0, "branco", "dorme"))
    c.clareiras = [(a, b - 0.20, 0.55) for a, b, *_ in descanso] + [(-1.65, 4.85, 0.45), (-1.0, 5.15, 0.45)]
    c.gramado(g, f, det, alto=0.55, livre=3.4, flores=(("branca", 0.32), ("amarela", 0.38), ("lilas", 0.34)))
    c.caminho(g, f, petala=None, chance=0.10)
    a = (g.random(9000) * 2 - 1) * 45
    b = 5 + 66 * g.random(9000)
    n = R.fbm(a / 3.0, b / 3.0, 61, 3)
    k = (np.abs(mar(a, b) + 0.12) < 0.42) & (n > 0.10) & (np.abs(a) < b * EIXO * 1.1 + 2) & ~((a > -5.6) & (a < 1.6) & (b < 14)) & (c.dtr(a, b) > 1.5)
    E.espalha("taboa", f["taboa"], np.stack([a, b, np.maximum(alt(a, b), -0.12)], 1)[k], 0.80, 9, tomba=0.05)
    p = np.array([(-4.6, 6.3, 0.62), (-4.0, 6.75, 0.42), (0.35, 8.3, 0.55), (0.95, 9.5, 0.85), (1.75, 11.2, 0.60), (3.0, 14.0, 0.9), (-6.9, 14.0, 0.95), (-7.7, 13.2, 0.6), (2.6, 6.6, 0.42), (6.5, 21.0, 1.0)])
    E.espalha("pedra", _rochas(), c.no(p[:, 0], p[:, 1], -0.06), p[:, 2], 10)
    # Vitórias-régias em três rodas, fora do caminho dos patos.
    vr = [E.malha(f"regia{i}", P.vitoria_regia(i, (0.34, 0.27, 0.30, 0.40)[i], flor=(1.35, False, 1.2, False)[i]), suave=True) for i in range(4)]
    q = np.concatenate([np.stack([cx + g.normal(size=k_) * sx, cy + g.normal(size=k_) * sy], 1) for cx, cy, sx, sy, k_ in ((-6.8, 9.2, 0.8, 0.6, 12), (4.0, 19.5, 0.9, 1.3, 12), (-9.0, 24.0, 1.6, 1.0, 14))])
    q = q[mar(q[:, 0], q[:, 1]) < -0.30]
    ok = [i for i in range(len(q)) if all(np.hypot(*(q[i] - q[j])) > 0.62 for j in range(i))]
    E.espalha("regia", vr, np.stack([q[ok, 0], q[ok, 1], np.full(len(ok), 0.004)], 1), 1.0, 31)

    vi = Vista(c)
    ch = [E.malha(f"chorao{i}", P.chorao(i, alto=(7.6, 6.6)[i], raio=(2.9, 2.5)[i], fios=int(320 * max(det, 0.5)))) for i in range(2)]
    vi.um(ch[0], -7.2, 15.0, 1.0, 0.6)
    vi.um(ch[1], -12.6, 15.8, 1.0, 2.0)
    vi.um(ch[1], 9.6, 23.4, 1.05, 1.1)
    fb = E.malha("flamboia", P.flamboia(2))
    vi.um(fb, 5.9, 12.2, 1.0, 0.4)
    vi.um(fb, 17.6, 33.0, 1.05, 2.4)
    for a, b, i, e, gi in ((11.4, 17.0, 1, 0.92, 1.2), (14.6, 25.0, 0, 1.0, 3.1), (21.5, 35.5, 2, 1.0, 5.0), (27, 44, 1, 1.05, 0.7), (-15.0, 6.0, 0, 0.9, 1.0), (-12.5, 46.5, 0, 0.85, 1.7), (-6.0, 46.4, 2, 0.75, 0.3)):
        vi.um(w["grande"][i], a, b, e, gi)
    for a, b, i, e in ((-9.8, 45.8, 0, 0.80), (24.5, 52.0, 1, 0.92), (28.0, 55.0, 0, 0.95)):
        vi.um(w["palma"][i], a, b, e, a)
    vi.um(w["rosa"][0], 12.6, 32.4, 0.85, 1.0)
    vi.um(w["amarelo"][0], 30.0, 50.0, 1.0, 1.0)
    ho = [E.malha(f"hortensia{i}", _hortensia(i, c2)) for i, c2 in enumerate((AZUL, [(0.36, 0.22, 0.62), (0.50, 0.34, 0.70)], [(0.70, 0.36, 0.46), (0.80, 0.55, 0.62)]))]
    p = np.array([(3.3, 7.8, 0.62), (4.1, 8.6, 0.74), (4.9, 9.6, 0.80), (-5.4, 5.5, 0.66), (-6.4, 5.7, 0.76), (7.9, 15.4, 0.9), (8.8, 17.0, 0.95), (9.8, 19.4, 0.9)])
    E.espalha("hortensia", ho, c.no(p[:, 0], p[:, 1], -0.06), p[:, 2], 12)
    p = np.array([(-8.8, 15.4), (-10.8, 14.6), (5.4, 11.0), (8.4, 13.2), (12.5, 21.0), (16.5, 29.0), (-8.0, 46), (-11, 45.4), (10.2, 14.4)])
    E.espalha("moita", _moitas(), c.no(p[:, 0], p[:, 1], -0.05), 0.95, 13)

    mm = P.Malha()
    banco(mm, (3.75, 10.9, alt(3.75, 10.9)), giro=-2.05)
    _casinha(mm, (-1.9, 18.6, 0.0), 0.35)
    E.objeto("feitos", E.malha("feitos", mm.pronta(), suave=False))
    mm = P.Malha()
    feitos = {}
    for a, b, gi, t, tipo, pose in descanso:
        deita = pose != "olha"
        ch_ = (tipo, pose, not deita)
        feitos[ch_] = feitos.get(ch_) or PT.pato(tipo, pose, not deita)
        PT.poe(mm, feitos[ch_], (a, b, alt(a, b) + (0.168 if not deita else -0.012) * t), gi, t)
    fi = PT.patinho(True)
    for i, (a, b, gi) in enumerate(((-1.72, 4.88, 0.4), (-1.52, 5.08, 2.6), (-1.22, 4.98, -0.5), (-0.95, 5.20, 1.0))):
        PT.poe(mm, fi, (a, b, alt(a, b) + 0.055), gi, 1.05)
    garca(mm, (-4.4, 13.9, -0.10), 0.3, 1.0, pesca=True)
    E.objeto("bichos", E.malha("bichos", mm.pronta(), suave=True))
    _outra_margem(g, dist=150, meia=130, d=det, ipes=0.05)
    _serras(seed=7)
    E.nevoa((0, 0, vi.olho), 50, 7000)
    E.camera((0.0, 0.0, vi.olho))
    return E.luzes()


AZALEIA = [(0.66, 0.050, 0.230), (0.78, 0.130, 0.360), (0.84, 0.300, 0.500)]
VERMELHA = (0.330, 0.036, 0.022)


def cerejeiras(det=1.0):
    """As cerejeiras de Campos do Jordão: a ponte vermelha em arco sobre o lago, com
    pétalas na água e no caminho."""
    import patos as PT

    g = np.random.default_rng(131)
    cel = 0.09
    x, y = np.arange(-46, 46, cel), np.arange(-3, 80, cel)
    X, Y = np.meshgrid(x, y)
    lagoa = np.minimum(np.minimum(((X + 7.0) / 7.9) ** 2 + ((Y - 12.4) / 6.3) ** 2, ((X - 8.2) / 7.2) ** 2 + ((Y - 13.9) / 4.9) ** 2), np.where(np.abs(X) < 5, ((Y - 12.8) / 3.3) ** 2, 9.0))
    m = R.margem(lagoa - 0.26 * R.fbm(X / 4.2, Y / 4.2, 14, 4) > 1, cel)
    tr = R.curva([(0.0, -4), (0.0, 2), (0.10, 6), (0.30, 9.6), (0.60, 13.2), (0.95, 16.8), (1.7, 21), (1.3, 28), (-1.6, 36), (-4.2, 45), (-4.0, 56), (0, 70)], 260)
    solo = np.where(m > 0, 0.30 * (1 - np.exp(-np.maximum(m, 0) / 0.5)) + 0.030 * np.minimum(np.maximum(m, 0), 20), 0.45 * m)
    solo = solo + (1.10 * (1 - R.suave(0.5, 6.6, Y)) + 0.030 * np.maximum(Y - 19, 0)) * np.clip(m / 3, 0, 1)
    ond = 0.13 * R.fbm(X / 4.6, Y / 4.6, 21, 4) + 0.026 * R.fbm(X / 0.7, Y / 0.7, 22, 4)
    c = Terreno(x, y, solo + ond * np.clip(m / 1.5, 0, 1), m, tr, [(0, 0.90), (8, 0.80), (20, 0.90), (60, 1.0)], seed=29, terra=(0.250, 0.165, 0.105))
    alt, mar = c.alt, c.mar
    _agua_plano(mar, x=(-24, 24), y=(5, 24), cor=(0.0055, 0.026, 0.024))
    f, w, mt = _flora(det), _bosque(det), _mata(det)
    c.clareiras = [(-2.0, 5.35, 0.60), (-2.9, 5.65, 0.55), (-1.5, 5.10, 0.45)]
    c.gramado(g, f, det, alto=0, longe=(10, 74), flores=(("branca", 0.34), ("lilas", 0.40), ("rosa", 0.40)))
    c.caminho(g, f, chance=0.05)
    vi = Vista(c)
    tons = (P.CEREJA, [(0.90, 0.66, 0.72), (0.93, 0.80, 0.83), (0.94, 0.88, 0.88)], [(0.70, 0.24, 0.40), (0.80, 0.38, 0.52), (0.88, 0.58, 0.68)])
    ce = [E.malha(f"cerejeira{i}", P.cerejeira(1 + i, alto=(5.4, 5.0, 5.2)[i], cor=t)) for i, t in enumerate(tons)]
    pes = [(-5.0, 5.9, 0, 1.22, 0.4), (4.7, 7.6, 1, 1.26, 1.2), (8.8, 9.4, 2, 1.0, 2.0), (-11.8, 9.0, 1, 1.05, 3.3), (-3.6, 21.4, 2, 1.0, 0.8), (5.4, 21.2, 0, 1.05, 2.9), (-8.4, 21.0, 0, 1.0, 1.9), (11.0, 21.8, 1, 1.05, 4.0),
           (-2.4, 28.4, 1, 1.0, 5.1), (5.2, 29.4, 2, 1.0, 0.1), (-7.6, 30.0, 2, 1.05, 2.2), (10.2, 31.0, 0, 1.1, 1.0), (-5.6, 38.0, 0, 1.0, 0.3), (2.4, 38.6, 1, 1.05, 2.6), (8.0, 40.0, 0, 1.1, 1.4), (-9.6, 45.0, 1, 1.1, 3.0), (0.8, 47.0, 2, 1.1, 0.9), (-13.5, 27.0, 0, 1.1, 0.7), (16.0, 27.5, 2, 1.1, 1.7)]
    for a, b, i, e, gi in pes:
        vi.um(ce[i], a, b, e, gi)
    # Tapete de pétalas, no chão e na água.
    ms = [E.malha(f"tapete{i}", P.caida(30 + i, P.CEREJA, 9)) for i in range(3)]
    a, b = _nuvem(g, 26000, -16, 16, 1.2, 52)
    pr = np.full(len(a), 0.05)
    for q in pes:
        pr = np.maximum(pr, 0.85 * np.exp(-(((a - q[0]) ** 2 + (b - q[1]) ** 2) / 3.5**2) ** 1.2))
    k = (g.random(len(a)) < pr) & (mar(a, b) > 0.15)
    E.espalha("petalas", ms, c.no(a[k], b[k], 0.012 + 0.045 * (c.dtr(a[k], b[k]) > 1)), 0.86 + b[k] / 45, 40, tomba=0.3)
    n = R.fbm(a / 1.9, b / 1.1, 95, 4)
    k = (mar(a, b) < -0.05) & (g.random(len(a)) < 0.55 * np.clip(n * 3.0 + 0.25, 0, 1) * np.exp(mar(a, b) / 2.4))
    E.espalha("petalasagua", ms, np.stack([a[k], b[k], np.full(k.sum(), 0.004)], 1), 0.9, 41, tomba=0.0)
    az = [E.malha(f"azaleia{i}", P.arbusto(80 + i, 0.95, 0.72, "mata", q, 0.30, comp=0.060, n=2600)) for i, q in enumerate((AZALEIA, AZALEIA, P.BRANCO))]
    p = np.array([(1.45, 7.7, 0.72), (2.35, 8.1, 0.86), (-0.85, 7.6, 0.62), (3.3, 8.7, 0.9), (2.3, 17.8, 0.9), (-0.5, 17.9, 0.85), (3.3, 18.4, 1.0), (-1.6, 18.4, 0.95), (-3.9, 4.9, 0.66), (6.4, 9.0, 0.85), (-13.6, 7.0, 1.0), (3.1, 5.4, 0.62), (-7.0, 5.2, 0.85)])
    E.espalha("azaleia", az, c.no(p[:, 0], p[:, 1], -0.05), p[:, 2], 12)
    p = np.array([(-0.85, 8.8, 0.55), (1.45, 8.9, 0.66), (-1.6, 7.3, 0.5), (2.4, 9.4, 0.45), (-0.35, 17.0, 0.7), (2.2, 16.9, 0.62), (-3.2, 6.5, 0.55), (-5.2, 6.3, 0.70), (4.4, 9.6, 0.8), (-9.0, 6.6, 0.9), (6.9, 9.4, 0.6)])
    E.espalha("pedra", _rochas(), np.stack([p[:, 0], p[:, 1], np.maximum(alt(p[:, 0], p[:, 1]), -0.12) - 0.06], 1), p[:, 2], 10)
    a = (g.random(6000) * 2 - 1) * 16
    b = 6 + 14 * g.random(6000)
    k = (np.abs(mar(a, b) + 0.12) < 0.36) & (R.fbm(a / 2.4, b / 2.4, 61, 3) > 0.16) & (np.abs(a - 0.6) > 3.4) & ~((a > -6) & (b < 9.5))
    E.espalha("taboa", f["taboa"], np.stack([a, b, np.maximum(alt(a, b), -0.12)], 1)[k], 0.66, 9, tomba=0.05)
    ar = [E.malha(f"araucaria{i}", P.araucaria(i, alto=(13, 11, 15)[i])) for i in range(3)]
    for a, b, i, e in ((-19, 46, 0, 1.05), (-11.5, 58, 2, 1.1), (15.6, 50, 2, 1.1), (24, 58, 0, 1.1)):
        vi.um(ar[i], a, b, e, a)
    n = 80
    a, b = (g.random(n) * 2 - 1) * 44, 62 + 14 * g.random(n)
    k = (c.dtr(a, b) > 4)
    E.espalha("mata", w["grande"], c.no(a[k], b[k], -0.1), 0.95, 44)

    mm = P.Malha()
    _ponte(mm, (0.22, 8.45), (0.95, 16.9), (alt(0.22, 8.45), alt(0.95, 16.9)), larg=1.62, sobe=0.08, arco=0.95, cor=(0.250, 0.150, 0.095))
    # O guarda-corpo é vermelho.
    ponte = mm.pronta()
    v = ponte["v"]
    d = np.array([0.95 - 0.22, 16.9 - 8.45])
    d = d / np.linalg.norm(d)
    lado = np.abs((v[:, 0] - 0.22) * -d[1] + (v[:, 1] - 8.45) * d[0])
    k = lado > 0.735
    tab = np.isin(np.arange(len(v)), np.unique(ponte["q"][np.isin(ponte["mq"], [P.MADEIRA])]))
    # Tábuas (8 vértices cada) ficam de madeira; tubos do lado, vermelhos.
    n_tab = int(np.linalg.norm([0.95 - 0.22, 16.9 - 8.45]) / 0.150) * 8
    k[:n_tab] = False
    ponte["c"][k & tab] = np.array(VERMELHA) * (0.85 + 0.3 * np.random.default_rng(3).random((int((k & tab).sum()), 1)))
    E.objeto("ponte", E.malha("ponte", ponte, suave=False))
    mm = P.Malha()
    banco(mm, (-2.0, 24.4, alt(-2.0, 24.4)), giro=1.45)
    E.objeto("feitos", E.malha("feitos", mm.pronta(), suave=False))
    mm = P.Malha()
    PT.poe(mm, PT.pato("branco", "olha", True), (-2.05, 5.55, alt(-2.05, 5.55) + 0.168), 0.35, 1.0)
    PT.poe(mm, PT.pato("branco", "dorme"), (-2.90, 5.85, alt(-2.90, 5.85) - 0.012), 2.8, 1.0)
    fi = PT.patinho(True)
    for a, b, gi in ((-1.65, 5.28, 0.3), (-1.38, 5.42, 0.7), (-1.75, 5.52, -0.2)):
        PT.poe(mm, fi, (a, b, alt(a, b) + 0.055), gi, 1.05)
    E.objeto("bichos", E.malha("bichos", mm.pronta(), suave=True))
    xx, yy, HH, cc = R.morros(-900, 900, 84, 1500, 74, 13, nx=1500, ny=380, copa=9.0, ipes=0.0)
    E.objeto("encosta", E.malha("encosta", E.grade(xx, yy, HH * np.clip((yy - 84) / 60, 0, 1)[:, None] + 2.4, cc), ["chao"], suave=True))
    xx, yy, HH, cc = R.morros(-3200, 3200, 1500, 4200, 260, 29, nx=1700, ny=300, copa=17, ipes=0.0)
    E.objeto("morro", E.malha("morro", E.grade(xx, yy, HH, cc), ["chao"], suave=True))
    _serras(seed=11, alto=1.1)
    E.nevoa((0, 0, vi.olho), 50, 7500)
    E.camera((0.0, 0.0, vi.olho))
    return E.luzes()


def lavanda(det=1.0):
    """O lavandário de Cunha: fileiras roxas que sobem o morro, a casa caiada e a serra."""
    g = np.random.default_rng(141)
    cel = 0.10
    x, y = np.arange(-56, 56, cel), np.arange(-3, 92, cel)
    X, Y = np.meshgrid(x, y)
    curva = lambda b: 3.1 * np.sin(np.maximum(b - 2.0, 0) / 15.5) * np.clip(np.maximum(b - 2.0, 0) / 16, 0, 1) ** 1.2 - 0.030 * np.maximum(b - 30, 0)
    tr = np.stack([curva(np.linspace(-4, 90, 240)), np.linspace(-4, 90, 240)], 1)
    H = 0.024 * np.clip(Y, 0, 16) + 0.090 * np.clip(Y - 16, 0, 50) + 1.7 * np.exp(-(((X - 24) / 15) ** 2 + ((Y - 58) / 20) ** 2)) + 1.0 * np.exp(-(((X + 22) / 14) ** 2 + ((Y - 60) / 18) ** 2))
    H = H - 0.0075 * np.maximum(Y - 64, 0) ** 2 + 0.80 * R.fbm(X / 21, Y / 21, 21, 3) * np.clip((Y - 6) / 16, 0, 1) + 0.030 * R.fbm(X / 0.8, Y / 0.8, 22, 4)
    c = Terreno(x, y, H, None, tr, [(0, 0.66), (20, 0.64), (90, 0.78)], seed=31, terra=(0.245, 0.158, 0.098), grama=(0.074, 0.092, 0.034), funda=0.05)
    alt = c.alt
    f, w = _flora(det), _bosque(det)
    c.gramado(g, f, det * 0.55, perto=(0.7, 13), longe=(8, 40), alto=0, flores=(), franja=16)
    c.caminho(g, f, chance=0.04)
    # Fileiras: acompanham a curva do caminho.
    la = [E.malha(f"lavanda{i}", P.lavanda(i, raio=(0.44, 0.40, 0.46)[i], alto=(0.62, 0.66, 0.58)[i], hastes=int(230 * max(det, 0.6)))) for i in range(3)]
    A, B = [], []
    for s in range(-44, 45):
        if s == 0:
            continue
        lat = math.copysign(1.22 + 1.62 * (abs(s) - 1), s)
        b = np.arange(1.3 + 0.25 * (s % 2), 74, 0.46)
        a = curva(b) + lat
        k = (np.abs(a) < b * EIXO * 1.12 + 2.5) & (g.random(len(b)) > 0.015)
        A.append(a[k]), B.append(b[k])
    a, b = np.concatenate(A), np.concatenate(B)
    a, b = a + g.normal(size=len(a)) * 0.045, b + g.normal(size=len(a)) * 0.06
    E.CAMPO.append("lavanda")
    E.espalha("lavanda", la, c.no(a, b, -0.03), 1.02 + 0.10 * R.fbm(a / 4, b / 4, 51, 3), 9, tomba=0.05)
    vi = Vista(c)
    vi.um(w["grande"][0], 19.0, 57.0, 1.25, 0.5)
    vi.um(w["amarelo"][0], -20.6, 62.0, 1.05, 1.0)
    p = np.array([(17.2, 55.4), (20.8, 56.2), (-18.8, 62.2), (-22.4, 62.6), (-7.0, 64.5), (-15.0, 64.0)])
    E.espalha("moita", _moitas(), c.no(p[:, 0], p[:, 1], -0.05), 0.95, 12)
    _pastos(g, 96, det, base=1.2)
    mm = P.Malha()
    _casa(mm, (-11.2, 68.5, alt(-11.2, 66.0) - 0.35), 0.24, comp=8.6, fundo=5.4, alto=2.9)
    E.objeto("casa", E.malha("casa", mm.pronta(), suave=False))
    lg = _longe(det)
    q = np.array([(-18.0, 73, 0.60), (-5.2, 74, 0.50), (-14.0, 77, 0.66), (-24.5, 72, 0.55)])
    E.espalha("quintal", lg["mata"], c.no(q[:, 0], q[:, 1], -0.4), q[:, 2], 61)
    vi.um(w["palma"][0], -6.0, 71.0, 0.82, 1.0)
    xx, yy, HH, cc = R.morros(-3200, 3200, 1500, 4200, 260, 27, nx=1700, ny=300, copa=17, ipes=0.0)
    E.objeto("morro", E.malha("morro", E.grade(xx, yy, HH, cc), ["chao"], suave=True))
    _serras(seed=13, alto=1.05)
    E.nevoa((0, 0, vi.olho), 50, 7000)
    E.camera((0.0, 0.0, vi.olho))
    return E.luzes()


def _mar(costa, cor_raso=(0.060, 0.235, 0.205), cor_meio=(0.012, 0.105, 0.125), cor_fundo=(0.0050, 0.036, 0.066), x=(-900, 900), y=(1.0, 24000), perto=70.0, prof=None):
    """Mar até o horizonte. [costa](X, Y): distância da areia (positiva na terra)."""
    gx = np.unique(np.concatenate([-np.geomspace(perto, 26000, 60)[::-1], np.linspace(-perto, perto, 560), np.geomspace(perto, 26000, 60)]))
    gy = np.unique(np.concatenate([np.linspace(y[0], 90, 420), np.geomspace(90, y[1], 90)]))
    X, Y = np.meshgrid(gx, gy)
    d = np.clip(-costa(X, Y), 0, 4000)
    a, b = np.exp(-d / 6.0)[..., None], np.exp(-d / 46.0)[..., None]
    c = np.array(cor_fundo) * (1 - b) + np.array(cor_meio) * b
    c = c * (1 - a) + np.array(cor_raso) * a
    # Bancos de areia e manchas de fundo.
    n = R.fbm(X / 14, Y / 26, 71, 4)[..., None] * b
    c = c * (1 + 0.45 * n)
    onda = 0.05 * np.exp(-d / 40) * R.fbm(X / 3.0, Y / 3.0, 73, 3)
    m = E.grade(gx, gy, onda, (0, 0, 0))
    E.objeto("agua", E.malha("agua", m, ["agua"], suave=True, extra=dict(fundo=("FLOAT_COLOR", c.reshape(-1, 3)))))


def _ondas(linha, linhas, seed=5, ate=16.0, nd=230, sobe=1.0, forca=1.0):
    """Ondas que chegam na praia: a renda na areia, a que quebra e a que se arma. [linha]:
    a beira da água, ponto a ponto, com a areia à direita de quem segue por ela."""
    L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(linha, axis=0), axis=1))])
    ns = int(min(L[-1] / 0.10, 1500))
    s = np.linspace(0, 1, ns) ** 1.5 * L[-1]
    C = np.stack([np.interp(s, L, linha[:, q]) for q in range(2)], 1)
    T = P._une(np.stack([np.gradient(C[:, 0], s), np.gradient(C[:, 1], s)], 1))
    N = np.stack([-T[:, 1], T[:, 0]], 1)  # para o mar
    d = np.linspace(-0.9, ate, nd)
    S, D = np.meshgrid(s, d)
    Z, F = np.zeros_like(S) + 0.012, np.zeros_like(S)
    for k, (onde, alta, espessa, denso, rastro) in enumerate(linhas):
        o = onde + (0.55 + 0.05 * onde) * R.fbm(S / 5.5, S * 0 + 3.7 * k, seed + k, 4)
        viva = np.clip(0.80 + 1.0 * R.fbm(S / 9.0, S * 0 + 1.9 * k + 5, seed + 9 + k, 3), 0, 1)
        t = D - o  # > 0: do lado do mar
        Z = Z + sobe * alta * viva * np.exp(-(t / (0.55 + 0.5 * alta)) ** 2) * np.where(t < 0, 1.0, 1.0)
        F = np.maximum(F, denso * viva * np.where(t > 0, np.exp(-(t / (espessa * 0.45)) ** 2), np.exp(t / rastro)))
    F = F * forca
    X, Y = C[:, 0][None] + N[:, 0][None] * D, C[:, 1][None] + N[:, 1][None] * D
    # Na areia, a renda acompanha a subida da praia.
    Z = np.where(D < 0, 0.012 + 0.085 * -D, Z)
    i, j = np.meshgrid(np.arange(nd - 1), np.arange(ns - 1), indexing="ij")
    a = i * ns + j
    q = np.stack([a, a + ns, a + ns + 1, a + 1], -1).reshape(-1, 4)
    md = dict(v=np.stack([X, Y, Z], -1).reshape(-1, 3), c=np.ones((nd * ns, 3)), q=q, t=np.zeros((0, 3), np.int32), mt=np.zeros(0, np.int32), mq=np.zeros(len(q), np.int32))
    E.objeto("ondas", E.malha("ondas", md, ["espuma"], suave=True, extra=dict(fio=("FLOAT_VECTOR", np.stack([X * 0.8 + 400, Y * 0.8, F], -1).reshape(-1, 3)))))
    # O vai e vem: para a areia, mais forte perto dela.
    k = np.exp(-np.maximum(D, 0) / 9.0) * (Y > 0.5)
    v = np.stack([-N[:, 0][None] + 0 * D, -N[:, 1][None] + 0 * D, 0 * D], -1)
    E.corre(np.stack([X, Y, Z], -1).reshape(-1, 3), v.reshape(-1, 3), k.ravel())


def _ilha(cx, cy, rx, ry, alto, seed, copa=4.5, n=260):
    """Ilha de mata, com a pedra aparecendo na beira."""
    x, y = np.linspace(cx - rx * 1.25, cx + rx * 1.25, n), np.linspace(cy - ry * 1.25, cy + ry * 1.25, n // 2)
    X, Y = np.meshgrid(x, y)
    r = np.sqrt(((X - cx) / rx) ** 2 + ((Y - cy) / ry) ** 2) + 0.16 * R.fbm(X / (rx * 0.5), Y / (ry * 0.6), seed, 4)
    H = alto * (R.suave(1.0, 0.10, r) ** 0.85 * (0.8 + 0.5 * R.fbm(X / (rx * 0.42), Y / (ry * 0.5), seed + 3, 3))) - 0.05 * alto
    c, tom = R.copas(X, Y, copa, seed)
    mata = np.clip((H - 0.10 * alto) / (0.05 * alto), 0, 1)
    H = H + c * copa * 0.9 * mata
    cor = np.array([0.020, 0.050, 0.018]) + np.array([0.060, 0.080, 0.014]) * tom[..., None] ** 1.5
    cor = cor * (0.45 + 0.75 * c)[..., None]
    pedra = np.array([0.175, 0.150, 0.125]) * (1 + 0.5 * R.fbm(X / 6, Y / 6, seed + 5, 4))[..., None]
    cor = cor * mata[..., None] + pedra * (1 - mata[..., None])
    E.objeto(f"ilha{seed}", E.malha(f"ilha{seed}", E.grade(x, y, H, cor), ["chao"], suave=True))


def praia(det=1.0):
    """Praia do litoral norte: areia clara, coqueiros debruçados e a serra que entra no mar."""
    g = np.random.default_rng(151)
    _muitos_transparentes(16)
    cel = 0.10
    x, y = np.arange(-20, 46, cel), np.arange(-3, 104, cel)
    X, Y = np.meshgrid(x, y)
    # A beira da água, seguida para a frente: a areia fica à direita.
    bx = lambda b: np.interp(b, [-6, 3, 6, 10, 16, 24, 34, 46, 60, 78, 100, 130, 165], [-3.5, -2.9, -2.6, -2.1, -1.2, 0.5, 3.4, 8.0, 15, 26, 41, 62, 84])
    lin = R.curva(np.stack([bx(np.array([-6, 3, 6, 10, 16, 24, 34, 46, 60, 78, 100, 130, 165])), [-6, 3, 6, 10, 16, 24, 34, 46, 60, 78, 100, 130, 165]], 1), 500)
    terra = X > np.interp(Y, lin[:, 1], lin[:, 0]) + 0.22 * R.fbm(X / 3.0, Y / 3.4, 4, 3)
    m = R.margem(terra, cel)
    berma = 0.085 * np.clip(m, 0, 6.0) + 0.050 * np.clip(m - 6.0, 0, 30) + 0.55 * R.suave(7.5, 12.0, m)
    perto = 1.25 * (1 - R.suave(1.0, 8.2, Y)) * np.clip((m - 0.3) / 2.6, 0, 1)
    H = np.where(m > 0, berma + perto, 0.085 * m)
    seco = R.suave(1.6, 3.4, m + 0.5 * R.fbm(X / 2.2, Y / 2.2, 8, 3))
    H = H + seco * (0.050 * R.fbm(X / 1.6, Y / 1.6, 21, 4) + 0.030 * R.fbm(X / 0.32, Y / 0.32, 22, 3)) + 0.16 * R.fbm(X / 4.0, Y / 4.0, 23, 3) * R.suave(9, 12, m)
    molha = 1 - R.suave(0.7, 2.3, m + 0.35 * R.fbm(X / 1.4, Y / 1.4, 9, 3))
    clara, escura = np.array([0.470, 0.362, 0.238]), np.array([0.232, 0.172, 0.112])
    cor = clara * (1 + 0.16 * R.fbm(X / 1.1, Y / 1.1, 31, 5)[..., None] + 0.10 * R.fbm(X / 0.22, Y / 0.22, 33, 3)[..., None])
    cor = cor * (1 - molha[..., None]) + escura * (1 + 0.12 * R.fbm(X / 1.4, Y / 1.4, 35, 4)[..., None]) * molha[..., None]
    # A linha de folhas e conchas que a maré deixou.
    mare = np.exp(-((m - 2.9 - 0.5 * R.fbm(X / 1.9, Y / 1.9, 37, 4)) / 0.16) ** 2) * np.clip(R.fbm(X / 0.5, Y / 0.5, 38, 4) * 2.2 + 0.2, 0, 1)
    cor = cor * (1 - 0.55 * mare[..., None]) + np.array([0.105, 0.075, 0.045]) * 0.55 * mare[..., None]
    # Pegadas de quem já passou, pela areia firme.
    tr = R.curva([(0.15, -4), (0.05, 2), (0.15, 7), (0.75, 13), (2.2, 21), (5.0, 31), (9.4, 42), (16, 56), (27, 73), (42, 95)], 420)
    LL = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(tr, axis=0), axis=1))])
    for i, s in enumerate(np.arange(11.6, 60, 0.92)):
        p = np.array([np.interp(s, LL, tr[:, q]) for q in range(2)])
        t = P._une(np.array([np.interp(s + 0.1, LL, tr[:, q]) for q in range(2)]) - p)
        n = np.array([-t[1], t[0]]) * (0.13 if i % 2 else -0.13)
        a, b = X - p[0] - n[0], Y - p[1] - n[1]
        jan = (np.abs(a) < 0.4) & (np.abs(b) < 0.4)
        u, w = a[jan] * t[0] + b[jan] * t[1], -a[jan] * t[1] + b[jan] * t[0]
        f_ = np.exp(-((u / 0.135) ** 2 + (w / 0.056) ** 2) ** 2)
        H[jan] -= 0.030 * f_
        cor[jan] *= 1 - 0.18 * f_[:, None]
    E.objeto("areia", E.malha("areia", E.grade(x, y, H, cor), ["areia"], suave=True, extra=dict(molhado=("FLOAT", molha))))

    class Chao:  # o que Vista e as plantas pedem de um terreno
        alt = R.Campo(x, y, H)

        @staticmethod
        def no(a, b, dz=0.0):
            return np.stack([a, b, Chao.alt(a, b) + dz], 1)

    alt, mar = Chao.alt, R.Campo(x, y, m)
    longe = lambda A, B: A - np.interp(B, lin[:, 1], lin[:, 0])
    _mar(lambda A, B: np.where(B < 160, longe(A, B) * 0.86, -np.hypot(np.minimum(84 - A, 400) * 0.7 + 8, B * 0 + 6)))
    k = lin[:, 1] > 1.2
    _ondas(lin[k], ((0.10, 0.0, 0.42, 0.95, 0.42), (2.3, 0.12, 1.00, 1.0, 1.05), (6.0, 0.30, 1.35, 1.05, 1.90), (11.6, 0.30, 0.80, 0.62, 1.0)))

    f, w, mt = _flora(det), _bosque(det), _mata(det)
    vi = Vista(Chao)
    co = [E.malha(f"coqueiro{i}", P.coqueiro(i, alto=(8.2, 7.0, 9.2, 6.2)[i], pende=(0.30, 0.42, 0.18, 0.50)[i], para=0.0)) for i in range(4)]
    for a, b, i, e, gi in ((5.3, 9.6, 1, 0.86, 2.75), (6.3, 13.0, 0, 0.98, 3.3), (5.3, 17.4, 3, 1.0, 2.9), (7.2, 19.0, 2, 1.0, 2.6), (7.4, 25.0, 0, 1.0, 3.4), (9.6, 29.0, 1, 1.05, 2.8), (12.8, 35.0, 2, 1.0, 3.2), (15.5, 41.0, 0, 1.0, 2.7), (20.5, 48.0, 1, 1.1, 3.1), (24.5, 56.0, 2, 1.05, 2.8), (32, 66.0, 0, 1.1, 3.0), (39, 79.0, 2, 1.1, 3.2),
                            (9.6, 14.0, 2, 1.0, 1.0), (11.4, 22.0, 0, 1.05, 0.4), (14.0, 29.0, 2, 1.05, 5.0)):
        vi.um(co[i], a, b, e, gi)
    # Restinga: moitas, capim da duna e a ipomeia roxa que se espalha na areia.
    a, b = _nuvem(g, 2600, -2, 46, 2.5, 100)
    dm = mar(a, b)
    k = (dm > 9.2 + 1.3 * R.fbm(a / 3, b / 3, 41, 3)) & (g.random(len(a)) < 0.62)
    E.espalha("restinga", mt["moita"] + _moitas(), Chao.no(a[k], b[k], -0.08), 0.80 + 0.65 * g.random(k.sum()), 17)
    # Perto de quem olha, a restinga fecha os dois lados da trilha de areia.
    dtr = lambda A, B: np.abs(A - np.interp(B, tr[:, 1], tr[:, 0]))
    a, b = _nuvem(g, int(15000 * det), -9, 9, 0.7, 9.0)
    frente = 6.1 + 1.0 * R.fbm(a / 1.6, a * 0 + 3.0, 81, 3)
    k = (dtr(a, b) > 0.80 + 0.26 * R.fbm(a / 0.7, b / 0.7, 82, 3)) & (b < frente) & (mar(a, b) > 0.8)
    E.espalha("restingap", f["relva"] + f["capim"], Chao.no(a[k], b[k], -0.02), 1.05, 24, tomba=0.15)
    a, b = _nuvem(g, 900, -8, 8, 1.4, 8.0)
    k = (dtr(a, b) > 1.00) & (b < 6.4 + 0.8 * R.fbm(a / 1.6, a * 0 + 3.0, 81, 3)) & (mar(a, b) > 1.0) & (g.random(len(a)) < 0.60)
    E.espalha("restingai", [E.malha(f"ipoperto{i}", P.arbusto(190 + i, 0.55, 0.15, "claro", P.ROXO, 0.030, comp=0.062, n=700)) for i in range(2)] + f["amarela"] + f["branca"], Chao.no(a[k], b[k], -0.03), 0.85, 25)
    p = np.array([(-2.35, 5.2, 0.52), (-3.2, 4.4, 0.62), (2.3, 4.7, 0.60), (3.1, 5.6, 0.80), (2.1, 6.6, 0.50), (4.0, 7.2, 0.95), (-1.9, 6.0, 0.42)])
    E.espalha("restingam", mt["moita"][::2] + _moitas()[1:2], Chao.no(p[:, 0], p[:, 1], -0.06), p[:, 2], 26)
    a, b = _nuvem(g, int(9000 * det), -2, 46, 1.5, 70)
    dm = mar(a, b)
    k = (dm > 7.4 + 1.6 * R.fbm(a / 2.1, b / 2.1, 43, 3)) & (R.fbm(a / 1.4, b / 1.4, 45, 3) > -0.10)
    E.espalha("duna", f["relva"], Chao.no(a[k], b[k], -0.02), 1.35, 18, tomba=0.15)
    k = (dm > 6.3 + 1.2 * R.fbm(a / 1.7, b / 1.7, 47, 3)) & (dm < 9.6) & (R.fbm(a / 0.9, b / 0.9, 49, 3) > 0.12)
    ip = [E.malha(f"ipomeia{i}", P.arbusto(90 + i, 0.62, 0.13, "claro", P.ROXO, 0.030, comp=0.070, n=620)) for i in range(2)]
    E.espalha("ipomeia", ip, Chao.no(a[k], b[k], -0.03), 0.80, 19)
    p = np.array([(4.0, 6.0, 0.5), (3.6, 9.9, 0.42)])
    E.espalha("cocos", [E.malha("cocoseco", P.pedra(40, 0.13, 0.95, 3, cor=(0.150, 0.092, 0.045), limo=0.0), suave=True)], np.array([(3.1, 8.6, alt(3.1, 8.6)), (2.5, 10.6, alt(2.5, 10.6)), (3.4, 13.6, alt(3.4, 13.6))]), 1.0, 20)
    E.espalha("concha", [E.malha("concha", P.pedra(41, 0.030, 0.4, 2, cor=(0.62, 0.55, 0.47), limo=0.0), suave=True)], (lambda a, b: Chao.no(a, b, -0.004)[np.abs(mar(a, b) - 2.8) < 0.45])(*_nuvem(g, 1500, -3, 8, 1.6, 16)), 0.6 + 0.6 * g.random(1), 21)
    mm = P.Malha()
    canoa(mm, (2.75, 17.2, float(alt(2.75, 17.2)) + 0.12), giro=1.15, comp=4.4, cor=(0.030, 0.150, 0.300))
    # A outra, ancorada depois da arrebentação, no caminho do brilho do sol.
    canoa(mm, (-10.4, 40.5, 0.0), giro=0.30, comp=5.2, cor=(0.500, 0.480, 0.420))
    E.objeto("canoas", E.malha("canoas", mm.pronta(), suave=True))
    # A serra que fecha a baía: mata da areia até o alto.
    X2, Y2 = np.linspace(-60, 1500, 900), np.geomspace(100, 1700, 420)
    A, B = np.meshgrid(X2, Y2)
    borda = np.interp(B, [100, 130, 170, 215, 260, 320, 420, 1700], [41 + 9, 66, 92, 92, 74, 66, 80, 700]) + 7 * R.fbm(A / 40, B / 40, 53, 3)
    d = A - borda
    H2 = -3 + 6 * R.suave(-4, 6, d) + 215 * (np.clip(d, 0, 900) / 900) ** 0.72 * (0.75 + 0.75 * R.fbm(A / 150, B / 150, 55, 5)) * R.suave(-5, 60, d)
    ct, tom = R.copas(A, B, 7.5, 57)
    H2 = H2 + ct * 6.5 * R.suave(3, 12, d)
    cc = (np.array([0.020, 0.050, 0.018]) + np.array([0.058, 0.080, 0.014]) * tom[..., None] ** 1.6) * (0.42 + 0.75 * ct)[..., None]
    pd = R.suave(9, 3, d)[..., None]
    cc = cc * (1 - pd) + np.array([0.190, 0.165, 0.138]) * (1 + 0.5 * R.fbm(A / 7, B / 7, 58, 4))[..., None] * pd
    E.objeto("costa", E.malha("costa", E.grade(X2, Y2, H2, cc), ["chao"], suave=True))
    _ilha(-250, 900, 96, 70, 46, 61)
    _ilha(-92, 1350, 60, 46, 26, 63)
    _ilha(-820, 2100, 190, 120, 74, 65, copa=8)
    xx, yy, HH, cc = R.serra(2600, 9000, 2600, 940, 17, nx=1300, ny=300, rocha=0.10, dente=0.0)
    k = R.suave(-700, 1500, xx)[None]
    E.objeto("serra1", E.malha("serra1", E.grade(xx, yy, HH * k - 60 * (1 - k), cc), ["serra"], suave=True))
    E.nevoa((0, 0, vi.olho), 60, 9000)
    E.camera((0.0, 0.0, vi.olho))
    return E.luzes()


def girassois(det=1.0):
    """Estrada do pedal no meio dos girassóis, descendo para o vale."""
    g = np.random.default_rng(161)
    cel = 0.13
    x, y = np.arange(-72, 72, cel), np.arange(-3, 136, cel)
    X, Y = np.meshgrid(x, y)
    tr = R.curva([(0.0, -6), (0.0, 2), (0.15, 10), (-0.1, 20), (-1.2, 31), (-1.8, 43), (0.4, 55), (6.0, 66), (12.0, 77), (14.0, 89), (9.0, 101), (0.0, 111), (-8, 121), (-10, 133)], 340)
    H = 5.6 * (1 - R.suave(4, 62, Y)) + 0.085 * np.maximum(Y - 80, 0) + 1.5 * R.fbm(X / 34, Y / 34, 21, 3) * R.suave(8, 34, Y) + 0.03 * R.fbm(X / 0.8, Y / 0.8, 22, 4)
    H = H + 1.6 * R.suave(26, 60, np.abs(X)) * R.suave(20, 60, Y)
    dt, u = R.perto_da_curva(X, Y, tr)
    ht = R.Campo(x, y, R.gaussian_filter(H, 12))
    L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(tr, axis=0), axis=1))])
    hu = np.interp(u, L / L[-1], ht(np.clip(tr[:, 0], x[0], x[-1]), np.clip(tr[:, 1], 0, y[-1])))
    k = 1 - R.suave(1.9, 5.6, dt)
    H = H * (1 - k) + (hu + 0.05) * k
    # Estrada de terra: dois sulcos de roda e o capim no meio.
    H = H - 0.050 * np.exp(-((dt - 0.76) / 0.24) ** 2) + 0.028 * np.exp(-(dt / 0.32) ** 2)
    MEIA = 1.36
    c = Terreno(x, y, H, None, tr, [(0, MEIA), (60, MEIA), (140, 1.8)], seed=37, terra=(0.262, 0.146, 0.080), grama=(0.070, 0.094, 0.028), funda=0.03)
    alt = c.alt
    f, w = _flora(det), _bosque(det)
    c.gramado(g, f, det * 0.62, perto=(0.7, 16), longe=(10, 60), x=30, alto=0, livre=0, flores=(("branca", 0.34), ("lilas", 0.40)))
    n = int(5200 * max(det, 0.6))
    b = 0.7 + 62 * g.random(n) ** 1.7
    larga = 0.105 + 0.075 * R.fbm(b / 1.7, b * 0 + 1.0, 47, 3)
    a = np.interp(b, tr[:, 1], tr[:, 0]) + 0.10 * R.fbm(b / 2.6, b * 0 + 4.0, 49, 3) + g.normal(size=n) * np.maximum(larga, 0.045)
    k = g.random(n) < np.clip(0.62 + 1.5 * R.fbm(b / 1.9, b * 0 + 7.0, 48, 4), 0.10, 1) * np.clip(b / 4.0, 0.30, 1)
    E.espalha("meio", f["capim"], c.no(a[k], b[k], -0.012), 0.86 + b[k] / 55, 8, tomba=0.15)
    c.caminho(g, f, chance=0.05, seixos=7000, ate=30)
    gi = [E.malha(f"girassol{i}", P.girassol(i, alto=(1.50, 1.62, 1.42, 1.56, 1.36)[i], flor=(0.150, 0.140, 0.160, 0.145, 0.155)[i]), suave=True) for i in range(5)]
    A, B, T = [], [], []
    for y0, y1, dx, dy, t in ((2.6, 34, 0.60, 0.52, 1.0), (34, 74, 0.80, 0.72, 1.12), (74, 128, 1.15, 1.05, 1.35)):
        a, b = np.meshgrid(np.arange(-70, 70, dx), np.arange(y0, y1, dy))
        a, b = a.ravel(), b.ravel()
        k = np.abs(a) < b * EIXO * 1.12 + 3
        a, b = a[k] + g.normal(size=k.sum()) * dx * 0.14, b[k] + g.normal(size=k.sum()) * dy * 0.14
        # Bem perto da câmera, as fileiras se afastam para a flor não tapar a vista.
        d = c.dtr(a, b) * MEIA
        k = (d > 2.05 + 0.50 * np.exp(-b / 4) + 0.20 * R.fbm(a / 3, b / 3, 41, 3)) & (R.fbm(a / 26, b / 26, 43, 3) > -0.42 - 0.5 * (b < 60))
        A.append(a[k]), B.append(b[k]), T.append(np.full(k.sum(), t))
    a, b, t = np.concatenate(A), np.concatenate(B), np.concatenate(T)
    E.CAMPO.append("girassol")
    E.espalha("girassol", gi, c.no(a, b, -0.03), t * (0.94 + 0.12 * R.fbm(a / 5, b / 5, 45, 3)), 7, giro=_de_frente(g, len(a), 0.30))
    vi = Vista(c, olho=1.75)
    for a, b, cor, v, e in ((-13.5, 27.0, "grande", 0, 0.95), (15.5, 34.0, "amarelo", 0, 1.0), (-24, 52, "rosa", 0, 1.05), (27, 60, "grande", 2, 1.05), (-31, 80, "grande", 1, 1.1), (33, 92, "amarelo", 1, 1.1), (-20, 108, "roxo", 0, 1.1), (24, 116, "grande", 0, 1.1), (-34, 112, "palma", 0, 0.95), (-37, 117, "palma", 1, 0.95)):
        vi.um(w[cor][v], a, b, e, a)
    mm = P.Malha()
    _casa(mm, (-26.0, 121.0, float(alt(-26.0, 121.0)) - 0.2), 0.32, comp=11, fundo=6.4, alto=3.2)
    E.objeto("casa", E.malha("casa", mm.pronta(), suave=False))
    _pastos(g, 132, det, base=4.4)
    xx, yy, HH, cc = R.morros(-3200, 3200, 1500, 4200, 270, 31, nx=1700, ny=300, copa=17, ipes=0.0)
    E.objeto("morro", E.malha("morro", E.grade(xx, yy, HH, cc), ["chao"], suave=True))
    _serras(seed=19)
    E.nevoa((0, 0, vi.olho), 60, 9000)
    E.camera((0.0, 0.0, vi.olho))
    return E.luzes()


def litoral(det=1.0):
    """Estrada do pedal na encosta, com o mar aberto de um lado e a mata do outro."""
    g = np.random.default_rng(171)
    _muitos_transparentes(16)
    cel = 0.16
    x, y = np.arange(-62, 78, cel), np.arange(-3, 236, cel)
    X, Y = np.meshgrid(x, y)
    # A estrada contorna a enseada e volta na ponta de lá.
    tr = R.curva([(0.95, -8), (0.95, 2), (1.2, 12), (2.2, 24), (5.5, 38), (11.5, 54), (18.5, 72), (24, 92), (26, 112), (23, 130), (15, 146), (5.0, 159), (-2.0, 173), (-1.0, 190), (8.0, 206), (22, 220)], 420)
    dt, u = R.perto_da_curva(X, Y, tr)
    L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(tr, axis=0), axis=1))])
    lado = np.sign((X - np.interp(u, L / L[-1], tr[:, 0])) * np.interp(u, L / L[-1], np.gradient(tr[:, 1])) - (Y - np.interp(u, L / L[-1], tr[:, 1])) * np.interp(u, L / L[-1], np.gradient(tr[:, 0])))
    d = dt * lado  # positivo: a encosta, à direita; negativo: o mar
    alto = 23.0 - 7.0 * R.suave(0.0, 0.42, u) + 4.0 * R.suave(0.55, 0.95, u)
    n = R.fbm(X / 13, Y / 13, 21, 5)
    desce = np.maximum(-d - 3.5, 0)
    sobe = np.maximum(d - 4.4, 0)
    H = alto - (1.36 + 0.34 * n) * desce ** 1.10 + (0.86 + 0.42 * n) * sobe ** 0.94 + 0.10 * R.fbm(X / 2.2, Y / 2.2, 23, 4) * np.clip(dt / 5, 0, 1)
    H = np.maximum(H, -3.0 + 0.6 * n)
    c = Terreno(x, y, H, None, tr, [(0, 2.8), (60, 2.8), (240, 2.8)], seed=41, terra=(0.215, 0.140, 0.085), grama=(0.056, 0.074, 0.024), funda=0.0)
    alt = c.alt
    ht = R.Campo(x, y, R.gaussian_filter(np.where(dt < 4.0, alto, H), 5))
    C, nor = _pista(tr, L, ht, x, y)
    costa = R.Campo(x, y, R.margem(H > 0.0, cel))
    _mar(lambda A, B: np.where((A > x[0]) & (A < x[-1]) & (B < y[-1]) & (B > 0), costa(A.ravel(), B.ravel()).reshape(A.shape), -60 - 0.2 * np.hypot(A, B)),
         cor_raso=(0.060, 0.290, 0.265), cor_meio=(0.0130, 0.165, 0.205), cor_fundo=(0.0065, 0.066, 0.128), perto=120.0)
    # Espuma nas pedras da costa.
    i, j = np.where(np.abs(costa.z + 0.9) < 0.5)
    q = g.integers(0, len(i), 240)
    for k_, (a, b) in enumerate(zip(x[j[q]], y[i[q]])):
        if abs(a) < b * EIXO * 1.1 + 4 and b > 8:
            espuma((a, b), 2.2 + 2.4 * g.random(), 0.80, 300 + k_, estica=0.8, z=0.05)
    rc = _rochas()
    a, b = x[j[q]] + g.normal(size=240), y[i[q]] + g.normal(size=240)
    E.espalha("rochas", rc, np.stack([a, b, np.full(240, -0.3)], 1), 1.0 + 2.6 * g.random(240) ** 2, 10)

    f, w, mt = _flora(det), _bosque(det), _mata(det)
    c.gramado(g, f, det * 0.75, perto=(0.7, 18), longe=(10, 60), x=40, alto=0.75, livre=0, flores=(("branca", 0.30), ("amarela", 0.32), ("rosa", 0.36)))
    vi = Vista(c, olho=1.75)
    D = R.Campo(x, y, d)
    a, b = _nuvem(g, 2200, -60, 76, 2.5, 230)
    dd = D(a, b)
    k = ((dd > 3.7) | (dd < -4.6)) & (alt(a, b) > 0.8) & (g.random(len(a)) < 0.65)
    E.espalha("moita", mt["moita"] + _moitas(), c.no(a[k], b[k], -0.1), 0.85 + 0.9 * g.random(k.sum()), 17)
    a, b = _nuvem(g, 3400, -60, 78, 5, 232)
    dd = D(a, b)
    z = alt(a, b)
    k = ((dd > 6.0) | ((dd < -9.0) & (z > 2.0) & (b > 44))) & (g.random(len(a)) < 0.85)
    a, b, z, dd = a[k], b[k], z[k] - 0.1, dd[k]
    # Do lado do mar, só o que não tapa a vista.
    e = np.where(dd > 0, 0.62 + 0.45 * g.random(len(a)), 0.42 + 0.25 * g.random(len(a)))
    e = vi.cabe(w["grande"], z, b, e)
    ok = e > 0.22
    E.espalha("mata", w["grande"], np.stack([a, b, z], 1)[ok], e[ok], 44)
    ho = [E.malha(f"hortensia{i}", _hortensia(i, c2)) for i, c2 in enumerate(([(0.72, 0.10, 0.30), (0.80, 0.22, 0.42)], AZUL))]
    bg = [E.malha(f"primavera{i}", P.arbusto(95 + i, 1.25, 1.05, "mata", q, 0.42, comp=0.080, n=3000)) for i, q in enumerate(([(0.62, 0.030, 0.230), (0.74, 0.070, 0.330)], [(0.80, 0.26, 0.030), (0.86, 0.40, 0.060)], [(0.62, 0.030, 0.230), (0.74, 0.070, 0.330)]))]
    p = np.array([(5.0, 8.0, 0.95), (5.6, 10.2, 1.1), (6.4, 13.2, 1.1), (7.4, 18.0, 1.15), (9.8, 26.0, 1.15), (13.6, 36.0, 1.2), (-3.5, 9.0, 0.62), (-3.6, 12.6, 0.70), (-3.2, 19.5, 0.72)])
    E.espalha("primavera", bg, c.no(p[:, 0], p[:, 1], -0.08), p[:, 2], 12)
    co = [E.malha(f"coqueiro{i}", P.coqueiro(i, alto=(8.2, 7.0, 9.2)[i], pende=(0.26, 0.36, 0.18)[i], para=0.0)) for i in range(3)]
    for a, b, i, e, gi_ in ((-9.4, 26.0, 1, 0.95, 2.7), (-6.2, 37.0, 0, 0.9, 3.3), (0.2, 54.0, 2, 0.95, 2.9), (6.2, 15.0, 0, 0.9, 2.6), (8.8, 22.0, 2, 0.95, 3.0), (17, 47, 0, 1.0, 3.2), (26, 66, 2, 1.0, 2.8)):
        vi.um(co[i], a, b, e, gi_)
    # Defensa de madeira do lado do mar.
    mm = P.Malha()
    pts = [(C[i, 0] + nor[i, 0] * 3.05, C[i, 1] + nor[i, 1] * 3.05) for i in np.arange(8, 690, 8)]
    pts = [p for p in pts if p[1] > 2.6 and p[1] < 215 and abs(p[0]) < 60]
    _cerca(mm, pts, alt, g, cor=(0.34, 0.30, 0.25))
    E.objeto("defensa", E.malha("defensa", mm.pronta(), suave=True))
    # A costa que segue ao longe, as ilhas e a serra.
    X2, Y2 = np.linspace(-420, 1500, 900), np.geomspace(232, 2200, 420)
    A, B = np.meshgrid(X2, Y2)
    borda = np.interp(B, [232, 300, 420, 620, 900, 2200], [14, 40, 90, 190, 150, 620]) + 16 * R.fbm(A / 80, B / 80, 53, 3)
    d2 = A - borda
    H2 = -4 + 9 * R.suave(-6, 10, d2) + 330 * (np.clip(d2, 0, 1200) / 1200) ** 0.70 * (0.75 + 0.75 * R.fbm(A / 190, B / 190, 55, 5)) * R.suave(-5, 90, d2)
    ct, tom = R.copas(A, B, 8.5, 57)
    H2 = H2 + ct * 7.0 * R.suave(3, 14, d2)
    cc = (np.array([0.020, 0.050, 0.018]) + np.array([0.058, 0.080, 0.014]) * tom[..., None] ** 1.6) * (0.42 + 0.75 * ct)[..., None]
    pd = R.suave(12, 4, d2)[..., None]
    cc = cc * (1 - pd) + np.array([0.190, 0.165, 0.138]) * (1 + 0.5 * R.fbm(A / 9, B / 9, 58, 4))[..., None] * pd
    E.objeto("costa", E.malha("costa", E.grade(X2, Y2, H2, cc), ["chao"], suave=True))
    _ilha(-330, 760, 120, 84, 62, 61, copa=6)
    _ilha(-150, 1250, 74, 56, 34, 63, copa=6)
    _ilha(-1050, 2300, 260, 150, 110, 65, copa=9)
    xx, yy, HH, cc = R.serra(3200, 10000, 2800, 1150, 21, nx=1300, ny=300, rocha=0.10, dente=0.0)
    k = R.suave(-900, 1700, xx)[None]
    E.objeto("serra1", E.malha("serra1", E.grade(xx, yy, HH * k - 60 * (1 - k), cc), ["serra"], suave=True))
    E.nevoa((0, 0, vi.olho), 80, 9000)
    E.camera((0.0, 0.0, vi.olho))
    return E.luzes()


LUGARES = dict(cachoeira=cachoeira, cascata=cascata, patos=patos, cerejeiras=cerejeiras, lavanda=lavanda, praia=praia, girassois=girassois, litoral=litoral)
