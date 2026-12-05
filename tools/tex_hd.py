"""Texturas .TEX (menu, batalha, magias, mapa-mundi, modelos, creditos) -> PNG HD para o FFNx.

O FFNx procura:  mods/Textures/<lgp>/<nome_sem_extensao>_<paleta:02>.png
onde <lgp> e o nome curto do pacote (menu, battle, magic, world, char, cr, disc...).

Uso:
  python tex_hd.py prepare  <data_dir> <work>
  python tex_hd.py upscale-lanczos <work>
  python tex_hd.py assemble <work> <saida_mods_Textures> [--skip lista.txt]
"""
import os, sys, json, struct
import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(__file__))
from ff7lib import lgp_read  # noqa: E402
from bg_hd import fill_transparent, edge_pad, SCALE  # noqa: E402

PAD = 4
# pacote no disco -> nome curto usado pelo FFNx (tabela lgp_names do FFNx)
PACKS = {
    r'menu\menu_us.lgp': 'menu',
    r'battle\battle.lgp': 'battle',
    r'battle\magic.lgp': 'magic',
    r'wm\world_us.lgp': 'world',
    r'field\char.lgp': 'char',
    r'cd\cr_us.lgp': 'cr',
    r'cd\disc_us.lgp': 'disc',
}


def parse_tex(d):
    """Decodifica um arquivo TEX do FF7 PC. Devolve lista de imagens RGBA (uma por paleta)."""
    if len(d) < 0xEC or struct.unpack_from('<I', d, 0)[0] != 1:
        return None
    u = lambda o: struct.unpack_from('<I', d, o)[0]
    color_key = u(0x08)
    npal = u(0x30)
    w, h = u(0x3C), u(0x40)
    use_pal = u(0x4C)
    pal_size = u(0x58)
    bypp = u(0x68)
    if not (0 < w <= 4096 and 0 < h <= 4096 and bypp in (1, 2, 3, 4)):
        return None
    o = 0xEC
    pal = None
    if use_pal:
        if pal_size == 0 or o + pal_size * 4 > len(d):
            return None
        pal = np.frombuffer(d, np.uint8, pal_size * 4, o).reshape(pal_size, 4)[:, [2, 1, 0, 3]].copy()  # BGRA -> RGBA
        o += pal_size * 4
    npx = w * h * bypp
    if o + npx > len(d):
        return None
    px = np.frombuffer(d, np.uint8, npx, o)
    o += npx
    colorkeys = None
    if u(0xBC) and npal and o + npal <= len(d):
        colorkeys = d[o:o + npal]
    images = []
    if use_pal and bypp == 1:
        idx = px.reshape(h, w)
        npal = max(1, npal)
        per = max(1, pal_size // npal)
        for p in range(npal):
            cols = pal[p * per:(p + 1) * per].copy()
            if len(cols) < 256:
                cols = np.vstack([cols, np.zeros((256 - len(cols), 4), np.uint8)])
            cols[:, 3] = 255
            if color_key:
                black = (cols[:, 0] == 0) & (cols[:, 1] == 0) & (cols[:, 2] == 0)
                cols[black, 3] = 0
            if colorkeys is not None and colorkeys[p]:
                cols[0, 3] = 0
            images.append(cols[idx])
    else:
        # cor direta: usa mascaras/deslocamentos do cabecalho
        val = np.zeros(w * h, np.uint32)
        for b in range(bypp):
            val |= px[b::bypp].astype(np.uint32) << (8 * b)
        img = np.zeros((w * h, 4), np.uint8)
        for ch, (mo, so, bo) in enumerate(((0x7C, 0x8C, 0x6C), (0x80, 0x90, 0x70), (0x84, 0x94, 0x74), (0x88, 0x98, 0x78))):
            mask, shift, bits = u(mo), u(so), u(bo)
            if bits == 0:
                img[:, ch] = 255
                continue
            v = (val & mask) >> shift
            img[:, ch] = (v * 255 // ((1 << bits) - 1)).astype(np.uint8)
        if color_key:
            img[(img[:, 0] == 0) & (img[:, 1] == 0) & (img[:, 2] == 0), 3] = 0
        images.append(img.reshape(h, w, 4))
    return images


def prepare(data_dir, work):
    os.makedirs(f'{work}/in', exist_ok=True); os.makedirs(f'{work}/alpha', exist_ok=True)
    index = []
    for rel, short in PACKS.items():
        p = os.path.join(data_dir, rel)
        if not os.path.exists(p):
            print('falta', rel); continue
        n = 0
        for name, data in lgp_read(p):
            imgs = parse_tex(data)
            if not imgs:
                continue
            base = name.rsplit('.', 1)[0] if name.lower().endswith('.tex') else name
            for pi, img in enumerate(imgs):
                if not (img[..., 3] > 0).any():
                    continue
                key = f'{short}__{base}__{pi:02d}'
                Image.fromarray(edge_pad(fill_transparent(img), PAD)).save(f'{work}/in/{key}.png')
                Image.fromarray(np.pad(img[..., 3], PAD)).save(f'{work}/alpha/{key}.png')
                index.append({'key': key, 'path': f'{short}/{base}_{pi:02d}.png',
                              'binary_alpha': bool(np.isin(img[..., 3], (0, 255)).all())})
                n += 1
        print(short, 'imagens', n)
    json.dump(index, open(f'{work}/index.json', 'w'))
    print('total', len(index))


def assemble(work, out_root, skip=()):
    index = json.load(open(f'{work}/index.json'))
    skip = {s.lower() for s in skip}
    n = 0
    for e in index:
        if e['path'].lower() in skip:
            continue
        up_p = f'{work}/out/{e["key"]}.png'
        if not os.path.exists(up_p):
            continue
        up = Image.open(up_p).convert('RGB')
        al = Image.open(f'{work}/alpha/{e["key"]}.png')
        al = np.asarray(al.resize(up.size, Image.LANCZOS)).astype(np.int32)
        if e['binary_alpha']:
            al = np.where(al >= 128, 255, 0)
        rgba = np.dstack([np.asarray(up), np.clip(al, 0, 255).astype(np.uint8)])
        p = PAD * SCALE
        rgba = rgba[p:-p, p:-p]
        dst = os.path.join(out_root, e['path'])
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        Image.fromarray(rgba).save(dst)
        n += 1
    print('texturas gravadas', n)


if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'prepare':
        prepare(sys.argv[2], sys.argv[3])
    elif cmd == 'upscale-lanczos':
        from bg_hd import upscale_lanczos
        upscale_lanczos(sys.argv[2])
    elif cmd == 'assemble':
        skip = []
        if '--skip' in sys.argv:
            skip = open(sys.argv[sys.argv.index('--skip') + 1]).read().split()
        assemble(sys.argv[2], sys.argv[3], skip)
