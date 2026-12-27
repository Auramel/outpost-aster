"""Curved thigh pockets, in mm."""
from math import cos, sin
from barkhan import Pattern, angles, sp


def thigh_carrier(s, suffix):
    # Both carriers sit astride the upper and lower trouser bands. The
    # centreline tracks the femur and the backing curls around the muscle.
    def wrap(u, z, d):
        a = (u + .043*(z-787))/122
        r = 104 + .148*(z-806) + d
        x = 146 - .086*(z-578)
        y = 33 - .077*(z-578)
        return s*(x+r*cos(a)), y+(r+7)*sin(a), z

    base = Pattern('Lowerbody', 'Thigh'+suffix)
    edge = [(sp(cos(t), .78)*(58+6*sin(t)), 783+sp(sin(t), .76)*102+4*cos(t))
            for t in angles(32)]
    base.relief('web', wrap, edge, -14, 10, 10, True)
    def pocket(u,z,d):
        # Fabric under tension at both webbing courses with a slight belly
        # between them. The piping shares the same creases.
        roll = 2*sin(.051*u + .056*z) + 1.3*sin(.11*z-.077*u)
        return wrap(u, z, d+roll)
    fold = [(u*.964, 782+(z-783)*.968) for u,z in edge]
    base.relief('fatigue', pocket, fold, 6, 16, 8, True)
    base.seam('khaki', [pocket(.96*u,782+(z-782)*.97,16) for u,z in fold], 1.8, loop=True)
    # Rolled, downward-opening storm flap with a return tab.
    lip = [(-51,837), (-45,862), (-31,874), (-8,881), (23,877), (42,866),
           (52,848), (52,839), (44,834), (25,832), (4,828), (-28,830), (-43,832)]
    base.relief('fatigue', pocket, lip, 12, 21, 6, True)
    base.seam('web', [pocket(u,z,20) for u,z in lip[7:]+[lip[0]]], 2.4)
    base.seam('web', [pocket(1,z,d) for z,d in
                      [(880,12),(872,20),(863,23),(852,23),(838,23),(831,20),(825,16)]],
              2.4, 19, (0,1,0))
    base.stud(pocket,1,854,25,4.7)
    for z in (742, 830):
        for side in (-1, 1):
            # Tuck the lashing under a rolled eyelet at either end of the
            # external strap. Each tail finishes inside the trouser band.
            base.seam('web', [wrap(side*u, z+v,d) for u,v,d in
                              [(63,-2,6),(59,-1,12),(56,1,19),(49,2,21),(40,3,17),(31,3,11)]],
                      2.5, 18, (0,0,1))
            base.seam('edge', [wrap(side*47,z+v,d) for v,d in
                               [(-15,11),(-14,21),(-11,24),(0,25),(11,24),(14,21),(15,11)]],
                      2.1, 7, (0,1,0))
            if side > 0:
                base.pad('leather', wrap, 49, z+1, 22, 23, 16, 25, 6, True)
                base.pad('bronze', wrap, 49, z+1, 17, 17, 22, 27, 4)
                base.pad('web', wrap, 48, z+1, 9, 14, 25, 28, 2, True)
    # Three rows of webbing on the cloth pocket.
    for z in (731, 770, 809):
        base.seam('web', [pocket(u,z+.05*u,18.3+1.6*cos(.12*u)) for u in range(-39,40,6)],
                  2.8, 17, (0,0,1))
    yield base
