"""K-9. Split-grind point, asymmetric fuller, replaceable two-piece scales."""
from forge import *

grip = 'Black oxide'
shadow = 'Gaps'
steel = 'Manganese'
gunmetal = 'Anodized'
edge = 'Bare metal'
bronze = 'Patina'


def blade():
    group('Blade')
    # Loft the grinds independently. The fuller disappears into the two end facets,
    # leaving a flat ricasso for the unit mark. Sections run from edge to spine.
    tip = (-2.23, .052)
    stations = [
        [(-1.59, -.218), (-1.582, -.193), (-1.476, -.047), (-1.36, .061),
         (-1.329, .083), (-1.296, .107), (-1.27, .126), (-1.218, .227)],
        [(-.484, -.218), (-.46, -.193), (-.382, -.047), (-.398, .061),
         (-.416, .083), (-.391, .107), (-.372, .126), (-.35, .227)],
        [(-.447, -.196), (-.421, -.173), (-.355, -.047), (-.355, .061),
         (-.355, .083), (-.355, .107), (-.355, .126), (-.334, .227)],
        [(-.412, -.171), (-.394, -.151), (-.326, -.047), (-.326, .061),
         (-.326, .083), (-.326, .107), (-.326, .126), (-.3, .227)],
        [(-.35, -.155), (-.331, -.137), (-.287, -.047), (-.287, .061),
         (-.287, .083), (-.287, .107), (-.287, .126), (-.25, .227)],
        [(-.287, -.155), (-.274, -.137), (-.25, -.047), (-.25, .061),
         (-.25, .083), (-.25, .107), (-.25, .126), (-.22, .227)],
        [(-.217, -.195), (-.21, -.18), (-.21, -.047), (-.21, .061),
         (-.21, .083), (-.21, .107), (-.21, .126), (-.18, .227)],
        [(0., -.195), (0., -.18), (0., -.047), (0., .061),
         (0., .083), (0., .107), (0., .126), (0., .227)]
    ]
    gauge = [
        [.001,.009,.047,.047,.038,.038,.047,.008],
        [.001,.009,.047,.047,.038,.038,.047,.033],
        [.005,.014,.047,.047,.047,.047,.047,.033],
        [.017,.025,.047,.047,.047,.047,.047,.033],
        [.035,.038,.047,.047,.047,.047,.047,.033],
        [.043,.047,.047,.047,.047,.047,.047,.033],
        [.043,.047,.047,.047,.047,.047,.047,.033],
        [.043,.047,.047,.047,.047,.047,.047,.033]
    ]
    verts = [(tip[0], 0, tip[1])]
    faces, finishes = [], []
    def add(indices, mat):
        faces.append(indices)
        finishes.append(mat)
    for i, section in enumerate(stations):
        for j in range(16):
            k = min(j, 15-j)
            x, z = section[k]
            verts.append((x, gauge[i][k] * (-1 if j < 8 else 1), z))
        for j in range(16):
            a = 1 + i * 16 + j
            b = 1 + i * 16 + (j + 1) % 16
            k = min(j, 14 - j) if j != 15 else 0
            finish = ['Paint', 'Shield', 'Storm', gunmetal, 'Black oxide',
                      'Smoked metal', 'Smoked metal', edge][k]
            if i == 0:
                finish = ['Paint', edge, steel, 'Storm', 'Storm', 'Storm', 'Slate', edge][k]
            elif i >= 3:
                finish = 'Storm' if k != 7 else edge
            add([0,a,b] if not i else [a-16,a,b,b-16], finish)
    add(list(range(len(verts)-16, len(verts))), 'Storm')
    core = mesh('Compound grind', verts, faces, 'Storm')
    for name in sorted(set(finishes) - {'Storm'}):
        core.data.materials.append(bpy.data.materials[name])
    for face, mat in zip(core.data.polygons, finishes):
        face.use_smooth = False
        face.material_index = core.data.materials.find(mat)
    for s in (-1, 1):
        logo(-.182, s * .047, .035, .101)
        # Repeated strike marks and inspector stamp sit on the flats.
        for i in range(3):
            x = -.58 - i * .041
            panel('Strike', [(x,-.025),(x+.017,.021),(x+.033,.021),(x+.016,-.025)],
                  s*.0475, .0015, bronze, .0003)
        label('K-9', -.772, s*.0475, .004, .046, 'Paint')
    # Interrupted thumb rest.
    for i in range(7):
        x = -.474 + .055*i
        panel('Jimping', [(x,.209),(x+.04,.209),(x+.046,.241),(x+.039,.251),
                          (x+.014,.251)], 0, .076, gunmetal, .003)


def build():
    blade()
    group('Body')
    # Full tang and lower quillon wrap around the index finger.
    panel('Tang', [(-.029,.19),(.188,.19),(.397,.222),(1.214,.22),
          (1.428,.174),(1.517,.083),(1.483,-.16),(1.414,-.205),(1.23,-.196),
          (1.109,-.168),(.617,-.19),(.49,-.191),(.392,-.162),
          (.328,-.14),(.225,-.139),(.084,-.217),(-.025,-.199)], 0,.146,steel,.016)
    panel('Quillon', [(-.076,.27),(-.035,.316),(.025,.31),(.088,.248),
          (.112,-.176),(.041,-.31),(-.065,-.357),(-.114,-.303),
          (-.059,-.18),(-.037,.13)], 0,.292,gunmetal,.014)
    panel('Ferrule', [(-.07,.201),(-.029,.239),(.146,.22),(.176,.184),
          (.141,-.192),(.006,-.28),(-.075,-.216)],0,.311,'Slate',.015)
    panel('Lanyard bolster', [(1.26,.209),(1.435,.193),(1.547,.095),
          (1.55,-.076),(1.437,-.217),(1.299,-.216),(1.195,-.159)],0,.26,gunmetal,.018)
    # The lanyard eye is an actual through-hole, with bushings on either side.
    for y, r, w, mat in [(0,.154,.206,steel),(-.103,.116,.017,bronze),
                         (.103,.116,.017,bronze)]:
        lathe('Lanyard eye', [(-w/2,r),(w/2,r),(w/2,.081),(-w/2,.081)],
              mat, 'Y', (1.65,y,-.044), .0045, 40, True)
    scale = [(.052,.13),(.093,.195),(.296,.21),(.422,.238),(1.166,.238),
             (1.389,.187),(1.495,.102),(1.456,-.094),(1.356,-.19),
             (1.214,-.18),(1.087,-.157),(.531,-.201),(.449,-.195),
             (.337,-.137),(.24,-.137),(.126,-.192),(.065,-.173)]
    panel('Grip frame', scale,0,.298,'Storm',.029)
    pad = [(.332,.094),(.416,.168),(1.089,.168),(1.224,.073),
           (1.143,-.081),(.59,-.14),(.503,-.14),(.389,-.096)]
    for s in (-1,1):
        panel('Liner',[(.133,.176),(.17,.198),(.275,.2),(.314,.083),
              (.267,-.117),(.171,-.15)],s*.146,.028,bronze,.008)
        panel('Pivot cover',[(.078,.115),(.131,.178),(.222,.175),
              (.282,.062),(.232,-.088),(.115,-.154),(.081,-.13)],
              s*.159,.037,gunmetal,.012)
        panel('Contact pad',pad,s*.147,.045,shadow,.017)
        for i in range(9):
            x = .406 + i*.078
            low = -.09 + i * .007
            panel('Molded ribs',[(x,.122),(x+.053,.122),(x+.084,.031),
                  (x+.133,low),(x+.076,low-.006),(x+.028,.025)],
                  s*.168,.031,grip,.01)
        panel('Heel armor',[(1.114,.176),(1.275,.153),(1.398,.109),
              (1.423,.074),(1.393,-.063),(1.31,-.129),(1.171,-.117),
              (1.245,.067)],s*.151,.032,'Slate',.011)
        for x,z in [(.171,.034),(1.321,.026)]:
            bolt(x,s*(.177 if x<1 else .166),z,.063)
        panel('Guard insert',[(-.045,.187),(-.012,.224),(.055,.185),
              (.048,-.192),(.009,-.223),(-.043,-.19)],
              s*.155,.018,steel,.006)
        for z in (-.14, .14):
            bolt(.003,s*.164,z,.027)
        box('Charge well',(.003,s*.165,0),(.056,.013,.159),shadow,.005)
        for z in (-.033,.033):
            box('Locator',(.003,s*.173,z),(.028,.009,.048),'Cold',.003)
    # A raised rubber strip continues over the spine of the handle.
    for i in range(9):
        x = .49 + .075*i
        box('Radial tooth',(x,0,.234),(.051,.191,.026),grip,.007)
