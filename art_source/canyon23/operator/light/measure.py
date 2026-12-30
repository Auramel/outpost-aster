from info import *
from pathlib import Path
import sys
for file in [src]+sys.argv[1:]:
 f=Path(file).read_bytes()
 l,=struct.unpack_from('<I',f,12)
 g=json.loads(f[20:20+l]);data=memoryview(f)[28+l:]
 def arr2(a):
    d=g['accessors'][a]
    v=g['bufferViews'][d['bufferView']];k=v.get('byteOffset',0)
    return list(struct.iter_unpack('<fff',data[k:k+v['byteLength']]))
 print(Path(file).name,len(g['materials']),len(g['images']),sum(g['accessors'][p['indices']]['count']//3 for m in g['meshes'] for p in m['primitives']))
 for m in [1,2,4]:
    pts=[p for pri in g['meshes'][m]['primitives'] for p in arr2(pri['attributes']['POSITION'])]
    def stats(sub):
        a,b,c=zip(*sub);return tuple(round(v*90,2) for v in [max(a)-min(a),-min(c),max(c),max(c)-min(c)])
    print(m,stats(pts))
    if m==1:
        for i,j in [(1.04,1.18),(1.18,1.29),(1.29,1.41),(1.41,1.51),(1.51,1.61)]:
            print(i,stats([p for p in pts if i<p[1]<j]))
