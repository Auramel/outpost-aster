"""KZ-05 pattern in bind-space millimetres. +Y looks forward, +Z is up.
Each island belongs to one named kit switch and one joint. No Blender state
here so patterns, normals and fit limits can also be checked before export.
"""
from math import ceil, copysign, cos, sin, sqrt, pi, tau


def cross(a, b):
    x, y, z = a
    u, v, w = b
    return y*w-z*v, z*u-x*w, x*v-y*u


def unit(a):
    norm = sqrt(sum(i*i for i in a))
    return tuple(i/norm for i in a)


def span(a, b):
    return tuple(x-y for x, y in zip(a, b))


def sp(v, power):
    return copysign(abs(v)**power, v)


def angles(n):
    return [tau*i/n for i in range(n)]


def plane(x, y, z, turn=0., lean=0.):
    # Local axes across, up, out. Lean rotates the plane about the local X.
    c, s = cos(turn), sin(turn)
    a, b = cos(lean), sin(lean)

    def at(u, v, d):
        k = d*a-v*b
        return x+c*u+s*k, y-s*u+c*k, z+v*a+d*b
    return at


class Pattern:
    def __init__(self, group, joint):
        self.group = group
        self.joint = joint
        self.islands = []

    def loft(self, mat, rows, soft=True, loop=False, caps=None):
        # Rows are rings of a closed volume. Loop welds a rib or piping.
        n = len(rows[0])
        assert n >= 3 and all(len(row) == n for row in rows)
        verts = [pt for row in rows for pt in row]
        faces = []
        for j in range(len(rows) if loop else len(rows)-1):
            start = j*n
            end = (start+n) % len(verts)
            for i in range(n):
                k = (i+1) % n
                faces.append((start+i, start+k, end+k, end+i))
        if not loop:
            # Fan supports curved faces on bent cloth and ceramic.
            for row, start, reverse in [(rows[0], 0, True), (rows[-1], len(verts)-n, False)]:
                hub = len(verts)
                verts.append(caps[0 if reverse else 1] if caps else
                             tuple(sum(axis)/n for axis in zip(*row)))
                for i in range(n):
                    tri = (hub, start+i, start+(i+1)%n)
                    faces.append(tri[::-1] if reverse else tri)
        self.islands.append((mat, verts, faces, soft))

    def seam(self, mat, path, r, width=0, axis=(1, 0, 0), loop=False):
        # Parallel transport along a run of cord or folded webbing.
        rows = []
        if width:
            profile = [(sp(cos(t), .33)*width*.5, sp(sin(t), .33)*r) for t in angles(12)]
        else:
            profile = [(cos(t)*r, sin(t)*r) for t in angles(8)]
        for i, p in enumerate(path):
            q = path[i-1] if i or loop else p
            s = path[(i+1)%len(path)] if i+1 < len(path) or loop else p
            tangent = unit(span(s, q))
            lateral = cross(tangent, axis)
            if sum(v*v for v in lateral) < .001:
                lateral = cross(tangent, (0, 1, 0) if abs(tangent[1]) < .8 else (0, 0, 1))
            normal = unit(lateral)
            axis = cross(normal, tangent)
            rows.append([tuple(x+u*a+v*b for x, a, b in zip(p, axis, normal)) for u, v in profile])
        self.loft(mat, rows, loop=loop)

    def relief(self, mat, at, shape, lo, hi, bevel, soft=False):
        # Bevelled outline about its centroid, with a second turned edge for cloth.
        u, v = (sum(x)/len(x) for x in zip(*shape))
        w, h = (max(x)-min(x) for x in zip(*shape))
        b = min(bevel, w*.32, h*.32, (hi-lo)*.44)
        sections = [(b, lo), (0, lo+b), (0, hi-b), (b, hi)]
        if soft:
            sections.insert(-1, (.28*b, hi-.28*b))
        # Follow the bend across wide panels and around the tight elbow cup.
        # A single flat polygon would cut through the garment or leave air.
        contour = []
        for i, (x, y) in enumerate(shape):
            a, c = shape[i-1]
            steps = max(1, ceil(max(abs(a-x), abs(c-y))/30))
            contour.extend((a+(x-a)*j/steps, c+(y-c)*j/steps) for j in range(steps))
        def ring(d, z, factor):
            return [at(u+(x-u)*(1-2*d/w)*factor, v+(y-v)*(1-2*d/h)*factor, z)
                    for x, y in contour]
        rows = [ring(d, z, 1.) for d, z in sections]
        steps = ceil(max(w, h)/63)
        for k in range(steps-1, 0, -1):
            rows.insert(0, ring(b, lo, k/steps))
            rows.append(ring(b, hi, k/steps))
        self.loft(mat, rows, soft, caps=[at(u, v, lo), at(u, v, hi)])

    def pad(self, mat, at, x, z, w, h, lo, hi, cut=4, soft=False):
        # Rounded corners, short in the transverse direction on narrow straps.
        a, b = w/2, h/2
        k = min(cut, a*.88, b*.88)
        outline = []
        for i, (sx, sy) in enumerate([(1, 1), (-1, 1), (-1, -1), (1, -1)]):
            for j in range(3):
                t = (i+j*.5)*pi*.5
                outline.append((x+sx*(a-k)+k*cos(t), z+sy*(b-k)+k*sin(t)))
        self.relief(mat, at, outline, lo, hi, k*.69, soft)

    def stud(self, at, x, z, d, r=3.4):
        for mat, size, n, h in [('steel', r, 12, 1.6), ('black', r*.54, 6, 1.9)]:
            self.loft(mat, [[at(x+cos(t)*size, z+sin(t)*size, d+j)
                             for t in angles(n)] for j in (-1, h)], False)

    def buckle(self, at, u, v, w, h, d):
        for s in (-1, 1):
            self.pad('edge', at, u+s*w/2, v, 4, h+2, d-3, d+4, 1.5)
            self.pad('bronze', at, u, v+s*h/2, w+1, 4, d-3, d+4, 1.5)
        self.pad('dark', at, u, v, w-1, 7, d-3, d+4, 2)
        self.pad('web', at, u, v-5, w-6, 10, d, d+5, 2, True)


def cover():
    head = Pattern('Helmet', 'Head')
    # Compression lining stops inside both lower-face options.
    rows = [(1609, 55, 47, 10), (1642, 68, 61, 8), (1680, 73, 82, 5),
            (1717, 85, 100, 4), (1757, 89, 106, 5), (1800, 77, 89, 6)]
    head.loft('cloth', [[(rx*sin(t), oy+ry*cos(t), z) for t in angles(48)]
                        for z, rx, ry, oy in rows])

    def crown(a, f, d=0):
        edge = 1750+30*cos(a)+6*cos(2*a)
        # Compound ellipse. The low nape leaves the original stamp landing exposed.
        edge = max(1767 if cos(a) < -.88 else 1756, edge)
        rise = (edge-1750)/122
        t = rise + (pi/2-.012-rise)*f
        r = (1+.011*sin(9*a+3*f)+.006*sin(23*a+7*f))*cos(t)
        return (106+d)*r*sin(a), 5+(119+d)*r*cos(a), 1750+(122+d)*sin(t)

    brim = angles(64)
    head.loft('fatigue', [[crown(a, k/20) for a in brim] for k in range(21)])
    head.seam('web', [crown(a, .006, .6) for a in brim], 3.3, loop=True)
    for i in range(6):
        a = (i+.5)*tau/6
        head.seam('khaki', [crown(a, k/24, .45) for k in range(24)], 1.05)

    # Recessed rigid seat for the existing BoneAttachment3D on Head.
    seat = plane(0, -114, 1752, pi)
    head.pad('rubber', seat, 0, 0, 82, 37, -22, .5, 7)
    head.pad('sand_dark', seat, 0, 0, 77, 33, -5, 2.2, 6)
    for s in (-1, 1):
        head.stud(seat, s*33, 0, 2.1, 2.5)

    # Single wrap-around goggle with nose cutout, rubber skirt and a rolled rim.
    def lens(a, f, d):
        low = 1709+21*abs(sin(a))**3+19*max(0., 1-abs(a)/.36)**1.5
        high = 1778-17*abs(sin(a))**4
        z = low+f*(high-low)
        return (96+d)*sin(a), 7+(119+d-5*(2*f-1)**2)*cos(a), z
    arcs = [1.32*i/28 for i in range(-28, 29)]
    for mat, h, width, lo, hi in [('rubber', .12, 1.07, -17, -.4),
                                 ('sand_dark', .058, 1.035, -4, 2),
                                 ('smoke', 0., 1., 1, 4)]:
        path = [(a, -h) for a in arcs]+[(a, 1+h) for a in reversed(arcs)]
        # Vertical extrusion in sections along the wrap keeps the bridge shaped.
        head.loft(mat, [[lens(a*width, f, d) for f, d in
                         [(-h, lo), (-h, hi), (.24, hi), (.50, hi),
                          (.76, hi), (1+h, hi), (1+h, lo), (.5, lo)]]
                        for a in arcs])
        if mat == 'smoke':
            head.seam('black', [lens(a, f, hi) for a, f in path], 2.7, loop=True)

    # Sloped brow dovetail. Two apertures lock to it only with Thermal.
    brow = plane(0, 116, 1808, 0, .49)
    head.pad('rubber', brow, 0, 2, 66, 54, -18, 3, 10)
    head.pad('metal', brow, 0, 2, 59, 49, 1, 7, 8)
    head.pad('black', brow, 0, 2, 33, 31, 5, 8, 3)
    for s in (-1, 1):
        head.pad('edge', brow, s*17, 1, 5, 32, 6, 12, 2)
        for v in (-12, 16):
            head.stud(brow, 23*s, v, 7, 2.2)
    optic = Pattern('Thermal', 'Head')
    optic.pad('metal', brow, 0, 0, 40, 35, 7, 16, 5)
    optic.pad('sand', brow, 0, 0, 73, 41, 12, 27, 8)
    for x, r in [(-14, 15), (16, 11)]:
        for mat, f, a, b in [('dark', 1, 24, 34), ('bronze', .87, 30, 36),
                             ('black', .77, 32, 37), ('visor', .63, 35, 37.4)]:
            optic.loft(mat, [[brow(x+r*f*cos(t), r*f*sin(t), d)
                             for t in angles(24)] for d in (a, b)])

    for s in (-1, 1):
        # Curved side rail, pivot, ear cushion and strain relief on the cable.
        def rail(u, v, d):
            return s*(101+d-.0031*u*u), u, 1794+.15*u-.003*u*u+v
        head.pad('rubber', rail, 0, 0, 137, 26, -21, 2, 11)
        head.pad('metal', rail, 0, 0, 133, 21, -2, 7, 8)
        for i in range(-3, 4):
            head.pad('black', rail, 13*i, 0, 8, 10, 5, 7.8, 2)
        for side in (-1, 1):
            head.stud(rail, side*55, 0, 7, 3)
        head.seam('web', [(s*x, y, z) for x, y, z in
                            [(92, 48, 1742), (96, 17, 1744), (95, -44, 1748),
                             (68, -84, 1750), (33, -106, 1750)]], 2.2, 25, (0, 0, 1))
        ear = plane(s*92, -15, 1718, s*pi/2, .08)
        for mat, w, h, lo, hi in [('rubber', 86, 101, -16, 12),
                                  ('sand_dark', 77, 93, 7, 23), ('dark', 69, 84, 20, 27),
                                  ('edge', 60, 76, 24, 31)]:
            head.pad(mat, ear, 0, 0, w, h, lo, hi, 28, True)
        head.pad('rubber', ear, 0, -9, 42, 32, 29, 34, 11)
        for i in range(-1, 2):
            head.pad('metal', ear, 0, -9+i*7, 31, 3.6, 32, 35, 1.4)
        head.seam('dark', [(s*x, y, z) for x, y, z in
                            [(94, -57, 1780), (114, -58, 1767), (123, -44, 1757),
                             (126, -15, 1748), (126, -14, 1737)]], 5.2)
        head.stud(ear, 0, 17, 32, 6)
        head.seam('web', [(s*x, y, z) for x, y, z in
                           [(99, 34, 1741), (90, 43, 1702), (80, 48, 1671),
                            (63, 51, 1640), (29, 65, 1622)]], 2.6, 16, (0, 1, 0))
    head.seam('metal', [(-120, 0, 1706), (-126, 28, 1689), (-118, 81, 1678),
                        (-100, 116, 1677), (-78, 140, 1676), (-48, 145, 1678)], 3.2)
    head.pad('cloth', plane(-44, 145, 1678), 0, 0, 34, 18, -9, 10, 9, True)
    return head, optic

def face():
    cloth = Pattern('Balaclava', 'Head')
    mask = Pattern('Seal', 'Head')
    # Both options continue under the skirt of the same goggles.
    profile = [(1593, 59, 58, 10), (1607, 63, 64, 13), (1620, 68, 75, 15),
               (1631, 69, 84, 15), (1644, 73, 89, 15), (1660, 76, 91, 16),
               (1677, 81, 95, 14), (1694, 84, 100, 11), (1705, 86, 102, 9),
               (1715, 86, 105, 8), (1732, 87, 107, 6), (1758, 87, 106, 6)]
    def fold(i, a, fabric, out=0.):
        z, rx, ry, oy = profile[i]
        nose = max(0, 1-abs(sin(a))*2.2)**2*max(0, cos(a))*max(0, 1-abs(1710-z)/45)
        if fabric:
            out += 2.4*sin(5*a+.28*z)+1.2*sin(13*a+.18*z)
            z += 3*sin(3*a+.038*z)+1.9*sin(a*7)
        return (rx+out)*sin(a), oy+(ry+out)*cos(a)+11*nose, z
    for part in (cloth, mask):
        part.loft('khaki' if part == cloth else 'rubber',
                  [[fold(i, t, part == cloth) for t in angles(48)] for i in range(len(profile))])
    for s in (-1, 1):
        for a in (.55, 1.94):
            cloth.seam('web', [fold(i, s*a, True, 1) for i in range(10)], 1.2)
    for i in (2, 4, 5, 7):
        cloth.seam('khaki', [fold(i, .09*k, True, .65) for k in range(-12, 13)], 1.9)

    def jaw(u, v, d):
        a = u/88
        r = 104+.27*v-.0028*v*v+d
        return (.78*r+5)*sin(a), 14+r*cos(a), 1668+v+19*(1-cos(a))
    outline = [(-77, 14), (-55, 31), (-25, 34), (-12, 50), (12, 50),
               (25, 34), (55, 31), (77, 14), (61, -22), (26, -48),
               (-26, -48), (-61, -22)]
    for mat, scale, lo, hi in [('black', 1.08, -12, 4), ('sand_dark', 1., 1, 10)]:
        mask.relief(mat, jaw, [(x*scale, z*scale) for x, z in outline], lo, hi, 4, True)
    mask.pad('dark', jaw, 0, -4, 34, 50, 5, 13, 9)
    for i in range(-2, 3):
        mask.pad('metal', jaw, 0, -5+i*7, 23, 3.8, 11, 15, 1.5)
    for s in (-1, 1):
        cartridge = plane(s*51, 102, 1671, s*.68, -.17)
        for mat, r, a, b in [('rubber', 26, -17, 7), ('edge', 24, 4, 14),
                             ('sand', 22, 12, 20), ('black', 18, 18, 21)]:
            mask.loft(mat, [[cartridge(f*r*cos(t), f*r*sin(t), d) for t in angles(28)]
                            for d, f in [(a, .92), (a+1, 1), (b-1, 1), (b, .94)]])
        for i in range(-2, 3):
            mask.pad('bronze', cartridge, 0, i*6, 37-3*i*i, 3.6, 20, 23, 1.4)
    return cloth, mask


def pocket(part, at, width, height, depth, magazine=False):
    # Bellows, folded side seam, draw tab and zipper pull on the service pouches.
    a, b = width/2, height/2
    rings = []
    for z, k, f in [(-b, .77, .70), (-b+5, .92, .91), (-b+11, 1, 1),
                    (-.24*b, .95, .96), (.1*b, .99, 1), (.56*b, .98, .93),
                    (b-7, 1, .95), (b, .89, .78)]:
        row = []
        for t in angles(24):
            u = k*a*sp(sin(t), .44)
            d = depth*(.42+.58*f*sp(cos(t), .53))
            d += 1.4*sin(5*t+z*.09)+1.1*cos(7*t+z*.07)
            row.append(at(u, z+1.6*sin(t*4+.05*z), d))
        rings.append(row)
    part.loft('fatigue', rings)
    for side in (-1, 1):
        part.seam('web', [at(side*(a-5), z, d*depth) for z, d in
                           [(-b+4,.56), (-b+12,.77), (-.2*b,.74), (.5*b,.77), (b-5,.74)]], 1.8)
    if magazine:
        part.pad('metal', at, 0, b+1, width-13, 33, 1, depth-6, 5)
        part.pad('dark', at, 0, b+15, width-9, 9, 0, depth-4, 2)
        def flap(u, v, d):
            return at(u*(1+.0017*v), v, depth+d-.004*u*u)
        part.seam('web', [at(0, z, d) for z, d in [(b-6, 0), (b+20, 3),
                           (b+23, depth-9), (b+17, depth), (b-5, depth+1)]], 3, width-22)
        part.pad('khaki', flap, 0, b*.46, width-7, b+24, -4, 5, 10, True)
        for s in (-1, 1):
            part.seam('web', [flap(s*u, v, 4.7) for u, v in
                               [(a-8, b+5), (a-8, 0), (a-13, -7), (0, -8)]], .9)
        part.pad('web', at, 0, -b*.35, 18, b, depth-3, depth+6, 3, True)
        part.buckle(at, 0, -b*.45, 24, 19, depth+6)
    else:
        for i in (-1, 1):
            part.seam('web', [at(x, b-5+i*2, depth*.68) for x in
                               (-.87*a, -.6*a, 0, .6*a, .87*a)], 1.7)
        part.seam('bronze', [at(-a+12, b-5, depth*.68), at(-a+8, b-4, depth*.92),
                             at(-a+10, b-16, depth+1), at(-a+14, b-12, depth+3),
                             at(-a+12, b-6, depth*.75)], 1.55)
        part.pad('web', at, -a+12, b-25, 7, 24, depth-2, depth+4, 3, True)


def torso():
    base = Pattern('Cuirass', 'Spine')
    belly = Pattern('Rank1', 'Spine')
    flanks = Pattern('Rank2', 'Spine')
    gorget = Pattern('Rank5', 'Spine')
    shell = Pattern('Rank5', 'Spine')
    # Wrinkled field blouse. The lower rows overlap the jacket hem in the source.
    form = [(1038, 168, 115), (1095, 181, 125), (1108, 175, 117), (1117, 189, 121),
            (1129, 179, 118), (1140, 186, 121), (1150, 179, 119), (1189, 181, 120),
            (1260, 194, 122), (1325, 202, 127), (1390, 215, 136), (1460, 228, 129),
            (1506, 236, 119), (1535, 228, 110), (1560, 193, 91), (1572, 136, 79),
            (1579, 88, 74), (1601, 66, 65)]
    base.loft('fatigue', [[((rx+2*sin(7*t+z*.12))*sp(sin(t), .85),
                           (ry+3*cos(6*t+z*.18))*sp(cos(t), .85),
                           z+3*sin(3*t+z*.05)) for t in angles(48)] for z, rx, ry in form])

    def back(x, z, d):
        return x, -137+41*(x/170)**2+.00034*(z-1380)**2-d, z
    def front(x, z, d):
        return x, 146-41*(x/175)**2-.00040*(z-1360)**2+d, z

    # Closely curved front and rear sleeves. Intermediate profile rows keep
    # their centres flush and let the webbing track the same contour.
    def carrier(at, outline):
        rows = []
        for z, a in outline:
            ring = [(x, 13) for x in range(-9, 10)]
            ring += [(9.7, 12), (10, 9), (10, -5), (9.6, -11)]
            ring += [(x, -13) for x in range(9, -10, -1)]
            ring += [(-9.6, -11), (-10, -5), (-10, 9), (-9.7, 12)]
            rows.append([at(x*a/10, z, d+.8*sin(.12*x*a+.1*z)) for x, d in ring])
        base.loft('fatigue', rows)
        for s in (-1, 1):
            base.seam('web', [at(s*(a-6), z, 12) for z, a in outline], 3.4)
            base.seam('khaki', [at(s*(a-12), z, 13) for z, a in outline], 1.3)
        for z, a in (outline[0], outline[-1]):
            base.seam('web', [at(i*a/10, z, 9) for i in range(-10, 11)], 3.8)

    carrier(back, [(1184, 141), (1195, 159), (1219, 166), (1310, 172), (1390, 179),
                   (1445, 170), (1505, 145), (1524, 118), (1530, 105)])
    carrier(front, [(1154, 141), (1161, 159), (1197, 167), (1265, 172), (1350, 179),
                    (1408, 174), (1452, 148), (1502, 115), (1514, 96)])

    for z, cols in [(1220, 8), (1263, 8), (1306, 8), (1349, 8), (1392, 8), (1435, 7)]:
        # PALS loops ease up between stitch lines, bending around the back.
        start = -cols*18
        base.seam('web', [back(start+9*i, z, 16+2.6*sin(i*pi/4)**2)
                          for i in range(4*cols+1)], 2.6, 24, (0, 0, 1))
        for i in range(cols+1):
            x = start+36*i
            base.seam('khaki', [back(x, z+j, 18.5) for j in (-11, 0, 11)], 1.15)

    # Open grip held by two stitched anchor tapes, with clearance underneath.
    base.seam('web', [back(x, z, d) for x, z, d in
                       [(-77, 1444, 17), (-73, 1491, 18), (-61, 1508, 29),
                        (-41, 1513, 34), (0, 1515, 35), (41, 1513, 34),
                        (61, 1508, 29), (73, 1491, 18), (77, 1444, 17)]], 4, 23, (1, 0, 0))
    base.seam('leather', [back(x, 1515-.001*x*x, 35) for x in (-42, -20, 0, 20, 42)],
              8, 26, (0, 0, 1))
    for side in (-1, 1):
        base.buckle(back, 74*side, 1468, 29, 22, 20)
        # Trapezius pad, continuous harness from the front to the back.
        route = [(105, 140, 1412), (121, 133, 1468), (139, 112, 1515),
                 (153, 85, 1553), (159, 46, 1571), (162, 0, 1579),
                 (161, -53, 1572), (146, -90, 1555), (135, -112, 1527),
                 (129, -126, 1490), (123, -135, 1440)]
        for mat, w, h, extra in [('khaki', 69, 10, 0), ('web', 44, 4, 10)]:
            base.seam(mat, [(side*x, y*(1+extra/140), z+extra*(1-abs(y)/147))
                            for x, y, z in route], h, w)
        for i in (-1, 1):
            base.seam('khaki', [(side*(x+i*17), y*1.10, z+14*(1-abs(y)/147))
                                for x, y, z in route], 1.3)
        base.buckle(plane(side*122, 147, 1465, .25*side, .39), 0, 0, 50, 40, 2)
        base.buckle(plane(side*128, -140, 1484, pi-.25*side, .34), 0, 0, 50, 25, 1)

        # Wrap to both plate edges. Keep the armpit clear at the rear.
        def flank(y, z, d):
            return side*(202+.125*(z-1290)-.0047*y*y+d), y, z
        base.pad('khaki', flank, 0, 1285, 226, 182, -21, 6, 24, True)
        for z in (1220, 1270, 1320, 1367):
            base.seam('web', [flank(i, z, 8) for i in range(-110, 111, 11)],
                      3.3, 25, (0, 0, 1))
            for y in (-83, 85):
                base.buckle(flank, y, z, 23, 29, 12)
        # Rank two adds floating side inserts that wrap around the lower plate corners.
        for k in (-1, 1):
            flanks.pad('sand_dark', flank, k*32, 1274, 64, 161, 6, 20, 12)
            flanks.pad('sand', flank, k*32, 1277, 54, 145, 17, 24, 11)
            for z in (1220, 1330):
                flanks.stud(flank, k*32, z, 24)
        for at in (front, back):
            flanks.relief('sand_dark', at, [(side*x, z) for x, z in
                            [(122, 1196), (159, 1209), (179, 1241), (182, 1345),
                             (167, 1359), (142, 1351), (131, 1318)]], 9, 23, 5)
            for z in (1232, 1320):
                flanks.stud(at, side*153, z, 23)

        # Upper wings and interlocking scales run along the outer edges of the
        # carrier. No extension into the lumbar area or out from the centre.
        for at in (front, back):
            outline = [(128, 1361), (174, 1360), (188, 1400), (169, 1473),
                       (137, 1510), (115, 1491), (120, 1440)]
            shell.relief('sand_dark', at, [(side*x, z) for x, z in outline], 3, 25, 6)
            for i in range(3):
                x = side*(154-i*7)
                shell.pad('sand_light', at, x, 1391+i*36, 44-i*4, 33, 22, 32, 7)
                shell.stud(at, x, 1391+i*36, 32, 3)

    def collar(a, f, d=0):
        lift = 65-32*cos(a)-11*cos(2*a)
        return ((140-19*f+d)*sin(a), (118-8*f+d)*cos(a)-8,
                1535+lift*f+3*sin(6*a+2*f))
    base.loft('fatigue', [[collar(a, i/8, 2.8*sin(1.7*i+a*4)) for a in angles(48)]
                          for i in range(9)])
    base.seam('web', [collar(a, 1) for a in angles(48)], 4.4, loop=True)
    for i in (0, 1, 2):
        base.seam('khaki', [collar(a, .23+i*.23, 2.4) for a in angles(48)], 1.65, loop=True)
    # Scalloped laminated neck guard, open below the chin and at the stock.
    for i in range(-3, 4):
        a = pi+i*.58
        def segment(u, v, d):
            x, y, z = collar(a+u/122, v/84, d)
            return x, y, z+v*.18
        gorget.pad('sand_dark', segment, 0, 47, 69, 81, -6, 9, 12)
        gorget.pad('sand', segment, 0, 54, 60, 59, 5, 14, 9)
        for u in (-19, 19):
            gorget.stud(segment, u, 40, 14)
    for s in (-1, 1):
        for at in (front, back):
            gorget.pad('sand', at, s*94, 1510, 51, 52, 4, 26, 10)
            gorget.stud(at, s*92, 1520, 26)

    pocket(base, plane(0, 154, 1452, lean=.09), 176, 88, 34)
    for x in (-48, 0, 48):
        base.pad('web', front, x, 1452, 22, 54, 39, 49, 5, True)
    for i in range(-2, 3):
        at = plane(i*64, 154-5*i*i, 1309-3*abs(i), i*.123)
        pocket(base, at, 60, 133, 53, True)
    pocket(base, plane(0, 145, 1188, lean=-.10), 215, 83, 60)
    # Rank five is a continuous ballistic yoke and interleaved anti-spall
    # battens on the rear sleeve. The centre tapers back into the cloth.
    for i in range(4):
        z = 1239+43*i
        shell.seam('sand_dark', [back(x, z, 17) for x in range(-138, 139, 23)],
                   5, 19, (0, 0, 1))
        shell.seam('sand', [back(x, z, 22) for x in range(-138, 139, 23)],
                   3, 13, (0, 0, 1))
        for x in (-110, 110):
            shell.stud(back, x, z, 25)
    # Rank 1. The waist shield slides underneath the low utility pouch.
    def abdomen(u, v, d):
        return u, 163-.0019*u*u+.34*(v-1122)+d, v
    belly.pad('web', abdomen, 0, 1127, 268, 107, -15, 8, 24, True)
    for i in (-1, 0, 1):
        x = i*84
        belly.pad('sand_dark', abdomen, x, 1120, 82, 83, 4, 17, 16, True)
        belly.pad('sand', abdomen, x, 1123, 73, 74, 13, 23, 14, True)
        for k in (-1, 1):
            belly.stud(abdomen, x+20*k, 1104, 23)
    # Woven keepers and elastic cord under load on the back of the carrier.
    for side in (-1, 1):
        base.seam('web', [back(side*x,z,d) for x,z,d in
                  [(128,1448,14),(137,1401,23),(145,1329,16),(143,1263,19),
                   (141,1219,23),(131,1192,15)]], 3.4, 19)
        for z in (1232, 1387):
            base.buckle(back,side*137,z,27,19,23)
        base.seam('strap', [back(side*x,z,d) for x,z,d in
                 [(113,1396,17),(98,1368,24),(130,1342,24),(94,1322,24),
                  (123,1293,24),(96,1263,24),(116,1233,21),(123,1216,17)]], 2.8)
        shell.pad('sand_dark', front, side*51, 1455, 96, 78, 42, 54, 15, True)
        shell.pad('sand', front, side*52, 1455, 85, 67, 50, 59, 12, True)
        shell.stud(front, side*81, 1464, 59)
    shell.pad('dark', front, 0, 1456, 55, 55, 53, 65, 12)
    shell.buckle(front, 0, 1456, 36, 29, 66)
    # Keep the new flush rear grille below 180 mm from the spine axis.
    shell.pad('sand_dark', back, 0, 1343, 161, 161, 17, 32, 24, True)
    shell.pad('sand', back, 0, 1343, 151, 152, 28, 36, 20, True)
    shell.pad('dark', back, 0, 1343, 124, 114, 34, 38, 13)
    for i in range(-3,4):
        shell.pad('edge', back, 0, 1343+i*14, 111, 9, 36, 42, 3)
    for x in (-62,62):
        for z in (1282,1404):
            shell.stud(back, x, z, 36)
    return base, belly, flanks, gorget, shell


def apron():
    belt = Pattern('Lowerbody', 'Pelvis')
    # Original belt and hardware stay. Each half overlaps the pelvic shield,
    # flexing with its own thigh to clear the knee when the operator crouches.
    yield belt
    for s, suffix in [(-1, 'L'), (1, 'R')]:
        pocket(belt, plane(s*190, 6, 1034, s*1.52), 112, 137, 60)
        panel = Pattern('Lowerbody', 'Thigh'+suffix)
        def flap(u, v, d):
            return s*(u+.04*(1030-v)), 168+.052*(1030-v)-.0018*(u-61)**2+d, v
        shape = [(4, 1038), (87, 1040), (109, 1018), (106, 942),
                 (82, 909), (35, 890), (8, 910)]
        panel.relief('khaki', flap, shape, -29, 6, 9, True)
        panel.seam('web', [flap(u, v, 3) for u, v in shape], 3, loop=True)
        for x in (24, 76):
            panel.pad('web', flap, x, 1014, 21, 54, 2, 10, 4, True)
            panel.buckle(flap, x, 1016, 24, 19, 10)
        yield panel
        # Keep the lateral rail for all five medical inserts. Front and
        # posterolateral lames stop above the knee joint.
        thigh = Pattern('ThighGuard', 'Thigh'+suffix)
        def scale(u, z, d):
            return s*(151+u-.082*(z-796)), 169-.25*u-.003*u*u+.035*(z-796)+d, z
        thigh.pad('dark', scale, 0, 798, 146, 202, -31, 16, 23)
        for j in range(3):
            z = 735+j*62
            thigh.pad('sand', scale, 0, z, 133, 60, 10, 26, 12)
            thigh.pad('sand_light', scale, 0, z, 74, 41, 22, 31, 9)
            for x in (-52, 52):
                thigh.stud(scale, x, z, 26)
        rear = plane(s*178, -101, 800, s*2.7, .07)
        thigh.pad('web', rear, 0, 0, 110, 192, -39, 8, 18, True)
        for j in (-1, 0, 1):
            thigh.pad('sand_dark', rear, 0, j*55, 96, 52, 3, 17, 10)
            thigh.pad('sand', rear, 0, j*55, 81, 41, 12, 21, 9)
        yield thigh


def sleeves():
    for s, suffix in [(-1, 'L'), (1, 'R')]:
        # Overlapping side leaves bridge the original hard shoulder and biceps.
        # The elbow cup lies behind the hinge, outside the stock contact area.
        upper = Pattern('Rank3', 'Upper'+suffix)
        def band(u, v, d):
            a = u/88
            x = 308-.21*(v-1400)+(87+d)*cos(a)
            return s*x, -6+(86+d)*sin(a), v+6*cos(2*a)
        upper.pad('web', band, 0, 1400, 218, 112, -15, 2, 20, True)
        for i in range(-1, 2):
            upper.pad('sand', band, 68*i, 1400, 67, 94, -4, 10, 12)
            upper.pad('sand_dark', band, 68*i, 1403, 54, 53, 7, 14, 8)
            for z in (1364, 1435):
                upper.stud(band, 68*i, z, 10)
        yield upper

        elbow = Pattern('Rank4', 'Lower'+suffix)
        def cap(u, v, d):
            a = u/72
            x = 346-.3*v+(68+d)*sin(a)
            return s*x, -9-(69+d)*cos(a), 1239+v
        elbow.pad('rubber', cap, 0, 0, 182, 98, -19, 3, 19, True)
        elbow.pad('sand_dark', cap, 0, 1, 168, 89, -4, 9, 17)
        elbow.pad('sand_light', cap, 0, 1, 107, 73, 4, 16, 16)
        for i in (-1, 0, 1):
            elbow.pad('edge', cap, 0, i*15, 79, 10, 14, 20, 4)
        for u in (-69, 69):
            elbow.stud(cap, u, 0, 10, 5)
        yield elbow


def draft():
    from uniform import draft_uniform
    return (*cover(), *face(), *torso(), *apron(), *sleeves(), *draft_uniform())
