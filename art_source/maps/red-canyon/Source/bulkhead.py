"""North revetment. Continuous crown walk and three raised service galleries."""
from kit import *

group='12 | Bulkhead • north gallery'
walk=32.4
# End coordinates, number of casting bays and toe offset of the five pours.
runs=[(-81,-57,2,.29),(-57,-18,3,.04),(-18,10,2,.68),(10,52,3,.22),(52,81,2,.41)]

def facing(w,i,delta):
 # Co-planar tilt for inset fascia, joints and recessed clerestory.
 depth=8.31+delta
 angle=atan((depth-3.18)/34)
 with local(0,-depth,-4,rx=-angle):
  box(0,-.124,17.04,w-.15,.37,33.84,'crete' if i%4!=3 else 'shale',.07)
  for s in (-1,1):
   box(s*(w*.5-1.6),-.341,17.1,.124,.095,31.12,'soot')
  for level in (10,21.5,30.23):
   box(0,-.343,level,w-3.25,.078,.073,'soot')
  box(0,-.389,6.42,w-2.37,.25,2.1,'shale')
  if i%3==1:
   for s in (-1,1):
    for j in range(2):
     x=s*(w*.5-2.1-j*.52)
     box(x,-.417,15.2,.39,.27,20.68,'rust' if j==0 else 'stone')
   ribs(0,-.41,23.94,w-5.67,2.06,5)
  elif i%3==2:
   box(0,-.35,16.25,w-4.16,.19,7.88,'stone')
   box(0,-.47,17.56,w-4.51,.13,.213,'iron')
   for k in (-1,1):
    box(k*1.35,-.49,18.3,1.92,.17,.71,'shale')
  else:
   box(.64,-.37,20.59,w-5.3,.16,17.65,'stone')
   box(.64,-.47,13.04,w-5.3,.08,.23,'iron')
   box(-w*.5+2,-.402,23.73,.46,.21,12.44,'rust')
  if i%3!=1:
   box(0,-.395,28.22,w-3.06,.23,1.53,'iron')
   box(0,-.542,28.19,w-3.39,.093,.956,'ink')
   for j in range(3):
    box((j-1)*2.36,-.608,28.25,2.14,.074,.285,'honey' if (j+i)%4 else 'glass')
   box(0,-.66,28.91,w-3.11,.82,.22,'shale')
  box(0,-.45,32.01,w-2.38,.36,1.84,'armor')
  box(0,-.66,31.67,w-3.03,.15,.23,'rim')

def bank(x0,x1,n,delta,offset):
 w=(x1-x0)/n
 with part('Batter • %02d'%offset,group):
  shape((x0+x1)/2,0,-4,x1-x0,16.62+2*delta,34,'soot',sy=-10.26-2*delta)
  for i in range(n):
   x=x0+(i+.5)*w
   for k in (0,pi):
    with local(x,0,0,k):facing(w,offset+i,delta)
  for i in range(1,n):
   x=x0+i*w
   shape(x,0,-4,2.75,19.86,33,'stone',.38,sx=-.81,sy=-11.01)
   box(x,0,29.61,2.21,9.21,2.51,'shale',.27)
   for a in (0,pi):
    with local(x,0,0,a):
     shape(0,-9.86,-4,1.08,.41,30.85,'shale',.07,dy=5.06,sx=-.37)
     box(0,-4.59,29.46,1.52,.46,1.47,'iron')
     bar(0,-4.81,29.66,.86)

def spine(x,index):
 with local(x,0):
  with part('Thrust block • %02d'%index,group):
   shape(0,0,-4,6.62,21.10,34.87,'stone',.74,sx=-2.18,sy=-8.19)
   shape(0,0,29.84,4.52,12.84,2.42,'iron',.59,sy=.84,sx=.57)
   box(0,0,31.895,5.17,13.89,.92,'light',.75)
   for a in (0,pi):
    with local(a=a):
     shape(0,-10.51,-4,2.86,.47,33.96,'shale',.16,dy=3.99,sx=-.96)
     for s in (-1,1):shape(s*1.22,-10.626,-4,.315,.30,33.96,'rust',.11,dx=-s*.49,dy=3.99)
     box(0,-6.8,31,2.56,.36,.83,'rim',.13)
     bar(0,-6.95,30.94,1.58)
     box(0,-5.51,32.78,4.21,.833,.76,'stone',.12)
     box(0,-5.53,33.24,2.29,.82,.24,'iron')
     cyl(0,-5.53,33.84,.113,1.16,'iron',8)
     cyl(0,-5.53,34.43,.152,.28,'amber',8)

def hood(x,w,height):
 # A covered bridge above an unobstructed central catwalk.
 with part('Ventilation crown • %03d'%int(x),group),local(x,0,walk):
  box(0,0,height-.41,w,9.69,.82,'stone',.87)
  box(0,0,height+.046,w-.5,9.16,.106,'armor',.81)
  for a in (0,pi):
   with local(a=a):
    shape(0,-3.02,0,w-2.64,1.6,height-1.31,'shale',.4,dy=-.46,sx=1.08,sy=.39)
    box(0,-3.79,height-1.41,w-1.25,1.48,1.11,'rim',.19)
    for i in (-1,0,1):
     xx=i*(w-3)/3
     box(xx,-4.57,height-1.39,(w-4.1)/3,.145,.42,'blueglass')
     if i:box(xx,-4.68,height-1.49,(w-5)/3,.09,.13,'lit')
    for s in (-1,1):
     shape(s*(w/2-2.32),-3.65,0,1.74,1.22,height-1.96,'stone',.21,dy=-.49)
     box(s*(w/2-2.29),-4.24,height-.443,.31,1.24,.87,'vermilion')
    ribs(0,-4.04,(height-1.91)*.54,w-7.18,(height-1.91)*.61,4)
  for k in (-1,1):
   box(k*(w*.5-1.46),0,height+.22,1.14,6.51,.42,'iron',.18)
   box(k*(w*.5-1.46),0,height+.46,1.19,6.6,.12,'shell')
   for j in range(4):box(k*(w*.5-1.46),1.2*(j-1.5),height+.53,.82,.91,.05,'rim')

def build():
 with local(0,54.65):
  i=0
  for x0,x1,num,delta in runs:
   bank(x0,x1,num,delta,i)
   i+=num
  for i,x in enumerate((-57,-18,10,52)):spine(x,i+1)
  with part('Crown • catwalk',group):
   box(0,0,30.48,162,7.76,1.27,'iron')
   box(0,0,31.51,162,8.75,1.21,'shale')
   box(0,0,32.21,162,9.18,.38,'stone')
   box(0,0,32.406,162,3.8,.042,'armor')
   for a in (0,pi):
    with local(a=a):
     box(0,-1.62,32.44,162,.118,.043,'safety')
     for x0,x1,_,__ in runs:
      rail((x0+.055,-4.36,walk),(x1-.055,-4.36,walk),1.07)
      box((x0+x1)/2,-4.36,31.67,x1-x0-.53,.31,.23,'stone')
      for j in (-1,1):bar((x0+x1)/2+j*(.30*(x1-x0)),-4.4,31.3,2.83)
  hood(-41,20,5.74)
  hood(-3,12,4.36)
  hood(43,15,4.94)
