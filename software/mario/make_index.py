from pathlib import Path
import struct,hashlib,json
p=Path('build/mario.bin')
data=p.read_bytes()
p.write_bytes(data+bytes(-len(data)%2048))
fields=(0x4d415201,len(p.read_bytes()),0x86000000,0x86800000)
Path('build/index.bin').write_bytes(struct.pack('<4I',*fields))
Path('build/manifest.json').write_text(json.dumps(dict(
    abi=fields[0],base=hex(fields[2]),limit=hex(fields[3]),
    image_bytes=fields[1],sha256=hashlib.sha256(p.read_bytes()).hexdigest(),
    board_tested=False),indent=2)+'\n')
