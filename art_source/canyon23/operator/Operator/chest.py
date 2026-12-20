# Upper body. All distances in this file are in millimetres.
def u(v):
    return tuple(t*.001 for t in v)

def plate(name,grid,depth,mat='sand',bevel=1.5,segments=2):
    # A grid of points on the outside of a hard shell, and its inner offset
    nr, nc=len(grid),len(grid[0])
    verts=[Vector(pt) for row in grid for pt in row]
    n=len(verts)
    d=Vector(depth)
    faces=[]
    for r in range(nr-1):
        for c in range(nc-1):
            t=r*nc+c
            f=(t,t+1,t+nc+1,t+nc)
            faces.extend((f,tuple(v+n for v in reversed(f))))
    rim=[*range(nc),*range(2*nc-1,n,nc),*range(n-2,n-nc-1,-1),*range(n-2*nc,0,-nc)]
    for i,t in enumerate(rim):
        s=rim[(i+1)%len(rim)]
        faces.append((t,t+n,s+n,s))
    if (verts[1]-verts[0]).cross(verts[nc]-verts[0]).dot(d)>0:
        faces=[tuple(reversed(f)) for f in faces]
    return mesh(name,[u(v) for v in verts]+[u(v+d) for v in verts],faces,mat,bevel*.001,False,segments)

def block(name,at,dims,mat='sand',b=1.5,r=(0,0,0),segments=2):
    return box(name,u(at),u(dims),mat,b*.001,r,segments)

def pin(name,at,direction=(0,-1,0),r=4,tone='metal',hole=True):
    dv=Vector(direction).normalized()
    p=Vector(at)
    def disc(a,b,rad,color,n):
        rod(name,u(p+dv*a),u(p+dv*b),rad*.001,color,n,0)
    disc(-3,0.65,r,'rubber',12)
    disc(0.25,1.35,r*.78,tone,10)
    if hole: disc(1.25,1.56,r*.4,'black',6)

def tube(name,verts,r,mat,n=6,closed=False):
    return line(name,[u(p) for p in verts],r*.001,mat,n,closed)

def textile(name,rows,mat,center=0,mode=0,n=40):
    # Offset wavy rings, including the valleys of the folds
    vs=[]
    for j,(z,xr,yr) in enumerate(rows):
        for i in range(n):
            a=i*tau/n
            if mode==1:
                dz=2.3*cos(3*a+z*.04)+1.2*sin(4*a+z*.025)+3.6*sin(a)
                ripple=1.4*cos(6*a+z*.023)+.75*sin(10*a-z*.05)
            elif mode==2:
                dz=5*sin(2*a+z*.022)+5.5*cos(3*a-z*.016)
                ripple=1.4*cos(7*a+z*.02)+2.5*sin(4*a+z*.017)
            else:
                dz=ripple=0
            vs.append(u(((xr+ripple)*sin(a),center-(yr+ripple)*cos(a),z+dz)))
    fs=[]
    for j in range(len(rows)-1):
        for i in range(n):
            a=j*n+i
            b=j*n+(i+1)%n
            fs.append((a,b,b+n,a+n))
    fs += [tuple(reversed(range(n))),tuple(range(len(vs)-n,len(vs)))]
    mesh(name,vs,fs,mat,0,True)

textile('Underarmor · woven torso',[
    (1060,143,105),(1104,149,108),(1115,154,112),(1122,153,110),
    (1129,144,107),(1137,152,112),(1141,151,109),(1158,142,105),
    (1175,149,112),(1181,147,108),(1186,142,106),(1194,148,107),
    (1202,147,107),(1225,148,107),(1242,154,111),(1249,151,108),
    (1262,160,113),(1277,157,110),(1285,161,111),(1298,162,112),
    (1310,166,112),(1321,161,113),(1331,167,119),(1360,168,122),
    (1388,166,120),(1414,167,118),(1442,175,114),(1471,185,108),
    (1494,188,100),(1510,181,98),(1520,173,95),(1538,145,89),
    (1550,114,83),(1567,87,74),(1575,74,68)],'cloth',3,2)
textile('Neck · compression gaiter',[
    (1515,92,81),(1550,86,81),(1564,85,79),(1580,83,78),(1620,77,76),
    (1654,74,73),(1699,73,71)],'rubber',4,1)
for k,(z,x,y,h) in enumerate([(1551,93,91,16),(1563,90,90,15),(1575,88,87,14),
         (1587,86,84,12),(1597,84,83,11),(1606,83,82,10),(1614,83,80,10),
         (1623,81,79,10),(1631,80,78,10),(1639,79,78,10),(1647,78,77,10),
         (1655,77,76,10),(1663,77,76,10),(1671,77,76,10),(1679,77,76,10)]):
    textile('Neck · ribbed fold',[(z+h*f,x+j,y+j) for f,j in ((-.62,-6),(-.42,-2),(-.22,0),(.16,.3),(.4,-1.7),(.6,-5))],'cloth',4,1,32)
for k in [-1,1]:
    tube('Gaiter · center stitch',[(k*2.35,-86+0.12*(z-1555),z) for z in range(1555,1642,8)],1.2,'strap',5)

# Shape of chest cuirass and fittings
def yc(x,z):
    return -156.5+.00217*x*x+.00172*max(0,z-1410)**2 + .00055*max(0,1410-z)**2

def warp(name,s,outline,f,depth,mat,b,off=0):
    return plate(name,[[(s*x,f(x,z)+off,z) for x,z in row] for row in outline],(0,depth,0),mat,b)
def xsrow(a,b,z,dz=0,n=7):
    return [(a+(b-a)*i/(n-1),z+dz*(i/(n-1))**2) for i in range(n)]
def row(points):
    return [tuple(points[i:i+2]) for i in range(0,len(points),2)]

for s in (-1,1):
    chest=[
        row([2,1334,38,1333,72,1330,96,1326,116,1320,125,1332,138,1346,158,1365]),
        row([2,1364,38,1364,72,1364,95,1363,116,1358,132,1367,147,1378,162,1388]),
        row([2,1378,38,1378,72,1378,95,1377,116,1373,133,1383,148,1392,161,1402]),
        row([2,1424,38,1424,72,1424,95,1424,116,1421,132,1427,146,1432,155,1438]),
        row([2,1474,34,1474,66,1474,88,1472,103,1471,119,1475,131,1477,142,1480]),
        row([2,1516,32,1517,54,1518,75,1518,92,1518,103,1519,113,1519,128,1521]),
        row([2,1542,29,1545,49,1550,66,1556,82,1557,94,1550,108,1545,121,1542])]
    # Narrow black compression gasket under the hard plates
    warp('Cuirass · tapered liner',s,[[(x*1.018,z-4) for x,z in line_] for line_ in chest],yc,29,'rubber',2.5,5)
    warp('Cuirass · ceramic shell',s,chest,yc,16,'sand',2.2)
    # Slightly raised impact plate along the lower edge
    lip=[chest[0],chest[1],row([2,1371,38,1371,72,1371,95,1370,116,1368,133,1377,148,1387,161,1395])]
    warp('Cuirass · impact lip',s,lip,yc,4,'sand_dark',1.25,-2.7)
    for x,z in [(12,1345),(109,1334),(148,1369),(155,1391)]:
        pin('Cuirass · captured bolt',(s*x,yc(x,z)-2.5,z),(.00434*s*x,-1,-.04),4.4 if x<16 else 3.6)
    # stepped angled outside darts
    tube('Cuirass · transition',[(s*x,yc(x,z)-.15,z) for x,z in [(119,1514),(127,1482),(137,1445),(144,1416)]],.95,'sand_light')
    warp('Cuirass · inner track',s,[[(0,z),(4,z)] for z in (1335,1380,1435,1485,1515,1541)],yc,8,'metal',.65,1.1)

# low profile butterfly latches
for z in (1424,1503):
    for s in (-1,1):
        clip=[[(3,z-7),(15,z-8),(44,z-6),(52,z-4)],[(3,z+7),(15,z+8),(44,z+6),(52,z+4)]]
        warp('Lock · latch bed',s,clip,yc,6,'rubber',1,-4)
        warp('Lock · sprung clamp',s,[[(x,tz*.80+z*.2) for x,tz in rr] for rr in clip],yc,5,'metal',1,-7.3)
        pin('Lock · rivet',(41*s,yc(41,z)-7.2,z),(.17*s,-1,.00344*max(0,z-1410)),3.3,'steel',False)
    block('Lock · seat',(0,yc(0,z)-6,z),(17,5,21),'rubber',1)
    block('Lock · retainer',(0,yc(0,z)-9.2,z),(12,4,19),'metal',1)
    block('Lock · bridge',(0,yc(0,z)-11.2,z),(5,2,15),'steel',.6)

# Lamellar articulated abdomen
for i,(bot,top,width,base) in enumerate([(1131,1196,136,149),(1191,1269,122,151),(1257,1347,129,154)]):
    def ya(x,z):
        return -base+.00212*x*x+.026*(top-z)
    for s in (-1,1):
        span=[(bot,-6-4*i),(bot+19,-5-2*i),(top,-9)]
        rows=[xsrow(1.7,width,z,dz,9) for z,dz in span]
        warp('Abdomen · membrane',s,[xsrow(.05,width+6,z-4,dz,9) for z,dz in span],ya,23,'rubber',2.1,5)
        warp('Abdomen · stacked plate',s,rows,ya,14,'sand',1.9)
        warp('Abdomen · lateral stop',s,[xsrow(width-25,width,z+dz,0,4) for z,dz in span],ya,5,'sand_dark',1.35,-2)
        for x,z in [(width-34,bot+7-3*i),(8,bot+10)]:
            pin('Abdomen · countersink',(s*x,ya(x,z)-.5,z),(.0051*s*x,-1,0),2.75,'bronze',False)
        if i==0:
            x=width-13
            pin('Abdomen · hinge',(s*x,ya(x,1157)-2,1157),(.0051*s*x,-1,0),9.2,'metal')
for s in (-1,1):
    flap=[[(21,1065),(59,1068),(80,1072),(106,1077)],[(19,1085),(59,1087),(80,1089),(106,1091)],[(17,1110),(59,1109),(80,1108),(107,1107)],[(14,1139),(59,1138),(80,1137),(108,1135)]]
    def flap_y(x,z): return -163+.00156*x*x+.161*(z-1070)+.56*max(0,z-1110)
    warp('Fauld · flexible liner',s,flap,flap_y,17,'rubber',2,5.2)
    warp('Fauld · front extension',s,flap,flap_y,11,'sand',2.1)
    warp('Fauld · edge cap',s,[[(94,1077),(106,1078)],[(94,1107),(107,1107)],[(95,1135),(108,1134)]],flap_y,4,'sand_dark',1,-2)
    pin('Fauld · pivot',(99*s,flap_y(99,1090)-2,1090),(.44*s,-1,.143),3.4)

# Carry frame. Wide aramid webbing and armored bridge over each clavicle.
for s in (-1,1):
    def strap_grid(seq, w=0):
        return [[(s*(x+a),y,z-.31*a) for a in (-h-w,h+w)] for x,y,z,h in seq]
    def shoulder(name,seq,depth,mat,b=1.5,w=0):
        plate(name,strap_grid(seq,w),(0,-depth*.15,-depth),mat,b)
    path=[(94,-115,1537,25),(99,-102,1554,27),(108,-79,1567,27),
          (112,-45,1574,27),(113,4,1578,27),(110,53,1573,27),
          (106,80,1563,27),(99,101,1541,26),(94,110,1520,26)]
    shoulder('Suspension · padded yoke',path,31,'rubber',2.4,3)
    shoulder('Suspension · webbing',[(x,y,z+6,w) for x,y,z,w in path],11,'strap')
    # Hem stitches along the shoulder bridge
    for a in (-21,21):
        tube('Suspension · piping',[(s*(x+a),y,z-.31*a+6.6) for x,y,z,w in path],1.2,'leather')
    for y,z in [(-69,1579),(-33,1584),(2,1586),(37,1583),(71,1575)]:
        block('Suspension · stitched spacer',(s*110,y,z),(54,31,9),'clothlight',2,(.0022*-y,s*.29,0))
    def clasp_grid(w,d,begin,end,off):
        # front and back arches, front slopes to meet the breastplate
        return [[(s*(98+.144*(z-1545)+a),d*(125-(z-1530)*.62+off-.34*a),z-.39*a)
            for a in (-w,w)] for z in (begin,end)]
    for d in (-1,1):
        for lab,w,start,end,off,th,mt in [
            ('polymer seat',30,1516,1579,5,21,'rubber'),
            ('frame',28,1520,1583,10,12,'edge'),
            ('cover',26,1523,1581,15,12,'sand'),
            ('upper keeper',26.5,1565,1570,16,5,'sand_dark')]:
            plate('Yoke · '+lab,clasp_grid(w,d,start,end,off),(0,-d*th,-th*.5),mt,1.8)
        for a in (-15,15):
            z=1535
            pin('Yoke · pivot',(s*(98+.144*(z-1545)+a),d*(125-(z-1530)*.62+15-.34*a),z-.39*a),(.51*s,d,.57),5.2,'metal')
    # Armpit padding links the lateral edge of the chest and harness
    plate('Cuirass · side flanges',[
        [(s*x,y,z) for x,y in a] for z,a in [
           (1344,[(118,-109),(141,-88),(164,-40),(170,-12)]),
           (1383,[(152,-96),(161,-80),(169,-49),(172,-15)]),
           (1425,[(146,-101),(158,-81),(167,-52),(173,-17)]),
           (1467,[(133,-104),(153,-87),(172,-62),(180,-21)]),
           (1514,[(116,-100),(135,-91),(159,-67),(183,-20)]),
           (1544,[(114,-85),(125,-73),(138,-55),(156,-19)])]],(-s*14,9,0),'leather',2.4)
    tube('Cuirass · armscye binding',[(s*x,y,z) for x,y,z in [(149,-85,1358),(161,-80,1383),(158,-81,1425),(153,-87,1467),(135,-91,1514),(125,-73,1544)]],2.6,'strap')
    # side seams in textile
    for direction in (-1,1):
        tube('Rib · inset binding',[(s*x,4+direction*y,z) for x,y,z in [
             (148,21,1115),(145,22,1142),(143,24,1158),(146,25,1177),
             (146,24,1196),(145,24,1223),(152,22,1243),(162,17,1295),
             (165,13,1342),(166,9,1395)]],2,'clothlight')
    # Cinch strap wraps from the lateral lower edge of the breastplate to the backplate.
    def band(seq,scale,shift,rad,mat,name,depth=12):
        grid=[]
        for d in (-1,1):
            grid.append([(s*(x+dx*rad),y+dy*rad,z+scale*d+shift) for x,y,z,dx,dy in seq])
        plate('Cinch · '+name,grid,depth,mat,1.8)
    cinch=[(110,-110,1349,.48,-.89),(129,-103,1336,.62,-.80),
           (151,-88,1310,.77,-.63),(171,-59,1288,.94,-.35),
           (175,-27,1273,1,-.17),(175,3,1267,1,0),
           (170,29,1272,1,.21),(159,60,1289,.9,.42),
           (143,86,1312,.68,.73),(121,105,1338,.54,.85),
           (100,114,1355,.44,.91)]
    for seq,d in [(cinch[:6],1),(cinch[5:],-1)]:
        band(seq,33,0,1,'rubber','pad',(-s*15,d*9,0))
        band(seq,27,0,5,'strap','weave',(-s*7,d*5,0))
        for dz in (-21,21):
            tube('Cinch · edge stitching',[(s*(x+dx*5.8),y+dy*5.8,z+dz) for x,y,z,dx,dy in seq],1.15,'leather')
    band(cinch[3:8],29,0,12,'sand_dark','hip shield',(-s*13,0,0))
    band(cinch[4:7],30,0,15,'sand','side join',(-s*6,0,0))
    for j,d in [(1,-1),(8,1)]:
        section=cinch[j:j+2]
        band(section,33,0,13,'edge','buckle',(-s*9,-d*9,0))
        band(section,26,0,15,'metal','catch',(-s*5,-d*4,0))
        band(section,17,0,18,'sand','retainer',(-s*5,-d*4,0))
    pin('Cinch · socket',(s*190,3,1267),(s,0,0),5,'metal')

# Rear carry frame with two raised shoulder-blade shell sections, equipment spine and floating lumbar pod.
def yb(x,z):
    return 156-.0023*x*x-.0014*(z-1433)**2
for s in (-1,1):
    back=[
        [(0,1328),(45,1326),(84,1329),(111,1350),(148,1365)],
        [(0,1380),(45,1379),(84,1382),(122,1385),(150,1394)],
        [(0,1435),(48,1435),(88,1435),(126,1439),(150,1440)],
        [(0,1505),(46,1505),(83,1507),(112,1507),(131,1507)],
        [(0,1551),(40,1551),(66,1549),(89,1545),(110,1540)]]
    warp('Pack · suspension',s,back,yb,-34,'rubber',3.3,-4)
    warp('Pack · subplate',s,[[(x*.963,z) for x,z in rr] for rr in back],yb,-13,'sand_dark',2)
    # dorsal shell shaped by the four raised facets on the spine
    dome=[
        [(21,1348,6),(43,1350,10),(74,1361,11),(97,1371,6),(128,1387,3)],
        [(20,1377,15),(49,1388,29),(74,1399,26),(102,1414,20),(134,1424,5)],
        [(17,1429,22),(49,1431,34),(75,1433,30),(106,1435,21),(133,1436,7)],
        [(16,1495,19),(44,1495,27),(73,1495,27),(97,1494,17),(119,1492,5)],
        [(16,1513,10),(42,1514,16),(70,1513,16),(92,1510,9),(116,1507,5)]]
    plate('Pack · molded half shell',[[(x*s,yb(x,z)+dy,z) for x,z,dy in rr] for rr in dome],(0,-37,0),'sand',2.2)
    plate('Pack · lateral edge',[[(s*x,yb(x,z)+dy+1.4,z) for x,z,dy in rr[3:]] for rr in dome[1:]],(0,-6,0),'sand_dark',1)
    for x,z,dy in [(49,1388,29),(97,1494,17),(75,1433,30)]:
        pin('Pack · panel screw',(s*x,yb(x,z)+dy,z),(.0046*s*x,1,.0028*(z-1433)),3.6,'metal')
    # armored back anchor protruding below the carry frame
    bottom=[[(5,1218),(33,1219),(55,1234)],
            [(7,1259),(43,1259),(61,1268)],
            [(12,1327),(46,1329),(67,1337)],
            [(13,1339),(40,1340),(56,1343)]]
    def pod(x,z): return 161-.0029*x*x-.0023*(z-1285)**2
    warp('Lumbar · cushioned rest',s,[[(x*1.1,z-6) for x,z in rr] for rr in bottom],pod,-57,'rubber',3,-7)
    warp('Lumbar · shell',s,bottom,pod,-32,'sand',2.7)
    pin('Lumbar · heel pin',(s*32,pod(32,1232),1232),(.18*s,1,-.24),3.7)
    side=[[(60,1288),(76,1279),(97,1265)],
          [(72,1307),(88,1299),(115,1284)],
          [(75,1366),(107,1352),(134,1330)],
          [(99,1371),(120,1360),(138,1351)]]
    warp('Pack · lumbar wings',s,side,lambda x,z:158-.0026*x*x,-42,'sand_dark',2.4)
    xi,zi=120,1342
    pin('Pack · hinge pin',(s*xi,158-.0026*xi*xi,zi),(.6*s,1,0),5.4)
block('Pack · spine',(0,150,1440),(28,29,176),'metal',3)
for i in range(6):
    block('Pack · spine rail',(0,165,1400+i*19),(26,7,12),'rubber',1.8)
block('Pack · shoulder rest',(0,142,1528),(125,31,37),'metal',4)
block('Pack · crown',(0,159,1530),(108,14,30),'sand_dark',3)
for s in (-1,1):
    pin('Pack · crown lock',(s*43,166,1530),(0,1,0),4.3)
block('Pack · lower socket',(0,158,1357),(45,23,39),'metal',3)
block('Pack · lower catch',(0,170,1357),(24,7,24),'edge',2)
pin('Pack · lumbar support',(0,174,1357),(0,1,0),8,'steel')

# Side closure: overlapping panel wings, webbing and tension stops
for s in (-1,1):
    for i,(base,height) in enumerate([(1126,64),(1188,64),(1249,64)]):
        def clothwing(index,up=0,dist=0):
            x,y=[(100,-106),(119,-97),(136,-89),(151,-75),
                (162,-58),(168,-38),(170,-12),(169,17),(161,47),
                (146,74),(123,94),(95,104)][index]
            return ((x+dist*x/170)*s,y+dist*y/107,base+up+3.5*sin(index*.58+i))
        def wing(name,a,e,b,t,offset,depth,mt,bevel):
            pp=[[clothwing(index,up,offset) for index in range(a,e+1)] for up in (b,t)]
            plate('Rib · '+name,pp,(-depth*s,depth*.7 if e<=6 else (-depth*.7 if a>=6 else 0),0),mt,bevel)
        wing('flank pad',0,6,-3,height+4,-4,13,'rubber',2.4)
        wing('flank pad',6,11,-3,height+4,-4,13,'rubber',2.4)
        wing('gusset',0,6,0,height,0,9,'leather',1.8)
        wing('gusset',6,11,0,height,0,9,'leather',1.8)
        wing('link',1,4,0,height,4,8,'edge',2.1)
        wing('sliding plate',2,5,4,height-4,9 if i<2 else 4,8,'sand_dark',1.9)
        for up in (9,51):
            tube('Rib · seam',[clothwing(j,up,1.1) for j in range(5,11)],1.4,'clothlight')
        if i<2:
            pin('Rib · pivot',clothwing(4,27,9),(s*.9,-.4,0),4.4,'metal')
            wing('keeper',6,7,9,51,4,6,'strap',1.2)
            wing('loop',7,9,20,41,3,7,'strap',1.2)
    tube('Pack · suspension seam',[(s*x,y,z) for x,y,z in [
        (165,47,1312),(158,63,1349),(156,76,1389),(158,73,1433),
        (150,82,1479),(135,85,1517),(114,91,1540)]],10,'leather',8)
    # Tensioned webbing closes each side of the articulated rib assembly.
    for z in (1156,1217):
        pts=[(0,122),(54,118),(84,111),(106,103),(131,90),(147,75)]
        for dz,mat,d in [(23,'rubber',-3),(17,'strap',0)]:
            plate('Back · tension band',[[(s*x,y+d,z+sign*dz) for x,y in pts] for sign in (-1,1)],(0,-12,0),mat,1.9)
        for h in (-12,12):
            tube('Back · piping',[(s*x,y+.5,z+h) for x,y in pts],1.3,'leather')
        block('Back · retainer',(s*73,115,z),(23,11,45),'leather',2,(0,0,-.24*s))
        pin('Back · socket',(s*73,121,z),(.23*s,1,0),4.4,'metal')
for tt in (1156,1217):
    block('Back · buckle',(0,123,tt),(55,12,39),'metal',2)
    block('Back · retainer',(0,130,tt),(34,6,25),'strap',1.7)
