# Genera la versión horizontal del logo de precord: el símbolo hace de «pr» y
# la palabra sigue con «ecord» en Comfortaa SemiBold, más el punto azul de
# «grabando» al final (solo aquí: el icono no lleva punto).
#
# El símbolo se ajusta a la letra: mide exactamente la altura de la x, su trazo
# tiene el grosor del asta de Comfortaa y se apoya en la línea base, así se lee
# como dos letras más de la palabra. El texto va convertido en trazados, así el
# SVG no depende de tener la fuente instalada.
#
# Uso, desde la raíz del repo (necesita fonttools):
#   python3 tool/icono/orizzontale.py
# Escribe assets/brand/precord_orizzontale_scuro.svg (para fondos oscuros) y
# assets/brand/precord_orizzontale_chiaro.svg (para fondos claros).
import os
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen

FONT = 'tool/icono/fonts/Comfortaa[wght].ttf'   # OFL, ver fonts/OFL.txt
WEIGHT = 600
OUT = 'assets/brand'
REST = 'ecord'
SIZE = 96            # cuerpo del texto en el SVG (px)
GAP = 0.085          # del borde del símbolo al origen de la «e», en em
PAD = 6              # margen alrededor de todo (px)

# El símbolo, en sus unidades: barra a y=0, patas hasta y=50, ancho 0..100.
MARK = ('<path d="M0 0 H97 L72 29 L100 50"/><path d="M17 0 V50"/>'
        '<path d="M38 0 V28 Q38 38 47 43 L59 50"/>')


def glyph_bounds(font, ch):
    from fontTools.pens.boundsPen import BoundsPen
    gs = font.getGlyphSet()
    pen = BoundsPen(gs)
    gs[font.getBestCmap()[ord(ch)]].draw(pen)
    return pen.bounds


def build(ink, dot):
    font = instantiateVariableFont(TTFont(FONT), {'wght': WEIGHT})
    upm = font['head'].unitsPerEm
    k = SIZE / upm
    cmap, gs, hmtx = font.getBestCmap(), font.getGlyphSet(), font['hmtx']

    xh = font['OS/2'].sxHeight                       # altura de la x
    i0, _, i1, _ = glyph_bounds(font, 'ı')           # asta de la «ı» = grosor del trazo
    stem = i1 - i0
    # Altura exterior del símbolo = altura de la x; trazo = asta de la letra.
    s = (xh - stem) / 50                             # unidades de fuente por unidad del símbolo
    sw = stem / s
    mark_w = (100 + sw) * s                          # ancho exterior, en unidades de fuente

    # Todo en unidades de fuente; línea base en y=0, hacia arriba positivo.
    top = max(glyph_bounds(font, 'd')[3], xh)
    bottom = min(glyph_bounds(font, c)[1] for c in REST + '.')
    x = 0.0
    mark = (
        f'<g transform="translate({PAD + (x + sw / 2 * s) * k:.2f} '
        f'{PAD + (top - xh + sw / 2 * s) * k:.2f}) scale({s * k:.5f})">'
        f'<g fill="none" stroke="{ink}" stroke-width="{sw:.3f}" stroke-linecap="round" '
        f'stroke-linejoin="round">{MARK}</g></g>'
    )
    x += mark_w + GAP * upm

    def draw(text, x):
        out = []
        for ch in text:
            g = cmap[ord(ch)]
            pen = SVGPathPen(gs)
            # Fuente (y hacia arriba) → SVG (y hacia abajo), con el margen.
            gs[g].draw(TransformPen(pen, (k, 0, 0, -k, PAD + x * k, PAD + top * k)))
            out.append(pen.getCommands())
            x += hmtx[g][0]
        return ' '.join(out), x

    word, x = draw(REST, x)
    period, x = draw('.', x)
    w = PAD * 2 + x * k
    h = PAD * 2 + (top - bottom) * k
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{w:.0f}" height="{h:.0f}" '
        f'viewBox="0 0 {w:.2f} {h:.2f}" role="img" aria-label="precord">\n'
        f'{mark}\n<path fill="{ink}" d="{word}"/>\n<path fill="{dot}" d="{period}"/>\n</svg>\n'
    )


os.makedirs(OUT, exist_ok=True)
# Fondo oscuro: tinta clara, punto en el acento de la app.
open(f'{OUT}/precord_orizzontale_scuro.svg', 'w').write(build('#F2F3F5', '#9DB8FF'))
# Fondo claro: tinta oscura, punto en un azul que contrasta con el blanco.
open(f'{OUT}/precord_orizzontale_chiaro.svg', 'w').write(build('#0F1013', '#4C6FD6'))
print('ok')
