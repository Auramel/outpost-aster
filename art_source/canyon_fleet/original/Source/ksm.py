# KSM service drone. Dimensions in millimetres, front -Y.
from math import *
from mathutils import Vector
V=Vector
X,Y,Z=[V(p) for p in ((1,0,0),(0,1,0),(0,0,1))]
def at(p): return V(p)*.001
def build(k,vs,fs,m,b=0,s=False):
    return mesh(k,[at(p) for p in vs],fs,m,b*.001,s,segments=1)
def loft(k,rows,m,b=0,s=True):
    n=len(rows[0]); end=len(rows)*n
    fs=[list(range(n))[::-1],list(range(end-n,end))]
    for j in range(0,end-n,n):
        for i in range(n):
            l=j+i;r=j+(i+1)%n
            fs.append([l,r,r+n,l+n])
    return build(k,sum(rows,[]),fs,m,b,s)
def wire(k,pts,r,m,n=6,closed=False):
    return line(k,[at(p) for p in pts],r*.001,m,n,closed)
def cyl(k,p,q,r,m,n=16,b=.6):
    ob = rod(k,at(p),at(q),r*.001,m,n,b*.001 if r>=20 and b>=.7 else 0)
    for mod in ob.modifiers:
        if mod.type=='BEVEL':mod.segments=1
    return ob
def orb(k,p,d,m,n=20,v=12):
    return ball(k,at(p),at(d),m,n,v)
def cube(k,p,d,m,b=1.6,rot=(0,0,0)):
    return box(k,at(p),at(d),m,b*.001,rot)
def bolt(p,d,r=4):
    p=V(p);d=V(d).normalized()
    cyl('Flush socket',p-4*d,p+1*d,r,'metal',10,.32)
    cyl('Hex',p+.84*d,p+1.53*d,.58*r,'black',6,.1)
def sp(t,a=1):return copysign(abs(t)**a,t)
def hw(y,ks):
    for a,b in zip(ks,ks[1:]):
        if y<=b[0]:
            f=min(max((y-a[0])/(b[0]-a[0]),0),1)
            return tuple(x+(u-x)*f for x,u in zip(a[1:],b[1:]))
    return tuple(ks[-1][1:])
def hoop(p,d,rad,t,m,n=28):
    p=V(p);v=V(d).normalized()
    if abs(v.x)<.8:u=v.cross(X).normalized()
    else:u=v.cross(Z).normalized()
    w=v.cross(u)
    wire('Annular seat',[p+rad*(u*cos(tau*i/n)+w*sin(tau*i/n)) for i in range(n)],t,m,5,True)
def hullpoint(y,a,keys,e=0,power=1):
    w,d,z,x=hw(y,keys)
    return V((x+(w+e)*sp(sin(a),power),y,z+(d+e)*sp(cos(a),power)))
def body(k,keys,m,n=32,power=1):
    loft(k,[[hullpoint(row[0],j*tau/n,keys,0,power) for j in range(n)] for row in keys],m)
def skin(k,keys,limits,m,n=9,e=4,th=6,power=1,b=1.6,s=True):
    # panels follow skin with a narrow turned-over lip
    rows=[]
    for y,a,c in limits:
        angles=[radians(a+(c-a)*j/n) for j in range(n+1)]
        rows.append([hullpoint(y,u,keys,e,power) for u in angles]+[hullpoint(y,u,keys,e-th,power) for u in reversed(angles)])
    rows2=[];fs=[]
    w=2*(n+1)
    for i in range(len(rows)-1):
        for j in range(w):
            l=i*w+j;r=i*w+(j+1)%w;fs.append([l,r,r+w,l+w])
    for h in (0,(len(rows)-1)*w):
        for i in range(n):
            fs.append([h+i,h+i+1,h+w-2-i,h+w-1-i])
    return build(k,sum(rows,[]),fs,m,b,s)
def disk(k,p,q,r,m,n=32,b=1):
    ob=cyl(k,p,q,r,m,n,b)
    for face in ob.data.polygons:
        face.use_smooth=len(face.vertices)==4
    return ob
def strut(k,p,q,a,b,m,depth=1,width=1,axis=X,n=12,power=.72):
    p=V(p);q=V(q); d=(q-p).normalized()
    v=d.cross(axis).normalized();u=v.cross(d).normalized()
    def row(pos,r):
        return [pos+r*(width*u*sp(sin(tau*i/n),power)+depth*v*sp(cos(tau*i/n),power)) for i in range(n)]
    loft(k,[row(p,a*.94),row(p.lerp(q,.09),a),row(p.lerp(q,.91),b),row(q,b*.94)],m,0,True)
# monocoque
shell=[(-451,161,161,-26,0),(-442,171,172,-26,0),(-411,182,189,-23,0),(-359,199,210,-18,0),(-290,210,226,-10,0),(-182,215,234,-5,0),(-75,212,227,0,0),(12,201,207,14,0),(90,177,177,34,0),(172,147,138,52,0),(240,123,107,63,0),(270,91,76,71,0)]
body('Hull | integral frame',shell,'dark',48)
# curved amber observation dome and bolted pressure rings
dome=[(-433-142*sin(radians(u)),170*cos(radians(u)),170*cos(radians(u)),-26,0) for u in [89.45,86,80,74,68,62,56,50,44,38,32,26,20,14,7,1]]
body('Optical hemisphere',dome,'visor',64)
def mainring(y0,y1,r,m,b=1.7):
    disk('Dome seal',(0,y0,-26),(0,y1,-26),r,m,56,b)
mainring(-465,-444,169,'rubber')
mainring(-463,-453,174,'sand_light')
mainring(-454,-428,181,'metal')
mainring(-451,-428,184,'sand_light')
mainring(-427,-417,186,'sand')
for i in range(12):
    a=tau*(i+.33)/12;u=V((sin(a),0,cos(a)))
    p=V((0,-438,-26))
    bolt(p+184*u,u,3.8)
    if i%3==0:
        q=p+184*u
        cube('Bezel relief',q,(35,14,4),'dark',1.8,(0,a,0))
        cube('Bezel lock',q+2*u,(24,9,3),'steel',1.4,(0,a,0))
for s in (-1,1):
    def cover(label,limits,m='sand',e=5,n=9,b=1.75):
        skin(label,shell,[(t,a*s,c*s) for t,a,c in limits],m,n,e,e+4,1,b)
    cover('Hull | tapered bow',[(-422,.45,62),(-412,.45,59),(-359,.45,47),(-290,.45,39),(-248,.45,36),(-245,.45,34)])
    cover('Hull | flange',[(-427,63,114),(-411,62,110),(-374,61,107),(-360,63,108),(-290,61,114),(-232,62,110),(-180,77,104)],'sand_dark',5)
    cover('Hull | side crown',[(-391,68,88),(-380,65,91),(-365,65,90),(-360,65,90),(-290,63,87),(-243,64,81),(-212,68,78)],'sand_light',14,5)
    cover('Hull | lower mantle',[(-423,115,179.6),(-405,113,179.6),(-360,110,179.6),(-290,117,179.6),(-226,113,179.6),(-182,109,179.6),(-74,111,179.6),(10,132,179.6)],'sand',5)
    cover('Hull | eye well',[(-418,62,63),(-358,45,63),(-305,38,63),(-301,38,60)],'black',1.7)
    for a in (55,58,61):
        wire('Headlamp | shroud',[hullpoint(y,radians(a*s),shell,2.4) for y in (-373,-360,-333,-311)],2,'metal')
    for y,a,r in [(-382,56,11),(-334,54,6)]:
        u=V((s*.78,-.31,.53)).normalized()
        p=hullpoint(y,radians(a*s),shell,3)
        cyl('Running lamp',p-5*u,p+5*u,r,'edge',16)
        cyl('Running lamp | glass',p+4*u,p+6*u,r*.68,'cyan' if r>7 else 'glass',16)
    cover('Hull | lower trim',[(-409,126,150),(-360,126,145),(-288,129,141),(-222,129,141)],'sand_dark',9,5)
    cover('Hull | upper longiron',[(-299,38,62),(-280,36,62),(-236,33,62),(-181,32,64),(-75,31,66),(23,33,65),(89,35,62),(142,36,54)],'sand',6)
    for t in [-275,-253,-179,-92,2]:
        wire('Hull joint',[hullpoint(t,radians(a*s),shell,6.1) for a in range(35,63,3)],1.05,'dark',5)
    for y in (-369,-299):
        wire('Hull | hinge seam',[hullpoint(y,radians(a*s),shell,14,.975) for a in range(66,88,3)],1.35,'edge')
    for y,a in [(-373,100),(-360,40),(-201,137),(-322,158)]:
        u=V((sin(radians(a*s)),-.24,cos(radians(a*s))))
        bolt(hullpoint(y,radians(a*s),shell,5.4),u,4.0)
# arched dorsal housing
back=[(-342,52,26,154,0),(-329,80,38,161,0),(-282,110,54,181,0),(-214,132,61,197,0),(-135,144,63,201,0),(-45,151,65,202,0),(31,159,68,190,0),(113,143,69,166,0),(229,121,59,135,0),(340,77,32,114,0),(419,30,11,101,0),(437,4,4,98,0)]
body('Dorsal cowl',back,'sand',36,.87)
for s in (-1,1):
    skin('Dorsal glass inset',back,[(-332,5*s,61*s),(-283,8*s,54*s),(-214,11*s,45*s),(-168,21*s,33*s)],'dark',7,3,7,.87,1.3)
    skin('Dorsal keel',back,[(31,s*1,s*86),(112,s*1,s*93),(230,s*1,s*76),(340,s*1,s*73),(420,s*1,s*65)],'sand_dark',10,3.4,6,.87,1.4)
    for y,a in [(-130,35),(-67,35)]:
        pt=hullpoint(y,radians(s*a),back,0,.87)
        ob=orb('Dorsal intake',pt,(24,35,7),'black',20,8);ob.rotation_euler.y=.28*s
        for dt in [-12,0,12]:
            cyl('Radiator',pt+V((-18,dt,6.1+5*s)),pt+V((18,dt,6.1-5*s)),1.6,'metal',6,.1)
# Tail axial duct
duct=[(130,100,92,7,0),(200,113,111,7,0),(264,124,122,10,0),(451,135,132,10,0),(531,136,135,10,0),(545,132,132,10,0)]
body('Axial propulsor | outer',duct,'dark',44)
for y,rad in [(294,125),(316,126),(499,136),(529,136)]:
    hoop((0,y,10),Y,rad,2.1,'metal',44)
disk('Turbine counterbore',(0,543,10),(0,549,10),127,'black',44,2)
hoop((0,546,10),Y,124,6,'edge',40)
hoop((0,551,10),Y,111,2,'bronze',36)
for j in range(16):
    t=j*tau/16
    u=V((sin(t),0,cos(t)));v=u.cross(Y)
    p=V((0,549,10))
    vs=[p+36*u+6*v,p+104*u,p+111*u-24*v,p+39*u-10*v]
    loft('Impeller | vane',[vs,[q+Y*h for q,h in zip(vs,[4,2,7,10])]],'metal',.75,False)
disk('Impeller | plate',(0,545,10),(0,559,10),44,'edge',24)
orb('Impeller | hub',(0,554,10),(35,20,35),'dark',16,8)
# Twin intake nacelles and independently tilting pitot wings
for s in (-1,1):
    S=X*s
    # low contoured cheek
    cheek=[(-333,7,28,-111,131*s),(-310,37,77,-79,153*s),(-278,61,103,-55,166*s),(-216,80,113,-32,177*s),(-135,83,115,-26,182*s),(-45,81,105,-19,181*s),(33,73,87,-3,174*s),(98,56,66,33,157*s),(160,44,40,58,150*s),(184,19,19,79,141*s)]
    body('Vector shroud',cheek,'sand_dark',20,.74)
    skin('Vector shroud | flank',cheek,[(-278,53*s,140*s),(-223,39*s,139*s),(-135,45*s,150*s),(-46,50*s,118*s),(35,52*s,93*s),(94,60*s,76*s)],'sand',8,6,9,.74,2)
    # Stepped cooling lips and panel relief
    for a,r,m,e in [(60,5.75,'dark',6.5),(66,1.3,'edge',6.1)]:
        path=[hullpoint(y,radians((a+da)*s),cheek,e,.74) for y,da in [(-178,-3),(-135,0),(-90,0),(-45,0),(11,5),(33,7)]]
        wire('Vector | lip',path,r,m)
    wire('Vector | reinforcement',[hullpoint(y,radians(a*s),cheek,6,.74) for y,a in [(-211,47),(-237,53),(-248,61),(-259,74),(-265,93),(-263,110),(-247,121),(-221,128),(-200,133)]],1.2,'edge')
    for y in (-168,-145,-122):
        pts=[hullpoint(y+v,radians(a*s),cheek,6,.74) for v,a in [(6,86),(2,90),(-2,98),(-3,107),(-2,115)]]
        wire('Convection slit',pts,4.6,'black',7)
    p=hullpoint(-202,radians(77*s),cheek,5,.74)
    disk('Utility marker',p-3*S,p+3*S,11,'metal',16)
    disk('Utility marker | bezel',p+2*S,p+5*S,8,'black',16)
    disk('Utility marker | lens',p+4*S,p+6*S,5,'amber',12)
    bolt(hullpoint(-248,radians(79*s),cheek,6,.74),S,3.8)
    # Down-and-aft attitude thrusters
    origin=V((s*155,-44,-61))
    direction=V((s*.092,.933,-.404)).normalized()
    disk('Vector | motor',origin-17*direction,origin+139*direction,91,'dark',28,3.2)
    disk('Vector | transition',origin+132*direction,origin+148*direction,89,'edge',28)
    disk('Vector | nozzle',origin+147*direction,origin+156*direction,85,'black',28)
    hoop(origin+154*direction,direction,76,3.4,'metal',24)
    hoop(origin+155*direction,direction,54,4,'bronze',24)
    disk('Vector | pivot',origin+88*S,origin+100*S,35,'metal',20)
    disk('Vector | rotor',origin+99*S,origin+105*S,28,'dark',20)
    bolt(origin+105*S,S,9)
    # Long clamshell over swing axis
    armoured=[(-181,9,10,89,181*s),(-152,38,53,119,189*s),(-117,59,76,134,193*s),(-78,72,81,138,196*s),(-17,77,82,141,196*s),(61,75,79,144,191*s),(135,66,69,150,180*s),(192,50,53,153,163*s),(211,36,39,156,154*s)]
    body('Tilt cradle',armoured,'sand',24,.77)
    skin('Tilt cradle | crown',armoured,[(-133,3*s,85*s),(-111,0,85*s),(-78,0,85*s),(-19,0,85*s),(39,12*s,85*s),(108,34*s,74*s)],'sand_light',7,3.1,7,.77)
    for y in (-66,-5,89,143):
        wire('Cradle | seam',[hullpoint(y,radians(a*s),armoured,(2.75 if y<0 else .38),.77) for a in range(-48,140,9)],1.0,'dark',5)
    pts=[hullpoint(y,radians(a*s),armoured,2.4,.77) for y,a in [(-104,38),(-78,39),(-20,40),(29,47)]]
    wire('Cradle | slot',pts,6,'dark')
    wire('Cradle | inlet',[t+2*S for t in pts],3,'black')
    for y,a in [(-108,73),(-105,113),(35,97),(93,109)]:
        bolt(hullpoint(y,radians(a*s),armoured,3,.77),S,3.7)
    wire('Pod | latch edge',[hullpoint(y,radians(a*s),armoured,2.4,.77) for a,y in [(86,-99),(86,-69),(86,-27),(86,12),(86,37)]],1.15,'edge')
    # Rear spindle wrapping the cowl
    tail=[(164,55,53,148,166*s),(191,53,50,149,164*s),(207,50,42,150,161*s),(269,35,27,147,157*s),(358,14,12,138,149*s),(394,8,7,135,146*s)]
    body('Sweep tail',tail,'sand_dark',16,.7)
    wire('Sweep | trim',[hullpoint(y,radians(122*s),tail,0,.7) for y in (200,213,260,358,390)],2.2,'edge')
    disk('Cradle | seal',(s*164,183,149),(s*164,192,149),55,'edge',24)
    # forked pitch control
    o=V((s*243,113,196));rotor=V((s*.69,-.38,.618)).normalized()
    orb('Rotor | seat',o,(49,54,51),'dark',20,10)
    for v,w,r,m in [(17,32,49,'black'),(30,46,46,'metal'),(44,59,43,'sand_light'),(57,61,26,'edge'),(60,64,23,'sand')]:
        disk('Rotor | clutch',o+v*rotor,o+w*rotor,r,m,24)
    for i in range(3):
        q=rotor.cross(Z).normalized()
        v=q*cos(i*tau/3)+rotor.cross(q)*sin(i*tau/3)
        bolt(o+59*rotor+34*v,rotor,3.3)
    # blade spar and telescoping swept aerofoil
    tip=V((s*395,317,348))
    strut('Wing | root',o,tip,21,28,'metal',1,.84,X,10)
    direction=(tip-o).normalized()
    for f in [.23,.31,.64,.82,.955]:
        q=o.lerp(tip,f)
        disk('Wing | hinge',q,q+direction*4,24+f*7,'dark',12,.8)
    span=[(363,280,330,19,23),(394,311,347,27,39),(418,342,350,28,69),(450,382,346,26,91),(494,431,382,25,91),(555,500,459,22,78),(606,554,520,18,57),(650,594,579,12,31),(669,607,585,10,35)]
    def wingrow(info,adj=0):
        x,y,z,th,h=info
        axis=V((s*.714,-.700,0))
        v=V((s*x,y,z))
        return [v+axis*(th+adj)*a+Z*(h+adj)*b+Y*h*.385*b+S*h*.17*b for a,b in [(-.26,-1),(.29,-1),(.8,-.81),(1,-.38),(.98,.28),(.72,.76),(.35,.984),(-.21,1),(-.71,.82),(-1,.27),(-1,-.4),(-.71,-.79)]]
    loft('Wing | graphite spar',[wingrow(a) for a in span],'dark',1.8)
    def skinside(k,span,ii,jj,delta,m):
        rows=[]
        for a in span:
            aa=wingrow(a,delta);bb=wingrow(a,-2.5)
            rows.append(aa[ii:jj]+list(reversed(bb[ii:jj])))
        loft(k,rows,m,1.3,True)
    skinside('Wing | upper blade',span[2:],4,11,3.3,'sand')
    skinside('Wing | stabilizer',span[3:],0,4,3.1,'sand_dark')
    skinside('Wing | fairing',span[2:6],3,6,5,'sand_light')
    wire('Wing | shoulder accent',[wingrow(a,4.1)[4] for a in span[2:6]],2.5,'edge')
    wire('Wing | leading edge',[wingrow(r,3)[7] for r in span[2:]],2.5,'edge')
    wire('Wing | trailing edge',[wingrow(r,2)[1] for r in span[3:]],1.9,'edge')
    wire('Wing | spline',[wingrow(r,3.3)[3] for r in span[3:]],1.66,'metal')
    for j in [5,7]:
        wire('Wing | joint',wingrow(span[j],3.1)[4:11],.96,'metal')
    for j in [5,7]:
        wire('Wing | slot',[wingrow(span[j],4.6)[4],wingrow(span[j],4.6)[5],wingrow(span[j],4.4)[6]],1.15,'edge')
    # dual telemetry probes
    q=V((s*209,78,214));w=q+V((s*15,58,122))
    cyl('Transponder',q-Z*12,q+Z*8,7,'dark')
    cyl('Transponder',q,w,1.9,'metal',7,.1)
    cyl('Transponder | tip',w-Z*4,w+Z*7,3.2,'edge',8)
# upper mast
p=V((0,-93,253));d=V((0,.335,.942)).normalized()
for a,b,r,m in [(-19,12,13,'metal'),(12,40,7,'dark'),(38,70,5.3,'metal'),(68,310,3.7,'dark'),(306,369,6,'edge')]:
    cyl('Uplink | whip',p+a*d,p+b*d,r,m,10)
strut('Uplink | winglet',p+d*308,p+d*377,6.6,12.5,'dark',.91,.56)
strut('Uplink | band',(0,-164,237),(0,-109,365),7,8,'sand_dark',1.3,.57)
# Gimballed undernose camera
eye=V((0,-318,-346))
for a,b,r,m in [(-189,-235,69,'sand_dark'),(-234,-249,59,'metal'),(-247,-282,47,'dark'),(-275,-292,57,'edge')]:
    disk('EO | neck',(0,-318,a),(0,-318,b),r,m,20,1.3)
for j in range(3):
    hoop((0,-318,-249-10*j),Z,48,3,'rubber',18)
orb('EO | inner ball',eye,(82,88,77),'dark',24,14)
for s in (-1,1):
    S=X*s
    disk('EO | pivot',eye+S*60,eye+S*83,40,'edge',20)
    disk('EO | pivot top',eye+S*82,eye+S*86,32,'black',18)
    disk('EO | pivot guard',eye+S*85,eye+S*89,28,'sand',18)
    disk('EO | pivot plug',eye+S*88,eye+S*91,13,'metal',16)
    for i in range(3):
        q=eye+S*89+(Y*sin(i*tau/3)+Z*cos(i*tau/3))*20
        bolt(q,S,3.8)
    keys=[(-378,61,60,-345,0),(-346,81,75,-345,0),(-312,86,80,-344,0),(-276,76,71,-344,0),(-247,54,51,-344,0)]
    skin('EO | split cowling',keys,[(-376,38*s,124*s),(-348,24*s,151*s),(-312,14*s,154*s),(-276,26*s,151*s),(-247,51*s,127*s)],'sand',10,1,7,.94,1.3)
for p,q,r,m in [(52,65,58,'metal'),(64,78,52,'dark'),(77,81,48,'sand_dark'),(80,87,44,'rubber')]:
    disk('EO | optic',eye-Y*p,eye-Y*q,r,m,24)
orb('EO | glass',eye-85*Y,(40,13,40),'glass',24,10)
hoop(eye-88*Y,Y,35,2,'bronze',24)
disk('EO | autofocus',eye-93*Y,eye-98*Y,19,'black',16)
orb('EO | primary aperture',eye-Y*98,(15,4,15),'glass',14,8)
wire('Power tail',[(0,-271,-273),(0,-248,-271),(0,-222,-261),(0,-205,-211)],5,'rubber')
# Belly service module and articulated reach arm
ped=V((0,-68,-219));pivot=V((0,13,-345));elbow=V((0,490,-275));wrist=V((0,501,-367))
strut('Actuator | cradle',(0,-155,-194),(0,58,-183),50,73,'dark',.88,1.44)
cube('Actuator | underside',(0,-75,-234),(128,188,47),'sand_dark',11,(.06,0,0))
for s in (-1,1):
    S=X*s
    strut('Actuator | fork',ped+S*54,pivot+S*48,20,13,'metal')
    strut('Actuator | strut',V((0,39,-171))+S*43,pivot+S*40,24,17,'dark')
    wire('Actuator | conduit',[ped+S*70,ped+S*80-Z*24,ped+S*80+Y*43-Z*24,ped+S*77+Y*65-Z*17,ped+S*76+Y*74+Z*42],4,'rubber')
    for i in range(3):
        q=ped+S*63+V((0,-50+39*i,-10))
        bolt(q,S,5)
    for p,r,h in [(pivot,46,54),(elbow,28,30),(wrist,23,26)]:
        disk('Elbow | bushing',p,p+S*h,r,'dark',20)
        disk('Elbow | collar',p+S*(h-5),p+S*(h+4),r*.75,'edge',18)
        disk('Elbow | cap',p+S*(h+3),p+S*(h+7),r*.56,'sand_dark',16)
        bolt(p+S*(h+7),S,.23*r)
def linkpt(u):return pivot.lerp(elbow,u)
strut('Arm | main carriage',pivot,elbow,30,18,'dark',.87,1)
strut('Arm | servo',linkpt(.095),linkpt(.343),38,26,'metal',.97,.91)
strut('Arm | mid piston',linkpt(.36),linkpt(.71),25,17,'sand_dark',.98,1)
direction=(elbow-pivot).normalized()
for i,r in [(0.235,34),(.335,26),(.482,26),(.54,23),(.62,22),(.695,21),(.79,20),(.88,21)]:
    q=linkpt(i)
    cyl('Arm | ferrule',q,q+direction*5,r,'dark',14)
for s in (-1,1):
    S=X*s
    p=linkpt(.22)+S*28
    orb('Arm | servo flange',p,(11,40,22),'black',12,6)
    cube('Arm | servo plate',p+S*10,(7,45,21),'edge',3,(.146,0,0))
    strut('Arm | sliding contact',linkpt(.64)+S*7+Z*13,elbow+S*8+Z*7,8,7,'steel')
    wire('Arm | guide',[linkpt(.25)+S*25-Z*14,linkpt(.70)+S*19-Z*23,linkpt(.85)+S*19-Z*19,elbow+S*19],3.7,'metal')
    strut('Arm | clevis',elbow+S*18,wrist+S*18,16,12,'dark')
strut('Arm | flexure',elbow,wrist,19,17,'black')
for i in range(3):
    q=wrist.lerp(elbow,.3+i*.16)
    disk('Arm | flexure bellows',q,q+Z*8,24,'rubber',14)
wire('Arm | service loop',[elbow-Y*27,elbow-Y*47-Z*38,wrist-Y*79+Z*32,wrist-Y*112-Z*2,wrist-Y*120-Z*43],5,'rubber')
# Utility beam with recessed power distribution
hand=V((0,56,-505));end=V((0,516,-393));u=(end-hand).normalized();v=X.cross(u)
def tool(t,a=0,b=0): return hand+u*t+X*a+v*b
def profile(k,sections,m,p=.82,n=16):
    loft(k,[[tool(t,rx*sp(sin(j*tau/n),p),rz*sp(cos(j*tau/n),p)) for j in range(n)] for t,rx,rz in sections],m)
profile('Manipulator | beam',[(9,55,54),(21,59,58),(43,57,57),(80,51,50),(160,40,39),(256,34,32),(401,27,24),(454,31,29),(474,28,28),(485,15,16)],'sand')
strut('Manipulator | wrist block',tool(425,0,10),wrist,24,30,'sand_dark')
for p,q,r,m in [(0,18,59,'dark'),(13,20,60,'edge'),(-9,3,53,'metal'),(-13,-7,44,'black')]:
    disk('Manipulator | rotator',tool(p),tool(q),r,m,24)
for s in (-1,1):
    S=X*s
    strut('Manipulator | rail',tool(53,34*s,34),tool(358,17*s,20),9,7,'edge',1,.76)
    for i in range(4):
        t=178+25*i
        c=tool(t,(38-1.6*i)*s,-8)
        cube('Manipulator | clip',c,(12,18,38),'dark',2,(.239,0,0))
        cube('Manipulator | latch',c+S*7,(6,10,26),'steel',1.4,(.239,0,0))
    for j in range(2):
        a=tool(85+j*18,s*(40-2*j),-34)
        cyl('Manipulator | intake',a,a+28*v,4.0,'black',8,0)
    # Two opposed insulated jaws with replaceable contact tips
    for side in (-1,1):
        p=tool(2,s*14,side*46)
        disk('Jaw | pivot',p,p+S*14,15,'metal',12)
        bolt(p+S*14,S,5)
    pts=[(-1,37),(-10,43),(-15,59),(-24,65),(-79,65),(-98,57),(-105,43),(-105,30),(-153,30),(-153,20),(-92,20),(-90,38),(-85,48),(-36,48),(-29,45),(-25,30),(-13,23),(-2,25)]
    for x in [-15,15]:
        loft('Jaw | curved prong',[[tool(t,x+h,b*s) for t,b in pts] for h in [-5.5,5.5]],'metal',1.8,False)
        strut('Jaw | bracket',tool(-12,x,44*s),tool(-42,x,31*s),6,4,'steel')
    cube('Jaw | traction plate',tool(-124,0,22*s),(40,53,6),'edge',1.1,(.239,0,0))
    for t in [-104,-116,-128,-140,-150]:
        cyl('Jaw | teeth',tool(t,-17,18*s),tool(t,17,18*s),2.6,'steel',6,.15)
    wire('Jaw | lead',[tool(-18,10,11*s),tool(-37,10,12*s),tool(-42,10,24*s),tool(-42,10,47*s)],2.3,'bronze')
