"""M-75. Field support weapon with a belt cassette, a twin return line and a folded truss bipod."""
from math import sin, cos, pi

import bpy
from mathutils import Vector

from desert import apply as desert_finish
from forge import group, mesh, panel, box, cyl, lathe, rod, logo, label

# The base and independent ranks use the same dry finish in Blender and both GLBs.
IRON = 'M75 umber frame'
ARMOR = 'M75 sand shell'
DARK = 'M75 gunmetal'
PALE = 'M75 sand trim'
LINK = 'M75 feed link'
PIN = 'M75 phosphate'
STEEL = 'M75 nickel'
COPPER = 'M75 return'
BRASS = 'M75 jacket'
GLASS = 'M75 sapphire'
YELLOW = 'M75 caution'
SHEATH = 'M75 braid'
DATA = 'M75 data'
RUBBER = 'Soot'
BLACK = 'Gaps'
LAMP = 'Cold'
SIDES = (-1, 1)
AXIS = .356
EYE = 1.252


def finish(key, rgb, metal, rough):
    if key in bpy.data.materials:
        return
    material = bpy.data.materials.new(key)
    material.use_nodes = True
    material.diffuse_color = (*rgb, 1.)
    node = material.node_tree.nodes.get('Principled BSDF')
    node.inputs['Base Color'].default_value = material.diffuse_color
    node.inputs['Metallic'].default_value = metal
    node.inputs['Roughness'].default_value = rough


def palette():
    # Resolve all shell and edge coats without inheriting the studio's linked blue lacquer.
    parts = {ARMOR: 'Shield', IRON: 'Smoked metal', DARK: 'Anodized', PALE: 'Storm'}
    for suffix in ('', ' Edge'):
        coats = {alias+suffix: [0]*6 for alias in parts.values()}
        desert_finish(coats)
        for key, alias in parts.items():
            r, g, b, metal, rough, _ = coats[alias+suffix]
            finish(key+suffix, (r, g, b), metal, rough)
    # Keep bare alloys, belt links and fibre lines distinct from the desert ceramics.
    for name, rgb, metal, rough, wear in [
        (LINK, (.065, .071, .082), .76, .406, .126),
        (PIN, (.018, .022, .027), .65, .48, .06),
        (STEEL, (.163, .174, .185), .82, .347, .134),
        (COPPER, (.34, .104, .053), .72, .40, .106),
        (BRASS, (.52, .266, .08), .78, .36, .12),
        (GLASS, (.024, .106, .188), .56, .19, 0.),
        (YELLOW, (.815, .43, .031), .26, .48, 0.),
        (SHEATH, (.016, .019, .025), .18, .57, 0.),
        (DATA, (.027, .182, .206), .38, .45, 0.),
    ]:
        finish(name, rgb, metal, rough)
        if wear:
            finish(name+' Edge', (x+wear for x in rgb), metal+.06, rough-.06)


def hose(name, points, radius, mat=SHEATH, n=10):
    """Continuous hose through the listed clamps. Parallel-transport the section round bends."""
    p = [Vector(q) for q in points]
    path = []
    for i, a in enumerate(p[:-1]):
        b = p[i+1]
        m = (b-p[max(i-1, 0)])*.5
        v = (p[min(i+2, len(p)-1)]-a)*.5
        for t in (0., .25, .5, .75):
            path.append(a + (b-a)*(3-2*t)*t*t + (m*(1-t)-v*t)*t*(1-t))
    path.append(p[-1])
    vertices, faces = [], [list(range(n))]
    y = (path[1]-path[0]).orthogonal()
    for i, pt in enumerate(path):
        axis = (path[min(len(path)-1, i+1)]-path[max(0, i-1)]).normalized()
        x = axis.cross(y).normalized()
        y = x.cross(axis)
        for j in range(n):
            angle = 2*pi*j/n
            vertices.append(pt + radius*(cos(angle)*x+sin(angle)*y))
            if i:
                a, b = i*n+j, i*n+(j+1)%n
                faces.append((a, b, b-n, a-n))
    faces.append(list(range(len(vertices)-n, len(vertices))))
    mesh(name, vertices, faces, mat)


def lock(x, y, z, r=.049):
    """Captive socket head with a dark Allen recess."""
    s = 1 if y > 0 else -1
    cyl('Socket ring', (x,y,z), r, r*.31, DARK, 'Y', 0., 12)
    cyl('Keeper', (x,y+.161*r*s,z), .775*r, .282*r, STEEL, 'Y', 0., 12)
    cyl('Hex key', (x,y+.306*r*s,z), .403*r, .02*r, BLACK, 'Y', 0., 6)


def flag(x, y, z, size=.17):
    a = size*.5
    panel('Warning triangle', [(x-a,z-.77*a),(x+a,z-.77*a),(x,z+a)], y,.005,YELLOW,0.)
    panel('Hazard', [(x-.63*a,z-.556*a),(x+.63*a,z-.556*a),(x,z+.55*a)],y,.006,DARK,0.)


def cassette():
    """The articulated belt leaves with the cassette on reload. Its last link docks left of the sight."""
    group('Magazine')
    box('Throat', (-.12,0,-.196), (1.54,.729,.31), DARK,.032)
    panel('Ammunition box', [(-1.122,-.322),(.838,-.322),(.838,-1.511),(.674,-1.718),
          (-.977,-1.718),(-1.122,-1.588)], 0,1.396,ARMOR,.058)
    box('Cover seam',(-.132,0,-.583),(1.937,1.433,.072),SHEATH,.015)
    panel('Lid', [(-1.178,-.374),(-1.051,-.244),(.783,-.244),(.9,-.368),(.9,-.563),
                  (-1.178,-.563)],0,1.502,PALE,.029)
    panel('Reinforced bottom',[(-1.073,-1.556),(.786,-1.556),(.786,-1.723),(.678,-1.824),
          (-.966,-1.824),(-1.073,-1.738)],0,1.331,DARK,.027)
    box('Lower seam',(-.139,0,-1.478),(2.03,1.474,.084),IRON,.015)
    for x in (-.867,-.436,-.005,.426):
        box('Stacking rib',(x,0,-1.825),(.185,1.182,.058),RUBBER,.014)
    for s in SIDES:
        profile = [(-1.028,-.649),(.76,-.649),(.76,-1.255),(.613,-1.384),
                   (-.917,-1.384),(-1.028,-1.268)]
        panel('Inset well',profile,s*.697,.061,DARK,.019)
        panel('Inspection panel',[(-.786,-.71),(.512,-.71),(.512,-1.156),
              (.377,-1.298),(-.703,-1.298),(-.786,-1.216)],s*.731,.039,ARMOR,.011)
        for x in (-.888,.608):
            box('Lid clasp',(x,.762*s,-.584),(.237,.137,.456),DARK,.023)
            for dx in (-.092,.092):
                box('Clasp tooth',(x+dx,.844*s,-.638),(.047,.06,.193),STEEL,.006)
            cyl('Clasp pin',(x,.834*s,-.515),.048,.218,IRON,b=.005,n=14)
            lock(x,.835*s,-.714,.054)
            lock(x,.735*s,-1.216,.056)
        label('M-75',-.257,.7503*s,-1.008,.215,PIN)
        flag(.284,.753*s,-.986,.183)
        for j in range(4):
            box('Case wear stop',(-.901+j*.496,s*.736,-1.49),(.154,.055,.176),DARK,.015)
    box('Feed boot',(-.056,-.76,-.346),(.909,.372,.374),ARMOR,.038)
    box('Grommet',(-.056,-.766,-.15),(.822,.33,.079),DARK,.017)
    # A shallow outward arc leads into a curved feed chute.
    stations = [(-.788,-.126),(-.839,.025),(-.861,.183),(-.869,.342),(-.865,.501),
                (-.843,.658),(-.785,.807),(-.671,.918),(-.523,.973)]
    hose('Flexible belt web',[(-.062,y,z) for y,z in stations], .077, PIN, 8)
    for i, (y,z) in enumerate(stations):
        center = (-.056, y, z)
        lathe('Case', [(-.232,.046),(-.196,.046),(-.148,.06),(.212,.064),
              (.219,.054),(.251,.054),(.251,.065),(.272,.065)],BRASS,'X',center,0.,14)
        lathe('Round', [(-.362,.008),(-.336,.022),(-.257,.042),(-.229,.042)],
              COPPER,'X',center,0.,12)
        cyl('Primer',(.219,y,z),.033,.009,PIN,b=0.,n=10)
        for dx in (-.123,.042):
            cyl('Feed link',(-.056+dx,y,z),.082,.121,LINK,b=.005,n=12)
        if i < len(stations)-1:
            yy, zz = stations[i+1]
            cyl('Chain axle',(.086,(y+yy)/2,(z+zz)/2),.048,.219,PIN,b=.004,n=10)
    group('Body')


def grip():
    panel('Pistol grip',[(1.621,.121),(2.568,.121),(2.512,-.328),(2.351,-.455),
          (2.695,-1.376),(2.628,-1.428),(2.065,-1.602),(2.036,-1.462),(1.682,-.54)],
          0,.417,DARK,.042)
    panel('Guard',[(.889,.066),(.996,.066),(.997,-.345),(1.301,-.469),(1.766,-.361),
          (1.816,-.456),(1.302,-.571),(.897,-.414)],0,.194,IRON,.015)
    panel('Trigger',[(1.219,.041),(1.441,.012),(1.397,-.19),(1.461,-.349),
          (1.368,-.313),(1.291,-.185)],0,.097,STEEL,.009)
    panel('Base',[(1.996,-1.474),(2.634,-1.279),(2.724,-1.414),(2.062,-1.652)],
          0,.466,IRON,.023)
    for s in SIDES:
        panel('Grip scales',[(1.762,-.441),(2.212,-.343),(2.59,-1.234),(2.114,-1.393)],
              s*.212,.057,RUBBER,.018)
        lock(1.964,s*.216,-.193,.064)
        for k in range(8):
            a,h=1.838+.041*k,-.541-.101*k
            panel('Grip ridges',[(a,h),(a+.319,h+.101),(a+.336,h+.065),(a+.014,h-.041)],
                  s*.242,.016,DARK,.004)


def receiver():
    panel('Breech', [(-1.625,.706),(-1.416,.895),(3.298,.895),(3.54,.688),
          (3.54,-.055),(3.337,-.233),(2.527,-.233),(2.276,-.089),
          (1.128,-.089),(.841,-.197),(-1.072,-.197),(-1.625,-.047)],0,.844,ARMOR,.045)
    box('Backbone', (1.056,0,.873),(4.857,.623,.191),DARK,.023)
    box('Feed port', (-.066,0,.945),(.93,.551,.207),IRON,.018)
    box('Guide lip',(-.066,-.378,1.049),(.834,.213,.066),ARMOR,.011)
    box('Insertion lip',(-.066,-.361,.967),(.873,.202,.197),BLACK,.019)
    for x in (-.523,.427):
        box('Guide tooth',(x,-.151,.935),(.103,.694,.262),ARMOR,.024)
        lock(x,-.504,.956)
    for s in SIDES:
        panel('Front collar', [(-1.571,-.048),(-1.571,.716),(-1.421,.839),(-.699,.839),
              (-.586,.694),(-.586,.118),(-.733,-.048)],s*.429,.132,PALE,.019)
        box('Vent well',(-1.077,s*.501,.321),(.81,.021,.394),DARK,.021)
        for j in range(5):
            box('Fluted grip',(-1.367+j*.144,s*.521,.303),(.048,.042,.308),ARMOR,.007)
        flag(-.822,s*.495,.68,.165)
        lock(-1.419,s*.496,.707,.06)
        panel('Travel slot',[(.586,.28),(.733,.507),(2.906,.507),(3.074,.34),
              (2.931,.151),(.738,.151)],s*.431,.054,BLACK,.011)
        box('Guide rail',(1.807,s*.447,.571),(2.567,.107,.099),IRON,.016)
        for x in (.619,3.051):
            box('Hanger',(x,.482*s,.338),(.192,.184,.423),ARMOR,.024)
            lock(x,.581*s,.366,.076)
        for x in (.694,2.77,3.131):
            lock(x,s*.426,.031,.067)
        box('Rear rail',(2.063,s*.309,.931),(2.345,.144,.171),IRON,.023)
        for x in (1.12,2.952):
            box('Bridge',(x,s*.262,1.034),(.449,.218,.16),ARMOR,.02)
            box('Vane',(x,s*.265,1.121),(.33,.145,.013),DARK,.003)
            lock(x,s*.375,1.041,.039)
    group('Bolt')
    for s in SIDES:
        cyl('Bolt', (1.711,.454*s,.332),.117,2.164,STEEL,b=.006,n=20)
        cyl('Slide', (1.325,.461*s,.332),.132,1.098,DARK,b=.009,n=20)
        for i in range(4):
            cyl('Bellows', (1.497+.092*i,.461*s,.332),.142,.059,IRON,b=.005,n=14)
    cyl('Charging stud',(1.119,-.601,.327),.094,.263,IRON,'Y',n=16)
    panel('Charging handle',[(1.044,.407),(1.158,.407),(1.443,.283),
          (1.476,.162),(1.382,.151),(1.044,.262)],-.724,.162,DARK,.021)
    lock(1.126,-.809,.33,.054)
    group('Body')


def powerpack():
    panel('Butt shell',[(3.15,.82),(3.344,.998),(4.731,.998),(4.942,.799),(5.62,.695),
          (5.97,.342),(5.97,-.674),(5.652,-.871),(5.14,-.655),(4.485,-.643),
          (4.209,-.513),(3.294,-.513),(3.15,-.281)],0,.741,ARMOR,.051)
    panel('Impact pad',[(5.727,.639),(5.941,.503),(6.094,.096),(6.094,-.753),
          (6.012,-.922),(5.718,-.922)],0,.765,RUBBER,.049)
    for i in range(8):
        box('Heel rib',(6.094,0,-.741+i*.114),(.074,.583,.06),DARK,.008)
    box('Buffer ferrule',(3.412,0,.264),(.153,.917,1.393),DARK,.032)
    cyl('Recirculation pump',(5.287,0,.058),.539,1.347,IRON,'Z',.013,36)
    for z, rad, height, mat in [
        (-.573,.569,.193,DARK),(-.464,.563,.082,STEEL),(-.352,.575,.164,ARMOR),
        (-.149,.517,.181,DARK),(-.023,.631,.157,DARK),(.108,.605,.08,IRON),
        (.234,.587,.041,BRASS),(.358,.557,.144,ARMOR),(.535,.587,.118,DARK),
        (.737,.532,.082,STEEL),(.791,.437,.071,IRON),(.838,.292,.044,DARK)]:
        cyl('Rotor',(5.287,0,z),rad,height,mat,'Z',.009,32)
    for i in range(26):
        t = 2*pi*i/26
        cyl('Pump stator',(5.287+.552*cos(t),.552*sin(t),-.177),.017,.171,BRASS,'Z',0.,8)
    for s in SIDES:
        panel('Compressor plate',[(3.461,-.326),(3.461,.843),(3.871,.843),(4.457,.327),
              (4.457,-.491),(3.681,-.491)],s*.383,.197,ARMOR,.034)
        box('Mount',(3.895,s*.502,.063),(.838,.234,.633),DARK,.039)
        box('Return grille',(3.884,s*.631,.145),(.691,.073,.293),BLACK,.017)
        for i in range(7):
            box('Fin',(3.638+i*.082,s*.677,.147),(.037,.045,.243),BRASS,.004)
        logo(4.427,s*.38,.709,.176)
        for x,z in [(3.654,-.173),(4.129,-.173),(5.292,.565)]:
            cyl('Line coupling',(x,s*.62,z),.114,.206,IRON,'Y',.007,16)
            cyl('Gasket',(x,s*.722,z),.086,.058,COPPER,'Y',.004,14)
            lock(x,s*.754,z,.072)
        hose('Short return',[(4.129,s*.733,-.177),(4.342,s*.785,-.256),
             (4.732,s*.732,-.345),(5.119,s*.686,-.386),(5.423,s*.492,-.404)],.064)
        hose('Upper return',[(3.655,s*.723,-.154),(3.477,s*.763,.261),
             (3.855,s*.771,.443),(4.698,s*.664,.621),(5.297,s*.726,.548)],.059)
        hose('Copper coil',[(3.549,s*.403,.875),(3.757,s*.407,.759),
             (3.981,s*.424,.586),(4.104,s*.412,.76),(4.267,s*.421,.861),
             (4.422,s*.428,.621),(4.568,s*.413,.567),(4.788,s*.41,.764)],.036,COPPER)
        for x,z in [(3.551,-.261),(4.324,-.302),(3.602,.704)]:
            lock(x,s*.487,z,.062)


def forend():
    """Armoured grip and actively cooled jacket, split along the line of fire."""
    panel('Handguard',[(-4.091,.597),(-3.62,.809),(-3.004,.809),(-2.844,.919),
          (-1.661,.919),(-1.377,.729),(-1.377,-.156),(-2.836,-.156),
          (-3.063,-.066),(-3.997,-.066)],0,.695,IRON,.036)
    box('Return line mount',(-2.722,0,-.116),(2.08,.69,.166),ARMOR,.023)
    for i in range(10):
        box('Thermal break',(-3.594+.19*i,0,-.188),(.134,.579,.112),SHEATH,.015)
    for s in SIDES:
        panel('Manifold shell',[(-4.081,.451),(-3.612,.785),(-2.793,.785),
              (-2.544,.869),(-1.543,.869),(-1.543,.251),(-3.68,.251)],
              s*.331,.123,ARMOR,.024)
        box('Forward spine',(-2.573,s*.356,.68),(1.834,.114,.162),IRON,.014)
        for i in range(7):
            x = -3.437 + i*.256
            panel('Cooling vents',[(x,.698),(x+.129,.698),(x+.181,.54),(x+.057,.54)],
                  s*.412,.014,BLACK,.004)
        for x in (-3.863,-2.681,-1.749):
            box('Band clamp',(x,s*.372,.214),(.169,.175,.391),IRON,.018)
            lock(x,s*.463,.096,.051)
        cyl('Intake pipe',(-2.648,s*.44,.313),.083,2.411,DARK,n=16)
        for x in (-3.887,-2.704,-1.655):
            cyl('Line clamp',(x,s*.443,.313),.099,.148,STEEL,b=.005,n=12)
        hose('Thick hose',[(-3.874,s*.441,.314),(-4.282,s*.444,.295),
             (-4.65,s*.417,.158),(-4.807,s*.337,.134),(-5.628,s*.269,.117),
             (-6.508,s*.295,.149),(-6.601,s*.215,.216)],.052)
        hose('Trigger lead',[(-1.702,s*.447,.308),(-1.511,s*.531,.277),
             (-1.113,s*.532,.108),(-.548,s*.428,.034),(.418,s*.459,.042),
             (.571,s*.498,.137)],.038)
        hose('Actuator lead',[(-1.734,s*.471,.254),(-1.503,s*.527,.202),
             (-1.123,s*.549,.031),(-.661,s*.429,-.006)],.021,COPPER,8)
        flag(-3.727,s*.393,.559,.147)
    # The hinged handle folds along the right cheek. Left glove and feed remain clear.
    cyl('Handle pivot',(-2.891,.359,.588),.151,.321,IRON,'Y',n=20)
    group('Handle')
    panel('Carry lever',[(-2.976,.654),(-2.858,.691),(-2.705,.315),
          (-2.014,.315),(-2.014,.154),(-2.796,.154)],.528,.116,DARK,.018)
    cyl('Folding grip',(-2.26,.594,.213),.091,.831,SHEATH,b=.016,n=18)
    for i in range(7):
        cyl('Grip ring',(-2.562+.106*i,.594,.213),.097,.064,ARMOR,b=.004,n=12)
    lock(-2.891,.591,.592,.089)
    group('Body')


def muzzle():
    lathe('Jacket liner',[(-7.65,.095),(-7.65,.185),(-7.597,.205),(-7.331,.205),
          (-7.288,.191),(-7.288,.094)],IRON,center=(0,0,AXIS),closed=True,n=32)
    cyl('Deep bore',(-7.332,0,AXIS),.101,.054,BLACK,n=28)
    cyl('Inner jacket',(-5.633,0,AXIS),.214,3.682,DARK,n=28)
    for x,r,l,m in [(-7.339,.231,.102,STEEL),(-7.086,.263,.421,ARMOR),
                    (-6.767,.303,.244,DARK),(-6.582,.327,.137,IRON),
                    (-6.454,.274,.087,STEEL),(-4.316,.28,.138,IRON),
                    (-4.151,.324,.212,DARK),(-3.93,.36,.226,IRON)]:
        cyl('Compression sleeve',(x,0,AXIS),r,l,m,n=24)
    panel('Floating spine',[(-7.39,.566),(-7.204,.786),(-6.672,.809),
          (-4.287,.809),(-3.681,.692),(-3.77,.56),(-6.704,.56),(-6.929,.481)],
          0,.486,ARMOR,.024)
    for i in range(6):
        x=-6.842+i*.458
        panel('Locking saddle',[(x,.79),(x+.062,.855),(x+.345,.855),(x+.381,.784),
              (x+.381,.704),(x,.704)],0,.544,PALE,.014)
    for s in SIDES:
        panel('Forked muzzle', [(-7.435,.195),(-7.435,.501),(-7.279,.644),
              (-6.751,.644),(-6.625,.512),(-6.625,.194),(-6.762,.081),
              (-7.296,.081)],s*.22,.143,ARMOR,.02)
        for i in range(3):
            x = -7.379+i*.175
            panel('Brake slot',[(x,.246),(x+.095,.246),(x+.157,.499),(x+.059,.499)],
                  s*.294,.017,BLACK,.005)
        panel('Fore sight ears',[(-7.313,.613),(-7.286,.712),(-7.397,1.015),
              (-7.341,1.015),(-7.017,.796),(-6.476,.781),(-6.494,.682)],
              s*.177,.091,IRON,.009)
        lock(-6.701,s*.298,.449,.057)
        # Exposed lower gas regulator.
        panel('Regulator yoke',[(-7.328,.141),(-6.955,.118),(-6.826,-.228),
              (-6.921,-.425),(-7.258,-.425),(-7.368,-.273)],s*.157,.153,DARK,.021)
        flag(-7.137,s*.235,-.017,.134)
    for y,r,t,m in [(0,.325,.425,ARMOR),(0,.269,.538,DARK),(0,.144,.577,IRON)]:
        cyl('Return regulator',(-7.09,y,-.378),r,t,m,'Y',.011,32)
    for s in SIDES:
        lock(-7.091,s*.298,-.381,.103)
        for i in range(5):
            a = (i+.5)*2*pi/5
            lock(-7.091+.225*cos(a),s*.27,-.381+.225*sin(a),.024)
        hose('Bleed',[(-6.373,s*.208,.216),(-6.536,s*.236,-.132),
             (-6.842,s*.254,-.219),(-6.935,s*.214,-.277)],.034)


def bipod():
    """Stowed against the underside of the jacket, with two independently authored legs."""
    for s in SIDES:
        cyl('Leg pivot',(-3.627,s*.382,.267),.126,.31,IRON,'Y',.011,16)
        group('LegL' if s < 0 else 'LegR')
        lock(-3.627,s*.55,.267,.082)
        a = (-3.661,s*.503,.269)
        b = (-4.582,s*.386,-.32)
        c = (-5.987,s*.368,-.32)
        d = (-6.144,s*.357,.63)
        rod('Knuckle',a,b,.055,ARMOR,n=12)
        rod('Spar',b,c,.054,IRON,n=12)
        rod('Foot',c,d,.061,ARMOR,n=12)
        rod('Heel',(-5.816,s*.359,.696),(-6.329,s*.359,.696),.079,DARK,n=16)
        rod('Brace',(-4.571,s*.386,-.32),(-5.106,s*.378,.105),.032,STEEL,n=10)
        rod('Brace',(-5.106,s*.378,.105),(-5.568,s*.368,-.32),.032,STEEL,n=10)
        rod('Brace',(-5.568,s*.368,-.32),(-6.052,s*.364,.104),.032,STEEL,n=10)
        rod('Cross member',(-5.106,s*.378,.105),(-6.052,s*.364,.104),.029,DARK,n=10)
        for x,y,z in (b,c,d):
            cyl('Hinge',(x,y,z),.084,.144,IRON,'Y',.008,12)
            lock(x,y+.076*s,z,.046)
        group('Body')
        hose('Braided sensor lead',[(-3.721,s*.422,.219),(-4.037,s*.387,-.063),
             (-4.652,s*.323,-.212),(-5.322,s*.301,-.224),(-6.077,s*.307,-.021),
             (-6.3,s*.265,.216)],.022,DATA,8)


def reflex():
    """Square optical hood. The centre of the unobstructed window coincides with the ADS ray."""
    x = -1.285
    box('Mount',(x,0,.904),(1.066,.822,.155),IRON,.023)
    box('Rubber gasket',(x,0,.985),(.962,.739,.064),DARK,.012)
    box('Floor',(x,0,1.053),(.782,.77,.128),ARMOR,.021)
    box('Roof',(x,0,1.481),(.824,.732,.118),PALE,.02)
    box('Roof inset',(x,0,1.538),(.653,.564,.033),DARK,.009)
    box('Bead',(-.861,0,1.113),(.074,.042,.032),LAMP,.005)
    for s in SIDES:
        panel('Hood',[(x-.401,1.012),(x-.401,1.419),(x-.305,1.52),(x+.274,1.52),
              (x+.392,1.443),(x+.392,1.012)],s*.309,.133,ARMOR,.017)
        box('Adjustment', (x,s*.399,1.257),(.446,.152,.324),DARK,.023)
        cyl('Trimmer',(x,s*.477,1.253),.157,.101,IRON,'Y',n=20)
        lock(x,s*.532,1.257,.082)
        box('Index',(-.885,s*.287,EYE),(.032,.077,.023),LAMP,.004)
        cyl('Objective',(-1.712,s*.291,1.263),.121,.167,DARK,n=20)
        cyl('Crystal',(-1.802,s*.291,1.263),.085,.024,GLASS,n=20)
        hose('Fibre',[(x+.085,s*.44,1.323),(x+.373,s*.486,1.18),
             (-.768,s*.534,.907),(-.976,s*.507,.715)],.035)


def service_details():
    """The pair of vents straddle the sight channel, including with the recoil kit fitted."""
    for s in SIDES:
        for x in (1.12,2.952):
            panel('Dust extractor',[(x-.251,1.04),(x-.33,1.237),(x-.29,1.346),
                  (x+.259,1.346),(x+.313,1.281),(x+.215,1.04)],s*.303,.239,ARMOR,.022)
            panel('Extractor ribs',[(x-.243,1.214),(x-.213,1.299),(x+.233,1.299),
                  (x+.201,1.214)],s*.426,.016,DARK,.004)
            for i in range(3):
                box('Slotted outlet',(x-.145+i*.123,s*.437,1.252),
                    (.057,.011,.068),BLACK,.003)
            box('Outlet trim',(x,s*.304,1.346),(.427,.151,.021),PALE,.007)
            box('Pulse indicator',(x+.286,s*.304,1.234),(.034,.12,.038),
                DATA if x>2 else YELLOW,.004)
            lock(x+.147,s*.424,1.122,.034)
        box('Service sleeve',(.398,s*.524,.706),(.216,.222,.362),ARMOR,.023)
        lock(.401,s*.637,.738,.064)
        flag(.784,s*.423,.74,.123)
        label('M 75',2.24,s*.4218,.732,.088,PIN)
        box('Top seam',(2.027,s*.197,.975),(1.142,.038,.036),STEEL,.007)
        for i in range(4):
            x = 1.616+i*.241
            panel('Spine relief',[(x,.948),(x+.05,.991),(x+.163,.991),
                  (x+.193,.948)],s*.101,.191,ARMOR,.006)
        group('Magazine')
        for x in (-1.077,.794):
            box('Anti-slip batten',(x,s*.283,-1.025),(.154,.561,.664),DARK,.023)
            for j in range(4):
                box('Face rib',(x,.362*s,-.791-.145*j),(.201,.397,.065),IRON,.01)
        group('Body')
        box('Pressure relief',(4.01,s*.212,1.017),(1.139,.239,.088),IRON,.015)
        for i in range(5):
            box('Radiator', (3.611+i*.196,s*.214,1.065),(.101,.218,.033),IRON,.006)
        box('Meter bed',(3.439,s*.339,.959),(.125,.127,.201),BLACK,.012)
        for i in range(3):
            box('Bridge counter',(3.391+i*.047,s*.408,.95),(.024,.012,.072),
                LAMP if i==0 else DATA,.002)
        panel('Breech keeper',[(-.514,-.16),(.529,-.16),(.482,0),(-.406,.004)],
              s*.422,.119,IRON,.013)
        for x in (-.356,.326):
            lock(x,s*.485,-.083,.042)
        hose('Throttle lead',[(3.232,s*.455,.345),(3.323,s*.563,.213),
             (3.321,s*.674,-.281),(2.889,s*.526,-.219),(2.731,s*.416,-.074)],.036)
        box('Throttle connector', (2.766,s*.411,-.112),(.183,.096,.192),DARK,.018)
        lock(2.767,s*.459,-.119,.053)
        box('Manifold bridge',(-3.263,s*.171,.807),(.721,.288,.092),IRON,.019)
        for i in range(3):
            box('Gate vents',(-3.49+.228*i,s*.171,.855),(.122,.211,.024),DARK,.005)
        for i in range(4):
            box('Hood louvre',(-1.504+.15*i,s*.173,1.557),(.068,.189,.023),IRON,.004)
    for i in range(3):
        box('Drum cap grip',(5.144+.144*i,0,.864),(.068,.297,.039),IRON,.005)
    box('Top plate',(.069,0,1.051),(.543,.402,.024),DARK,.006)
    for i in range(3):
        box('Feed arrow',(-.097+i*.119,0,1.067),(.042,.291,.009),
            YELLOW if i==0 else STEEL,.002)


def build():
    palette()
    receiver()
    grip()
    powerpack()
    cassette()
    forend()
    muzzle()
    bipod()
    reflex()
    service_details()
