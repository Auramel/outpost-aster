import os,sys,math,random,bpy
from math import *
from mathutils import Vector,Matrix
from contextlib import contextmanager
from collections import Counter
R=random.Random(8781)
def lin(hexv):
 return tuple(((int(hexv[i:i+2],16)/255+.055)/1.055)**2.4 for i in [0,2,4])+(1,)
materials={}
def mat(k,col,metal=.08,rough=.58,emit=0):
 m=bpy.data.materials.new(k);m.use_nodes=True;m.diffuse_color=lin(col);materials[k]=m
 p=m.node_tree.nodes.get('Principled BSDF');p.inputs['Base Color'].default_value=lin(col);p.inputs['Roughness'].default_value=rough;p.inputs['Metallic'].default_value=metal
 if emit:p.inputs['Emission Color'].default_value=lin(col);p.inputs['Emission Strength'].default_value=emit
 return m
def init():
 bpy.ops.wm.read_factory_settings(use_empty=True)
 for k,col in dict(crete='8D877B',stone='AAA08D',light='BFB9A6',shale='716D63',soot='545652',sand='CBA171',road='63594F',dirt='995E42',sandcap='C99063',grit='AC835F',cliff='824F3B',copper='A96845',dust='DEB681',umber='764938').items():mat(k,col,0,.79)
 for k,col in dict(iron='434B51',armor='686F71',shell='898E8B',ceramic='DAD7C9',steel='A4A7A2',rim='30373D',ink='1C252D',black='11181E',safety='EAA54A',rust='AE4826',vermilion='D55127',blue='386470',olive='767765',coal='333731').items():mat(k,col,.42,.42)
 mat('glass','284451',.59,.18);mat('blueglass','476879',.48,.21);mat('lit','FFC07A',.02,.37,4.8);mat('honey','F09E46',0,.35,1.7);mat('amber','FF8527',.1,.38,4);mat('white','EAF5FF',.1,.32,4);mat('screen','63C1D8',.22,.31,1.6);mat('red','FF3012',.1,.42,4.5)
def patina():
 for key,ma in materials.items():
  if not key.startswith('dune_') and key!='resin' and key not in ('crete','stone','light','shale','soot','armor','iron','shell','sandcap','grit','road','cliff','dirt','sand','rust'):continue
  nt=ma.node_tree;n=nt.nodes;link=nt.links.new
  p=n.get('Principled BSDF');c=n.new('ShaderNodeTexCoord');c.location=(-1210,60)
  mp=n.new('ShaderNodeVectorMath');mp.operation='MULTIPLY';mp.inputs[1].default_value=(1,1,.28 if key not in ('sandcap','grit','sand') else .8);mp.location=(-1010,300);link(c.outputs['Object'],mp.inputs[0])
  ns=n.new('ShaderNodeTexNoise');ns.location=(-810,300);ns.inputs['Scale'].default_value=.65;ns.inputs['Detail'].default_value=7;ns.inputs['Roughness'].default_value=.73;link(mp.outputs[0],ns.inputs[0])
  ramp=n.new('ShaderNodeValToRGB');ramp.location=(-520,300);link(ns.outputs[0],ramp.inputs[0]); ramp.color_ramp.elements[0].position=.26;ramp.color_ramp.elements[1].position=.69
  for i,q in enumerate([.70 if key in ['sandcap','sand'] else .41,1.26]):ramp.color_ramp.elements[i].color=tuple(min(1,v*q) for v in ma.diffuse_color[:3])+(1,)
  link(ramp.outputs[0],p.inputs['Base Color'])
  fine=n.new('ShaderNodeTexNoise');fine.location=(-780,-80);fine.inputs['Scale'].default_value=17;fine.inputs['Detail'].default_value=5;fine.inputs['Roughness'].default_value=.75;link(c.outputs['Object'],fine.inputs[0])
  bump=n.new('ShaderNodeBump');bump.location=(-280,-110);bump.inputs['Strength'].default_value=.34;bump.inputs['Distance'].default_value=.046;link(fine.outputs[0],bump.inputs['Height']);link(bump.outputs[0],p.inputs['Normal'])
G=Matrix.Identity(4)
@contextmanager
def local(x=0,y=0,z=0,a=0,rx=0,ry=0,s=1):
 global G
 old=G;G=old@Matrix.Translation((x,y,z))@Matrix.Rotation(a,4,'Z')@Matrix.Rotation(rx,4,'X')@Matrix.Rotation(ry,4,'Y')@Matrix.Scale(s,4)
 try:yield
 finally:G=old
def coll(c):
 C=bpy.data.collections.get(c)
 if not C:C=bpy.data.collections.new(c);bpy.context.scene.collection.children.link(C)
 return C
class Batch:
 def __init__(self,name,group,bev):self.name=name;self.group=group;self.bev=bev;self.v=[];self.f=[];self.m=[];self.slots={}
 def push(self,vs,fs,m):
  off=len(self.v);self.v.extend([tuple(G@Vector(p)) for p in vs]);self.f.extend(tuple(i+off for i in face) for face in fs);self.m.extend([self.slots.setdefault(m,len(self.slots))]*len(fs))
 def commit(self):
  if not self.v:return
  me=bpy.data.meshes.new(self.name);me.from_pydata(self.v,[],self.f)
  for m in self.slots:me.materials.append(materials[m])
  me.polygons.foreach_set('material_index',self.m);me.update()
  ob=bpy.data.objects.new(self.name,me);coll(self.group).objects.link(ob)
  if self.bev and len(self.v)<18500:
   b=ob.modifiers.new('Cast edges','BEVEL');b.width=self.bev;b.segments=2;b.limit_method='ANGLE';b.angle_limit=.58;b.use_clamp_overlap=False;b.harden_normals=True
   w=ob.modifiers.new('Area normals','WEIGHTED_NORMAL');w.keep_sharp=True
  return ob
B=None
@contextmanager
def part(name,group='03 | Support',bev=0):
 global B
 old=B;B=Batch(name,group,bev);yield B;B.commit();B=old
def geo(v,f,m):B.push(v,f,m)
def skin(a,b,m,cap=True):
 n=len(a);f=[(i,(i+1)%n,n+(i+1)%n,n+i) for i in range(n)]
 if cap:f.extend([tuple(reversed(range(n))),tuple(range(n,2*n))])
 geo(a+b,f,m)
def poly(p,z,t,m):skin([(x,y,z) for x,y in p],[(x,y,t) for x,y in p],m)
def rect(x,y,w,d,c=0):
 u=w/2;v=d/2;c=min(u*.97,v*.97,c)
 if c>0:return [(x+a,y+b) for a,b in [(-u+c,-v),(u-c,-v),(u,-v+c),(u,v-c),(u-c,v),(-u+c,v),(-u,v-c),(-u,-v+c)]]
 return [(x-u,y-v),(x+u,y-v),(x+u,y+v),(x-u,y+v)]
def box(x,y,z,w,d,h,m,c=0):poly(rect(x,y,w,d,c),z-h*.5,z+h*.5,m)
def loft(a,z,b,t,m):skin([(x,y,z) for x,y in a],[(x,y,t) for x,y in b],m)
def shape(x,y,z,w,d,h,m,c=0,dx=0,dy=0,sx=0,sy=0):
 loft(rect(x,y,w,d,c),z,rect(x+dx,y+dy,w+sx,d+sy,c),z+h,m)
def section(p,y1,y2,m):
 skin([(x,y1,z) for x,z in reversed(p)],[(x,y2,z) for x,z in reversed(p)],m)
def circ(x,y,r,n=24,a=0,ry=None):return [(x+r*cos(a+2*pi*i/n),y+(r if ry==None else ry)*sin(a+2*pi*i/n)) for i in range(n)]
def cyl(x,y,z,r,h,m,n=24,r2=None,a=0):loft(circ(x,y,r,n,a),z-h/2,circ(x,y,r if r2 is None else r2,n,a),z+h/2,m)
def ring(x,y,z,r,w,h,m,n=48,a=0,b=2*pi):
 arr=[]
 for i in range(n+1):
  t=a+(b-a)*i/n
  arr.extend([(x+cos(t)*u,y+sin(t)*u,z+dz) for u,dz in [(r-w,-h/2),(r,-h/2),(r,h/2),(r-w,h/2)]])
 faces=[(i*4+j,i*4+j+4,i*4+(j+1)%4+4,i*4+(j+1)%4) for i in range(n) for j in range(4)]
 geo(arr,faces,m)
def tube(p,q,r,m,n=8):
 a=Vector(p);b=Vector(q);v=b-a
 if v.length<.00001:return
 v.normalize();u=v.orthogonal().normalized()*r;w=v.cross(u);pts=[u*cos(2*pi*i/n)+w*sin(2*pi*i/n) for i in range(n)]
 skin([tuple(a+t) for t in pts],[tuple(b+t) for t in pts],m)
def beam(p,q,w,d,m):
 a=Vector(p);b=Vector(q);v=b-a;mid=(a+b)*.5
 with local(*mid,a=atan2(v.y,v.x),ry=atan2(hypot(v.x,v.y),v.z)):box(0,0,0,d,w,v.length,m)
def stretch(p,q,z,th,h,m):
 x,y=p;u,v=q
 with local((x+u)/2,(y+v)/2,z,atan2(v-y,u-x)):box(0,0,0,hypot(x-u,y-v),th,h,m)
def rail(p,q,h=1.08,color='steel',stripe=False):
 v=Vector(q)-Vector(p);a=Vector(p);b=Vector(q);t=Vector((0,0,1))
 if v.length<.1:return
 N=ceil(v.length/2.5)
 for i in range(N+1):
  v0=a+(v*i/N);tube(v0,v0+t*h,.048,'rim',6)
 for z in [h,h*.5]:tube(a+t*z,b+t*z,.047 if z==h else .031,'safety' if stripe and z==h else color,6)
 beam(a+t*.095,b+t*.095,.10,.18,'iron')
def barrier(p,q,z,h=.68):
 stretch(p,q,z+h*.5,.34,h,'shale');stretch(p,q,z+h,.39,.11,'shell')
def stair(p,q,w,z1,z2,both=True):
 u,v=p;x,y=q;L=hypot(x-u,y-v);n=ceil(abs(z2-z1)/.182);step=L/n;rise=(z2-z1)/n
 with local(u,v,z1,atan2(y-v,x-u)):
  for k in range(n):
   box(step*(k+.5),0,rise*(k+1)-.087,step+.009,w,.18,'armor')
   box(step*k+.039,0,rise*(k+1)+.003,.075,w,.011,'safety' if k%6==0 or k==n-1 else 'shell')
  for sign in [-1,1]:
   d=sign*w/2;beam((0,d,-.12),(L,d,z2-z1-.12),.15,.42,'rim')
   if sign==1 or both:rail((0,d,.12),(L,d,z2-z1+.12),stripe=True)
@contextmanager
def rake(z,pitch):
 # Pull the bottom edge towards the valley while retaining the crest.
 global G
 old=G
 G=old@Matrix(((1,0,0,0),(0,1,pitch,-pitch*z),(0,0,1,0),(0,0,0,1)))
 try:yield
 finally:G=old
def bar(x,y,z,w,m='lit'):
 box(x,y,z,w+.19,.19,.28,'ink');box(x,y-.106,z,w,.06,.12,m)
def ribs(x,y,z,w,h,n):
 box(x,y,z,w,.19,h,'black')
 for i in range(n):box(x,y-.11,z-h*.5+h*(i+.48)/n,w*.97,.20,h*.39/n,'iron')
def slit(x,y,z,w,h=.65,n=10):
 box(x,y,z,w+.26,.33,h+.34,'rim');box(x,y-.19,z,w,.09,h+.14,'black')
 for i in range(n):
  X=x-w/2+w*(i+.5)/n;box(X,y-.25,z,w/n-.13,.06,h,R.choice(['honey','lit','honey','glass','glass','blueglass']))
  box(X,y-.29,z-h*.25,w/n-.03,.025,.048,'rim')
 box(x,y-.19,z+h/2+.18,w+.38,.64,.13,'armor')
def door(x,y,z,w=1.6,h=2.65):
 box(x,y,z+h*.5,w+.44,.32,h+.18,'iron');box(x,y-.17,z+h*.5,w+.11,.12,h,'ink');box(x,y-.24,z+h*.49,w-.13,.05,h-.18,'armor')
 box(x,y-.29,z+h*.67,w*.64,.09,.38,'glass');box(x+w*.32,y-.3,z+h*.38,.10,.09,.42,'steel');bar(x,y-.21,z+h+.21,w*.69,'lit')
def mast(x,y,z,h=12,r=1.15):
 with local(x,y,z):
  cyl(0,0,.53,r*1.3,1.06,'rim',8,r);cyl(0,0,h*.46,.145,h*.9,'steel',8,.085)
  for k in range(3):
   with local(a=k*tau/3):
    tube((r,0,0),(.28,0,h*.8),.085,'iron')
    for j in range(6):
     t=j/6;u=t+1/6;l=r*(1-t)+.28*t;L=r*(1-u)+.28*u
     tube((l,0,h*.8*t),(-L*.5,L*.866,h*.8*u),.042,'armor')
     tube((l,0,h*.8*t),(-l*.5,l*.866,h*.8*t),.054,'shell')
    box(.5,0,h*.73,.24,.31,1.74,'ceramic',.04)
  cyl(0,0,h*.82,.48,.39,'rim',12);cyl(0,0,h*.94,.059,h*.23,'steel',8);cyl(0,0,h*1.055,.111,.145,'red',8)
def dish(x,y,z,r,a):
 with local(x,y,z,a):
  cyl(0,0,.5,.5,1,'iron',12,.32)
  tube((0,0,.7),(0,-.45,r+1),.18,'shell',12)
  with local(0,-.45,r+1,rx=1):
   cyl(0,0,.105,r*.34,.39,'armor',24,r);cyl(0,0,.307,r,.035,'light',24)
   for k in range(3):
    t=k*tau/3;tube((r*.88*cos(t),r*.88*sin(t),.33),(0,0,.4+r*.63),.025,'rim',6)
   cyl(0,0,.4+r*.63,.12,.23,'iron',10)
def roofplant(x,y,z,w=3,d=4,h=1.7):
 box(x,y,z+h/2,w,d,h,'armor',.21);box(x,y,z+h-.09,w+.14,d+.14,.22,'shell',.25)
 ribs(x,y-d/2,z+h*.56,w*.84,h*.6,5);cyl(x,y,z+h+.025,min(w,d)*.38,.12,'ink')
 for i in range(-4,5):box(x+i*.20,y,z+h+.09,.035,1.36,.04,'iron')
