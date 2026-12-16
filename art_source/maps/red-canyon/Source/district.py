"""Rear district · tank farm. Import after kit.init()."""
from kit import *

district_group='11 | Freight district'
def unit_at(name):return part(name,district_group)
def road(x,y,w,d):
 box(x,y,.021,w,d,.076,'soot')
 for s in (-1,1):
  box(x,y+s*(d*.5-.26),.072,w,.095,.03,'light')
 for i in range(-int(w/10),int(w/10)+1):box(x+i*5,y,.074,2.4,.118,.023,'safety')
def fabric():
 with unit_at('Freight • retaining walls'):
  box(152.5,43,-2.62,97,74,4.76,'shale')
  box(152.5,43,-.25,97,74,.5,'crete')
  for x in range(108,200,6):box(x,43,.004,.045,74,.02,'soot')
  for y in range(10,78,6):box(152.5,y,.004,97,.045,.02,'soot')
  for x,w,y,z in [(128,48,6.32,4.7),(187,28,6.32,3.8),(152.5,97,79.8,4.1)]:
   box(x,y,z/2-2.5,w,2.2,5+z,'shale',.28)
   box(x,y,z-.32,w,2.7,.64,'stone',.38)
   n=round(w/8)
   for i in range(n):
    xx=x-w/2+(i+.5)*(w/n)
    box(xx,y-1.11,z*.5-1.1,w/n-.21,.19,z+1,'crete')
    shape(xx-w*.5/n,y-1.3,-4.8,1.3,1.92,z+4.8,'stone',.18,dy=.48,sy=-.83)
    box(xx,y-1.3,z-1.21,w/n*.8,.26,.38,'rim')
    if i%2==0:bar(xx,y-1.37,z-1.21,1.9)
   rail((x-w*.5,y,z),(x+w*.5,y,z))
  for x,y,d in [(104.63,19.37,26.74),(104.63,62.12,35.76),(200,43,73.6)]:
   shape(x,y,-4.8,2,d,8.38,'shale',.24,sx=-.45)
   box(x,y,3.63,2.13,d,.52,'stone',.23)
   for i in range(round(d/8)):box(x,y-d/2+3.68+8*i,1.72,2.88,1.21,4.32,'crete',.19)
  box(102.5,39,-2.5,3.2,13,5,'shale')
 with unit_at('Freight • hardstand'):
  for y,d in [(20,4.74),(39,7.36),(59.5,5.61)]:
   road(152.8,y,92.89,d)
  for x,w,y,d in [(162.5,7.5,41,62),(135.5,4.3,46.6,56),(184,3.1,39,42)]:
   box(x,y,.061,w,d,.049,'soot')
   for j in range(int(d/4)):
    yy=y-d*.5+2+4*j
    if min(abs(yy-h) for h in [20,39,59.5])<3.6:continue
    for s in (-1,1):box(x+s*(w*.5-.15),yy,.103,.108,3.94,.014,'light')
    if x==162.5:box(x,yy,.101,.14,1.81,.024,'safety')
  for x in [110,122,142,146,153,172,194]:
   for i in range(4):box(x+i*.55,36.73,.086,.36,1.46,.025,'ceramic')
  for x,y in [(106.92,35),(131.78,34.8),(153.6,43),(167.91,34.8),(197.41,44.1),(152.15,63.4),(133,63.75),(181.6,63.33),(178.1,17.1)]:
   cyl(x,y,.61,.27,1.18,'armor',8,.2)
   cyl(x,y,4.18,.108,8.36,'iron',8,.07)
   for s in [-1,1]:
    beam((x,y,7.8),(x+s*1.14,y,8.39),.104,.104,'iron')
    box(x+s*1.16,y,8.27,.68,.91,.24,'ink',.11)
    box(x+s*1.16,y,8.13,.53,.73,.081,'white')

def portal():
 with unit_at('FreightGate'),local(162.5,5):
  box(0,3.87,2.89,21,6.55,15.78,'shale',.91)
  box(0,1,5.31,15.61,1.63,11.67,'ink',.62)
  box(0,1,-2.11,18,3.5,4.22,'shale')
  for s in [-1,1]:
   shape(8.99*s,2.64,-4.93,4.9,8.21,15.55,'stone',.46,dx=-.43*s,dy=.98,sx=-1.92,sy=-1.63)
   shape(8.73*s,-1.34,-3.93,1.09,.39,14.22,'rust',.14,dx=-.33*s,dy=1.65)
   box(3.21*s,.16,4.62,6.31,.53,9.24,'iron')
   for j in range(6):
    box(3.21*s,-.14,1.03+j*1.32,5.73,.15,1.22,'armor')
    box(3.21*s,-.24,.57+j*1.32,4.73,.09,.13,'rim')
   box(6.53*s,-.15,4.69,.55,.72,9.3,'rim')
   box(6.46*s,-.58,4.83,.21,.12,3.2,'honey')
   box(1.34*s,-.42,4.18,2.4,.36,2.68,'rim',.24)
   bar(1.35*s,-.64,4.24,2.01,'red')
   beam((1.17*s,-.36,5.12),(5.96*s,-.36,7.54),.28,.32,'shell')
   beam((1.17*s,-.36,3.13),(5.96*s,-.36,.62),.28,.32,'shell')
  box(0,.63,9.41,15,2.52,1.13,'rim')
  for i in (-4.65,0,4.65):bar(i,-.61,9.33,2.27,'lit')
  shape(0,3.93,9.87,21,7.44,2.92,'crete',.82,dy=-.64,sx=1.1,sy=.47)
  box(0,3.33,12.88,22.17,8.37,.55,'shell',.78)
  with local(0,-.8,11.43,rx=.28):
   box(0,.06,0,12.9,.4,1.78,'iron')
  for s in (-1,1):
   box(s*8.15,-.21,11.51,2.92,.88,1.86,'shale',.2)
   ribs(8.15*s,-.65,11.51,2.16,1.35,5)
   roofplant(8.77*s,3.77,13.16,2.13,3.11,1.54)
   box(6.6*s,8.21,4.49,.42,.33,9.03,'rim')
  rail((-10.04,-.43,13.15),(10.04,-.43,13.15))
  box(0,7.06,5.56,14.21,.46,10.92,'iron')
  for s in (-1,1):
   box(3.1*s,7.39,4.21,6.04,.23,8.27,'armor')
   bar(3.07*s,7.73,9.21,2.8,'red')
   for i in range(4):box(3.1*s,7.54,1.38+1.79*i,5.95,.14,.12,'rim')
 with unit_at('Maintenance • sealed passage'),local(101,39,0,pi/2):
  shape(0,.28,-1.9,15.11,6.88,9.43,'stone',.44,dy=.33,sx=-1.76)
  box(0,-2.89,3.11,9.74,.94,6.13,'ink')
  for s in (-1,1):
   box(2.2*s,-3.43,2.76,4.29,.29,5.5,'armor')
   beam((.29*s,-3.6,.6),(4.1*s,-3.6,4.94),.29,.28,'iron')
   bar(s*2.39,-3.43,5.82,2.73,'red')
  box(0,-1.89,7.66,13.73,3.34,.53,'shell',.26)

def hangar(i,x,y,w,d,h):
 with unit_at('Hangar_%02d'%i),local(x,y,0,pi if i<6 else 0):
  a=w/2;b=d/2;sh=h*.72
  cladding=('stone','shell','shale','stone','armor','shell','stone','shale','light')[i-1]
  section([(-a,0),(a,0),(a,sh),(a*.69,h*.96),(a*.36,h),(-a*.36,h),(-a*.69,h*.96),(-a,sh)],-b,b,cladding)
  box(0,0,.33,w+.36,d+.3,.71,'shale',.26)
  box(0,-b-.14,sh*.5,w*.77,.82,sh+.13,'rim',.23)
  for s in (-1,1):
   box(s*a*.348,-b-.61,sh*.459,a*.68,.21,sh*.92,'iron')
   for k in range(5):box(s*a*.347,-b-.73,(k+.5)*sh*.18,a*.64,.09,sh*.146,'armor')
   shape(s*a*.847,-b-.24,0,.88,1.43,sh+.47,'crete',.12,dy=.22)
   box(s*a*.845,-b-.72,sh*.78,.64,.57,.45,'rust')
   bar(s*a*.49,-b-.61,sh+.23,1.67)
   for j in range(5):
    yy=(j-2)*(d-.55)/4
    box(s*(a+.022),yy,sh*.5,.34,.34,sh,'iron')
    beam((s*a,yy,sh-.02),(s*a*.671,yy,h*.989),.29,.32,'iron')
    beam((s*a*.671,yy,h*.989),(0,yy,h+.21),.28,.28,'armor')
   box(s*a*.36,0,h*.99,.28,d-.31,.26,'rust' if i%2 else 'armor')
  box(0,-b-.43,sh+.39,w*.52,1.08,.46,'shell',.13)
  box(0,-b-.06,h*.857,3.34,.32,h*.176,'rust')
  box(0,0,h+.25,w*.42,d*.92,.29,'rim',.31)
  for j in range(7):
   box(0,d*(j-3)*.126,h+.41,w*.396,d*.102,.1,'blueglass' if i in (1,4,6,9) else 'armor')
  if i%3==0:
   for j in (-1,1):ribs(a*j*.36,b+.28,h*.4,a*.59,h*.32,5)
  for s in (-1,1):
   box(0,b+.1,h*.61,w*.69,.18,.77,'iron')
   box(s*a*.33,b+.27,h*.61,w*.28,.14,.34,'blueglass')
   for j in range(5):box(s*a*.69,-b-1.37,sh*.044+j*.22,.15,.15,.19,'safety' if j%2==0 else 'iron')

def garage(i,x):
 with unit_at('Garage_%02d'%i),local(x,12.61,0,pi):
  h=4.19 if i in [3,4,9,10] else 3.65
  box(0,0,h/2,5.04,6.46,h,'shale',.25)
  box(0,0,h+.09,5.26,6.74,.35,'stone',.17)
  box(0,0,h+.29,4.57,5.88,.18,'armor',.12)
  box(0,-3.23,1.51,4.14,.42,3.05,'rim')
  for j in range(5):box(0,-3.47,.31+j*.53,3.74,.068,.47,'iron')
  box(0,-3.59,h-.32,4.94,.83,.47,'rust' if i<7 else 'olive')
  bar(0,-3.95,h-.52,1.66)
  box(.52,0,h+.67,2.47,2,.61,'shell',.12)
  for k in range(5):box(.52,-.65+k*.32,h+1.01,2.07,.17,.11,'ink')
def tank(i,x,y,h):
 with unit_at('Reservoir_%02d'%i),local(x,y):
  cyl(0,0,.32,3.39,.68,'shale',20,3.12)
  cyl(0,0,h/2,2.91,h,'steel',24)
  cyl(0,0,h+.29,3.04,.71,'light',24,2.03)
  cyl(0,0,h+.72,1.97,.25,'armor',20)
  cyl(0,0,h+1.03,.82,.39,'rim',16,.66)
  for z in [1.01,h*.48,h-.21]:cyl(0,0,z,2.992,.197,'iron',24)
  cyl(0,0,h-.91,2.949,.8,'rust' if i<7 else 'olive',24)
  tube((0,-2.59,2.71),(0,-5.24,2.71),.268,'armor',8)
  for j in (-1,1):box(1.94+j*.28,-2.35,h/2,.081,.11,h,'rim')
  for k in range(ceil(h/.55)):box(1.94,-2.35,k*.55+.33,.63,.1,.078,'iron')
def apron():
 with unit_at('FreightApron'),local(175.2,49.76):
  box(0,0,.048,15.63,13.29,.14,'iron',.59)
  box(0,0,.137,14.94,12.67,.08,'armor',.78)
  ring(0,0,.19,4.59,.18,.025,'safety',32)
  for i in range(4):
   with local(a=i*tau/4):box(0,4.38,.21,.64,1.31,.023,'ceramic')
  for s in (-1,1):
   box(s*6.53,0,.25,.49,12.67,.31,'rim')
   box(s*6.53,0,.41,.13,12.28,.09,'steel')
   box(s*6.53,2.68,.64,.96,4.12,.47,'iron')
   for k in (-1,1):beam((6.53*s,2.68+k*1.77,.8),(6.53*s,2.68+k*.33,8.84),.63,.67,'rust')
   box(6.53*s,2.68,8.93,1.57,2.64,1.11,'iron',.19)
   for k in (-1,1):cyl(6.53*s,k*6.18,.55,.089,.29,'amber',8)
  for y in (1.81,3.55):
   box(0,y,9.64,15.23,.54,1.12,'rust')
   box(0,y,10.22,15.48,.61,.16,'shell')
  box(-2.87,2.68,9.93,2.33,2.69,1.2,'iron',.22)
  for s in (-1,1):tube((-2.87+s*.72,2.68,9.89),(-2.87+s*.72,2.68,5.11),.073,'rim')
  box(-2.87,2.68,5.1,2.54,1.16,.41,'safety')
  bar(0,1.36,9.61,2.34)
  for j in range(9):box(j*1.23-5, -5.73,.216,.74,.24,.046,'safety')
def build():
 with local(-152.50,60,3):
  fabric();portal()
  for i,(x,y,w,d,h) in enumerate([(112.27,28.76,11.34,9.65,7.21),(125.31,28.55,11.55,9.22,6.66),(146.23,28.87,15.18,9.61,8.44),(174.48,28.85,13.85,9.71,7.22),(191.56,28.18,12.14,8.55,6.67),(113.08,49.95,12.41,10.04,8.91),(126.12,49.49,10.49,9.15,7.1),(146.85,50.2,15.68,10.57,9.16),(191.62,49.36,12.96,9.12,7.48)]):
   hangar(i+1,x,y,w,d,h)
  for j,x in enumerate((112.63,126.04,137.65,148.98,177.18,191.78)):
   for k in [0,1]:garage(2*j+k+1,x+(k-.5)*5.25)
  for group,(x,y,z) in enumerate([(119,70.54,10.02),(148.62,71.22,7.62),(184.21,70.12,9.22)]):
   for j in range(3):tank(group*3+j+1,x+(j-1)*7.4,y,z)
   with unit_at('Header %02d'%(group+1)),local(x,y):
    for k in range(5):box((k-2)*4.3,-5.24,1.24,.41,.7,2.5,'shale')
    tube((-9.57,-5.24,2.71),(9.57,-5.24,2.71),.354,'iron',10)
    for k in (-1,1):
     tube((k*9.39,-5.24,2.71),(k*9.39,-5.24,0),.34,'iron',8)
     cyl(k*9.39,-5.24,1.83,.378,.21,'rust',10)
  apron()
  with unit_at('Radio links'):
   mast(163.52,77.04,0,15,.97)
   mast(108.14,58.03,0,12,.76)
