"""Monta dist/FF7_Remaster_PTBR (pasta pronta para zipar).

Uso: python tools/build_pacote.py [--hd build/conteudo_hd] [--zip]
"""
import os, sys, shutil

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIST = os.path.join(ROOT, 'dist', 'FF7_Remaster_PTBR')
FFNX = os.path.join(ROOT, 'downloads', 'ffnx-1.25.2')
FONT = os.path.join(ROOT, 'build', 'conteudo_fonte')


def copytree(src, dst, skip=()):
    for dp, _, fs in os.walk(src):
        for f in fs:
            if f in skip:
                continue
            s = os.path.join(dp, f)
            d = os.path.join(dst, os.path.relpath(s, src))
            os.makedirs(os.path.dirname(d), exist_ok=True)
            shutil.copy2(s, d)


def main():
    args = sys.argv[1:]
    shutil.rmtree(DIST, ignore_errors=True)
    os.makedirs(DIST)
    inst = os.path.join(ROOT, 'installer')
    for f in os.listdir(inst):
        shutil.copy2(os.path.join(inst, f), DIST)
    copytree(FFNX, os.path.join(DIST, 'ffnx'), skip={'FFNx.pdb', 'FFNx.toml'})
    shutil.copy2(os.path.join(FFNX, 'FFNx.toml'), os.path.join(DIST, 'FFNx.toml'))
    os.makedirs(os.path.join(DIST, 'licencas'))
    shutil.copy2(os.path.join(ROOT, 'downloads', 'fonts', 'OFL.txt'), os.path.join(DIST, 'licencas', 'OFL-FiraSans.txt'))
    shutil.copy2(os.path.join(FFNX, 'COPYING.TXT'), os.path.join(DIST, 'licencas', 'GPL-3.0-FFNx.txt'))
    if os.path.isdir(FONT):
        copytree(FONT, os.path.join(DIST, 'conteudo', 'fonte'))
    if '--hd' in args:
        copytree(args[args.index('--hd') + 1], os.path.join(DIST, 'conteudo', 'hd'))
    n = sum(len(fs) for _, _, fs in os.walk(DIST))
    size = sum(os.path.getsize(os.path.join(dp, f)) for dp, _, fs in os.walk(DIST) for f in fs)
    print(f'pacote: {DIST}  {n} arquivos  {size / 1e6:.1f} MB')
    if '--zip' in args:
        z = shutil.make_archive(DIST, 'zip', os.path.dirname(DIST), os.path.basename(DIST))
        print('zip:', z, f'{os.path.getsize(z) / 1e6:.1f} MB')


if __name__ == '__main__':
    main()
