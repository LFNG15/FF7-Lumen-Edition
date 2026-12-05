"""Gera as paginas HD dos cenarios para o FFNx.

Etapas por mapa:
  1. prepare: renderiza cada grupo de tiles como uma imagem continua (sem emendas)
     e grava em <work>/in/<mapa>__gNNN.png (RGB, com as areas transparentes preenchidas)
     + <work>/alpha/<mapa>__gNNN.png (mascara original).
  2. (externo) o ampliador le <work>/in e grava <work>/out com escala 4x.
  3. assemble: recorta cada tile da imagem ampliada e o devolve a pagina/paleta de origem,
     gravando mods/Textures/field/<mapa>/<mapa>_<pagina:02>_<paleta:02>.png

Uso:
  python bg_hd.py prepare  <flevel.lgp> <work> [mapas...]
  python bg_hd.py upscale-lanczos <work>          (sem IA, para testes / opcao leve)
  python bg_hd.py assemble <flevel.lgp> <work> <saida_mods_Textures> [mapas...]
"""
import os, sys, json
import numpy as np
from scipy import ndimage
from PIL import Image

sys.path.insert(0, os.path.dirname(__file__))
from ff7bg import open_flevel, load_field  # noqa: E402

SCALE = 4
PAD = 8


def fill_transparent(rgba):
    """Preenche o RGB das areas transparentes com a cor vizinha (push-pull), para o
    ampliador nao criar bordas escuras ao redor dos recortes."""
    rgb = rgba[..., :3].astype(np.float32)
    a = (rgba[..., 3] > 0).astype(np.float32)
    if a.all():
        return rgba[..., :3].copy()
    if not a.any():
        return np.zeros_like(rgba[..., :3])
    levels = []
    c, w = rgb * a[..., None], a
    while min(w.shape) > 1:
        levels.append((c, w))
        h2, w2 = (w.shape[0] + 1) // 2, (w.shape[1] + 1) // 2
        cp = np.zeros((h2 * 2, w2 * 2, 3), np.float32); cp[:c.shape[0], :c.shape[1]] = c
        wp = np.zeros((h2 * 2, w2 * 2), np.float32); wp[:w.shape[0], :w.shape[1]] = w
        c = cp.reshape(h2, 2, w2, 2, 3).sum((1, 3))
        w = wp.reshape(h2, 2, w2, 2).sum((1, 3))
    filled = c / np.maximum(w, 1e-6)[..., None]
    for c, w in reversed(levels):
        up = np.repeat(np.repeat(filled, 2, 0), 2, 1)[:w.shape[0], :w.shape[1]]
        known = w > 0
        cur = np.where(known[..., None], c / np.maximum(w, 1e-6)[..., None], up)
        filled = cur
    out = np.where(a[..., None] > 0, rgb, filled)
    return np.clip(out, 0, 255).astype(np.uint8)


def edge_pad(img, pad):
    return np.pad(img, ((pad, pad), (pad, pad)) + ((0, 0),) * (img.ndim - 2), mode='edge')


def prepare(flevel_path, work, maps=None):
    fl = open_flevel(flevel_path)
    maps = maps or sorted(n for n in fl if '.' not in n and n not in ('maplist',))
    os.makedirs(f'{work}/in', exist_ok=True); os.makedirs(f'{work}/alpha', exist_ok=True)
    index = {}
    for nm in maps:
        try:
            bg = load_field(fl, nm)
        except Exception as e:  # mapas vazios / sem cenario
            print('pulando', nm, e); continue
        cache = {}
        gl = []
        groups = bg.groups()
        rendered = [bg.render_group(tiles, cache) for tiles in groups]
        # mascara do que fica sempre na frente (tiles estaticos e opacos), em coordenadas do mapa
        fx0 = min(o[0] for _, o in rendered); fy0 = min(o[1] for _, o in rendered)
        fx1 = max(o[0] + im.shape[1] for im, o in rendered); fy1 = max(o[1] + im.shape[0] for im, o in rendered)
        zids = [tiles[0].zid for tiles in groups]
        static = [not (tiles[0].param or tiles[0].blend) for tiles in groups]
        for gi, tiles in enumerate(groups):
            img, (ox, oy) = rendered[gi]
            if not (img[..., 3] > 0).any():
                continue
            # pixels escondidos por grupos mais proximos nao importam: viram 'desconhecidos'
            front = np.zeros((fy1 - fy0, fx1 - fx0), bool)
            for gj, (im2, (ox2, oy2)) in enumerate(rendered):
                if static[gj] and zids[gj] < zids[gi]:
                    front[oy2 - fy0:oy2 - fy0 + im2.shape[0], ox2 - fx0:ox2 - fx0 + im2.shape[1]] |= im2[..., 3] > 0
            hidden = front[oy - fy0:oy - fy0 + img.shape[0], ox - fx0:ox - fx0 + img.shape[1]]
            work_img = img.copy()
            work_img[hidden, 3] = 0
            if not (work_img[..., 3] > 0).any():
                work_img = img
            rgb = edge_pad(fill_transparent(work_img), PAD)
            alpha = np.pad(img[..., 3], PAD)
            base = f'{nm}__g{gi:03d}'
            Image.fromarray(rgb).save(f'{work}/in/{base}.png')
            Image.fromarray(alpha).save(f'{work}/alpha/{base}.png')
            gl.append({'file': base, 'ox': ox - PAD, 'oy': oy - PAD,
                       'tiles': [[t.dx, t.dy, t.sx, t.sy, t.size, *bg.page_key(t)] for t in tiles]})
        index[nm] = gl
    with open(f'{work}/index.json', 'w') as f:
        json.dump(index, f)
    print('mapas', len(index), 'grupos', sum(len(v) for v in index.values()))


def upscale_lanczos(work):
    os.makedirs(f'{work}/out', exist_ok=True)
    for fn in os.listdir(f'{work}/in'):
        im = Image.open(f'{work}/in/{fn}')
        im.resize((im.width * SCALE, im.height * SCALE), Image.LANCZOS).save(f'{work}/out/{fn}')


def smooth_alpha(al, g):
    """Amplia o recorte (0/255) em SCALE vezes com contorno suave.

    So o contorno real dos objetos e suavizado. Fora da area coberta pelos blocos o recorte
    e prolongado com o valor do bloco mais proximo, para nao arredondar as bordas de cada
    bloco (isso abriria frestas entre camadas vizinhas).
    """
    h, w = al.shape
    cover = np.zeros((h, w), bool)
    for dx, dy, sx, sy, size, tex, pal in g['tiles']:
        x = dx - g['ox']; y = dy - g['oy']
        cover[max(y, 0):y + size, max(x, 0):x + size] = True
    ext = al
    if not cover.all():
        _, (iy, ix) = ndimage.distance_transform_edt(~cover, return_indices=True)
        ext = al[iy, ix]
    if ext.min() == ext.max():
        return np.repeat(np.repeat(al, SCALE, 0), SCALE, 1)
    up = np.asarray(Image.fromarray(ext).resize((w * SCALE, h * SCALE), Image.LANCZOS))
    return np.where(up >= 128, 255, 0).astype(np.uint8)


FURO_MAX = 64  # pixels (no cenario original, 320x240)


def fill_small_holes(groups, alphas):
    """Fecha os furinhos do cenario: pixels soltos (pretos ou transparentes no original) que nenhuma
    camada cobre. No jogo original sao pontinhos pretos que somem na baixa resolucao; ampliados
    viram quadrados pretos. Cada furo e fechado so no grupo mais ao fundo que o cobre (os grupos
    vem do fundo para a frente), com a cor que o fill_transparent + Real-ESRGAN ja reconstruiu."""
    x0 = min(g['ox'] for g in groups); y0 = min(g['oy'] for g in groups)
    x1 = max(g['ox'] + a.shape[1] for g, a in zip(groups, alphas))
    y1 = max(g['oy'] + a.shape[0] for g, a in zip(groups, alphas))
    cov = np.zeros((y1 - y0, x1 - x0), bool)
    owner = np.full((y1 - y0, x1 - x0), -1, np.int32)
    for gi, (g, a) in enumerate(zip(groups, alphas)):
        oy, ox = g['oy'] - y0, g['ox'] - x0
        cov[oy:oy + a.shape[0], ox:ox + a.shape[1]] |= a > 0
        for dx, dy, sx, sy, size, tex, pal in g['tiles']:
            y = dy - y0; x = dx - x0
            o = owner[y:y + size, x:x + size]
            o[o < 0] = gi
    holes = (owner >= 0) & ~cov
    lab, n = ndimage.label(holes)
    if not n:
        return alphas, 0
    sizes = ndimage.sum(holes, lab, range(1, n + 1))
    small = np.isin(lab, np.nonzero(sizes <= FURO_MAX)[0] + 1)
    out = []
    for gi, (g, a) in enumerate(zip(groups, alphas)):
        oy, ox = g['oy'] - y0, g['ox'] - x0
        m = small[oy:oy + a.shape[0], ox:ox + a.shape[1]] & (owner[oy:oy + a.shape[0], ox:ox + a.shape[1]] == gi)
        if m.any():
            a = a.copy(); a[m] = 255
        out.append(a)
    return out, int(small.sum())


def assemble(flevel_path, work, out_root, maps=None):
    fl = open_flevel(flevel_path)
    index = json.load(open(f'{work}/index.json'))
    maps = maps or list(index)
    done = 0
    for nm in maps:
        bg = load_field(fl, nm)
        pages = {}
        groups = index[nm]
        if not groups:
            continue
        alphas = [np.asarray(Image.open(f'{work}/alpha/{g["file"]}.png')) for g in groups]
        alphas, _ = fill_small_holes(groups, alphas)
        for g, al0 in zip(groups, alphas):
            up_path = f'{work}/out/{g["file"]}.png'
            if not os.path.exists(up_path):
                continue
            up = np.asarray(Image.open(up_path).convert('RGB'))
            al = smooth_alpha(al0, g)
            assert up.shape[:2] == al.shape, (g['file'], up.shape, al.shape)
            for dx, dy, sx, sy, size, tex, pal in g['tiles']:
                key = (tex, pal)
                if key not in pages:
                    base = bg.page_rgba(tex, pal)
                    pages[key] = np.repeat(np.repeat(base, SCALE, 0), SCALE, 1).copy()
                x = (dx - g['ox']) * SCALE; y = (dy - g['oy']) * SCALE
                s = size * SCALE
                blk = np.dstack([up[y:y + s, x:x + s], al[y:y + s, x:x + s]])
                h, w = blk.shape[:2]
                pages[key][sy * SCALE:sy * SCALE + h, sx * SCALE:sx * SCALE + w] = blk
        if not pages:
            continue
        d = os.path.join(out_root, 'field', nm)
        os.makedirs(d, exist_ok=True)
        for (tex, pal), px in pages.items():
            Image.fromarray(px).save(os.path.join(d, f'{nm}_{tex:02d}_{pal:02d}.png'), optimize=False)
        done += 1
    print('mapas montados', done)


if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'prepare':
        prepare(sys.argv[2], sys.argv[3], sys.argv[4:] or None)
    elif cmd == 'upscale-lanczos':
        upscale_lanczos(sys.argv[2])
    elif cmd == 'assemble':
        assemble(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:] or None)
