"""Planar sloping facade panels sharing their edges across turns."""
from kit import *
deck='02 | Terraced yards'
WEST=[(-69,1),(-60,-8.5),(-53,-11.2),(-46,-13),(-37,-13.5),(-30,-11.8),(-23,-11.65),(-17,-15)]
EAST=[(1,-13),(10,-19),(21,-22),(31,-22.12),(42,-19.58),(49,-15.68),(58,-8.5),(70,1)]
FLIGHTS=[
 dict(x=-33.3,top=-13.92,bottom=-28.42,z=13.484,base=4.70,width=3.36,steps=50),
 dict(x=25.80,top=-23.20,bottom=-32.48,z=10.184,base=4.70,width=3.36,steps=32)
]

def wall(points,back,z,name):
 left=name.startswith('West')
 pitch=.754 if left else .82
 # A continuous casting with mitered toes under separate precast faces.
 p=points+back
 base=[(x,y-pitch*(z+1.23)) for x,y in points]+back
 with part(name+' | body',deck,.046):
  loft(base,-1.23,[(x,y-pitch*.46) for x,y in points]+back,z-.46,'shale')
  loft([(x,y-pitch*.46) for x,y in points]+back,z-.46,p,z-.016,'crete')
 for i,((x,y),(u,v)) in enumerate(zip(points,points[1:])):
  L=hypot(u-x,v-y);a=atan2(v-y,u-x)
  flight=FLIGHTS[int(not left)]
  opening=x<flight['x']<u
  def spans(offset):
   if not opening:return [(-L/2,L/2)]
   h=(flight['x']-(x+u)*.5-sin(a)*offset)/cos(a)
   r=1.88/cos(a)
   return [(-L/2,h-r),(h+r,L/2)]
  section=((1 if left else 5)+[0,0,1,1,1,2,2][i])
  c=['stone','crete','shale','stone','crete','stone','crete'][section-1]
  with rake(z,pitch),local((x+u)*.5,(y+v)*.5,0,a):
   with part(name+' | cast %02d'%i,deck):
    box(0,-.08,z/2-.49,L+.03,.61,z+.78,'iron')
    n=3 if L>8.5 else 2
    for j in range(n):
     dx=(j+.5-n*.5)*L/n
     box(dx,-.39,z*.44-.52,L/n-.074,.29,z*.88+.97,c,.058)
     box(dx,-.44,z-1.11,L/n-.053,.54,.88,'shale',.07)
     box(dx,-.42,z*.285,L/n-.16,.254,.056,'iron')
     for s in (-1,1):
      box(dx+s*(L/n*.5-.24),-.573,z*.823,.113,.09,.19,'soot')
    box(0,-.34,z-.51,L+.04,.93,.35,'iron')
    for a0,b0 in spans(.51):
     box((a0+b0)*.5,-.51,z-.24,b0-a0+.029,1.52,.46,'light',.082)
    if opening:
     # Interrupted window bays have service louvers on the exposed shoulders.
     # Preserve the downstream lighting sequence for the unchanged buildings.
     for _ in range(ceil((L-2.27)/1.31)):R.choice(['honey','lit','honey','glass','glass','blueglass'])
     if L>8.5:
      for lo,hi in spans(.62):
       xmid=(lo+hi)*.5
       ribs(xmid,-.622,z*.706,(hi-lo)*.49,1.1,6)
       box(xmid,-.675,z*.706+.63,(hi-lo)*.54,.46,.115,'stone')
    elif i in (0,2,4,6):
     # Wrapped clerestory with horizontal glazed slots.
     box(0,-.56,.60*z,L-.92,.28,1.92,'shale',.08)
     slit(0,-.77,.6*z,L-2.27,.64,ceil((L-2.27)/1.31))
     for s in (-1,1):box(s*(L*.5-.927),-.844,.6*z,.26,.56,1.76,'iron')
     box(0,-.755,z*.6-.65,L-1.39,.68,.13,'armor')
    else:
     ribs(.0,-.651,z*.66,L*.64,1.21,6)
     for s in (-1,1):
      box(s*(L*.32+.31),-.64,z*.665,.27,.25,1.82,'stone')
    if i%2:bar(.0,-.77,z-1.12,L*.42)
    if i in [3,6]:
     for j in range(2):
      box(L*.22+j*.31,-.57,z*.37,.16,.18,2.38,'rust')
   with part(('MainLine_%02d'%section) if i in (0,3,6) else name+' | spines %02d'%i,deck):
    # The buttress shares the rake of the face and widens at the foot.
    shape(-L*.5,-.51,-1.,1.72,2.79,z+.89,'stone' if i%2 else 'crete',.18,dy=.03,sx=-.37,sy=-.59)
    for s in (-1,1):
     box(-L*.5+s*.62,-1.59,z*.57,.069,.29,z*.70,'armor')
    box(-L*.5,-1.35,z-.815,1.43,1.23,1.59,'stone',.096)
    box(-L*.5,-1.84,z-.96,1.1,.37,.45,'rim')
    box(-L*.5,-2.047,z-.95,.835,.082,.14,'lit')
    if i in (0,3,6):
     shape(-L*.5,-1.902,.29,.45,.075,z-2.43,'rust',.02,dy=.226)
     for j in range(3):box(-L*.5,-1.941+j*.024,z*.22+j*.82,.64,.161,.136,'armor')
  with part(name+' | coping %02d'%i,deck),local((x+u)*.5,(y+v)*.5,0,a):
   if i in (0,3,6):rail((-L*.5,-.54,z),(L*.5,-.54,z),.94)
   else:
    for a0,b0 in spans(.69):
     barrier((a0,-.69),(b0,-.69),z,.46)
   box(-L*.5,-.53,z+.204,1.31,1.56,.48,'shale',.16)

def descents():
 """Two straight stairways, cast against the main incline and bearing on the lower tier."""
 import json
 with open('flights.json','w') as stream:json.dump(FLIGHTS,stream)
 for i,f in enumerate(FLIGHTS):
  x,upper,lower,z,b,w,n=(f[k] for k in ('x','top','bottom','z','base','width','steps'))
  rise,run=z-b,upper-lower
  pitch=rise/n;tread=run/n
  name=['West','East'][i]+' descent'
  with local(x,lower,b):
   # The two sides of the wedge are cast into the sloped main wall.
   # The tall end extends through the entire parapet to the top deck.
   def wedge(x0,x1,front,back):
    p=[(x0,front,-.29),(x1,front,-.29),(x1,run+2.01,-.29),(x0,run+2.01,-.29)]
    q=[(x0,run+back,rise-.19),(x1,run+back,rise-.19),
       (x1,run+2.01,rise-.19),(x0,run+2.01,rise-.19)]
    skin(p,q,'shale')
   with part(name+' | bearing',deck):
    wedge(-w*.5-.24,w*.5+.24,-.13,.14)
    box(0,run+1.01,rise-.118,w+.58,2.02,.216,'iron')
    box(0,run+1.01,rise-.002,w,2.02,.024,'shell')
    # The upper and lower thresholds lie flush. No step to climb over a curb.
    for y,h in [(run+.083,rise),(-.076,0)]:
     box(0,y,h+.006,w-.18,.142,.017,'rim')
     box(0,y,h+.016,w-.32,.052,.006,'safety')
   with part(name+' | treads',deck):
    for k in range(n):
     y=k*tread; h=(k+1)*pitch
     box(0,y+tread/2,h-.137,w,tread+.001,.27,'iron')
     box(0,y+tread*.50,h-.016,w-.07,tread-.008,.032,'armor')
     box(0,y+.031,h-.003,w-.06,.063,.015,'shell')
     for a in [-1,1]:
      box(a*(w*.5-.177),y+.034,h+.008,.251,.07,.009,'safety')
      if k%4==0:
       box(a*(w*.5-.23),y+.157,h-.063,.21,.111,.087,'rim')
       box(a*(w*.5-.23),y-.003,h-.089,.195,.013,.046,'lit')
     for u in (.121,.194):
      box(0,y+u,h+.001,w-.61,.014,.003,'iron')
   # Each parapet follows the flight and wraps back to the cut in the coping.
   with part(name+' | stringers',deck):
    for a in [-1,1]:
     xx=a*(w*.5+.171)
     def cheek(xc,thick,h0,h1,material):
      p=[(xc-thick/2,-.17,h0),(xc+thick/2,-.17,h0),
         (xc+thick/2,-.17,h1),(xc-thick/2,-.17,h1)]
      q=[(xx1,run+1.80,z1+rise) for xx1,y1,z1 in p]
      v=[(xx1,run,z1+rise) for xx1,y1,z1 in p]
      skin(list(reversed(p)),list(reversed(v)),material)
      skin(list(reversed(v)),list(reversed(q)),material)
     cheek(xx,.47,-.53,.39,'crete')
     cheek(xx,.49,.39,.468,'rim')
     cheek(xx,.50,.468,.535,'light')
     cheek(xx+a*.236,.019,-.034,.095,'rust')
     rail((xx,-.032,.503),(xx,run,rise+.503),.526,'steel')
     rail((xx,run,rise+.503),(xx,run+1.62,rise+.503),.526,'steel')
     for yy,zz in [(-.09,0),(run,rise)]:
      box(xx,yy,zz+.31,.53,.42,.55,'stone',.052)
      box(xx,yy-.22,zz+.343,.41,.068,.202,'rim')
      box(xx,yy-.26,zz+.34,.29,.03,.072,'lit')
