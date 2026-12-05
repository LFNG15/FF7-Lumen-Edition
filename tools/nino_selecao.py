"""Confere a seleção fixa do NiNoStyle (installer/nino.json) contra os pacotes do catálogo do 7th Heaven.

Os .iro do 7th Heaven trazem várias variantes e opções com 'RuntimeVar' (armas dinâmicas), que só o
7th Heaven entende. O nino.json fixa a escolha: os padrões do autor, trocando 'armas dinâmicas' pelo
modelo normal, na ordem do mod.xml. Como no 7th Heaven (Wrap.MapFile), quando duas pastas trazem o
mesmo arquivo vale a listada PRIMEIRO. O instalador (Install-Nino) segue a mesma regra.

Uso: python tools/nino_selecao.py <pasta com os .iro extraídos>
"""
import json, os, struct, sys, collections

BS = chr(92)
RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def ler_iro(path):
    with open(path, 'rb') as d:
        sig, ver, flags, diro, n = struct.unpack('<4s4i', d.read(20))
        assert sig == b'IROS', path
        d.seek(diro + 4)
        out = []
        for _ in range(n):
            el, fl = struct.unpack('<HH', d.read(4))
            name = d.read(fl).decode('utf-16-le')
            ffl, off, ln = struct.unpack_from('<iqi', d.read(el - 4 - fl), 0)
            out.append((name, ffl, off, ln))
        return out


def selecionar(ents, pastas):
    """-> {destino relativo (ex.: char/aaaa.hrc): (nome no iro, offset, tamanho, pasta)}"""
    sel = {}
    for p in pastas:
        pre = p.replace('/', BS).lower() + BS
        for name, ffl, off, ln in ents:
            if name.lower().startswith(pre):
                rel = name[len(pre):].replace(BS, '/').lower()
                sel.setdefault(rel, (name, off, ln, p))
    return sel


if __name__ == '__main__':
    cfg = json.load(open(os.path.join(RAIZ, 'installer', 'nino.json'), encoding='utf-8'))
    for pk in cfg['pacotes']:
        ents = ler_iro(os.path.join(sys.argv[1], pk['iro']))
        assert all(e[1] == 0 for e in ents), 'arquivo comprimido no .iro: o instalador só copia trechos'
        nomes = {e[0].lower() for e in ents}
        for p in pk['pastas']:
            if not any(n.startswith(p.replace('/', BS).lower() + BS) for n in nomes):
                print('  PASTA VAZIA/INEXISTENTE:', p)
        sel = selecionar(ents, pk['pastas'])
        tops = collections.Counter(r.split('/')[0] for r in sel)
        print(pk['nome'], 'arquivos', len(sel), 'MB', round(sum(v[2] for v in sel.values()) / 1e6), dict(tops))
