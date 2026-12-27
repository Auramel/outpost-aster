"""Helmet fittings for KZ-05. Bind space is in millimetres, forward is +Y."""
from math import cos, sin, pi, sqrt
from barkhan import angles, plane


def _turned(piece, mat, at, profile, n=20, closed=False):
    # A closed radial section makes a real aperture around recessed glass.
    rim = [(cos(t), sin(t)) for t in angles(n)]
    piece.loft(mat, [[at(r*x, r*z, d) for x, z in rim] for d, r in profile], loop=closed)


def _lamp(head):
    # One physical left-rail torch on the Helmet group. L remains the single
    # camera light. The lamp lens alone uses 'visor'.
    barrel = plane(-126, 0, 1797)
    rail = plane(-104, 13, 1796, -pi/2)
    head.pad('black', rail, 0, 0, 55, 24, -10, 15, 5)
    head.pad('metal', rail, 0, 0, 45, 28, 4, 17, 4)
    for y in (-7, 32):
        head.stud(rail, y-13, -11, 16, 3.2)
        _turned(head, 'dark', barrel, [(y-5, 14), (y-3, 16.3), (y+3, 16.3), (y+5, 14)])
    _turned(head, 'sand_dark', barrel, [(-42, 11), (-39, 13.5), (46, 13.5),
                                        (56, 17), (63, 17), (66, 15)])
    _turned(head, 'rubber', barrel, [(-49, 8), (-47, 10), (-45, 10), (-40, 13)])
    _turned(head, 'metal', barrel, [(-42, 13), (-40, 14.5), (-32, 14.5), (-31, 13)])
    head.pad('black', rail, 0, 1, 23, 12, 31, 36, 4)
    for u in (-6, 0, 6):
        head.pad('rubber', rail, u, 1, 3.4, 8, 35, 37, 1.2)
    for y in (54, 60):
        _turned(head, 'edge', barrel, [(y-2, 15), (y-1, 18), (y+1, 18), (y+2, 16)])
    _turned(head, 'black', barrel, [(64, 15), (67, 19.5), (80, 19.5), (82, 18),
                                    (82, 15.8), (80, 15.1), (64, 14)], 28, True)
    _turned(head, 'steel', barrel, [(65, 14.2), (78, 16.2), (79, 15),
                                    (75, 12.7), (69, 11.6)], 28, True)
    _turned(head, 'visor', barrel, [(65, 10), (69, 12), (74, 13.5), (75, 10),
                                    (75.6, 6)], 28)
    for t in angles(10):
        # Low axial flutes on the scalloped grip.
        def ridge(u, v, d):
            return -126+(18.4+d)*sin(t)+u*cos(t), 73+v, 1797+(18.4+d)*cos(t)-u*sin(t)
        head.pad('dark', ridge, 0, 0, 4.5, 11, -1, 2.4, 1.2)


def _cover(head):
    # The brow net clears the rails. Crown tapes overlap its selvage.
    for sign in (-1, 1):
        def net(u, v, d):
            a = .29+.85*u+.042*v
            t = .392+.09*sin(pi*u)+(.405-.08*u)*v
            # Match the irregular cut of the fabric crown in cover().
            edge = max(1756., 1750+30*cos(a)+6*cos(2*a))
            rise = (edge-1750)/122
            f = (t-rise)/(pi/2-.012-rise)
            r = (1+.011*sin(9*sign*a+3*f)+.006*sin(23*sign*a+7*f))*cos(t)
            return sign*(107.3+d)*r*sin(a), 5+(120.3+d)*r*cos(a), 1750+(123.3+d)*sin(t)

        # Diamond weave clipped at the stitched edge. A shallow rectangular
        # cross section keeps the thread visible from grazing angles.
        for direction in (-1, 1):
            for i in range(-4, 11):
                start, stop = max(0, -i), min(4, 10-i)
                if start >= stop:
                    continue
                rows = []
                for j in range(start, stop+1):
                    u = (i+j)/10
                    v = j/4 if direction > 0 else 1-j/4
                    h = .46*direction*(-1)**j
                    rows.append([net(u+du, v, h+dd) for du, dd in
                                 [(-.011, -.46), (.011, -.46), (.011, .46), (-.011, .46)]])
                head.loft('web', rows, False)
        corners = [(0, 0), (1, 0), (1, 1), (0, 1)]
        border = []
        for i, (x, y) in enumerate(corners):
            a, b = corners[i-1]
            n = 10 if y == b else 5
            border.extend(net(a+(x-a)*j/n, b+(y-b)*j/n, .2) for j in range(n))
        head.seam('khaki', border, 1.75, loop=True)

        def crown(u, v, d):
            # One longitudinal tape each side of the crown centreline.
            x = sign*(39+u+10*sin(v*1.6))
            yz = sqrt(1-(x/(109+d))**2)
            return x, 5+(122+d)*yz*cos(v), 1750+(125+d)*yz*sin(v)
        head.loft('web', [[crown(u, .55+.102*i, d)
                           for u, d in [(-10,-5), (10,-5), (10,.6), (9,2.1),
                                        (0,2.4), (-9,2.1), (-10,.6)]] for i in range(23)])
        for u in (-7.7, 7.7):
            head.seam('khaki', [crown(u, .55+.102*i, 2) for i in range(23)], .83)


def _comms(head):
    # Pivoting fork behind the microphone. The lamp occupies the upper
    # section on the left, while both lower forks follow the ear cups.
    for s in (-1, 1):
        pivot = plane(s*121, -17, 1735, s*pi/2, .08)
        head.seam('metal', [(s*x,y,z) for x,y,z in
                            [(100,-33,1780), (111,-32,1774), (121,-29,1759),
                             (129,-23,1744), (130,-17,1736)]], 4.4, 15, (0,1,0))
        _turned(head, 'black', pivot, [(1,10), (7,13), (12,13), (14,11)])
        _turned(head, 'edge', pivot, [(12,9), (15,9), (16,8)])
        head.stud(pivot, 0, 0, 16, 4)
        head.seam('sand_dark', [(s*x,y,z) for x,y,z in
                                [(129,-43,1713), (131,-40,1722), (132,-28,1730),
                                 (131,-17,1734), (131,-5,1728), (130,9,1719),
                                 (128,12,1710)]], 3.2)


def _faceplate(mask):
    # The continuous outer visor wraps around the inner lens. Its upper
    # gasket rolls under the brow, then behind both ears.
    def wrap(a, f, d):
        k = sin(a)
        z = 1718 + (65-14*k*k)*f
        r = d+8*f*k*k
        return (105+r)*k, 6+(130+r-2*(2*f-1)**2)*cos(a), z
    arcs = [1.435*i/22 for i in range(-22, 23)]
    mask.loft('smoke', [[wrap(a, f, d) for f,d in
                         [(0,-9), (0,0), (.04,1), (.31,1), (.62,1),
                          (.95,1), (1,0), (1,-9), (.55,-9)]]
                        for a in arcs])
    mask.loft('rubber', [[wrap(a, f, d) for f,d in
                          [(.95,-16), (.94,-2), (.95,3), (1,4),
                           (1.07,2), (1.11,-16)]] for a in arcs])
    mask.loft('metal', [[wrap(a, f, d) for f,d in
                         [(.985,-4), (.985,4), (1,6), (1.04,6),
                          (1.08,4), (1.12,-6), (1.11,-14)]] for a in arcs],
              False)

    # The chin and both cheeks share a continuous rubber bellows. Its folded
    # underside stretches down and in to the neck seal under the hard plates.
    def jaw(u, z, d):
        t = max(0, abs(u)-34)
        side = -1 if u < 0 else 1
        x = min(34, abs(u)) + t - .0032*t*t
        y = 139 - .42*t - .0047*t*t
        taper = max(0, 1670-z)/46
        return (side*(x*(1-.055*taper)+d*x/108),
                y*(1-.024*taper)+d*y/139, z)
    steps = [-34-6*k for k in range(20,0,-1)]+[-34,-20,0,20,34]
    steps += [34+6*k for k in range(1,21)]
    rows = []
    for u in steps:
        q = max(0, abs(u)-34)/120
        h = 1624+23*q
        rows.append([jaw(u, h+z, d) for z,d in
                     [(10,-44), (-3,-34), (-4,-9), (0,0), (8,1),
                      (67,0), (104-23*q,0), (104-23*q,-16), (58,-34)]])
    mask.loft('rubber', rows)

    # Central replaceable filter cassette and split grille. Backing plates
    # project no farther than the nose, leaving room below the sight line.
    nose = plane(0, 139, 1676)
    mask.relief('sand_dark', nose,
                [(-36,-44), (-30,-52), (30,-52), (36,-44), (36,48),
                 (31,53), (-31,53), (-36,48)], -8, 6, 3)
    mask.pad('dark', nose, 0, -1, 61, 95, 4, 8, 9)
    mask.relief('sand', nose,
                [(-28,-33), (-25,-42), (-17,-46), (17,-46), (25,-42), (28,-33),
                 (28,40), (22,45), (-22,45), (-28,40)], 6, 11, 2)
    for x in (-19, 19):
        for v in (-37, 36):
            mask.stud(nose, x, v, 11, 4)
    mask.pad('black', nose, 0, -2, 33, 59, 10, 12, 3)
    for z in (-25, -19, 11, 17, 23):
        mask.pad('metal', nose, 0, z, 27, 2.8, 11, 14, 1)
    mask.pad('sand_dark', nose, 0, -4, 30, 22, 11, 15, 2)
    mask.pad('sand', nose, 0, 3, 32, 9, 14, 18, 1.5)
    mask.pad('edge', nose, 0, 34, 18, 9, 10, 14, 1.5)
    # Exhaust exits downwards under the skirt, away from the visor.
    floor = plane(0, 118, 1621, 0, -pi/2)
    mask.pad('black', floor, 0, 0, 49, 18, -5, 3, 5)
    for x in range(-16, 17, 8):
        mask.pad('metal', floor, x, 0, 3, 15, 1, 4, 1.2)

    for sign in (-1, 1):
        # Shared crease where the folded cheek meets the flat air inlet.
        # The stepped top edge narrows the visor towards the temples.
        def cheek(u, v, d):
            return jaw(sign*(34+u), 1680+v, d)
        shell = [(0,-49), (6,-54), (47,-49), (96,-39), (110,-32), (121,-16),
                 (124,8), (119,43), (110,61), (94,73), (69,75), (33,73), (17,69),
                 (11,65), (3,47)]
        mask.relief('sand', cheek, shell, -9, 5, 3, True)
        mask.seam('rubber', [cheek(u,v,-.1) for u,v in
                             [(2,42), (10,65), (33,73), (69,75), (94,73),
                              (110,61), (119,43)]], 3.2)
        # Trapezoidal expansion cover on a recessed, ventilated gasket.
        shield = [(10,-36), (16,-44), (31,-43), (77,-34), (86,-30), (90,-21),
                  (93,2), (78,16), (54,25), (30,14), (21,5)]
        mask.relief('black', cheek, shield, 3, 8, 2)
        mask.relief('sand_dark', cheek, [(50+(x-50)*.966, z*.954) for x,z in shield],
                    6, 11, 2, True)
        mask.relief('sand', cheek, [(50+(x-50)*.913, z*.896) for x,z in shield],
                    9, 13, 1.6, True)
        for u,v in [(17,-36), (51,23)]:
            mask.pad('edge', cheek, u, v, 14, 14, 3, 14, 6)
            mask.stud(cheek, u, v, 14, 4.1)
        # Stamped slide and catch. The vent sits aft, behind the cover.
        mask.pad('sand_light', cheek, 51, 15, 18, 5, 12, 15, 1)
        mask.pad('dark', cheek, 83, -7, 23, 24, 4, 14, 3)
        mask.pad('sand_dark', cheek, 83, -7, 21, 21, 13, 17, 2)
        mask.pad('sand', cheek, 90, -7, 11, 18, 15, 19, 2)
        mask.pad('rubber', cheek, 106, -3, 15, 40, 4, 7, 5)
        for v in range(-17, 12, 7):
            mask.pad('edge', cheek, 106, v, 13, 3, 6, 9, 1)
        mask.stud(cheek, 102, 52, 5, 3.1)
        mask.stud(cheek, 109, -27, 5, 3.1)
        # A short plug connects the internal throat mic to the left cup.
        if sign < 0:
            mask.seam('black', [(-119, -4, 1696), (-122, 8, 1689),
                                (-121, 21, 1685), (-114, 29, 1683),
                                (-105, 35, 1683)], 3.8)


def refine_helmet(head):
    _lamp(head)
    _cover(head)
    _comms(head)
    _faceplate(head)
