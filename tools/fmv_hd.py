"""Amplia os videos (FMV) do jogo 2x e grava em ff7/workingdir/override/movies (o FFNx toca de la,
sem mexer nos originais). Processa em blocos para nao encher o disco.

Saida: H.264 8 bits yuv420p BT.709 faixa limitada (decodificacao por hardware no FFNx),
audio original copiado, conteiner MKV com o nome .avi que o jogo espera.

Uso:
  python fmv_hd.py <movies_dir> <saida_dir> <work_dir> --upscaler esrgan:<realesrgan.exe> [videos...]
  python fmv_hd.py <movies_dir> <saida_dir> <work_dir> --upscaler lanczos [videos...]
"""
import os, sys, glob, shutil, subprocess
import numpy as np
from PIL import Image

CHUNK = 300  # quadros por bloco (20 s a 15 fps)


def run(cmd):
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(' '.join(cmd) + '\n' + r.stderr[-2000:])
    return r.stdout


def probe(path, entry, stream='v'):
    return run(['ffprobe', '-v', 'error', '-select_streams', stream, '-show_entries', entry,
                '-of', 'csv=p=0', path]).strip()


def quadro_preto(orig, hd):
    """True se o quadro ampliado saiu preto (ou nao existe) e o original nao e escuro."""
    if not os.path.exists(hd):
        return True
    a = np.asarray(Image.open(orig).convert('L').reduce(8)).mean()
    if a <= 30:
        return False
    return np.asarray(Image.open(hd).convert('L').reduce(16)).mean() < 20


def upscale_dir(src, dst, upscaler):
    os.makedirs(dst, exist_ok=True)
    if upscaler == 'lanczos':
        run(['ffmpeg', '-v', 'error', '-y', '-i', os.path.join(src, '%06d.png'), '-vf', 'scale=iw*2:ih*2:flags=lanczos',
             os.path.join(dst, '%06d.png')])
    elif upscaler.startswith('esrgan:'):
        exe = upscaler.split(':', 1)[1]
        # JPG (qualidade maxima) na saida: gravar PNG em 2560x1792 era o gargalo (4x mais lento)
        run([exe, '-i', src, '-o', dst, '-n', 'realesr-animevideov3', '-s', '2', '-f', 'jpg', '-j', '2:4:4',
             '-m', os.path.join(os.path.dirname(exe), 'models')])
        # Quando o GPU fica sem memoria (outro programa usando), o Real-ESRGAN grava quadros pretos
        # sem dar erro. Confere cada quadro e refaz os pretos com blocos menores.
        for tentativa in range(4):
            ruins = [f for f in sorted(os.listdir(src)) if quadro_preto(os.path.join(src, f), os.path.join(dst, f[:-4] + '.jpg'))]
            if not ruins:
                return
            print(f'  {len(ruins)} quadros pretos, refazendo (tentativa {tentativa + 1})', flush=True)
            r_in = src + '_redo'; r_out = dst + '_redo'
            for d in (r_in, r_out):
                shutil.rmtree(d, ignore_errors=True); os.makedirs(d)
            for f in ruins:
                shutil.copy2(os.path.join(src, f), r_in)
            run([exe, '-i', r_in, '-o', r_out, '-n', 'realesr-animevideov3', '-s', '2', '-f', 'jpg', '-t', '256',
                 '-m', os.path.join(os.path.dirname(exe), 'models')])
            for f in os.listdir(r_out):
                os.replace(os.path.join(r_out, f), os.path.join(dst, f))
        raise RuntimeError(f'quadros continuam pretos depois de 4 tentativas: {ruins[:5]}')
    else:
        raise ValueError(upscaler)


def process(movie, out_dir, work, upscaler):
    name = os.path.basename(movie)
    out = os.path.join(out_dir, name)
    if os.path.exists(out):
        print('ja existe', name); return
    if probe(movie, 'stream=r_frame_rate') != '15/1':
        print('pulado (nao e FMV de 15 fps: creditos/logo)', name); return
    w = os.path.join(work, os.path.splitext(name)[0])
    shutil.rmtree(w, ignore_errors=True); os.makedirs(w)
    frames = os.path.join(w, 'f'); os.makedirs(frames)
    run(['ffmpeg', '-v', 'error', '-i', movie, '-fps_mode', 'passthrough', os.path.join(frames, '%06d.png')])
    allf = sorted(os.listdir(frames))
    segs = []
    for i in range(0, len(allf), CHUNK):
        cin = os.path.join(w, 'in'); cup = os.path.join(w, 'up')
        shutil.rmtree(cin, ignore_errors=True); shutil.rmtree(cup, ignore_errors=True); os.makedirs(cin)
        for j, f in enumerate(allf[i:i + CHUNK]):
            os.replace(os.path.join(frames, f), os.path.join(cin, f'{j:06d}.png'))
        upscale_dir(cin, cup, upscaler)
        seg = os.path.join(w, f'seg{i // CHUNK:04d}.mkv')
        ext = 'jpg' if upscaler.startswith('esrgan:') else 'png'
        run(['ffmpeg', '-v', 'error', '-y', '-framerate', '15', '-i', os.path.join(cup, '%06d.' + ext),
             '-c:v', 'libx264', '-preset', 'medium', '-crf', '17', '-pix_fmt', 'yuv420p',
             '-vf', 'scale=out_color_matrix=bt709:out_range=tv',
             '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-color_range', 'tv',
             '-chroma_sample_location', 'center', seg])
        segs.append(seg)
    lst = os.path.join(w, 'list.txt')
    with open(lst, 'w') as f:
        f.writelines(f"file '{s}'\n" for s in segs)
    has_audio = bool(probe(movie, 'stream=codec_name', 'a'))
    tmp = os.path.join(w, 'final.mkv')
    cmd = ['ffmpeg', '-v', 'error', '-y', '-f', 'concat', '-safe', '0', '-i', lst]
    if has_audio:
        cmd += ['-i', movie, '-map', '0:v', '-map', '1:a', '-c:a', 'copy']
    cmd += ['-c:v', 'copy', tmp]
    run(cmd)
    os.makedirs(out_dir, exist_ok=True)
    shutil.move(tmp, out)  # MKV com nome .avi: o FFmpeg do FFNx detecta o conteiner pelo conteudo
    shutil.rmtree(w, ignore_errors=True)
    print('ok', name, len(allf), 'quadros')


if __name__ == '__main__':
    a = sys.argv[1:]
    up = a[a.index('--upscaler') + 1]; del a[a.index('--upscaler'):a.index('--upscaler') + 2]
    movies_dir, out_dir, work = [os.path.abspath(x) for x in a[:3]]
    names = a[3:] or [os.path.basename(p) for p in sorted(glob.glob(os.path.join(movies_dir, '*.avi')))]
    for n in names:
        process(os.path.join(movies_dir, n), out_dir, work, up)
