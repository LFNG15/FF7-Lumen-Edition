"""Gera a fonte HD do menu/dialogos (usfont_a/b, _h e _l) a partir de uma fonte TTF livre (OFL).

A fonte original e uma grade de 21 colunas que atravessa duas texturas (a | b).
Cada letra tem preenchimento (indice 3 da paleta) e sombra deslocada (indice 1).
A largura de cada letra e mantida dentro da largura original, para nao mudar o espacamento
(as larguras de avanco continuam vindo do window.bin do jogo).

Uso: python font_hd.py <menu_us.lgp> <fonte.ttf> <saida_mods_Textures> [previa.png]
"""
import os, sys, struct
import numpy as np
from PIL import Image, ImageFont, ImageDraw, ImageFilter
from fontTools.ttLib import TTFont

sys.path.insert(0, os.path.dirname(__file__))
from ff7lib import lgp_read, TABLE, REV  # noqa: E402

OUT = 1024       # tamanho de cada textura HD (original 256)
COLS = 21
NCODES = 0xE0    # 0x00..0xDF sao caracteres imprimiveis


def read_tex(d):
    ps = struct.unpack_from('<I', d, 0x58)[0]
    npal = struct.unpack_from('<I', d, 0x30)[0]
    pal = np.frombuffer(d, np.uint8, ps * 4, 0xEC).reshape(-1, 4)[:, [2, 1, 0, 3]]
    idx = np.frombuffer(d, np.uint8, 256 * 256, 0xEC + ps * 4).reshape(256, 256)
    per = ps // npal
    return idx, [pal[p * per:(p + 1) * per] for p in range(npal)]


def build(lgp_path, ttf_path, out_root, preview=None):
    L = dict(lgp_read(lgp_path))
    cmap = TTFont(ttf_path).getBestCmap()
    sheets = {}
    for res, cell in (('h', 24), ('l', 24)):
        ia, pals = read_tex(L[f'usfont_a_{res}.tex'])
        ib, _ = read_tex(L[f'usfont_b_{res}.tex'])
        V = np.hstack([ia, ib])                       # grade virtual 512 x 256
        k = OUT / 256                                 # escala HD
        hc = cell * k                                 # tamanho da celula em HD
        fill = (V == 3); shade = (V == 1)
        # metricas a partir do 'H'
        def cell_box(code, mask):
            x, y = (code % COLS) * cell, (code // COLS) * cell
            m = mask[y:y + cell, x:x + cell]
            if m.shape != (cell, cell) or not m.any():
                return None
            ys, xs = np.where(m)
            return x, y, xs.min(), xs.max(), ys.min(), ys.max()
        _, _, _, _, hy0, hy1 = cell_box(REV['H'], fill)
        cap_h = (hy1 - hy0 + 1) * k
        baseline = (hy1 + 1) * k
        # tamanho da fonte para a altura das maiusculas bater
        size = 10
        while True:
            f = ImageFont.truetype(ttf_path, size)
            b = f.getbbox('H', anchor='ls')
            if (b[3] - b[1]) >= cap_h:
                break
            size += 1
        font = ImageFont.truetype(ttf_path, size)
        shadow_off = max(1, round(2 * cell / 24 * k))
        W = int(512 * k); H = int(256 * k)
        F = np.zeros((H + int(hc), W), np.float32)    # preenchimento (0..1)
        fallback = np.zeros_like(F)
        for code in range(NCODES):
            ch = TABLE.get(code)
            box = cell_box(code, fill)
            if not box or ch is None:
                continue
            cx, cy, fx0, fx1, fy0, fy1 = box
            ox, oy = cx * k, cy * k
            if ord(ch) in cmap and ch.strip():
                # desenha a letra numa tela grande e mede a tinta
                tmp = Image.new('L', (int(hc * 3), int(hc * 3)), 0)
                ImageDraw.Draw(tmp).text((hc, baseline + hc), ch, font=font, fill=255, anchor='ls')
                a = np.asarray(tmp).astype(np.float32) / 255
                ys, xs = np.where(a > 0.02)
                if len(xs) == 0:
                    continue
                g = a[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
                # encaixa a letra nova exatamente na caixa da letra original:
                # o jogo continua posicionando o texto igual ao original
                tw = int(round((fx1 - fx0 + 1) * k)); th = int(round((fy1 - fy0 + 1) * k))
                gh, gw = g.shape
                # nao estica demais letras estreitas (ex.: 'i', '!'): limita a 1,35x a proporcao natural
                nat_w = gw * th / gh
                if tw > nat_w * 1.35:
                    tw2 = int(round(nat_w * 1.35))
                else:
                    tw2 = tw
                g = np.asarray(Image.fromarray((g * 255).astype(np.uint8)).resize(
                    (max(1, tw2), max(1, th)), Image.LANCZOS)).astype(np.float32) / 255
                x0 = int(round(ox + fx0 * k + (tw - tw2) / 2))
                y0 = int(round(oy + fy0 * k))
                region = F[y0:y0 + th, x0:x0 + tw2]
                np.maximum(region, g[:region.shape[0], :region.shape[1]], out=region)
            else:
                # sem glifo na TTF: amplia o original
                m = Image.fromarray((fill[cy:cy + cell, cx:cx + cell] * 255).astype(np.uint8))
                m = m.resize((int(hc), int(hc)), Image.BICUBIC).filter(ImageFilter.GaussianBlur(k / 3))
                mm = np.clip((np.asarray(m).astype(np.float32) / 255 - 0.5) * 3 + 0.5, 0, 1)
                fallback[int(oy):int(oy + hc), int(ox):int(ox + hc)] = np.maximum(
                    fallback[int(oy):int(oy + hc), int(ox):int(ox + hc)], mm[:fallback.shape[0] - int(oy)])
        F = np.maximum(F, fallback)[:H]
        S = np.zeros_like(F)
        S[shadow_off:, shadow_off:] = F[:-shadow_off, :-shadow_off]
        S = np.clip(S - F, 0, 1)
        for half, name in ((0, 'a'), (1, 'b')):
            f = F[:, half * OUT:(half + 1) * OUT]; s = S[:, half * OUT:(half + 1) * OUT]
            for p, pal in enumerate(pals):
                c3 = pal[3, :3].astype(np.float32); c1 = pal[1, :3].astype(np.float32)
                a3 = 0 if not c3.any() else 1
                a1 = 0 if not c1.any() else 1
                alpha = np.clip(f * a3 + s * a1, 0, 1)
                rgb = (f[..., None] * c3 * a3 + s[..., None] * c1 * a1) / np.maximum(alpha, 1e-6)[..., None]
                img = np.dstack([np.clip(rgb, 0, 255), alpha * 255]).astype(np.uint8)
                d = os.path.join(out_root, 'menu'); os.makedirs(d, exist_ok=True)
                Image.fromarray(img).save(os.path.join(d, f'usfont_{name}_{res}_{p:02d}.png'))
        sheets[res] = (F, S)
    if preview:
        F, S = sheets['h']
        bgc = np.array([30, 40, 110], np.float32)
        rgb = bgc * (1 - np.maximum(F, S))[..., None] + S[..., None] * 0 + F[..., None] * 235
        Image.fromarray(rgb.astype(np.uint8)).save(preview)
    print('fonte gerada, tamanho TTF', size)


if __name__ == '__main__':
    build(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else None)
