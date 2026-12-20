# External static scenery for the Aster balcony model
from math import *
u=.001
def P(pt):
    x,y,z=pt
    return (x*u,(y+30)*u,z*u)
def arc(a,r,z):
    return (cos(a)*r,sin(a)*r,z)
def rib(name,rs,m,b=0,q=2):
    nv=len(rs[0])
    faces=[tuple(range(nv-1,-1,-1)),tuple(range((len(rs)-1)*nv,len(rs)*nv))]
    for j in range(len(rs)-1):
        for i in range(nv):
            a,c=j*nv+i,j*nv+(i+1)%nv
            faces.append((a,c,c+nv,a+nv))
    return mesh(name,[P(p)for rr in rs for p in rr],faces,m,b*u,False,q)
def profile(name,rows,mat,bevel=1,n=48,q=1):
    return rib(name,[[arc((i+.5)*tau/n,r,z)for i in range(n)]for r,z in rows],mat,bevel,q)
def sector(name,p,a,w,mat,b=1,n=7,q=1):
    rs=[]
    for i in range(n+1):
        t=a+w*(i/n-.5)
        rs.append([arc(t,r,z) for r,z in p])
    return rib(name,rs,mat,b,q)
def cap(name,a,b,r,m,n=12,k=1,q=1):
    ob=rod(name,P(a),P(b),u*r,m,n,k*u)
    if k:ob.modifiers[0].segments=q
    return ob
def block(name,p,sz,m,b=1,rot=(0,0,0),q=1):
    return box(name,P(p),tuple(i*u for i in sz),m,b*u,rot,q)
def screw(p,d,r=6,m='metal',h=1.5):
    p=Vector(p);e=Vector(d).normalized()
    cap('Flush crown',p-9*e,p+h*e,r,m,8,0)
    cap('Recess',p+(h-.48)*e,p+(h+.23)*e,r*.53,'black',6,0)
def shield(name,T,shape,rows,m,b=2,q=2):
    return rib(name,[[T(a*s,h*t+offset,k)for a,h in shape]for s,t,offset,k in rows],m,b,q)
def trapezoid(name,rows,m,b=2,q=2):
    rs=[]
    for z,x,y,cut,shift in rows:
        rr=[(x-cut,y),(x,y-cut),(x,-y+cut),(x-cut,-y)]
        rs.append([(xx,yy+shift,z)for xx,yy in rr+[(-xx,yy) for xx,yy in rr[::-1]]])
    return rib(name,rs,m,b,q)
# Three-stage foot with shallow low-poly stepped edge
profile('Foundation trim',[(396,0),(414,6),(421,13),(421,20),(415,24)],'rubber',2,64)
profile('Plinth',[(412,17),(426,23),(426,35),(413,47),(384,59),(311,70)],'metal',1.8,64)
profile('Shadow line',[(415,39),(417,43),(400,53),(324,71),(301,71)],'black',1.25,64)
profile('Inner shelf',[(311,46),(313,78),(300,93),(281,98)],'dark',2,64)
# Outer landing pads and crown details
for i in range(8):
    a=tau*i/8
    sector('Deck skirt',[(297,53),(399,41),(420,41),(420,52),(395,70),(327,79),(299,77)],a,.746,'sand_dark',2.2,8)
    sector('Deck molding',[(309,58),(388,57),(398,68),(390,75),(329,84),(309,83)],a,.684,'sand',1.7,8)
    sector('Inset neck',[(295,62),(343,59),(350,79),(337,88),(293,88)],a,.185,'edge',2,3)
    for sign in (-1,1):
        t=a+sign*.254
        cap('Trim socket',arc(t,358,67),arc(t,358,82),19,'dark',16,1.4)
        cap('Crown ring',arc(t,358,81),arc(t,358,86),14,'steel',6,1.25)
        cap('Cap center',arc(t,358,84),arc(t,358,87),7,'black',6,0)
    if i%2==0:
        sector('Insert',[(359,72),(389,68),(389,77),(359,82)],a,.278,'metal',1.8,5)
        for j in (-2,-1,0,1,2):
            t=a+j*.044
            block('Deck ridge',arc(t,375,80),(24,9,6),'dark',1,(0,.15,t))
    else:
        sector('Panel seam',[(359,74),(384,70),(384,78),(359,82)],a,.211,'edge',.8,4)
        sector('Amber alloy strip',[(364,76),(376,74),(376,80),(364,82)],a,.161,'bronze',.75,4)
profile('Skirt',[(280,69),(293,83),(293,93),(273,112),(247,127),(226,129)],'sand_dark',2.2,48)
profile('Inner foot',[(243,96),(247,117),(229,137),(208,143)],'black',2.1,48)
for j in range(8):
    a=tau*(j+.5)/8
    sector('Apron facet',[(216,103),(285,87),(284,107),(251,138),(239,149),(209,149)],a,.716,'sand',2,6)
    sector('Apron chamfer',[(269,104),(284,95),(282,109),(273,118)],a,.615,'sand_light',1.25,6)
    for k in (-1,1):
        t=a+k*.218
        screw(arc(t,229,149),(0,0,1),7.3)
profile('Plinth inlay',[(210,115),(215,145),(212,157),(200,160)],'metal',2,48)
profile('Tonal band',[(207,154),(209,160),(206,165),(182,169)],'bronze',.9,48)
profile('Flared hub',[(184,156),(203,169),(196,186),(182,201)],'dark',2.4,32)
# Recessed load-bearing silhouette carved between shell fairings
trapezoid('Core',[(178,141,142,58,0),(208,142,138,63,0),(307,111,118,46,-7),(492,86,99,31,9),
        (562,92,106,38,12),(599,111,123,54,9),(629,112,118,54,2)],'dark',4)
for s in (-1,1):
    # side relief sculpting, shouldered shell with a long central facet
    def side(y,z,r):return (s*r,y,z)
    def cheek(name,rows,mat,bevel):
        rings=[]
        for z,y0,y1,r,t,b in rows:
            rings.append([side(y0,z,r-t),side(y0,z,r-b),side(y0+b,z,r),side(y1-b,z,r),side(y1,z,r-b),side(y1,z,r-t)])
        rib(name,rings,mat,bevel)
    cheek('Column cheek',[(191,-107,102,159,78,24),(222,-128,118,174,88,26),
        (346,-90,105,126,60,21),(476,-65,86,111,55,18),
        (529,-65,86,112,53,18),(595,-100,102,110,56,19),(613,-81,79,103,54,18)],'metal',3.3)
    cheek('Column shell',[(204,-89,93,167,42,19),(226,-111,108,186,46,22),
        (346,-73,95,142,38,19),(478,-49,75,126,30,17),
        (526,-49,75,126,30,17),(573,-81,91,129,38,16),(599,-73,69,117,43,13)],'sand',3.1)
    cheek('Flank step',[(257,-58,65,171,24,17),(276,-64,70,176,25,18),(346,-43,61,151,23,14),
        (478,-25,55,135,23,12),(524,-27,55,135,23,12),(551,-41,62,136,22,12),(569,-47,53,129,24,12)],'sand_dark',2)
    cheek('Flank cover',[(275,-40,48,175,18,10),(292,-43,55,175,23,13),(346,-34,51,156,20,11),
        (476,-18,45,141,16,10),(523,-19,45,141,18,10),(547,-32,46,142,18,10),(556,-35,40,139,15,10)],'sand',1.8)
    for y,z,r in [(-43,570,130),(58,560,129),(-44,365,141),(66,345,143),(-73,237,182),(75,237,182)]:
        screw(side(y,z,r),(s,0,.2),5.65)
    # Sharply cut slits with a contrasting metallic lip
    for j in range(4):
        h=478-18*j;rad=141.5+j*2.08
        block('Relief slit',side(13,h,rad),(7,32+2*j,8),'dark',1.4,(.12,.115*s,0))
        block('Relief lip',side(13,h-3,rad+3.4),(3.25,28+2*j,3.8),'edge',.8,(.12,.115*s,0))
    # lower taper
    def guard(x,z,r):return (x,s*(r+max(0,(512-z)*.19)),z)
    end_outline=[(-72,-181),(-95,-127),(-58,42),(-60,102),(-92,154),(-74,179),(74,179),(92,154),(60,102),(58,42),(95,-127),(72,-181)]
    shield('Column spine',guard,end_outline,[(1.04,1,404,58),(1,1,404,112),(.79,.94,404,123)],'sand_dark',3)
    chest=[(-61,-161),(-73,-132),(-40,22),(-46,104),(-65,149),(-56,167),(56,167),(65,149),(46,104),(40,22),(73,-132),(61,-161)]
    shield('Column face',guard,chest,[(1.02,1.02,410,94),(1,1,410,128),(.7,.944,410,136)],'sand',2.38)
    for k in (-1,1):
        screw(guard(35*k,537,136),(0,s,0),5)
        screw(guard(39*k,282,136),(0,s,.2),5)
    # insert between two taper rows
    endcut=[(-39,-58),(-32,-82),(32,-82),(40,-58),(24,83),(-24,83)]
    shield('Ceramic inset',guard,endcut,[(1,1,388,122),(1,1,388,138),(.85,.96,388,140)],'edge',2)
    shield('Graphite insert',guard,endcut,[(.81,.93,388,136),(.76,.92,388,142)],'dark',1.8)
    for k in range(6):
        block('Slot cap',guard(0,331+18*k,144),(42-3*k,7,9),'metal',1.4,(-.19*s,0,0))
# crown with layered rings
profile('Upper bell',[(141,565),(152,580),(164,605),(164,625),(153,631)],'metal',2,48)
profile('Bell lip',[(148,623),(160,629),(160,639),(151,642)],'bronze',1.3,48)
profile('Neck band',[(148,638),(153,645),(153,676),(149,691)],'black',1.5,48)
for j in range(12):
    a=(j+.5)*tau/12
    sector('Collar insert',[(144,643),(156,646),(157,666),(149,671)],a,.433,'metal',1.4,4)
profile('Crown',[(138,670),(158,680),(166,693),(161,707),(145,717)],'sand_dark',2,40)
trapezoid('Upper saddle',[(687,133,103,54,0),(718,155,116,42,0),(743,184,121,39,0),(791,201,122,38,0),(821,176,109,32,0)],'dark',5)
trapezoid('Saddle casing',[(712,140,109,43,0),(741,182,124,44,0),(777,184,123,43,0),(792,174,122,42,0)],'sand',4)
trapezoid('Cradle liner',[(772,152,105,24,0),(822,148,107,30,0),(837,127,99,22,0)],'metal',4)
for s in (-1,1):
    def side(y,z,r):return (s*r,y,z)
    shape=[(-73,-165),(-117,-106),(-121,41),(-83,122),(-43,157),(42,156),(89,121),(120,52),
           (118,-112),(66,-171)]
    shield('Fork frame',side,shape,[(.97,1,898,129),(1,1,898,159),(.97,.98,898,207),(.81,.91,902,222)],'metal',4.15)
    shape2=[(-66,-143),(-108,-99),(-116,49),(-84,113),(-24,145),(32,144),(93,98),(116,32),(106,-99),(62,-153)]
    shield('Fork cover',side,shape2,[(1,1,897,182),(1,1,897,218),(.87,.914,897,237)],'sand',4.7)
    plate=[(-79,57),(-58,79),(62,79),(80,56),(65,-56),(41,-74),(-33,-74),(-71,-56)]
    shield('Fork footing',side,plate,[(1,1,841,219),(1,1,841,239),(.86,.85,841,245)],'sand_dark',3)
    shield('Fork facing',side,plate,[(.84,.85,841,239),(.79,.81,841,248)],'sand',2.64)
    for dy in (-38,38):screw(side(dy,809,248),(s,0,0))
    # circular outer rosette
    for rx,ry,r,m,n,b in [(116,149,91,'rubber',36,2),(135,187,102,'dark',36,3),(195,241,107,'dark',40,3),
                           (237,248,99,'sand_dark',40,2),(246,252,95,'sand_light',40,1.25),(251,264,90,'sand',40,2),
                           (263,269,68,'metal',36,1.75),(268,271,61,'bronze',36,1.2),(269,277,53,'dark',36,1.36),
                           (276,280,38,'edge',12,1.35),(278,284,28,'metal',12,1.4)]:
        cap('Pivot detail',side(0,980,rx),side(0,980,ry),r,m,n,b)
    for j in range(6):
        t=(j+.5)*tau/6
        screw(side(79*cos(t),980+79*sin(t),264),(s,0,0),5.8)
    for y in (-83,83):
        screw(side(y,852,237),(s,0,0))
    block('Tiny indicator rim',side(0,849,249),(7,75,18),'dark',2.9,q=2)
    block('Status light',side(-9,849,253),(5,47,7),'cyan',1.7,q=2)
    block('Status dot',side(23,849,253),(5,8,7),'ivory',1.2)
    for z in [806,841,876]:
        block('Front bevel tab',side(-118,z,172),(39,10,12),'sand_dark',2.2,(.04,0,0))
