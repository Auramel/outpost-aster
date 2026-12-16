"""One fixed layout shared by both inspection states. Coordinates in metres, Z up."""
from kit import *
Ops='04 | The prow • operations'
Wall='12 | Outer line'
Fleet='13 | Roof • local fleet'
Yard='14 | Court • services'
def desk():
 with part('Bridge_ConsoleDesk',Ops,.025):
  box(0,-8.6,31.28,10.94,1.66,.31,'iron',.28)
  box(0,-8.66,31.71,10.43,1.42,.73,'rim',.24)
  box(0,-8.61,32.075,10.88,1.72,.108,'shell',.25)
  box(0,-8.59,32.145,10.79,1.67,.054,'iron',.23)
  box(0,-9.41,33.94,10.45,.46,.91,'ink',.09)
  for s in [-1,1]:
   box(s*4.86,-9.47,33.22,.19,.3,2.52,'armor',.06)
   box(s*4.86,-9.47,34.45,.34,.52,.71,'shell',.06)
   box(s*5.25,-8.65,32.18,.19,1.36,.083,'safety',.06)
  box(0,-9.37,34.41,10.61,.62,.086,'steel')
  box(0,-9.37,33.47,10.61,.62,.08,'steel')
 for j in range(7):
  with local((3-j)*1.45,-9.18,33.924):
   with part('Status_%02d'%(j+1),Ops):
    box(0,0,0,1.37,.14,.81,'armor',.036);box(0,.085,0,1.295,.055,.743,'black')
    box(0,.151,.242,.48,.034,.033,'shell')
    with local(0,.124,-.072,rx=-pi/2):
     ring(0,0,0,.203,.033,.019,'blue',32)
     ring(0,0,.015,.206,.037,.019,'screen' if j in [0,1,2,6] else 'honey',24,.11,.11+tau*[.86,.68,.37,.45,.67,.29,.8][j])
    for s in [-1,1]:box(s*.465,.133,-.067,.21,.022,.024,'blue')
 for j in range(3):
  xc=(1-j)*3.42;w=3.52 if j==1 else 2.64
  with local(xc,-8.51,31.12,(1-j)*.094):
   with part('Terminal_%02d'%(j+1),Ops,.012):
    box(0,-.55,1.41,.63,.24,1.14,'steel',.075)
    box(0,.26,1.092,w*.81,.61,.094,'rim',.091)
    box(0,.12,1.135,w*.74,.17,.041,'glass')
    box(0,1.6,.27,.54,.6,.51,'rim',.1)
    box(0,1.62,.55,.66,.72,.16,'armor',.08)
    box(0,1.9,.94,.69,.14,.87,'iron',.048)
    box(0,1.99,1.2,.51,.051,.056,'safety')
   with part('StationUI_%02d'%(j+1),Ops):
    with local(0,-.34,1.68,rx=.108):
     box(0,0,0,w,.192,1.24,'ink',.072);box(0,.117,0,w-.141,.039,1.093,'blue')
     box(0,.145,.384,w-.195,.032,.251,'rim')
     for k in range(3):box(w*.36-.13*k,.17,.393,.07,.012,.07,'screen' if k!=j else 'honey')
     if j!=1:
      for i in range(5):
       y=.159-i*.133
       box(.67,.142,y,.802,.041,.092,'rim')
       box(.78+i*.024,.176,y,.47-.046*i,.016,.047,'screen' if i!=1 else 'honey')
      for i in range(11):
       a=.22+.29*sin(i*.64)**2
       box(-1.043+i*.106,.154,-.389+a/2,.081,.035,a,'honey' if i==4 else 'screen')
     else:
      for i in range(-10,11):box(i*.142,.146,-.103,.006,.02,.66,'shell')
      for i in range(-2,3):box(0,.146,-.109+i*.126,2.91,.023,.005,'shell')
      for i in range(13):
       x=(i-6)*.189;v=-.25+.102*abs(i-6)/6
       box(x,.166,v,.149,.029,.045,'screen')
       if i%2:box(x,.17,v+.162,.13,.033,.108,'screen')
      box(-.12,.172,.12,.19,.034,.099,'honey')
    for k in range(19):
     for i in range(3):box((k-9)*.082,.27+i*.091,1.153,.069,.069,.029,'steel' if i==0 else 'armor')
    for s in [-1,1]:
     box(s*.917,.35,1.17,.142,.27,.03,'honey' if s==1 else 'screen')
def defence():
 with part('MainLine_04',Wall,.029):
  for s in [-1,1]:
   x=-8+s*5.56
   box(x,-22.79,3.8,2.34,.74,7.53,'rim',.13)
   box(x,-23.188,3.76,1.9,.146,7.14,'armor',.055)
   for i in range(6):box(x,-23.297,.81+i*1.14,1.72,.112,1.01,'iron',.047)
   box(x-s*1.01,-23.285,3.72,.22,.11,7.14,'safety')
   box(x-s*.69,-23.374,6.12,.129,.085,1.4,'lit')
  box(-8,-22.56,7.75,9.25,.45,.54,'rim',.084)
 import skirts
 skirts.build()
def courtyard():
 with part('Warehouse',Yard):
  with local(-5,22.94,13.50):
   box(0,.61,3.34,11.72,2.5,6.68,'iron',.32)
   box(0,-.62,2.46,9.14,.31,4.95,'ink')
   for k in range(13):box(0,-.82,.22+.346*k,8.35,.143,.29,'armor')
   box(0,-1.23,5.22,11.54,2.56,.46,'shell',.22)
   for s in [-1,1]:
    box(s*4.76,-.88,2.47,.36,.63,4.96,'safety',.11)
    bar(s*2.35,-1.68,4.9,3.09,'lit')
    box(s*5.44,-.91,2.46,.69,.34,4.91,'shale',.11)
    for k in range(5):box(s*5.44,-1.087,.56+.83*k,.52,.048,.123,'iron')
    for j in range(4):box(s*3.54,-1-j*.52,.231,.27,.44,.44,'iron')
 with part('UnloadPad',Yard):
  with local(-5.3,14.24,13.55):
   box(0,0,.029,10.98,10.6,.11,'armor',1.18);box(0,0,.12,10.54,10.22,.09,'iron',1.06)
   for k in range(-3,4):
    box(k*1.31,0,.172,.041,9.56,.018,'armor')
    box(0,k*1.31,.172,9.56,.041,.018,'armor')
   ring(0,0,.19,4.13,.14,.018,'safety',60)
   ring(0,0,.191,3.83,.056,.02,'ceramic',60)
   for k in range(8):
    with local(a=pi/4*k):
     box(0,4,.22,.19,.67,.03,'light')
     if k%2:box(0,5.91,.199,1.26,.19,.06,'lit')
   for s in [-1,1]:
    for j in range(11):box(5.03*s,(j-5)*.8,.211,.119,.55,.055,'safety')
 with part('FieldHospital',Yard):
  with local(-21.4,17.1,13.5):
   box(0,-.76,3.02,6.14,1.8,.28,'stone',.17)
   for s in [-1,1]:
    box(2.84*s,-.69,1.53,.21,1.57,3.05,'shell',.09)
    box(2.84*s,-1.51,1.53,.12,.054,2.86,'white')
    box(s*3.67,-.08,4.29,1.73,.14,1.59,'light')
    for a in [0,pi/2]:
     with local(s*3.67,-.19,4.3,ry=a):box(0,0,0,1.13,.09,.34,'vermilion')
   box(0,-.2,4.27,5.5,.26,1.48,'iron')
   box(0,-2.27,.048,5.92,4.51,.086,'armor',.34)
   for s in [-1,1]:box(2.39*s,-2.52,.109,.13,3.17,.015,'light')
   for a in [0,pi/2]:
    with local(0,-3.21,.117,a):box(0,0,0,1.64,.52,.017,'vermilion')
 with part('BunkerSeal',Yard):
  with local(11.9,24.64,13.5):
   box(0,0,4.12,12.77,2.4,8.24,'shale',.39)
   box(0,-1.3,3.52,10.15,.42,7.04,'ink',.12)
   for s in [-1,1]:
    box(2.27*s,-1.52,3.31,4.41,.44,6.61,'iron',.16)
    box(2.27*s,-1.8,3.41,3.94,.121,5.21,'armor',.07)
    for i in range(6):box(2.27*s,-1.91,.88+i*.92,3.74,.116,.13,'rim')
    shape(s*5.4,-1.31,0,1.59,3.4,7.82,'stone',.28,dy=.79,sy=-1.31)
    box(s*.38,-1.94,3.3,.16,.135,6.43,'safety')
    bar(s*3.26,-1.89,6.2,1.94,'red')
   box(0,-2,3.22,5.98,.149,.98,'rim')
 with part('CommandLift',Yard):
  with local(21.54,22.24,13.5):
   box(0,0,10.7,5.65,4.16,21.4,'iron',.55)
   for s in [-1,1]:
    box(s*2.23,-1.89,10.64,.46,.49,21.29,'shell',.097)
    for n in range(10):box(s*2.23,-2.18,.61+n*2.18,.257,.16,.61,'rust')
   for z in [0,17.64]:
    box(0,-2.15,z+1.67,3.32,.42,3.38,'ink',.084)
    for s in [-1,1]:box(s*.71,-2.4,z+1.45,1.37,.081,2.91,'armor')
    box(1.86,-2.23,z+1.28,.25,.37,.56,'screen')
   for j in range(9):ribs(0,-2.1,4.59+j*1.46,2.67,.89,4)
def flight(drone):
 with part('RearFlightDeck',Fleet):
  box(51.24,14.58,30.23,22.69,16.18,1.66,'stone',.91)
  box(51.24,14.62,31.09,22.47,15.92,.17,'iron',.91)
  for s in [-1,1]:
   x=51.24+s*8.46
   shape(x,16.73,10.05,3.8,4.27,14.34,'shale',.46,dy=.63,sx=-.48)
   shape(x,17.36,24.38,3.32,4.27,5.63,'crete',.33,dy=-1.52,sy=5.1,sx=1.79)
   for i in [-1,1]:box(x+i*.67,14.88,17.15,.42,.71,14.37,'iron')
   rail((51.24+s*10.91,8.33,31.19),(51.24+s*10.91,21.67,31.19))
  rail((40.61,22.14,31.19),(61.93,22.14,31.19))
  for k in range(10):
   x=41.68+2.18*k; box(x,14.72,31.19,.042,14.91,.013,'armor')
  for y in [6.8,15.77,21.32]:box(51.2,y,31.197,20.87,.11,.015,'safety')
  for s in [-1,1]:
   for i in range(7):box(51.24+s*10.52,8.73+1.91*i,31.19,.13,.61,.09,'lit')
 for kind,num,start in [('Loader',8,2),('KSM',5,1)]:
  tech=kind=='KSM'
  with part('Station_'+kind,Fleet):
   with local(42,19.36 if tech else 10.77,31.182):
    box(0,0,.91,1.95,3.37,1.8,'shell',.29);ribs(0,-1.69,.67,1.44,.94,7)
    box(0,-1.757,1.47,1.69,.17,.57,'rim')
    for s in [-1,1]:
     box(s*.58,0,1.87,.27,2.4,.15,'blue' if tech else 'rust')
  for i in range(num):
   x=45.01+(i%5)*3.58 if tech else 45.57+(i%4)*4.5
   y=18.62 if tech else 9.02+4.22*(i//4)
   with local(x,y,31.20):
    with part('Pad_%s_%02d'%(kind,i+1),Fleet):
     r=1.43 if tech else 1.71
     cyl(0,0,.042,r+.09,.08,'armor',12)
     cyl(0,0,.102,r,.05,'rim',12)
     ring(0,0,.146,r-.091,.073,.029,'screen' if tech else 'safety',36)
     for a in range(4):
      with local(a=a*pi*.5):
       box(0,r-.139,.164,.23,.38,.03,'light')
       box(.76,r-.24,.12,.19,.32,.115,'ink')
    with part(('MaxOnly_' if i>=start else '')+kind+'_%02d'%(i+1),Fleet):
     with local(0,0,.175,s=.56 if tech else .62):
      if tech:
       box(0,0,.97,2.39,2.21,1.44,'armor',.55)
       box(0,0,1.67,1.65,1.69,.42,'ceramic',.29)
       box(0,-1.01,1.03,1.52,.38,.68,'ink',.11);bar(0,-1.23,1,.97,'screen')
       for sign in [-1,1]:
        cyl(sign*1.52,0,.95,.62,1.46,'rim',12,.64)
        cyl(sign*1.52,0,1.27,.661,.54,'blue',12)
        ring(sign*1.52,0,1.67,.67,.16,.17,'shell',16)
        cyl(sign*1.52,0,.29,.58,.21,'steel',16)
        beam((sign*.58,-.59,.66),(sign*1.05,-1.37,.37),.19,.26,'iron')
        box(sign*1.05,-1.42,.39,.33,.41,.42,'safety',.069)
        box(sign*.77,0,.152,.23,1.89,.31,'ink',.081)
      else:
       drone(0,0,0,0)
       box(0,0,1.56,1.23,1.85,.29,'rust',.18)
       box(0,-.17,1.73,.32,1.29,.061,'safety')
