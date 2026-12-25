"""Section drawings for plates 10–16. Local +Y towards the face and +Z up."""
from math import cos, sin, tau, pi
from mathutils import Vector
from anatomy import profile
from special import _face, _plate
from design import wing_collar
from siege import _leg

SIDES = (-1, 1)


class Specimen:
    """Map source cages to paired, detachable local pivots. Angles are in radians."""
    def __init__(self, m):
        self.m = m
        self.rig = {}
        self.events = []
        self.node("Creature", "Body", (0,0,0), parent=None)

    def node(self, name, part, p, parent="Creature", mirrored=False, rotation=(0,0,0), zone="body", scale=1):
        assert name not in self.rig and (not parent or parent in self.rig)
        self.rig[name] = dict(part=part, parent=parent, position=p,
                              scale=(-scale if mirrored else scale,scale,scale), rotation=rotation, zone=zone)
        return name

    def pair(self, part, socket, *, zone=None, scale=1, parent="Creature", rotation=(0,0,0)):
        x,y,z = socket
        for sign, side in zip(SIDES,"LR"):
            self.node(part+side, part, (x*sign,y,z), parent, sign<0,
                      (rotation[0],sign*rotation[1],sign*rotation[2]), (zone+side if zone else "body"),scale)

    def eyes(self, x, y, z, size):
        _face(self.m,x,y,z,size)
        self.pair("Jaw", (x,y,z))

    def legs(self, rows):
        for part,socket,knee,tip,width in rows:
            _leg(self.m,part,knee,(*tip,-socket[2]),width)
            self.pair(part,socket,zone=part)

    def event(self, frame, name, node):
        assert node in self.rig
        self.events.append(dict(frame=frame, name=name, node=node))


def thunderwing(b):
    """High-altitude carrier. A stiff breast keel separates two exposed brood combs."""
    m=b.m
    b.eyes(.207,1.255,.68,1.66)
    m.shield("Body","Thorax and suspended brood muscle",[
        (-2.47,0,.68,.052,.10,.045),(-2.14,0,.82,.39,.27,.15),(-1.3,0,.95,.58,.34,.22),
        (-.54,0,1.04,.63,.36,.25),(.22,0,1.03,.66,.42,.29),(.74,0,.97,.55,.35,.32),
        (1.21,0,.841,.364,.26,.23),(1.54,0,.733,.098,.077,.056)],"sinew",density=(24,3))
    m.shield("Body","Overhanging orbital visor",[
        (.18,0,1.65,.03,.04,.05),(.58,0,1.33,.445,.20,.156),(.93,0,1.11,.488,.234,.134),
        (1.28,0,.966,.339,.133,.119),(1.59,0,.858,.022,.026,.031)],keel=.56,density=(19,3))
    m.shield("Body","Ventral keel",[
        (-2.39,0,.6,.035,.16,.09),(-1.41,0,.702,.089,.29,.26),(-.28,0,.753,.081,.27,.27),
        (.40,0,.741,.136,.17,.19),(.95,0,.70,.093,.21,.076)],"old_shell",keel=.42)
    for i in range(7):
        _plate(m,"Body","Scalloped dorsal shield",.34-.38*i,1.54-.068*i,.692-.007*i*i,.406,.601,.107)
    for s in SIDES:
        for y,z in ((.42,1.28),(-.29,1.12)):
            wing_collar(m,.562*s,y,z,.209)
        m.tendon("Body","Brood rail",[(s*x,y,z,w,h) for x,y,z,w,h in [
            (.13,-2.46,.63,.066,.059),(.47,-2.05,.72,.112,.166),(.548,-1.13,.77,.13,.199),
            (.586,-.21,.783,.133,.21),(.49,.54,.846,.16,.255),(.36,.98,.789,.068,.134)]],
            "old_shell",rib=.078)
        for i in range(6):
            y=.075-.394*i
            z=.554-.025*i
            x=s*(.267-.004*i)
            index=i*2+(s==1)
            egg=b.node(f"Egg{index:02}","Egg",(x,y,z),rotation=(.09,.064*s,.9*i),zone=f"egg{index:02}")
            b.event(18+index*6,"release",egg)
            m.tendon("Body","Prehensile brood claw",[
                (.471*s,y+.03,z+.31,.086,.093),(.537*s,y+.024,z+.207,.124,.144),
                (.533*s,y-.031,z+.053,.081,.096),(.436*s,y-.077,z-.071,.016,.018)],
                "edge" if i%2 else "shell",keel=.51,up=(0,1,0),density=(10,2))
            m.tendon("Body","Follicle",[(x,y-.161,z+.189,.032,.061),(x,y,z+.189,.17,.136),
                (x,y+.16,z+.19,.045,.089)],"sac_vein",rib=.095,density=(9,2))
        m.tendon("Body","Swept ear",[(s*x,y,z,w,h) for x,y,z,w,h in [
            (.751,.034,1.64,.008,.01),(.558,.38,1.345,.10,.12),(.502,.831,1.19,.166,.11),
            (.368,1.25,1.01,.066,.09),(.092,1.529,.878,.01,.01)]],"edge",keel=.7)
    m.tendon("Egg","Speckled chorion",[(0,-.013*t,t,r,r*.984) for t,r in [
        (-.247,.018),(-.222,.088),(-.163,.149),(-.053,.183),(.069,.164),(.176,.125),(.232,.058),(.241,.014)]],
        "eggshell",grain=.025,up=(1,0,0),density=(16,2))
    for j in range(5):
        a=tau*j/5
        m.tendon("Egg","Tapered cleavage seam",[(r*cos(a),r*sin(a),h,w,w*.69)
            for h,r,w in [(.22,.069,.004),(.175,.122,.009),(.066,.163,.006),(-.03,.179,.002)]],
            "edge",up=(1,0,0),density=(6,1))
    # Hand drawn, folded wing margins with long arched fingers terminating at each tooth.
    for name,pivot,rows in [
        ("WingPrimary",(.562,.42,1.28),[
            (0,.12,-.12,0,.03),(.62,.54,-.42,.36,.134),(1.41,.917,-.622,.61,.241),
            (1.83,1.02,-.84,.65,.356),(2.32,1.19,-.52,.715,.271),(2.91,1.35,-.65,.629,.189),
            (3.33,1.49,-.19,.58,.19),(3.85,1.62,-.23,.54,.147),(4.33,1.71,.66,.69,.067),
            (4.72,1.75,1.74,.81,.003)]),
        ("WingTrailing",(.562,-.29,1.12),[
            (0,.1,-.08,0,.03),(.62,.14,-.764,-.099,.19),(1.05,.08,-1.481,-.16,.22),
            (1.46,.14,-1.158,-.19,.24),(1.95,.16,-1.653,-.26,.224),(2.33,.22,-1.17,-.27,.20),
            (2.79,.255,-1.52,-.305,.199),(3.26,.29,-.86,-.37,.178),(3.88,.18,-.22,-.44,.101),
            (4.15,-.002,-.038,-.55,.002)])]:
        m.wing(name,"Scalloped amber web",rows)
        b.pair(name,pivot,zone="wing")
        spar=name.replace("Wing","Spar")
        m.tendon(spar,"Wing leading beam",[(x,y,z,.077-.068*x/rows[-1][0],.073-.065*x/rows[-1][0])
                                            for x,y,_,z,_ in rows],"horn",density=(9,3))
        stations=list(profile(rows,3))
        for dest in (3,5,7,9):
            def line(i):
                t=i/(dest*3)
                x,front,back,z,bow=stations[i]
                u=x/rows[-1][0]
                v=t**1.72
                h=z+sin(pi*v)*bow-.075*v*u+.012*sin(v*18.5+u*3)*sin(pi*v)*sin(pi*u)
                return x,front+v*(back-front),h,.041-.036*t,.033-.03*t
            m.tendon(spar,"Radial finger",[line(i) for i in range(1,3*dest+1)],"old_shell",density=(6,1))
        for side in "LR":
            b.node(spar+side,spar,(0,0,0),parent=name+side,zone="wing"+side)

def reaper(b):
    m=b.m
    # Narrow, elevated thorax with a suspended abdomen and two hinged sickles.
    m.shield("Body","Banded lower abdomen",[
        (-1.88,0,.68,.044,.094,.084),(-1.32,0,.75,.387,.302,.35),
        (-.78,0,.84,.452,.35,.32),(-.09,0,1.04,.267,.218,.268),
        (.22,0,1.22,.169,.18,.18)],"sinew")
    for i in range(5):
        _plate(m,"Body","Abdominal spear",-.28-i*.307,1.258-.039*i,.454+.05*sin(i)-.022*i,.31,.52,.085)
    neck=[(0,-.11,1.03,.22,.21),(0,.25,1.38,.171,.16),(0,.41,1.94,.241,.205),
          (0,.515,2.24,.381,.264),(0,.658,2.46,.174,.165),(0,.83,2.65,.153,.13)]
    m.tendon("Body","Vertical prothorax",neck,"sinew",up=(0,-1,0),rib=.117,density=(16,3))
    for i in range(4):
        z=1.27+.26*i
        w=.213+.049*i
        y=.289+i*.101
        m.shield("Body","Breast chevron",[(y-.32,0,z+.326,.051,.035,.017),
            (y-.13,0,z+.22,w,.153,.08),(y+.153,0,z+.081,w*.766,.118,.15),
            (y+.238,0,z-.096,.019,.016,.024)],"edge" if i==3 else "shell")
    m.shield("Body","Arrowhead crown",[(.417,0,3.027,.058,.066,.048),
        (.692,0,2.794,.422,.192,.216),(.95,0,2.736,.406,.163,.167),
        (1.188,0,2.655,.242,.077,.057),(1.389,0,2.59,.006,.02,.026)],keel=.49)
    for s in SIDES:
        m.tendon("Body","Crown spur",[(.51*s,.241,3.16,.009,.007),(.38*s,.613,2.899,.102,.107),
            (.332*s,.917,2.731,.123,.114),(.166*s,1.228,2.651,.028,.021)],"edge",keel=.5)
    b.eyes(.208,1.006,2.532,1.24)
    b.legs([("Mid",(.25,-.075,1.01),(.568,.758,.36),(1.1,1.522),.92),
            ("Hind",(.286,-.95,.779),(.657,-.514,.559),(1.18,-1.17),1.01)])
    b.pair("Elbow",(.263,.508,2.19),zone="arm")
    arm=[(-.11,0,0,.138,.152),(.241,.043,-.102,.141,.135),(.59,.072,-.213,.093,.081),
         (.775,.111,-.165,.129,.114),(.871,.276,.23,.141,.122),(.973,.39,.585,.101,.118),
         (1.029,.41,.741,.147,.122)]
    m.tendon("Elbow","Raised forearm",arm,"sinew",up=(0,1,0),rib=.094)
    m.scutes("Elbow","Forearm blade guards",arm,5,.177,up=(0,1,0))
    blade=[(-.08,0,-.04,.082,.101),(.098,.071,.047,.18,.195),(.438,.239,-.119,.141,.243),
           (.728,.406,-.494,.09,.212),(.854,.546,-.969,.054,.135),
           (.805,.637,-1.418,.025,.048),(.645,.695,-1.737,.002,.003)]
    m.tendon("Sickle","Curved cutting face",blade,"horn",up=(1,0,1),grain=.021,keel=.29,density=(14,4))
    m.scutes("Sickle","Laminar dorsal rib",blade,7,.173,"shell",up=(1,0,1))
    path=list(profile(blade,3))
    for i in range(4,16):
        x,y,z,r,h=path[i]
        m.tendon("Sickle","Saw tooth",[(x-h*.36,y,z-.076,.036,.048),
            (x-h*.85,y+.009,z,.043,.039),(x-h*1.24-.027,y+.059,z+.048,.002,.003)],
            "edge",up=(0,1,0),density=(7,1))
    for s in "LR":
        b.node("Sickle"+s,"Sickle",(1.029,.41,.741),"Elbow"+s,zone="arm"+s)
        b.event(36 if s=="L" else 60,"slash","Sickle"+s)


def burrower(b):
    m=b.m
    m.shield("Body","Dorsal muscle wedge",[
        (-1.92,0,.49,.204,.174,.143),(-1.396,0,.583,.829,.426,.268),
        (-.539,0,.646,1.027,.647,.42),(.38,0,.601,.98,.569,.377),
        (1.13,0,.518,.647,.367,.291),(1.609,0,.384,.243,.168,.132)],"sinew")
    for i in range(7):
        _plate(m,"Body","Interlocking soil shield",.978-.416*i,1.49-.072*(i-2)**2,
               1.083-.049*(i-3)**2,.687,.742,.018)
    m.shield("Body","Low prow",[(.622,0,1.102,.481,.335,.182),
        (1.044,0,.847,.738,.322,.205),(1.382,0,.69,.539,.256,.157),
        (1.736,0,.471,.273,.164,.119),(1.794,0,.328,.04,.021,.032)],keel=.633)
    b.eyes(.326,1.409,.424,1.715)
    b.legs([("Mid",(.824,-.433,.67),(.701,.029,.127),(1.024,.114),1.397),
            ("Hind",(.722,-1.21,.586),(.591,-.319,.2),(.976,-.674),1.268)])
    b.pair("Spade",(.79,.552,.649),zone="dig")
    m.tendon("Spade","Thick digging arm",[(-.24,-.146,.035,.284,.267),(.16,.047,.04,.316,.291),
        (.577,.34,.123,.396,.324),(.799,.708,-.018,.303,.28),(.808,1.117,-.194,.45,.21)],
        "sinew",rib=.085,density=(15,3))
    for i in range(3):
        x=.468+.16*i
        y=.353+.334*i
        z=.328-.159*i
        m.shield("Spade","Shovel knuckle",[(y-.57,x-.24,z-.134,.231,.096,.131),
            (y-.185,x-.093,z,.409+.084*i,.264,.245),(y+.156,x,z-.029,.426+.087*i,.241,.167),
            (y+.34,x,z-.152,.341+.105*i,.157,.15)],"old_shell" if i==1 else "shell",keel=.45)
    for i in range(-2,3):
        x=.80+i*.246
        y=1.944-.082*i*i
        m.tendon("Spade","Polished digging tine",[(x-.068*i,.743,-.163,.126,.112),
            (x-.046*i,1.051,-.037,.148,.176),(x,1.339,-.179,.136,.166),
            (x+i*.021,y*.888,-.396,.109,.106),(x+i*.026,y,-.645,.015,.013)],
            "horn",keel=.66,density=(11,3))
    b.event(31,"surface","Creature")
    b.event(52,"dig","SpadeL")


def starbreaker(b):
    m=b.m
    b.eyes(.298,1.52,.535,1.93)
    m.shield("Body","Heavy launching thorax",[
        (-2.03,0,.804,.233,.251,.223),(-1.30,0,.861,.966,.557,.39),
        (-.334,0,.966,1.193,.701,.472),(.628,0,.877,.914,.473,.363),
        (1.36,0,.724,.572,.338,.319),(1.777,0,.603,.243,.113,.171)],"sinew")
    for i in range(5):
        _plate(m,"Body","Overlapping dorsal shield",.662-i*.504,1.58-.055*(i-2)**2,
               1.055-.073*(i-2)**2,.499,.849,.09)
    m.shield("Body","Low angular helmet",[(.39,0,1.477,.19,.098,.109),(.78,0,1.297,.707,.263,.276),
        (1.30,0,.959,.642,.221,.162),(1.685,0,.843,.351,.138,.119),(1.99,0,.753,.02,.026,.014)],keel=.66)
    b.legs([("Fore",(.666,.829,.829),(.526,.417,.289),(1.045,1.102),1.41),
            ("Mid",(1.009,-.071,.829),(.686,.047,.327),(1.271,.226),1.63),
            ("Hind",(.805,-1.24,.816),(.739,-.502,.16),(1.26,-1.021),1.61)])
    b.pair("Sac",(.923,-.36,1.384),zone="charge")
    b.pair("Valve",(.607,-.32,1.572),zone="cover")
    m.tendon("Sac","Pressurised energy bladder",[(0,y,z,w,h) for y,z,w,h in [
        (-.911,-.106,.054,.072),(-.637,.06,.287,.381),(-.12,.154,.431,.476),
        (.361,.102,.429,.417),(.643,.013,.231,.264),(.822,-.145,.052,.044)]],
        "plasma",grain=.045,density=(23,3))
    for k in range(6):
        y=-.625+.216*k
        q=1-.55*y*y
        m.tendon("Sac","Retaining capillary",[(q*x,y+.053*sin(z*17+k),q*z,w,w) for x,z,w in [
            (-.273,.354,.022),(.006,.639,.018),(.274,.539,.012),(.446,.184,.023),(.346,-.23,.017)]],
            "edge",up=(0,1,0),density=(7,2))
    m.shield("Valve","Retracting lateral hatch",[
        (-.916,.194,-.017,.026,.048,.03),(-.547,.289,.218,.348,.156,.086),
        (.052,.343,.412,.402,.163,.104),(.472,.384,.298,.352,.137,.076),
        (.824,.522,.031,.029,.035,.021)],keel=.47)
    b.node("Howitzer","Howitzer",(0,-.911,1.322),zone="weapon")
    barrel=[(0,-.266,-.328,.32,.36),(0,.056,.153,.456,.407),(0,.37,.721,.338,.312),
            (0,.863,1.249,.262,.241),(0,1.506,1.74,.368,.326),(0,1.77,1.92,.261,.243)]
    m.tendon("Howitzer","Raised muscular firing canal",barrel,"old_shell",up=(1,0,0),rib=.087,density=(19,3))
    for k in range(8):
        a=k*tau/8
        m.tendon("Howitzer","Fluted launcher rib",[
            (cos(a)*r,y-.7*r*sin(a),z+.7*r*sin(a),w,w*.879) for y,z,r,w in [
                (-.28,-.18,.415,.066),(.16,.33,.41,.13),(.627,.982,.271,.086),
                (1.089,1.425,.317,.085),(1.541,1.721,.441,.122),(1.887,1.893,.579,.071),
                (2.213,2.139,.736,.004)]],"shell" if k%2 else "edge",keel=.55,density=(10,3))
    b.node("Core","Core",(0,1.792,1.942),"Howitzer",zone="charge")
    m.tendon("Core","Charged nucleus",[(0,-.26,-.182,.135,.117),(0,-.043,-.052,.279,.27),
        (0,.121,.09,.241,.212),(0,.228,.171,.044,.036)],"plasma",grain=.012,density=(21,3))
    b.event(28,"expose","SacL")
    b.event(28,"expose","SacR")
    b.event(62,"discharge","Core")


def leviathan(b):
    """Hollow worm. Each annulus closes only across its own wall, never across the lumen."""
    m=b.m
    def annulus(part,title,rows,mat,amp):
        def surface(n,steps,detail):
            points=[]
            stations=list(profile(rows,steps))
            for y,r,flare in stations:
                for i in range(n):
                    a=tau*i/n
                    radius=r*(1+amp*(.58*cos(9*a+y*.63)+.25*sin(5*a)+.17*sin(21*a)))
                    points.append((cos(a)*radius,y+flare*(.32*sin(7*a)+.67*max(0,sin(a))**4),sin(a)*radius*.929))
            faces=[]
            for j in range(len(stations)):
                p,q=j*n,((j+1)%len(stations))*n
                for i in range(n):
                    k=(i+1)%n
                    faces.append((p+i,p+k,q+k,q+i))
            return points,faces,None
        m.add(part,title,mat,surface,(54,2))
    b.rig["Creature"]["position"]=(0,0,2.186)
    annulus("Body","Crown of the tunnel",[
        (-1.81,2.218,.08),(-.981,2.58,.613),(-.188,2.721,.51),(.431,2.639,.7),
        (.838,2.352,.508),(.739,2.227,.38),(.323,2.103,.167),(-1.495,2.02,.024)],"shell",.053)
    annulus("Ring","Interlocking plated body segment",[
        (-1.624,2.039,.327),(-1.478,2.451,.373),(-.844,2.575,.21),(-.337,2.502,.08),
        (.073,2.227,.11),(.018,1.967,.14),(-1.57,1.947,.03)],"old_shell",.048)
    annulus("Ring","Raised annular edge",[
        (-.853,2.443,.139),(-.71,2.632,.141),(-.543,2.611,.092),(-.437,2.481,.091)],"shell",.051)
    annulus("Maw","Sensitive interior",[
        (-1.774,2.104,.1),(.223,2.202,.11),(.758,2.282,.3),(.77,2.043,.356),
        (.335,1.898,.138),(-.327,1.968,.168),(-.832,1.824,.036),(-1.605,1.918,.084)],"tissue",.064)
    # Thick interleaved dorsal leaves meet along the flanks, leaving the inner throat clear.
    for a in (-1.35,-.84,-.35,.15,.65,1.15):
        for part,y0 in (("Body",.378),("Ring",-.275)):
            def blade(rings,steps,detail):
                pts=[]
                rows=[(-1.26,.066,2.634),(-.855,.29,2.762),(-.331,.366,2.763),
                      (.012,.343,2.657),(.23,.227,2.501),(.299,.085,2.369)]
                for y,w,r in profile(rows,steps):
                    for i in range(rings):
                        turn=tau*i/rings
                        u=cos(turn)
                        angle=a+w*u
                        radius=r+.127*sin(turn)-.054*u*u
                        pts.append((radius*sin(angle),y0+y-.192*abs(u)**3+.118*cos(angle),
                                    radius*.929*cos(angle)))
                return pts,m._skin_faces(len(pts)//rings,rings),None
            m.add(part,"Ridged crown plate","shell" if a<1 else "old_shell",blade,(11,2))
    b.node("Maw","Maw",(0,0,0),zone="mouth")
    for i in range(5):
        b.node("Band"+str(i),"Ring",(0,-1.226-i*1.448,-.048*i**2),rotation=(.068*i,0,0))
    m.tendon("Tooth","Recurved cusp",[(0,-.083,.177,.179,.168),(0,.036,.014,.235,.213),
        (0,.113,-.217,.174,.164),(0,.097,-.498,.061,.084),(0,-.066,-.763,.006,.003)],
        "edge",keel=.41,up=(1,0,0),density=(13,3))
    m.tendon("Tooth","Gingival fold",[(0,-.22,.13,.115,.143),(0,.002,.112,.247,.192),
        (0,.169,.069,.203,.172),(0,.266,.003,.106,.066)],"sac_vein",density=(10,2))
    for j in range(2):
        for i in range(21):
            a=tau*(i+.467*j)/21
            r=2.156-.234*j
            pos=(r*sin(a),.734-.931*j+.255*max(0,cos(a))**4,r*.929*cos(a))
            b.node(f"Tooth{j}_{i}","Tooth",pos,"Maw",rotation=(0,a,0),zone="mouth",
                   scale=(1-.316*j)*(.91+.14*sin(i*31.12)))
    b.event(39,"open_tunnel","Maw")


def stormcaller(b):
    m=b.m
    b.eyes(.177,.982,.459,1.18)
    m.shield("Body","Thorax with raised fan sockets",[
        (-1.428,0,.607,.071,.122,.091),(-.895,0,.681,.488,.293,.276),
        (-.141,0,.732,.694,.483,.341),(.463,0,.649,.619,.361,.244),
        (1.004,0,.529,.331,.222,.176),(1.226,0,.457,.104,.047,.061)],"sinew")
    for k in range(4):
        _plate(m,"Body","Mantle",.408-k*.39,1.144-.049*k,.666-.063*k,.347,.626,.04)
    m.shield("Body","Forked face visor",[
        (.108,0,1.221,.079,.049,.048),(.47,0,.948,.509,.253,.124),
        (.799,0,.778,.407,.113,.141),(1.126,0,.68,.262,.074,.051),
        (1.393,0,.588,.019,.016,.026)],keel=.637)
    b.legs([("Fore",(.434,.647,.556),(.46,.521,.169),(.796,.888),.89),
            ("Mid",(.581,-.027,.639),(.607,-.008,.169),(1.12,-.112),.92),
            ("Hind",(.466,-.646,.56),(.552,-.334,.177),(.907,-.703),.94)])
    # Seven actively tensioned vanes rotate outwards on independent dorsal hinges.
    def point(u,v):
        r=.034+u*(2.407-.581*abs(v)**2+.03*sin(31*v)*u**4)
        return (.405*r*v,-.208*u+.437*u*u-.26*v*v*u+.041*sin(32*v)*u,r*(1-.094*v*v))
    def pleat(n,steps,detail):
        pts,faces,uv=[],[],[]
        for i in range(5*steps+1):
            u=i/(5*steps)
            for j in range(n+1):
                v=2*j/n-1
                pts.append(point(u,v))
                uv.append((.006+.988*u,.5+.49*v))
                if i and j:
                    p=len(pts)-1
                    faces.append((p-n-2,p-n-1,p,p-1))
        return pts,faces,uv
    m.add("WingFan","Pleated sector of fan","membrane",pleat,(32,2),solid=False)
    for k in range(-4,5):
        m.tendon("Rib","Fluted tensioning rib",[
            (*point(i/10,k/4),(.039 if k%4==0 else .024)*(1.07-.97*i/10),.029-.026*i/10)
            for i in range(11)],"edge" if k%4 else "horn",up=(0,1,0),density=(6,1))
    for k in range(-3,4):
        x=.141*k
        name="Fan"+str(k)
        pos=(x,-.561+.124*abs(k),1.019-.039*abs(k))
        m.tendon("Body","Flexible vane root",[(x*.743,pos[1],.733,.119,.122),
            (x,pos[1],.938,.127,.144),(x*1.194,pos[1],1.213-.078*abs(k),.073,.052)],
            "old_shell",up=(0,1,0),rib=.091)
        b.node(name,"WingFan",pos,rotation=(.181-.039*abs(k),.413*k,.036*k),zone=name)
        b.node("Rib"+str(k),"Rib",(0,0,0),parent=name,zone=name)
    b.event(31,"veil_on","Fan0")
    b.event(81,"veil_off","Fan0")


def scavenger(b):
    m=b.m
    # Drawn large to retain the spacing of the pore pattern, then scaled at the root.
    b.rig["Creature"]["scale"]=(.174,)*3
    b.eyes(.212,.861,.259,.94)
    m.shield("Body","Flexible ventral pad",[
        (-1.138,0,.428,.14,.091,.143),(-.673,0,.438,.453,.372,.204),
        (-.066,0,.437,.546,.423,.216),(.527,0,.422,.45,.309,.187),(.924,0,.343,.193,.165,.132)],"old_shell")
    for i in range(7):
        y=.601-.253*i
        z=.976-.047*(i-2.8)**2
        w=.579-.022*(i-2.8)**2
        m.shield("Body","Overlapping ivory scute",[
            (y-.273,0,z-.243,w*.818,.147,.147),(y-.182,0,z-.311,w,.327,.258),
            (y+.083,0,z-.254,w*.94,.294,.215),(y+.203,0,z-.308,w*.783,.254,.146)],
            "pearl",keel=.066,scallop=.024,density=(19,2))
    m.shield("Body","Low hood",[(.491,0,.656,.287,.184,.076),(.708,0,.551,.391,.196,.137),
        (.93,0,.411,.28,.118,.074),(1.064,0,.331,.026,.057,.032)],"pearl",keel=.188)
    b.legs([("Fore",(.316,.513,.343),(.264,.204,.059),(.483,.417),.442),
            ("Mid",(.42,-.036,.357),(.226,-.016,.031),(.42,-.061),.41),
            ("Hind",(.372,-.56,.337),(.193,-.142,.052),(.381,-.417),.416)])
    b.pair("Feeler",(.195,.86,.367))
    m.tendon("Feeler","Jointed tactile filament",[(0,0,0,.037,.041),(.163,.127,.188,.036,.032),
        (.288,.342,.262,.023,.022),(.374,.632,.207,.019,.017),(.412,.889,-.063,.008,.009),
        (.423,.931,-.126,.013,.017)],"edge",rib=.14,density=(8,4))
    b.node("Palp","Palp",(0,.826,.271),zone="repair")
    for s in SIDES:
        m.tendon("Palp","Resin-bearing palps",[(.069*s,-.073,.017,.05,.058),(.083*s,.098,-.021,.067,.042),
            (.036*s,.234,-.113,.043,.039),(.047*s,.292,-.246,.027,.014)],
            "horn",up=(1,0,0),rib=.084)
    m.tendon("Palp","Amber exudate",[(0,.163,-.066,.018,.022),(0,.252,-.167,.044,.032),
        (0,.298,-.247,.064,.029),(0,.401,-.267,.034,.007)],"eye",up=(1,0,0))
    b.event(51,"attach","Palp")
    b.event(67,"repair","Palp")
