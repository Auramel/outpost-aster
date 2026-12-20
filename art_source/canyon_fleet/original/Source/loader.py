# Twin-sponson armored ammunition ferry. Local construction units in mm.
def u(a): return tuple(k*.001 for k in a)
def B(name,at,dims,mat='sand',r=1.5,ang=(0,0,0),n=2):
    return box(name,u(at),u(dims),mat,.001*r,ang,n)
def Cly(name,start,end,r,m='dark',n=16,b=0):
    return rod(name,u(start),u(end),r*.001,m,n,.001*b)
def L(name,points,r,m='metal',n=7,loop=False):
    return line(name,[u(p) for p in points],r*.001,m,n,loop)
def loft(name,rs,m,b=1.5,n=2):
    nv=len(rs[0])
    fs=[]
    for row in range(len(rs)-1):
        for i in range(nv):
            a=row*nv+i
            d=row*nv+(i+1)%nv
            fs.append([a,d,d+nv,a+nv])
    fs.append(list(range(nv-1,-1,-1)))
    fs.append(list(range(nv*(len(rs)-1),nv*len(rs))))
    return mesh(name,[u(v) for row in rs for v in row],fs,m,b*.001,False,n)
def section(x,z,w,h,cut):
    l=x-w*.5; r=x+w*.5; d=z-h*.5; t=z+h*.5
    k=cut
    return [(l+k,d),(r-k,d),(r,d+k),(r,t-k),(r-k,t),(l+k,t),(l,t-k),(l,d+k)]
def Yshell(name,rows,mat,bev=2,n=2,s=1):
    return loft(name,[[(s*x,y,z) for x,z in section(*other)] for y,*other in rows],mat,bev,n)
def Zshell(name,rows,mat,bev=2,n=2,s=1):
    return loft(name,[[(s*x,y,z) for x,y in section(*other)] for z,*other in rows],mat,bev,n)
def Xplate(name,pts,rows,mat,b=1.5,n=2,s=1):
    cy=sum(pt[0] for pt in pts)/len(pts)
    cz=sum(pt[1] for pt in pts)/len(pts)
    return loft(name,[[(x*s,cy+(y-cy)*scale,cz+(z-cz)*scale) for y,z in pts] for x,scale in rows],mat,b,n)
def bolt(pos,norm,r=6,mat='metal'):
    x=Vector(pos); d=Vector(norm).normalized()
    Cly('Flush mount',x-6*d,x+d*.6,r,'black',12)
    Cly('Titanium socket',x+d*.3,x+d*1.35,r*.77,mat,10)
    Cly('Hex recess',x+d*1.2,x+d*1.55,r*.38,'black',6)
def lamp_y(at,r,m,thick=4):
    x,y,z=at
    Cly('Optical sleeve',(x,y+thick*.60,z),(x,y-thick*.60,z),r,m,32,1)
def turbine_y(at,r,rad,mat,n=48):
    x,y,z=at
    L('Retaining ring',[(x+r*cos(a*tau/n),y,z+r*sin(a*tau/n)) for a in range(n)],rad,mat,8,True)
def bearing_x(y,z,xstages,s):
    for a,b,r,m in xstages:
        Cly('Rotor coupling',(s*a,y,z),(s*b,y,z),r,m,24,1.6)
# Main monocoque: broad folded roof, heavily shadowed recessed optic and segmented chin.
Yshell('Pressure vessel',[(-295,0,289,391,254,45),(-158,0,295,443,325,72),(134,0,285,416,330,66),(299,0,287,323,266,48)],'dark',7)
Yshell('Avionics seal',[(-309,0,301,352,203,39),(-264,0,301,386,233,54),(-216,0,301,408,242,65)],'black',4)
# Optic roller with shielded forehead
for y1,y2,r,m in [(-295,-368,96,'metal'),(-347,-374,91,'rubber'),(-354,-382,81,'dark'),(-379,-383,75,'black')]:
    Cly('Lens bezel',(0,y1,322),(0,y2,322),r,m,40,1.8)
for y,r,rad,m in [(-373,86,2.4,'edge'),(-382,73,3,'metal'),(-385,51,3.8,'steel'),(-386,47,5.6,'cyan'),(-387,41,2.0,'black')]:
    turbine_y((0,y,322),r,rad,m)
lamp_y((0,-384,322),54,'glass')
ball('Sensor · quartz convex objective',u((0,-385,322)),u((39,11,39)),'glass',32,12)
for i in range(32):
    a=tau*i/32
    # radial light guide teeth
    B('Sensor · illuminated guide',(56*cos(a),-385.6,322+56*sin(a)),(9 if i%4==0 else 6,2.6,2.1),'cyan',.35,(0,-a,0),1)
for a in [.19,pi-.19,pi+.19,tau-.19]:
    bolt((66*cos(a),-383.4,322+66*sin(a)),(0,-1,0),4.3)
for z,r in [(404,50),(412,47),(420,48),(428,46),(436,43),(444,42),(452,40)]:
    Cly('Gimbal · packed seal',(0,-325,z-3),(0,-325,z+3),r,'metal' if z in (412,428,444) else 'black',28,.8)
Cly('Gimbal · yaw',(0,-325,377),(0,-325,467),39,'rubber',30)
# Roof polygon by longitudinal stations: distinctive short central projecting canopy.
def roof(xz,y):return [(x,y,z) for x,z in xz]
def canopy(name,rr,m,b):
    shells=[]
    for y,w,apex,h,drop in rr:
        profile=[(-w,h-drop),(-w*.88,h),(-w*.28,apex-6),(0,apex),(w*.28,apex-6),(w*.88,h),(w,h-drop),(w*.70,h-drop-3),(-w*.70,h-drop-3)]
        shells.append(roof(profile,y))
    loft(name,shells,m,b)
canopy('Carapace · black gasket',[(-362,95,475,444,28),(-274,176,495,442,44),(-129,211,509,461,53),(161,201,493,446,42),(292,152,449,417,40)],'rubber',3)
canopy('Carapace · dorsal shell',[(-371,92,490,456,32),(-270,181,511,454,46),(-132,217,522,473,58),(141,207,510,458,50)],'sand',3.3)
canopy('Carapace · service hatch',[(148,206,508,457,49),(217,187,492,447,52),(295,163,458,421,44)],'sand_dark',3)
for s in (-1,1):
    # chamfered winged brow framing the camera
    loft('Brow · lower cheek',[[(s*x,y,z) for x,z in pt] for y,pt in [
       (-343,[(78,417),(98,376),(118,391),(99,442)]),
       (-264,[(78,422),(129,350),(201,381),(162,452)]),
       (-108,[(124,441),(182,356),(233,394),(194,459)])]],'sand_dark',3)
    L('Canopy · edge seam',[(s*x,y,z) for x,y,z in [(76,-363,459),(154,-269,458),(186,-130,476),(178,134,463)]],1.6,'sand_light')
    bolt((s*147,-190,479.4),(.28*s,-.056,1),5)
    bolt((s*126,238,451.1),(.29*s,.39,1),5)
    # gill inlets alongside center
    for j in range(4):
        B('Canopy · short vent',(s*116,53+j*19,486.8-j*.7),(66,7,5),'edge',1.8,(.02,.37*s,0))
Yshell('Mandible · dark shock seal',[(-347,0,184,147,108,31),(-246,0,177,349,155,44),(-132,0,168,446,173,39),(143,0,152,381,148,48),(270,0,168,315,119,38)],'rubber',5)
Yshell('Mandible · skid plate',[(-357,0,179,128,112,29),(-298,0,157,196,131,31),(-186,0,139,356,135,36),(132,0,132,338,108,33),(244,0,145,307,109,32)],'sand',4)
Yshell('Mandible · heel',[(-302,0,112,138,39,14),(-180,0,73,293,42,12),(166,0,69,298,48,13)],'sand_dark',2.2)
for s in (-1,1):
    bolt((s*43,-357,155),(0,-1,0),5)
    for x,y,z in [(90,-308,166),(103,-292,165),(114,-276,161)]:
        B('Mandible · exhaust slit',(x*s,y,z),(6,23,29),'dark',1.4,(0,.24*s,.68*s))
# Dorsal radiator, rear grille and service latch.
Yshell('Back · shroud',[(164,0,274,327,244,49),(286,0,282,342,229,46),(324,0,279,282,181,42)],'sand_dark',4)
Yshell('Back · inset',[(315,0,278,257,159,36),(329,0,278,241,150,30)],'black',1.5)
for z in range(223,338,16):
    B('Back · grille',(0,333,z),(195 if z not in (223,335) else 162,12,8),'metal',1.7,(.34,0,0))
B('Back · latch',(0,344,274),(40,16,146),'edge',3)
B('Back · bronze detent',(0,353,258),(25,7,41),'bronze',1.4)
for s in (-1,1):
    B('Back · marker',(s*101,330,322),(21,6,6),'amber',1.7)
# Flanking armored mandibular cheeks, shaped over the fore-aft pivot arms.
for s in (-1,1):
    Cly('Arm · main axle',(145*s,4,284),(634*s,4,284),102,'metal',28,2.6)
    bearing_x(4,284,[(330,404,138,'dark'),(401,424,142,'metal'),(424,445,129,'black'),
             (454,507,119,'dark'),(485,497,123,'bronze'),(532,547,133,'steel'),(542,634,146,'rubber')],s)
    Yshell('Arm · box truss',[(-123,479,276,204,125,18),(-66,474,281,238,182,32),(118,479,268,236,163,32)],'dark',5,2,s)
    Yshell('Arm · side skirt',[(-133,477,288,161,128,18),(-58,478,323,202,161,32),(110,481,312,202,141,25)],'sand_dark',3,2,s)
    B('Arm · mechanical slot',(s*482,-133,285),(102,18,45),'black',2.3)
    for x in (446,465,484,503,522):
        B('Arm · intake',(s*x,-143,285),(7,6,37),'metal',1.1,(0,-.21*s,0))
    # Fore stabilizer, slightly oblique struts
    Cly('Brace · telescopic rod',(s*332,-151,213),(s*596,-152,202),20,'steel',16,1.5)
    Cly('Brace · cylinder',(s*343,-151,213),(s*449,-152,209),33,'metal',16,1.5)
    Cly('Brace · retainer',(s*438,-151,209),(s*454,-152,209),35,'bronze',16,1.5)
    for dz in [0,36]:
        L('Arm · sleeved hydraulics',[(s*x,y,z+dz) for x,y,z in [(326,139,275),(399,153,243),(439,158,230),(481,155,226),(525,136,232),(588,122,261)]],12,'rubber',9)
    # outer articulated cheek, diagonal front mask
    Yshell('Cheek · interior',[(-265,239,270,119,147,27),(-184,270,268,210,226,47),(107,266,271,242,263,39),(235,237,259,178,203,33)],'black',5,2,s)
    shield=[
       [(-226,353),(-197,408),(-75,459),(76,439),(205,371),(225,206),(186,137),(75,96),(-95,79),(-166,123)],
       [(-268,342),(-218,420),(-100,472),(113,442),(242,371),(250,206),(184,120),(51,82),(-135,65),(-214,110)],
       [(-257,333),(-208,404),(-94,445),(101,424),(225,361),(240,221),(178,130),(44,96),(-122,81),(-205,121)],
       [(-220,306),(-170,378),(-70,413),(104,386),(196,343),(206,229),(164,158),(38,118),(-103,110),(-175,148)]]
    flank=[]
    for x,contour in zip((192,244,338,392),shield):
        flank.append([(s*(x+.10*(zz-260)),yy,zz) for yy,zz in contour])
    loft('Cheek · tapered carapace',flank,'sand',4)
    # forward plug and inset ring
    for a,b,r,m in [(-219,-267,42,'rubber'),(-267,-271,35,'steel'),(-270,-274,32,'dark'),(-273,-276,24,'black')]:
        Cly('Cheek · utility port',(s*275,a,176),(s*275,b,176),r,m,8,1.5)
    # Reinforce and contour upper cover
    crest=[(-226,353),(-213,406),(-90,472),(90,457),(230,377),(175,340),(67,370),(-123,381)]
    Xplate('Cheek · shell gasket',crest,[(239,.85),(322,.77)],'rubber',2.4,2,s)
    roof_side=[[(-223,361),(-210,414),(-90,478),(92,463),(232,383),(190,354),(65,389),(-110,407)],
               [(-220,363),(-195,413),(-88,472),(90,457),(231,379),(180,355),(63,376),(-116,396)],
               [(-196,359),(-178,406),(-83,446),(87,435),(209,369),(171,341),(69,361),(-101,378)]]
    loft('Cheek · clamshell',[[(xx*s,yy,zz)for yy,zz in rr] for xx,rr in zip((213,305,365),roof_side)],'sand',3)
    for y,z in [(-101,442),(102,420)]:
        bolt((s*365,y,z),(s,0,.2),6)
# Vectoring side assemblies. The leg profile is deliberately broken around the pivot.
for s in (-1,1):
    shoulder=[(-235,313),(-184,435),(-141,511),(-87,516),(263,367),(338,306),(330,184),
              (228,114),(101,86),(-115,132),(-199,218)]
    Xplate('Vector · armature',shoulder,[(536,.78),(554,.95),(689,1),(718,.86)],'dark',4,2,s)
    Xplate('Vector · top shell',shoulder,[(552,.93),(582,1.016),(665,1.014),(722,.952),(741,.85)],'sand',5,2,s)
    joint=[(-265,209),(-221,375),(-183,431),(-124,458),(-99,387),(-99,184),(-165,101)]
    Xplate('Vector · prow bumper',joint,[(552,.87),(575,.99),(688,1),(728,.92)],'sand_dark',5,2,s)
    # upper and lower segmented cheeks around the engine
    top=[(-201,327),(-155,437),(-104,480),(260,328),(289,243),(244,177),(81,141),(-79,182)]
    Xplate('Vector · upper gasket',top,[(696,1.02),(736,1),(746,.96)],'rubber',2.4,2,s)
    Xplate('Vector · crown',top,[(736,.966),(748,.965),(769,.85)],'sand',3.3,2,s)
    side=[(-105,388),(-65,448),(203,328),(246,294),(213,245),(6,271)]
    Xplate('Vector · scoop well',side,[(762,.97),(775,.92)],'edge',2.0,2,s)
    Xplate('Vector · intake shadow',side,[(769,.88),(777,.815)],'black',1.8,2,s)
    # long tapered gill strakes
    for j in range(5):
        y=-31+j*49
        z=355-j*15
        B('Vector · grille',(780*s,y,z),(11,18,98-j*10),'metal',2.3,(-.34,0,0))
    for y,z in [(-129,341),(69,195),(210,206)]:
        bolt((769*s,y,z),(s,0,0),6.2)
    # Intake spine rail, fasteners follow the slope of the dorsal panel
    for a in (607,655):
        L('Vector · top seam',[(s*a,y,z) for y,z in [(-132,517),(-91,520),(218,387),(264,368),(329,315)]],2.7,'sand_dark')
    # Leading arm narrows down to separated runners at the bottom.
    # Faceted lower shell ribs run from the knee down and slightly back.
    Zshell('Vector · leading vane',[
      (-491,642,-68,105,155,15),(-417,649,-82,120,207,18),
      (-248,659,-101,151,275,29),(25,650,-142,198,339,33),
      (126,643,-150,192,321,32),(262,635,-126,161,256,31),
      (306,639,-112,141,203,25)],'sand',4,2,s)
    # edge at leading tip, with dark setback and bronze sole plates
    lip=[(-151,-445),(-19,-461),(17,-489),(-15,-531),(-145,-537)]
    for x in [601,682]:
        Xplate('Vector · toe cap',lip,[(x-18,.946),(x-11,1),(x+18,.986)],'sand_dark',2.4,2,s)
        B('Vector · contact pad',(s*x,-81,-534),(39,122,11),'rubber',2.2,(.015,0,0))
    # Sloped primary shock face, narrow recess for a pair of replaceable intake pads
    def prow(y,z,base,top,w,ht,slope):
        B('Vector · recessed panel',(base*s,y,z),(w,12,ht),'edge',2.4,(slope,0,0))
        B('Vector · inset',(base*s,y-6*cos(slope),z-6*sin(slope)),(w-12,9,ht-13),'rubber',2.2,(slope,0,0))
    prow(-232,-271,655,0,66,136,.304)
    prow(-187,-405,647,0,62,90,.277)
    # wrapped nose just below the pivot
    Zshell('Vector · leading trim',[(35,646,-302,140,26,10),(59,646,-304,147,35,10),
         (124,642,-302,139,32,8),(236,635,-246,107,30,8),(268,635,-223,91,26,8)],'sand_dark',2.5,2,s)
    for x in (593,693):
        bolt((s*x,-321,67),(0,-1,0),5)
    B('Vector · parking lamp',(s*643,-320,68),(47,7,9),'metal',2.3)
    B('Vector · position light',(s*643,-324,68),(33,4,3.8),'cyan',.9)
    # Inner spine and exterior split vane
    vane=[(-282,57),(-185,190),(-62,221),(31,129),(68,-37),(47,-324),
          (2,-452),(-104,-475),(-170,-367),(-209,-223)]
    # conical side profile, contour planes converge at the tip
    def side_skin(name,pts,shifts,m,b=2,n=2):
        rings=[]
        cy=sum(p[0] for p in pts)/len(pts);cz=sum(p[1] for p in pts)/len(pts)
        for shift,scale in shifts:
            rr=[]
            for y,z in pts:
                y=cy+(y-cy)*scale;z=cz+(z-cz)*scale
                x=740+.117*min(0,z)-.103*max(z,0)+shift
                rr.append((s*x,y,z))
            rings.append(rr)
        loft(name,rings,m,b,n)
    side_skin('Vane · recess',vane,[(-75,.98),(-3,1.02),(8,.973)],'rubber',3)
    side_skin('Vane · leading shield',vane,[(-23,.99),(9,.97),(24,.88)],'sand',3.4)
    spine=[(-210,48),(-146,116),(-106,52),(-114,-70),(-126,-318),(-152,-294),(-177,-159)]
    side_skin('Vane · structural rib',spine,[(14,1),(27,.99),(34,.86)],'sand_dark',2.2)
    # Non-orthogonal service panel and float hinge
    small=[(-77,12),(-16,66),(16,28),(5,-261),(-19,-343),(-70,-365)]
    side_skin('Vane · upper retainer',small,[(17,1),(25,.97)],'edge',1.6)
    side_skin('Vane · lower retainer',small,[(23,.91),(29,.87)],'sand',1.6)
    for yy,zz in [(-69,110),(-178,-90),(-63,-397),(-28,-158),(-35,-290)]:
        xx=740+.117*min(0,zz)-.103*max(zz,0)+(34 if yy==-178 else (26 if zz==-158 else (29 if yy>-60 else 24)))
        bolt((s*xx,yy,zz),(s,0,.103 if zz>0 else -.117),5.2)
    # rear motor cowling and hanging vanes create the second contour in side view
    aft=[(9,201),(132,201),(276,173),(282,58),(207,-221),(112,-427),(44,-430),(10,-312)]
    Xplate('Thruster · rear duct',aft,[(552,.86),(567,.96),(665,1),(710,.91)],'metal',4,2,s)
    Xplate('Thruster · aft plate',aft,[(657,.94),(715,.95),(732,.82)],'sand_dark',3.4,2,s)
    fin=[(62,95),(99,113),(245,84),(174,-190),(115,-331),(82,-340)]
    Xplate('Thruster · air channel',fin,[(721,.98),(734,.96)],'rubber',2.4,2,s)
    for j in range(8):
        y=165-j*5.9;z=44-j*40
        B('Thruster · exhaust flap',(737*s,y,z),(13,126-10*j,13),'metal',2,(-.17,0,0))
    # Deep secondary turbine points slightly aft
    Zshell('Thruster · nacelle',[(43,625,274,150,138,20),(121,625,268,159,155,20),
            (180,626,250,169,154,22),(265,626,203,171,161,22)],'edge',3,2,s)
    for a,b,r,mt in [(120,31,66,'metal'),(45,28,69,'bronze'),(30,0,63,'dark'),(3,-8,57,'steel'),(-4,-10,52,'black')]:
        Cly('Thruster · nozzle',(s*624,274,a),(s*624,274,b),r,mt,24,1.3)
    L('Thruster · ion ring',[(s*624+42*cos(i*tau/32),274+42*sin(i*tau/32),-11) for i in range(32)],3.3,'cyan',7,True)
    Cly('Thruster · cone',(s*624,274,-6),(s*624,274,-22),21,'metal',20,1.4)
    for j in range(4):
        B('Thruster · cooling bridge',(s*606,215,119-j*17),(111,18,9),'dark',1.5)
# Spring loaded underbelly mounting carriage. The central box and all of its
# fittings carry the name Cassette for convenient separation in the DCC.
Yshell('Carrier · suspended rail',[(-174,0,44,292,62,18),(-110,0,37,396,74,16),(135,0,37,396,74,16),(206,0,49,288,59,13)],'dark',3,1)
for s in (-1,1):
    B('Carrier · isolation shoe',(s*101,18,0),(71,315,38),'rubber',5,n=1)
    B('Carrier · shoe sole',(s*101,18,-16),(83,301,17),'steel',3,n=1)
    for y in (-83,121):
        # Split jaw and shouldered telescoping drive
        Cly('Carrier · slide',(s*145,y,21),(s*251,y,21),20,'steel',16)
        Cly('Carrier · outer seal',(s*156,y,21),(s*204,y,21),29,'metal',16,1.3)
        B('Carrier · claw hub',(s*228,y,19),(55,68,61),'dark',5,n=1)
        for j in [-1,1]:
            Cly('Carrier · pin',(s*229,y+28*j,17),(s*229,y+38*j,17),16,'bronze',12)
            Cly('Carrier · pin recess',(s*229,y+37*j,17),(s*229,y+39*j,17),8,'black',6)
        clamp=[(214,17),(241,24),(255,9),(257,-73),(216,-114),(198,-99),(225,-66)]
        loft('Carrier · lateral claw',[[(s*x,t,z) for x,z in clamp]for t in (y-24,y+24)],'edge',3.3,1)
        B('Carrier · locking tab',(s*246,y,-32),(25,31,53),'bronze',2.4,n=1)
        bolt((s*258,y,-36),(s,0,0),7)
        B('Carrier · claw tip',(s*210,y,-102),(31,57,23),'steel',2.5,n=1)
# Removable dark ammunition cassette
Zshell('Cassette · armored box',[(-207,0,19,376,322,36),(-181,0,19,417,363,33),
       (-58,0,19,418,363,33),(-28,0,19,390,346,26)],'dark',3.3,1)
Zshell('Cassette · top flange',[(-68,0,19,433,371,39),(-52,0,19,442,383,39),
            (-27,0,19,442,383,39),(-19,0,19,407,358,37)],'metal',2,1)
Zshell('Cassette · gasket',[(-39,0,19,445,386,39),(-31,0,19,445,386,39)],'rubber',1.5,1)
Zshell('Cassette · landing shoe',[(-216,0,19,368,318,33),(-190,0,19,422,355,36),(-173,0,19,426,372,33)],'metal',2,1)
for s in (-1,1):
    for x in (-128,128):
        B('Cassette · cinch',(x,19+s*175,-127),(45,32,138),'black',3,n=1)
        B('Cassette · reinforced corner',(x,19+s*186,-132),(36,17,115),'edge',3,n=1)
        B('Cassette · latch',(x,19+s*199,-90),(28,14,54),'bronze',2.5,n=1)
        bolt((x,19+s*206,-83),(0,s,0),6)
        B('Cassette · foot',(x,s*122+19,-211),(43,59,29),'rubber',3,n=1)
    # central ribbing, flow to bottom
    for x in range(-80,91,40):
        rib=[(-176,19+s*162,12,10),(-154,19+s*181,17,21),
             (-86,19+s*181,17,21),(-66,19+s*167,13,12)]
        loft('Cassette · embossed rib',[[(x+i,y+j,z) for i,j in [(-w/2,-d/2),(w/2,-d/2),(w/2,d/2),(-w/2,d/2)]]for z,y,w,d in rib],'metal',1.6,1)
    B('Cassette · side socket',(s*209,19,-119),(9,104,75),'black',3,n=1)
    for y in (-18,5,28,51):
        B('Cassette · side heatsink',(s*215,y,-119),(8,12,53),'metal',2,n=1)
    for y in (-83,121):
        B('Cassette · gripper bar',(s*210,y,-131),(21,68,34),'bronze',2,n=1)
for x in range(-134,135,44):
    B('Cassette · bottom rib',(x,19,-217),(16,268,12),'dark',2.5,n=1)
# Recessed active cooling on the leading surface and access-panel lips
for s in (-1,1):
    for y,z,x,num,sl in [(-232,-271,655,5,.304),(-187,-405,647,3,.277)]:
        for i in range(num):
            g=(i-(num-1)*.5)*22
            B('Vane · duct louver',(s*x,y-10*cos(sl)-g*sin(sl),z-10*sin(sl)+g*cos(sl)),(48,9,8),'metal',1,(sl+.24,0,0),1)
    # Large flush chamfered inspection plate following the taper of the leading vane.
    def datum(zz):
        return -311 if zz>25 else -311-.268*(zz-25)
    for dz,dep,w,m in [(0,1.5,118,'edge'),(4,4,108,'sand')]:
        panel=[]
        for z,cc,span in [(-174+dz,660,67),(-144,657,w*.84),(-39,653,w),(3,651,w),(14-dz,651,w-19)]:
            y=datum(z)-dep
            panel.append([(s*(cc-l),y+d,z)for l,d in [(span*.5,5),(span*.43,0),(-span*.43,0),(-span*.5,5),(-span*.5,13),(span*.5,13)]])
        loft('Vane · pressure plate',panel,m,1.5,1)
    for cc,z in [(613,-16),(689,-16),(632,-133),(682,-133)]:
        bolt((cc*s,datum(z)-4,z),(0,-1,-.268),4.4)
    for a,z in [(0,-83),(1,-97)]:
        B('Vane · plate release',(s*657,datum(z)-5,z),(36,4,6),'edge',1.2,(.262,0,0),1)
    # Paired brake shoes over the forehead of each rotating sponson
    forward=[(226,636,-252,122,15,6),(254,636,-239,119,19,6),
             (311,632,-230,105,22,6),(335,628,-223,96,23,6)]
    Zshell('Vector · crown buffer',forward,'edge',2,1,s)
    for yy,zz in [(-260,259),(-253,291),(-244,319)]:
        B('Vector · bumper tread',(s*633,yy+4,zz),(106,20,22),'metal',4,(0,-.055*s,0),2)
    # Brushed steel pivot ring on the inner duct walls
    for z in (-210,-65):
        Cly('Thruster · thermal cap',(s*554,112,z),(s*572,112,z),22,'edge',12)
        Cly('Thruster · thermal socket',(s*550,112,z),(s*557,112,z),14,'dark',10)
    # Shallow panel on cheek cap, faceted over the sealed socket
    face=[[(207,-262,281),(278,-272,268),(321,-262,286)],
          [(203,-266,336),(276,-274,331),(335,-267,333)],
          [(218,-232,382),(275,-236,371),(322,-232,384)]]
    lattice=[]
    for rr in face:
        lattice.append([(s*x,y,z) for x,y,z in rr]+[(s*x,y+27,z) for x,y,z in reversed(rr)])
    loft('Cheek · link shroud',lattice,'sand_dark',3.3,1)
    for x,y,z in [(226,-267,316),(310,-269,312)]:
        bolt((s*x,y-1,z),(0,-1,0),5)
    # articulated control cable into the two cheek sockets
    for k in range(2):
        L('Sensor · coupling loom',[(s*x,y,z+16*k) for x,y,z in [(86,-301,229),(105,-322,226),(122,-317,219),(131,-311,207),(145,-290,198),(166,-282,195),(205,-248,197)]],6.4,'metal' if k else 'rubber',7)
