"""Ícone do PACE e figura do widget, com o rosto do Guará.

Os traços são os mesmos de lib/ui/world/guara_rig.dart (paintGuaraHead). Rode a
partir da raiz do projeto: python3 tool/icone_build.py
"""
import os
import subprocess
import tempfile

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = f'{RAIZ}/platform/android/res'

ORELHAS = {
    'esq': 'M-11 22 C-18 7 -21 -11 -17 -25 C-16 -28.6 -12.6 -29 -10.4 -26.4 C-1 -15.6 9 -3 13 10 Z',
    'esq_dentro': 'M-8.4 16 C-13.6 4 -15.6 -8 -13.4 -19 C-5.6 -10.4 2.6 0.4 6.4 11 Z',
    'esq_sombra': 'M-8.4 16 C-13.6 4 -15.6 -8 -13.4 -19 C-11 -8 -7 4 -1.4 13.4 Z',
    'dir': 'M20 9 C23.4 -4 29.6 -16 35.6 -23.6 C37.8 -26.4 40.8 -25.6 41.4 -22.2 C43.6 -10 42.8 4 39 16 Z',
    'dir_dentro': 'M26.4 9 C28.8 -1 32.8 -9.4 37.4 -16 C39 -6.6 38.6 3.4 36 12.6 Z',
}
CABECA = 'M-9 47 C-16.6 38 -16 21 -6 12.6 C3 5 21 3.4 31 8.4 C38 12 41 17.6 42.4 23.6 C43.8 29.4 48 32.6 55 35.6 C60.4 38 61.4 43.4 57.6 46.2 C54 50.4 49.6 54.6 42.6 57 C33.4 60.2 23 61.2 15.4 59 C13.4 61.6 10 63.6 6 64 C7.2 61.8 7.2 59.6 6.4 57.4 C3.4 59.4 -0.6 60.2 -4.6 59.4 C-2.4 57.4 -1.8 55 -2.4 52.4 C-5.4 53.4 -9 53 -12 51.4 C-10 50.4 -9.2 48.8 -9 47 Z'
MASCARA = 'M58 45.6 C52 41 44.6 39 37.6 40.2 C31 41.4 27.4 46.4 20.6 46.6 C13 46.8 4 43.6 -7.6 46.2 C-8.4 48.8 -10 50.4 -12 51.4 C-9 53 -5.4 53.4 -2.4 52.4 C-1.8 55 -2.4 57.4 -4.6 59.4 C-0.6 60.2 3.4 59.4 6.4 57.4 C7.2 59.6 7.2 61.8 6 64 C10 63.6 13.4 61.6 15.4 59 C23 61.2 33.4 60.2 42.6 57 C49.6 54.6 54 50.4 58 45.6 Z'
NARIZ = 'M51.4 38.4 C52.8 34.4 60.6 34.4 62.4 38.4 C63.8 41.8 60.4 46 57 45.8 C53.6 45.6 50.4 41.6 51.4 38.4 Z'
PONTA1 = 'M-10 18 C-18 12 -27 15 -36 11 C-34 17 -30 21 -25 22 C-19 23 -14 23 -10 23 Z'
PONTA2 = 'M-10 19 C-17 20 -24 27 -31 29 C-28 33 -23 35 -19 33 C-14 31 -11 27 -8 24 Z'
FAIXA = 'M-9.6 19.4 C6.13 12.2 21.53 11.13 36.6 16.2'
SORRISO = 'M56 46.4 C53 51.6 44 53.6 37.4 49.6'

ROSTO = f'''<defs><linearGradient id="f" x1="59" y1="38" x2="41" y2="31" gradientUnits="userSpaceOnUse">
<stop offset="0" stop-color="#3A221A" stop-opacity=".92"/><stop offset=".45" stop-color="#542C1A" stop-opacity=".55"/><stop offset="1" stop-color="#783816" stop-opacity="0"/></linearGradient></defs>
<path d="{PONTA1}" fill="#119A70"/><path d="{PONTA2}" fill="#4FE0B5"/>
<path d="{ORELHAS['dir']}" fill="#EE7D33"/><path d="{ORELHAS['dir_dentro']}" fill="#F9D3B4"/>
<path d="{ORELHAS['esq']}" fill="#EE7D33"/><path d="{ORELHAS['esq_dentro']}" fill="#F9D3B4"/><path d="{ORELHAS['esq_sombra']}" fill="#EDB188"/>
<path d="{CABECA}" fill="#EE7D33"/><path d="{CABECA}" fill="url(#f)"/><path d="{MASCARA}" fill="#FFF5E8"/>
<path d="{FAIXA}" fill="none" stroke="#22CB98" stroke-width="8" stroke-linecap="round"/>
<path d="M-9 25 C6.33 17.93 22 16.8 38 21.6" fill="none" stroke="#782805" stroke-opacity=".16" stroke-width="2" stroke-linecap="round"/>
<ellipse cx="-10.4" cy="20.4" rx="4" ry="4.6" fill="#14A87B"/>
<g fill="#1F1512"><ellipse cx="19" cy="31.6" rx="4.7" ry="6.4"/><ellipse cx="36" cy="30.4" rx="3.8" ry="5.9"/><path d="{NARIZ}"/></g>
<g fill="#fff"><circle cx="20.4" cy="29.1" r="1.9"/><circle cx="37.4" cy="27.9" r="1.9"/><g opacity=".7"><circle cx="17.6" cy="34.4" r=".95"/><circle cx="34.6" cy="33.2" r=".95"/></g>
<ellipse cx="57.6" cy="37.8" rx="2.3" ry="1.2" transform="rotate(14 57.6 37.8)" opacity=".75"/></g>
<path d="{SORRISO}" fill="none" stroke="#1F1512" stroke-width="2.3" stroke-linecap="round"/>'''

# Centro visual e lado do quadrado que cabe a cabeça inteira, em unidades do desenho.
CX, CY, LADO = 13.4, 18.6, 122


def cabeca(cx, cy, lado, corpo=ROSTO):
    k = lado / LADO
    return f'<g transform="translate({cx - CX * k:.3f} {cy - CY * k:.3f}) scale({k:.5f})">{corpo}</g>'


def fundo_defs(x, y, w, h):
    """Grafite com luz menta vinda de baixo."""
    gx, gy = x + w * 0.5, y + h * 1.08
    r = ((w * 0.5) ** 2 + (h * 1.08) ** 2) ** 0.5 * 0.66
    return f'''<defs>
<linearGradient id="g" x1="{x}" y1="{y}" x2="{x + w * 0.68}" y2="{y + h}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#3A4555"/><stop offset="1" stop-color="#1A212B"/></linearGradient>
<radialGradient id="l" cx="{gx}" cy="{gy}" r="{r}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#4DE8B4" stop-opacity=".78"/><stop offset=".55" stop-color="#3DDBA4" stop-opacity=".28"/><stop offset="1" stop-color="#3DDBA4" stop-opacity="0"/></radialGradient>
<linearGradient id="t" x1="0" y1="{y}" x2="0" y2="{y + h * 0.5}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#fff" stop-opacity=".07"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient>
</defs>'''


def fundo(w, h):
    return f'<rect width="{w}" height="{h}" fill="url(#g)"/><rect width="{w}" height="{h}" fill="url(#l)"/><rect width="{w}" height="{h / 2}" fill="url(#t)"/>'


def svg(w, h, corpo):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}">{corpo}</svg>'


# Uma cor só (ícones temáticos): silhueta com olhos, faixa, nariz e boca vazados.
MONO = f'''<mask id="m"><g fill="#fff"><path d="{PONTA1}"/><path d="{PONTA2}"/><path d="{ORELHAS['dir']}"/><path d="{ORELHAS['esq']}"/><path d="{CABECA}"/></g>
<g fill="#000"><path d="{ORELHAS['dir_dentro']}"/><path d="{ORELHAS['esq_dentro']}"/><ellipse cx="19" cy="31.6" rx="4.7" ry="6.4"/><ellipse cx="36" cy="30.4" rx="3.8" ry="5.9"/></g>
<path d="{FAIXA}" fill="none" stroke="#000" stroke-width="5" stroke-linecap="round"/><path d="{SORRISO}" fill="none" stroke="#000" stroke-width="2.6" stroke-linecap="round"/></mask>'''

PECAS = {
    # Quadrado de 96 com os cantos arredondados.
    'legado': svg(96, 96, fundo_defs(0, 0, 96, 96) + '<clipPath id="c"><rect width="96" height="96" rx="22"/></clipPath><g clip-path="url(#c)">' + fundo(96, 96) + cabeca(48, 49, 86) + '</g>'),
    # Camadas de 108 com os 72 do meio à vista.
    'background': svg(108, 108, fundo_defs(18, 18, 72, 72) + fundo(108, 108)),
    'foreground': svg(108, 108, cabeca(54, 54.6, 64)),
    'monochrome': svg(108, 108, f'<defs>{MONO}</defs>' + cabeca(54, 54.6, 64, '<rect x="-60" y="-60" width="180" height="180" fill="#fff" mask="url(#m)"/>')),
    'marca': svg(96, 96, fundo_defs(0, 0, 96, 96) + fundo(96, 96) + cabeca(48, 49, 86)),
    'rosto': svg(96, 96, cabeca(48, 48, 96)),
}


def main():
    with tempfile.TemporaryDirectory() as tmp:
        def png(peca, lado, destino):
            entrada = f'{tmp}/{peca}.svg'
            with open(entrada, 'w') as f:
                f.write(PECAS[peca])
            os.makedirs(os.path.dirname(destino), exist_ok=True)
            subprocess.run(['rsvg-convert', '-w', str(lado), '-h', str(lado), entrada, '-o', destino], check=True)

        for nome, (simples, camada) in {'mdpi': (48, 108), 'hdpi': (72, 162), 'xhdpi': (96, 216), 'xxhdpi': (144, 324), 'xxxhdpi': (192, 432)}.items():
            pasta = f'{RES}/mipmap-{nome}'
            png('legado', simples, f'{pasta}/ic_launcher.png')
            for n in ('background', 'foreground', 'monochrome'):
                png(n, camada, f'{pasta}/ic_launcher_{n}.png')
        png('rosto', 192, f'{RES}/drawable-nodpi/widget_guara.png')
        png('marca', 1024, f'{RAIZ}/docs/marca/pace_1024.png')
        png('marca', 64, f'{RAIZ}/docs/marca/pace_64.png')


if __name__ == '__main__':
    main()
