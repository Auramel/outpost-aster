"""Lower towers, two bridge wings and a shared portal roof for the architectural study."""
from kit import *
roof='05 | Observatory and uplinks'
deck='02 | Terraced yards'
# Common portal roof, directly on the structural slab.
portal=[(-8+s*6.86,-14.01,18.525,0.) for s in (0,-1,1)]
high=[(-25.05,7.21,39.65,-.17),(11.77,-8.07,41.65,-.25),(-54.,7.76,44.35,-.43),(-4.9,36.73,42.85,-.15),(36.23,-8.07,41.65,.24),(56.,28.08,43.25,.44)]
bases=[(23.7,3.54),(36.55,3.02),(23.7,4.23),(25.64,3.86),(36.55,3.02),(24.31,4.09)]

def gate():
 with part('Portal • deck inlays',deck):
  for x,y,z,a in portal:
   with local(x,y,z):
    ring(0,0,.012,2.39,.082,.026,'safety',48)
    for j in range(16):
     with local(a=tau*j/16):box(0,2.257,.018,.114,.211,.028,'light')
    for s in [-1,1]:
     box(s*2.75,.11,.015,.091,5.68,.027,'rim')
     box(s*2.75,-1.96,.034,.062,.61,.024,'honey')
    for j in (-1,1):box(0,2.89*j,.011,4.68,.094,.021,'rim')
  for s in (-1,1):
   box(-8+s*4.86,-8.37,18.531,9.62,.054,.021,'rim')
   for j in [-1,1]:
    box(-8+s*6.87,-8.44+j*.37,18.548,2.34,.46,.042,'iron',.102)
    for k in range(7):
     box(-8+s*6.87+(k-3)*.286,-8.44+j*.37,18.575,.107,.319,.025,'rim')

def winglet(x,y,z,angle,b,r,i):
 # Shallow octagonal collars sit flush with the forward roof slab.
 h=z-b
 with local(x,y,b):
  with part('Crown %02d • drum'%i,roof,.035):
   box(0,0,.24,7.76,7.41,.56,'rim',1.72)
   shape(0,0,.46,7.67,7.42,1.49,'stone',1.56,sx=-1.52,sy=-1.58)
   box(0,0,1.86,6.38,6.1,.38,'iron',1.29)
   shape(0,0,1.98,6.5,6.27,.68,'shale',1.41,sx=1.46,sy=1.3)
   box(0,0,h-2.37,8.07,7.72,.24,'shell',1.63)
   box(0,0,h-1.6,7.44,7.03,1.46,'ink',1.6)
   box(0,0,h-.84,8.11,7.75,.39,'stone',1.54)
   box(0,0,h-.53,7.69,7.36,.31,'rim',1.44)
   cyl(0,0,h-.207,3.87,.414,'armor',16,None,pi/16)
  with part('Crown %02d • galleries'%i,roof):
   for k in range(4):
    with local(a=k*pi/2):
     d=3.52 if k%2==0 else 3.73
     for j in [-1,0,1]:
      box(1.12*j,-d,h-1.62,1.02,.105,.76,'blueglass')
      box(1.12*j,-d-.059,h-1.54,.97,.043,.125,'honey' if j else 'lit')
     for s in [-1,1]:
      box(s*1.94,-d+.035,h-1.62,.24,.31,1.30,'armor')
      box(s*1.94,-d-.127,h-1.62,.105,.06,.65,'rust')
      shape(s*1.69,-d-.11,.28,.49,.59,1.67,'iron',.056,dy=.63)
     ribs(0,-d-.055,1.02,2.38,.58,4)
     box(0,-d-.228,.54,2.91,.54,.24,'shale',.07)
     cyl(0,-3.39,h+.067,.11,.14,'amber',10)
   ring(0,0,h+.062,3.45,.17,.126,'shell',32)
   ring(0,0,h+.012,2.14,.073,.026,'safety',32)

def beacon(x,y,z,angle,b,r,i):
 if i in (1,4):return winglet(x,y,z,angle,b,r,i)
 h=z-b
 with local(x,y,b):
  n=8 if i in (0,1,4,5) else 16
  a=pi/n
  with part('Crown %02d • drum'%i,roof,.036):
   cyl(0,0,.49,r*1.06,1.04,'iron',n,r*1.017,a)
   cyl(0,0,(h-5.49)/2,r*.985,h-5.49,'shale',n,r*.755,a)
   cyl(0,0,h-5.81,r*.95,.68,'shell',n,r*.94,a)
   cyl(0,0,h-5.21,r*.79,1.31,'rim',n)
   cyl(0,0,h-4.01,r*.82,1.47,'crete',n,r*1.172,a)
   cyl(0,0,h-3.23,r*1.183,.31,'steel',n,None,a)
   cyl(0,0,h-2.17,r,1.91,'glass',16,None,pi/16)
   cyl(0,0,h-1.1,r*1.25,.67,'stone',n,r*1.16,a)
   cyl(0,0,h-.64,r*1.177,.291,'rim',n,None,a)
   cyl(0,0,h-.25,r*1.205,.50,'armor',n,None,a)
   for j in range(4):
    with local(a=j*pi/2):
     shape(0,-r*.795,.01,r*.81,r*.541,h-5.82,'stone' if j%2==0 else 'crete',.23,dy=r*.219,sx=-.51,sy=-.163)
     alpha=(r*.219+.0815)/(h-5.82)
     shape(0,-r*1.0655+alpha*1.12,1.12,.66,.155,h-7.18,'iron',.036,dy=alpha*(h-7.18))
     shape(0,-r*1.0655+alpha*(h-9.17)-.074,h-9.17,.34,.098,2.26,'rust',.022,dy=alpha*2.26)
     shape(0,-r*.812,h-5.68,.78,1.13,2.33,'armor',.19,dy=-r*.229)
   m=(h-6)*.43
   cyl(0,0,m,r*1.052,.89,'iron',n,r*1.064,a)
   cyl(0,0,m+.58,r*1.086,.26,'shell',n,None,a)
   cyl(0,0,m-.57,r*1.086,.32,'crete',n,None,a)
  with part('Crown %02d • galleries'%i,roof):
   # Break the longer elevations into accessible storeys and root the taller shafts in their roofs.
   m=(h-6)*.43
   hexagonal= i in [2,5]
   for k in (-1,1):
    with local(a=k*pi/2):
     shape(0,-r*.985,.08,r*1.38,(1.27 if i==0 else 2.55),m-.36,'crete' if hexagonal else 'shale',.28,dy=.73,sx=-1.24,sy=-.73)
     shape(0,-r*.955-(.61 if i==0 else 1.18),.38,r*.39,.53,m-.99,'iron',.09,dy=1.054)
     shape(0,-r*.955-(.61 if i==0 else 1.18)-.247,.38,r*.18,.12,m-.99,'rust' if i in (0,5) else 'steel',dy=1.054)
   if hexagonal:
    # Wide, chamfered mezzanine at the flank towers.
    shape(0,.24,m-.41,r*2.05,r*2.04,2.66,'shale',1.8,sx=2.06,sy=1.71)
    box(0,.24,m+2.35,r*2.05+2.46,r*2.04+2.08,.42,'shell',1.82)
    box(0,.24,m+3.1,r*2.05+1.57,r*2.04+1.44,1.19,'rim',1.83)
    for k in range(4):
     with local(0,.24,a=k*pi*.5):
      slit(0,-r-1.0,m+3.13,5.51,.44,5)
    box(0,.24,m+3.93,r*2.05+2.73,r*2.04+2.31,.53,'stone',1.9)
    box(0,.24,m+4.31,r*2.05+2.98,r*2.04+2.38,.22,'iron',1.88)
    rail((-3,-r-.61,m+4.42),(3,-r-.61,m+4.42),.94)
    for k in (-1,1):
     with local(0,.24,a=k*pi*.5):
      rail((-3,-r-.79,m+4.42),(3,-r-.79,m+4.42),.86)
    for k in (-1,1):
     shape(k*2.09,-r*.611,0,1.18,4.27,m+1.82,'stone',.13,dy=.22,sx=-.37,sy=-1.21)
     box(k*2.09,-r*.61-2.082,1.66,.47,.42,2.89,'iron')
   else:
    cyl(0,0,m+.27,r*1.197,.48,'iron',16)
    cyl(0,0,m+.628,r*1.21,.31,'shell',16)
    for j in range(12):
     t,u=j*pi/6,(j+1)*pi/6
     rail((r*1.155*cos(t),r*1.155*sin(t),m+.79),(r*1.155*cos(u),r*1.155*sin(u),m+.79),.91)
    for k in (-1,1):
     shape(k*r*.51,-r*.71,m+1.46,1.24,1.33,h-7.38-m,'armor',.124,dx=-k*.19,dy=.42)
   if i in (0,3):
    for side in (-1,1):
     with local(a=side*pi/2):
      box(0,-r*.984,h-3.49,3.54,2.26,.55,'shale',.23)
      shape(0,-r*1.03,h-3.2,2.97,1.63,2.44,'armor',.28,dy=-.16)
      ribs(0,-r*1.03-1.,h-2.,2.34,1.39,5)
   if i in (2,3,5):
    # Stub aerials and marker lights.
    for side in (-1,1):
     X=side*r*.818
     cyl(X,.97,h+.3,.23,.7,'rim',8)
     cyl(X,.97,h+1.2,.054,2.35,'armor',8)
     cyl(X,.97,h+2.34,.075,.138,'red',8)
  with part('Crown %02d • glazed gallery'%i,roof):
   for j in range(16):
    with local(a=j*pi/8):
     box(-r*.193,-r*.984,h-2.17,.13,.224,1.94,'rim')
     if j%4!=3:
      box(0,-r*.986,h-2.02,r*.291,.128,.378,('lit' if (j+i)%3 else 'honey') if (i+j*3)%7>=2 else 'blueglass')
      box(0,-r*1.017,h-2.38,r*.36,.16,.119,'iron')
   ring(0,0,h+.199,r*1.106,.227,.398,'shell',32)
   for j in range(4):
    with local(a=j*pi/2):
     cyl(0,-r*1.075,h+.46,.122,.18,'amber',8)
     box(0,-r*.77,h+.052,.92,.78,.115,'iron')
   for j in (-1,1):
    with local(a=j*pi/4):
     for k in (-1,1):tube((k*.223,-r*.966,1.34),(k*.223,-r*.752,h-5.69),.109,'steel' if k<0 else 'rust')
     for zz in [4.1,8.7]:
      box(0,-r*.864,zz,.89,.98,.199,'iron')
   door(0,-r*1.064,.01,1.35,2.24)
   box(0,r*.78,h+.063,1.63,1.34,.126,'rim',.153)
   box(0,r*.78,h+.14,1.37,1.11,.042,'shell',.12)

def build():
 gate()
 for i,(pt,dimensions) in enumerate(zip(high,bases)):beacon(*pt,*dimensions,i)
