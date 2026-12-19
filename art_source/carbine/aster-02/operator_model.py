"""Aster-02 split sight, truss stock and reserve tabs, authored in Blender units.

From the game root:
blender -b -Y -t 4 --python-exit-code 1 -P art_source/carbine/aster-02/operator_model.py -- .tools/tmp/arsenal-sand/rifle
The original Aster-02.blend also supplies components to other weapons.
Never overwrite that library or rebuild the game files in place.
"""
from pathlib import Path
import subprocess
import sys
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parent
sys.path[:0] = [str(ROOT.parents[1] / 'arsenal/src'), str(ROOT / 'Export'), str(ROOT / 'tuning/export')]
import forge
from forge import group, panel, box, bolt, cyl
from partition import MAGAZINE_OBJECTS, BOLT_OBJECTS
from operator_coats import COATS
from desert import COATS as ARMORY_COATS, SAND, STEEL

PALETTE = {
    'Bronzed ceramic': STEEL,
    'Patina': (.25, .266, .28, .77, .33),
    'Ice': SAND,
    'Stripe': (.925, .254, .034, .31, .385),
    'Latch': (.761, .045, .046, .31, .414),
    'Cold': (.983, .097, .037, .28, .33),
}


def finish(name, values):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    if not m.node_tree:
        m.use_nodes = True
    p = m.node_tree.nodes.get('Principled BSDF')
    m.diffuse_color = (*values[:3], 1)
    for k in ('Base Color', 'Emission Color'):
        for link in list(p.inputs[k].links):
            m.node_tree.links.remove(link)
        p.inputs[k].default_value = m.diffuse_color
    p.inputs['Metallic'].default_value = values[3]
    p.inputs['Roughness'].default_value = values[4]
    if name == 'Cold':
        p.inputs['Emission Strength'].default_value = 1.15


def chassis():
    # Keep the original barrel and muzzle skin, bolt, gloves and magazine datums.
    # The receiver throat, ribbed side pads, finger loop and rear struts are replaced.
    base = {key: value for key, value in ARMORY_COATS.items() if key in bpy.data.materials}
    for name, coat in (base | PALETTE).items():
        finish(name, coat)
        if name == 'Ice' or bpy.data.materials.get(name + ' Edge'):
            # Preserve the wear mask along the machined bevels.
            edge = [v * .62 + w * .38 for v, w in zip(coat[:3], (.38, .32, .24))]
            finish(name + ' Edge', (*edge, coat[3] + .08, coat[4] - .065))
    removed = {f'Panel.{i:03d}' for i in (*range(133,163), *range(259,297), 301,
                *range(322,325), *range(338,344), *range(366,372), *range(386,410))}
    removed.update(f'Disc.{i:03d}' for i in range(114,120))
    for name in forge._originals:
        if name in removed:
            continue
        if name in MAGAZINE_OBJECTS or name in {f'Disc.{i}' for i in range(140,152)}:
            group('Magazine')
        elif name in BOLT_OBJECTS:
            group('Bolt')
        elif name in ('Panel.124','Panel.125'):
            group('OpenTrim')
        else:
            group('Body')
        obj = forge.reuse(name)
        if name in ('Panel.223', 'Panel.224', 'Panel.227', 'Panel.228'):
            obj.data.materials[0] = bpy.data.materials['Anodized']
        if name in ('Panel.221','Panel.222','Panel.229','Panel.230'):
            obj.data.materials[0] = bpy.data.materials['Storm']
        if name in ('Panel.320', 'Panel.321'):
            obj.data.materials[0] = bpy.data.materials['Slate']
    group('Body')


def forearm():
    # Twin skids have clearance for all five heat sleeves. The lateral cut-outs
    # expose each successive change to the hot barrel, especially at R1 and R2.
    panel('Nose bridge', [(-5.59,.78),(-5.54,.919),(-5.42,.975),(-4.29,.975),
          (-4.2,.73),(-4.66,.714),(-4.78,.78)], 0,.46,'Slate',.024)
    panel('Lower skid', [(-5.6,-.132),(-5.53,.042),(-4.56,.042),(-4.24,-.2),
          (-4.36,-.233),(-4.81,-.112),(-5.11,-.112),(-5.18,-.171),(-5.59,-.171)],
          0,.462,'Storm',.021)
    for side in (-1,1):
        def cheek(name, points, y, depth, mat, b=.012):
            return panel(name, points, side*y, depth, mat, b)
        cheek('Forward guard', [(-5.565,.773),(-5.55,.858),(-4.66,.878),(-4.46,.771),
              (-4.52,.118),(-4.81,-.081),(-5.557,-.097),(-5.557,.121),(-4.98,.214),
              (-4.905,.562),(-4.956,.713)], .303,.078,'Anodized',.021)
        cheek('Beaked shroud', [(-5.534,.878),(-5.50,.952),(-4.35,.993),(-4.22,.85),
              (-4.564,.681),(-4.844,.763),(-5.49,.76)], .242,.159,'Shield',.018)
        cheek('Skid jaw', [(-5.551,.104),(-4.84,.103),(-4.634,.161),(-4.369,-.219),
              (-4.956,-.106),(-5.124,-.106),(-5.21,-.172),(-5.549,-.172)],.23,.175,'Slate',.015)
        for i in range(3):
            x=-5.547 + .138*i
            cheek('Cage rib', [(x,.77),(x+.089,.77),(x+.096,.127),(x+.009,.067)],.295,.077,'Basalt',.012)
            cheek('Cage fin', [(x+.02,.685),(x+.047,.705),(x+.052,.253),(x+.028,.225)],
                  .337,.009,'Smoked metal',.004)
        bolt(-4.708,.344*side,.311,.071)
        cheek('Heel', [(-4.87,.569),(-4.75,.739),(-4.488,.817),(-4.476,.127),
              (-4.591,.099),(-4.658,.181),(-4.764,.181),(-4.917,.139)],.347,.059,'Storm')
        for z in (.396,.543):
            cheek('Ram scoop',[(-4.8,z),(-4.526,z+.107),(-4.526,z+.036),(-4.821,z-.056)],
                  .378,.01,'Black oxide',.004)
        # Recessed plenum and open trapezoidal bridge pattern.
        cheek('Plenum', [(-3.64,.558),(-1.322,.558),(-1.296,.205),(-3.686,.205)],.351,.036,'Gaps')
        cheek('Lower chine', [(-3.661,.294),(-1.349,.294),(-1.309,.157),(-1.502,.092),
              (-3.82,.094)],.358,.062,'Shield')
        cheek('Upper chine', [(-3.793,.567),(-1.332,.567),(-1.332,.508),(-3.65,.508)],.35,.034,'Smoked metal',.006)
        for i in range(7):
            x = -3.58 + .334*i
            t = .073 if i%2==0 else -.073
            cheek('Truss',[(x-t,.272),(x+.074-t,.272),(x+.074+t,.556),(x+t,.556)],.369,.048,'Anodized',.008)
        cheek('Strike line',[(-3.69,.211),(-1.829,.211),(-1.896,.16),(-3.741,.16)],.39,.008,'Stripe',.003)
        cheek('Wind deflector', [(-4.436,.955),(-4.18,1.002),(-3.67,1.002),(-3.777,.759),
              (-4.309,.646),(-4.41,.701)],.239,.118,'Shield')
        cheek('Pressure rail', [(-3.713,.746),(-3.621,.923),(-1.32,.923),(-1.028,.77),
              (-1.117,.71),(-3.438,.71)],.209,.115,'Storm',.017)
        for i in range(3):
            x=-3.506+.746*i
            cheek('Heat slot',[(x,.765),(x+.54,.765),(x+.598,.839),(x+.045,.839)],
                  .272,.021,'Black oxide',.007)
        cheek('Lower grip', [(-3.203,.048),(-1.503,.032),(-1.806,-.228),(-2.952,-.228)],
              .238,.057,'Anodized',.016)
        for i in range(8):
            x=-3.079+.165*i
            cheek('Purchase',[(x,.009),(x+.07,.009),(x+.186,-.177),(x+.116,-.177)],
                  .269,.019,'Soot',.006)
        cheek('Cowl', [(-1.26,.842),(-.249,.901),(-.081,.759),(-.201,.664),
              (-1.117,.692)],.298,.079,'Shield')
        cheek('Secondary stripe', [(-1.236,.25),(-.886,.25),(-.797,.173),(-1.137,.173)],
              .334,.009,'Stripe',.003)


def receiver():
    panel('Flared well', [(-.102,.473),(.026,.711),(1.025,.711),(1.247,.523),
          (1.21,.113),(1.153,-.211),(.056,-.211),(-.113,-.104)],0,.886,'Basalt',.039)
    panel('Throat', [(-.115,.043),(1.212,.043),(1.259,-.166),(1.104,-.252),
          (.011,-.252),(-.151,-.189)],0,.974,'Black oxide',.023)
    for s in (-1,1):
        panel('Carrier', [(-.328,.825),(-.106,.905),(1.167,.902),(1.351,.716),
              (1.263,.29),(.974,.25),(-.118,.25),(-.316,.477)],s*.388,.147,'Shield',.021)
        panel('Slide channel', [(-.033,.819),(.948,.819),(1.123,.677),(1.052,.487),
              (.966,.419),(-.042,.419),(-.163,.483),(-.163,.682)],s*.46,.029,'Black oxide')
        panel('Bolt housing', [(-.067,.763),(.913,.763),(1.067,.661),(.984,.49),
              (.083,.49),(-.094,.559)],s*.477,.035,'Bare metal',.017)
        panel('Cutout', [(.318,.696),(.881,.696),(.922,.661),(.89,.578),(.341,.578),
              (.289,.613)],s*.495,.01,'Smoked metal',.005)
        for i in range(5):
            x=.318+.045*i
            panel('Slide rib', [(x,.663),(x+.017,.663),(x+.076,.602),(x+.059,.602)],
                  s*.501,.006,'Manganese',.002)
        panel('Release', [(-.14,.626),(-.124,.752),(-.081,.781),(-.081,.537),(-.136,.536)],
              s*.484,.04,'Latch',.007)
        panel('Socket', [(-.042,.174),(1.208,.174),(1.108,.008),(.054,.008)],
              s*.445,.027,'Gaps',.007)
        for i in range(8):
            x=.04+i*.129
            panel('Cell', [(x,.149),(x+.066,.149),(x+.098,.101),(x+.067,.052),
                  (x,.052),(x-.03,.101)],s*.461,.011,'Anodized',.004)
        for i in range(3):
            x=1.77+i*.115
            panel('Gauge',[(x,.179),(x+.075,.179),(x+.121,.233),(x+.046,.233)],
                  s*.316,.011,'Stripe',.002)
        # Recessed red followers are part of the detachable magazine.
        group('Magazine')
        for x,t in ((.425,-.038),(.673,.038)):
            panel('Follower', [(x,-.734),(x+.026,-.734),(x+.026,-.991),(x+t+.026,-1.056),
                  (x+t+.026,-1.351),(x+t,-1.351),(x+t,-1.045),(x,-.983)],
                  s*.526,.013,'Latch',.003)
        group('Body')


def sight():
    # Keep the split sight open down its length. Both halves release together
    # so their forward edges never intrude into the R3–R5 collimator glass.
    panel('Cantilever', [(-1.367,1.086),(-1.157,1.143),(.843,1.143),(1.075,1.065),
          (.746,1.023),(-1.044,1.023)],0,.505,'Black oxide',.016)
    for s in (-1,1):
        panel('Deck lock', [(-1.199,.998),(-.994,1.199),(-.67,1.199),(-.831,1.001)],
              s*.246,.121,'Smoked metal',.016)
        group('OpenTrim')
        panel('Forward shield', [(-1.524,1.181),(-1.508,1.712),(-1.414,1.769),
              (-.232,1.769),(-.092,1.636),(-.202,1.249),(-.458,1.087),(-.681,1.178)],
              s*.302,.135,'Basalt',.021)
        panel('Sight tile', [(-1.469,1.694),(-1.409,1.777),(-.249,1.777),
              (-.219,1.692),(-.41,1.526),(-1.469,1.526)],s*.371,.071,'Ice',.016)
        panel('Brow', [(-1.474,1.469),(-.374,1.469),(-.174,1.674),(-.055,1.595),
              (-.155,1.319),(-.368,1.16),(-.461,1.159),(-.694,1.309),(-1.474,1.309)],
              s*.364,.078,'Shield',.013)
        bolt(-.381,s*.407,1.297,.055)
        box('Keeper',(-1.237,s*.37,1.25),(.119,.087,.131),'Latch',.013)
        box('Notch',(-1.237,s*.415,1.224),(.031,.01,.063),'Black oxide',.003)
        for i in range(3):
            box('Forward comb',(-1.397+i*.095,s*.292,1.778),(.041,.107,.022),'Anodized',.005)
        panel('Rear frame', [(-.167,1.189),(-.069,1.679),(.128,1.748),
              (1.627,1.748),(2.817,1.688),(2.844,1.543),(2.772,1.187),
              (1.701,1.182),(1.536,1.13),(.006,1.13)],s*.353,.117,'Anodized',.025)
        panel('Floating tile', [(-.096,1.702),(.012,1.778),(.838,1.778),(.965,1.697),
              (.91,1.651),(.279,1.532),(.129,1.532)],s*.4,.083,'Ice',.014)
        panel('Strut', [(-.335,1.149),(-.057,1.667),(.086,1.469),(.297,1.47),
              (1.021,1.638),(1.051,1.744),(1.295,1.744),(1.229,1.628),
              (.57,1.289),(.504,1.226),(-.222,1.226)],s*.425,.067,'Shield',.013)
        panel('Dorsal casing',[(.688,1.29),(1.295,1.602),(1.357,1.748),
              (2.795,1.674),(2.834,1.61),(2.783,1.347),(1.716,1.347),
              (1.634,1.277)],s*.397,.067,'Ice',.014)
        panel('Rail bed', [(-.53,1.036),(-.395,1.155),(1.683,1.155),(1.94,.941),
              (1.818,.923),(1.591,1.058),(-.225,1.058)],s*.327,.13,'Slate',.014)
        for x in (-.164,1.491):
            bolt(x,s*.396,1.104,.041)
        for x in (1.179,1.497):
            bolt(x,s*.439,1.361,.042)
        for i in range(2):
            x=2.273+i*.173
            box('Toggle',(x,s*.416,1.263),(.143,.036,.085),'Gaps',.009)
            z=.03*(-1 if i else 1)
            panel('Arrow',[(x-.044,1.265-z),(x+.044,1.265-z),(x,1.265+z)],s*.436,.008,'Paint',.002)
        # Rear-facing inserts and protective end caps read in first person.
        panel('Sight terminal',[(2.664,1.655),(2.833,1.631),(2.875,1.522),(2.793,1.193),
              (2.641,1.193),(2.693,1.396)],s*.348,.171,'Black oxide',.021)
        for i in range(3):
            box('Witness',(2.836+i*.018,s*.34,1.358+i*.079),(.062,.092,.032),
                'Stripe' if i == 2 else 'Smoked metal',.006)
        group('Body')

    group('OpenTrim')
    # A thin hood joins the two rear plates above the open line of sight.
    panel('Arch', [(1.638,1.752),(1.744,1.795),(2.681,1.756),(2.806,1.698),
          (2.801,1.644),(2.138,1.663),(1.731,1.687)],0,.695,'Basalt',.014)
    panel('Laminate',[(1.754,1.78),(1.806,1.816),(2.55,1.786),(2.63,1.739)],
          0,.604,'Slate',.014)
    for i in range(5):
        box('Anti-glare groove',(1.963 + i*.107,0,1.808-i*.004),(.048,.482,.017),'Black oxide',.004)
    for s in (-1,1):
        for i in range(4):
            x=-1.195+i*.21
            panel('Inner baffle',[(x,1.261),(x+.049,1.261),(x+.225,1.658),(x+.176,1.658)],
                  s*.233,.02,'Anodized',.005)
        box('Far index',(-.115,.327*s,1.463),(.04,.071,.032),'Stripe',.004)
    group('Body')


def stock():
    # The open lower loop joins the stock, palm heel and guard in one continuous rail.
    panel('Finger bow', [(1.116,-.113),(1.692,-1.187),(1.83,-1.307),(2.068,-1.391),
          (2.478,-1.433),(2.583,-1.549),(2.164,-1.558),(1.819,-1.492),
          (1.596,-1.322),(1.133,-.571),(1.021,-.177)],0,.251,'Basalt',.032)
    panel('Trigger',[(1.601,-.072),(1.79,-.096),(1.775,-.342),(1.702,-.465),
          (1.608,-.536),(1.578,-.497),(1.652,-.326)],0,.119,'Smoked metal',.017)
    panel('Backstrap',[(2.593,-1.345),(3.221,-1.238),(3.418,-1.131),(3.566,-.948),
          (3.615,-.678),(3.551,-.469),(3.375,-.26),(3.164,-.166),(2.634,-.099),
          (2.631,.202),(4.062,.236),(4.47,-.412),(4.058,-.932),
          (3.286,-1.529),(2.516,-1.548)],0,.356,'Basalt',.04)
    panel('Brace',[(3.223,-1.285),(4.24,-.26),(4.95,.284),(5.391,.338),
          (5.195,-.201),(4.921,-.231),(4.655,-.438),(4.256,-1.038),
          (3.723,-1.451),(3.34,-1.494)],0,.37,'Anodized',.035)
    panel('Reserve rack', [(3.031,-1.365),(3.761,-1.243),(4.55,-.784),(5.122,-.756),
          (5.116,-.93),(4.604,-.972),(3.767,-1.472),(3.215,-1.514)],0,.275,'Slate',.022)
    panel('Return',[(4.26,-.906),(4.495,-.413),(4.647,-.301),(5.179,-.297),
          (5.334,-.811),(5.074,-.856),(4.972,-.485),(4.726,-.51),(4.481,-.909)],0,.268,'Storm',.019)
    for s in (-1,1):
        panel('Shoulder', [(2.315,.166),(3.302,.115),(3.56,-.119),(3.846,-.199),
              (4.257,.16),(4.901,.54),(5.334,.63),(5.287,.199),(4.909,-.004),
              (4.612,-.165),(4.397,-.426),(3.671,-1.304),(3.151,-1.455),
              (3.179,-1.249),(3.447,-1.109),(3.595,-.906),(3.617,-.686),
              (3.531,-.457),(3.336,-.273),(3.123,-.188),(2.346,-.089)],
              s*.186,.051,'Black oxide',.018)
        panel('Hip plate', [(2.549,.117),(3.358,.085),(3.602,-.152),(3.946,-.133),
              (3.764,-.421),(3.591,-.491),(3.417,-.308),(3.122,-.162),
              (2.713,-.118)],s*.212,.051,'Shield',.014)
        panel('Strap seat', [(2.553,-1.256),(2.865,-1.26),(3.374,-1.032),
              (3.547,-.818),(3.671,-.926),(3.517,-1.268),(2.862,-1.512),
              (2.503,-1.526)],s*.19,.066,'Anodized',.024)
        bolt(2.799,.221*s,-1.389,.07)
        panel('Stock spine',[(3.102,-1.357),(3.632,-1.037),(4.651,-.204),(4.931,-.119),
              (5.099,-.168),(5.021,-.295),(4.725,-.421),(3.805,-1.21),
              (3.303,-1.484)],s*.21,.071,'Slate',.014)
        panel('Diagonal seam',[(3.065,-1.422),(3.68,-1.077),(3.637,-1.171),(3.106,-1.468)],
              s*.248,.009,'Stripe',.002)
        for i in range(2):
            x=4.031+i*.178
            z=-.396+i*.139
            panel('Arrowhead',[(x,z),(x+.032,z+.2),(x+.131,z+.283),(x+.09,z+.048),
                  (x+.288,z+.034),(x+.196,z-.035)],.252*s,.025,'Stripe',.005)
        panel('Rail end',[(4.024,-1.197),(4.57,-.806),(5.143,-.81),(5.08,-.921),
              (4.621,-.924),(4.061,-1.307)],s*.144,.042,'Storm',.009)


def field_kit():
    # Each encapsulated spare clips onto the inclined lower stock rack.
    # All clips remain below the recoil pads, clear of the grip and reload.
    for key in ('Midnight','Brown metal','Desert ceramic','Machined','Parker'):
        finish(key, COATS[key])
    for i in range(5):
        group('Reserve_R%d' % (i+1))
        x = 3.735 + i*.179
        z = -1.361 + i*.105
        panel('Shoe',[(x-.074,z+.09),(x+.071,z+.172),(x+.071,z-.117),(x-.033,z-.182),
              (x-.074,z-.154)],0,.427,'Midnight',.014)
        for side in (-1,1):
            panel('Recess', [(x-.059,z+.086),(x+.051,z+.131),(x+.051,z-.099),
                  (x-.04,z-.137),(x-.059,z-.108)],side*.213,.044,'Desert ceramic',.009)
            panel('Indicator', [(x-.041,z+.044),(x+.038,z+.087),(x+.038,z-.042),
                  (x-.041,z-.082)],side*.238,.014,'Brown metal',.005)
        cyl('Catch',(x,0,z-.105),.023,.49,'Machined','Y',.004,12)


    # Match the existing temporary optic groups. These outer components leave
    # with their hidden inner mount when the R3 collimator replaces the hood.
    group('Accuracy_R1_Until2')
    for s in (-1,1):
        panel('Optic actuator',[(1.81,1.539),(1.957,1.702),(2.648,1.671),
              (2.768,1.532),(2.705,1.393),(1.928,1.393)],s*.431,.087,'Parker',.016)
        panel('Actuator pocket',[(1.953,1.48),(2.047,1.623),(2.546,1.623),
              (2.672,1.523),(2.61,1.455),(2.075,1.455)],s*.478,.024,'Midnight',.008)
        for i in range(4):
            x=2.133+i*.102
            panel('Tick',[(x,1.48),(x+.044,1.48),(x+.108,1.587),(x+.064,1.587)],
                  s*.493,.01,'Brown metal',.003)
        box('Aperture marker',(2.851,s*.295,1.574),(.056,.084,.026),'Brown metal',.005)
    group('Accuracy_R2_Until2')
    panel('Visor',[(2.15,1.79),(2.33,1.889),(2.827,1.842),
          (2.961,1.75),(2.904,1.677),(2.634,1.677)],0,.711,'Desert ceramic',.021)
    for s in (-1,1):
        panel('Optic guard',[(2.465,1.687),(2.548,1.841),(2.836,1.794),(2.973,1.737),
              (2.913,1.445),(2.73,1.404),(2.663,1.587)],s*.421,.156,'Midnight',.019)
        for r,y,m in ((.108,.508,'Machined'),(.087,.525,'Midnight'),(.061,.538,'Brown metal')):
            cyl('Dial',(2.759,s*y,1.604),r,.034,m,'Y',.004,24)
        box('Marker',(2.93,s*.378,1.725),(.098,.113,.053),'Brown metal',.005)


def render(out):
    scene = bpy.context.scene
    cam = scene.camera
    cam.location = (-5.85,-23.9,3.8)
    cam.rotation_euler = (Vector((-.131,0,.118)) - cam.location).to_track_quat('-Z','Y').to_euler()
    cam.data.lens = 71
    cam.data.shift_x = cam.data.shift_y = 0.
    scene.cycles.samples = 8
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 3
    scene.cycles.device = 'CPU'
    r = scene.render
    r.resolution_x,r.resolution_y = 2000,840
    r.resolution_percentage = 100
    r.image_settings.file_format = 'PNG'
    r.filepath = str(out / 'Aster-02-Operator.png')
    bpy.ops.render.render(write_still=True)


def save(path):
    for c in list(bpy.data.collections):
        if not c.objects and not c.children:
            bpy.data.collections.remove(c)
    bpy.data.orphans_purge(do_recursive=True)
    bpy.context.view_layer.update()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.context.scene.render.filepath = '//' + path.with_suffix('.png').name
    bpy.ops.wm.save_as_mainfile(filepath=str(path), compress=True, relative_remap=False)


def build(out):
    out.mkdir(exist_ok=True,parents=True)
    forge.start(ROOT / 'Aster-02.blend')
    chassis()
    forearm()
    receiver()
    sight()
    stock()
    render(out)
    save(out / 'Aster-02-Operator.blend')
    if '--preview' in sys.argv:
        return
    for obj in list(bpy.context.scene.objects):
        if obj.type == 'MESH':
            bpy.data.objects.remove(obj,do_unlink=True)
    field_kit()
    save(out / 'Aster-02-Operator-Kit.blend')
    for folder, target in (('Export','carbine.glb'), ('tuning/export','layers.glb')):
        run = [sys.executable, str(ROOT / folder / 'export.py'), '--blender', bpy.app.binary_path,
               '--out', str(out / target)]
        if target == 'carbine.glb':
            run.extend(['--source', str(out / 'Aster-02-Operator.blend')])
        subprocess.run(run, check=True)
    from prepare import prepare_layers
    prepare_layers(out / 'layers.glb', out / 'tuning.glb', out / 'Aster-02-Operator-Kit.blend')


if __name__ == '__main__':
    build(Path(sys.argv[sys.argv.index('--')+1]).resolve())
