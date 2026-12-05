"""Confere os videos HD quadro a quadro contra os originais: acha quadros que o Real-ESRGAN estragou
(GPU sem memoria: quadro preto ou com lixo) comparando cada quadro reduzido a 32x22 com o original.
Uso: python tools/fmv_check.py <movies_originais> <videos_hd> [--relatorio]  -> lista os videos com problema
"""
import os, sys, subprocess
import numpy as np
from concurrent.futures import ThreadPoolExecutor

LIMITE = 25  # diferenca media por canal (0-255) num quadro reduzido


def quadros(path):
    # compara em RGB: os originais vem sem faixa de cor marcada e os HD como tv; em 'gray' o FFmpeg
    # expandiria so os HD e todos pareceriam mais escuros
    r = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-vf', 'scale=32:22:flags=area,format=rgb24',
                        '-f', 'rawvideo', '-'], capture_output=True)
    return np.frombuffer(r.stdout, np.uint8).reshape(-1, 32 * 22 * 3).astype(np.float32)


def check(args):
    src, hd = args
    a, b = quadros(src), quadros(hd)
    n = min(len(a), len(b))
    d = np.abs(a[:n] - b[:n]).mean(1)
    bad = np.nonzero(d > LIMITE)[0]
    return os.path.basename(hd), len(a), len(b), bad, (float(d.max()) if n else 0.0)


orig, hd = sys.argv[1], sys.argv[2]
jobs = [(os.path.join(orig, f), os.path.join(hd, f)) for f in sorted(os.listdir(hd))]
ruins = []; maiores = []
with ThreadPoolExecutor(4) as ex:
    for nome, na, nb, bad, mx in ex.map(check, jobs):
        maiores.append((mx, nome))
        if len(bad) or na != nb:
            ruins.append(nome)
            print(f'{nome}: quadros {na}/{nb}, estragados {len(bad)} (ex.: {[int(x) for x in bad[:5]]})')
if '--relatorio' in sys.argv:
    for mx, nome in sorted(maiores, reverse=True)[:8]:
        print(f'  maior diferenca {mx:6.1f} {nome}')
print('videos com problema:', len(ruins), 'de', len(jobs))
open(os.path.join(hd, '..', 'fmv_ruins.txt'), 'w').write('\n'.join(ruins))
