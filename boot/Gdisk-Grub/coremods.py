#!/usr/bin/env python3
"""List the modules embedded in a GRUB core (i386-pc core.img or x86_64 EFI)."""
import lzma,struct,sys,subprocess,tempfile,os
d=open(sys.argv[1],'rb').read()
if d[:2]!=b'MZ':
    r=d[512:]; us=struct.unpack('<I',r[12:16])[0]
    f=[{"id":lzma.FILTER_LZMA1,"lc":3,"lp":0,"pb":2,"dict_size":1<<16}]
    for st in range(0x300,0x1800):
        try: u=lzma.LZMADecompressor(lzma.FORMAT_RAW,filters=f).decompress(r[st:],us)
        except Exception: continue
        if len(u)==us and b'mimg' in u: d=u;break
p=-1
while True:
    p=d.find(b'mimg',p+1)
    if p<0: sys.exit('no modules')
    for fmt,o in(('<II',4),('<QQ',8)):
        off,size=struct.unpack(fmt,d[p+o:p+o+struct.calcsize(fmt)])
        if not(8<=off<64 and 1000<size<=len(d)-p): continue
        q=p+off;names=[]
        while q<p+size:
            t,s=struct.unpack('<II',d[q:q+8])
            if s<8: break
            if t==0:
                with tempfile.NamedTemporaryFile(delete=False) as t1: t1.write(d[q+8:q+s])
                subprocess.run(['objcopy','-O','binary','-j','.modname','--set-section-flags','.modname=alloc',t1.name,t1.name+'.n'],stderr=subprocess.DEVNULL)
                names.append(open(t1.name+'.n','rb').read().rstrip(b'\0').decode()); os.unlink(t1.name); os.unlink(t1.name+'.n')
            q+=s
        else:
            print('\n'.join(names)); sys.exit()
