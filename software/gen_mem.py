#!/usr/bin/env python3
"""ELF32 little-endian -> full-depth 32-bit $readmemh images + COE."""
import argparse, struct
from pathlib import Path
SHT_NOBITS=8
IMEM_BASE=0x00000000
DMEM_BASE=0x00100000

def parse_elf(path):
    b=Path(path).read_bytes()
    if b[:4]!=b'\x7fELF' or b[4]!=1 or b[5]!=1:
        raise ValueError("Expected ELF32 little-endian input")
    shoff=struct.unpack_from('<I',b,32)[0]
    entsize,num,stridx=struct.unpack_from('<HHH',b,46)
    sh=[]
    for i in range(num):
        f=struct.unpack_from('<IIIIIIIIII',b,shoff+i*entsize)
        sh.append(dict(nameoff=f[0],typ=f[1],addr=f[3],off=f[4],size=f[5]))
    st=sh[stridx]; names=b[st['off']:st['off']+st['size']]
    for s in sh:
        e=names.find(b'\0',s['nameoff'])
        s['name']=names[s['nameoff']:e].decode('ascii','replace')
    return b,sh

def image(b,sections,base,size,fill,select):
    x=bytearray(size)
    word=struct.pack('<I',fill)
    for p in range(0,size,4): x[p:p+4]=word
    for s in sections:
        n=s['name']
        if not select(n) or s['typ']==SHT_NOBITS or not s['size']: continue
        start=s['addr']-base; end=start+s['size']
        if start<0 or end>size:
            raise ValueError(f"{n} at {s['addr']:#x} outside target memory")
        x[start:end]=b[s['off']:s['off']+s['size']]
        print(f"{n:16s} {s['addr']:#010x} {s['size']} bytes")
    return x

def words(x):
    return [struct.unpack_from('<I',x,i)[0] for i in range(0,len(x),4)]
def emit_mem(p,ws):
    p.write_text(''.join(f'{w:08x}\n' for w in ws),encoding='ascii')
def emit_coe(p,ws):
    with p.open('w',encoding='ascii',newline='\n') as f:
        f.write('memory_initialization_radix=16;\nmemory_initialization_vector=\n')
        for i,w in enumerate(ws):
            f.write(f'{w:08x}{";" if i==len(ws)-1 else ","}\n')

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('elf'); ap.add_argument('--out-dir',default='build')
    ap.add_argument('--imem-bytes',type=lambda s:int(s,0),default=65536)
    ap.add_argument('--dmem-bytes',type=lambda s:int(s,0),default=131072)
    a=ap.parse_args(); out=Path(a.out_dir); out.mkdir(parents=True,exist_ok=True)
    b,ss=parse_elf(a.elf)
    print('Instruction sections:')
    im=image(b,ss,IMEM_BASE,a.imem_bytes,0x00000013,
             lambda n:n=='.text' or n.startswith('.text.'))
    print('Data sections:')
    dm=image(b,ss,DMEM_BASE,a.dmem_bytes,0,
             lambda n:n=='.rodata' or n.startswith(('.rodata.','.srodata','.data','.sdata')))
    iw,dw=words(im),words(dm)
    emit_mem(out/'instruction.mem',iw); emit_mem(out/'data.mem',dw)
    emit_coe(out/'instruction.coe',iw); emit_coe(out/'data.coe',dw)
    print(f'Instruction: {len(iw)} words; Data: {len(dw)} words')
if __name__=='__main__': main()
