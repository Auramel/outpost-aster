"""KZ-05 pattern in bind-space millimetres. +Y looks forward, +Z is up.
Each island belongs to one display mesh and one joint. No Blender state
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
    # Compression lining stops inside the faceplate.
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
    return head


def hood():
    lining = Pattern('Helmet', 'Head')
    lining.fit = 'hood'
    profile = [(1593, 59, 58, 10), (1607, 63, 64, 13), (1620, 68, 75, 15),
               (1631, 69, 84, 15), (1644, 73, 89, 15), (1660, 76, 91, 16),
               (1677, 81, 95, 14), (1694, 84, 100, 11), (1705, 86, 102, 9),
               (1715, 86, 105, 8), (1732, 87, 107, 6), (1758, 87, 106, 6)]
    def fold(z, rx, ry, oy, a):
        nose = max(0, 1-abs(sin(a))*2.2)**2*max(0, cos(a))*max(0, 1-abs(1710-z)/45)
        return rx*sin(a), oy+ry*cos(a)+11*nose, z
    lining.loft('rubber', [[fold(*row, a) for a in angles(48)] for row in profile])
    return lining


def pocket(part, at, width, height, depth, magazine=False):
    # Bellows, folded side seam, draw tab and zipper pull on the service pouches.
    a, b = width/2, height/2
    # Round off the corners at the seams. A full pocket bulges between
    # the keepers and puckers diagonally under each point of tension.
    phase = sum(at(0,0,0))*.033
    tight = magazine or a < 40
    def shell(t, f, k, height, extra=0):
        x = sp(sin(t), .59 if magazine else .69)
        y = sp(cos(t), .61 if magazine else .73)
        u = a*k*x
        z = b*f
        drape = sin(4*t+phase+z*.072)+.63*cos(7*t+z*.12)
        scale = .95 if tight else 2.3
        pull = max(0, 1-abs(abs(x)-.76)*6)
        d = depth*(.40+.6*y*height)+scale*drape
        if not tight:
            d += (1-x*x)*(7-4*f*f)-4.5*pull
            d -= 5*sin(.096*u+phase+.84*f)**6*abs(f)
            u += 1.8*cos(.12*z+phase+2*t)
            z += 5.2*x*x + 1.6*x
        return at(u+extra*sin(t), z+scale*sin(t*4+.05*z), d+extra*cos(t))
    crosscuts = [(-1.,.67,.43),(-.94,.85,.77),(-.81,.96,.96),
                 (-.58,1,1),(-.42,.97,1),(-.25,.98,.95),(-.12,.96,.99),
                 (.08,1,1),(.41,.96,.98),(.64,.99,.95),(.80,.95,.90),
                 (.93,.82,.72),(1,.67,.40)]
    part.loft('fatigue',[[shell(t,*section) for t in angles(24 if tight else 32)]
                         for section in crosscuts])
    for side in (-1, 1):
        part.seam('web',[shell(side*1.27,*section,1) for section in crosscuts],2.)
    if not tight:
        # Welt, twin zip tracks and a loop of pull cord seated in the gusset.
        for f,k,h,r,mat in [(-.81,.96,.96,2.1,'web'),(.80,.95,.9,1.3,'khaki')]:
            part.seam(mat,[shell(t,f,k,h,1) for t in angles(32)],r,loop=True)
        for t in (1.45,1.59):
            part.seam('web',[shell(t,*section,1) for section in crosscuts[4:]]+
                      [at(u*a*.69,b+1.6,depth*(.4+.12*cos(t*10))) for u in (.6,0,-.6)]+
                      [shell(-t,*section,1) for section in crosscuts[:3:-1]],1.8)
        part.seam('bronze',[shell(-1.54,*crosscuts[8],1),shell(-1.54,*crosscuts[8],9),
                             shell(-1.53,*crosscuts[7],14),shell(-1.54,*crosscuts[7],2)],2.)
        part.seam('web',[shell(-1.50,*crosscuts[i],ex)
                         for i,ex in [(7,9),(6,15),(4,16),(2,19)]],2.,9,(0,1,0))
    if magazine:
        part.pad('metal', at, 0, b+1, width-13, 33, 1, depth-6, 5)
        part.pad('dark', at, 0, b+15, width-9, 9, 0, depth-4, 2)
        def flap(u, v, d):
            return at(u*(1+.0026*v), v+.006*u*u+.6*sin(phase+.12*v),
                      depth+d-.008*u*u+1.3*sin(phase+.08*v)+2.5*cos(.05*u+.6))
        part.seam('web', [at(0, z, d) for z, d in [(b-6, 0), (b+20, 3),
                           (b+23, depth-9), (b+17, depth), (b-5, depth+1)]], 3, width-22)
        leaf = [(sp(cos(t),.56)*(a-4),b*.45+sp(sin(t),.69)*(b*.54+8)) for t in angles(18)]
        part.relief('fatigue',flap,leaf,-5,6,6,True)
        for s in (-1, 1):
            part.seam('web', [flap(s*u, v, 4.7) for u, v in
                               [(a-8, b+5), (a-8, 0), (a-13, -7), (0, -8)]], .9)
        part.seam('web',[at(0,z,depth+d) for z,d in [(-b+4,-13),(-b+15,2),
                           (-b*.39,6),(-16,7),(0,9),(5,5)]],2.7,17)
        part.buckle(at, 0, -b*.45, 24, 19, depth+6)
    elif tight:
        for i in (-1, 1):
            part.seam('web', [at(x, b-5+i*2, depth*.68) for x in
                               (-.87*a, -.6*a, 0, .6*a, .87*a)], 1.7)
        part.seam('bronze', [at(-a+12, b-5, depth*.68), at(-a+8, b-4, depth*.92),
                             at(-a+10, b-16, depth+1), at(-a+14, b-12, depth+3),
                             at(-a+12, b-6, depth*.75)], 1.55)
        part.pad('web', at, -a+12, b-25, 7, 24, depth-2, depth+4, 3, True)


def torso():
    # Deform the shirt and harness independently of rigid plates and pockets.
    shirt = Pattern('Cuirass', 'Spine')
    straps = Pattern('Cuirass', 'Chest')
    collar_cloth = Pattern('Cuirass', 'Chest')
    shirt.fit, straps.fit, collar_cloth.fit = 'shirt', 'straps', 'collar'
    base = Pattern('Cuirass', 'Chest')
    # Wrinkled field blouse. The lower rows overlap the jacket hem in the source.
    form = [(1038, 168, 115), (1095, 181, 125), (1108, 175, 117), (1117, 189, 121),
            (1129, 179, 118), (1140, 186, 121), (1150, 179, 119), (1189, 181, 120),
            (1260, 194, 122), (1325, 202, 127), (1390, 215, 136), (1460, 228, 129),
            (1506, 236, 119), (1535, 228, 110), (1560, 193, 91), (1572, 136, 79),
            (1579, 88, 74), (1601, 66, 65)]
    shirt.loft('fatigue', [[((rx+2*sin(7*t+z*.12))*sp(sin(t), .85),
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
            straps.seam(mat, [(side*x, y*(1+extra/140), z+extra*(1-abs(y)/147))
                            for x, y, z in route], h, w)
        for i in (-1, 1):
            straps.seam('khaki', [(side*(x+i*17), y*1.10, z+14*(1-abs(y)/147))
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

    def collar(a, f, d=0):
        lift = 65-32*cos(a)-11*cos(2*a)
        return ((140-19*f+d)*sin(a), (118-8*f+d)*cos(a)-8,
                1535+lift*f+3*sin(6*a+2*f))
    collar_cloth.loft('fatigue', [[collar(a, i/8, 2.8*sin(1.7*i+a*4)) for a in angles(48)]
                          for i in range(9)])
    collar_cloth.seam('web', [collar(a, 1) for a in angles(48)], 4.4, loop=True)
    for i in (0, 1, 2):
        collar_cloth.seam('khaki', [collar(a, .23+i*.23, 2.4) for a in angles(48)], 1.65, loop=True)

    # Centre three long pockets, with two offset fast-release utility pouches.
    for i in (-1, 0, 1):
        pocket(base, plane(67*i, 151-5*i*i, 1309+3*i, i*.145, .025*i),
               65, 144-5*i, 53+2*i, True)
    for side in (-1, 1):
        at = plane(side*138, 132, 1304+side*7, side*.37)
        pocket(base, at, 64, 106, 52)
        base.pad('khaki',at,0,29,59,46,46,55,7,True)
        base.seam('web', [at(0,z,d) for z,d in [(51,9),(56,36),(49,55),
                            (22,58),(-5,58),(-34,55)]], 2.6, 24)
        base.buckle(at,0,4,29,23,60)
        base.pad('dark',at,0,4,22,18,61,67,4,True)
        for x in (-7,0,7):
            base.pad('edge',at,x,4,2,12,65,68,1)
    # A softly folded lower pocket with reinforced corners and compression tape.
    def lower(u,v,d):
        return u,143+d-.00119*u*u+.13*v,1174+v+.00045*u*u-.095*d
    pocket(base, lower, 245, 105, 61)
    for side in (-1,1):
        def keeper(z,d,x=0):
            return lower(side*(84+.095*z+x),z,d)
        edge = [(-48,16),(-41,45),(-30,56),(-6,59),(13,58),(32,56),(47,36),(51,11)]
        base.seam('web',[keeper(z,d) for z,d in edge],2.8,19)
        base.seam('khaki',[keeper(z,d+2,7) for z,d in edge],1.2)
    # The two courses of webbing carry the upper pocket.
    for z in (1424, 1462):
        base.seam('web',[front(i*9,z,16+2*sin(pi*i/4)**2) for i in range(-10,11)],
                  2.5,23,(0,0,1))
        for x in range(-72,73,36):
            base.seam('khaki',[front(x,z+k,19) for k in (-10,0,10)],1.)
    def admin(u,v,d):
        return u,154-.00145*u*u+d-.1*v,1451+v+.1*d-.05*u
    pocket(base,admin,182,89,47)
    for x in (-72,72):
        base.seam('web', [admin(x,z,d) for z,d in [(41,18),(38,41),(11,50),
                           (-20,50),(-39,38)]],2.2,19)
        base.buckle(admin,x,-5,20,19,51)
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
    return base, shirt, straps, collar_cloth


def apron():
    belt = Pattern('Lowerbody', 'Pelvis')
    # Each padded leaf hangs from the belt and flexes with its own thigh.
    # This leaves room for the knee as the operator crouches.
    def lumbar(u,v,d):
        return u,-153+.0021*u*u-d,1039+v-.038*u
    pocket(belt,lumbar,176,93,43)
    for x in (-52,52):
        belt.seam('web',[lumbar(x,z,d) for z,d in [(-40,11),(-34,29),(-19,42),
                       (-6,46),(12,43),(26,39),(40,26),(47,7)]],2.6,17)
    yield belt
    for s, suffix in [(-1, 'L'), (1, 'R')]:
        pocket(belt, plane(s*190, 6, 1034, s*1.52), 112, 137, 60)
        panel = Pattern('Lowerbody', 'Thigh'+suffix)
        def flap(u, v, d):
            return s*(u+.10*(1030-v)), 157+.069*(1030-v)-.0039*(u-46)**2+d+2.7*cos(.10*v+.044*u), v+s*(u*.078-4)
        shape = [(56+sp(cos(t),.63)*(50+5*sin(t)),966+77*sp(sin(t),.6)+8*cos(t))
                 for t in angles(28)]
        panel.relief('fatigue', flap, shape, -29, 6, 9, True)
        panel.seam('web', [flap(u, v, 3) for u, v in shape], 3, loop=True)
        panel.seam('khaki',[flap(56+(u-56)*.89,966+(v-966)*.91,6) for u,v in shape],1.3,loop=True)
        for x in (24, 76):
            panel.pad('web', flap, x, 1014, 21, 54, 2, 10, 4, True)
            panel.buckle(flap, x, 1016, 24, 19, 10)
        yield panel


def sleeves():
    for s, suffix in [(-1, 'L'), (1, 'R')]:
        # A soft binding around a dished shoulder. The inner hem rises at
        # the neck, while the outer sleeve hangs over the upper arm.
        forearm = Pattern('LeftSleeve' if s < 0 else 'Arms', 'Lower'+suffix)
        upper = Pattern('Cuirass', 'Upper'+suffix)
        def dome(t,f,d=0):
            r = sin(f*1.66)
            lift = (1-cos(t))*.5
            z = 1464+130*cos(f*1.66)+f*(35*lift+7*sin(2*t))
            x = 278+23*f*f+(112+d)*r*cos(t)
            return s*x, -2+(115+d)*r*sin(t), z+d*cos(f*1.66)
        profile = [(i/13, 1.4*sin(i*1.77)) for i in range(1,14)]
        profile += [(1.025,-3),(1.025,-11),(.99,-16),(.74,-16),(.42,-17),(.11,-17)]
        upper.loft('fatigue',[[dome(t,f,d) for t in angles(40)] for f,d in profile])
        for f,d,r,mat in [(1.016,-3,4.5,'web'),(.958,1,1.3,'khaki'),(.922,1,1.1,'khaki')]:
            upper.seam(mat,[dome(t,f,d) for t in angles(48)],r,loop=True)
        for t in (-1.12,1.12):
            upper.seam('web',[dome(t+.18*sin(i*.27),i/14,1.6) for i in range(2,15)],2.1)
        def band(u, v, d):
            a = u/88
            r = 91+d-.0015*(v-1400)**2
            x = 308-.21*(v-1400)+r*cos(a)
            return s*x,-6+r*sin(a),v+6*cos(2*a)
        leaf = [(sp(cos(t),.8)*(121+15*sin(t)), 1406+sp(sin(t),.9)*83) for t in angles(32)]
        upper.relief('web',band,leaf,-18,3,10,True)
        upper.relief('fatigue',band,[(x*.94,1406+(v-1406)*.92) for x,v in leaf],-1,10,9,True)
        upper.seam('khaki',[band(x*.89,1406+(v-1406)*.87,10) for x,v in leaf],2,loop=True)
        upper.seam('web',[band(x,1378+.07*x,11) for x in range(-95,96,10)],2.8,24,(0,0,1))
        upper.buckle(band,-45,1375,31,26,14)
        # Sew the tape into the inside of the biceps guard.
        upper.seam('web',[band(x,1378+6*cos(x/58),-2) for x in range(78,479,10)],3.5,26,(0,0,1))
        yield upper

        # A soft oval inlet overlaps the glove when the wrist turns. Keep the
        # lower lip on the forearm to preserve its volume through pronation.
        def wrist(t, h, depth, rib=0.):
            a = t-.84
            c, k = cos(a), sin(a)
            ripple = .94*sin(3*t+.055*h) + .64*cos(7*t-.08*h)
            r = depth + ripple + rib*cos(20*t)
            x, y = sp(c,.92)*(r+2), sp(k,.93)*(r-2)
            dx, dy = .667*x-.745*y, .745*x+.667*y
            return (s*(422-.30*h+dx), 32-.18*h+dy,
                    1010+h+.048*dx+.024*dy+1.6*sin(t*2+.032*h))

        knit = [(-12,33),(-10,37),(-7,39),(-3,39.6),(1,39),(5,40.5),
                (9,41),(17,42),(21,40)]
        forearm.loft('clothlight',[[wrist(t,h,r,.83) for t in angles(60)] for h,r in knit])
        forearm.seam('leather',[wrist(t,-7,39.6) for t in angles(36)],1.9,loop=True)

        # The bias-cut sleeve flares behind its cinch. Vary fold heights and
        # radii independently so the compression ridges taper into the seam.
        def gaiter(t,v,d):
            r = 59+.145*v-.00052*v*v+d
            r += 1.7*cos(4*t+.13*v)+1.2*sin(7*t-.09*v)
            f = max(0.,min(1.,(-v-17)/49))
            h = v+110
            a = t-.84
            r += f*(1.9*sin(5*t+.115*v)+1.05*cos(3*t-.09*v)+1.7*cos(2*a))
            y = (r+3-2*f)*sin(t)
            drape = 3*cos(t*2+.05*v) + f*(3.3*sin(t+.04*h)+1.4*cos(t*3-.056*h))
            return s*(390-.31*v+r*cos(t)),10-.19*v+y,1120+v+drape
        rows = [(-110,-1),(-106,5),(-101,7),(-94,5),(-90,4),(-86,7),
                (-82,10),(-78,10),(-75,6),(-71,3),(-68,5),(-64,8),(-59,7),
                (-54,1),(-49,2),(-44,6),(-36,4),(-22,1),(-14,-1),(-5,3),
                (8,4),(24,1),(32,4),(42,0),(50,1),(61,5),(72,2),(78,-5)]
        forearm.loft('fatigue',[[gaiter(t,v,d) for t in angles(32)] for v,d in rows])
        for t in (1.42, 4.65):
            forearm.seam('web',[gaiter(t+.04*sin(.08*v),v,d+.25)
                                for v,d in rows[5:20]],1.45)
        # Turned tape edges and the folded return are built on the same oval.
        cinch = [(1,37),(1,43),(3,45),(8,46),(15,47),(19,46),(20,44),(20,39)]
        forearm.loft('web',[[wrist(t,h,r) for t in angles(36)] for h,r in cinch])
        for h,r in [(4,45.1),(16,47)]:
            forearm.seam('khaki',[wrist(t,h,r) for t in angles(36)],1.05,loop=True)
        for t in (1.54,4.41):
            forearm.seam('khaki',[wrist(t+.043*sin(h*.16),h,r) for h,r in
                          [(0,40),(3,46),(6,47),(12,48),(17,48),(22,46),(25,41)]],
                          1.95,12,(0,1,0) if abs(cos(t))>.7 else (1,0,0))
        yield forearm


def draft():
    from uniform import draft_uniform
    from helmet_kit import refine_helmet
    head = cover()
    refine_helmet(head)
    return (head, hood(), *torso(), *apron(), *sleeves(), *draft_uniform())
