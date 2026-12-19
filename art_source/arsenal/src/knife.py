"""K-9 long blade. -X forward, +Z spine, hilt around the existing hand socket."""
from math import cos, sin, pi
import bpy
from desert import SAND, SHELL, IRON
from forge import mesh, group, panel, bolt, label, lathe, cyl, logo

FLAT = 'K9.Titanium'
HONED = 'K9.Honed'
EDGE = 'K9.Polish'
DARK = 'K9.Carbide'
STEEL = 'K9.Nitrided'
RUBBER = 'K9.Rubber'
RECESS = 'K9.Recess'
BLUE = 'K9.Arc'
SIDES = (-1, 1)


def finishes():
    for name, tint, metal, rough, flux in [
        (FLAT, SAND[:3], *SAND[3:], 0),
        (HONED, (.56, .53, .49), .87, .245, 0),
        (EDGE, (.78, .81, .86), .83, .19, 0),
        (DARK, IRON[:3], *IRON[3:], 0),
        (STEEL, SHELL[:3], *SHELL[3:], 0),
        (RUBBER, (.027, .020, .014), .05, .56, 0),
        (RECESS, (.006, .009, .021), .33, .39, 0),
        (BLUE, (.012, .255, 1.), .25, .22, 2.8),
    ]:
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        mat.diffuse_color = (*tint, 1.)
        p = mat.node_tree.nodes.get('Principled BSDF')
        p.inputs['Base Color'].default_value = mat.diffuse_color
        p.inputs['Metallic'].default_value = metal
        p.inputs['Roughness'].default_value = rough
        p.inputs['Emission Color'].default_value = mat.diffuse_color
        p.inputs['Emission Strength'].default_value = flux


def blade():
    group('Blade')
    # Cross sections from the upswept point to the heel. The polished front
    # grind narrows into a different secondary grind after the hooked step.
    # x, edge, shoulder, back, half gauge
    stations = [
        (-6.66, .84, .84, .84, 0),
        (-6.34, .492, .605, .693, .022),
        (-6.03, .226, .411, .583, .039),
        (-5.77, .052, .280, .517, .052),
        (-5.5, -.083, .166, .465, .062),
        (-5.23, -.194, .067, .431, .068),
        (-4.94, -.292, -.035, .407, .070),
        (-4.66, -.36, -.095, .396, .070),
        (-4.43, -.40, -.13, .394, .070),
        (-4.13, -.431, -.162, .394, .070),
        (-3.99, -.437, -.167, .394, .070),
        (-3.93, -.238, -.169, .394, .070),
        (-3.80, -.215, -.146, .394, .070),
        (-3.60, -.204, -.135, .394, .070),
        (-1.52, -.271, -.190, .394, .070),
        (-1.32, -.284, -.205, .394, .070),
        (-1.16, -.318, -.235, .329, .070),
        (-1.07, -.373, -.239, .318, .070),
        (-1.02, -.456, -.227, .317, .070),
        (-.88, -.369, -.197, .318, .070),
        (-.64, -.288, -.160, .369, .070),
        (-.19, -.237, -.161, .329, .070),
    ]
    verts = [(-6.66, 0, .84)]
    faces, finishes_at = [], []
    for i, (x, cut, shoulder, top, g) in enumerate(stations[1:]):
        front = x <= -3.99
        rows = [(cut, .028), (cut + (shoulder-cut)*.12, .18), (shoulder, .96),
                (shoulder + (top-shoulder)*.032, 1), (top-(top-shoulder)*.18, 1), (top, .61)]
        ring = [(x, -g*thickness, z) for z, thickness in rows]
        ring += [(x, g*thickness, z) for z, thickness in reversed(rows)]
        start = len(verts)
        verts.extend(ring)
        for j in range(12):
            a, b = start+j, start+(j+1)%12
            faces.append([0,a,b] if not i else [a-12,a,b,b-12])
            finishes_at.append([EDGE, HONED if front else STEEL, EDGE if front else HONED,
                                FLAT, HONED if x < -5.23 else STEEL, DARK][min(j, 10-j) if j<11 else 0])
    faces.append(list(range(start, start+12)))
    finishes_at.append(DARK)
    core = mesh('K9 • recurve / distal taper', verts, faces, FLAT)
    for name in (EDGE, HONED, STEEL, DARK):
        core.data.materials.append(bpy.data.materials[name])
    for face, mat in zip(core.data.polygons, finishes_at):
        face.use_smooth = False
        face.material_index = core.data.materials.find(mat)

    # Real openings and relief cuts through the back, with an eased internal rim.
    def cutout(points):
        tool = panel('Piercing tool', points, 0, .32, STEEL, 0)
        boolean = core.modifiers.new('Pierce', 'BOOLEAN')
        boolean.operation, boolean.solver, boolean.object = 'DIFFERENCE', 'EXACT', tool
        bpy.context.view_layer.objects.active = core
        bpy.ops.object.modifier_apply(modifier=boolean.name)
        bpy.data.objects.remove(tool, do_unlink=True)

    for left, right in [(-3.39,-2.36), (-2.085,-1.472), (-1.213,-.898)]:
        loop = []
        for cx, offset in [(right,-pi/2), (left,pi/2)]:
            for j in range(15):
                a = offset + j*pi/14
                loop.append((cx+.063*cos(a), .094+.063*sin(a)))
        cutout(loop)
    teeth = [(-4.84,.56), (-4.96,.325), (-4.43,.325), (-4.34,.4), (-3.66,.47)]
    for j in range(8):
        x = -3.65 + j*.247
        teeth.extend([(x,.412),(x+.028,.341),(x+.047,.332),
                      (x+.129,.332),(x+.151,.342),(x+.163,.411)])
    teeth.append((-1.57,.56))
    cutout(teeth)
    edge = core.modifiers.new('Ground rim', 'BEVEL')
    edge.width = .004
    edge.segments = 2
    edge.angle_limit = .77
    edge.use_clamp_overlap = False
    edge.material = core.data.materials.find(HONED)
    for s in SIDES:
        # Contrast inlaid along the flats. Both sides are marked for a left/right read.
        panel('Spine inlay', [(-5.123,.266),(-4.82,.246),(-4.48,.239),
              (-1.46,.239),(-1.18,.212),(-1.49,.217),(-4.51,.218),(-4.87,.233)],
              s*.070, .003, DARK, .0006)
        panel('Spine glint', [(-4.61,.251),(-2.01,.248),(-1.59,.243),(-4.61,.242)],
              s*.070, .0025, EDGE, .0004)
        label('K - 9', -1.83, s*.071, -.077, .119, STEEL)
        logo(-1.49 if s<0 else -2.17, s*.071, -.073, .116)
        for i in range(3):
            x = -3.84 + .09*i
            panel('Inspection proof', [(x,.02),(x+.034,.02),(x+.11,.157),(x+.076,.157)],
                  s*.070,.003,STEEL,.0006)

def guard():
    # The upper and lower hooks sweep in opposite directions, protecting
    # the thumb and carrying two swept strips of exposed steel on each side.
    outline = [(-1.39,.565),(-1.06,.512),(-.74,.483),(-.50,.408),
               (-.335,.365),(-.154,.338),(.015,.359),(.105,.417),
               (.15,.387),(.145,.215),(.28,.164),(.299,-.159),
               (.105,-.226),(.016,-.291),(-.015,-.384),(.04,-.497),
               (.276,-.719),(-.085,-.656),(-.265,-.62),(-.503,-.537),
               (-.677,-.511),(-.746,-.402),(-.854,-.365),(-1.06,-.387),
               (-.975,-.272),(-.838,-.169),(-.819,.096),(-1.013,.351)]
    panel('Swept crossguard', outline, 0, .246, DARK, .026)
    for s in SIDES:
        panel('Heel reinforcement', [(-1.145,-.462),(-.876,-.267),(-.647,-.19),
              (-.402,-.211),(-.284,-.495),(-.574,-.563),(-.667,-.448),
              (-.746,-.41),(-.859,-.399),(-.973,-.41)],s*.104,.062,STEEL,.013)
        panel('Rear ferrule brace', [(-.646,.404),(-.317,.323),(-.098,.298),(.079,.334),
              (.079,.196),(.216,.135),(.223,-.137),(-.053,-.218),(-.251,-.347)],
              s*.12,.063,STEEL,.015)
        for i in range(3):
            off = .165*i
            panel('Swept guard fillet', [(x+off,z-.049*i) for x,z in [
                  (-1.453,.644),(-1.094,.561),(-.923,.487),(-.762,.366),
                  (-.624,.20),(-.512,-.036),(-.39,-.332),(-.208,-.539),
                  (-.02,-.731),(-.372,-.56),(-.513,-.438),(-.635,-.209),
                  (-.788,.129),(-.938,.346),(-1.125,.491)]],
                  s*(.137+.007*i),.063,STEEL if i==1 else FLAT,.011)
        for z in (-.241,.252):
            bolt(-.081,s*.151,z,.035)
        # Recessed emitter. The aperture and the blue glass are separate so
        # grazing light still resolves the shroud when the pilot is bright.
        hub = (-.269, s*.151, .008)
        cyl('Rotor',hub,.266,.072,DARK,'Y',.014,48)
        for y,ri,ro,mat in [(.181,.184,.236,STEEL),(.193,.143,.204,RECESS),
                            (.207,.132,.181,BLUE),(.213,.116,.133,EDGE)]:
            lathe('Concentric bezel',[(-.012,ri),(-.012,ro),(.012,ro),(.012,ri)],
                  mat,'Y',(hub[0],s*y,hub[2]),.003,56,True)
        cyl('Iris', (hub[0],s*.197,hub[2]),.122,.027,DARK,'Y',.005,48)
        cyl('Centre', (hub[0],s*.21,hub[2]),.088,.009,RECESS,'Y',.002,40)
        for i in range(16):
            a = i*pi/8
            points = [(hub[0]+u*cos(a)-v*sin(a),hub[2]+u*sin(a)+v*cos(a))
                      for u,v in [(.208,-.012),(.256,-.015),(.256,.015),(.208,.012)]]
            panel('Index',points,s*.198,.015,BLUE if i in (4,5,6) else DARK,.003)


def handle():
    # Elliptical sections follow the palm and drop at the heel.
    def axis(x):
        return -.037*(x-.28)**2

    def wrap(name, rows, material, count=36):
        verts, faces = [], []
        for j,(x,r) in enumerate(rows):
            for i in range(count):
                a = i*2*pi/count
                verts.append((x, .815*r*cos(a), axis(x) + r*sin(a)))
                if j:
                    u,v = (j-1)*count+i,(j-1)*count+(i+1)%count
                    faces.append((u,v,v+count,u+count))
        faces += [list(range(count)), list(range(len(verts)-count,len(verts)))]
        mesh(name,verts,faces,material)

    wrap('Grip core',[(.098,.148),(.269,.164),(.468,.147),(.574,.161),
         (.901,.177),(1.276,.177),(1.479,.171),(1.676,.186),(1.754,.155)],RUBBER)
    for x,r,w,mat in [(.179,.19,.076,DARK),(.245,.2,.069,STEEL),(.292,.188,.034,EDGE),
                       (.336,.174,.059,DARK),(1.59,.189,.086,STEEL),(1.674,.194,.082,DARK)]:
        wrap('Locking collar',[(x-w/2,r-.018),(x-w*.34,r),(x+w*.34,r),(x+w/2,r-.018)],mat)
    for i in range(12):
        x=.426+.096*i
        r=.174+.024*sin(i*pi/12)
        wrap('Overmould',[(x-.051,r-.018),(x-.038,r-.006),(x+.012,r),
             (x+.03,r-.005),(x+.038,r-.018)],RUBBER,28)
    wrap('Butt cap',[(1.694,.18),(1.739,.197),(1.861,.208),(1.95,.197),
                     (2.016,.158),(2.047,.113),(2.056,.059)],DARK)
    for s in SIDES:
        panel('Spine of grip',[(.331,.087),(.711,.14),(1.277,.102),(1.58,.018),
              (1.55,-.03),(1.129,.037),(.83,.013),(.637,.023),(.454,.061)],
              s*.127,.033,DARK,.009)
        panel('Keeper heel',[(1.647,.035),(1.812,.082),(1.943,.003),(1.984,-.074),
              (1.902,-.19),(1.72,-.198)],s*.142,.041,STEEL,.012)
        bolt(1.829,s*.164,-.062,.062)
    lathe('Lanyard eye',[(-.068,.115),(.068,.115),(.068,.067),(-.068,.067)],
          STEEL,'Y',(1.83,0,-.309),.008,36,True)


def build():
    finishes()
    blade()
    group('Body')
    guard()
    handle()
