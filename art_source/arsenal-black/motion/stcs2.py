import struct,math
from pathlib import Path
from math import *
def chunks(b):
 i=0
 while i <len(b):
  c,l=struct.unpack_from('<II',b,i); i+=8
  yield c,b[i:i+l]; i+=l
a=dict(chunks(open('wpn_hand/wpn_hand_01.ogf','rb').read()))[13][4:]
parents=[]; names=[]
for i in range(42):
 n,p,a=a.split(b'\0',2); a=a[60:]; parents.append(names.index(p) if p else -1); names.append(n)
def norm(q):
 l=sqrt(sum(v*v for v in q))
 return tuple(v/l for v in q)
def qmul(a,b):
 x,y,z,w=a
 X,Y,Z,W=b
 return x*W+w*X+y*Z-z*Y,y*W+w*Y+z*X-x*Z,z*W+w*Z+x*Y-y*X,w*W-x*X-y*Y-z*Z
def inverse(q):
 x,y,z,w=q
 return -x,-y,-z,w
def rotate(q,v):
 return qmul(qmul(q,(*v,0)),inverse(q))[:3]
def add(a,b):
 return tuple(x+y for x,y in zip(a,b))
def sub(a,b):
 return tuple(x-y for x,y in zip(a,b))
def view(v):
 return tuple(round(x*1000) for x in v)
def decode(b,t=0):
 i=0
 def get(f,num=False):
  nonlocal i
  d=struct.unpack_from('<'+f,b,i)
  i+=struct.calcsize('<'+f)
  return d[0] if num else d
 frames=get('I',True)
 poses=[]
 for j in range(len(names)):
  flags=get('B',True)
  assert flags<8,(j,i,flags)
  if flags&2: q=get('4h')
  else:
   i+=4
   q=struct.unpack_from('<4h',b,i+t*8)
   i+=8*frames
  q=inverse(norm(q))
  if flags&1:
   i+=4
   st='3h' if flags&4 else '3b'
   k=struct.calcsize('<'+st)
   tp=struct.unpack_from('<'+st,b,i+t*k)
   i+=frames*k
   scale=get('3f')
   mean=get('3f')
   p=tuple(x*y+z for x,y,z in zip(scale,tp,mean))
  else:
   p=get('3f')
  if j>0:
   pq,pp=poses[parents[j]]
   p=add(pp,rotate(pq,p))
   q=qmul(pq,q)
  poses.append((q,p))
 assert i==len(b),(i,len(b))
 return poses
def motions():
 for weapon,basename in [('ak74','ak_74_gwr_idle'),('pkm','wpn_hand_pkm_siber_idle'),('rpg7','rpg7_idle'),('svd','l96_new_idle'),('abakan','saiga12_idle')]:
  f=Path('wpn_'+weapon)/('wpn_hand_'+weapon+'_hud_animation.omf')
  c=dict(chunks(f.read_bytes()))
  for j,subb in chunks(c[14]):
   if j==0: continue
   n,b=subb.split(b'\0',1)
   if n.decode('cp1251') in (basename,basename+'_aim','pkm_idle_aim','l96_new_aim'):
    yield n.decode(),decode(b)
if __name__=='__main__':
 for n,p in motions():
  print(n, 'gun', view(p[21][1]),'axis',view(rotate(p[21][0],(0,0,1))))
  print('world', *(view(p[i][1]) for i in [3,5,24,26]))
  print('gun',*(view(rotate(inverse(p[21][0]),sub(p[i][1],p[21][1]))) for i in [3,5,24,26]))
