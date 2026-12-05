"""Previa de frases com a fonte HD (ou a original ampliada), usando as larguras do window.bin.
Uso: python font_preview.py <window.bin> <dir_menu_png|ORIG:menu_us.lgp> <paleta> <saida.png> "frase" ["frase"...]"""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from ff7lib import REV, kgz_read, lgp_read
from PIL import Image
import numpy as np
W = kgz_read(sys.argv[1])[2][1]
src, pal, out = sys.argv[2], int(sys.argv[3]), sys.argv[4]
if src.startswith('ORIG:'):
    from tex_hd import parse_tex
    L = dict(lgp_read(src[5:]))
    a = Image.fromarray(parse_tex(L['usfont_a_h.tex'])[pal]).resize((1024, 1024), Image.NEAREST)
    b = Image.fromarray(parse_tex(L['usfont_b_h.tex'])[pal]).resize((1024, 1024), Image.NEAREST)
else:
    a = Image.open(f'{src}/usfont_a_h_{pal:02d}.png'); b = Image.open(f'{src}/usfont_b_h_{pal:02d}.png')
V = Image.new('RGBA', (2048, 1024)); V.paste(a, (0, 0)); V.paste(b, (1024, 0))
cell = 96
lines = []
for txt in sys.argv[5:]:
    o = Image.new('RGBA', (4000, cell), (24, 36, 110, 255)); x = 16
    for ch in txt:
        c = REV[ch]; cx, cy = (c % 21) * cell, (c // 21) * cell
        o.alpha_composite(V.crop((cx, cy, cx + cell, cy + cell)), (int(x + (W[c] >> 5) * 8), 0))
        x += ((W[c] >> 5) + (W[c] & 31)) * 8
    lines.append(o.crop((0, 0, int(x) + 16, cell)))
im = Image.new('RGBA', (max(l.width for l in lines), cell * len(lines)), (24, 36, 110, 255))
for i, l in enumerate(lines): im.paste(l, (0, i * cell))
im.save(out)
