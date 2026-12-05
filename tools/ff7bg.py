"""Leitura dos cenarios (backgrounds) de campo do FF7 PC e geracao das paginas HD para o FFNx.

Formato baseado na documentacao publica do formato de campo do FF7 PC (secao 9 = background,
secao 4 = paletas). O FFNx procura as paginas HD em:
    mods/Textures/field/<mapa>/<mapa>_<pagina:02>_<paleta:02>.png
"""
import struct, sys, os
import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(__file__))
from ff7lib import lgp_read, lzss_decompress  # noqa: E402

TILE_REC = 52


def split_sections(u):
    n = struct.unpack_from('<I', u, 2)[0]
    ptrs = struct.unpack_from('<%dI' % n, u, 6)
    out = []
    for p in ptrs:
        ln = struct.unpack_from('<I', u, p)[0]
        out.append(u[p + 4:p + 4 + ln])
    return out


def psx_to_rgba(c):
    """Converte cores PSX 15 bits (array uint16) em RGBA uint8. Cor 0 = transparente."""
    c = c.astype(np.uint32)
    r = (c & 31); g = (c >> 5) & 31; b = (c >> 10) & 31
    rgba = np.zeros(c.shape + (4,), np.uint8)
    rgba[..., 0] = (r << 3) | (r >> 2)
    rgba[..., 1] = (g << 3) | (g >> 2)
    rgba[..., 2] = (b << 3) | (b >> 2)
    rgba[..., 3] = np.where(c == 0, 0, 255)
    return rgba


def direct_to_rgba(c):
    """Cor direta 16 bits do PC (RGB565 com 5 bits de verde uteis)."""
    c = c.astype(np.uint32)
    b = c & 31; g = (c >> 6) & 31; r = c >> 11
    rgba = np.zeros(c.shape + (4,), np.uint8)
    rgba[..., 0] = (r << 3) | (r >> 2)
    rgba[..., 1] = (g << 3) | (g >> 2)
    rgba[..., 2] = (b << 3) | (b >> 2)
    rgba[..., 3] = 255
    rgba[c == 0] = 0
    rgba[c == 0x821] = (0, 0, 0, 255)
    return rgba


class Tile:
    __slots__ = ('layer', 'idx', 'dx', 'dy', 'sx', 'sy', 'tex', 'pal', 'zid', 'param', 'state',
                 'blend', 'trans', 'size')


class Background:
    def __init__(self, name, field_data):
        self.name = name
        secs = split_sections(field_data)
        self._read_palettes(secs[3])
        self._read_bg(secs[8])

    def _read_palettes(self, s):
        count = struct.unpack_from('<H', s, 10)[0]
        raw = np.frombuffer(s, np.uint16, count * 256, 12).reshape(count, 256)
        self.palettes = [psx_to_rgba(raw[i]) for i in range(count)]

    def _read_tiles(self, s, pos, n, layer):
        for i in range(n):
            o = pos + i * TILE_REC
            dx, dy = struct.unpack_from('<hh', s, o)
            sx, sy, sx2, sy2 = s[o + 8], s[o + 10], s[o + 12], s[o + 14]
            pal = s[o + 20]
            zid = struct.unpack_from('<H', s, o + 22)[0]
            param, state, blend = s[o + 24], s[o + 25], s[o + 26]
            trans, tex, tex2 = s[o + 28], s[o + 30], s[o + 32]
            t = Tile()
            t.layer = layer; t.idx = i; t.dx = dx; t.dy = dy; t.pal = pal
            if layer > 0 and blend:
                t.sx, t.sy, t.tex = sx2, sy2, tex2
            else:
                t.sx, t.sy, t.tex = sx, sy, tex
            t.param = param if layer > 0 else 0
            t.state = state if layer > 0 else 0
            t.blend = bool(blend) if layer > 0 else False
            t.trans = trans
            t.zid = {0: 4095, 2: 4096, 3: 0}.get(layer, zid)
            t.size = 32 if layer > 1 else 16
            if abs(dx) < 1024 and abs(dy) < 1024:
                self.tiles.append(t)

    def _read_bg(self, s):
        # flags de transparencia: se ligado, o indice 0 da paleta e transparente
        self.pal_flags = list(s[12:32])
        for i, f in enumerate(self.pal_flags):
            if f and i < len(self.palettes):
                self.palettes[i] = self.palettes[i].copy()
                self.palettes[i][0, 3] = 0
        self.tiles = []
        n1 = struct.unpack_from('<H', s, 44)[0]
        self._read_tiles(s, 52, n1, 0)
        cur = 52 + n1 * TILE_REC
        for layer, start in ((1, 27), (2, 21), (3, 21)):
            if s[cur]:
                n = struct.unpack_from('<H', s, cur + 5)[0]
                self._read_tiles(s, cur + start, n, layer)
                cur = cur + start + n * TILE_REC
            else:
                cur += 1
        assert s[cur:cur + 7] == b'TEXTURE', (self.name, s[cur:cur + 7])
        cur += 7
        self.pages = {}  # tex -> (depth, raw bytes)
        for tex in range(42):
            exists = struct.unpack_from('<H', s, cur)[0]; cur += 2
            if exists:
                _big, depth = struct.unpack_from('<HH', s, cur); cur += 4
                ln = 32768 if depth == 0 else depth * 65536
                self.pages[tex] = (depth, s[cur:cur + ln])
                cur += ln

    # ---------- decodificacao ----------
    def page_rgba(self, tex, pal):
        depth, raw = self.pages[tex]
        if depth == 1:
            idx = np.frombuffer(raw, np.uint8).reshape(256, 256)
            p = self.palettes[pal] if pal < len(self.palettes) else self.palettes[0]
            return p[idx]
        if depth == 2:
            c = np.frombuffer(raw, np.uint16).reshape(256, 256)
            return direct_to_rgba(c)
        # depth 0 (4 bits), raro no PC
        b = np.frombuffer(raw, np.uint8).reshape(256, 128)
        idx = np.stack([b & 15, b >> 4], -1).reshape(256, 256)
        return self.palettes[pal][idx]

    def page_key(self, t):
        """(pagina, paleta) usada pelo FFNx no nome do arquivo."""
        depth = self.pages[t.tex][0] if t.tex in self.pages else 1
        return (t.tex, t.pal if depth != 2 else 0)

    def tile_rgba(self, t, cache):
        k = self.page_key(t)
        if k not in cache:
            cache[k] = self.page_rgba(*k)
        pg = cache[k]
        return pg[t.sy:t.sy + t.size, t.sx:t.sx + t.size]

    # ---------- grupos espacialmente coerentes ----------
    def groups(self):
        """Agrupa tiles que formam uma imagem continua (mesma camada/profundidade/estado).
        Tiles que caem na mesma posicao vao para subgrupos diferentes."""
        out = {}
        for t in self.tiles:
            if t.tex not in self.pages:
                continue
            key = (t.layer, t.zid, t.param, t.state, t.blend, t.trans if t.blend else 0)
            sub = 0
            while True:
                g = out.setdefault(key + (sub,), {})
                if (t.dx, t.dy) not in g:
                    g[(t.dx, t.dy)] = t
                    break
                sub += 1
        return [list(g.values()) for _, g in sorted(out.items(), key=lambda kv: -kv[0][1])]

    def render_group(self, tiles, cache, pad=0):
        x0 = min(t.dx for t in tiles); y0 = min(t.dy for t in tiles)
        x1 = max(t.dx + t.size for t in tiles); y1 = max(t.dy + t.size for t in tiles)
        img = np.zeros((y1 - y0 + 2 * pad, x1 - x0 + 2 * pad, 4), np.uint8)
        for t in tiles:
            px = self.tile_rgba(t, cache)
            h, w = px.shape[:2]
            img[t.dy - y0 + pad:t.dy - y0 + pad + h, t.dx - x0 + pad:t.dx - x0 + pad + w] = px
        return img, (x0 - pad, y0 - pad)

    def render_preview(self):
        """Composicao aproximada do cenario inteiro (para comparacao antes/depois)."""
        cache = {}
        xs = [t.dx for t in self.tiles]; ys = [t.dy for t in self.tiles]
        x0, y0 = min(xs), min(ys)
        x1 = max(t.dx + t.size for t in self.tiles); y1 = max(t.dy + t.size for t in self.tiles)
        canvas = np.zeros((y1 - y0, x1 - x0, 3), np.float32)
        for t in sorted(self.tiles, key=lambda t: -t.zid):
            if t.tex not in self.pages or t.param:
                continue
            px = self.tile_rgba(t, cache).astype(np.float32)
            a = px[..., 3:4] / 255.0
            h, w = px.shape[:2]
            reg = canvas[t.dy - y0:t.dy - y0 + h, t.dx - x0:t.dx - x0 + w]
            if t.blend and t.trans == 1:
                reg += px[..., :3] * a
            elif t.blend and t.trans == 2:
                reg -= px[..., :3] * a
            elif t.blend and t.trans == 3:
                reg += px[..., :3] * a * 0.25
            elif t.blend:
                reg[:] = reg * (1 - a * 0.5) + px[..., :3] * a * 0.5
            else:
                reg[:] = reg * (1 - a) + px[..., :3] * a
        return np.clip(canvas, 0, 255).astype(np.uint8)


def open_flevel(path):
    return {name: data for name, data in lgp_read(path)}


def load_field(flevel, name):
    return Background(name, lzss_decompress(flevel[name]))
