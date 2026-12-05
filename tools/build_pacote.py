"""Monta o pacote do FINAL FANTASY VII: Lumen Edition.

Uso:
  python tools/build_pacote.py                      pasta dist/FF7_Lumen_Edition (para testar)
  python tools/build_pacote.py --release            arquivos da release em dist/release:
      FF7_Lumen_Edition_v<versao>.zip      instalador (o que o jogador baixa do site)
      FF7_Lumen_Edition_HD_<n>.zip         cenarios e texturas em HD, em partes de ate 1,9 GB
      FF7_Lumen_Edition_Videos_<n>.zip     videos em HD, em partes de ate 1,9 GB
    O instalador baixa as partes sozinho (lista, tamanhos e SHA-256 em pacotes.json).

Opcoes: --hd <pasta> (padrao build/conteudo_hd), --videos <pasta> (padrao build/conteudo_videos).
Sem --release, --hd/--videos copiam o conteudo para dentro da pasta (pacote offline).
--release --reusar v<x.y.z>: o conteudo HD e os videos nao mudaram; o pacotes.json aponta para as
    partes ja publicadas nessa release (as de dist/release ficam como estao) e so o instalador e refeito.
    'desde' (versao em que o conteudo mudou) faz o instalador pular o que ja esta instalado.
"""
import os, re, sys, json, shutil, hashlib, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIST = os.path.join(ROOT, 'dist', 'FF7_Lumen_Edition')
REL = os.path.join(ROOT, 'dist', 'release')
FFNX = os.path.join(ROOT, 'downloads', 'ffnx-1.25.2')
FONT = os.path.join(ROOT, 'build', 'conteudo_fonte')
REPO = 'LFNG15/FF7-Lumen-Edition'
PARTE_MAX = 1_900_000_000  # limite do GitHub: 2 GiB por arquivo da release


def copytree(src, dst, skip=()):
    for dp, _, fs in os.walk(src):
        for f in fs:
            if f in skip:
                continue
            s = os.path.join(dp, f)
            d = os.path.join(dst, os.path.relpath(s, src))
            os.makedirs(os.path.dirname(d), exist_ok=True)
            shutil.copy2(s, d)


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for b in iter(lambda: f.read(1 << 22), b''):
            h.update(b)
    return h.hexdigest()


def arg(name, default):
    a = sys.argv[1:]
    return a[a.index(name) + 1] if name in a else default


def zip_partes(src, prefixo):
    """Divide a arvore src em zips sem compressao (PNG e video ja sao comprimidos)."""
    files = []
    for dp, _, fs in os.walk(src):
        for f in fs:
            p = os.path.join(dp, f)
            files.append((os.path.relpath(p, src).replace(os.sep, '/'), p, os.path.getsize(p)))
    files.sort()
    grupos, atual, tam = [], [], 0
    for item in files:
        if atual and tam + item[2] > PARTE_MAX:
            grupos.append(atual)
            atual, tam = [], 0
        atual.append(item)
        tam += item[2]
    if atual:
        grupos.append(atual)
    partes = []
    for i, g in enumerate(grupos, 1):
        nome = f'{prefixo}_{i}.zip'
        out = os.path.join(REL, nome)
        with zipfile.ZipFile(out, 'w', zipfile.ZIP_STORED, allowZip64=True) as z:
            for rel, p, _ in g:
                z.write(p, rel)
        partes.append({'arquivo': nome, 'bytes': os.path.getsize(out), 'sha256': sha256(out), 'arquivos': len(g)})
        print(f'  {nome}: {len(g)} arquivos, {partes[-1]["bytes"] / 1e9:.2f} GB')
    return partes


def main():
    args = sys.argv[1:]
    versao = open(os.path.join(ROOT, 'installer', 'VERSAO.txt')).read().strip()
    reusar = arg('--reusar', None)
    if reusar:
        with open(os.path.join(DIST, 'pacotes.json'), encoding='utf-8') as f:
            antigo = json.load(f)
        assert antigo['url'].rstrip('/').endswith('/' + reusar), f"dist/FF7_Lumen_Edition/pacotes.json nao e da {reusar}: {antigo['url']}"
    shutil.rmtree(DIST, ignore_errors=True)
    os.makedirs(DIST)
    copytree(os.path.join(ROOT, 'installer'), DIST, skip={'pacotes.json'})
    copytree(FFNX, os.path.join(DIST, 'ffnx'), skip={'FFNx.pdb', 'FFNx.toml'})
    shutil.copy2(os.path.join(FFNX, 'FFNx.toml'), os.path.join(DIST, 'FFNx.toml'))
    lic = os.path.join(DIST, 'licencas')
    os.makedirs(lic)
    shutil.copy2(os.path.join(ROOT, 'downloads', 'fonts', 'OFL.txt'), os.path.join(lic, 'OFL-FiraSans.txt'))
    shutil.copy2(os.path.join(FFNX, 'COPYING.TXT'), os.path.join(lic, 'GPL-3.0-FFNx.txt'))
    if os.path.isdir(FONT):
        copytree(FONT, os.path.join(DIST, 'conteudo', 'fonte'))

    if '--release' in args and reusar:
        for fn in os.listdir(REL):
            if re.fullmatch(r'FF7_Lumen_Edition_v[\d.]+\.zip', fn):
                os.remove(os.path.join(REL, fn))
        pacotes = {'versao': versao, 'url': antigo['url'], 'conteudos': antigo['conteudos']}
        for c in pacotes['conteudos'].values():
            c.setdefault('desde', reusar.lstrip('v'))  # versao em que esse conteudo mudou pela ultima vez
    elif '--release' in args:
        shutil.rmtree(REL, ignore_errors=True)
        os.makedirs(REL)
        pacotes = {'versao': versao, 'url': f'https://github.com/{REPO}/releases/download/v{versao}/', 'conteudos': {}}
        for nome, pasta, prefixo in (('hd', arg('--hd', os.path.join(ROOT, 'build', 'conteudo_hd')), 'FF7_Lumen_Edition_HD'),
                                     ('videos', arg('--videos', os.path.join(ROOT, 'build', 'conteudo_videos')), 'FF7_Lumen_Edition_Videos')):
            if os.path.isdir(pasta) and any(os.scandir(pasta)):
                print(nome)
                pacotes['conteudos'][nome] = {'desde': versao, 'partes': zip_partes(pasta, prefixo)}
    if '--release' in args:
        with open(os.path.join(DIST, 'pacotes.json'), 'w', encoding='utf-8') as f:
            json.dump(pacotes, f, ensure_ascii=False, indent=1)
        base = shutil.make_archive(os.path.join(REL, f'FF7_Lumen_Edition_v{versao}'), 'zip', os.path.dirname(DIST), os.path.basename(DIST))
        print('instalador:', base, f'{os.path.getsize(base) / 1e6:.1f} MB')
        with open(os.path.join(REL, 'SHA256SUMS.txt'), 'w') as f:
            for fn in sorted(os.listdir(REL)):
                if fn.endswith('.zip'):
                    f.write(f'{sha256(os.path.join(REL, fn))}  {fn}\n')
    else:
        for opt, sub in (('--hd', 'hd'), ('--videos', 'videos')):
            if opt in args:
                copytree(arg(opt, ''), os.path.join(DIST, 'conteudo', sub))
    n = sum(len(fs) for _, _, fs in os.walk(DIST))
    size = sum(os.path.getsize(os.path.join(dp, f)) for dp, _, fs in os.walk(DIST) for f in fs)
    print(f'pacote: {DIST}  {n} arquivos  {size / 1e6:.1f} MB')


if __name__ == '__main__':
    main()
