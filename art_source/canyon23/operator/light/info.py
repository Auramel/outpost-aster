from pathlib import Path
import struct,json,os
root=Path(os.environ.get('PROJECT',Path.home()/'Projects/outpost-aster'))
src=Path(os.environ.get('ASTER_BASE',root/'assets/art/models/canyon23/operator/operator.glb'))
f=src.read_bytes()
l,=struct.unpack_from('<I',f,12)
g=json.loads(f[20:20+l])
data=memoryview(f)[28+l:]
def arr(a):
 d=g['accessors'][a]
 b=g['bufferViews'][d['bufferView']]
 fmt='<'+{'SCALAR':'1','VEC3':'3','VEC2':'2','VEC4':'4','MAT4':'16'}[d['type']]+{5126:'f',5123:'H',5121:'B',5125:'I'}[d['componentType']]
 return list(struct.iter_unpack(fmt,data[b['byteOffset']:b['byteOffset']+b['byteLength']]))
if __name__=='__main__':
 print(list(g),len(g['meshes']),len(g['skins']))
 print([(i,d['name']) for i,d in enumerate(g['materials'])])
 for i,n in enumerate(g['nodes']):
  if 'mesh' in n:
   m=g['meshes'][n['mesh']]
   pp=m['primitives']
   aa=[g['accessors'][p['attributes']['POSITION']] for p in pp]
   print(i,n['name'],n.get('skin'),sum(a['count'] for a in aa),[round(min(a['min'][k] for a in aa),3) for k in range(3)],[round(max(a['max'][k] for a in aa),3) for k in range(3)],[p['material'] for p in pp])
 print(g['nodes'][-1],g['scenes'])
 print([(j,g['nodes'][i]['name']) for j,i in enumerate(g['skins'][0]['joints'])])
