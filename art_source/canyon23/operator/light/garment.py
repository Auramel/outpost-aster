"""Shared pattern adjustments in glTF coordinates (+Y up, -Z forward)."""
from math import hypot, sqrt


def ramp(a,b,x):
    t = min(1.,max(0.,(x-a)/(b-a)))
    return t*t*(3.-2.*t)


def shoulder(x,y,z):
    # Raise the trapezius where it meets the collar. The epaulette, sleeve
    # cap and insignia follow the same slope towards the deltoid.
    u = abs(x)
    slope = .012*ramp(.043,.092,u)*ramp(.218,.098,u) - .007*ramp(.154,.262,u)
    lift = slope*ramp(1.425,1.574,y)
    return x,y+lift,z


def armscye(P,J,W):
    """Sew the inside seam to the rib cage. The sleeve cap rides the
    clavicle but the fold below the armpit stays with the tunic."""
    chest = 3  # Chest in the shared KZ-05 skin, not the glTF node index
    for i in range(len(P)//3):
        x,y,z = P[3*i:3*i+3]
        u = abs(x)
        gusset = ramp(1.364,1.431,y)*ramp(1.566,1.49,y)*ramp(.241,.182,u)
        if gusset <= 0.:
            continue
        k = i*4
        blend = .91*gusset
        bones = [(J[j],W[j]*(1.-blend)) for j in range(k,k+4) if W[j]>0.]
        assert len(bones)<=3 and all(j!=chest for j,w in bones)
        bones.append((chest,blend))
        for a,(j,w) in enumerate(sorted(bones,key=lambda pair:-pair[1])):
            J[k+a],W[k+a] = j,w


def tunic(x,y,z):
    # Cut the jacket over the rib cage and scapulae; ease the lumbar
    # curve into a small bloused fold above the belt. Carry the piping,
    # button stands and shoulder tabs through the same map.
    u = abs(x)
    body = ramp(.295,.184,u)
    ribs = ramp(1.125,1.36,y)*ramp(1.591,1.444,y)
    back = ramp(-.02,.101,z)
    hem = ramp(1.093,1.133,y)*ramp(1.197,1.133,y)
    lumbar = ramp(1.115,1.199,y)*ramp(1.355,1.199,y)
    blade = ramp(.004,.098,u)*ramp(.214,.142,u)
    z += body*(z*(.126*ribs+.059*hem) + back*(.011*ribs*blade-.007*lumbar))
    x *= 1.+body*(.043*ribs+.043*hem-.017*lumbar)
    return shoulder(x,y,z)


def sleeve(x,y,z):
    if y > 1.315:
        # Keep the cloth tucked under the shirt at the medial edge,
        # with roundness on the deltoid and a taper to the elbow.
        u = abs(x)
        tuck = ramp(.241,.177,u)*ramp(1.365,1.43,y)*ramp(1.56,1.49,y)
        crown = ramp(1.315,1.447,y)*ramp(1.598,1.525,y)
        sign = 1 if x>0 else -1
        x += sign*(.007*crown*ramp(.251,.30,u)-.024*tuck)
        z *= 1.+.118*crown
        return shoulder(x,y,z)
    # Taper around the forearm line while preserving the wrist cuff,
    # rotation axis, elbow volume and full glove.
    t = (y-.982)/.253
    axis = (.377-.084*t)*(1 if x>0 else -1)
    depth = -.032+.045*t
    taper = .103*ramp(1.031,1.068,y)*ramp(1.173,1.068,y)
    return x+(axis-x)*taper,y,z+(depth-z)*taper


def gaiter(x,y,z):
    # Let the flexible neck seal run under the collar when looking up.
    t = ramp(1.636,1.594,y)*ramp(.096,.071,abs(z))
    return x*(1+.085*t),y-.009*t,z*(1+.055*t)


def trouser(x,y,z):
    sign = -1 if x < 0 else 1
    # The upper calf projects posteriorly. Narrow the leg into the boot
    # from both sides with more relief at the medial belly.
    cx = .146-.086*(y-.578)
    cz = -.033+.077*abs(y-.578)
    if .215 < y < .473:
        u,v = abs(x)-cx,z-cz
        belly = ramp(.276,.394,y)*ramp(.473,.394,y)
        ankle = ramp(.215,.273,y)*ramp(.365,.273,y)
        x += sign*u*(belly*(.041+.042*ramp(.02,-.05,u))-.094*ankle)
        z += belly*(.012*ramp(-.04,.065,v)-.003) - ankle*(.105*v+.002)
    if .527 < y < .639:
        fold = ramp(.527,.578,y)*ramp(.639,.578,y)
        x -= .035*fold*(x-sign*cx)
        z -= .005*fold*ramp(-.025,.036,z)
    # Follow the four elliptical retaining straps (uniform.trouser). Keep
    # the bands and hardware rigid. The fabric bears on the strap lining.
    for h,rx,rz in ((.487,.077,.079),(.661,.087,.088),(.742,.095,.098),(.830,.111,.119)):
        delta = abs(y-h)
        if delta >= .041:
            continue
        sx = 1.-.092*ramp(.635,.97,y)
        sz = 1.-.155*ramp(.70,1.025,y)
        u = abs(x)/sx-(.146-.086*(h-.578))
        v = z/sz+.033-.077*abs(h-.578)
        r = hypot(u/(rx-.002),v/(rz-.002))
        if r > .7:
            ease = .86*ramp(.041,.009,delta)*(1./r-1.)
            x += sign*sx*u*ease
            z += sz*v*ease
    return x,y,z


def joint_panel(x,y,z):
    # Ease the straight lower edge of the seat into the two inseams.
    t = ramp(.976,.891,y)
    return x,y+.022*t*ramp(.095,.012,abs(x)),z*(1.+.042*t)


def rear_gear(x,y,z):
    # Turn under the pocket hems and seat the bag against the waistband.
    tuck = .010*ramp(.98,.902,y) + .008*ramp(1.10,1.035,y)*ramp(.964,1.034,y)
    return x,y,z-tuck*ramp(.05,.088,z)


def deform(fn,P,N,T=None,ids=None):
    """Transform tangent vectors by the Jacobian and normals by its cofactor."""
    def unit(v):
        length = sqrt(sum(a*a for a in v))
        return [a/length for a in v]

    def cross(a,b):
        return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])

    def mul(cols,v):
        return [sum(a*b for a,b in zip(row,v)) for row in zip(*cols)]

    for i in ids if ids is not None else range(len(P)//3):
        k = i*3
        x,y,z = P[k:k+3]
        p = fn(x,y,z)
        if p == (x,y,z):
            continue
        P[k],P[k+1],P[k+2] = p
        if N is None:
            continue
        d = .00001
        a,b,c = [[(r-s)/d for r,s in zip(offset,p)] for offset in
                 (fn(x+d,y,z),fn(x,y+d,z),fn(x,y,z+d))]
        N[k],N[k+1],N[k+2] = unit(mul((cross(b,c),cross(c,a),cross(a,b)),N[k:k+3]))
        if T is not None:
            k = i*4
            T[k],T[k+1],T[k+2] = unit(mul((a,b,c),T[k:k+3]))


def tailor_lower(key,P,I,N):
    if key not in ('camo','sandcloth','web'):
        return
    # Join UV splits for pattern selection only. Leave all indices, UVs and
    # normal splits in the export intact.
    parent = {}
    def root(k):
        while parent[k] != k:
            parent[k] = k = parent[parent[k]]
        return k
    first = {}
    for i in range(len(P)//3):
        pos = tuple(round(v,6) for v in P[3*i:3*i+3])
        parent[i] = first.setdefault(pos,i)
    for k in range(0,len(I),3):
        a,b,c = I[k:k+3]
        parent[root(b)] = root(a)
        parent[root(c)] = root(a)
    islands = {}
    for i in parent:
        islands.setdefault(root(i),[]).append(i)
    for ids in islands.values():
        lo = min(P[3*i+1] for i in ids)
        hi = max(P[3*i+1] for i in ids)
        if lo < .25 and hi > .92:
            deform(trouser,P,N,ids=ids)
        elif lo > .88 and hi > 1.1 and key == 'camo' and len(ids)==320:
            deform(joint_panel,P,N,ids=ids)
        elif lo > .88 and min(P[3*i+2] for i in ids) > .05:
            deform(rear_gear,P,N,ids=ids)
