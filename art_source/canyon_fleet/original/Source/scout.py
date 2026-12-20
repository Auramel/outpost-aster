# Lookout drone. Local dimensions in mm, flight direction -Y.
from math import *
S=1
def v(p): return (p[0]*S*.001,p[1]*.001,p[2]*.001)
def loft(name,rings,mat,bevel=0,steps=2):
    nv=len(rings[0]); end=(len(rings)-1)*nv
    faces=[tuple(range(nv-1,-1,-1)),tuple(range(end,end+nv))]
    for j in range(len(rings)-1):
        for i in range(nv):
            a,b=j*nv+i,j*nv+(i+1)%nv
            faces.append((a,b,b+nv,a+nv))
    return mesh(name,[v(p) for row in rings for p in row],faces,mat,bevel*.001,False,steps)
def slab(name,ps,d,mat,b=3):
    return loft(name,[[(x+d[0],y+d[1],z+d[2]) for x,y,z in ps],ps],mat,b)
def rect(name,p,sz,mat,b=3,rot=(0,0,0),n=1):
    return box(name,v(p),tuple(i*.001 for i in sz),mat,b*.001,(rot[0],rot[1]*S,rot[2]*S),n)
def cyl(name,a,b,r,m,n=24,k=1.6):
    o=rod(name,v(a),v(b),r*.001,m,n,k*.001)
    if k>0:o.modifiers[0].segments=1
    return o
def track(name,P,r,m='dark',n=6,c=False):
    return line(name,[v(p) for p in P],r*.001,m,n,c)
def nut(p,axis=(0,0,1),r=7):
    a=Vector(p);d=Vector(axis).normalized()
    cyl('Flush bolt',a-d*27,a+d*1.1,r,'metal',10,.45)
    cyl('Hex key',a+d,a+d*1.6,r*.47,'black',6,0)
def hull(name,spec,m,b):
    # central spine cross sections. Fore tip is raked across the width.
    rr=[]
    for y,dy,w,base,top in spec:
        h=top-base
        half=[(0,y,top),(.62*w,y+dy*.62,top),(.87*w,y+dy*.87,top-h*.18),(w,y+dy,top-h*.38),(.975*w,y+dy,base+h*.3),(.77*w,y+dy*.77,base+h*.04),(.58*w,y+dy*.58,base)]
        rr.append(half+[(-x,y0,z) for x,y0,z in half[:0:-1]])
    loft(name,rr,m,b)
def wedge(name,sections,m,b):
    rr=[]
    for y,dy,w,flat,base,shoulder,top in sections:
        half=[(0,y,top),(flat,y+dy*flat/w,top),(w-17,y+dy-5,shoulder+12),(w,y+dy,shoulder),(w*.95,y+dy,base)]
        rr.append(half+[(-x,y0,z) for x,y0,z in half[:0:-1]])
    return loft(name,rr,m,b)
def saddle(name,spec,m,b):
    loft(name,[[(x,y,z),(x2,y2,z2),(x2,y2,z2-t),(x,y,z-t)] for x,y,z,x2,y2,z2,t in spec],m,b)
def wing(name,spec,m,b):
    # y, inner x, inner z, chine x, chine z, outer x, outer z, lower z
    rs=[]
    for y,a,hi,p,h,q,r,lo in spec:
        rs.append([(a,y,hi),(p,y,h),(q-16,y,r+14),(q,y,r),(q-8,y,lo+40),(q-52,y,lo),(a,y,lo)])
    return loft(name,rs,m,b)
# Central low outer keel and layered deck
hull('Composite monocoque',[(-1136,191,435,-193,90),(-854,90,491,-240,172),(-485,15,531,-264,203),(45,0,559,-243,263),(550,0,463,-177,299),(890,0,340,-120,247),(1080,0,272,-76,127)],'dark',11)
hull('Ventral shield',[(-1075,145,388,-235,-125),(-820,48,478,-282,-137),(-435,0,481,-295,-173),(28,0,440,-270,-162),(611,0,307,-205,-100),(859,0,233,-148,-45)],'sand_dark',11)
wedge('Deck seal',[(-1154,219,420,211,-13,82,89),(-906,120,377,225,42,158,186),(-693,24,339,214,78,217,264),(-378,0,372,226,119,252,304),(109,0,401,212,143,272,337),(637,0,280,178,134,281,347),(848,0,236,133,126,262,318)],'black',6)
wedge('Central dorsal fairing',[(-1145,217,413,239,35,94,105),(-925,125,362,243,92,151,195),(-722,35,320,215,119,214,275),(-368,0,346,211,148,259,323),(90,0,384,215,196,289,352),(647,0,280,168,173,293,366),(833,0,218,122,160,262,338)],'sand',8)
wedge('Aft service hatch',[(431,42,262,140,278,314,366),(667,23,264,139,250,310,378),(854,0,217,138,210,282,353),(945,0,176,112,191,232,288)],'sand_dark',7)
# Foremost dark chevron and crown
for S in (1,-1):
    def fp(x,z,off=0): return (x,-1156+x*.425-off,z)
    slab('Bow quarter', [fp(x,z) for x,z in [(0,-188),(119,-183),(125,-126),(433,11),(372,104),(310,111),(0,56)]],(0,53,-3),'sand_dark',5)
    slab('Inset cowl', [fp(x,z,-2) for x,z in [(123,-180),(408,-164),(487,-42),(432,6),(123,-133)]],(0,61,1),'black',6)
    slab('Lower cheek',[fp(x,z,0) for x,z in [(385,-158),(423,-159),(498,-55),(483,-27)]],(0,88,0),'sand_dark',5)
    slab('Headlight socket',[fp(x,z,4) for x,z in [(137,-173),(212,-151),(249,-107),(235,-103),(137,-137)]],(0,16,0),'dark',3)
    slab('White marker',[fp(x,z,7) for x,z in [(163,-151),(218,-130),(221,-118),(215,-114),(160,-134),(157,-146)]],(0,8,0),'ivory',2)
    slab('Nose casting',[(0,-1145,86),(87,-1098,109),(303,-1000,139),(386,-976,132),(437,-942,95),(424,-960,5),(354,-1004,78),(286,-1034,76),(0,-1168,37)],(0,55,0),'sand',6)
    # Crown and latch components
    saddle('Beak rim',[
        (0,-1158,93,0,-948,202,18),(86,-1113,116,75,-938,209,18),
        (147,-1080,125,146,-992,167,18),(289,-1010,161,290,-901,199,18),(364,-967,162,362,-904,184,18),(414,-945,138,410,-887,151,18)],'sand_dark',4)
    rect('Lock recess',(225,-1000,168),(94,34,10),'dark',5,(.38,0,.49))
    rect('Push release',(225,-1000,173),(77,19,8),'metal',3,(.38,0,.49))
    nut((118,-1048,150),(0,-.43,1))
    # Inner mechanical rail in reveal
    saddle('Spine slip rail',[(311,-809,193,399,-776,170,54),(332,-666,224,418,-657,196,56),(391,-26,285,455,-32,259,58),(276,663,284,344,664,264,70)],'metal',4)
    # Raised arch sweeping up over the intakes and attaching at the tail
    saddle('Dorsal outrigger',[
       (419,-929,44,465,-888,-62,43),(385,-899,147,542,-768,-2,71),(354,-733,224,562,-593,117,75),
       (363,-516,254,587,-510,154,78),(408,-63,298,624,-64,192,65),(385,76,306,591,73,226,72),
       (300,601,316,488,603,253,73),(268,771,287,421,799,208,85),(201,945,231,336,958,151,70)],'sand',9)
    loft('Bow chine guard',[
        [(392,-968,80),(419,-968,70),(468,-968,-51),(424,-968,-156),(362,-968,-156),(365,-968,2)],
        [(384,-873,108),(433,-873,128),(534,-873,-30),(491,-873,-183),(386,-873,-183),(363,-873,53)],
        [(384,-752,144),(506,-752,151),(561,-752,16),(531,-752,-183),(382,-752,-183),(350,-752,86)],
        [(421,-587,135),(537,-587,157),(577,-587,85),(557,-587,-162),(384,-587,-172),(367,-587,85)],
        [(456,-517,126),(551,-517,129),(583,-517,61),(548,-517,-151),(412,-517,-146),(379,-517,94)]],
          'sand',7)
    slab('Chine access',[(538,-853,-44),(555,-777,-27),(575,-665,19),(569,-652,-62),(555,-711,-126),(527,-836,-141)],(-28,0,-8),'sand_dark',5)
    nut((553,-721,-90),(1,-.23,-.12),8)
    nut((536,-813,-84),(1,-.23,-.12),8)
    saddle('Fore clasp',[(322,-921,176,424,-874,147,31),(274,-723,264,361,-683,242,35),(308,-615,277,366,-610,248,37)],'metal',6)
    saddle('Fore clasp insert',[(312,-814,232,396,-795,207,20),(288,-727,265,350,-704,248,21),(300,-671,276,360,-671,257,19)],'edge',3)
    nut((334,-736,258),(.28,-.35,1),10)
    for yy,zz in [(-525,298),(-61,331)]:nut((271,yy,zz),(.38,-.1,1))
    # shoulder service plates
    saddle('Deck cap',[(496,-242,237,628,-238,192,31),(392,24,311,641,-38,214,43),(347,304,327,552,310,257,49),(295,560,326,470,601,277,46)],'sand_dark',6)
    rect('Navigation beacon backing',(446,304,290),(34,139,32),'dark',9,(.036,.32,.205))
    rect('Upper navigation bar',(451,304,306),(15,112,8),'ivory',4,(.036,.32,.205))
    rect('Chine beacon backing',(536,-774,56),(36,137,28),'dark',6,(.38,1.11,-.048))
    rect('Chine beacon',(548,-780,62),(15,104,10),'ivory',3,(.38,1.11,-.048))
    for x0,y0,z0 in [(512,97,272),(391,484,300)]:
        nut((x0,y0,z0),(.35,.03,1),10)
    # Center lock and aft access panels
    saddle('Aft clasp',[(245,582,334,325,592,323,44),(213,731,373,311,762,340,44),(193,856,353,291,870,308,46),(169,972,288,254,1001,256,61)],'metal',7)
    rect('Hatch knuckle',(254,737,358),(106,127,23),'sand_dark',7,(-.103,.261,.115))
    nut((249,719,373),(.22,.13,1),10)
S=1
wedge('Fore lock',[(-1098,0,77,32,89,126,133),(-1034,0,74,41,98,160,168),(-908,0,65,41,183,224,237)],'metal',4)
for i in range(5):rect('Receiver slot',(0,-1008+i*15,185+i*7.7),(61,7,5),'black',1.8,(.47,0,0),1)
rect('Spine latch',(0,721,378),(162,107,25),'dark',6,(-.12,0,0))
for i in range(6):rect('Dorsal louver',(0,680+i*15,393-i*1.4),(133,7,6),'metal',2,(.2,0,0))
for S in (1,-1):
    wing('Side bay',[
        (-535,473,118,564,112,604,75,-152),(-320,480,135,671,116,938,8,-174),
        (-53,462,208,691,174,976,65,-218),(340,389,247,629,217,973,105,-203),
        (679,343,236,590,216,835,94,-123),(877,243,216,472,183,716,61,-85),(996,233,147,388,154,592,56,-61)],'dark',9)
    wing('Outboard cowling',[
        (-581,512,155,594,148,597,121,58),(-402,508,171,643,164,894,48,-19),
        (-357,509,183,663,169,963,33,-29),(-119,529,212,735,183,981,82,9),
        (306,389,264,700,239,976,138,39),(352,388,267,687,244,940,147,45)],'sand',8)
    wing('Rear wing',[(366,384,262,685,241,932,140,51),(607,332,263,628,243,860,144,42),
        (778,272,236,579,227,759,131,41),(932,229,206,439,196,643,118,19)],'sand',8)
    # Heat exchanger intake with vertical blades
    def ip(x,z,d=0): return (x,-614+.581*(x-549)-d,z)
    slab('Intake frame',[ip(x,z,1) for x,z in [(532,149),(916,54),(968,6),(939,-42),(574,-182),(534,-141)]],(0,141,0),'sand_dark',5)
    slab('Intake liner',[ip(x,z,6) for x,z in [(547,132),(912,41),(953,1),(925,-26),(570,-164),(547,-133)]],(0,25,0),'black',4)
    for i in range(24):
        x=556+i*15
        top=126-(x-550)*.256
        bot=-160+(x-560)*.383
        slab('Cooling vane',[ip(x,bot,12),ip(x+5,bot+2,12),ip(x+5,top-2,12),ip(x,top,12)],(0,10,0),'metal',.95)
    for i in range(3):
        x0=564+i*155
        z1=148-(x0-532)*.248
        nut(ip(x0,z1-4,2),(.55,-1,0),5)
    # Wing access fitting
    rect('Flush pull handle',(804,-89,167),(143,66,21),'metal',8,(.099,.345,-.12))
    rect('Grip return',(812,-89,177),(99,32,14),'edge',5,(.099,.345,-.12))
    for k in range(2):
        rect('Intake hinge',(635+k*61,-466+k*33,156-k*12),(45,32,17),'sand_dark',3,(.103,.23,.49))
    for yy,zz in [(-286,117),(274,218)]:
        nut((787,yy,zz),(.31,-.1,1))
    # Small circular search lamp set into the wing
    a=Vector((.37,-.155,.96)).normalized()
    c0=Vector((850,-287,102))
    for r,h,d,m in [(60,-26,4,'metal'),(53,3,7,'ivory'),(46,6,9,'black'),(40,8,11,'dark'),(26,10,13,'glass')]:
        cyl('Proximity scope',c0+h*a,c0+d*a,r,m,28,1)
    # Side articulated armored nacelle and link struts
    for yy in (-222,186,420):
        rect('Motor strut',(971,yy,-29),(176,79,91),'metal',6,(.09,.15,0))
        cyl('Pivot',(901,yy,-24),(1045,yy,-24),38,'black')
        cyl('Pivot ring',(956,yy,-24),(981,yy,-24),47,'bronze')
    wing('Nacelle subframe',[(-443,1018,47,1071,45,1129,12,-139),(-361,997,87,1071,85,1132,33,-188),
         (317,999,128,1071,120,1131,79,-166),(571,973,103,1037,99,1090,43,-126)],'dark',7)
    wing('Nacelle upper cover',[(-431,1012,80,1069,86,1140,34,-27),(-267,981,152,1077,151,1150,80,-1),
        (267,980,179,1076,178,1146,111,12),(421,981,158,1053,156,1131,100,-18),(542,963,134,1033,132,1114,81,-51)],'sand',7)
    wing('Nacelle lower cover',[(-400,1011,-127,1069,-117,1140,-128,-204),
        (-111,993,-123,1080,-126,1146,-110,-231),(301,991,-109,1080,-97,1139,-103,-208),
        (498,969,-80,1044,-88,1101,-85,-171)],'sand_dark',6)
    rect('Nacelle cooling inset',(1126,10,-55),(15,682,109),'black',6)
    for i in range(11):
        yy=-292+60*i
        rect('Nacelle radiator',(1136,yy,-57),(19,24,99),'metal',3,(.29,0,0))
    rect('Vent grid',(1035,5,170),(67,271,10),'dark',3,(.046,0,0))
    for i in range(9):rect('Intake slat',(1036,-113+i*27,171+i*1.35),(60,14,9),'metal',2,(.19,0,0))
    for y0,z0 in [(-230,155),(272,178)]:nut((1032,y0,z0),(0,0,1))
    # Vertical louver stack at nacelle front
    slab('Nacelle lip',[(1027,-450,47),(1084,-450,52),(1122,-450,18),(1121,-450,-129),(1067,-450,-170),(1027,-450,-149)],(0,49,0),'metal',4)
    rect('Nacelle throat',(1073,-452,-46),(70,10,144),'black',3)
    for i in range(5):rect('Nacelle stator',(1073,-458,-101+i*27),(66,12,8),'metal',1,(.4,0,0))
    rect('Front path light',(1063,-451,39),(53,12,10),'cyan',2)
    # Thrust ducts underneath lateral shoulders
    wing('Lift unit',[(-254,475,-128,709,-105,812,-133,-226),(-181,449,-116,792,-110,908,-127,-299),(352,459,-105,780,-91,895,-115,-276),(452,472,-99,712,-86,836,-108,-231)],'sand_dark',8)
    for yy in [-77,254]:
        for r,z0,z1,m in [(169,-213,-301,'metal'),(155,-298,-305,'black'),(140,-303,-308,'dark'),(45,-307,-322,'metal'),(34,-321,-326,'edge')]:
            cyl('Ducted lift',(679,yy,z0),(679,yy,z1),r,m,24,2)
        for i in range(12):
            t=i*tau/12
            def vane(r,o,z):return (679+r*cos(t+o),yy+r*sin(t+o),z)
            slab('Fan vane',[vane(37,0,-313),vane(36,.31,-313),vane(138,.48,-313),vane(138,.32,-313)],(0,0,6),'metal',1)
        for i in range(5):
            a=i*tau/5
            rect('Rotor shroud',(679+91*cos(a),yy+91*sin(a),-320),(137,13,12),'sand_dark',2,(0,0,a))
    # Clipped horizontal tail and split fins
    saddle('Rear stabilizer',[(302,739,208,454,718,174,72),(346,808,262,693,799,197,72),
      (323,1020,242,1027,1011,120,23),(289,1173,171,997,1123,107,18)],'sand',6)
    saddle('Elevon',[(429,1071,192,942,1064,113,26),(456,1196,157,925,1148,91,16)],'sand_dark',3)
    slab('Cant fin',[(429,768,200),(453,917,303),(479,1085,370),(480,1207,357),(443,1153,139),(424,811,115)],(52,-5,-9),'sand_dark',5)
    slab('Fin tip',[(445,985,317),(479,1085,370),(480,1207,357),(474,1201,327)],(58,0,-5),'metal',4)
    for i in range(4):rect('Tail radiator',(542+i*31,961,213-i*6),(16,134,21),'metal',3,(-.08,.24,-.1))
    # Exhaust at stern
    def nozzle(x,z,d=0):return (x,1005+d,z)
    slab('Exhaust cowl',[nozzle(x,z) for x,z in [(245,125),(409,123),(495,48),(490,-44),(422,-116),(232,-97)]],(0,-182,0),'metal',7)
    slab('Exhaust recess',[nozzle(x,z,5) for x,z in [(257,109),(402,105),(477,40),(477,-42),(413,-94),(254,-80)]],(0,-12,0),'black',5)
    for i in range(6):rect('Exhaust slat',(353,1011,-56+i*28),(177,19,12),'edge',2,(.32,0,0))
S=1
rect('Tail shroud',(0,1049,34),(586,170,174),'sand_dark',18)
rect('Rear cooling port',(0,1138,27),(489,10,123),'black',5)
for i in range(15):rect('Exhaust vane',(-222+i*32,1147,27),(12,17,112),'metal',2,(0,-.17,0))
# Multi-axis stabilized EO/IR payload under the nose
S=1
for r,z1,z2,m in [(206,-202,-282,'metal'),(188,-272,-299,'rubber'),(166,-291,-313,'sand_dark'),(150,-311,-323,'dark')]:
    cyl('Azimuth bearing',(0,-919,z1),(0,-919,z2),r,m,36,3)
rect('Elevation cradle',(0,-915,-340),(584,157,63),'metal',19,n=3)
rect('Sensor body',(0,-947,-438),(473,230,242),'dark',51,n=5)
rect('Sensor bumper',(0,-971,-437),(465,183,224),'sand',39,n=4)
rect('Blackout gasket',(0,-1055,-437),(426,45,198),'black',19,n=3)
rect('Optical plate',(0,-1067,-437),(413,38,188),'metal',19,n=4)
for S in (1,-1):
    cyl('Gimbal shaft',(204,-940,-434),(297,-940,-434),61,'black',32,3)
    slab('Gimbal bracket',[(248,y,z) for y,z in [(-1003,-306),(-848,-296),(-823,-328),(-858,-467),(-903,-510),(-971,-513),(-1024,-475),(-1034,-372)]],(50,0,0),'sand_dark',8)
    cyl('Trunnion gasket',(295,-940,-435),(312,-940,-435),61,'dark',32,3)
    cyl('Elevation drive',(304,-940,-435),(326,-940,-435),51,'sand',24,4)
    cyl('Inspection cap',(323,-940,-435),(330,-940,-435),33,'metal',16,2)
    for i in range(3):
        q=tau*i/3
        nut((330,-940+19*sin(q),-435+19*cos(q)),(1,0,0),4.3)
    for y0 in [-974,-875]:nut((298,y0,-338),(1,0,0),7)
    rect('Sensor shield',(258,-1032,-379),(58,45,79),'sand',9)
    # Large lens at left, smaller aperture at right
    x=106 if S>0 else 109
    z=-442 if S>0 else -434
    rf=1.0 if S>0 else 1.10
    for radius,y0,y1,m in [(91,1061,1095,'black'),(85,1090,1106,'edge'),(79,1100,1129,'dark'),(75,1123,1138,'steel'),(72,1133,1141,'black'),(67,1136,1144,'bronze' if S<0 else 'metal')]:
        cyl('Lens collar',(x,-y0,z),(x,-y1,z),radius*rf,m,48,1.35)
    ball('Optical element',v((x,-1140,z)),(.063*rf,.023,.063*rf),'glass' if S>0 else 'visor',32,14)
    # Optical aperture and anti-reflection coat
    cyl('Inner aperture',(x,-1157,z),(x,-1163,z),25*rf,'black',40,.5)
    ball('Inner lens',v((x,-1162,z)),(.018*rf,.006,.018*rf),'glass' if S>0 else 'visor',24,10)
    for i in range(8):
        t=tau*(i+.5)/8
        nut((x+87*rf*cos(t),-1096,z+87*rf*sin(t)),(0,-1,0),3.7)
    # small reflection from sky on crown of each lens
    ball('Lens glint',v((x-29*S,-1156,z+27)),(.008,.003,.006),'steel',12,6)
S=1
rect('Rangefinder housing',(1,-1087,-377),(59,82,63),'dark',12,n=3)
for r,y0,y1,m in [(23,-1120,-1138,'black'),(18,-1136,-1140,'edge'),(14,-1139,-1143,'visor'),(7,-1142,-1145,'amber')]:
    cyl('Rangefinder window',(1,y0,-377),(1,y1,-377),r,m,24,1)
rect('Status socket',(4,-1092,-501),(58,17,20),'black',4)
rect('Video lock',(4,-1101,-501),(34,6,6),'cyan',2)
