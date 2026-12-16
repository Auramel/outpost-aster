"""The Ammonite. A nest-field growing from the eroded cap of the southern plateau."""
from kit import *
from hollows import _knit as knit,_stem as stem
import colony,marches
rng=random.Random(274)
U=rng.uniform
ink='dune_slit'; bone='dune_chitin';ridge='dune_edge'; bronze='dune_scute';coal='dune_husk';fire='dune_pulse';gold='dune_amber'

def smooth(name):
 ob=bpy.data.objects[name]
 ob.data.shade_smooth();ob.data.set_sharp_from_angle(angle=.69)
def mound(rows,material,n=28,noise=.06,seed=1):
 rings=[]
 for x,y,z,r,d in rows:
  line=[]
  for i in range(n):
   a=tau*i/n
   f=1+noise*(.56*cos(a*5+seed+.009*z)+.84*sin(a*3+seed-.011*z)+.52*cos(8*a+seed*3+.07*z)+.36*cos(13*a-seed*.18*z))
   line.append((x+r*f*cos(a),y+d*f*sin(a),z+noise*d*(.42*sin(a*5+seed)+.26*sin(a*3))))
  rings.append(line)
 knit(rings,material,True,endcaps=True)
def sac(x,y,z,r,d,h,m,n=10):
 mound([(x,y,z+h*b,r*a,d*a) for b,a in [(-1,.11),(-.74,.65),(-.27,.97),(.14,1),(.62,.72),(.94,.29),(1,.06)]],m,n,.028,x)
def spire(ps,rs,skin=bone,fl=1.22,n=10,trim=ridge,glint=False):
 stem(ps,rs,skin,n,fl)
 for t in ([-.51,.51] if glint else [.35]):
  path=[(x+t*r,y+.90*fl*r,z) for (x,y,z),r in zip(ps,rs)]
  stem(path,[r*.148 for r in rs],trim if not glint or t<0 else fire,6,.79)
def siphon(x,y,h,w,lean,a,mini=False):
 with local(x,y,0,a):
  slope=U(-.22,.13);k=U(.85,1.15)
  def profile(z,r):
   return [(lean*z*z+w*r*cos(t)*(1+.095*sin(t*3+k)+.064*cos(t*5+k)),w*r*sin(t)*.84,h*z+slope*w*r*cos(t)+.112*w*r*cos(t*3+k)) for t in [tau*i/14 for i in range(14)]]
  for p,m in [
   ([(-.3,1.39),(.15,1.32),(.46,.79),(.7,.62),(.87,.75),(.98,.95)],coal),
   ([(.91,.92),(.96,1.03),(1,.98),(1,.81)],bone),
   ([(1,.81),(.96,.77),(.82,.55)],ink),
   ([(.82,.55),(.78,.56),(.74,.055)],fire)]:
   knit([profile(z,r) for z,r in p],m,True,endcaps=(m==fire))
  for j in range(7):
   t=j*tau/7
   pts=[(x0,y0,z0) for z,r in [(.15,1.38),(.4,.99),(.7,.63),(.89,.84),(1,.92),(U(1.02,1.14),U(.91,1.24))] for x0,y0,z0 in [profile(z,r)[j*2]]]
   stem(pts,[w*b for b in [.29,.21,.128,.139,.118,.007]],bone if j%2 else ridge,6)
   if not mini and j%2:
    q=profile(.84,.72)[j*2+1]
    sac(*q,w*.15,w*.13,w*.29,fire,7)
def crown():
 # The core is embedded below the split dorsal plates. Vary the width of the ribs
 # down the entire arc, leaving the central amber membrane visible through them.
 mound([(0,0,-17,95,52),(0,-3,8,86,44),(-2,-6,26,63,38),(0,-9,50,45,33),(3,-14,75,35,28),(7,-17,96,23,21),(11,-21,115,8,12),(12,-23,120,2,2)],ink,54,.068)
 for i in range(4):
  s=1 if i%2 else -1
  with local(0,-14-i*4,0,s*.23):
   spire([(s*49,4,10),(s*30,-1,56),(s*19,-4,83),(s*18,0,110),(s*26,-6,130-i*4),(s*(33+i*4),-12,144-i*7)],[19,20,19,12,6,.29],coal,1.18,13,bone)
 for s in (-1,1):
  for j in range(3):
   with local(0,-9-j*14,0,s*.075*j,s=.998-.103*j):
    spire([(s*51,4,-3),(s*47,8,26),(s*50,7,53),(s*63,3,68),(s*69,-1,91),(s*64,-6,108),(s*(56-4*j),-12,119+3*s+j*7)],[18,16,12,10,7,3.8,.21],coal if j==0 else bone,1.4,13,ridge,j==0)
    for k in range(3):
     a=k*10
     spire([(s*39,11,15+a),(s*43,15,37+a),(s*54,13,44+a),(s*(66+k*3),9,51+a),(s*(75+k*2),3,64+a)],[9,8,7,4,.09],bone,1.35,9,ridge)
 sac(0,18,59,28,20,45,'resin',32)
 for j in range(9):
  t=j*2.7
  a=cos(t)*.64;v=sin(t)*.72;f=sqrt(1-a*a-v*v)
  sac(24*a,18+18*f,59+40*v,U(5,9),U(3,5),U(8,13),fire if j%3 else gold,12)
 for s in [-1,1]:
  spire([(s*47,13,8),(s*38,23,28),(s*33,23,52),(s*35,16,76),(s*29,12,97),(s*17,4,108),(s*11,0,122),(s*12,-8,136+s*6)],[15,11,9,10,9,7,4.2,.17],bone,1.17,14,ridge,True)
  for j in range(9):
   z=20+j*8.95+s*.87
   f=sqrt(max(.041,1-((z-59)/50)**2))
   a=U(1,8.5)*f
   ps=[(s*(36*f+13),2,z-9),(s*(33*f+5),14,z-1),(s*(25*f+3),24,z+4),(s*17*f,20+15*f,z+4.5),(s*(a+4),20+19*f,z+.88),(s*a,21+17*f,z-3.54)]
   spire(ps,[6.7,6,4.21,3.39,1.84,.113],coal if j%3 else bone,1.19,9,ridge,j%3==1)
  for j in range(8):
   z=16+j*9.56
   x=44+.24*z
   spire([(s*33,1,z-8),(s*x,4,z-5),(s*(x+6),1,z+4),(s*(x+U(11,17)),-6,z+12)],[7,4.6,2.8,.08],bone,1.27,8,ridge)
  spire([(s*32,25,-5),(s*20,33,17),(s*8,36,26),(s*4,38,38)],[12,9.5,4,.15],coal,1.31,9,ridge)
 for i in range(22):
  with local(0,0,0,tau*(i+.32)/22):
   x=U(64,92)
   spire([(16,0,63),(33,-6,36),(49,-4,23),(x*.8,1,13),(x,5.5,6),(x*1.26,1,-11)],[10,12,10,6,3,.6],bone if i%2 else coal,1.15,9,ridge,i%4==0)
 for s in [-1,1]:
  for j in range(6):
   siphon(s*(65+13*j),-16+U(-16,10),U(39,81)-j*2.4,U(8,15.2),U(7,23),0 if s==1 else pi)
  for j in range(11):
   x=s*U(42,128);y=U(3,32)
   siphon(x,y,U(19,40),U(4.5,9),s*U(-10,5),U(-.56,.56),True)
   for k in range(4):
    a=U(-7,7);z=U(6,15)
    sac(x+a,y+5,z,4.5,4.1,U(7,14),bone,9)
    sac(x+a,y+8,z+2,1.94,1.54,3.1,fire if k==1 else ridge,7)
def build():
 mat('resin','C1310F',.11,.26,1.26)
 x,y=0,-1330
 z=marches.height(x,y)-6
 with local(x,y,z,.055),part('Hive_crown','20 | Mother hive'):
  crown()
  # A reticulated living membrane behind the large plates.
  for i in range(-4,5):
   path=[];rr=[]
   for j in range(13):
    d=j/6-1
    x=i*(2.85-1.6*d*d)+2.1*sin(6*d+i*.65)
    a=sqrt(max(.05,1-(x/28)**2-(d*.921)**2))
    path.append((x,19+20*a+U(-.24,.32),59+41*d))
    rr.append(U(.25,.52))
   stem(path,rr,'dune_burnt' if i%2 else 'dune_chitin',6)
   for j in range(1,11,2):
    if i==4:continue
    x,y,v=path[j];sac(x+1.4,y-.35,v+2,U(.74,1.82),U(.84,1.54),U(1.33,3.8),gold if i%3==0 else fire,7)
  for side in (-1,1):
   for j in range(23):
    with local(0,0,0,pi*.5+side*(.04+j*.056)):
     r=U(72,104)
     lim=U(28,48)
     path=[(26,0,lim),(40,0,lim*.79),(55,1,lim*.59),(r*.8,-1,lim*.38),(r,2,lim*.16),(r*1.14,2,-10)]
     stem(path,[1.45,2,1.93,2.1,1.09,.21],ridge if j%3 else coal,7)
     for x,y,z in path[1:-1]:
      if j%3==0: sac(x+1.2,y,z,1.21,.93,2.28,fire,7)
     if j%4==0:
      x,y,v=path[3]
      spire([(x-6,1,v-8),(x,0,v),(x+3,0,v+9),(x+1,1,v+18)],[5.3,4,2,.07],bone,1.13,8,ridge)
   for j in range(26):
    x=side*U(11,38);y=U(18,30);v=U(6,23)
    sac(x,y+21,v,3,3,5.5,coal,8)
    sac(x,y+23.55,v+1,1.19,.97,2.14,fire if j%3==1 else ridge,8)
 smooth('Hive_crown')
 import mantle
 mantle.build()
 for i,(x,y,z) in enumerate(colony.cradles):
  import brood
  brood.aperture(i,x,y,z)
 return list(colony.nests)
