"""Estúdio 3D do PACE: materiais, água, luzes e render em camadas (Blender como módulo).

Cada cenário é rendido uma vez por luz (céu, horizonte, sol da manhã, sol alto,
sol da tarde, lua, neblina). Como a luz se soma, o acabamento mistura essas
camadas para montar qualquer hora do dia sem render de novo.
"""
import math
import os
import time

import bpy
import numpy as np

from plantas import CASCA, FLOR, FOLHA, FOLHAO, MADEIRA, PEDRA, PENA

LUZES = ("domo", "faixa", "brilhoD", "brilhoE", "solD", "solA", "solE", "lua", "nevoa")


def limpa():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.device = "CPU"
    s.render.film_transparent = True
    s.render.use_persistent_data = True
    s.view_settings.view_transform = "Raw" if "Raw" in _vistas(s) else "Standard"
    c = s.cycles
    c.use_adaptive_sampling = True
    c.adaptive_threshold = 0.02
    c.max_bounces, c.diffuse_bounces, c.glossy_bounces, c.transmission_bounces, c.transparent_max_bounces = 6, 3, 3, 4, 8
    c.caustics_reflective = c.caustics_refractive = False
    c.sample_clamp_indirect = 4.0
    c.use_denoising = True
    c.denoiser = "OPENIMAGEDENOISE"
    c.denoising_input_passes = "RGB_ALBEDO_NORMAL"
    c.denoising_prefilter = "ACCURATE"
    c.pixel_filter_type = "BLACKMAN_HARRIS"
    c.filter_width = 1.4
    MAT.clear()
    CORRE.clear()
    BRUMA.clear()
    CAMPO.clear()
    return s


def _vistas(s):
    try:
        s.view_settings.view_transform = "Raw"
        return ["Raw"]
    except TypeError:
        return []


# --------------------------------------------------------------------------- materiais

MAT = {}


class Nos:
    """Atalho para montar materiais."""

    def __init__(self, arvore):
        self.t = arvore

    def no(self, tipo, **k):
        n = self.t.nodes.new(tipo)
        for a, v in k.items():
            setattr(n, a, v)
        return n

    def liga(self, a, b):
        self.t.links.new(a, b)
        return b

    def valor(self, x):
        n = self.no("ShaderNodeValue")
        n.outputs[0].default_value = x
        return n.outputs[0]

    def conta(self, op, a, b=None, c=None, prende=False):
        n = self.no("ShaderNodeMath", operation=op, use_clamp=prende)
        for i, x in enumerate((a, b, c)):
            if x is None:
                continue
            if isinstance(x, (int, float)):
                n.inputs[i].default_value = x
            else:
                self.liga(x, n.inputs[i])
        return n.outputs[0]

    def mistura(self, fator, a, b, modo="MIX"):
        n = self.no("ShaderNodeMix", data_type="RGBA", blend_type=modo)
        ent = [i for i in n.inputs if i.enabled]
        for soq, x in zip(ent, (fator, a, b)):
            if isinstance(x, (int, float)):
                soq.default_value = x
            elif isinstance(x, tuple):
                soq.default_value = (*x, 1) if len(x) == 3 else x
            else:
                self.liga(x, soq)
        return next(o for o in n.outputs if o.enabled)

    def ruido(self, escala, detalhe=4.0, coord=None, asp=0.5, dim="3D", lac=2.0):
        n = self.no("ShaderNodeTexNoise", noise_dimensions=dim)
        n.inputs["Scale"].default_value = escala
        n.inputs["Detail"].default_value = detalhe
        n.inputs["Roughness"].default_value = asp
        n.inputs["Lacunarity"].default_value = lac
        if coord is not None:
            self.liga(coord, n.inputs["Vector"])
        return n

    def rampa(self, fator, pontos):
        n = self.no("ShaderNodeValToRGB")
        e = n.color_ramp.elements
        while len(e) > 1:
            e.remove(e[-1])
        e[0].position, e[0].color = pontos[0][0], (*pontos[0][1], 1) if len(pontos[0][1]) == 3 else pontos[0][1]
        for p, c in pontos[1:]:
            x = e.new(p)
            x.color = (*c, 1) if len(c) == 3 else c
        self.liga(fator, n.inputs[0])
        return n.outputs[0]

    def cor(self, nome="cor"):
        return self.no("ShaderNodeAttribute", attribute_name=nome, attribute_type="GEOMETRY").outputs["Color"]


def _material(nome, monta, desloca=False):
    """Cria (uma vez) um material; [monta] recebe Nos e devolve o shader (e o relevo)."""
    if nome in MAT:
        return MAT[nome]
    m = bpy.data.materials.new(nome)
    if m.node_tree is None:
        m.use_nodes = True
    m.node_tree.nodes.clear()
    k = Nos(m.node_tree)
    out = k.no("ShaderNodeOutputMaterial")
    sh = monta(k)
    g = k.no("ShaderNodeGroup", node_tree=_grupo_nevoa())
    k.liga(sh, g.inputs[0])
    k.liga(g.outputs[0], out.inputs["Surface"])
    m.cycles.emission_sampling = "NONE"
    m.pass_index = 7 if nome == "agua" else 0
    MAT[nome] = m
    return m


NEVOA = dict(comeca=60.0, alcance=2600.0, liga=0.0, x=0.0, y=0.0, z=0.0)


def _grupo_nevoa():
    """Ar entre a câmera e o objeto: some com o contraste e soma luz (camada "nevoa")."""
    if "PACE nevoa" in bpy.data.node_groups:
        return bpy.data.node_groups["PACE nevoa"]
    t = bpy.data.node_groups.new("PACE nevoa", "ShaderNodeTree")
    t.interface.new_socket("Shader", in_out="INPUT", socket_type="NodeSocketShader")
    t.interface.new_socket("Shader", in_out="OUTPUT", socket_type="NodeSocketShader")
    k = Nos(t)
    e, s = k.no("NodeGroupInput"), k.no("NodeGroupOutput")
    cam = k.no("ShaderNodeCombineXYZ", name="camera")
    pos = k.no("ShaderNodeNewGeometry").outputs["Position"]
    d = k.no("ShaderNodeVectorMath", operation="DISTANCE")
    k.liga(pos, d.inputs[0])
    k.liga(cam.outputs[0], d.inputs[1])
    ini = k.no("ShaderNodeValue", name="comeca")
    alc = k.no("ShaderNodeValue", name="alcance")
    x = k.conta("MAXIMUM", k.conta("SUBTRACT", d.outputs["Value"], ini.outputs[0]), 0.0)
    # O ar é mais denso embaixo: os vales somem na névoa e os picos ficam nítidos.
    sep = k.no("ShaderNodeSeparateXYZ")
    k.liga(pos, sep.inputs[0])
    zz = k.conta("DIVIDE", k.conta("MAXIMUM", sep.outputs[2], 1.0), 620.0)
    x = k.conta("MULTIPLY", x, k.conta("DIVIDE", k.conta("SUBTRACT", 1.0, k.conta("EXPONENT", k.conta("MULTIPLY", zz, -1.0))), zz))
    # Mar de nuvens: abaixo de "topo" o vale enche de névoa.
    topo, forte = k.no("ShaderNodeValue", name="topo"), k.no("ShaderNodeValue", name="forte")
    topo.outputs[0].default_value = -1e6
    vale = k.no("ShaderNodeTexNoise", noise_dimensions="3D")
    vale.inputs["Scale"].default_value, vale.inputs["Detail"].default_value = 0.0032, 5.0
    k.liga(pos, vale.inputs["Vector"])
    fundo = k.conta("DIVIDE", k.conta("SUBTRACT", k.conta("ADD", topo.outputs[0], k.conta("MULTIPLY", k.conta("SUBTRACT", vale.outputs[0], 0.5), 210.0)), sep.outputs[2]), 85.0)
    fundo = k.conta("MULTIPLY", k.conta("MINIMUM", k.conta("MAXIMUM", fundo, 0.0), 3.0), forte.outputs[0])
    perto = k.conta("MINIMUM", k.conta("DIVIDE", d.outputs["Value"], 700.0), 1.0)
    f = k.conta("SUBTRACT", 1.0, k.conta("EXPONENT", k.conta("MULTIPLY", k.conta("ADD", k.conta("DIVIDE", x, alc.outputs[0]), k.conta("MULTIPLY", fundo, perto)), -1.0)))
    em = k.no("ShaderNodeEmission", name="luz")
    em.inputs[0].default_value = (1, 1, 1, 1)
    mix = k.no("ShaderNodeMixShader")
    k.liga(f, mix.inputs[0])
    k.liga(e.outputs[0], mix.inputs[1])
    k.liga(em.outputs[0], mix.inputs[2])
    k.liga(mix.outputs[0], s.inputs[0])
    return t


def nevoa(cam=(0, 0, 1.6), comeca=60.0, alcance=2600.0, topo=-1e6, forte=0.0):
    n = _grupo_nevoa().nodes
    for i in range(3):
        n["camera"].inputs[i].default_value = cam[i]
    n["comeca"].outputs[0].default_value = comeca
    n["alcance"].outputs[0].default_value = alcance
    n["topo"].outputs[0].default_value, n["forte"].outputs[0].default_value = topo, forte


def _principled(k, cor, rug=0.6, esp=0.3, normal=None):
    b = k.no("ShaderNodeBsdfPrincipled")
    if isinstance(cor, tuple):
        b.inputs["Base Color"].default_value = (*cor, 1)
    else:
        k.liga(cor, b.inputs["Base Color"])
    if isinstance(rug, (int, float)):
        b.inputs["Roughness"].default_value = rug
    else:
        k.liga(rug, b.inputs["Roughness"])
    if isinstance(esp, (int, float)):
        b.inputs["Specular IOR Level"].default_value = esp
    else:
        k.liga(esp, b.inputs["Specular IOR Level"])
    if normal is not None:
        k.liga(normal, b.inputs["Normal"])
    return b.outputs[0]


def _bump(k, altura, forca=0.5, dist=0.02):
    b = k.no("ShaderNodeBump")
    b.inputs["Strength"].default_value = forca
    b.inputs["Distance"].default_value = dist
    k.liga(altura, b.inputs["Height"])
    return b.outputs[0]


def _varia(k, cor, valor=0.28, matiz=0.022):
    """Cada planta com um tom levemente seu."""
    r = k.no("ShaderNodeObjectInfo").outputs["Random"]
    h = k.no("ShaderNodeHueSaturation")
    k.liga(cor, h.inputs["Color"])
    k.liga(k.conta("ADD", 0.5 - matiz, k.conta("MULTIPLY", r, 2 * matiz)), h.inputs["Hue"])
    k.liga(k.conta("ADD", 1 - valor / 2, k.conta("MULTIPLY", k.conta("FRACT", k.conta("MULTIPLY", r, 7.13)), valor)), h.inputs["Value"])
    return h.outputs[0]


def _folha(k, rug=0.42, esp=0.35):
    c = _varia(k, k.cor())
    luz = k.mistura(1.0, c, (1.9, 1.75, 0.75), "MULTIPLY")
    t = k.no("ShaderNodeBsdfTranslucent")
    k.liga(luz, t.inputs[0])
    m = k.no("ShaderNodeMixShader")
    m.inputs[0].default_value = 0.42
    k.liga(_principled(k, c, rug, esp), m.inputs[1])
    k.liga(t.outputs[0], m.inputs[2])
    return m.outputs[0]


def _folhao(k):
    """Folha grande (girassol, bananeira): sem o brilho de espelho."""
    return _folha(k, 0.66, 0.16)


def _flor(k):
    c = _varia(k, k.cor(), 0.16, 0.008)
    t = k.no("ShaderNodeBsdfTranslucent")
    k.liga(c, t.inputs[0])
    m = k.no("ShaderNodeMixShader")
    m.inputs[0].default_value = 0.46
    k.liga(_principled(k, c, 0.6, 0.15), m.inputs[1])
    k.liga(t.outputs[0], m.inputs[2])
    return m.outputs[0]


def _casca(k):
    p = k.no("ShaderNodeTexCoord").outputs["Object"]
    mp = k.no("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (9, 9, 1.6)
    k.liga(p, mp.inputs[0])
    n = k.ruido(2.2, 8, mp.outputs[0], 0.62).outputs[0]
    c = k.mistura(n, k.mistura(1.0, k.cor(), (0.45, 0.43, 0.42), "MULTIPLY"), k.mistura(1.0, k.cor(), (1.55, 1.52, 1.45), "MULTIPLY"))
    return _principled(k, c, 0.85, 0.2, _bump(k, n, 0.9, 0.03))


def _pedra(k):
    p = k.no("ShaderNodeTexCoord").outputs["Object"]
    n = k.ruido(7, 10, p, 0.66).outputs[0]
    c = k.mistura(1.0, k.cor(), k.rampa(n, [(0.25, (0.55, 0.54, 0.53)), (0.75, (1.45, 1.43, 1.40))]), "MULTIPLY")
    return _principled(k, c, 0.82, 0.25, _bump(k, n, 0.8, 0.03))


def _madeira(k):
    p = k.no("ShaderNodeTexCoord").outputs["Object"]
    mp = k.no("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1.2, 18, 18)
    k.liga(p, mp.inputs[0])
    n = k.ruido(1.6, 7, mp.outputs[0], 0.6).outputs[0]
    c = k.mistura(1.0, k.cor(), k.rampa(n, [(0.3, (0.55, 0.53, 0.50)), (0.7, (1.35, 1.32, 1.28))]), "MULTIPLY")
    return _principled(k, c, 0.72, 0.25, _bump(k, n, 0.5, 0.012))


def _pena(k):
    return _principled(k, k.cor(), 0.7, 0.2)


def _chao(k):
    """Terra e gramado: a cor vem do relevo; grão fino por ruído."""
    p = k.no("ShaderNodeNewGeometry").outputs["Position"]
    a = k.ruido(1.1, 6, p, 0.6).outputs[0]
    b = k.ruido(38, 6, p, 0.65).outputs[0]
    v = k.no("ShaderNodeTexVoronoi", feature="F1")
    v.inputs["Scale"].default_value = 55
    k.liga(p, v.inputs["Vector"])
    s = k.mistura(1.0, k.cor(), k.rampa(a, [(0.3, (0.80, 0.80, 0.80)), (0.7, (1.20, 1.18, 1.14))]), "MULTIPLY")
    s = k.mistura(1.0, s, k.rampa(b, [(0.32, (0.72, 0.71, 0.70)), (0.66, (1.24, 1.23, 1.20))]), "MULTIPLY")
    h = k.conta("ADD", k.conta("MULTIPLY", b, 0.7), k.conta("MULTIPLY", v.outputs["Distance"], 0.5))
    molhado = k.no("ShaderNodeAttribute", attribute_name="molhado", attribute_type="GEOMETRY").outputs["Fac"]
    rug = k.conta("SUBTRACT", 0.92, k.conta("MULTIPLY", molhado, 0.62))
    return _principled(k, s, rug, 0.3, _bump(k, h, 0.55, 0.02))


def _areia(k):
    """Areia: grão fino, clara e fosca; perto do mar, escura e espelhada."""
    p = k.no("ShaderNodeNewGeometry").outputs["Position"]
    a, b = k.ruido(1.4, 5, p, 0.6).outputs[0], k.ruido(70, 5, p, 0.7).outputs[0]
    s = k.mistura(1.0, k.cor(), k.rampa(a, [(0.3, (0.90, 0.90, 0.90)), (0.7, (1.09, 1.08, 1.07))]), "MULTIPLY")
    s = k.mistura(1.0, s, k.rampa(b, [(0.3, (0.84, 0.83, 0.82)), (0.7, (1.14, 1.14, 1.13))]), "MULTIPLY")
    m = k.no("ShaderNodeAttribute", attribute_name="molhado", attribute_type="GEOMETRY").outputs["Fac"]
    seco = k.conta("SUBTRACT", 1.0, k.conta("MULTIPLY", m, 0.92))
    h = k.conta("MULTIPLY", k.conta("ADD", k.conta("MULTIPLY", b, 0.5), k.conta("MULTIPLY", k.ruido(9, 4, p, 0.6).outputs[0], 0.8)), seco)
    return _principled(k, s, k.conta("SUBTRACT", 0.92, k.conta("MULTIPLY", m, 0.80)), k.conta("ADD", 0.12, k.conta("MULTIPLY", m, 0.45)), _bump(k, h, 0.45, 0.018))


def _asfalto(k):
    p = k.no("ShaderNodeNewGeometry").outputs["Position"]
    a, b = k.ruido(0.7, 5, p, 0.6).outputs[0], k.ruido(160, 3, p, 0.6).outputs[0]
    s = k.mistura(1.0, k.cor(), k.rampa(a, [(0.3, (0.78, 0.78, 0.78)), (0.7, (1.2, 1.2, 1.2))]), "MULTIPLY")
    s = k.mistura(1.0, s, k.rampa(b, [(0.3, (0.6, 0.6, 0.6)), (0.7, (1.4, 1.4, 1.4))]), "MULTIPLY")
    return _principled(k, s, 0.78, 0.35, _bump(k, b, 0.4, 0.004))


def _serra(k):
    """Serra ao longe: mata nas encostas, campo e pedra no alto."""
    p = k.no("ShaderNodeNewGeometry").outputs["Position"]
    a = k.ruido(0.012, 8, p, 0.62).outputs[0]
    b = k.ruido(0.06, 6, p, 0.7).outputs[0]
    s = k.mistura(1.0, k.cor(), k.rampa(a, [(0.32, (0.62, 0.64, 0.66)), (0.68, (1.35, 1.30, 1.18))]), "MULTIPLY")
    s = k.mistura(1.0, s, k.rampa(b, [(0.3, (0.66, 0.66, 0.66)), (0.7, (1.30, 1.30, 1.30))]), "MULTIPLY")
    return _principled(k, s, 0.95, 0.0, _bump(k, b, 0.9, 14.0))


AGUA = dict(calma=1.0)


def _agua(k):
    """Lago calmo: reflexo pelo ângulo, corpo escuro e ondas miúdas em três tamanhos."""
    p = k.no("ShaderNodeNewGeometry").outputs["Position"]
    mp = k.no("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1.0, 1.55, 1.0)
    mp.inputs["Rotation"].default_value = (0, 0, 0.25)
    k.liga(p, mp.inputs[0])
    n1 = k.ruido(0.55, 3, mp.outputs[0], 0.55).outputs[0]
    n2 = k.ruido(3.1, 3, mp.outputs[0], 0.55).outputs[0]
    n3 = k.ruido(11.0, 2, mp.outputs[0], 0.5).outputs[0]
    # Manchas de brisa: onde a água está mais lisa ou mais encrespada.
    brisa = k.rampa(k.ruido(0.075, 3, p, 0.5).outputs[0], [(0.40, (0.16, 0.16, 0.16)), (0.62, (1, 1, 1))])
    h = k.conta("ADD", k.conta("MULTIPLY", n1, 1.0), k.conta("ADD", k.conta("MULTIPLY", n2, 0.34), k.conta("MULTIPLY", n3, 0.085)))
    b = k.no("ShaderNodeBump")
    agito = k.no("ShaderNodeAttribute", attribute_name="agito", attribute_type="GEOMETRY").outputs["Fac"]
    k.liga(k.conta("ADD", k.conta("MULTIPLY", brisa, 0.15 * AGUA["calma"]), k.conta("MULTIPLY", agito, 0.75), prende=True), b.inputs["Strength"])
    b.inputs["Distance"].default_value = 0.5
    k.liga(h, b.inputs["Height"])
    fundo = k.cor("fundo")
    dif = k.no("ShaderNodeBsdfDiffuse")
    k.liga(fundo, dif.inputs[0])
    k.liga(b.outputs[0], dif.inputs["Normal"])
    gl = k.no("ShaderNodeBsdfGlossy") if hasattr(bpy.types, "ShaderNodeBsdfGlossy") else k.no("ShaderNodeBsdfAnisotropic")
    gl.inputs["Color"].default_value = (0.96, 0.98, 1, 1)
    gl.inputs["Roughness"].default_value = 0.06
    k.liga(b.outputs[0], gl.inputs["Normal"])
    fr = k.no("ShaderNodeFresnel")
    fr.inputs["IOR"].default_value = 1.42
    k.liga(b.outputs[0], fr.inputs["Normal"])
    m = k.no("ShaderNodeMixShader")
    k.liga(fr.outputs[0], m.inputs[0])
    k.liga(dif.outputs[0], m.inputs[1])
    k.liga(gl.outputs[0], m.inputs[2])
    return m.outputs[0]


def _rocha(k):
    """Paredão: pedra com fendas e grão; escura e lustrosa onde a água molha."""
    p = k.no("ShaderNodeNewGeometry").outputs["Position"]
    n = k.ruido(1.5, 10, p, 0.66).outputs[0]
    fino = k.ruido(9.0, 6, p, 0.7).outputs[0]
    torto = k.no("ShaderNodeVectorMath", operation="ADD")
    k.liga(p, torto.inputs[0])
    k.liga(k.ruido(0.9, 4, p, 0.6).outputs[1], torto.inputs[1])
    v = k.no("ShaderNodeTexVoronoi", feature="DISTANCE_TO_EDGE")
    v.inputs["Scale"].default_value = 0.62
    k.liga(torto.outputs[0], v.inputs["Vector"])
    fenda = k.rampa(v.outputs["Distance"], [(0.0, (0.30, 0.29, 0.28)), (0.045, (1, 1, 1))])
    c = k.mistura(1.0, k.cor(), k.rampa(n, [(0.28, (0.50, 0.49, 0.48)), (0.72, (1.50, 1.47, 1.42))]), "MULTIPLY")
    c = k.mistura(1.0, c, k.rampa(fino, [(0.3, (0.74, 0.74, 0.73)), (0.7, (1.26, 1.25, 1.23))]), "MULTIPLY")
    c = k.mistura(1.0, c, fenda, "MULTIPLY")
    molhado = k.no("ShaderNodeAttribute", attribute_name="molhado", attribute_type="GEOMETRY").outputs["Fac"]
    h = k.conta("ADD", k.conta("MULTIPLY", n, 1.0), k.conta("ADD", k.conta("MULTIPLY", fino, 0.22), k.conta("MULTIPLY", fenda, 0.20)))
    return _principled(k, c, k.conta("SUBTRACT", 0.88, k.conta("MULTIPLY", molhado, 0.60)), 0.35, _bump(k, h, 0.9, 0.16))


def _branca(k, corta=0.96, lado=7.0, desce=0.42, solto=0.36, atras=None):
    """Água branca: fios que deixam ver o que há atrás (ou [atras], outro material). O
    atributo "fio" traz (metros de lado, metros caídos, quanto de água)."""
    a = k.no("ShaderNodeAttribute", attribute_name="fio", attribute_type="GEOMETRY").outputs["Vector"]
    sep = k.no("ShaderNodeSeparateXYZ")
    k.liga(a, sep.inputs[0])

    def fios(l, d, det, asp):
        c = k.no("ShaderNodeCombineXYZ")
        k.liga(k.conta("MULTIPLY", sep.outputs[0], l), c.inputs[0])
        k.liga(k.conta("MULTIPLY", sep.outputs[1], d), c.inputs[1])
        k.liga(k.conta("MULTIPLY", k.conta("FLOOR", k.conta("DIVIDE", sep.outputs[0], 40.0)), 7.7), c.inputs[2])
        return k.ruido(1.0, det, c.outputs[0], asp).outputs[0]

    n = k.conta("ADD", k.conta("MULTIPLY", fios(lado, desce, 6, 0.62), 0.68), k.conta("MULTIPLY", fios(lado * 4.2, desce * 3.1, 4, 0.6), 0.32))
    n = k.conta("DIVIDE", k.conta("SUBTRACT", n, 0.33), 0.34)
    lim = k.conta("SUBTRACT", 1.0, sep.outputs[2])
    t = k.no("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP")
    k.liga(n, t.inputs["Value"])
    k.liga(k.conta("SUBTRACT", lim, solto * 0.55), t.inputs["From Min"])
    k.liga(k.conta("ADD", lim, solto), t.inputs["From Max"])
    alfa = k.conta("MULTIPLY", t.outputs[0], k.conta("MULTIPLY", k.conta("MINIMUM", k.conta("MULTIPLY", sep.outputs[2], 6.0), 1.0), corta))
    cor = k.mistura(alfa, (0.56, 0.70, 0.76), (0.90, 0.94, 0.96))
    nor = _bump(k, n, 0.55, 0.06)
    dif, tra = k.no("ShaderNodeBsdfDiffuse"), k.no("ShaderNodeBsdfTranslucent")
    for q in (dif, tra):
        k.liga(cor, q.inputs[0])
    k.liga(nor, dif.inputs["Normal"])
    br = k.no("ShaderNodeMixShader")
    br.inputs[0].default_value = 0.36
    k.liga(dif.outputs[0], br.inputs[1])
    k.liga(tra.outputs[0], br.inputs[2])
    m = k.no("ShaderNodeMixShader")
    k.liga(alfa, m.inputs[0])
    k.liga(atras or k.no("ShaderNodeBsdfTransparent").outputs[0], m.inputs[1])
    k.liga(br.outputs[0], m.inputs[2])
    return m.outputs[0]


def _corredeira(k):
    """Rio que desce em degraus: água clara nos patamares; nas quedas, fios brancos
    com a pedra aparecendo entre eles."""
    m = k.no("ShaderNodeMixShader")
    k.liga(k.no("ShaderNodeAttribute", attribute_name="cai", attribute_type="GEOMETRY").outputs["Fac"], m.inputs[0])
    k.liga(_agua(k), m.inputs[1])
    k.liga(k.no("ShaderNodeBsdfTransparent").outputs[0], m.inputs[2])
    return _branca(k, 1.0, 6.4, 0.80, 0.42, atras=m.outputs[0])


def _espuma(k):
    """Espuma na água: a mesma água branca, sem direção."""
    return _branca(k, 0.92, 2.6, 2.6, 0.42)


def material(nome):
    f = dict(folha=_folha, folhao=_folhao, flor=_flor, casca=_casca, pedra=_pedra, madeira=_madeira, pena=_pena, chao=_chao, asfalto=_asfalto, serra=_serra, agua=_agua, rocha=_rocha, queda=_branca, espuma=_espuma, corredeira=_corredeira, areia=_areia)[nome]
    return _material(nome, f)


def vazado():
    """Material que abre um buraco na imagem (e não faz sombra)."""
    if "vazado" not in MAT:
        m = bpy.data.materials.new("vazado")
        if m.node_tree is None:
            m.use_nodes = True
        m.node_tree.nodes.clear()
        k = Nos(m.node_tree)
        lp = k.no("ShaderNodeLightPath")
        mix = k.no("ShaderNodeMixShader")
        k.liga(lp.outputs["Is Camera Ray"], mix.inputs[0])
        k.liga(k.no("ShaderNodeBsdfTransparent").outputs[0], mix.inputs[1])
        k.liga(k.no("ShaderNodeHoldout").outputs[0], mix.inputs[2])
        k.liga(mix.outputs[0], k.no("ShaderNodeOutputMaterial").inputs["Surface"])
        MAT["vazado"] = m
    return MAT["vazado"]


DE_PLANTA = {CASCA: "casca", FOLHA: "folha", FLOR: "flor", PEDRA: "pedra", MADEIRA: "madeira", PENA: "pena", FOLHAO: "folhao"}


# --------------------------------------------------------------------------- geometria


def malha(nome, m, mats=None, suave=False, extra=None):
    """Malha do Blender a partir dos vetores de plantas.py (ou de um relevo)."""
    v, t, q = m["v"], m["t"], m["q"]
    me = bpy.data.meshes.new(nome)
    me.vertices.add(len(v))
    me.vertices.foreach_set("co", np.asarray(v, np.float32).ravel())
    nl = len(t) * 3 + len(q) * 4
    me.loops.add(nl)
    me.loops.foreach_set("vertex_index", np.concatenate([t.ravel(), q.ravel()]).astype(np.int32))
    me.polygons.add(len(t) + len(q))
    ini = np.concatenate([np.arange(len(t)) * 3, len(t) * 3 + np.arange(len(q)) * 4]).astype(np.int32)
    me.polygons.foreach_set("loop_start", ini)
    idx = np.concatenate([m["mt"], m["mq"]]).astype(np.int32) if "mt" in m else np.zeros(len(ini), np.int32)
    if mats is None:
        usados = sorted(set(idx.tolist()))
        for u in usados:
            me.materials.append(material(DE_PLANTA[u]))
        idx = np.searchsorted(np.array(usados), idx).astype(np.int32)
    else:
        for x in mats:
            me.materials.append(material(x))
    me.polygons.foreach_set("material_index", idx)
    if suave:
        me.polygons.foreach_set("use_smooth", np.ones(len(ini), bool))
    me.update(calc_edges=True)
    a = me.attributes.new("cor", "FLOAT_COLOR", "POINT")
    c = np.ones((len(v), 4), np.float32)
    c[:, :3] = m["c"]
    a.data.foreach_set("color", c.ravel())
    for n, (tipo, dado) in (extra or {}).items():
        a = me.attributes.new(n, tipo, "POINT")
        if tipo == "FLOAT":
            a.data.foreach_set("value", np.asarray(dado, np.float32).ravel())
        elif tipo == "FLOAT_VECTOR":
            a.data.foreach_set("vector", np.asarray(dado, np.float32).ravel())
        else:
            d = np.ones((len(v), 4), np.float32)
            d[:, :3] = dado
            a.data.foreach_set("color", d.ravel())
    return me


def objeto(nome, dados, pos=(0, 0, 0), rot=(0, 0, 0), esc=1.0, render=True):
    o = bpy.data.objects.new(nome, dados)
    bpy.context.scene.collection.objects.link(o)
    o.location, o.rotation_euler = pos, rot
    o.scale = (esc,) * 3 if isinstance(esc, (int, float)) else esc
    o.hide_render = not render
    return o


def _nos_espalha(fonte):
    nome = f"espalha {fonte.name}"
    if nome in bpy.data.node_groups:
        return bpy.data.node_groups[nome]
    t = bpy.data.node_groups.new(nome, "GeometryNodeTree")
    t.interface.new_socket("Geometry", in_out="INPUT", socket_type="NodeSocketGeometry")
    t.interface.new_socket("Geometry", in_out="OUTPUT", socket_type="NodeSocketGeometry")
    n = t.nodes
    e, s = n.new("NodeGroupInput"), n.new("NodeGroupOutput")
    inst, info = n.new("GeometryNodeInstanceOnPoints"), n.new("GeometryNodeObjectInfo")
    info.inputs["As Instance"].default_value = True
    r, z = n.new("GeometryNodeInputNamedAttribute"), n.new("GeometryNodeInputNamedAttribute")
    r.data_type, z.data_type = "FLOAT_VECTOR", "FLOAT"
    r.inputs["Name"].default_value, z.inputs["Name"].default_value = "giro", "tam"
    eu = n.new("FunctionNodeEulerToRotation")
    ln = t.links.new
    ln(e.outputs[0], inst.inputs["Points"])
    info.inputs["Object"].default_value = fonte
    ln(info.outputs["Geometry"], inst.inputs["Instance"])
    ln(next(o for o in r.outputs if o.enabled and o.name == "Attribute"), eu.inputs[0])
    ln(eu.outputs[0], inst.inputs["Rotation"])
    ln(next(o for o in z.outputs if o.enabled and o.name == "Attribute"), inst.inputs["Scale"])
    ln(inst.outputs[0], s.inputs[0])
    return t


def espalha(nome, plantas, pos, tam=1.0, seed=0, giro=None, tomba=0.0, fixo=False):
    """Repete [plantas] (malhas do Blender) nos pontos [pos], cada uma com seu giro."""
    pos = np.asarray(pos, np.float32).reshape(-1, 3)
    if len(pos) == 0:
        return
    g = np.random.default_rng(seed)
    tam = np.broadcast_to(np.asarray(tam, np.float32), len(pos)) * (1 if fixo else 0.82 + 0.36 * g.random(len(pos)))
    qual = g.integers(0, len(plantas), len(pos))
    for i, me in enumerate(plantas):
        k = np.where(qual == i)[0]
        if len(k) == 0:
            continue
        chave = f"fonte {me.name}"
        fonte = bpy.data.objects.get(chave) or objeto(chave, me, pos=(0, 0, -5000), render=False)
        if nome in CAMPO:
            fonte.pass_index = 9
        p = bpy.data.meshes.new(f"{nome} {i}")
        p.vertices.add(len(k))
        p.vertices.foreach_set("co", pos[k].ravel())
        a = p.attributes.new("giro", "FLOAT_VECTOR", "POINT")
        r = np.zeros((len(k), 3), np.float32)
        if giro is None:
            r[:, 2] = g.random(len(k)) * 6.283
        else:
            r[:] = np.asarray(giro)[k]
        if tomba:
            r[:, 0], r[:, 1] = g.normal(size=len(k)) * tomba, g.normal(size=len(k)) * tomba
        a.data.foreach_set("vector", r.ravel())
        a = p.attributes.new("tam", "FLOAT", "POINT")
        a.data.foreach_set("value", tam[k].astype(np.float32))
        o = objeto(f"{nome} {i}", p)
        if nome in CAMPO:
            o.pass_index = 9
        md = o.modifiers.new("espalha", "NODES")
        md.node_group = _nos_espalha(fonte)


def grade(x, y, z, cor):
    """Malha de relevo: x (nx), y (ny), z e cor em (ny, nx)."""
    ny, nx = z.shape
    X, Y = np.meshgrid(x, y)
    v = np.stack([X, Y, z], -1).reshape(-1, 3)
    i, j = np.meshgrid(np.arange(ny - 1), np.arange(nx - 1), indexing="ij")
    a = i * nx + j
    q = np.stack([a, a + 1, a + nx + 1, a + nx], -1).reshape(-1, 4)
    return dict(v=v, c=np.broadcast_to(cor, (ny, nx, 3)).reshape(-1, 3), q=q, t=np.zeros((0, 3), np.int32), mt=np.zeros(0, np.int32), mq=np.zeros(len(q), np.int32))


# --------------------------------------------------------------------------- câmera e luz

CAMERA = {}
CORRE = []  # água que corre: pontos no espaço, a velocidade ali (m/s) e quanto de água
BRUMA = []  # névoa no pé das quedas: x, y, z, raio (m) e força
CAMPO = []  # nomes das plantas que o vento balança


def corre(pontos, vel, forca):
    """Anota a água que cai ou desce, para o mapa de movimento do app."""
    pontos = np.asarray(pontos, float).reshape(-1, 3)
    CORRE.append((pontos, np.broadcast_to(np.asarray(vel, float), pontos.shape).copy(), np.broadcast_to(np.asarray(forca, float), len(pontos)).copy()))


def projeta(p):
    """Onde um ponto do espaço cai na imagem (pontos, com y para baixo) e a distância."""
    c = CAMERA
    d = np.maximum(p[:, 1] - c["pos"][1], 0.01)
    f = c["larg"] / 2 / math.tan(math.radians(c["hfov"]) / 2)
    return c["larg"] / 2 + f * (p[:, 0] - c["pos"][0]) / d, c["acima"] - f * (p[:, 2] - c["pos"][2]) / d, d


def _guarda_corre(saida):
    if not CORRE:
        return
    p, v, k = (np.concatenate([q[i] for q in CORRE]) for i in range(3))
    x, y, d = projeta(p)
    x2, y2, _ = projeta(p + v * 0.02)
    b = np.array(BRUMA, float).reshape(-1, 5)
    bx, by, bd = projeta(b[:, :3])
    f = CAMERA["larg"] / 2 / math.tan(math.radians(CAMERA["hfov"]) / 2)
    np.savez_compressed(os.path.join(saida, "corre.npz"), bruma=np.stack([bx, by, f * b[:, 3] / bd, b[:, 4]], 1).astype(np.float32), x=x.astype(np.float32), y=y.astype(np.float32), d=d.astype(np.float32),
                        vx=((x2 - x) / 0.02).astype(np.float32), vy=((y2 - y) / 0.02).astype(np.float32), k=k.astype(np.float32))



def camera(pos=(0, 0, 1.6), hfov=53.0, larg=1080, acima=760, abaixo=1340, orto=None, desce=0.0, azimute=0.0):
    """Câmera sempre na horizontal (as árvores ficam retas); o horizonte cai a
    [acima] pontos do alto. [orto]: metros na largura; [desce]: graus para baixo."""
    s = bpy.context.scene
    CAMERA.update(pos=pos, hfov=hfov, larg=larg, acima=acima, abaixo=abaixo)
    c = bpy.data.cameras.new("cam")
    o = objeto("cam", c, pos, (math.radians(90 - desce), 0, -math.radians(azimute)))
    c.sensor_fit = "HORIZONTAL"
    c.sensor_width = 36
    c.clip_end = 60000
    alt = acima + abaixo
    if orto:
        c.type, c.ortho_scale = "ORTHO", orto
    else:
        c.lens = 18 / math.tan(math.radians(hfov) / 2)
    c.shift_y = (acima - alt / 2) / larg  # sobe a imagem até o horizonte cair na linha pedida
    s.camera = o
    s.render.resolution_x, s.render.resolution_y = larg, alt
    return o


def _sol(nome, az, elev, ang, forca):
    """Sol vindo do azimute [az] (graus, 0 = à frente, + = direita) e altura [elev]."""
    l = bpy.data.lights.new(nome, "SUN")
    l.angle, l.energy = math.radians(ang), forca
    a, e = math.radians(az), math.radians(elev)
    # A luz aponta para -z do objeto: z do objeto = direção do sol.
    d = (math.sin(a) * math.cos(e), math.cos(a) * math.cos(e), math.sin(e))
    o = objeto(nome, l)
    o.rotation_euler = _para(d)
    return o


def _para(d):
    from mathutils import Vector

    return Vector(d).to_track_quat("Z", "Y").to_euler()


def luzes(solD=(15, 17), solA=(38, 56), solE=(-13.5, 15), lua=(26, 34)):
    """Todas as luzes, brancas e apagadas; render() acende uma por vez."""
    s = bpy.context.scene
    L = dict(
        solD=_sol("solD", *solD, 1.6, 0),
        solA=_sol("solA", *solA, 1.0, 0),
        solE=_sol("solE", *solE, 1.6, 0),
        lua=_sol("lua", *lua, 1.2, 0),
    )
    w = bpy.data.worlds.new("ceu")
    s.world = w
    if w.node_tree is None:
        w.use_nodes = True
    w.node_tree.nodes.clear()
    k = Nos(w.node_tree)
    out, bg = k.no("ShaderNodeOutputWorld"), k.no("ShaderNodeBackground")
    k.liga(bg.outputs[0], out.inputs[0])
    d = k.no("ShaderNodeTexCoord").outputs["Generated"]
    xyz = k.no("ShaderNodeSeparateXYZ")
    k.liga(d, xyz.inputs[0])
    x, y, z = xyz.outputs
    ceu = k.conta("GREATER_THAN", z, -0.02)
    dom = k.no("ShaderNodeValue", name="domo")
    fx = k.no("ShaderNodeValue", name="faixa")
    bD, bE = k.no("ShaderNodeValue", name="brilhoD"), k.no("ShaderNodeValue", name="brilhoE")
    zp = k.conta("MAXIMUM", z, 0.0)
    # Domo: mais forte no alto, deixando o horizonte para a faixa.
    v_dom = k.conta("MULTIPLY", dom.outputs[0], k.conta("SUBTRACT", 1.0, k.conta("MULTIPLY", k.conta("EXPONENT", k.conta("MULTIPLY", zp, -5.0)), 0.75)))
    v_fx = k.conta("MULTIPLY", fx.outputs[0], k.conta("EXPONENT", k.conta("MULTIPLY", zp, -5.0)))

    def clarao(az, no):
        a = math.radians(az)
        cosd = k.conta("ADD", k.conta("MULTIPLY", x, math.sin(a)), k.conta("MULTIPLY", y, math.cos(a)))
        perto = k.conta("EXPONENT", k.conta("MULTIPLY", k.conta("SUBTRACT", 1.0, cosd), -7.0))
        return k.conta("MULTIPLY", no.outputs[0], k.conta("MULTIPLY", perto, k.conta("EXPONENT", k.conta("MULTIPLY", zp, -4.5))))

    tot = k.conta("ADD", k.conta("ADD", v_dom, v_fx), k.conta("ADD", clarao(solD[0], bD), clarao(solE[0], bE)))
    k.liga(k.conta("MULTIPLY", tot, ceu), bg.inputs[1])
    bg.inputs[0].default_value = (1, 1, 1, 1)
    for n in (dom, fx, bD, bE):
        n.outputs[0].default_value = 0
    return L


FORCA = dict(domo=1.0, faixa=1.0, brilhoD=2.0, brilhoE=2.0, solD=3.2, solA=3.2, solE=3.2, lua=3.2, nevoa=1.0)


def acende(L, qual):
    w = bpy.context.scene.world.node_tree.nodes
    for n in ("domo", "faixa", "brilhoD", "brilhoE"):
        w[n].outputs[0].default_value = FORCA[n] if n == qual else 0.0
    for n, o in L.items():
        o.data.energy = FORCA[n] if n == qual else 0.0
        o.hide_render = n != qual
    _grupo_nevoa().nodes["luz"].inputs[1].default_value = FORCA["nevoa"] if qual == "nevoa" else 0.0


def render(L, saida, escala=1.0, amostras=64, quais=LUZES, passes=True, janela=None):
    """Um EXR por luz em [saida], mais posição e profundidade uma vez. [janela]:
    só um pedaço da imagem (x0, x1, y0, y1, em frações, y de cima para baixo)."""
    s = bpy.context.scene
    if janela:
        r = s.render
        r.use_border = r.use_crop_to_border = True
        r.border_min_x, r.border_max_x, r.border_min_y, r.border_max_y = janela[0], janela[1], 1 - janela[3], 1 - janela[2]
    os.makedirs(saida, exist_ok=True)
    s.render.resolution_percentage = int(round(escala * 100))
    f = s.render.image_settings
    vl = s.view_layers[0]
    for n in quais:
        t = time.time()
        acende(L, n)
        com = passes and n == "domo"
        vl.use_pass_position = com
        vl.use_pass_z = com
        vl.use_pass_material_index = com
        vl.use_pass_object_index = com and bool(CAMPO)
        try:
            f.media_type = "MULTI_LAYER_IMAGE"
        except (AttributeError, TypeError):
            pass
        f.file_format = "OPEN_EXR_MULTILAYER"
        f.color_depth = "16"
        f.exr_codec = "DWAA" if not com else "ZIP"
        s.cycles.samples = max(12, int(amostras * (0.4 if n == "nevoa" else 1.0)))
        s.render.filepath = os.path.join(saida, n + ".exr")
        bpy.ops.render.render(write_still=True)
        compacta(s.render.filepath, com)
        if com:
            _guarda_corre(saida)
        print(f"  {n}: {time.time() - t:.0f} s", flush=True)


def compacta(caminho, com):
    """Troca o EXR completo por um pequeno: cor (e alfa) sem perda visível; com
    [com], também altura, distância e a máscara da água em geo.exr."""
    import OpenEXR

    c = {}
    for parte in OpenEXR.File(caminho, separate_channels=True).parts:
        for k, v in parte.channels.items():
            c[".".join(k.split(".")[-2:])] = v.pixels
    cab = dict(compression=OpenEXR.DWAA_COMPRESSION, type=OpenEXR.scanlineimage)
    can = {q: np.ascontiguousarray(c["Combined." + q]).astype(np.float16) for q in ("RGBA" if com else "RGB")}
    OpenEXR.File(cab, can).write(caminho)
    if com:
        geo = dict(z=c["Position.Z"], d=np.minimum(c["Depth.Z"], 6e4), agua=(np.abs(c["Material Index.X"] - 7) < 0.5))
        if "Object Index.X" in c:
            geo["campo"] = np.abs(c["Object Index.X"] - 9) < 0.5
        geo = {k: np.ascontiguousarray(v).astype(np.float16) for k, v in geo.items()}
        OpenEXR.File(dict(compression=OpenEXR.ZIP_COMPRESSION, type=OpenEXR.scanlineimage), geo).write(os.path.join(os.path.dirname(caminho), "geo.exr"))
