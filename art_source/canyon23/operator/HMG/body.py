# Heavy emplacement, exterior hard-surface character prop, local drawing grid
from mathutils import Vector
from math import *
V=Vector
X,Y,Z=[V(p) for p in ((1,0,0),(0,1,0),(0,0,1))]
def at(p):return V(p)*.001
def block(k,p,d,m,b=2,r=(0,0,0),n=2):
    return box(k,at(p),at(d),m,b*.001,r,n)
def disc(k,a,b,r,m,n=12,e=0):
    ob=rod(k,at(a),at(b),r*.001,m,n,.001*e)
    for mod in ob.modifiers:
        if mod.type=='BEVEL' and r<12:mod.segments=1
    return ob
def cord(k,pp,r,m,n=6,close=False):
    return line(k,[at(p) for p in pp],r*.001,m,n,close)
def fast(p,d,r=5.7):
    p=V(p);d=V(d).normalized()
    disc('Inset | ferrule',p-3.5*d,p+1.25*d,r,'metal',12,.58)
    disc('Inset | dark core',p+.85*d,p+1.65*d,r*.55,'black',6)
def hull(k,rows,m,b=0,s=False,segments=2):
    n=len(rows[0]); end=len(rows)*n
    fs=[list(range(n))[::-1],list(range(end-n,end))]
    for j in range(0,end-n,n):
        for i in range(n):
            l=j+i;r=j+(i+1)%n
            fs.append([l,r,r+n,l+n])
    return mesh(k,[at(q) for row in rows for q in row],fs,m,b*.001,s,segments)
def sliceX(k,x,q,yz,m,b=2):
    return hull(k,[[(xx,y,z) for y,z in yz] for xx in (x,q)],m,b)
def sliceY(k,y,q,xz,m,b=2):
    return hull(k,[[(x,yy,z) for x,z in xz] for yy in (y,q)],m,b)
def sliceZ(k,z,q,xy,m,b=2):
    return hull(k,[[(x,y,zz) for x,y in xy] for zz in (z,q)],m,b)
def octo(w,base,top,beve,bot,dx=0):
    return [(dx+x,z) for x,z in [(-w+beve,top),(w-beve,top),(w,top-beve),(w,base+bot),(w-bot,base),(-w+bot,base),(-w,base+bot),(-w,top-beve)]]
def armour(k,profile,m,b=3):
    return hull(k,[[(x,y,z) for x,z in octo(*rest)] for y,*rest in profile],m,b)
def rect(x,y,w,h,t):
    return [(x+u,y+v) for u,v in octo(w,-h,h,t,t)]
# Broad continuous shell with deep bevels and swept crest
armour('Frame | graphite spine',[(-177,87,957,1151,24,23),(-132,101,942,1162,23,19),(76,103,941,1162,23,19),(129,104,937,1161,22,18),(218,106,931,1160,23,21),(515,106,930,1159,23,18),(609,100,932,1144,18,18),(689,88,938,1111,24,18)],'dark',4)
sliceY('Chin | gasket',-178,-157,octo(95,953,1158,28,21),'rubber',2.4)
sliceY('Chin | facing',-180,-170,octo(91,957,1155,26,22),'metal',2.7)
armour('Chin | chamfered cowl',[(-168,95,948,1156,24,24),(-131,108,932,1165,32,28),(-106,108,932,1165,32,28)],'sand_dark',3)
armour('Lower edge | skirt',[(-119,83,931,980,16,10),(-95,79,924,972,12,12),(114,80,924,974,12,10),(169,101,921,984,17,14),(420,98,921,987,16,16),(459,89,929,982,12,12),(574,80,929,974,13,12),(648,73,937,976,13,11)],'metal',2.8)
# Long top stepped plate
armour('Crown | prow',[(-132,90,1090,1166,21,5),(-110,113,1086,1166,36,3),(22,113,1086,1166,36,3),(54,111,1088,1179,31,9),(161,111,1088,1179,31,9)],'sand',3.3)
armour('Crown | arch',[(165,111,1088,1179,31,9),(244,112,1089,1179,31,10),(267,116,1091,1175,32,11),(426,116,1091,1175,32,11),(453,113,1088,1178,32,9),(542,113,1088,1178,32,9)],'sand',3.4)
armour('Crown | heel',[(547,112,1088,1178,31,9),(572,111,1088,1178,31,9),(642,103,1064,1145,28,8),(683,94,1057,1109,20,7)],'sand_dark',3.3)
# unobstructed top saddle at Z 1.18
sliceZ('Crown | saddle',1166,1180,[(-65,310),(-54,297),(54,297),(65,310),(65,560),(55,580),(-55,580),(-65,560)],'metal',2)
sliceZ('Crown | inset',1174,1179.6,rect(0,151,66,79,14),'dark',1)
sliceZ('Crown | prow inset',1162,1167,rect(0,-54,49,60,8),'metal',1)
for j in range(6):
    y=-96+j*16.5
    sliceZ('Crown | grille',1165,1170,[(-43,y+4),(-36,y-3),(35,y-3),(43,y+4),(43,y+7),(-43,y+7)],'dark',1.25)
# Shoulder guards, curved flanks, receding plates
for s in (-1,1):
    S=X*s
    def cheek(k,x,x1,points,m,b=2):
        return sliceX(k,x*s,x1*s,points,m,b)
    # forward mount shoulder, flat bottom half intentionally open for separate fork
    cheek('Ridge | chin',94,113,[(-153,968),(-153,1117),(-125,1131),(-106,1126),(-106,959),(-132,959)],'sand',3.2)
    for z in (983,1103):
        fast((113*s,-128,z),S,6.1)
    cheek('Ridge | backdrop',99,115,[(-103,1086),(-103,1129),(146,1129),(161,1114),(161,1086)],'dark',2.6)
    for i in range(7):
        y=-99+i*33
        cheek('Ridge | raised section',111,123,[(y,1092),(y+11,1127),(y+32,1127),(y+21,1092)],'sand_dark' if i in (0,6) else 'sand',1.55)
    cheek('Ridge | lip',107,116,[(-96,1086),(129,1086),(141,1080),(-90,1080)],'steel',1.4)
    for y in (71,218,285,537):
        fast((s*74,y,1178),Z,4.2)
    # feature lines gracing beveled upper edges
    for a,b in [(56,145),(180,232),(464,528)]:
        block('Crown | trim',(s*95,(a+b)*.5,1163),(11,b-a,3),'edge',1.25,(0,radians(s*45),0))
    cheek('Haunch | flank',99,117,[(168,966),(168,1116),(181,1133),(212,1134),(237,1111),(237,994),(213,970),(207,955),(180,955)],'sand_dark',3.2)
    cheek('Haunch | inset',114,122,[(182,1000),(182,1104),(190,1111),(211,1111),(220,1102),(220,1000),(210,988),(191,988)],'metal',1.9)
    cheek('Haunch | rib',120,125,[(194,1010),(194,1095),(206,1095),(209,1085),(209,1012),(201,1004)],'edge',1.55)
    for z in (972,1121):
        fast((117*s,196,z),S)
    cheek('Belly | sill',96,117,[(222,962),(249,937),(402,937),(449,965),(571,965),(609,992),(570,1019),(513,1003),(438,1003),(397,985),(248,985)],'sand_dark',3.3)
    cheek('Belly | keeper',113,121,[(270,954),(383,954),(408,968),(424,981),(252,981),(252,969)],'sand',2.2)
    for y in (272,388):
        fast((121*s,y,969),S,4.6)
    # livery-free panel framing the gold belt edge on one side
    cheek('Bridge | key',99,119,[(242,997),(242,1113),(270,1137),(421,1137),(447,1113),(447,1011),(425,988),(250,988)],'metal',3)
    if s==1:
        cheek('Bridge | pad',117,126,rect(345,1077,96,55,14),'black',2.6)
        for z in (1017,1135):
            block('Bridge | chrome edge',(120,345,z),(13,182,7),'edge',2)
        cheek('Bridge | liner',118,123,[(260,990),(424,990),(434,1004),(256,1004)],'sand_light',1.4)
    else:
        cheek('Bridge | flush panel',116,126,[(247,1047),(247,1110),(269,1131),(410,1131),(441,1103),(441,1022),(425,1003),(280,1003)],'sand',3)
        cheek('Bridge | bevel trim',124,127,[(257,1098),(280,1120),(405,1120),(418,1106),(283,1106)],'sand_light',.85)
        for j in range(4):
            y=291+j*30
            cheek('Bridge | dark grille',124,127,[(y-11,1041),(y+12,1085),(y+21,1085),(y-1,1041)],'dark',1.25)
        for y,z in [(265,1078),(291,1020),(422,1092),(423,1020)]:
            fast((126*s,y,z),S)
    # swept rear fender
    cheek('Cuirass | aft',94,116,[(450,1025),(450,1119),(465,1137),(574,1137),(632,1115),(656,1085),(656,1020),(625,992),(584,992),(557,1014),(476,1014)],'sand',4)
    cheek('Cuirass | chamfer',113,121,[(466,1099),(482,1115),(565,1115),(625,1097),(633,1085),(633,1064),(612,1040),(489,1040),(466,1059)],'sand_dark',2.6)
    cheek('Cuirass | relief',119,123,[(475,1092),(494,1104),(558,1104),(610,1089),(621,1077),(615,1064),(598,1055),(501,1055),(475,1067)],'edge',2.1)
    cheek('Cuirass | bevel',121,125,[(485,1084),(495,1091),(564,1091),(600,1078),(590,1071),(493,1071)],'sand_light',1.9)
    for y,z in [(468,1120),(478,1030),(558,1124),(612,1014),(643,1058)]:
        fast((116*s,y,z),S,5.6)
    # exposed lower edge with transverse guards
    cheek('Haunch | keel',86,105,[(454,944),(484,929),(589,929),(627,959),(595,977),(452,966)],'black',2.5)
    for i in range(5):
        y=472+24*i
        cheek('Keel | rib',103,113,[(y,941),(y+7,961),(y+21,961),(y+14,941)],'metal',1.5)
    for y in (105,142,179):
        block('Crown | index',(s*32,y,1178),(46,16,4),'sand',.75)
# rear face
sliceY('Heel | gasket',648,687,octo(100,935,1115,28,18),'black',3)
sliceY('Heel | recessed plate',684,709,octo(96,940,1111,28,17),'sand',3.2)
sliceY('Heel | shield',702,714,octo(85,954,1099,25,18),'sand_dark',3.1)
sliceY('Heel | inset',710,716,octo(59,978,1089,20,21),'dark',2.5)
sliceY('Heel | display',713,720,rect(0,1051,46,22,8),'metal',2)
sliceY('Heel | dark lens',719,722,rect(0,1051,41,17,7),'black',1.4)
sliceY('Heel | indicator',721,723,rect(0,1051,20,3.8,2),'cyan',.6)
for s in (-1,1):
    fast((74*s,713,1071),Y)
    fast((66*s,713,992),Y)
for y in [0]:
    for j in range(3):
        block('Heel | recess',(0,717,994+j*9),(61,4,4),'black',1.6)
# Twin grips on swept rear outriggers. All nonfunctional prop details.
def qexp(w,t):
    return copysign(abs(w)**t,w)
for s in (-1,1):
    S=X*s
    # sculptural outer frame and two-tone inset
    def support(k,z1,z2,pts,m,b):
        if z1>=1040:
            hull(k,[[(s*x,y,z+.322*(y-683)) for x,y in pts] for z in [z1,z2]],m,b)
        else:
            sliceZ(k,z1,z2,[(s*x,y) for x,y in pts],m,b)
    support('Yoke | forged beam',942,998,[(13,678),(14,712),(62,764),(125,807),(139,889),(183,891),(191,845),(180,776),(116,730),(86,685)],'metal',4)
    support('Yoke | top panel',994,1008,[(88,726),(93,742),(135,786),(147,856),(177,865),(181,841),(170,788)],'sand_dark',3)
    support('Yoke | lower fairing',931,948,[(37,690),(33,718),(84,762),(134,808),(144,893),(181,893),(185,855),(174,784),(134,761),(90,705)],'sand',3.3)
    support('Yoke | outer guard',947,983,[(154,760),(175,777),(184,843),(179,862),(192,858),(194,832),(185,778),(164,762)],'sand',2.55)
    for x,y,z in [(119,758,999),(147,796,1008),(163,825,1008)]:
        fast((x*s,y,z),Z,5.75)
    for p,d in [((186*s,803,966),V((.977*s,-.17,0))),((192*s,836,966),V((s,0,0)))]:
        fast(p,d,4.75)
    # angled black hand rests
    lower=V((s*162,886,912))
    upper=V((s*175,921,1151))
    u=(upper-lower).normalized();v=u.cross(S).normalized();w=v.cross(u).normalized()
    def gpoint(t,a=0,b=0):return lower+u*t+w*a+v*b
    def gripshape(k,sections,m,n=20,f=.78,smooth=True,bev=0,segments=1):
        hull(k,[[gpoint(t,qexp(cos(tau*i/n),f)*dx,qexp(sin(tau*i/n),f)*dy) for i in range(n)] for t,dx,dy in sections],m,bev,smooth,segments)
    gripshape('Grip | shoe',[(0,28,30),(5,32,34),(15,33,36),(43,32,36),(68,30,34),(74,27,32)],'dark',16,.65,False,1.9)
    gripshape('Grip | heel band',[(3,31,34),(11,34,36),(19,34,36),(22,32,35)],'sand',16,.72,False,1.6)
    gripshape('Grip | lower cap',[(69,29,32),(74,32,36),(81,32,36),(85,26,30)],'sand_dark',16,.72,False,1.3)
    gripshape('Grip | softer sleeve',[(73,25,26),(84,25,30),(104,24,28),(132,24.8,29),(160,25.8,30),(194,24.8,28.8),(212,24,28)],'rubber')
    for i in range(10):
        t=88+i*11.9
        r=25.2+1.6*sin(i*pi/9)
        gripshape('Grip | rib',[(t,r-.1,r+3.1),(t+1.8,r+1.2,r+4.4),(t+6.6,r+.9,r+4.1),(t+8.6,r-.2,r+3)],'leather',16,.83)
    gripshape('Grip | top band',[(204,25,30),(208,28,31),(216,30,34),(222,29,32)],'metal',16,.68,False,1.3)
    gripshape('Grip | copper edge',[(218,29,33),(223,30,34)],'bronze',16,.68,False,1.05)
    gripshape('Grip | impact cap',[(223,30,34),(232,30,34),(242,24,26)],'sand',16,.68,False,1.52)
    gripshape('Grip | insert',[(241,18,19),(244,16,17)],'dark',12,.84,False,1)
    fast(gpoint(244),u,6)
    # Uppers connect to the rear body via strongly swept short shoulders
    arm=[(63,661),(88,657),(126,693),(154,716),(180,858),(182,898),(153,907),(139,860),(120,747),(78,718)]
    support('Yoke | shoulders',1043,1080,arm,'dark',4)
    support('Yoke | shoulder plate',1075,1090,[(74,663),(88,665),(121,696),(148,717),(169,847),(154,859),(139,838),(121,735),(81,712)],'sand',3)
    support('Yoke | shoulder inset',1087,1092,[(126,714),(139,726),(156,822),(151,830),(142,815),(127,731)],'edge',1.8)
    for px,py in [(94,692),(144,747),(154,839)]:
        fast((s*px,py,1090+.322*(py-683)),V((0,-.322,1)),4)
    # outer collar over rear fairing
    cheek('Yoke | corner plate',81,110,[(642,1076),(647,1030),(680,994),(702,994),(723,1015),(723,1064),(696,1092),(659,1092)],'dark',3)
    cheek('Yoke | corner insert',108,116,[(655,1066),(655,1044),(685,1015),(710,1030),(710,1061),(688,1074),(668,1074)],'sand_dark',2)
    disc('Yoke | disc',V((s*114,685,1046)),V((s*119,685,1046)),19,'edge',16,1.1)
    fast((119*s,685,1046),S,9)
    # heel protection and recess visible from the back
    d=V((0,1,-.146)).normalized()
    a=gpoint(45)+d*35.8
    disc('Grip | heel insert',a-d*4,a+d*1.1,13.4,'edge',12,.87)
    disc('Grip | heel insert',a,a+d*1.8,10.2,'dark',12,.8)
    fast(a+d*1.7,d,6)
    d=V((-.564*s,.826,0));a=V((92*s,784,968))
    block('Yoke | aft trim',a,(66,7,30),'sand_dark',3,(0,0,.599*s))
    block('Yoke | aft insert',a+d*4,(48,4,18),'dark',2,(0,0,.599*s))
    for f in [-1,1]:
        fast(a+d*6+V((.826*s,.564,0))*16*f,d,4.2)
    fast((62*s,616,1157.5),V((0,.4714,1)),4.9)
for i in range(3):
    y=595+12.0*i
    block('Crown | heel groove',(0,y,1178-.4714*(y-572)),(86-9*i,6,3),'edge',1.48,(-.4405,0,0))

# Cable loop, a visual echo of the hanging cord in the silhouette reference.
def curve(a,b,c,d):
    vv=[Vector(p) for p in (a,b,c,d)]
    return [sum((vv[i]*v for i,v in enumerate(((1-t)**3,3*t*(1-t)**2,3*t*t*(1-t),t**3))),Vector((0,0,0))) for t in np.linspace(0,1,25)]
for name,x,off,th,material in [('Outer coil',-.099,.0,.013,'rubber'),('Braided coupling',-.079,-.027,.0075,'leather')]:
    p=curve((x,.654,.928),(x,.66,.54+off),(-.095,.27,.54+off),(-.099,.266,.783))
    line(name,p,th,material,n=12)
    rod('Plug',(x,.654,.9),(x,.654,.957),th*1.65,'metal',12,.002)
    rod('Plug',(-.099,.266,.743),(-.099,.266,.93),th*1.6,'black',12,.002)
    for t in [.776,.789,.896]:
        rod('Adapter',(-.099,.266,t),(-.099,.266,t+.012),th*1.88,'metal',10,.001)
    if x==-.099:
        for i in [*range(1,4),*range(18,23)]:
            v=p[i];axis=(p[i+1]-p[i-1]).normalized()
            rod('Cord collar',v-axis*.004,v+axis*.004,.015,'edge' if i in (3,18) else 'metal',12,.00075)
box('Cord anchor',(-.081,.265,.92),(.076,.097,.063),'dark',.006)
