import sys, os, numpy as np
from PIL import Image
from concurrent.futures import ThreadPoolExecutor
d_in, d_out, lista = sys.argv[1], sys.argv[2], sys.argv[3]
fs = sorted(os.listdir(d_out))
def check(f):
    o = np.asarray(Image.open(os.path.join(d_out, f)).convert('RGB'))
    if o.max() == 0:
        i = np.asarray(Image.open(os.path.join(d_in, f)).convert('RGB'))
        if i.max() > 16:  # entradas quase pretas podem sair pretas mesmo
            return f
with ThreadPoolExecutor(12) as ex:
    bad = [f for f in ex.map(check, fs) if f]
open(lista, 'w').write('\n'.join(bad))
print(d_out, 'saidas', len(fs), 'pretas (com entrada nao preta):', len(bad))
