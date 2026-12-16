"""Outer desert between the salt pan and the colony."""
from kit import *
import numpy as np
from geology import n,ramp,cloud,net,material,shape,tooth
T=3.10
def plain(X,Y):
 s,c=np.sin,np.cos;p=-Y
 f=n(X*.008,Y*.0067);w=n(X*.035,Y*.032);v=n(X*.098,Y*.119)
 d=ramp(p,592.1,698)
 mix=lambda a,b,t:a+(b-a)*t
 r=X+19*s(p*.013)+17*f
 dry=1-ramp(abs(r),8,42)
 salt=1-ramp(np.hypot((X-69)/129,(p-754)/75)+.17*f+.07*w,.57,1.14)
 rib=1-ramp(abs(p-(917+57*s(X*.012)+34*f)),8,169)
 wind=(.5-.5*c(.118*X+.078*Y+3.46*f+1.24*w))**3.8
 cuts=ramp(p,1035,1208)
 h=9+9*f+3*w+.72*v+4*wind+rib*(32+5.6*f+2.7*w)
 h=mix(h,3.8+.28*w+.29*v,salt)
 h-=dry*(4.7+1.48*f)
 h=mix(h,22.64+4.3*f+1.93*w+.56*v+1.2*wind,cuts)
 h+=ramp(p,1255,1319)*5
 h*=1-ramp(p,1445,1631)
 edge=1-ramp(abs(X),240+57*ramp(p,616,926),415)
 h=h*edge-5.8*(1-edge)
 m=lambda a,b,t:a+(b-a)*t[...,None]
 col=m(np.array([.84,.594,.402]),np.array([.504,.239,.149]),np.clip(.31+.31*f+.23*w+.09*v+.3*dry+rib*.24,0.,1.))
 col=m(col,np.array([.909,.78,.586]),salt*.92)
 root=0*X
 for j in range(-4,5):
  x=j*(31+(1200-p)*.062)+12*s(j*3.86+p*.026)+4.19*w+7.61*f
  root=np.maximum(root,1-ramp(abs(X-x),1.9,13))
 cover=ramp(p+47*f+22*w+64*root,963,1282)*(1-ramp(abs(X),166,269))
 col=m(col,np.array([.175,.095,.102]),cover*.91)
 h+=root*cover*(4.3+1.22*w)
 col*=(1+.122*v+.08*w-.071*wind-.26*root*cover)[...,None]
 # A single shallow apron under the vaulted galleries.
 face=1197+.00235*X*X
 seat=(1-ramp(abs(p-face),21,52))*(1-ramp(abs(X),178,209))
 h=mix(h,22+.08*v,seat)
 # Carbonised earth becomes a scab of shale at the edge of the colony.
 shelf=seat*(.72+.12*v+.11*w)
 chip=n(X*.232,Y*.223)
 col=m(col,np.array([.336,.198,.151]),shelf*.62)
 col*=(1+shelf*(.39*chip+.21*v+.09*c(.67*X+.18*Y)))[...,None]
 return h,col

def height(x,y):
 i=max(0,min((x+427.8)/T,275.99));j=max(0,min((-y-592.1)/T,335.99));a,b=int(i),int(j)
 i-=a;j-=b
 v00,v01,v11,v10=H[b,a],H[b,a+1],H[b+1,a+1],H[b+1,a]
 if abs(v00-v11)<abs(v01-v10):
  return float(v00+(v01-v00)*i+(v11-v01)*j if i>=j else v00+(v11-v10)*i+(v10-v00)*j)
 return float(v00+(v01-v00)*i+(v10-v00)*j if i+j<=1 else v11+(v01-v11)*(1-j)+(v10-v11)*(1-i))
def build():
 import basin
 global H
 X,Y=np.meshgrid(np.arange(277)*T-427.8,-592.1-np.arange(337)*T)
 import strata
 h,col=plain(X,Y)
 col=strata.tint(X,Y,col)
 z0,c0=basin.field(X[0],Y[0])
 join=ramp(-Y,592.1,676.)
 H=h*join+(1-join)*z0[None,:]
 col=((np.clip(col,.023,.978)+.055)/1.055)**2.4
 col=col*join[...,None]+(1-join[...,None])*c0[None,:,:]
 verts,faces=net(cloud(X,Y,H),flip=True)
 name='Sand • Salt pan and distant ridge'
 me=bpy.data.meshes.new(name);me.from_pydata(verts.tolist(),[],faces.tolist())
 ma=material('Dune face | basalt and salt',(.48,.25,.13))
 me.materials.append(ma);me.update();me.shade_smooth()
 attr=me.color_attributes.new(name='Col',type='BYTE_COLOR',domain='POINT');me.color_attributes.active_color=attr
 a=np.ones((len(verts),4),'float32');a[:,:3]=col.reshape(-1,3)
 attr.data.foreach_set('color',a.ravel())
 ob=bpy.data.objects.new(name,me);coll('00 | Valley').objects.link(ob)
 rng=random.Random(632);u=rng.uniform
 vs=[];fs=[];offset=0
 for side in (-1,1):
  for j in range(18):
   p=674+41*j+u(-17,17)
   x=side*u(95 if j%4 else 182,241)
   if p>1140:x=side*u(233,281)
   for k in range(rng.randint(2,5)):
    xx=x+u(-19,19);yy=-p+u(-17,17)
    z=height(xx,yy);w=u(7,22)
    xx=side*max(abs(xx),w*1.7+(150 if p<912 else 173))
    z=height(xx,yy)
    v,f=tooth(500,0,w,w*u(.62,1.49),w*u(.58,1.83),u(-3,3),u(-4,4),u(-.65,.65),rng.randint(5,9999),13,10,.88)
    v[:,2]+=z-5;v[:,2]+=np.minimum(0.,v[:,2]-z)*1.85;v[:,0]+=xx-500;v[:,1]+=yy
    vs.append(v);fs.append(f+offset);offset+=len(v)
 shape('Rock • Broken strata of the outer desert',np.concatenate(vs),np.concatenate(fs))
 # Rough vents where the subterranean galleries breach the far plateau.
 from hollows import _stem
 with part('Hive • mineral outcrops','20 | Mother hive'):
  for i in range(68):
   p=u(943,1220);x=rng.choice((-1,1))*u(188,220);z=height(x,-p)
   for j in range(rng.randint(2,5)):
    w=u(.62,3.0);h=w*u(2.6,6.1);dx=u(-3,3)
    with local(x+u(-6,6),-p+u(-5,5),z):
     _stem([(0,0,-6),(0,0,h*.23),(dx,.7,h*.69),(dx*1.32,-2,h)],[w*1.45,w,w*.59,.05],'dune_husk' if j%2 else 'dune_burnt',7,1.4)
