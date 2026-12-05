"""Lista as saidas do Real-ESRGAN que vieram estragadas: pretas ou com conteudo que nao bate com a
entrada (a GPU sem memoria, dividindo com outro processo, ora grava preto, ora grava lixo).

Cada saida e reduzida ao tamanho da entrada e comparada com ela; diferenca media acima de LIMITE
(0-255 por canal) conta como estragada.
Uso: python tools/pretas.py <in> <out> <lista.txt> [--relatorio]
"""
import sys, os, numpy as np
from PIL import Image
from concurrent.futures import ThreadPoolExecutor

LIMITE = 20

d_in, d_out, lista = sys.argv[1], sys.argv[2], sys.argv[3]
fs = sorted(os.listdir(d_out))


def diff(f):
    i = Image.open(os.path.join(d_in, f)).convert('RGB')
    o = Image.open(os.path.join(d_out, f)).convert('RGB')
    if o.size != (i.size[0] * 4, i.size[1] * 4) and o.size != (i.size[0] * 2, i.size[1] * 2):
        return f, 255.0
    a = np.asarray(i, np.float32)
    b = np.asarray(o.resize(i.size, Image.BOX), np.float32)
    return f, float(np.abs(a - b).mean())


with ThreadPoolExecutor(12) as ex:
    res = list(ex.map(diff, fs))
bad = [f for f, d in res if d > LIMITE]
open(lista, 'w').write('\n'.join(bad))
if '--relatorio' in sys.argv:
    ds = np.array([d for _, d in res])
    for q in (50, 90, 99, 99.9):
        print(f'  p{q}: {np.percentile(ds, q):.1f}')
    for f, d in sorted(res, key=lambda x: -x[1])[:8]:
        print(f'  {d:6.1f} {f}')
print(d_out, 'saidas', len(fs), 'estragadas:', len(bad))
