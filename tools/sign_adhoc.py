# omrirepo — part of omrirepo by Omri Guez.
# Copyright (c) 2026 Omri Guez. All rights reserved.
# Source-available: no redistribution or republishing without written
# permission; credit to Omri Guez must be retained. See LICENSE.

# Ad-hoc signature laid out like the ldid one of OnlineTranslator: SHA-1 and SHA-256 directories and requirements.
import struct,sys,hashlib
src,dst,ident=sys.argv[1:4]
d=bytearray(open(src,'rb').read());n=struct.unpack_from('<I',d,16)[0];o=32
for _ in range(n):
    c,s=struct.unpack_from('<II',d,o)
    if c==0x1d: cso=o
    if c==0x19 and d[o+8:o+18]==b'__LINKEDIT': le=o
    if c==0x19 and d[o+8:o+24].strip(b'\0')==b'__TEXT': tb,tl=struct.unpack_from('<QQ',d,o+40)
    o+=s
off=struct.unpack_from('<I',d,cso+8)[0]; P=4096; ib=ident.encode()+b'\0'; nc=(off+P-1)//P
req=struct.pack('>III',0xfade0c01,12,0)
KIND=((0,'sha1',20,1),(0x1000,'sha256',32,2))
size=lambda h:88+len(ib)+2*h+nc*h
total=(12+8*3+sum(size(k[2]) for k in KIND)+len(req)+15)//16*16
struct.pack_into('<I',d,cso+12,total)
fo=struct.unpack_from('<Q',d,le+40)[0]; fs=off+total-fo
struct.pack_into('<Q',d,le+48,fs); struct.pack_into('<Q',d,le+32,(fs+0x3fff)//0x4000*0x4000)
code=bytes(d[:off])
def cd(alg,h,t):
    H=lambda b:hashlib.new(alg,b).digest(); ho=88+len(ib)+2*h
    # execSegBase / execSegLimit = __TEXT: without them the kernel maps the code without execute permission
    r=struct.pack('>9I4B4I4Q',0xfade0c02,size(h),0x20400,0,ho,88,2,nc,off,h,t,0,12,0,0,0,0,0,tb,tl,0)
    return r+ib+H(req)+bytes(h)+b''.join(H(code[i:i+P]) for i in range(0,off,P))
blobs=[(0,cd(*KIND[0][1:])),(2,req),(0x1000,cd(*KIND[1][1:]))]
p=12+8*len(blobs); idx=b''; body=b''
for t,b in blobs: idx+=struct.pack('>II',t,p+len(body)); body+=b
sig=struct.pack('>III',0xfade0cc0,p+len(body),len(blobs))+idx+body
assert len(sig)<=total
open(dst,'wb').write(code+sig.ljust(total,b'\0'))
