"""Remonta o cenario a partir das paginas HD geradas (simula o que o FFNx desenha).
Uso: python bg_check.py <flevel.lgp> <mods_Textures> <saida_dir> mapa [mapa...]"""
import os, sys
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(__file__))
from ff7bg import open_flevel, load_field  # noqa: E402


def compose(bg, root, S=4):
    pages = {}
    x0 = min(t.dx for t in bg.tiles); y0 = min(t.dy for t in bg.tiles)
    x1 = max(t.dx + t.size for t in bg.tiles); y1 = max(t.dy + t.size for t in bg.tiles)
    cv = np.zeros(((y1 - y0) * S, (x1 - x0) * S, 3), np.float32)
    for t in sorted(bg.tiles, key=lambda t: -t.zid):
        if t.tex not in bg.pages or t.param or t.blend:
            continue
        k = bg.page_key(t)
        if k not in pages:
            pages[k] = np.asarray(Image.open(os.path.join(root, 'field', bg.name, f'{bg.name}_{k[0]:02d}_{k[1]:02d}.png'))).astype(np.float32)
        b = pages[k][t.sy * S:(t.sy + t.size) * S, t.sx * S:(t.sx + t.size) * S]
        a = b[..., 3:4] / 255; h, w = b.shape[:2]
        r = cv[(t.dy - y0) * S:(t.dy - y0) * S + h, (t.dx - x0) * S:(t.dx - x0) * S + w]
        r[:] = r * (1 - a) + b[..., :3] * a
    return np.clip(cv, 0, 255).astype(np.uint8)


if __name__ == '__main__':
    fl = open_flevel(sys.argv[1])
    os.makedirs(sys.argv[3], exist_ok=True)
    for nm in sys.argv[4:]:
        Image.fromarray(compose(load_field(fl, nm), sys.argv[2])).save(os.path.join(sys.argv[3], f'{nm}_hd.png'))
