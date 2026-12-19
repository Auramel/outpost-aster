"""Blender 5.3.1: blender -b -Y -t 4 --python-exit-code 1 -P art_source/arsenal/tuning.py -- OUTPUT_DIRECTORY
Shared atlas, original palette and scale. The optional second argument saves a working .blend.
"""
from pathlib import Path
import sys
import math
import bpy

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT / 'src'))
from forge import start, group, box, lathe, panel, bolt, cyl
from frag import sector
from desert import apply
from packing import export

DARK = 'Black oxide'
STEEL = 'Manganese'
BRASS = 'Bronzed ceramic'
PLATE = 'Tinted ceramic'
BODY = 'Storm'
IRON = 'Anodized'
LIGHT = 'Cold'
RUBBER = 'Soot'
GAP = 'Gaps'
SIDES = (-1, 1)


def layer(item, branch, rank):
    group(f'{item}_{branch}_R{rank}')


def seat(name, x, y, z, width, depth, height, mat, edge=.013):
    """Octagonal seat with a clipped undercut and a longer upper shoulder."""
    profile = [(-.5, -.18), (-.34, -.5), (.39, -.5), (.5, -.27),
               (.5, .15), (.31, .5), (-.41, .5), (-.5, .32)]
    return panel(name, [(x+u*width, z+v*height) for u, v in profile], y, depth, mat, edge)


def band(name, x, z, inner, outer, length, mat, n=28):
    a, b = x-length/2, x+length/2
    return lathe(name, [(a, inner), (a, outer*.966), (a+length*.18, outer),
                 (b-length*.19, outer), (b, outer*.968), (b, inner)], mat,
                 center=(0, 0, z), closed=True, n=n, b=min(.005, length*.05))


def jacket(item, x, z, length, radius, step):
    """Perforated split barrel jacket, never extending past the lip or filling the bore."""
    for i in range(5):
        layer(item, 'Damage', i+1)
        cx = x - length * (i+.5)
        r = radius+step
        bore = .213 if item == 'shotgun' else radius-.013
        band('Compression ring', cx, z, bore, r, length*.93, IRON)
        if i % 2 == 0:
            band('Heat sink', cx, z, r*.982, r+(.019 if item=='shotgun' else .04), length*.62, STEEL)
        else:
            band('Copper conductor', cx, z, r*.973, r+.016, length*.57, BRASS)
        for s in SIDES:
            seat('Slotted cheek', cx, s*(r+.032), z, length*.83, .081, r*1.36, BODY, .008)
            seat('Side vent', cx, s*(r+.073), z, length*.46, .012, r*.87, GAP, .003)
            box('Liner', (cx, s*(r+.079), z-.007), (length*.16, .008, r*.56), BRASS, .002)


def rangefinder(item, x, y, z):
    """Left rail optical unit. Rear pupil and pilot lights face the player."""
    layer(item, 'Range', 1)
    seat('Sensor rail', x, y+.172, z-.187, 1.33, .319, .254, IRON, .025)
    seat('Range body', x, y, z, 1.184, .407, .413, PLATE, .038)
    seat('Instrument seam', x-.003, y-.199, z, .983, .025, .301, DARK)
    for dx in (-.371, .358):
        bolt(x+dx, y-.215, z, .058)
    layer(item, 'Range', 2)
    for dx, r, w, mat in [(-.626, .188, .208, DARK), (-.721, .198, .061, BRASS),
                           (-.794, .194, .092, IRON), (-.838, .143, .024, 'glass')]:
        cyl('Objective', (x+dx,y,z), r, w, mat, b=.007, n=28)
    seat('Upper rail', x-.295, y, z+.222, .618, .263, .07, STEEL, .01)
    layer(item, 'Range', 3)
    seat('Readout surround', x, y-.226, z, .589, .084, .239, STEEL)
    seat('Readout', x, y-.27, z, .502, .022, .153, GAP, .006)
    for i in range(4):
        box('Range segments', (x-.163+i*.102,y-.282,z), (.068,.012,.07),
            LIGHT if i != 3 else 'Ice', .003)
    layer(item, 'Range', 4)
    for dx, r, w, mat in [(.583,.181,.123,IRON), (.655,.172,.078,BRASS),
                           (.731,.186,.101,DARK), (.783,.146,.048,STEEL),
                           (.808,.132,.029,GAP), (.823,.104,.016,'glass'),
                           (.832,.042,.005,'Ice')]:
        cyl('Sensor head', (x+dx,y,z), r, w, mat, b=min(.006,w*.22), n=28)
    for dx in (-.063,.063):
        box('Rear tick', (x+.807,y+dx,z+.117), (.018,.053,.025), LIGHT, .003)
    layer(item, 'Range', 5)
    seat('Top fairing', x+.152, y, z+.23, .911,.482,.11, BODY)
    for i in range(4):
        box('Grip lug', (x-.128+i*.147,y,z+.289), (.077,.336,.032), IRON, .005)
    for dx in (-.446,.43):
        seat('Sensor buckle', x+dx,y-.163,z+.17,.128,.187,.212, PLATE)
        bolt(x+dx,y-.257,z+.169,.038)


def sight(item, x, z, hole):
    """Rear sight guards on the open sights and an annular eyecup on S-12."""
    wide = item == 'sniper'
    r = hole + (.102 if wide else .095)
    layer(item, 'Accuracy', 1)
    band('Eyecup', x, z, hole, r, .256, IRON, 44)
    for s in SIDES:
        bottom = .986 if not wide else z-r*.738
        panel('Rear shoe', [(x-.254,bottom),(x-.164,z+.071),(x+.063,z+.147),
              (x+.117,z+.053),(x+.167,bottom)],s*(r-.04),.123,PLATE,.017)
        bolt(x, s*(r+.028), z-.036, .053)
    layer(item, 'Accuracy', 2)
    band('Luminous retainer', x+.124,z,hole+.004,r+.009,.069, BRASS,44)
    for s in SIDES:
        box('Index', (x+.163,s*(r-.033),z), (.019,.058,.022),LIGHT,.004)
        box('Dial shoulder', (x-.038,s*r,z+.093), (.189,.182,.123), STEEL,.016)
    layer(item, 'Accuracy', 3)
    for s in SIDES:
        for dy, mat, rad in [(.083,DARK,.103),(.126,STEEL,.096),(.164,IRON,.081)]:
            cyl('Fine adjuster',(x-.049,s*(r+dy),z+.087),rad,.049,mat,'Y',.004,22)
        bolt(x-.049,s*(r+.19),z+.087,.059)
    layer(item, 'Accuracy', 4)
    band('Focus stop',x-.086,z,r-.009,r+.049,.184,BODY,44)
    for i in range(11):
        a = (i-5)*.198
        cyl('Knurled hood',(x-.074, (r+.047)*math.sin(a),z+(r+.047)*math.cos(a)),
            .017,.147,STEEL,b=.003,n=8)
    layer(item, 'Accuracy', 5)
    band('Rubber buff', x+.178,z,hole+.018,r+.032,.068,RUBBER,44)
    for s in SIDES:
        seat('Dial flank',x-.043,s*(r+.027),z-.137,.293,.074,.134,IRON)
        cyl('Fibre', (x+.212,s*(r-.013),z+.021),.021,.014,LIGHT,b=.002,n=14)
    box('Top glint',(x+.21,0,z+r-.023),(.014,.081,.017),BRASS,.002)


def damper(item, x, y, z):
    """Two telescoping buffers mounted to the rear carrier above the bolt track."""
    for s in SIDES:
        p = s*y
        layer(item, 'Recoil', 1)
        seat('Damper seat',x,s*(y-.132),z,1.609,.196,.232,DARK)
        for dx in (-.582,.582):
            seat('Isolator',x+dx,p,z,.334,.291,.329,BODY,.023)
            bolt(x+dx,s*(y+.147),z,.067)
        cyl('Piston shaft',(x,p,z),.075,1.157,STEEL,b=.008,n=24)
        layer(item, 'Recoil', 2)
        cyl('Spring housing',(x+.212,p,z),.121,.427,IRON,n=24)
        for dx in (.009,.392):
            cyl('End stop',(x+dx,p,z),.138,.061,BRASS,n=24)
        layer(item, 'Recoil', 3)
        for i in range(5):
            cyl('Bellow',(x-.374+i*.078,p,z),.107,.046,RUBBER,n=20)
        layer(item, 'Recoil', 4)
        seat('Buffer shroud',x,p,z+.137,1.06,.231,.11,PLATE)
        for i in range(3):
            box('Recoil scale',(x-.209+i*.149,p,z+.197),(.083,.166,.018),DARK,.004)
        layer(item, 'Recoil', 5)
        seat('Side regulator',x+.19,s*(y+.113),z,.364,.103,.155,STEEL,.009)
        for i in range(3):
            box('Regulator dots',(x+.081+i*.092,s*(y+.168),z),(.053,.01,.063),LIGHT,.002)


def bank(item, branch, x, y, z, pitch, h, finish):
    """Five clipped, canted ceramic cartridges in a padded longitudinal channel."""
    for s in SIDES:
        layer(item, branch, 1)
        seat('Cartridge seat',x,s*(y-.08),z,pitch*5.56,.232,h*.82,DARK,.018)
        for i in range(5):
            layer(item, branch, i+1)
            cx = x+(2-i)*pitch
            pts = [(-.53,-.42),(-.38,-.51),(.18,-.51),(.54,.32),(.39,.5),(-.22,.5)]
            panel('Keyed cartridge',[(cx+u*pitch,z+v*h) for u,v in pts],
                  s*(y+.066),.166,finish,.013)
            pts = [(-.36,-.339),(.011,-.339),(.27,.274),(-.107,.274)]
            panel('Inspection slot',[(cx+u*pitch,z+v*h) for u,v in pts],
                  s*(y+.148),.015,GAP,.003)
            box('Conductor',(cx+.064*pitch,s*(y+.062),z+h*.479),
                (pitch*.37,.117,.037), BRASS,.005)
            box('Diagnostic',(cx-.118*pitch,s*(y+.156),z-h*.17),
                (pitch*.22,.009,h*.10), LIGHT if i%2==0 else STEEL,.002)


def reserve(item,x,y,z,pitch):
    """Individual spares and retaining clips, independent from the moving magazine."""
    for i in range(5):
        layer(item, 'Reserve', i+1)
        cx=x+(2-i)*pitch
        seat('Shell carrier',cx,-y+.103,z,pitch*.989,.197,.366,IRON,.011)
        r = pitch*.426
        lathe('Case',[(-.245,r*.918),(-.208,r),(.12,r),(.17,r*.72),(.18,r*.72)],
              BRASS,'Z',(cx,-y,z),.005,n=16)
        lathe('Round nose',[(.163,r*.743),(.23,r*.678),(.275,r*.34),(.279,r*.18)],
              STEEL,'Z',(cx,-y,z),.004,n=16)
        cyl('Keeper',(cx,-y,z),r+.014,.16,RUBBER,'Z',.007,18)
        cyl('Rim',(cx,-y,z-.225),r+.009,.033,PLATE,'Z',.003,18)
        box('Retention key',(cx,-y-r-.01,z),(.066,.024,.094),PLATE,.005)


def cassette(item,x,y,z,w):
    for i in range(5):
        layer(item, 'Magazine', i+1)
        h = z-i*.111
        seat('Extension',x,0,h,w,2*y,.132,IRON,.014)
        for s in SIDES:
            seat('Jacket seam',x,s*y,h,w*.93,.081,.103,PLATE if i%2==0 else BODY,.009)
            for dx in (-.38,.38):
                cyl('Staking',(x+dx*w,s*(y+.046),h),.026,.018,DARK,'Y',.003,12)
            box('Round count',(x-.165*w,s*(y+.042),h),(.111,.014,.048),LIGHT,.004)


def grenade(item):
    """Three separate collars curve around the original shell. Keep the spoon and pin free."""
    bands = ([(.152,.346,.081),(.235,.296,.074),(.299,.238,.052)] if item=='frag' else
             [(.19,.328,.085),(.291,.319,.097),(.423,.333,.097)])
    for branch, (z,r,h), mat in zip(('Damage','Penetration','Radius'),bands,(PLATE,STEEL,BRASS)):
        layer(item,branch,1)
        # The F-3 wire travels along the left shoulder. Split that mount to
        # leave the wire an open channel, plus a clear slot for the spoon.
        cutout = item == 'frag' and branch != 'Damage'
        arcs = [(-.236,1.107,3),(2.035,5.002,7)] if cutout else [(2.035,2*math.pi+1.106,10)]
        stations = []
        for lo,hi,count in arcs:
            sector('Shoulder lock',(lo+hi)/2,hi-lo,[(z-h*.38,r-.067),(z-h*.38,r+.009),
                   (z+h*.34,r+.001),(z+h*.34,r-.067)],DARK,.003,count*5)
            pitch = (hi-lo)/count
            stations.extend((lo+(j+.5)*pitch,pitch-.044) for j in range(count))
        # Alternate front and rear sectors in pairs. A completed rank can
        # be recognized whether the piece is held or on the turntable.
        order = [0,5,1,6,9,4,2,7,3,8] if cutout else [8,2,7,3,9,1,6,4,5,0]
        for i,j in enumerate(order):
            layer(item,branch,1+i//2)
            a,span = stations[j]
            sector('Collar',a,span,[(z-h*.5,r-.001),(z-h*.5,r+.033),(z-h*.28,r+.054),
                   (z+h*.33,r+.043),(z+h*.5,r+.026),(z+h*.5,r-.02)],mat,.003,4)
            sector('Inset',a,span*.59,[(z-h*.198,r+.04),(z-h*.198,r+.056),
                   (z+h*.153,r+.05),(z+h*.153,r+.031)],
                   LIGHT if branch=='Radius' else DARK,.0015,3)


def long_arm(item):
    # Stations are authored in the native scene, with -X forward.
    if item == 'sniper':
        jacket(item,-6.59,.45,.406,.171,.122)
        sight(item,2.878,1.76,.333)
        rangefinder(item,-1.182,-.726,1.201)
        damper(item,2.223,.489,.934)
        bank(item,'Rate',.651,.436,.964,.257,.311,PLATE)
        bank(item,'Penetration',-3.501,.421,.655,.336,.426,STEEL)
        reserve(item,-.605,.568,.22,.245)
        cassette(item,.213,.347,-1.158,1.568)
    elif item == 'lmg':
        jacket(item,-4.315,.356,.446,.12,.113)
        sight(item,3.019,1.253,.154)
        rangefinder(item,-.799,-.608,1.175)
        damper(item,2.393,.511,.871)
        bank(item,'Rate',.776,.423,.91,.279,.309,PLATE)
        bank(item,'Penetration',-2.656,.37,.693,.313,.392,STEEL)
        reserve(item,-.673,.57,.292,.217)
        cassette(item,-.146,.623,-2.253,1.994)
    else:
        jacket(item,-4.606,.59,.109,.274,.022)
        sight(item,2.196,1.252,.158)
        rangefinder(item,-.917,-.593,1.139)
        damper(item,2.271,.526,.931)
        bank(item,'Rate',.669,.411,.974,.256,.269,PLATE)
        bank(item,'Penetration',-2.857,.337,.716,.352,.373,STEEL)
        reserve(item,-.038,.496,.002,.21)
        for i in range(5):
            layer(item,'Magazine',i+1)
            x = -4.74-i*.107
            cyl('Extension',(x,0,.034),.188,.126,IRON,b=.009,n=28)
            band('Sleeve',x,.034,.182,.225,.077,BRASS if i%2==0 else STEEL)
            for s in SIDES:
                seat('Witness plate',x,s*.215,.034,.085,.044,.204,PLATE,.005)


def launcher():
    item='launcher'
    rangefinder(item,.77,-.794,1.986)
    bank(item,'Damage',-3.991,.753,1.472,.258,.411,PLATE)
    bank(item,'Penetration',-1.011,.814,1.452,.27,.353,STEEL)
    bank(item,'Rate',-2.461,.312,1.737,.369,.267,IRON)
    for side in SIDES:
        layer(item,'Radius',1)
        seat('Pulse regulator',-2.505,side*.764,1.477,1.404,.244,.391,IRON,.029)
        seat('Recess',-2.505,side*.891,1.482,1.285,.038,.303,GAP,.011)
        for i in range(5):
            layer(item,'Radius',i+1)
            x=-2.041-.234*i
            for y,r,t,material in [(.911,.113,.063,BRASS),(.953,.093,.055,STEEL),
                                   (.982,.076,.023,DARK),(.997,.046,.017,LIGHT)]:
                cyl('Pulse regulator',(x,side*y,1.471),r,t,material,'Y',.004,16)
            box('Lugs',(x,side*.794,1.687),(.159,.153,.045),STEEL,.006)
    reserve(item,-2.686,.957,.49,.338)


def build():
    start(ROOT.parent/'carbine'/'aster-02'/'Aster-02.blend')
    for item in ('sniper','lmg','shotgun'):
        long_arm(item)
    launcher()
    grenade('frag')
    grenade('pulse')
    # The operator atlas shares the same dry finish as the six host GLBs.
    mats = {m.name: [*m.diffuse_color[:3],0,0,0] for m in bpy.data.materials}
    apply(mats)
    for mat in bpy.data.materials:
        r,g,b,metal,rough,_ = mats[mat.name]
        if not metal:
            continue
        node=next(n for n in mat.node_tree.nodes if n.type=='BSDF_PRINCIPLED')
        mat.diffuse_color = (r,g,b,1.)
        node.inputs['Base Color'].default_value=mat.diffuse_color
        node.inputs['Metallic'].default_value=metal
        node.inputs['Roughness'].default_value=rough
    args=sys.argv[sys.argv.index('--')+1:]
    if len(args)>1:
        bpy.ops.wm.save_as_mainfile(filepath=str(Path(args[1]).resolve()), compress=True)
    folder = Path(args[0])
    folder.mkdir(parents=True, exist_ok=True)
    export('operator_tuning',folder)


if __name__ == '__main__':
    build()
