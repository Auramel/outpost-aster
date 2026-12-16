"""Each flight aperture grows along a local fold of the carapace."""
from kit import *
from hollows import _knit as knit,_stem as stem
import hive as H
bone,coal,ridge,fire,ink=H.bone,H.coal,H.ridge,H.fire,H.ink
# major radius, minor radius, yaw, twist, posterior flare, lip type, exposed folds
profiles=[(11.9,6.2,-.81,.17,6,0,6),(7.7,9.3,.29,-.48,15,2,4),
 (10.4,6.4,-.23,-.33,4,1,7),(8.2,9.4,.15,.46,13,3,7),
 (13.7,5.78,.53,.2,9,0,5),(7.65,7.44,-.4,-.19,17,1,5),
 (11.9,8.52,-.08,.46,8,2,8),(8.6,6.32,.68,.42,12,0,4),
 (9.13,11.8,-.81,-.19,7,3,9),(10.9,6.52,.35,-.24,9,1,8),
 (8.3,8.3,.67,-.39,19,2,4),(7.21,9.45,-.08,.47,10,3,7),
 (13.04,6.6,.59,-.3,9,1,4)]
def aperture(i,x,y,z):
 r=random.Random(i*141+113);u=r.uniform
 a,b,dir,tw,k,form,num=profiles[i]
 flow=u(-1,1);phase=u(-pi,pi)
 def point(t,f,h,crest=0,skew=0):
  c=t+tw*h*.046+skew
  rad=f*(1.+.085*sin(t*3+phase)+.055*cos(5*t-i)+.037*sin(8*t))
  rx=a*rad*cos(c);ry=b*rad*sin(c)
  heel=max(-1,min(0,h/24))
  return (rx+heel*flow*11,ry+heel*10,h+crest*(-.58*sin(t)+.24*sin(3*t+phase)+.21*cos(4*t)))
 name=f'Nest_{i:02d}'
 with local(x,y,z,dir),part(name,'19 | Flight chambers'):
  # Folded membrane runs continuously from under the armour to the vent.
  def tube(row,m):
   knit([[point(t*tau/32,*args) for t in range(32)] for args in row],m,True)
  tube([(1.43,-36,1),(1.6,-23,1),(1.29,-14,2),(.96,-7,2),(1.1,-3,3),(1.,-.6,4)],coal)
  tube([(1.04,-1.7,4),(1.03,-.52,4),(.93,.22,4),(.78,-.31,3),(.72,-1.4,1)],bone)
  tube([(.76,-1.3,1),(.72,-1.1,1),(.64,-1.2,.3)],fire)
  H.sac(0,0,-1.53,a*.81,b*.85,1.35,'resin',20)
  for j in range(6):
   t=u(0,tau)
   H.sac(*point(t,u(.32,.68),-.75),u(.54,1.48),u(.68,1.71),u(.21,1.18),H.gold if j==2 else fire,8)
  # Several morphologies: split fins, overlapping scales, flared hood, fluted fan.
  for j in range(num):
   t=tau*(j+u(-.16,.16))/num
   back=max(.0,-sin(t));side=abs(cos(t))
   h=[side**5*(.4+back),.82*back+.22*sin(t*2),back**2,.52+.33*cos(4*t+phase)][form]
   rise=u(-.25,2.1)+k*max(.03,h)*u(.65,1.24)
   width=pi/num*u(.89,1.36)
   twist=tw*u(.4,1.45)
   arcs=[(-23,1.48,1.,.04),(-15,1.35,1.05,.10),(-9,1.21,.93,.21),(-5,1.13,.91,.33),(-1,1.13,.82,.46),(rise*.46,1.14,.63,.64),(rise*.84,1.13,.41,.83),(rise,1.12 if form!=0 else 1.45,.013,1)]
   rows=[]
   for lev,(d,f,w,g) in enumerate(arcs):
    pts=[]
    for n in range(12):
     m=tau*n/12
     th=t+width*w*cos(m)
     pts.append(point(th,f+.19*sin(m)*w+.092*w*sin(3*m),d-g*rise*.08*cos(m)**2,1.1,twist*(g-.41)))
    rows.append(pts)
   knit(rows,coal if j%3==0 else bone,True,flip=True,endcaps=True)
   if rise>4 or j%3==0:
    stem([row[3] for row in rows],[.13,.26,.38,.32,.21,.17,.13,.01],ridge if j%2 else fire,5)
   for q in range(1 if j%3 else 3):
    th=t+width*(.72+.1*q)
    H.sac(*point(th,1.04,-4+q*1.17,2.5),.64,.67,u(.53,1.16),fire if j%2 else ridge,7)
 H.smooth(name)
