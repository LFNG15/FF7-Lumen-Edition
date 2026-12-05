import struct, os

# ---------------- LGP ----------------
def lgp_read(path):
    with open(path,'rb') as f: d=f.read()
    assert d[2:12]==b'SQUARESOFT', d[:12]
    n=struct.unpack_from('<I',d,12)[0]
    files=[]
    for i in range(n):
        o=16+27*i
        name=d[o:o+20].split(b'\0')[0].decode('latin1')
        off=struct.unpack_from('<I',d,o+20)[0]
        nm2=d[off:off+20].split(b'\0')[0].decode('latin1')
        ln=struct.unpack_from('<I',d,off+20)[0]
        files.append((name,d[off+24:off+24+ln]))
    return files

def lgp_raw(path):
    with open(path,'rb') as f: return f.read()

# ---------------- LZSS ----------------
def lzss_decompress(d, limit=None):
    clen=struct.unpack_from('<I',d,0)[0]
    src=d[4:4+clen]; out=bytearray(); i=0; n=len(src)
    while i<n:
        if limit is not None and len(out)>=limit: break
        ctrl=src[i]; i+=1
        for b in range(8):
            if i>=n: break
            if ctrl&(1<<b):
                out.append(src[i]); i+=1
            else:
                if i+1>=n: i=n; break
                b1=src[i]; b2=src[i+1]; i+=2
                ln=(b2&0x0F)+3
                tail=len(out)
                real=tail-((tail-18-(b1|((b2&0xF0)<<4)))&0xFFF)
                if real>=0 and real+ln<=tail:
                    out+=out[real:real+ln]
                else:
                    for k in range(ln):
                        p=real+k
                        out.append(out[p] if p>=0 else 0)
    return bytes(out)

def lzss_compress(data):
    """Greedy LZSS compatible with FF7 (4096 window, len 3..18)."""
    data=bytes(data); n=len(data); out=bytearray(); i=0
    heads={}  # 3-byte key -> list of positions
    MAXC=64
    ctrl_pos=-1; bit=8
    while i<n:
        if bit==8:
            ctrl_pos=len(out); out.append(0); bit=0
        best_len=0; best_pos=0
        if i+3<=n:
            key=data[i:i+3]
            lst=heads.get(key)
            if lst:
                lim=i-4096+18  # safe window
                maxl=min(18,n-i)
                cnt=0
                for p in reversed(lst):
                    if p<i-4078: break
                    cnt+=1
                    if cnt>MAXC: break
                    l=3
                    while l<maxl and data[p+l]==data[i+l]: l+=1
                    if l>best_len:
                        best_len=l; best_pos=p
                        if l==maxl: break
        if best_len>=3:
            off=(best_pos-18)&0xFFF
            out.append(off&0xFF); out.append(((off>>4)&0xF0)|(best_len-3))
            step=best_len
        else:
            out[ctrl_pos]|=(1<<bit); out.append(data[i]); step=1
        for k in range(step):
            if i+k+3<=n:
                key=data[i+k:i+k+3]
                heads.setdefault(key,[]).append(i+k)
        i+=step; bit+=1
    return struct.pack('<I',len(out))+bytes(out)

# ---------------- FF7 text ----------------
_MAC = ("ÄÅÇÉÑÖÜáàâäãåçéèêëíìîïñóòôöõúùûü†°¢£§•¶ß®©™´¨≠ÆØ∞±≤≥¥µ∂ΣΠπ∫ªºΩæø¿¡¬√ƒ≈∆«»… ÀÃÕŒœ–—“”‘’÷◊ÿŸ⁄¤‹›ﬁﬂ■▪‚„‰ÂÊÁËÈÍÎÏÌÓÔ ÒÚÛÙ")
TABLE={}
for c in range(0x00,0x5F): TABLE[c]=chr(c+0x20)
for k,ch in enumerate(_MAC):
    if 0x60+k<0xE0: TABLE[0x60+k]=ch
REV={}
for _k in sorted(TABLE): REV.setdefault(TABLE[_k],_k)
CTRL={0xE0:'{CHOICE}',0xE1:'{TAB}',0xE2:', ',0xE3:'."',0xE4:'…"',0xE5:'{E5}',0xE6:'{E6}',
      0xE7:'\n',0xE8:'{NEW}\n',0xE9:'{E9}',0xEA:'{CLOUD}',0xEB:'{BARRET}',0xEC:'{TIFA}',0xED:'{AERITH}',
      0xEE:'{REDXIII}',0xEF:'{YUFFIE}',0xF0:'{CAIT}',0xF1:'{VINCENT}',0xF2:'{CID}',0xF3:'{PARTY1}',
      0xF4:'{PARTY2}',0xF5:'{PARTY3}',0xF6:'{CIRCLE}',0xF7:'{TRIANGLE}',0xF8:'{SQUARE}',0xF9:'{CROSS}',
      0xFA:'{FA}',0xFB:'{FB}',0xFC:'{FC}',0xFD:'{FD}'}
FE={0xD2:'{GRAY}',0xD3:'{BLUE}',0xD4:'{RED}',0xD5:'{PURPLE}',0xD6:'{GREEN}',0xD7:'{CYAN}',0xD8:'{YELLOW}',
    0xD9:'{WHITE}',0xDA:'{FLASH}',0xDB:'{RAINBOW}',0xDC:'{PAUSE}',0xDE:'{NUM}',0xDF:'{HEX}',0xE0:'{SCROLL}',
    0xE1:'{RNUM}',0xE9:'{FIXED}'}

def decode(b, field=True):
    s=[];i=0
    while i<len(b):
        c=b[i]
        if c==0xFF: break
        if c==0xFE and i+1<len(b):
            c2=b[i+1]
            if c2 in (0xDD,):  # wait N
                s.append('{WAIT %d}'%struct.unpack_from('<H',b,i+2)[0]); i+=4; continue
            if c2==0xE2:  # var text
                s.append('{VAR %02X %02X %02X %02X}'%tuple(b[i+2:i+6])); i+=6; continue
            if c2 in FE: s.append(FE[c2]); i+=2; continue
            s.append('{FE %02X}'%c2); i+=2; continue
        if c==0xF8 and not field:
            s.append('{F8 %02X}'%b[i+1]); i+=2; continue
        if c==0xF9 and not field:
            s.append('{F9 %02X}'%b[i+1]); i+=2; continue
        if not field and 0xEA<=c<=0xF0 and b[i+1:i+3]==bytes([255,255]):
            s.append('{%02X}'%c); i+=3; continue
        if c in CTRL:
            if not field and c>=0xEA: s.append('{%02X}'%c)
            else: s.append(CTRL[c])
            i+=1; continue
        if c in TABLE: s.append(TABLE[c] if TABLE[c] not in '{}' else '{%02X}'%c); i+=1; continue
        s.append('{%02X}'%c); i+=1
    return ''.join(s)

import re
_tok=re.compile(r'\{([^}]*)\}|(\n)|(.)',re.S)
RCTRL={v:k for k,v in CTRL.items() if v.startswith('{')}
RFE={v:k for k,v in FE.items()}
def encode(s, field=True, terminate=True):
    out=bytearray()
    s=s.replace('{NEW}\n','{NEW}')
    for m in _tok.finditer(s):
        t,nl,ch=m.groups()
        if nl: out.append(0xE7)
        elif ch is not None:
            ch={'\u2026':'…'}.get(ch,ch)
            if ch not in REV: raise ValueError('char %r not encodable'%ch)
            out.append(REV[ch])
        else:
            tag='{'+t+'}'
            if tag=='{NEW}': out.append(0xE8)
            elif tag in RCTRL and tag!='\n': out.append(RCTRL[tag])
            elif tag in RFE: out+=bytes([0xFE,RFE[tag]])
            elif t.startswith('WAIT '): out+=bytes([0xFE,0xDD])+struct.pack('<H',int(t[5:]))
            elif t.startswith('VAR '): out+=bytes([0xFE,0xE2])+bytes(int(x,16) for x in t[4:].split())
            elif t.startswith('FE '): out+=bytes([0xFE,int(t[3:],16)])
            elif t.startswith('F8 '): out+=bytes([0xF8,int(t[3:],16)])
            elif t.startswith('F9 '): out+=bytes([0xF9,int(t[3:],16)])
            elif re.fullmatch(r'[0-9A-F]{2}',t):
                v=int(t,16); out.append(v)
                if not field and 0xEA<=v<=0xF0: out+=bytes([255,255])
            else: raise ValueError('bad tag '+tag)
    if terminate: out.append(0xFF)
    return bytes(out)

# ------------- kernel-style gzip archives -------------
import gzip
def kgz_read(path):
    d=open(path,'rb').read(); i=0; out=[]
    while i+6<=len(d):
        cl,ul,ty=struct.unpack_from('<HHH',d,i)
        if cl==0: break
        out.append((ty,gzip.decompress(d[i+6:i+6+cl]))); i+=6+cl
    return out
def kgz_write(path,secs):
    out=bytearray()
    for ty,u in secs:
        c=gzip.compress(u,9,mtime=0)
        out+=struct.pack('<HHH',len(c),len(u),ty)+c
    open(path,'wb').write(out)


def lzss_compress_fast(data):
    data=bytes(data); n=len(data); out=bytearray(); i=0
    ctrl_pos=0; bit=8; rf=data.rfind
    while i<n:
        if bit==8:
            ctrl_pos=len(out); out.append(0); bit=0
        lo=i-4078 if i>4078 else 0
        best=0; bp=0
        if i+3<=n and i>0:
            p=rf(data[i:i+3],lo,i+2)
            if p>=0:
                best=3; bp=p; maxl=min(18,n-i)
                while best<maxl:
                    q=rf(data[i:i+best+1],lo,i+best)
                    if q<0: break
                    best+=1; bp=q
        if best>=3:
            off=(bp-18)&0xFFF
            out.append(off&0xFF); out.append(((off>>4)&0xF0)|(best-3)); i+=best
        else:
            out[ctrl_pos]|=(1<<bit); out.append(data[i]); i+=1
        bit+=1
    return struct.pack('<I',len(out))+bytes(out)
