"""Tank lineage. Broad, swept shields follow the dome rather than lying flat.

The section drawing is shared by the dorsal plates, headdress and shin guards.
Each local section describes a midrib with a folded-under horny margin.
"""
from math import sin, cos, pi
from anatomy import profile


# Transverse coordinates (distance from keel, rise, margin curl).
_RIM = [(-1.,0),(-.98,.32),(-.9,.37),(-.81,.31),(-.31,.61),(-.06,.92),
        (0.,1.0),(.07,.88),(.53,.44),(.82,.31),(.93,.39),(.99,.31),
        (1.,.04),(.96,-.16),(.38,-.47),(-.34,-.53),(-.93,-.2)]


def _plate(m, part, title, rows, skin, project, seed=1):
    """Loft sections in an arbitrary local frame. Both rims have a rolled bevel."""
    def mesh(n, steps, master):
        ring = list(profile(_RIM, 2 if master else 1))
        verts = []
        path = list(profile(rows, steps))
        for i, (station, offset, base, half, rise) in enumerate(path):
            t = i/(len(path)-1)
            for u, v in ring:
                # A shallow bite out of one lip; longitudinal growth striae.
                ripple = sin(seed*6 + u*2 + 23*t) * sin(t*pi)
                width = max(.002, half) * (1 + .044*ripple*u**6)
                crown = max(.002,rise)
                if master:
                    v += .023*sin(36*u + t*8)*sin(t*pi) + .015*sin(53*t + u*5)
                verts.append(project(station, offset+width*u, base+crown*v, u, t))
        return verts, m._skin_faces(len(path), len(ring)), None
    m.add(part,title,skin,mesh,(len(_RIM),1))


def _dome(m, giant):
    # Three nested courses. Posterior tips turn out while the forward tongues
    # run under the next scute. The skirts actually wrap around the flanks.
    def tile(y, theta, reach, width, tilt, slip, label, seed, side):
        horn = .295 if giant and theta < .75 else (.085 if theta < .75 else .087)
        def crown(p, a, r, u, t):
            radius = 1.49-.196*(p+.13)**2
            top = 1.85-.190*(p+.19)**2
            drop = .97-.121*(p+.16)**2
            return (side*(radius+r)*sin(a), p,
                    top - drop*(1-cos(a)) + r*cos(a))
        # y stations start at the hooked posterior tip.
        rows = [(y-reach*1.37,theta+slip, .202+horn, .008,.012),
                (y-reach*1.01,theta+slip*.8,.149+horn*.69, width*.20,.054),
                (y-reach*.85,theta+slip*.57,.108+horn*.35, width*.67,.082),
                (y-reach*.74,theta+slip*.43,.080+horn*.18, width*.87,.091),
                (y-reach*.46,theta+slip*.24,.046,width*.77,.143),
                (y-reach*.12,theta, .016,width, .128),
                (y+reach*.16,theta-tilt*.3,-.023,width*.94,.098),
                (y+reach*.48,theta-tilt*.62,-.062,width*.80,.073),
                (y+reach*.86,theta-tilt,-.098,width*.57,.062)]
        skin = 'old_shell' if giant and seed%4 != 0 else ('edge' if seed%3 == 1 else 'shell')
        _plate(m,'Body',label,rows,skin,crown,seed)
    for i, (y, reach, w) in enumerate([(-1.51,.44,.53),(-1.00,.49,.45),
            (-.41,.56,.42),(.22,.57,.40),(.81,.52,.45),(1.29,.43,.50)]):
        tile(y,0,reach,w,0,(-1)**i*.056,'Axial shield',i,1)
    for side in (-1,1):
        for i,(y, reach, w) in enumerate([(-1.45,.49,.49),(-.89,.52,.44),
                (-.24,.58,.41),(.42,.55,.42),(.99,.51,.51)]):
            tile(y,.534,reach,w,.04,.108,'Shoulder tectrix',i+7,side)
        for i,(y, reach, w) in enumerate([(-1.44,.50,.40),(-.89,.53,.42),
                (-.28,.53,.41),(.33,.56,.42),(.915,.49,.44)]):
            tile(y,1.02,reach,w,.13,.253,'Flaring skirt',i+12,side)


def _head(m, giant):
    skin = "old_shell" if giant else "shell"
    def face(y, x, z, u, t):
        return x, y-.087*u*u, z-.12*u*u*sin(t*pi)
    _plate(m,"Body","Downturned triangular rostrum",[
        (1.13,0,1.04,.34,.1),(1.38,0,1.003,.51,.213),
        (1.61,0,.892,.58,.22),(1.78,0,.78,.49,.185),
        (1.87,0,.706,.37,.15),(1.98,0,.546,.21,.127),
        (2.03,0,.373,.02,.026)],skin,face)
    for s in (-1,1):
        def brow(y, x, z, u, t):
            return s*x, y-.09*u*sin(t*pi), z-.086*u*sin(t*pi)
        _plate(m,"Body","Hooked lateral cheek",[
            (.84,.92,1.33,.012,.014),(1.01,.845,1.215,.12,.064),
            (1.22,.811,1.15,.297,.12),(1.35,.786,1.083,.349,.132),
            (1.49,.708,.987,.295,.118),(1.635,.655,.87,.315,.094),
            (1.69,.67,.814,.28,.078),(1.76,.736,.699,.012,.013)],skin,brow,7)
        _plate(m,"Body","Swept frontal crown",[
            (.90,.680,1.819,.006,.014),(1.045,.546,1.604,.099,.063),
            (1.186,.437,1.451,.16,.10),(1.348,.372,1.38,.26,.142),
            (1.426,.303,1.32,.314,.163),(1.57,.289,1.214,.302,.145),
            (1.714,.191,1.132,.193,.10),(1.838,.086,1.044,.123,.072),
            (1.928,.022,.976,.011,.010)],skin,brow,15)
        m.tendon("Body","Orbital arch",[(s*.452,1.251,.661,.19,.167),
            (s*.63,1.571,.609,.209,.189),(s*.595,1.693,.565,.161,.135),
            (s*.433,1.865,.562,.025,.054)],"recess")
        m.tendon("Body","Compound eye",[(s*.787,1.563,.668,.021,.018),
            (s*.764,1.672,.635,.071,.061),(s*.700,1.766,.608,.068,.054),
            (s*.545,1.825,.584,.006,.007)],"eye",grain=.024,density=(12,2))
        m.tendon("Body","Subocular return",[(s*.762,1.527,.584,.016,.028),
            (s*.808,1.645,.564,.049,.043),(s*.722,1.772,.549,.038,.029),
            (s*.553,1.862,.584,.007,.01)],"horn",up=(s,0,1),keel=.32,density=(10,2))
        m.tendon("Body","Maxillary lobe",[(s*.426,1.126,.70,.147,.147),
            (s*.655,1.281,.544,.165,.164),(s*.698,1.405,.383,.119,.125),
            (s*.671,1.512,.368,.087,.08)],"sinew",up=(1,0,0),rib=.11)
        m.tendon("Body","Palpal sickle",[(s*.702,1.38,.40,.082,.077),
            (s*.681,1.536,.351,.099,.094),(s*.642,1.64,.298,.059,.059),
            (s*.514,1.748,.311,.003,.004)],"horn",keel=.42)
        m.tendon("Body","Inner beak",[(s*.09,1.484,.544,.109,.13),
            (s*.118,1.752,.432,.111,.154),(s*.099,1.852,.329,.083,.086),
            (s*.068,1.887,.266,.003,.004)],"horn",rib=.055)
    m.tendon("Jaw","Folded jaw sheath",[(.004,-.142,.042,.076,.107),
        (.039,.009,.009,.183,.165),(.083,.186,-.014,.158,.121),
        (.092,.274,-.074,.12,.106),(.11,.305,-.11,.056,.06)],"sinew",rib=.108)
    m.tendon("Jaw","Clasping ivory",[(.065,.104,.013,.087,.097),
        (.078,.245,-.068,.135,.122),(.084,.345,-.169,.087,.074),
        (.046,.445,-.311,.056,.048),(-.026,.523,-.392,.028,.026),
        (-.108,.567,-.427,.003,.003)],"horn",keel=.37,density=(13,2))
    m.tendon("Jaw","Inner lower tooth",[(-.037,.057,-.049,.075,.09),
        (-.051,.183,-.122,.069,.104),(-.054,.269,-.213,.054,.057),
        (-.097,.372,-.267,.002,.003)],skin,keel=.54)


def _leg(m, part, side_sweep, base, giant):
    # Leg profiles are drawn in joint space, before the existing siege scale.
    skin = 'old_shell' if giant else 'shell'
    def P(x,z,w,h,dy=0):
        return x,x*side_sweep+dy,z,w,h
    m.tendon(part,"Pleated muscle", [P(-.116,-.092,.075,.068), P(.025,-.126,.158,.168),
        P(.172,-.16,.135,.127),P(.236,-.116,.109,.123),P(.305,-.067,.106,.114),
        P(.367,-.101,.106,.106),P(.417,-.163,.087,.09)],"sinew",
        grain=.111,rib=.112,density=(13,2))
    m.tendon(part,"Basal hoop",[P(.051,-.144,.171,.172),P(.094,-.134,.164,.174),
        P(.132,-.128,.168,.146),P(.188,-.161,.146,.114)],"old_shell",rib=.073,density=(12,1))
    m.tendon(part,"Joint condyle",[P(.224,-.12,.059,.066),P(.273,-.105,.101,.119),
        P(.316,-.089,.115,.111),P(.368,-.097,.089,.092)],"horn",grain=.034,density=(11,2))
    m.tendon(part,"Tibial constrictor",[P(.276,-.052,.09,.092),
        P(.367,-.137,.106,.10),P(.412,-.19,.114,.091),P(.49,-.298,.091,.080),
        P(.541,-.394,.067,.054),P(.612,-.45,.036,.035)],"sinew",grain=.104,rib=.102)
    def shank(x,y,z,u,t):
        slope = y*(.19+.45*t)
        return x+.023*sin(t*pi)+.052*(1-u*u)*sin(t*pi)+slope*u*.08,x*side_sweep+y,z-.58*y*u
    _plate(m,part,'Knee escutcheon',[
        (.29,0,.099,.005,.006),(.321,0,.045,.086,.036),(.362,0,.022,.139,.063),
        (.395,0,-.013,.16,.07),(.462,0,-.08,.149,.061),
        (.473,0,-.128,.116,.044),(.494,0,-.154,.019,.01)],skin,shank,8)
    _plate(m,part,'Distal blade',[
        (.376,0,-.024,.005,.006),(.413,0,-.028,.087,.032),(.452,0,-.069,.138,.059),
        (.503,0,-.117,.149,.084),(.543,0,-.172,.138,.072),
        (.575,0,-.244,.104,.064),(.621,0,-.36,.077,.047),
        (.643,0,base+.009,.009,.008)],skin,shank,3)
    # Thin overlapping returns at the knee lead into two lateral spurs.
    for s in (-1,1):
        m.tendon(part, "Elongated tibial pleat", [
            P(.442,-.05,.004,.004,s*.053), P(.521,-.102,.021,.024,s*.106),
            P(.559,-.194,.024,.021,s*.095), P(.597,-.267,.015,.020,s*.070),
            P(.642,-.445,.002,.003,s*.021)],"edge",up=(0,1,0),density=(7,1))
        m.tendon(part,"Divided tarsus",[P(.493,-.226,.07,.07,s*.073),
            P(.54,-.307,.072,.063,s*.070),P(.567,-.423,.048,.045,s*.054),
            P(.601,base+.027,.022,.021,s*.039),P(.644,base,.003,.003,s*.021)],
            "horn",up=(0,1,0),keel=.27,density=(8,2))
        for j in range(2):
            x=.405+j*.086
            z=-.137-j*.111
            m.tendon(part,"Ankle spine",[P(x,z,.039,.037,s*(.118-j*.017)),
                P(x+.035,z-.063,.033,.036,s*(.127-j*.022)),
                P(x+.038,z-.143,.003,.004,s*(.121-j*.025))],"edge",up=(0,1,0),density=(7,1))


def tank(m, giant=False):
    m.shield("Body","Soft unarmoured venter",[
        (-1.88,0,.984,.28,.15,.226),(-1.61,0,.952,.642,.303,.427),
        (-1.043,0,.935,.966,.489,.568),(-.467,0,.916,1.111,.604,.626),
        (.207,0,.866,1.156,.674,.584),(.816,0,.829,.962,.572,.466),
        (1.252,0,.731,.747,.421,.36),(1.593,0,.646,.529,.298,.259),
        (1.824,0,.572,.263,.111,.173)],"sinew",keel=.02,scallop=.059,density=(22,2))
    m.shield("Body","Continuous mantle",[
        (-1.91,0,1.047,.212,.123,.102),(-1.52,0,1.118,.837,.292,.195),
        (-.845,0,1.13,1.158,.487,.285),(-.221,0,1.14,1.323,.602,.273),
        (.431,0,1.087,1.237,.59,.274),(.943,0,1.021,1.053,.445,.255),
        (1.411,0,.892,.721,.381,.201),(1.712,0,.72,.433,.192,.141)],
        "old_shell",keel=.19,density=(23,2))
    for side in (-1,1):
        for i,(p,w,z) in enumerate([(-1.51,.756,.941),(-1.082,.99,.908),
                (-.63,1.082,.855),(-.206,1.151,.813),(.251,1.104,.802),
                (.695,1.021,.76),(1.097,.832,.749)]):
            m.tendon("Body","Segmental fold",[(side*w*.53,p+.208,z+.382,.146,.174),
                (side*w*.91,p+.106,z+.224,.187,.209),(side*w,p,z-.054,.173,.146),
                (side*w*.831,p-.126,z-.274,.149,.131),
                (side*w*.571,p-.195,z-.413,.116,.085)],"sinew",
                up=(0,1,0),grain=.12,rib=.072,density=(9,2))
    # Broad shingled side shields leave the knees and underside exposed.
    for side in (-1,1):
        for i in range(5):
            y=.89-.529*i
            x=1.376-.143*y*y
            m.tendon("Body","Overlapping shield skirt",[
                (side*(x-.269),y+.313,1.399,.082,.054),
                (side*(x-.064),y+.108,1.226,.233,.199),
                (side*(x+.074),y-.089,.987,.316,.207),
                (side*(x+.152),y-.341,.776,.171,.129),
                (side*(x+.177),y-.558,.749,.008,.004)],
                "shell" if i%2 else "edge",up=(side,0,.4),keel=.36,density=(12,3))
    _dome(m, giant)
    _head(m, giant)
    _leg(m,'Fore',.49,-.52,giant)
    _leg(m,'Mid',-.103,-.52,giant)
    _leg(m,'Hind',-.53,-.51,giant)



def super_tank(m):
    """Crusher. Its ventral pivot and walking sockets match the existing heavy rig."""
    from special import _face, _plate as scute
    _face(m,.315,1.43,.585,2.01)
    m.shield("Body","Long ventral trunk",[
        (-2.404,0,.908,.076,.107,.079),(-1.981,0,.963,.517,.362,.312),
        (-1.36,0,.918,.842,.456,.416),(-.447,0,.923,1.018,.591,.517),
        (.307,0,.851,1.034,.508,.47),(.955,0,.766,.84,.424,.445),
        (1.455,0,.671,.44,.302,.227),(1.737,0,.578,.145,.116,.127)],
        "sinew",keel=.093,density=(22,3))
    for k in range(8):
        t=k/7
        y=.776-k*.397
        w=1.179-.675*t*t
        z=1.567+.169*sin(t*pi)-.387*t
        scute(m,"Body","Serial dorsal shield",y,z,w,.681-.213*t,.728,.087,
              "old_shell" if k%3==2 else "shell")
        for side in (-1,1):
            m.tendon("Body","Segmental spur",[
                (side*w*.66,y+.13,z-.328,.143,.156),
                (side*w*.896,y-.102,z-.467,.218,.204),
                (side*w,y-.428,z-.458,.147,.105),
                (side*w*1.126,y-.665,z-.286,.008,.006)],
                "edge",keel=.57,density=(10,2))
    m.shield("Body","Forward battering hood",[
        (.361,0,1.602,.072,.053,.041),(.718,0,1.238,.727,.334,.244),
        (1.032,0,1.003,.672,.291,.213),(1.514,0,.872,.428,.121,.121),
        (1.832,0,.752,.042,.034,.057)],keel=.508,density=(19,3))
    for s in (-1,1):
        m.tendon("Body","Swept orbital guard",[
            (.788*s,.439,1.41,.016,.047),(.677*s,.832,1.219,.145,.193),
            (.568*s,1.197,1.043,.161,.143),(.485*s,1.521,.847,.114,.092),
            (.37*s,1.762,.681,.036,.027)],"edge",keel=.511)
    _leg(m,"Mid",-.103,-.52,True)
    _leg(m,"Hind",-.53,-.51,True)
    # The upper arm and fist are distinct meshes but share one leg organ.
    arm=[(-.237,-.242,.062,.243,.242),(.064,.046,.023,.34,.312),
         (.356,.307,-.137,.278,.226),(.54,.536,-.094,.226,.183),(.737,.677,.094,.297,.286)]
    m.tendon("Fore","Load bearing arm",arm,"sinew",rib=.102,density=(15,3))
    m.scutes("Fore","Shoulder blade",arm,4,.382,"shell")
    for group in m.parts["Fore"]:
        for piece in group:
            for v in piece.data.vertices:
                v.co=(v.co.x/2.4,v.co.y/1.83,v.co.z/1.71)
    m.tendon("Hammer","Weight of distal mallet",[
        (-.108,-.103,-.073,.226,.194),(.043,.112,.037,.277,.303),
        (.128,.467,-.109,.269,.291),(.172,.793,-.281,.349,.348),
        (.171,1.106,-.531,.426,.414),(.128,1.268,-.641,.357,.272)],
        "old_shell",up=(1,0,0),rib=.087,density=(16,3))
    for k in range(5):
        y=.056+.222*k
        x=.07+.03*k
        z=.098-.124*k
        w=.282+.044*k
        m.shield("Hammer","Impact collar",[
            (y-.273,x-.028,z+.067,w*.437,w*.521,w*.512),
            (y-.102,x,z+.061,w*.923,w*.834,w*.927),
            (y+.039,x,z-.065,w,w*.964,w*.889),
            (y+.169,x,z-.201,w*.815,w*.521,w*.719)],
            "edge" if k in (0,4) else "shell",keel=.283)
    for k in (-1,0,1):
        x=.151+k*.207
        m.tendon("Hammer","Blunt impact tooth",[(x,.834,-.507,.112,.148),
            (x,1.059,-.638,.144,.186),(x,1.28,-.746,.109,.154),
            (x,1.392,-.904,.065,.052)],"horn",density=(10,2))
