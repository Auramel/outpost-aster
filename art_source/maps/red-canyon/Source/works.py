import json
from kit import *
front='01 | Valley • freight axis'
deck='02 | Terraced yards'
bridge='04 | The prow • operations'
roof='05 | Observatory and uplinks'
def tunnel():
 with local(-8,0):
  from portal import ramp,leaves
  ramp();leaves()
  with part('Wedge • inclined abutments',front,.073):
   for s in [-1,1]:
    shape(s*9.34,-15.86,-.42,5.66,22.64,18.42,'crete',.77,dx=-s*.56,dy=3.63,sx=-1.05,sy=-6.66)
    shape(s*11.41,-18.54,-.27,1.62,15.2,16.4,'stone',.38,dx=-s*.5,dy=6.28,sy=-1.56)
    shape(s*7.58,-24.99,-.16,1.19,4.08,17.64,'armor',.31,dy=7.05)
   shape(0,-14.38,8.05,14.61,16.08,9.97,'shale',.46,dy=2.59,sy=-3.06)
   box(0,-11.97,18.17,21.22,15.32,.42,'stone',.84)
   box(0,-11.74,18.44,20.36,14.72,.17,'shell',.75)
  with part('Porte • sloping cowl and inspection slit',front):
   for s in [-1,1]:
    shape(s*6.49,-23.32,0,.98,2.35,8.68,'rim',.24,dy=2.24)
    shape(s*5.98,-23.35,0,.16,1.93,8.46,'steel',.06,dy=2.17)
    for i in range(3):shape(s*8.71,-27.29+i*2.36,.41+i*5.90,1.04,.18,5.6,'rust',.04,dy=2.24)
    for i in range(2):
     x=s*(9.52+i*.58);shape(x,-27.21,.05,.05,.15,17.23,'iron',dy=6.89)
    for i in range(4):box(s*6.76,-24.55+i*.52,.88+i*1.74,.17,.12,1.34,'lit')
    box(s*6.45,-23.34,.66,1.09,3.4,1.32,'shale',.27)
   box(0,-21.86,8.26,13.88,1.25,1.07,'iron')
   for x in [-4.3,0,4.3]:bar(x,-22.55,8.51,2.72)
   with local(0,-22.78,8.98,rx=-.392):
    box(0,0,4.31,14.3,.51,9.4,'crete');box(0,-.28,3.89,14.12,.32,4.6,'rim')
    box(0,-.54,4.55,13.54,.21,1.92,'ink');box(0,-.48,5.78,14.27,.85,.39,'stone')
    for j in range(6):
     x=(j-2.5)*2.12;box(x,-.69,4.52,1.89,.16,1.51,'blueglass')
     box(x,-.78,4.81,1.77,.035,.68,'glass');box(x,-.80,4.08,1.68,.04,.119,'honey' if j!=4 else 'shell')
     ribs(x,-.52,2.59,1.98,1.19,5)
    ribs(1.68,-.316,7.35,7.46,1.29,5)
    for i in range(2):box(-5.65+i*.37,-.31,7.54,.25,.043,1.18,'vermilion')
   for x in [-8.7,8.7]:
    box(x,-18.6,18.42,1.78,1.5,.14,'iron');cyl(x,-18.6,18.64,.18,.39,'amber',10)
   rail((-9.8,-18.67,18.53),(9.8,-18.67,18.53))
   for s in [-1,1]:rail((s*9.96,-18.54,18.53),(s*9.96,-5.24,18.53))
   for s in (-1,1):stair((s*5.22,3.79),(s*5.22,-4.95),2.67,13.5,18.53)
   for a,b in [(-10,-6.56),(-3.88,3.88),(6.56,10)]:rail((a,-4.82,18.53),(b,-4.82,18.53))
from ramps import wall, WEST, EAST, descents
def yards():
 wall(WEST,[(-17,5),(-69,5)],13.5,'West • bowed wall')
 wall(EAST,[(70,8),(1,8)],10.2,'East • crescent')
 descents()
 with part('Quay • central court',deck):
  for x1,x2,y1,y2 in [(-30,-14.22,-6,41),(-1.78,9,-6,41),(9,44,6,41),(-14.22,-1.78,7.50,41)]:
   box((x1+x2)/2,(y1+y2)/2,6.42,x2-x1,y2-y1,14.1,'shale')
  for x0,x1,y0,y1 in [(-30,-11.19,-6,7.5),(-4.81,9,-6,7.5),(9,44,6,7.5),(-30,44,7.5,41)]:
   box((x0+x1)/2,(y0+y1)/2,13.4825,x1-x0,y1-y0,.035,'crete')
  box(-56,20.7,6.34,22,32,14.296,'shale',1)
  box(54,22,4.57,24,34,11.21,'shale',1)
 with part('Apron • deck joints',deck):
  for i in range(12):
   x=-29+i*6
   if x>40:continue
   lo=7.52 if -11.2<x<-4.8 else 6.
   box(x,(28+lo)/2,13.51,.034,28-lo,.013,'soot')
  for j in range(1,6):box(7,6+j*4,13.51,69,.034,.014,'soot')
  for x in [-13,-3]:
   box(x,16,13.519,.115,28,.02,'safety')
   for i in range(13):box(x+(.28 if x==-13 else -.28),3+i*2,13.52,.07,1.16,.02,'ceramic')

  stair((5,-13),(5,-7.2),3.1,10.2,13.5)
  box(5,-6.5,11.78,3.32,1.67,3.42,'shale')
  stair((52,15),(52,21),3.14,10.2,13.5)
  box(48.2,23,11.83,9.8,4,3.34,'shale')
  rail((44,24.83,13.5),(52.9,24.83,13.5))
  rail((44,21.13,13.5),(50.46,21.13,13.5))
  for x in [-30,-45]:rail((x,4.98,13.5),(x,31,13.5))
  barrier((44,6.07),(44,20.95),13.5)
  for y in [5.15,10.4]:box(49,y,10.21,36,.12,.02,'safety')
def command():
 with local(24,-1):
  P=[(-18,-8),(-15,-12.5),(-9,-15.6),(-4,-16.3),(6,-16.3),(13,-14.5),(17.5,-10),(18.7,-5),(18.7,6),(13,12),(-12,12),(-18,6)]
  def hull(s=1,dy=0):return [(x*s,y*s+dy) for x,y in P]
  with part('Citadel • pier and bearings',bridge,.065):
   shape(0,0,9.3,25.4,22,10.6,'shale',4.4,dy=1,sx=-4,sy=-4)
   box(0,1.3,19.65,21.5,18.42,2.38,'rim',4.1)
   box(0,1.3,20.84,20.3,17.1,2.47,'iron',3.3)
   box(0,1.3,22.69,23,20,1.69,'ink',4.2)
   for s in [-1,1]:
    shape(s*8.46,-6.14,10.2,5.63,10.81,10.09,'crete',1.0,dx=-s*.9,dy=.63,sx=-1.13,sy=-2)
    shape(s*7.56,-5.51,20.29,4.5,8.81,5.26,'stone',.81,dx=s*2.99,dy=-3.6,sx=1.35,sy=1.75)
    shape(s*12.69,1.78,10.1,3.8,5.9,10.25,'stone',.76,dx=-s*1.04,sx=-.81)
    shape(s*11.65,1.78,20.35,2.99,5.9,6.8,'stone',.63,dx=s*4.05,dy=.6,sx=.8)
   loft(hull(.64,1),22.94,hull(.81,.8),25.31,'iron')
   loft(hull(.825,.72),25.26,hull(.97,0),27.87,'shale')
   poly(hull(.977),27.87,28.26,'ink')
   loft(hull(.989),28.26,hull(1.011),30.29,'stone')
   poly(hull(1.024),30.29,30.77,'light')
   poly(hull(.961),30.77,31.04,'rim')
   poly(hull(.898),31.04,31.12,'iron')
   loft(hull(1.045),34.89,hull(1.035),35.87,'light')
   poly(hull(1.01),35.87,36.16,'iron')
   poly(hull(1.019),36.16,36.46,'shell')
   poly(hull(.983),36.46,36.55,'soot')
  with part('Prow • service gills',bridge):
   slit(0,-9.41,16.98,10.3,1.01,12)
   for i in range(-2,3):
    box(i*1.33,-10.93,13.8,.52,.56,6.52,'rim')
    for s in [-1,1]:
     box(s*8.45+i*.31,-11.63,12.85,.13,.47,4.62,'soot')
    tube((i*1.33,-11.25,10.2),(i*1.33,-11.25,16.7),.15,'armor',10)
   for s in [-1,1]:
    for j in range(3):box(s*13.9,j*1.7-5,16.09,.75,.66,11.8,'iron',.23)
    beam((s*7.5,-9.91,20.3),(s*10.4,-14.43,25.52),1.21,.22,'rust')
    for i in range(3):box(s*7.71,-10.08,19.68-.49*i,2,.52,.12,'armor')
   for k in range(15):
    a=pi*(1+k/14);x=cos(a);y=sin(a)
    beam((x*10,y*8,22.58),(x*15,y*13,26.67),.62,.65,'armor')
   for i in range(len(P)):
    x,y=P[i];u,v=P[(i+1)%len(P)];a=atan2(v-y,u-x);L=hypot(u-x,v-y)
    with local((x+u)*.5,(y+v)*.5,0,a):
     n=ceil(L/3.82)
     for j in range(n):
      t=L*((j+.5)/n-.5)
      box(t,-.12,29.3,L/n-.095,.32,1.84,'crete' if (i+j)%3 else 'stone')
      for s in [-1,1]:box(t+s*(L/n*.5-.25),-.294,28.71,.15,.043,.15,'iron')
     if i in (0,1,5,7,10):ribs(0,-.353,29.41,L*.69,.81,4)
     if i==3:
      ribs(0,-.403,29.31,6.61,.72,3)
      for j in [-1,1]:box(4.53*j,-.31,29.28,.25,.06,1.58,'rust')
     if i in [2,4,8,11]:bar(0,-.29,28.85,L*.47,'lit')
     box(0,-.35,35.87,L*1.024,.15,.095,'iron')
    with local((x+u)*.452,(y+v)*.452,0,a):
     if i==7:
      for j in [-1,1]:
       box(j*3.93,0,32.96,2.72,.87,3.91,'armor');box(j*2.47,0,32.97,.28,1.23,3.96,'rust')
      box(0,0,34.39,5.58,1.4,.74,'iron');box(0,0,34,2.7,.58,.101,'lit');box(0,0,31.06,5.4,3.21,.14,'iron')
      continue
     if i==9:
      for s in [-1,1]:
       box(s*6.86,0,33,9.34,.66,4.07,'armor')
       ribs(s*7,-.35,33,5.87,1.76,6)
      continue
     n=ceil(.9*L/2.09)
     box(0,-.21,31.36,.91*L,.73,.81,'ink')
     box(0,-.21,34.49,.94*L,.93,.91,'ink')
     for j in range(n):
      t=L*.904*((j+.5)/n-.5);w=.904*L/n
      shape(t-w*.5,-.05,31.53,.145,.32,2.73,'armor',dy=-.69)
      shape(t,-.27,31.7,w-.09,.06,.65,'blueglass',dy=-.17)
      shape(t,-.71,33.68,w-.1,.07,.45,'glass',dy=-.11)
      if R.random()>.19:box(t,-.79,33.85,w*.73,.28,.167,'lit' if j%3 else 'honey')
     box(0,-.7,34.1,.94*L,.56,.11,'steel')
     box(0,-.25,31.83,.91*L,.89,.16,'armor')
     for s in [-1,1]:shape(s*.446*L,-.19,31.23,.29,.88,3.72,'rim',dy=-.79)
    with local((x+u)*.494,(y+v)*.494,0,a):
     if i!=7:rail((-L*.487,0,36.51),(L*.487,0,36.51),.83)
  # The exposed roof is one plane, with panel joints and flush access covers.
  with part('Bridge • cast roof panels',roof):
   for j in range(12):
    xx=(j-5.5)*2.56
    for k in range(8):
     yy=-13.63+k*3.025
     if (k==0 and abs(xx)>8) or (k==1 and abs(xx)>11) or (k==7 and abs(xx)>13):continue
     if abs(xx)>7.8 and k in [1,2,3]: continue
     tone='armor' if (k in (0,7) or abs(xx)>10) else 'iron'
     box(xx,yy,36.57,2.52,2.983,.048,tone,.054)
     for sg in (-1,1):
      box(xx+sg*1.047,yy-1.265,36.599,.139,.084,.013,'rim')
   for s in (-1,1):
    for j in range(2):
     x=s*(2.18+4.18*j)
     box(x,-15.58,36.66,4.11,.63,.24,'iron',.094)
     box(x,-15.58,36.80,3.98,.59,.056,'armor',.08)
     box(x,-15.9,36.7,1.87,.033,.062,'honey')
    for j in range(2):
     x=s*5.09
     y=1.44+4.15*j
     box(x,y,36.62,3.45,3.69,.063,'rim',.24)
     box(x,y,36.658,3.19,3.46,.043,'ink',.185)
     for l in range(12):box(x,y+(l-5.5)*.274,36.714,3.12,.148,.086,'armor')
     for k in [-1,1]:box(x+k*1.49,y,36.726,.093,3.38,.074,'steel')
    box(1.43*s,-2.36,36.66,2.76,3.51,.133,'rim',.28)
    box(1.43*s,-2.36,36.744,2.47,3.19,.069,'armor',.22)
    for k in [-1,1]:box(2.61*s,-2.36+k*.88,36.795,.19,.53,.069,'iron')
    for k in range(4):box(s*7.61,-2.81+k*2.35,36.604,.065,2.28,.018,'shell')
  consoles()
def consoles():
 with part('Operations • overhead and floor',bridge):
  box(0,-2,34.85,26,17,.29,'rim',2)
  for j in [-9,-5,-1,3,7]:
   box(0,j,34.62,21,.56,.48,'iron')
   for i in [-7,0,7]:box(i,j,34.35,4.92,.15,.078,'lit' if j==-9 else 'white')
  for i in range(-5,6):box(i*2.08,-1.42,31.131,.045,21,.014,'ink')
  for i in range(-5,6):box(0,i*2.06-.9,31.13,24,.048,.016,'ink')
  ring(0,0,31.15,4.1,.103,.015,'safety',48);ring(0,0,31.15,3.8,.041,.016,'steel')
  cyl(0,0,31.47,2,.68,'rim',12,1.61);cyl(0,0,31.88,2.13,.33,'armor',12,2.39)
  cyl(0,0,32.09,2.21,.15,'glass',36);ring(0,0,32.17,2.04,.045,.02,'screen')
  for i in range(-5,6):
   l=sqrt(1.84**2-(i*.32)**2)
   box(i*.32,0,32.176,.015,2*l,.014,'screen');box(0,i*.32,32.176,2*l,.015,.013,'screen')
  for j in [-1,1]:
   for i in range(4):
    with local(j*12.36,-1+i*2.35,31.12,pi*.5*j):
     box(0,0,1.61,2.21,1.17,3.22,'rim',.1)
     ribs(0,-.53,1.69,1.89,2.62,15)
     for t in range(9):box(.73,-.78,.5+t*.265,.12,.038,.067,R.choice(['screen','amber','iron']))
 from settlement import desk
 desk()
def gantry(x1,x2,y,z,w=4,h=2):
 L=x2-x1;X=(x1+x2)/2
 with part('Gallery %g • suspended walkway'%z,deck):
  box(X,y,z-.28,L,w,.56,'armor',.23)
  for s in [-1,1]:
   yy=y+s*(w/2-.16)
   box(X,yy,z-.51,L,.38,.42,'shale')
   if h>0:
    box(X,yy,z-h,L,.29,.26,'rim')
    n=ceil(L/2.5)
    for k in range(n):
     beam((x1+k*L/n,yy,z-.55 if k%2 else z-h),(x1+(k+1)*L/n,yy,z-h if k%2 else z-.55),.22,.19,'iron')
    tube((x1,yy-s*.52,z-h+.32),(x2,yy-s*.52,z-h+.32),.21,'rust',10)
   if s>0:rail((x1+2.42,yy,z),(x2-3.28,yy,z),stripe=True)
   else:rail((x1,yy,z),(x2,yy,z),stripe=True)
  for i in range(1,ceil(L/6)):bar(x1+i*6,y-w*.5,z-.41,1.96)
def stairswitch(x,y,b,t,count,span=6,w=2):
 with part('Fire stair • %.1fm'%t,deck):
  dh=(t-b)/count
  for i in range(count):
   l=x+span if i%2 else x;r=x if i%2 else x+span
   yy=y+(w+.15)*(i%2);z=b+dh*i
   stair((l,yy),(r,yy),w,z,z+dh)
   xx=r+(w*.5+.07)*(-1 if i%2 else 1);Y=y+w*.5+.075
   box(xx,Y,z+dh-.15,w+.18,w*2+.24,.3,'armor')
   rail((xx+(xx-r),y-w*.5,z+dh),(xx+(xx-r),y+1.5*w+.15,z+dh))
   for side in [-1,1]:
    if i in (3,5) and side==1:continue
    yc=Y+side*(w+.075);rail((xx-w*.52,yc,z+dh),(xx+w*.52,yc,z+dh))
  for xx in [x-w,x+span+w]:
   for yy in [y-w*.5,y+1.5*w+.15]:box(xx,yy,(b+t)/2,.23,.23,t-b,'iron')
def building(x,y,w,d,b,t,title,medical=False):
 h=t-b;Y=y-d/2
 with part(title+' | shell',deck,.055):
  shape(x,y,b-.36,w,d,h-1.12,'shale',1.33,dy=.58,sx=-1.24,sy=-1.27)
  box(x,y+.24,t-1.26,w-.74,d-.63,.84,'rim',1)
  box(x,y+.11,t-.51,w+.35,d+.14,1.02,'stone',1.48)
  for s in [-1,1]:
   shape(x+s*(w/2-1.63),Y+.61,b,1.79,2.96,h-.83,'crete',.24,dy=1,sy=-.24,sx=-.31)
 with part(title+' | facade',deck):
  if medical:
   door(x,Y+.13,b,2.71,3.04)
   for i in [-1,1]:slit(x+i*w*.245,Y+.18,b+2.32,w*.207,.78,4)
   box(x,Y+.29,b+4.17,4.52,.45,1.34,'light')
   for a in [0,pi/2]:
    with local(x,Y+.025,b+4.18,ry=a):box(0,0,0,1.1,.13,.34,'vermilion')
  elif title not in ('SKL   01','B   01'):
   box(x,Y+.23,b+2.41,w*.61,.66,4.85,'iron');ribs(x,Y-.09,b+2.34,w*.55,4.48,15)
   for s in [-1,1]:bar(x+s*w*.193,Y-.046,b+4.74,2.4)
  if h>7.5:slit(x,Y+.67,t-3.18,w*.69,.94,ceil(w/1.53))
  for s in [-1,1]:
   for k in range(3):box(x+s*(w*.5-.99),Y-.16,t-2.24-.29*k,.83,.44,.17,'rust')
  rail((x-w*.5+1.46,Y+.21,t),(x+w*.5-1.46,Y+.21,t))
def west():
 building(-54,8.52,17.4,16.9,13.5,23.7,'B   12')
 building(-25,7.3,9.52,10.48,13.5,23.7,'E   4')
 gantry(-53,-24,-1.17,23.7,6.78,2.65)
 with part('West • crossing connections',deck):
  for x in [-53,-25]:box(x,1,23.37,5.1,4.74,.65,'armor',.38)
  stair((-18.69,3.91),(-18.69,12.67),2.2,13.5,18.6)
  box(-18.86,13.98,18.44,3.41,2.71,.32,'armor')
  stair((-20.56,14.02),(-29.35,14.02),2.16,18.6,23.7)
  box(-29.55,12.52,23.49,1.98,5.42,.42,'armor')
  for x in [-17.96,-20.3]:
   box(x,13.12,15.92,.31,.32,4.82,'iron')
 with part('Extraction • converters',deck):
  for k in range(3):
   roofplant(-57.8+k*4.77,20.78,13.50,4.12,8.8,4.03)
  for y in [16.6,24.7]:tube((-60,y,17.22),(-45.4,y,17.22),.29,'armor')
  for k in [-1,1]:
   for i in range(2):tube((-42+i,-2.14,21.6+k*.32),(-42+i,-2.14,13.5),.2,'armor')
  mast(-60.2,10.8,23.7,14.1);dish(-50.25,2.66,23.7,1.45,-1.3)
  for x in [-43,-41.41]:roofplant(x,-3.22,13.51,1.45,3.21,1.84)
def back():
 building(-21.4,27.17,16.3,20,13.5,20.37,'M E D',True)
 building(-5,32.52,16.5,19,13.5,25.64,'SKL   01')
 building(11.9,34.4,17.41,19.6,13.5,25.64,'B   01')
 building(30.57,32.4,20.76,21.7,13.5,31.1,'L   07')
 building(52.4,29.3,18.5,13.45,10.2,24.31,'H   08')
 with part('Clinic • roof',deck):
  for x in [-25,-21.5,-18]:roofplant(x,21.2,20.37)
  mast(-19,25,20.37,16.86,1.27);dish(-24.6,25,20.37,1.96,.14)
  for x,y in [(-5,27.34),(11.74,28.27)]:
   for side in (-1,1):
    box(x+side*7.52,y,26.67,.32,6.12,2.1,'shale')
    box(x+side*7.52,y,27.76,.42,6.24,.23,'armor')
  for n in range(4):roofplant(32.8+n*1.91,28,31.1,1.71,4.82,1.98)
  mast(33,24.68,31.11,13,1.43)
 with part('Elevated spine',bridge):
  box(24,16,30.39,7.53,15.75,1.42,'iron',.31)
  box(24,16,31.08,7.58,15.7,.14,'shell',.29)
  box(24,16.3,34.98,8.31,13.2,.69,'crete',.26)
  for s in [-1,1]:
   for i in range(6):
    y=10+i*2.2;box(24+s*3.5,y,32.57,.39,.39,4.25,'armor')
    if not (s==-1 and i in [3,4]):rail((24+s*3.53,y,31.1),(24+s*3.53,y+2.12,31.1))
   box(24+s*2.42,16,31.169,.08,13,.033,'safety')
   beam((24+s*3,22,25.03),(24+s*3,16,30),.54,.91,'iron')
  for y in [12,16,20]:box(24,y,34.57,2.5,.15,.13,'lit')
  box(15.38,19.71,30.91,12.97,2.31,.41,'armor')
  rail((9.11,20.71,31.11),(20.55,20.71,31.11))
  rail((11.37,18.67,31.11),(20.52,18.67,31.11))
  box(8.09,17.6,30.91,2.64,6.4,.4,'armor')
  rail((6.82,14.27,31.11),(6.82,20.77,31.11))
  box(7.96,21.1,25.048,2.18,7.23,.38,'iron')
  rail((6.95,17.59,25.238),(6.95,23.98,25.238))
  stair((7.96,23.94),(7.96,24.77),2.14,25.238,25.64)
 stairswitch(9,14.5,13.5,31.1,6,5.86,2.01)
def runway():
 p=[(40,-8.1),(58,-8.1),(63,-4.2),(63,4.9),(59,8.2),(37,8.2),(37,5),(40,3)]
 with part('Skylance • flight deck',bridge,.047):
  loft([(47+(x-47)*.76,y*.64) for x,y in p],28.44,p,30.38,'shale')
  poly(p,30.38,31.08,'light')
  poly([(50+(x-50)*.98,y*.96) for x,y in p],31.08,31.14,'iron')
  shape(46,4.5,10.11,6.1,7.9,10.86,'shale',1,dy=-.28,sx=-.85)
  shape(46,4.22,20.97,5.25,7.9,8.87,'stone',1,dx=2.84,dy=-2.43,sx=6.2,sy=1.28)
  for j in range(2):
   shape(46.25,1.18+4*j,19.06,2.41,1.66,10.56,'armor',.28,dx=9.04)
 with part('Ramp • lights and pads',bridge):
  for i,(p1,p2) in enumerate(zip(p[:5],p[1:6])):
   stretch(p1,p2,30.38,.26,.31,'rim')
   a=Vector(p1);b=Vector(p2);n=ceil((b-a).length/2.61)
   for k in range(n):
    xx,yy=a.lerp(b,k/n);cyl(xx,yy,31.21,.119,.23,'amber',8)
  box(41.47,-1.6,31.01,3.91,5,.21,'armor')
  for x in [45,48,51,54,57]:box(x,-7.21,31.16,1.83,.21,.03,'light')
  for i in range(5):
   x=44.2+i*3.94
   for y in [-4.6,-1.6,1.4,4.4]:box(x,y,31.16,.037,2.99,.018,'shell')
  for y in [-5.4,4.55]:box(51.7,y,31.165,18.12,.113,.02,'safety')
  for i in range(3):
   for j in [-1,1]:
    with local(52.4+j*1.72,-.9+i*.97,31.17,-.37*j):box(0,0,0,3.79,.27,.03,'light')
def drone(x,y,z,a):
 with local(x,y,z,a):
  box(0,0,.94,1.72,2.42,.97,'shell',.53);box(0,.15,.63,1.48,1.91,.54,'iron',.31)
  box(0,-1.13,.91,.91,.24,.42,'glass',.115);bar(0,-1.29,.87,.49,'screen')
  for s in [-1,1]:
   for h in [-1,1]:
    beam((s*.48,h*.46,.94),(s*1.56,h*1.4,1.2),.34,.23,'armor')
    ring(s*1.54,h*1.43,1.22,.86,.177,.34,'shell',24);cyl(s*1.54,h*1.43,1.23,.18,.24,'iron',12)
    box(s*1.54,h*1.43,1.21,.14,1.49,.085,'ink')
    beam((s*.55,h*.48,.86),(s*.91,h*.71,.05),.13,.10,'rim')
   box(s*.94,0,.056,.13,1.85,.119,'ink')
   box(s*.58,.07,1.456,.2,1.44,.079,'rust')
def extras():
 west();back();runway();detailing()
 from settlement import defence,courtyard,flight
 defence();courtyard();flight(drone)
 from portal import carve
 carve()
def landscape():
 import basin;basin.build()
 with part('Breakwater • forecourt','00 | Valley'):
  for s in [-1,1]:
   x=-8+s*14.2
   shape(x,-19,-.31,5.1,8.8,5.9,'crete',.74,dy=.63,sy=-1.24)
   box(x,-18.54,5.86,5.31,7.82,.58,'stone',.66)
   box(x,-18.54,6.23,4.97,7.28,.19,'rim',.52)
   for xx in [-1,1]:ribs(x+xx,-21.96,3.62,1.39,2.01,8)
   box(x,-22.38,4.99,4,.2,.39,'iron');bar(x,-22.53,4.99,1.77)
   for j in range(3):tube((x+(j-1)*.86,-18.98,6.26),(x+(j-1)*.86,-11.24,6.26),.31,'iron')
   for k in range(2):
    shape(-8+s*11.85,-19.58+3.46*k,1.45,.8,1.2,12.85,'shale',.14,dx=-s*.48,dy=.84)
def unit(kind,x,y,z,angle,n):
 # Independent static silhouettes for the scale study
 sizes={1:.92,2:1.04,3:.79,4:1.2,5:1.55}
 group='06 | T%d'%kind;title='T%d.%02d'%(kind,n)
 initial=n<=[0,2,0,1,0,6][kind]
 with local(x,y,z,angle,s=sizes[kind]):
  with part(title+' | plinth',group):
   cyl(0,0,.15,1.96,.31,'shale',12,1.88)
   cyl(0,0,.38,1.82,.17,'steel',16)
   cyl(0,0,.51,1.64,.15,'ink',20)
   cyl(0,0,.66,1.43,.2,'armor',20,1.29)
   ring(0,0,.55,1.66,.08,.063,'safety',24,.15*pi,.86*pi)
   for k in range(8):
    with local(a=k*pi/4):box(0,1.67,.43,.22,.21,.17,'iron',.041)
  with part(('' if initial else 'MaxOnly_')+title+' | silhouette',group):
   if kind==5:
    shape(0,.15,.68,3.69,3.09,1.46,'iron',.53,dy=.19,sx=-.31,sy=-.13)
    shape(0,.23,2.14,3.38,2.96,.43,'armor',.55,dy=.17,sx=-.59,sy=-.43)
    box(0,.74,2.69,1.65,1.32,.36,'rim',.24);box(0,.5,2.91,1.19,.86,.27,'shell',.11)
    bar(0,.035,2.87,.67,'amber')
    for s in [-1,1]:
     shape(s*1.52,-.26,.91,.86,2.82,1.36,'shell',.22,dy=.29,sx=-.11,sy=-.49)
     box(s*1.52,-1.52,1.36,.63,.17,.22,'rust')
     with local(s*.61,-1,1.62,rx=-.13):
      box(0,-.55,0,.81,1.54,.81,'rim',.11)
      tube((0,-.94,0),(0,-4.06,0),.21,'ink',10)
      tube((0,-.91,0),(0,-2.62,0),.321,'armor',10)
      tube((0,-3.56,0),(0,-4.11,0),.28,'iron',10)
      tube((0,-4.11,0),(0,-4.129,0),.16,'black',10)
    ribs(0,1.78,1.5,2.81,.87,5)
   else:
    shape(0,.14,.72,1.96,2.06,1.21,'rim',.25,dy=.12,sx=-.41,sy=-.29)
    box(0,.44,2.06,1.26,1.28,.43,'armor',.22)
    if kind==4:
     with local(0,0,1.83,rx=-.62):
      for s in [-1,1]:
       box(s*.87,0,0,1.44,2.59,1.24,'shell',.136);box(s*.87,-1.3,0,1.34,.19,1.07,'ink')
       for j in range(3):
        for k in [-1,1]:tube((s*.87+(j-1)*.39,-1.42,k*.24),(s*.87+(j-1)*.39,-1.47,k*.24),.135,'iron',8)
       box(s*.87,-.71,.66,1.42,.19,.09,'rust')
    elif kind==3:
     box(0,0,2.42,1.03,1.19,.73,'shell',.17);bar(0,-.6,2.41,.63,'amber')
     for s in [-1,1]:
      with local(s*1.15,0,1.72,rx=-.28):
       box(0,.09,0,1.06,2.52,1.28,'armor',.24);box(0,-.29,.69,.97,1.32,.19,'shell')
       for k in [-1,1]:
        tube((0,-1,k*.26),(0,-2.69,k*.26),.125,'rim',8)
        tube((0,-.98,k*.26),(0,-1.86,k*.26),.185,'iron',8)
       box(0,-1.18,.006,.56,.11,.13,'safety')
    else:
     for s in [-1,1]:
      shape(s*.94,0,.86,.59,1.95,1.35,'shell' if kind==2 else 'armor',.14,dy=.17,sy=-.43)
      box(s*.94,-.92,1.33,.43,.35,.19,'rust')
     if kind==1:
      for s in [-1,1]:
       tube((s*.33,0,1.73),(s*.33,-3.06,1.91),.144,'rim',8)
       tube((s*.33,-.52,1.76),(s*.33,-1.71,1.84),.21,'iron',8)
     if kind==2:
      tube((0,0,1.64),(0,-4.09,2.32),.153,'rim',8)
      tube((0,-.87,1.77),(0,-2.49,2.06),.259,'shell',8)
      tube((0,-3.78,2.27),(0,-4.14,2.33),.232,'iron',8)
     box(0,.18,2.36,.74,.94,.33,'iron',.1);bar(0,-.29,2.38,.49,'amber')
def ledge_places():
 from math import sqrt
 span=16.20
 def advance(x,y,v):return x+sqrt(span*span-(v-y)**2)
 w0=-56.46
 w1=advance(w0,-4.59,-8.91)
 w2=advance(w1,-8.91,-6.46)
 e0=16.95
 e1=advance(e0,-16.38,-16.52)
 e2=advance(e1,-16.52,-10.02)
 return [(w2,-6.46,13.484,.07),(e0,-16.38,10.184,-.14),
         (w1,-8.91,13.484,-.10),(e1,-16.52,10.184,.18),
         (w0,-4.59,13.484,-.38),(e2,-10.02,10.184,.54)]
def models():
 import skirts,lanterns
 lanterns.build()
 data={
  1:skirts.places(),
  2:lanterns.portal,
  3:lanterns.high,
  4:[(-5.0,27.35,25.64,0),(-.13,27.35,25.64,.08),(-9.87,27.35,25.64,-.08),(11.74,28.27,25.64,.01),(6.87,28.27,25.64,-.06),(16.61,28.27,25.64,.11)],
  5:ledge_places()}
 for kind in data:
  for i,row in enumerate(data[kind]):unit(kind,*row,i+1)
 with open('mounts.json','w') as f:json.dump(data,f)
def cable(p,q,dip,r=.027):
 a,b=Vector(p),Vector(q);v=a
 for i in range(1,21):
  t=i/20;w=a.lerp(b,t)-Vector((0,0,4*t*(1-t)*dip))
  tube(v,w,r,'ink',5);v=w
def detailing():
 with part('Line poles • overhead service','07 | Plant'):
  groups=[[(-62,-1.5,13.49,10.93),(-48.4,-11.38,13.49,10.03),(-17.4,-9.39,18.54,5.76)],[(1.36,-9.39,18.54,4.82),(11.79,-18.45,10.21,9.21),(23.56,-21.04,10.21,8.44)],[(39.15,-19.41,10.22,7.13),(44.87,-16.82,10.21,8.48),(58.87,-6.89,10.21,9.14)]]
  for group in groups:
   for x,y,z,h in group:
    cyl(x,y,z+.035,.38,.16,'iron',12)
    cyl(x,y,z+h*.5,.135,h,'iron',8,.085);cyl(x,y,z+1,.26,2,'armor',8,.175);box(x,y,z+h-.21,.19,1.98,.16,'shell')
    cyl(x,y,z+h+.13,.097,.21,'amber',8)
    for s in [-1,1]:cyl(x,y+s*.68,z+h-.08,.103,.25,'ink',8)
    with local(x,y,z+h-.97,rx=.42):
     box(0,-.52,0,.98,.85,.58,'rim',.074);box(0,-.94,0,.81,.062,.38,'white')
   for p,q in zip(group,group[1:]):
    for s in [-1,1]:
     x,y,z,h=p;u,v,b,l=q
     cable((x,y+s*.68,z+h),(u,v+s*.68,b+l),1.69+s*.24,.029)
 with part('Shell • maintenance and markings','07 | Plant'):
  for x,y,z,_ in ledge_places():
   d=3.40
   ring(x,y,z+.03,d,.098,.048,'safety',48)
   for j in range(24):
    with local(x,y,z+.04,j*tau/24):box(0,d-.13,0,.16,.29,.04,'light')
  for s in [-1,1]:
   with local(-8,0):
    for j in range(6):
     shape(10.47*s,-27.09+1.098*j,.51+2.75*j,1.06,.17,2.62,'shale' if j%3 else 'crete',.07,dy=1.044)
     box(10.48*s,-27.19+j*1.1,.78+j*2.75,.41,.13,.16,'iron')
    for j in range(4):
     box(6.7*s,-22.76+j*.4,3.24+j*.88,.64,1,.145,'safety')
    bar(9.68*s,-20.76,16.76,1.21,'white')
    box(9.47*s,-18.19,16.07,1.94,4.51,.27,'iron',.16)
    box(9.47*s,-18.19,15.77,1.8,4.21,.31,'rim')
    for j in range(3):
     box(7.84*s,-11.12+j*2.65,18.54,3.11,.045,.02,'iron')
  for x in [9,40]:
   for k in range(4):
    y=-6.66+k*.67;tube((x,y,13.58),(x,y,20.78),.17,'iron')
    tube((x,y,20.78),(x+(-1 if x>20 else 1)*5,y,24.41),.17,'armor')
 with part('Observation • strike lighting',bridge):
  for xx in [16.4,31.6]:
   for k in range(3):
    box(xx,-11.32,19.73+k*.24,1.36,.37,.11,'iron')
  for x in [10.5,37.5]:
   with local(x,0,0):
    for k in range(4):
     box(0,-.32+1.79*k,36.89,1.47,1.53,.67,'armor',.165)
     box(0,-.32+1.79*k,37.28,1.55,1.54,.22,'shell',.11)
     cyl(0,-.32+1.79*k,37.42,.51,.12,'ink',12)
  for h in range(2):
   box(25,-16.23,31.47+h*.1,8.22,.14,.12,'rim')
  for k in range(11):
   x=42.2+1.71*k
   box(x,-7.96,30.77,.063,.41,.52,'iron')
   if k%3==0:bar(x,-8.15,30.73,.97,'honey')
 with part('Cliff ties • flanking sheds',deck):
  for x,y,z,w in [(-60,29.2,13.5,8.),(-27,28.42,20.38,4.09)]:
   shape(x,y,z,w,7.92,4.87,'shale',.44,dy=.6,sx=-.92)
   box(x,y+.51,z+4.9,w+.21,8.74,.35,'stone',.38)
   ribs(x,y-3.63,z+2.16,w*.71,2.94,11)
   for s in [-1,1]:bar(x+s*w*.31,y-3.91,z+4.18,1.1,'honey')
  for x,y,z in [(-59,11.3,18.48),(-44.7,6.22,13.5),(40.8,12,13.5)]:
   for k in range(3):
    tube((x+.48*k,y,z+.75),(x+.48*k,y+16,z+.75),.18,'iron' if k!=1 else 'rust')
    for j in range(4):box(x+.48*k,y+4.42*j,z+.34,.33,.31,.72,'shale')
