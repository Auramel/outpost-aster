"""Dip slopes of the high basin. Gravel hugs the exposed edge of each ledge."""
import numpy as np
from random import Random
from math import hypot,cos,sin,tau
from mathutils.kdtree import KDTree
from geology import n,ramp
import marches
from paving import Mesh,cleavage
def layer(x,y):
 p=-y
 u=x+.46*y
 v=y-.52*x+11*n(x*.013,y*.016)+2.8*n(.051*x,.047*y)
 bars=n(.012*u,.051*v)*.74+.31*n(.03*u,.082*v)+.19*n(.09*u,.17*v)
 fault=ramp(abs(x)+18*n(.02*u,.017*v),75,222)
 crest=1-ramp(abs(p-(917+57*np.sin(x*.012))),21,110)
 lake=1-ramp(np.hypot((x-69)/129,(p-754)/75)+.17*n(x*.008,y*.0067),.64,1.2)
 rate=(bars+.27*n(x*.021,y*.014)+.29*np.cos(v*.053)-.2+.49*fault+.38*crest)
 level=ramp(rate,-.045,.64)*ramp(p,595,690)*(1-.96*lake)*(1-ramp(p,1110,1255))
 return level,bars
def tint(x,y,col):
 amount,bars=layer(x,y)
 v=.49+.32*n(x*.039,y*.033)+.14*bars
 slab=np.array([.38,.29,.238])+v[...,None]*np.array([.30,.158,.084])
 amount*=.73
 return col*(1-amount[...,None])+slab*amount[...,None]
def build(paths):
 seed=Random(83006);u=seed.uniform
 kdpts=[(x,y,0) for path in paths for x,y,z in path if y< -582]
 kd=KDTree(len(kdpts))
 for i,q in enumerate(kdpts):kd.insert(q,i)
 kd.balance()
 g=marches.height
 me=Mesh();chips=Mesh()
 seeds={}
 for i in range(-39,40):
  for j in range(-84,85):seeds[i,j]=(i+u(-.46,.46),j+u(-.46,.46))
 cells=[]
 for (i,j),(s,t) in seeds.items():
  x=13.8*s-2.54*t;y=-902+6.65*s+4.9*t
  if abs(x)>224 or not -1235<y<-602:continue
  cells.append((i,j,s,t,x,y))
 rate,bars=layer(*np.array(cells).T[4:])
 for (i,j,s,t,x,y),level in zip(cells,rate):
  if level<u(.19,.62):continue
  poly=[(-1.3,-1.3),(1.3,-1.3),(1.3,1.3),(-1.3,1.3)]
  for a in range(i-2,i+3):
   for b in range(j-2,j+3):
    if (i,j)!=(a,b):
     l,m=seeds[a,b];poly=cleavage(l-s,m-t,poly)
  if len(poly)<3:continue
  f=u(.83,.995)
  vs=[((13.8*a-2.54*b)*f,(6.65*a+4.9*b)*f) for a,b in poly]
  z=g(x,y)
  dx=(g(x+5,y)-g(x-5,y))*.091;dy=(g(x,y+5)-g(x,y-5))*.081
  free=kd.find((x,y,0))[2]
  radius=max(hypot(a,b) for a,b in vs)
  if free>radius+3.45:
   h=u(.18,1.43)*level;tilt=u(.044,.153)
   gray=u(.39,.61)
   color=np.array((gray,gray*u(.65,.79),gray*u(.49,.65)))
   rings=[];colors=[]
   for rim,dz,factor in [(1.07,-5,.56),(1,-.28,.68),(.98,-.145,1.11),(.93,0,1.02)]:
    rings.append([(x+a*rim,y+b*rim,z+h+dx*a+dy*b+tilt*(b-a*.47)+dz) for a,b in vs])
    colors.append((color*factor).tolist())
   me.add(rings,colors)
  # Thin spall fans continue where the stone disappears beneath the drift.
  for k in range(seed.randint(1,6)):
   a,b=seed.choice(vs);X=x+a+u(-3.4,3.4);Y=y+b+u(-2.,2.)
   if kd.find((X,Y,0))[2]<3.4:continue
   Z=g(X,Y)
   rr=u(.19,1.18);gray=u(.28,.61);c=np.array([gray,gray*.76,gray*.61])
   row=[]
   for q in range(5):
    ang=(q+u(-.17,.17))*tau/5;l=rr*cos(ang);d=rr*sin(ang)*.56
    row.append((l-.51*d,d+.51*l))
   chips.add([[(X+a*f,Y+b*f,Z+rr*h) for a,b in row] for f,h in [(1,-.74),(.79,u(.16,.42))]],[(c*.65).tolist(),c.tolist()])
 me.emit("Rock • Highland bedding");chips.emit("Sand • Flakes of shale")
