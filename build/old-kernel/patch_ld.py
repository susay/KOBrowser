#!/usr/bin/env python3
"""Lower the minimum kernel of KOBrowser 0.1.0's bundled ld.so from 3.2 to 3.0."""
import hashlib,sys
SRC='b946cdb70e5db17807aab708b07b820617a420af0737f12328d079c5ab6fa466'
src,dst=sys.argv[1:3]
d=bytearray(open(src,'rb').read())
if hashlib.sha256(d).hexdigest()!=SRC: sys.exit('unexpected input file, not patching')
for off,old,new,why in (
  (0x26f6,'5860','00bf','do not record the kernel version (skips the per-library 3.2.0 ABI note check)'),
  (0x26f8,'40f2ff13','4ff6ff73','movw r3,#0xffff'),
  (0x26fc,'c0f20303','c0f20203','movt r3,#2  -> accept any kernel >= 3.0.0')):
    o=bytes.fromhex(old); assert d[off:off+len(o)]==o,(hex(off),d[off:off+4].hex())
    d[off:off+len(o)]=bytes.fromhex(new); print(hex(off),why)
open(dst,'wb').write(d); print(hashlib.sha256(d).hexdigest())
