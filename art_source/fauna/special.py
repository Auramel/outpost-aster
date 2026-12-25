"""Section drawings for the needle-backed crawler and the aerial carrier.

All positions in the local frames of the gameplay organs. +Y faces forwards.
"""
from math import sin, pi
from mathutils import Vector

from anatomy import profile, interpolate
from design import insect_core, wing_collar


def _plate(m, part, name, y, apex, width, drop, length, pitch=0, finish="shell", sweep=.25):
    """Fold a convex shield over both flanks. Back edge cut into a central
    cusp, two lateral teeth and a chipped, swept-back extension on each cheek.
    The folded edge and the undercut are part of the silhouette, not painted.
    """
    def shell(res, steps, master):
        points, faces = [], []
        # Along-body profile: setback, shoulder width, arch lift, rim bevel.
        stations = list(profile(((0.,.66,-.16,.02),(.26,.88,.00,.03),(.61,1.,.04,.04),
                                 (.91,.995,.045,.02),(1.,.98,.006,.013)), steps))
        n = res if res % 2 == 0 else res+1
        pattern = (0.,.180,.34,.50,.66,.76,.88,.95,1.)
        tail = (.19,.018,.028,.0,.13,.025,.02,.13,.28)
        def local(row, v):
            i = min(int(v*8),7)
            return interpolate(row[i],row[i+1], v*8-i)
        for t, w, height, bevel in stations:
            edge = []
            for j in range(n+1):
                f = 2*j/n-1.
                v = abs(f)
                u = local(pattern,v)
                aft = local(tail,v)
                cut = .025*sin((t*8.+y)*pi)*t*u**4
                x = (-1 if f < 0 else 1)*width*(w+cut)*u
                pos = t + u**2*sweep + t**4*aft
                z = apex + pitch*(.43-pos) + drop*(height-.17*u-.83*u**2.1)
                z += drop*t**4*aft*.31
                z += .012*(1-u)**9 + min(.013,width*.047)*sin(3*pi*v)*sin(t*pi)
                if master:
                    z += .002*sin((u+t*.09)*92)*sin(pi*t)
                edge.append((x, y+length*(.43-pos), z))
            points.extend(edge)
            points.extend((x*.97, yy+.004, zz-bevel*min(1,width/.3))
                          for x,yy,zz in reversed(edge))
        return points, m._skin_faces(len(stations),2*(n+1)), None
    m.add(part,name,finish,shell,(16 if width>.23 else 10,1))


def _cord(m, part, name, rows, material, up=(0,0,1), keel=.18, rib=0., density=(9,1)):
    m.tendon(part,name,rows,material,up=up,keel=keel,grain=.055,rib=rib,density=density)


def _face(m, x,y,z, size):
    """The ocular ridge recedes under a pointed rostrum, with an exposed
    lateral facet on each side so the eyes remain visible from in front."""
    def rows(side, values, anchored=True):
        return [(side*(x+a*size) if anchored else a*size,(y if anchored else 0)+b*size,
                 (z if anchored else 0)+c*size,r*size,h*size) for a,b,c,r,h in values]
    for s in (-1,1):
        _cord(m,"Body","Raised orbital socket",rows(s,[
            (-.033,-.156,.098,.069,.083),(.021,-.039,.089,.073,.071),
            (.015,.056,.069,.061,.061),(-.035,.124,.049,.015,.013)]),"recess",density=(11,2))
        _cord(m,"Body","Polished compound eye",rows(s,[
            (.070,-.066,.099,.008,.013),(.085,-.010,.084,.038,.032),
            (.065,.055,.076,.039,.028),(.028,.098,.061,.008,.008)]),"eye",keel=.0,density=(12,2))
        _cord(m,"Body","Ochre suborbital fold",rows(s,[
            (.055,-.068,.064,.008,.009),(.094,-.006,.039,.015,.015),
            (.064,.051,.035,.016,.013),(.031,.108,.043,.004,.004)]),"edge")
        _cord(m,"Body","Crushing palp",rows(s,[
            (-.082,.011,.014,.048,.045),(-.084,.111,-.043,.044,.045),
            (-.089,.154,-.118,.019,.018),(-.108,.133,-.155,.002,.003)]),"horn",up=(1,0,0))
    def jaw(points):
        return rows(1,points,False)
    _cord(m,"Jaw","Ribbed jaw joint",jaw([
        (-.05,-.095,.019,.057,.043),(0,-.013,.002,.076,.071),(.035,.077,-.012,.059,.054),
        (.047,.104,-.027,.049,.045)]),"sinew",rib=.11,density=(12,3))
    _cord(m,"Jaw","Hinged knife jaw",jaw([
        (.021,.039,-.013,.041,.046),(.047,.100,-.017,.063,.057),(.073,.159,-.045,.049,.045),
        (.069,.246,-.111,.028,.032),(.037,.309,-.193,.003,.003)]),"horn",keel=.47,density=(11,2))
    _cord(m,"Jaw","Dorsal jaw blade",jaw([
        (.009,-.010,.012,.038,.049),(.054,.070,.019,.064,.047),(.089,.109,.002,.042,.034),
        (.094,.161,-.011,.003,.003)]),"edge",keel=.4)
    _cord(m,"Jaw","Medial hook",jaw([
        (.017,.095,-.046,.026,.032),(-.005,.142,-.107,.018,.022),
        (-.054,.179,-.139,.002,.002)]),"horn")


def _leg(m, part, knee, foot, r):
    # Drawn as short muscular arms, an armoured femur, then a long shin
    # with a separately articulated-looking terminal spike.
    a,b = Vector(knee),Vector(foot)
    hip = Vector((0,0,0))
    def cross(t,w,h,dy=0,dz=0):
        pos = hip.lerp(a,t) if t <= 1 else a.lerp(b,t-1)
        return (pos.x,pos.y+dy,pos.z+dz,r*w,r*h)
    _cord(m,part,"Accordion pleura to hip",[
        cross(-.33,.75,.88),cross(.03,1.,1.02),cross(.36,.79,.78),
        cross(.59,.62,.65),cross(.86,.74,.72),cross(1.04,.59,.56)],
        "sinew",rib=.14,density=(12,3))
    _cord(m,part,"Collar sclerite",[
        cross(.38,.72,.72),cross(.48,.84,.83),cross(.64,.79,.81),cross(.69,.66,.65)],
        "old_shell",density=(11,1))
    _cord(m,part,"Heavy femoral plate",[
        cross(.56,.44,.55,dz=.025),cross(.84,.91,.91,dz=.019),
        cross(1.,.91,.92),cross(1.21,.69,.76),cross(1.27,.71,.72),cross(1.30,.72,.7)],
        "shell",up=(0,1,0),keel=.32,density=(11,2))
    for sign in (-1,1):
        _cord(m,part,"Femoral tooth",[
            cross(.81,.37,.31,r*.58*sign),cross(1.1,.37,.29,r*.70*sign),
            cross(1.24,.21,.23,r*.68*sign),cross(1.39,.015,.016,r*.76*sign)],
            "edge",up=(0,1,0))
    _cord(m,part,"Protruding kneecap",[
        cross(.53,.04,.05,dz=.074),cross(.86,.5,.31,dz=.092),
        cross(1.02,.66,.48,dz=.074),cross(1.18,.44,.32,dz=.072),
        cross(1.33,.03,.03,dz=.056)],"edge",up=(0,1,0),keel=.38,density=(9,2))
    for sign in (-1,1):
        for i in range(2):
            t=1.36+i*.202
            _cord(m,part,"Tibial thorn",[
                cross(t-.087,.12,.17,dy=sign*.022),cross(t,.16,.13,dy=sign*.038),
                cross(t+.12,.015,.009,dy=sign*.054,dz=.016)],"old_shell",up=(0,1,0),density=(7,1))
    _cord(m,part,"Grooved tibia",[
        cross(1.08,.56,.58),cross(1.26,.55,.57),cross(1.42,.39,.39,dz=.009),
        cross(1.66,.35,.36),cross(1.73,.41,.42),cross(1.8,.31,.31)],
        "sinew",up=(0,1,0),density=(11,2))
    _cord(m,part,"Tibial keel",[
        cross(1.23,.33,.32,dz=.026),cross(1.46,.36,.33,dz=.013),
        cross(1.66,.34,.32,dz=.018),cross(1.79,.04,.04,dz=.048)],
        "horn",up=(0,1,0),keel=.4)
    _cord(m,part,"Walking spur",[
        cross(1.67,.33,.31),cross(1.76,.36,.35),cross(1.9,.215,.21),cross(2.,.03,.026)],
        "horn",up=(0,1,0),keel=.32)


def shooter(m):
    insect_core(m,"Body","Low segmented thorax and throat",[
        (-.913,0,.502,.087,.124,.085),(-.687,0,.533,.32,.201,.161),
        (-.39,0,.536,.42,.265,.238),(-.059,0,.567,.443,.273,.227),
        (.224,0,.567,.371,.21,.197),(.479,0,.507,.315,.172,.143),
        (.747,0,.448,.222,.134,.123),(.913,0,.386,.092,.063,.097)])
    for side in (-1,1):
        for y,z,x,r in ((-.455,.53,.317,.15),(.105,.55,.348,.145),(.5,.485,.265,.12)):
            _cord(m,"Body","Fluted spiracle housing",[
                (x*.68*side,y,z,r,.96*r),(x*.95*side,y,z-.013,1.22*r,1.15*r),
                (x*1.14*side,y,z-.029,r,r),(x*1.22*side,y,z-.032,.86*r,.77*r)],
                "sinew",rib=.13,density=(12,3))
    for n,(y,z,w,d,l,p) in enumerate((
        (-.75,.727,.316,.145,.42,.17),(-.53,.843,.452,.195,.38,.119),
        (-.302,.887,.523,.227,.371,.062),(-.069,.897,.522,.232,.36,-.012),
        (.186,.831,.459,.187,.375,-.071),(.395,.749,.386,.159,.35,-.104),
        (.618,.673,.302,.129,.345,-.116))):
        _plate(m,"Body","Thoracic mantle %02d"%n,y,z,w,d,l,p,"shell" if n%3 else "edge")
        for side in (-1,1):
            # Lower flange is separate from the mantle. Its silhouette breaks up the
            # flat flank and exposes a narrow dark joint behind the shoulder.
            _cord(m,"Body","Cheek of each layered scute",[
                (side*w*.58,y+l*.31,z-d*.71,.010,.008),
                (side*w*.84,y+.009,z-d*.75,.049,.067),
                (side*w*.97,y-l*.32,z-d*.91,.054,.057),
                (side*w*1.01,y-l*.61,z-d*1.04,.031,.042),
                (side*w*1.07,y-l*.95,z-d*.89,.003,.002)
            ],"old_shell" if n%2 else "shell",up=(side*.8,0,1),keel=.44,density=(9,2))
    _plate(m,"Body","Ocular visor",.781,.583,.232,.091,.256,-.11,"edge")
    m.shield("Body","Chiselled sagittal beak",[
        (.718,0,.545,.034,.028,.022),(.802,0,.509,.139,.063,.079),
        (.901,0,.451,.100,.052,.054),(.989,0,.349,.007,.013,.008)],keel=.77)
    _face(m,.146,.776,.396,.91)
    _leg(m,"Fore",(.309,.113,-.058),(.675,.448,-.544),.112)
    _leg(m,"Mid",(.397,.012,-.052),(.743,-.124,-.586),.123)
    _leg(m,"Hind",(.351,-.216,-.049),(.736,-.653,-.58),.132)
    _cord(m,"Tail","Narrowing caudal axis",[
        (0,.145,-.101,.273,.143),(0,-.078,-.121,.271,.154),
        (0,-.287,-.166,.207,.140),(0,-.548,-.174,.142,.118)],"sinew",rib=.14,density=(14,3))
    _plate(m,"Tail","Caudal base shield",-.276,.012,.257,.16,.361,.125,"old_shell")
    _plate(m,"Tail","Caudal joint cover",-.443,-.039,.194,.115,.329,.039)
    _cord(m,"Sting","Forked abdominal core",[
        (0,.094,-.637,.137,.107),(0,-.128,-.637,.13,.108),
        (0,-.301,-.58,.116,.093),(0,-.479,-.491,.095,.086)],"sinew",rib=.12,density=(12,2))
    for i,(y,z,p) in enumerate(((-.082,-.504,-.015),(-.226,-.477,-.062),(-.389,-.390,-.121))):
        _plate(m,"Sting","Folded caudal scale",y,z,.157-i*.013,.10,.263,p,"edge")
    for s in (-1,1):
        _cord(m,"Sting","Double caudal stylus",[
            (s*.051,-.362,-.553,.054,.072),(s*.080,-.504,-.477,.066,.059),
            (s*.148,-.707,-.322+s*.034,.045,.040),(s*.200,-.955,-.215+s*.047,.021,.022),
            (s*.259,-1.202,-.158+s*.06,.002,.002)],"horn",keel=.55,density=(12,2))
    # Long dorsal fan with a paired, forward-facing launch aperture.
    for i,(y,z,run,rise) in enumerate((
        (.366,.707,.247,.949),(.262,.761,.392,1.008),(.149,.814,.551,1.051),
        (.038,.832,.684,.991),(-.082,.844,.808,.941),(-.198,.834,.873,.812),
        (-.326,.819,.936,.689),(-.447,.796,.994,.521),(-.568,.783,1.062,.364))):
        _cord(m,"Quills","Raised quill sheath",[
            (0,y+.021,z-.147,.095,.089),(0,y,z-.006,.126,.112),
            (0,y-.042,z+.084,.112,.09),(0,y-.083,z+.142,.083,.074)],
            "old_shell",keel=.21,density=(12,2))
        for side in (-1,1):
            _cord(m,"Quills","Bony spur on needle root",[
                (side*.10,y+.05,z-.035,.013,.012),
                (side*.105,y-.028,z+.043,.055,.045),
                (side*.094,y-.087,z+.093,.033,.026),
                (side*.074,y-.177,z+.139,.002,.002)],"shell",up=(side*.6,0,1),density=(8,1))
        _cord(m,"Quills","Ridged lance %d"%i,[
            (0,y,z-.031,.060,.062),(0,y-.084,z+.119,.061,.060),
            (0,y-run*.345,z+rise*.55,.045,.047),(0,y-run*.642,z+rise*.825,.021,.024),
            (0,y-run,z+rise,.002,.002)],"horn" if i in (1,2) else "old_shell",
            keel=.41,density=(12,3))
    for s in (-1,1):
        _cord(m,"Quills","Paired dorsal launch spine",[
            (s*.116,.11,.744,.065,.064),(s*.127,.256,.804,.062,.056),
            (s*.156,.439,.887,.046,.039),(s*.191,.769,1.042,.029,.026),
            (s*.225,1.16,1.232,.003,.003)],"edge",density=(11,2))
        _cord(m,"Quills","Open needle gland",[
            (s*.105,.195,.737,.073,.067),(s*.105,.262,.765,.068,.064),
            (s*.1,.308,.777,.061,.061),(s*.1,.339,.78,.062,.060)],
            "horn",density=(12,2))
        _cord(m,"Quills","Gland aperture",[
            (s*.1,.333,.78,.046,.048),(s*.1,.343,.78,.047,.046)],"recess",density=(12,1))


    for group in m.parts["Quills"]:
        for piece in group:
            for vertex in piece.data.vertices:
                vertex.co -= Vector((0,.34,.78))


def _fan(m, name, outline):
    """Thin curved wing membrane. Each vein division ends on its own
    scallop, while the thick leading fold is continuous at the hinge."""
    def sheet(chords, steps, master):
        points,faces,uv = [],[],[]
        for i,(x,lead,back,z,camber) in enumerate(profile(outline,steps)):
            span = x/outline[-1][0]
            trailing = name == "WingTrailing"
            z -= span*(.19 if trailing else .145)
            z -= (.097 if trailing else .04)*sin(span*pi)
            camber *= .83 if trailing else .68
            bell = sin(pi*span)
            for j in range(chords+1):
                u = j/chords
                veins = (span*10.0+(.32*u-.29)*bell)
                lobe = abs(sin(veins*pi))**.61
                y = interpolate(lead,back,u)-.059*lobe*bell*u**4
                h = z + camber*sin(pi*u) - span*.12*u
                h += (.22-u)*(.59 if trailing else .71)*(lead-back)
                h += .019*bell*u*lobe + .024*bell*(1.-u)**13
                if trailing:
                    # Counter-sweep the leading fold inside the rotating rear hinge.
                    points.append((x*.981-y*.194,y*.981+x*.194,h))
                else:
                    points.append((x,y,h))
                uv.append((.006+.988*span,.006+.988*u))
                if i*j:
                    v = i*(chords+1)+j
                    faces.append((v-chords-2,v-1,v,v-chords-1))
        return points,faces,uv
    m.add(name,"Festooned beetle wing","membrane",sheet,(9,5),solid=False)


def _hand(m,part,skew):
    # The tips curl medially below the belly of a carried ground beetle.
    def cord(label,rows,mat,**kwargs):
        _cord(m,part,label,[(x,y+skew*min(1,-z*2),z,r,h) for x,y,z,r,h in rows],
              mat,up=(1,0,0),**kwargs)
    cord("Deep cargo socket",[
        (-.096,-.018,.102,.127,.144),(.009,.002,.021,.119,.122),
        (.101,.018,-.077,.091,.092),(.171,.021,-.207,.083,.086)],
        "sinew",rib=.14,density=(11,3))
    cord("Shoulder scale",[
        (.011,.011,.094,.051,.056),(.112,.023,.004,.113,.108),
        (.158,.041,-.086,.092,.093),(.221,.031,-.162,.017,.024)],
        "old_shell",keel=.3,density=(11,2))
    cord("Pronounced elbow joint",[
        (.148,.022,-.137,.079,.084),(.196,.037,-.233,.092,.097),
        (.195,.071,-.317,.059,.068)],"recess",rib=.12,density=(11,3))
    cord("Armoured carpus",[
        (.187,.046,-.252,.057,.063),(.187,.077,-.315,.081,.090),
        (.158,.114,-.411,.075,.082),(.118,.152,-.503,.07,.07),
        (.091,.165,-.539,.066,.059)],"old_shell",keel=.30,density=(11,2))
    cord("Elbow barb",[
        (.217,.044,-.277,.045,.045),(.228,.105,-.388,.033,.036),
        (.197,.175,-.501,.004,.003)],"edge")
    cord("Retaining knuckle",[
        (.121,.144,-.464,.047,.048),(.088,.171,-.563,.078,.073),
        (.066,.175,-.613,.049,.043)],"sinew",rib=.13,density=(10,3))
    if part=="GripFore":
        _cord(m,"Talon","Grip flexor",[(.018,-.015,.043,.049,.046),(0,0,0,.066,.059),
              (-.024,.017,-.103,.049,.041),(-.074,.028,-.188,.044,.036)],"old_shell",up=(1,0,0),rib=.14,density=(11,3))
        for k in (-1,1):
            _cord(m,"Talon","Opposed sickle finger",[
                (-.024,.025+k*.028,-.093,.041,.043),(-.072,.041+k*.066,-.196,.053,.048),
                (-.133,.056+k*.071,-.293,.035,.041),(-.204,.073+k*.046,-.347,.022,.025),
                (-.267,.067+k*.021,-.327,.003,.003)],"horn",up=(1,0,0),keel=.33,density=(10,2))


def transporter(m):
    insect_core(m,"Body","Long ribbed underside",[
        (-1.064,0,.574,.240,.146,.119),(-.776,0,.55,.418,.226,.199),
        (-.411,0,.56,.517,.246,.278),(-.094,0,.566,.536,.269,.274),
        (.207,0,.57,.576,.294,.281),(.512,0,.553,.546,.269,.242),
        (.837,0,.505,.389,.205,.211),(1.073,0,.472,.231,.167,.137),
        (1.209,0,.429,.106,.066,.081)],rib=.067)
    for s in (-1,1):
        wing_collar(m,s*.415,.149,.946,.166)
        wing_collar(m,s*.435,-.187,.86,.134)
        for i in range(5):
            y = -.72+.265*i
            x = s*(.34+.121*sin(i*.66))
            _cord(m,"Body","Fused ventral segment",[
                (.78*x,y-.21,.582,.119,.178),(x,y-.091,.585,.129,.19),
                (x,y+.035,.566,.134,.177),(.88*x,y+.122,.525,.116,.098)],
                "sinew" if i%2 else "old_shell",rib=.08,density=(9,2))
    for n,(y,z,w,d,l,p) in enumerate((
        (-.857,.818,.419,.205,.471,.205),(-.566,.943,.562,.241,.494,.157),
        (-.296,1.030,.636,.281,.506,.139),(-.032,1.092,.668,.289,.471,.067),
        (.235,1.112,.703,.303,.515,-.09),(.51,1.041,.671,.29,.492,-.148),
        (.749,.920,.501,.215,.410,-.198),(.961,.775,.349,.16,.383,-.188))):
        _plate(m,"Body","Dorsal carina %02d"%n,y,z,w,d,l,p,
               "shell" if n%3 else "edge",sweep=.34)
        for s in (-1,1):
            if 1 <= n <= 6:
                _cord(m,"Body","Recurved elytral point",[
                    (s*w*.49,y+.072,z-d*.42,.072,.054),
                    (s*w*.605,y-.037,z-d*.363,.071,.061),
                    (s*w*.74,y-.196,z-d*.22,.036,.035),
                    (s*w*.865,y-.338,z-d*.17,.003,.003)],
                    "edge",keel=.45)
    m.shield("Body","Axial facial ridge",[
        (.862,0,.744,.069,.049,.043),(.971,0,.636,.197,.091,.078),
        (1.091,0,.563,.132,.068,.084),(1.194,0,.388,.013,.012,.014)],keel=.72)
    _face(m,.222,1.027,.464,1.15)
    _fan(m,"WingPrimary",[
        (0,.081,-.057,0,.013),(.197,.167,-.271,.059,.041),(.515,.238,-.507,.133,.123),
        (.947,.292,-.727,.203,.167),(1.423,.313,-.752,.211,.175),
        (1.917,.280,-.644,.132,.133),(2.21,.171,-.492,.038,.091),
        (2.410,.07,-.324,-.091,.056),(2.49,-.091,-.127,-.196,.004)])
    _fan(m,"WingTrailing",[
        (0,.077,-.071,-.01,.018),(.172,.159,-.254,-.021,.042),
        (.55,.205,-.507,-.029,.079),(1.08,.256,-.678,-.048,.119),
        (1.504,.254,-.687,-.111,.125),(1.924,.172,-.597,-.179,.122),
        (2.243,.041,-.427,-.298,.081),(2.432,-.076,-.294,-.421,.045),
        (2.49,-.162,-.177,-.512,.002)])
    _cord(m,"Tail","Curved articulated abdomen",[
        (0,.188,-.037,.31,.152),(0,.009,-.071,.317,.191),
        (0,-.238,-.129,.264,.198),(0,-.445,-.236,.221,.177),
        (0,-.616,-.371,.17,.142),(0,-.736,-.541,.121,.092),
        (0,-.813,-.641,.067,.069)],"sinew",rib=.11,density=(14,3))
    for i,(y,z,w,p) in enumerate(((-.087,.118,.334,.136),(-.299,.054,.299,.187),
                                   (-.48,-.063,.239,.21),(-.631,-.213,.189,.244),
                                   (-.749,-.388,.129,.226))):
        _plate(m,"Tail","Scalloped caudal tergite",y,z,w,w*.57,w*.74+.121,p,
               "shell" if i<4 else "old_shell",sweep=.17)
    for s in (-1,1):
        _cord(m,"Tail","Hooked abdominal spurs",[
            (s*.054,-.62,-.457,.093,.092),(s*.114,-.792,-.555,.082,.084),
            (s*.127,-.862,-.689,.063,.058),(s*.111,-.858,-.791,.034,.032),
            (s*.071,-.791,-.879,.003,.003)],"horn",keel=.44,density=(11,2))
    _hand(m,"GripFore",-.10)
    _hand(m,"GripRear",.106)
