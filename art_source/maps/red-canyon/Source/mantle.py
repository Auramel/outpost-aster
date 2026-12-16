"""One continuous scapular shell joins the vaults to the brood and the dorsal crown."""
from kit import *
from hollows import _knit as knit,_stem as stem
from colony import caves,cradles,yaw,front
import hive as H
rng=random.Random(99503)
U=rng.uniform
ink,coal,bone,ridge=H.ink,H.coal,H.bone,H.ridge
fire,gold=H.fire,H.gold

def shell():
 # A single closed sweep tucked into the rear of the 12 grottoes. The top
 # is sculpted in a single surface, including the space behind the nests.
 rings=[]
 for i in range(225):
  x=378*(i/224-.5);y=front(x)
  tip=max(0,min(1,(188.7-abs(x))/20))
  c=cos(.041*x);u=sin(.22*x+.4*sin(.068*x));k=1-abs(x)/189
  lobe=3.1*u+1.54*c+1.1*cos(x*.34)
  offset=1.2*sin(x*.32)+1.4*c
  arc=125-62*(1-k)**1.85+1.5*lobe
  section=[(20,6),(15,18),(14,26),(12,33),(10,36),(9,39.2),(11,43),(16,45),(21,47),
           (28,48),(37,48),(47,50),(56,51+4*k),(61,48+9*k),
           (66+16*k,48+11*k),(.54*arc+39,45+12*k),(arc,41+7*k),
           (arc+9,34),(arc+14,21),(arc+18,10),(arc+13,6)]
  row=[]
  for j,(d,z) in enumerate(section):
   w=sin(.16*x+j*.84)+.68*sin(.56*x-.31*j)+.42*cos(x*.21+j*1.21)
   d+=(offset*1.35+.55*w) if j>=4 else (offset*.44+.23*w)
   z+=(lobe*.65+.98*w) if j>=4 else .18*w
   if x<0 and x>-32 and j in range(5,11):z+=3.31*sin(-pi*x/32)
   if j>=12: d=max(d,55+3.45*(j-12))
   row.append((x,y-32-(d-32)*(.25+.75*tip),5+(z-5)*(.08+.92*tip)))
  rings.append(row)
 knit(rings,coal,True,endcaps=True)
def crest(path,radii,skin,edge,glow=False):
 stem(path,radii,skin,10,1.08)
 for s in (-1,1):
  p=[(x+r*s*.49,y+.59*r,z+.49*r) for (x,y,z),r in zip(path,radii)]
  stem(p,[r*.186 for r in radii],edge if not glow or s<0 else fire,6,.83)
def curve(path,rads,skin,flat=1.):
 ps=[];rs=[]
 for j in range(len(path)-1):
  a,b,c,d=[Vector((*path[k],rads[k])) for k in (max(0,j-1),j,j+1,min(len(path)-1,j+2))]
  for t in (0,.333,.667):
   v=.5*(2*b+(-a+c)*t+(2*a-5*b+4*c-d)*t*t+(-a+3*b-3*c+d)*t**3)
   ps.append(tuple(v.xyz));rs.append(max(.017,v.w))
 ps.append(path[-1]);rs.append(rads[-1])
 stem(ps,rs,skin,8,flat)
def buttresses():
 # Branching roots run across several openings, meeting the bowl of each nursery.
 for i in range(13):
  x=([-178]+[(a[0]+b[0])*.5 for a,b in zip(caves,caves[1:])]+[178])[i]
  y=front(x)
  nx,ny,nz=cradles[i]
  w=U(1.8,4.35);v=U(-2,2);sgn=1 if i in (0,1,5,8,11,12) else -1
  with local(x,y,0,yaw(x)):
   for j in range([2,4,3,1,4,2,4,1,3,2,4,2,3][i]):
    s=sgn if j<2 else -sgn
    f=U(.56,1.18);u=U(-1.9,1.9)
    pts=[(s*U(-1.4,1.4),U(8,24),16),(s*1.1+u,7,23),(s*.9+u,2+u,29.1),(s*3+u,-3+u,35.9),
         (s*9,-6.5+u,40.5+v+j),(s*U(11,17),-9+u,43.2+v+j),(s*U(16,23),-14+u,45.6+v+j)]
    rs=[.6,1.31,1.77,2.2,2.7,1.44,.09]
    curve(pts,[a*f for a in rs],coal if j%2 else bone,1.14)
    if j in (0,2):
     vein=[(px,py+r*f*.87,pz+.44*r) for (px,py,pz),r in zip(pts,rs)]
     curve(vein,[.05,.19,.28,.21,.28,.14,.01],fire if i in (1,4,5,8,11) else ridge)
  # Asymmetric hood: the shape sweeps laterally over the vault before
  # running into the adjacent flight chamber.
  for j in range(2 if i%4 else 3):
   a=sgn*U(3,10);g=U(-2.2,1.7)
   ps=[(x+g,y+U(0,6),17),(x+g,y+g,29),(x+.46*a,y-5.7+g,36.9),(x+1.38*a,y-12,43+g),
       (nx+a,ny+8,nz-11),(nx+a*.7,ny+4,nz-4),(nx+a*.42,ny+6,nz-2)]
   curve(ps,[w*.21,w*.61,w*.99,w*1.28,w*1.21,w*.67,.11],ink if (i+j)%3 else bone,1.14)
   vein=[(px,py+r*.97,pz+.12*r) for (px,py,pz),r in zip(ps,[0,w*.61,w,w*1.28,w*1.21,w*.67,0])]
   curve(vein,[.015,.15,.38,.43,.48,.21,.018],ridge if j else coal)
  if i>0:
   px,py,pz=cradles[i-1]
   m=(px+nx)*.5
   path=[(px,py-4,pz-14),(px+6,py-9,pz-10),(m,front(m)-38,48+U(-1,8)),(nx-7,ny-10,nz-14),(nx,ny-5,nz-9)]
   curve(path,[3.25,4.8,6.27,5.8,4.2],bone,1.43)
  for s in (-1,1):
   dx=nx*.22
   path=[(nx+s*6,ny-4,nz-11),(nx+s*8,ny-12,nz-8),(nx+s*9-dx*.12,ny-24,nz-12),
         (nx+s*10-dx*.45,ny-35,55+5*cos(i)),(nx-dx*.79,ny-50,57+9*cos(i)),(nx-dx,-1322,40)]
   curve(path,[3.92,4.63,5.88,7.11,7.39,4.25],bone if i%3 else coal,1.36)
def fins():
 for s in [-1,1]:
  for j in range(6):
   x=s*(76+j*19);y=front(x)-63
   h=U(58,79)+(6 if j in [1,5] else 0)
   ps=[(x-s*12,y,27),(x-s*2,y+2,43),(x+s*7,y+6,h-16),(x+s*12,y+5,h-6),(x+s*14,y-4,h+5)]
   crest(ps,[13,12.4,8.52,4.3,.13],coal if j%2 else ink,bone)
   for q in range(4):
    p=[(x-s*8,y+18,32+q*2),(x+s*2,y+17,42+q*4),(x+s*8,y+14,48+q*5),(x+s*19,y+6,56+q*4)]
    crest(p,[4.1,3.5,2.32,.19],bone,ridge)
  for q in range(6):
   x=175*s;y=front(x)
   ps=[(x-s*8,y-57,44),(x+s*4,y-42,39),(x+s*(8+q*2),y-42+q*6,30),(x+s*(18+q*3),y-50+q*8,14)]
   crest(ps,[6.1,5.6,3.75,.91],coal,ridge)
def build():
 with part('Hive_mantle','20 | Mother hive'):
  shell();buttresses();fins()
 H.smooth('Hive_mantle')
