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
    # A rigid shell with a high ear cut. The rear edge meets the unit stamp.
    def dome(a, f, d=0):
        edge = 1756+20*max(0., cos(a))**2+11*max(0., -cos(a))**4
        start = (edge-1750)/122
        t = start+(pi/2-.012-start)*f
        return (106+d)*cos(t)*sin(a), 5+(119+d)*cos(t)*cos(a), 1750+(122+d)*sin(t)

    brim = angles(64)
    head.loft('sand', [[dome(a, k/20) for a in brim] for k in range(21)])
    exposed = [i*.095 for i in range(-22,23)]
    head.seam('rubber', [dome(a, 0) for a in exposed], 3.2)
    head.seam('sand_dark', [dome(a, .027, 1) for a in exposed], 2.4)
    # Painted ribs and recessed channels above the side rails.
    for sign in (-1, 1):
        def flank(u, v, d):
            return dome(sign*u/100, v/160, d)
        for start, end, mat in [(48, 127, 'sand'), (136, 203, 'sand_dark')]:
            panel = [(start, 35), (start+7, 23), (end-8, 23), (end, 33),
                     (end, 84), (end-13, 104), (start+10, 104), (start, 90)]
            head.relief(mat, flank, panel, -4, 3.1, 2, True)
            head.seam('sand_dark', [flank(start, i, 1.4) for i in range(28,92,7)], 1.6)
        path = [flank(62, i, min(3.1, (i-17)*.45, (117-i)*.21)) for i in range(17,118,5)]
        head.seam('sand', path, 3.3, 10, (1, -sign*.6, 0))

    # Flush keeper on the sloping forehead. Follow the shell on both axes.
    def brow(x, z, d):
        y = 5+119*sqrt(1-(x/106)**2-((z-1750)/122)**2)
        return x, y+d, z
    shield = [(-33,1800), (-42,1812), (-32,1838), (-22,1844),
              (22,1844), (32,1838), (42,1812), (33,1800)]
    head.relief('sand_dark', brow, shield, -7, 5, 3)
    head.relief('metal', brow, [(.87*x,1822+(z-1822)*.88) for x,z in shield], 1, 9, 2)
    head.pad('black', brow, 0, 1821, 48, 28, 4, 10, 6)
    head.relief('sand_dark', brow, [(-22,1810), (-15,1827), (-6,1827), (0,1824),
                                   (6,1827), (15,1827), (22,1810)], 7, 12, 1.5)
    head.pad('edge', brow, 0, 1834, 32, 4, 8, 13, 1.5)
    for s in (-1, 1):
        head.stud(brow, s*28, 1817, 9, 3)
        head.pad('sand', brow, s*49, 1810, 9, 29, -4, 5, 2)


def _nape(head):
    # Rear cowl wraps from cup to cup. Leave a flexible gap above the collar.
    def back(u, z, d):
        a = u/103
        fall = max(0., 1730-z)
        r = sqrt(1-(max(0., z-1750)/128)**2)
        recess = max(0., min(1., (48-abs(u))/12, (32-abs(z-1752))/13))
        return ((109+d-.17*fall)*r*sin(a),
                5-(122+d-.24*fall)*r*cos(a)+7*recess, z)

    def cut(u):
        return 1693+.00165*u*u

    arc = range(-120,121,6)
    for mat,depth in [('rubber',-3), ('fatigue',0)]:
        rows = []
        for u in arc:
            # Drop below the flat identification plate so its edges stay clear.
            start = cut(u)+depth
            section = [(start,-19), (start,-3), (start+3,0), (start+9,0)]
            if mat == 'fatigue':
                section.extend((z,0) for z in (1728,1738,1752,1766,1774,1786,1798,
                                               1810,1822,1832,1840,1848))
                section.extend([(1852,-1),(1854,-3),(1854,-13),(1812,-15),(1750,-19)])
            else:
                section.append((start+9,-17))
            rows.append([back(u,z,d+depth) for z,d in section])
        head.loft(mat,rows)

    # A shallow maintenance hatch surrounds the fixed factory mark.
    cover = [(-38,1726), (-43,1733), (-43,1788), (-36,1795),
             (36,1795), (43,1788), (43,1733), (38,1726)]
    for mat, inset, depth in [('web',0,1.4), ('fatigue',2,3.8)]:
        shape = [(u*(1-inset/43), 1760+(z-1760)*(1-inset/35)) for u,z in cover]
        head.relief(mat,back,shape,-6,depth,1.6)
    head.pad('khaki',back,0,1781,46,6,2,5,2)
    button = plane(*back(55,1757,0), turn=pi-55/103)
    _turned(head,'web',button,[(-4,8),(2,8),(3,7),(3,5),(-3,5)],16,True)
    _turned(head,'sand_dark',button,[(-3,5),(3,5),(4,4)],16)

    # Mirrored exhaust louvers below the hatch, with an inset dark throat.
    for s in (-1,1):
        for i in range(5):
            def vent(x, v, d):
                u = 12+i*17+x
                return back(s*u, cut(u)+10+v+.50*x, d)
            rim = [(-8,-1),(-6,-2),(7,-2),(8,1),(6,2),(-7,2)]
            head.relief('sand_dark',vent,rim,-2,.7,.5)
            head.relief('black',vent,[(x*.89,y*.8) for x,y in rim],.3,1,.2)
            head.relief('dark',vent,[(4,-6),(10,-6),(10,-4),(4,-4)],-1,.7,.3)
        def hinge(u,z,d):
            return back(s*u,z,d)
        head.relief('sand_dark',hinge,[(84,1662),(91,1657),(115,1665),(138,1724),
                                     (130,1762),(105,1752),(96,1708)], -18, 5, 3)
        head.relief('sand',hinge,[(89,1667),(106,1665),(125,1724),(124,1751),
                                 (111,1747),(104,1705)], 2, 9, 2)
        head.stud(hinge,103,1681,9,5.4)
        for z in (1704,1712,1720):
            head.pad('web',hinge,115,z,7,3,7,10,1)

    # Padded neck guard and a T-shaped retention strap below the shell.
    arc = range(-102,103,6)
    for mat, depth in [('rubber',-4), ('fatigue',0)]:
        rows = []
        for u in arc:
            base = 1645+.0017*u*u+depth
            rows.append([back(u,z,d+depth) for z,d in
                         [(base,-21),(base,-9),(base+4,-5),(base+10,-4),
                          (cut(u)-13,-4),(cut(u)+2,-6),(cut(u)+7,-9),(cut(u)+7,-21)]])
        head.loft(mat,rows)
    head.pad('web',back,0,1666,34,43,-10,0,3,True)
    head.loft('web', [[back(u,cut(u)+v,d) for v,d in
                      [(-19,-8),(-19,-3),(-17,-1),(-6,0),(-3,-2),(-3,-10)]]
                     for u in arc])
    head.seam('khaki',[back(u,cut(u)-16,-1) for u in arc],.7)
    for s in (-1,1):
        head.seam('khaki',[back(s*14,z,0) for z in range(1648,1676,5)],.7)

    # Loop fabric on the upper shell, with two notches and a centre tab.
    head.loft('khaki', [[back(u,z,d) for z,d in
                       [(1805,-6),(1805,1),(1807,3),(1819,3),
                        (1840-14*abs(sin(u*pi/80))**3,3),(1842-14*abs(sin(u*pi/80))**3,1),
                        (1842-14*abs(sin(u*pi/80))**3,-6)]] for u in range(-72,73,6)])
    head.pad('khaki',back,0,1851,51,13,-8,2,3,True)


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


def _wrap(u, z, d):
    a = u/108
    return (108+d)*sin(a), 6+(130+d)*cos(a), z


def _window(u):
    r = abs(u)
    low = 1720+21*max(0., 1-(r/56)**1.45)+.25*max(0., r-56)
    high = 1780-6*(r/112)**2-9*(r/112)**8
    return low, high


def _visor(head):
    # Sections across the continuous shield. Radius and bridge follow the
    # palm contact arc. Rounded rebates isolate the glass from the armour.
    stations = range(-112, 113, 4)
    def lens(u, f, d):
        low, high = _window(u)
        return _wrap(u, low+(high-low)*f, d-2*(2*f-1)**2)
    profile = [(0,-8), (0,0), (.04,.5), (.22,.7), (.5,.7), (.78,.7),
               (.96,.5), (1,0), (1,-8), (.5,-8)]
    head.loft('smoke', [[lens(u,f,d) for f,d in profile] for u in stations])
    for edge in (0,1):
        sign = 2*edge-1
        for mat, w, lo, hi in [('rubber', 10, -24, 1), ('sand', 9 if edge else 6, -5, 5)]:
            p = -2 if mat == 'rubber' else 0
            lip = [(p,lo), (p,hi-1), (p+1,hi), (w-1,hi), (w,hi-1), (w,lo)]
            head.loft(mat, [[_wrap(u,_window(u)[edge]+sign*v,d) for v,d in lip]
                            for u in stations], False)
    for s in (-1,1):
        head.stud(_wrap, s*36, 1784, 5, 3.5)
        head.stud(_wrap, s*96, 1777, 5, 2.7)
        def temple(u, z, d):
            return _wrap(s*u,z,d)
        upright = [(101,1731), (107,1743), (105,1760), (99,1773),
                   (120,1784), (147,1773), (148,1730), (130,1715)]
        head.relief('sand_dark', temple, upright, -20, 2, 3)
        head.relief('sand', temple, upright[:5]+
                    [(132,1772), (131,1730), (121,1721)], -3, 6, 2)
        for z in (1740,1760):
            head.stud(temple, 120, z, 6, 4)
    head.pad('metal', _wrap, 0, 1790, 68, 6, -17, 4, 2)
    head.pad('sand_dark', _wrap, 0, 1789, 41, 13, -17, 7, 4)
    head.pad('dark', _wrap, 0, 1793, 25, 8, 5, 8, 2)
    for i in range(-2,3):
        head.pad('edge', _wrap, i*4, 1793, 2.1, 7, 7, 9, .8)


def _mask(u, z, d):
    # The centre stands proud over the nose and rolls back under the chin.
    x, y, z = _wrap(u, z, d-3)
    ridge = min(1., max(0., (35-abs(u))/23))
    height = max(0., min(1., (1735-z)/20, (z-1640)/52))
    return x, y+ridge*height*13-max(0., (1685-z)*.13), z


def _grille(head):
    # Four columns of slanted through-slots. Each tile returns along the
    # inside of the aperture, with a continuous dark baffle behind it.
    square = [(-6,-5),(0,-5),(6,-5),(6,0),(6,5),(0,5),(-6,5),(-6,0)]
    slot = [(-2,-1.2),(2,-1.2),(3,-.6),(3,.6),(2,1.2),(-2,1.2),(-3,.6),(-3,-.6)]
    for sign in (-1,1):
        for col in (6,18):
            for row in range(4):
                u, z = sign*col, 1665+10*row
                def rim(d, k):
                    return [_mask(u+(.86*x-sign*.5*y)*k, z+(sign*.5*x+.86*y)*k, d)
                            for x,y in slot]
                def tile(d):
                    offset = 0 if sign > 0 else -2
                    box = square[offset:]+square[:offset]
                    return [_mask(u+x,z+y,d) for x,y in box]
                head.loft('sand', [tile(0), rim(0,1.4), rim(-.8,1),
                                   rim(-4,1), tile(-4)], False, True)


def _faceplate(head):
    # The elastomer skirt extends under both ear seals and the chin bar.
    stations = range(-144,145,4)
    head.loft('rubber', [[_mask(u,z,d) for z,d in
              [(1622+abs(u)*.37,-21), (1625+abs(u)*.37,-6), (1690,-5),
               (1730,-5), (1761,-8), (1761,-32), (1690,-30)]] for u in stations])
    _grille(head)
    def plate(us, bottom, top):
        rows = []
        for u in us:
            a, b = bottom(u), top(u)
            rows.append([_mask(u,z,d) for z,d in
                         [(a,-9), (a,0), ((a+b)*.5,0), (b,0), (b,-9)]])
        head.loft('sand', rows, False)

    def lip(u):
        return _window(u)[0]-6
    plate(range(-24,25,4), lambda u:1700, lip)
    plate(range(-24,25,4), lambda u:1645, lambda u:1660)
    for s in (-1,1):
        side = [s*i for i in range(24,93,4)]
        head.loft('sand', [[_mask(u,z,d) for z,d in
                  [(1645,-10),(1645,0),(1652.5,0),(1660,0),(1665,0),(1670,0),(1675,0),
                   (1680,0),(1685,0),(1690,0),(1695,0),(1700,0),((1700+lip(u))/2,0),
                   (lip(u),0),(lip(u),-10)]]
                  for u in side[:4]], False)
        plate(side[3:], lambda u:1645+(abs(u)-36)*1.25, lip)
        def cheek(u,z,d):
            return _mask(s*u,z,d)
        head.relief('sand_dark', cheek, [(25,1702),(39,1714),(48,1711),(44,1701)], -4, 2, 1)
        head.stud(cheek, 39, 1707, 2, 3.8)
        # A swept outer guard locks the respirator to the temple. The two
        # facets meet on a straight spine from the jaw to the ear.
        guard = [(30,1630),(35,1651),(89,1725),(122,1738),(143,1715),
                 (128,1673),(78,1630),(51,1623)]
        head.relief('black', cheek, guard, -19, 3, 3)
        head.relief('sand_dark', cheek, [(u+3,z) for u,z in guard], -2, 7, 3)
        head.relief('sand', cheek, [(39,1635),(44,1653),(100,1728),(121,1731),
                                   (135,1712),(119,1674),(77,1636),(54,1629)], 2, 12, 4)
        head.relief('sand_dark', cheek, [(62,1638),(87,1681),(128,1717),
                                        (116,1676),(81,1642)], 8, 16, 2)
        head.stud(cheek, 81, 1651, 15, 3.5)
        head.stud(cheek, 120, 1717, 12, 3.2)

    head.relief('sand', _mask, [(-15,1705),(-19,1719),(-12,1729),(0,1732),
                               (12,1729),(19,1719),(15,1705)], -7, 2, 2, True)
    head.relief('sand_dark', _mask, [(-44,1625),(-34,1644),(-15,1657),(15,1657),
                                    (34,1644),(44,1625)], -21, 6, 3)
    head.pad('metal', _mask, 0, 1641, 24, 28, 4, 9, 4)
    head.pad('sand', _mask, 0, 1641, 20, 23, 8, 11, 3)
    port = plane(*_mask(0,1642,11), lean=-.26)
    _turned(head, 'dark', port, [(-4,7),(1,7),(2,6),(2,4.5),(-4,4.5)], 16, True)
    _turned(head, 'black', port, [(-4,5),(1,4.6)])
    head.stud(port,0,0,.4,2.4)
    head.loft('sand', [[_mask(u,z,d) for z,d in
               [(1616+abs(u)*.18,-27), (1615+abs(u)*.18,7), (1620+abs(u)*.18,12),
                (1629+min(12,max(0,abs(u)-10),.5*(64-abs(u))),14), (1632+min(12,max(0,abs(u)-10),.5*(64-abs(u))),10),
                (1632+min(12,max(0,abs(u)-10),.5*(64-abs(u))),-12)]] for u in (-58,-42,-23,-10,0,10,23,42,58)], False)
    for s in (-1,1):
        head.seam('metal', [(s*87,45,1658), (s*88,39,1668), (s*97,27,1684),
                            (s*102,22,1695)], 5, 15, (0,1,0))
    head.seam('black', [(-119,-4,1696), (-122,8,1689), (-121,21,1685),
                        (-114,29,1683), (-105,35,1683)], 3.8)


def refine_helmet(head):
    _lamp(head)
    _cover(head)
    _nape(head)
    _comms(head)
    _visor(head)
    _faceplate(head)
