"""Confere os videos HD quadro a quadro contra os originais: acha quadros que sairam pretos
(Real-ESRGAN sem memoria de GPU) comparando o brilho medio de cada quadro.
Uso: python tools/fmv_check.py <movies_originais> <videos_hd>   -> lista os videos com problema
"""
import os, sys, subprocess
import numpy as np
from concurrent.futures import ThreadPoolExecutor

def lumas(path):
    # compara em RGB: os originais vem sem faixa de cor marcada e os HD como tv; em 'gray' o FFmpeg
    # expandiria so os HD e todos pareceriam mais escuros
    r = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-vf', 'scale=32:22,format=rgb24', '-f', 'rawvideo', '-'],
                       capture_output=True)
    a = np.frombuffer(r.stdout, np.uint8)
    return a.reshape(-1, 32 * 22 * 3).mean(1)

def check(args):
    src, hd = args
    a, b = lumas(src), lumas(hd)
    n = min(len(a), len(b))
    bad = np.nonzero((a[:n] > 30) & (b[:n] < 20))[0]
    return os.path.basename(hd), len(a), len(b), bad

orig, hd = sys.argv[1], sys.argv[2]
jobs = [(os.path.join(orig, f), os.path.join(hd, f)) for f in sorted(os.listdir(hd))]
ruins = []
with ThreadPoolExecutor(4) as ex:
    for nome, na, nb, bad in ex.map(check, jobs):
        if len(bad) or na != nb:
            ruins.append(nome)
            print(f'{nome}: quadros {na}/{nb}, pretos {len(bad)} (ex.: {list(bad[:5])})')
print('videos com problema:', len(ruins), 'de', len(jobs))
open(os.path.join(hd, '..', 'fmv_ruins.txt'), 'w').write('\n'.join(ruins))
