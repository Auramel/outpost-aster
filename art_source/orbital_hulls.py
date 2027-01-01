"""Hull lofts, recessed drives and fittings shared by both orbital views.

Lengths are in shipyard units. Forward is -Z and the deck normal is +Y.
The courier and the fire-control system use the belly, so model both sides.
"""
from math import cos, sin, tau

import build_models as bake
from build_models import Model, add, sub, mul, mean, mix, srgb_to_linear

bake.MATERIALS.update(OrbitalPaint=("ffffff", .24, .52), OrbitalFrame=("ffffff", .53, .42))
PALETTE = {}
for key, color in dict(snow="ebeae4", pearl="d6d5d0", silver="abb0b5", ash="838a91",
                       wine="922e33", red="ac3b37", ochre="d6a467", slate="637080",
                       rail="b8c2c9", iron="848f9b", carbon="4b5360", void="151c29").items():
    mat = "OrbitalFrame" if key in ("rail", "iron", "carbon", "void") else "OrbitalPaint"
    PALETTE[key] = (mat, tuple(srgb_to_linear(v / 255.) for v in bytes.fromhex(color)))

ICE = "IceLamp"
GOLD = "AmberLamp"
BOTH = (-1, 1)


class Hull(Model):
    def __init__(self, kind, close, tile=12.):
        super().__init__("aster_" + ("menu_" if close else "orbital_") + kind, 1 / tile)
        self.close = close
        self.kind = kind

    def export(self):
        self.write(PALETTE)

    def box(self, paint, x, y, z, w, h, length, bevel=0.):
        if self.close and bevel:
            self.block(paint, (x, y, z), (w, h, length), bevel, axis=1)
            return
        center = (x, y, z)
        corners = [(xx*w*.5, yy*h*.5, zz*length*.5) for xx in BOTH for yy in BOTH for zz in BOTH]
        for face in [(0,1,3,2), (4,5,7,6), (0,1,5,4), (2,3,7,6), (0,2,6,4), (1,3,7,5)]:
            p = [corners[i] for i in face]
            self.face(paint, [add(v, center) for v in p], mean(p))

    def deck(self, paint, y, h, profile, bevel=.06, side=1):
        # Convex armoured rafts. Reflect the plan rather than mirroring a MeshInstance.
        points = [(x*side, z) for x, z in profile]
        if self.close or h > .37:
            self.profile(paint, points, h, bevel, axis=1, center=(0, y, 0))
            return
        high = [(x,y+h/2,z) for x,z in points]
        low = [(x,y-h/2,z) for x,z in points]
        self.face(paint, high, (0,1,0))
        self.face(paint, low, (0,-1,0))
        for i in range(len(points)):
            self.face(paint, [high[i-1], high[i], low[i], low[i-1]],
                      sub(mean([high[i-1],high[i]]), mean(high)))

    def raft(self, paint, x, y, z, w, h, length, aft=None, bevel=.08):
        aft = w if aft is None else aft
        self.deck(paint, y, h, [(x-w/2,z-length/2), (x+w/2,z-length/2),
                                (x+aft/2,z+length/2), (x-aft/2,z+length/2)], bevel)

    def hull(self, stations, x=0., y=0., paint="snow", belt="carbon", shoulder=.78):
        """Continuous watertight section with facets, a service trench and a tapered keel."""
        last = None
        for j, (z, w, h) in enumerate(stations):
            edges = [(shoulder,1.),(.955,.62),(1.,.32),(.965,.205),(.965,-.205),
                     (1.,-.32),(.87,-.71),(.59,-1.)]
            bands = [paint,"pearl","ash",belt,"rail","silver",paint,"silver"]
            row = [(x+side*u*w, y+v*h, z) for side in BOTH
                   for u,v in (edges if side == 1 else reversed(edges))]
            if last is None:
                self.face("iron",row,(0,0,-1))
            else:
                center = (x,y,(last[0][2]+z)*.5)
                for i in range(len(row)):
                    quad = [last[i-1], last[i], row[i], row[i-1]]
                    finish = bands[abs(8-i)-1] if i != 8 else paint
                    self.face(finish,quad,sub(mean(quad),center))
                if self.close or z-last[0][2] > 4:
                    for side in BOTH:
                        a,b = (3,4) if side < 0 else (12,11)
                        # Windows and structural ribs lie in the inclined plane of the trench.
                        count = max(1, round((z-last[0][2])/(.40 if self.close else 1.55)))
                        out = (side,0,0)
                        def at(u, v):
                            p = mix(mix(last[a],row[a],u),mix(last[b],row[b],u),v)
                            return add(p,(side*.022,0,0))
                        for k in range(count):
                            if (k+j)%7 in [1,2] and self.close:
                                continue
                            r = (k+.20)/count
                            t = (k+.78)/count
                            mid = .68 if k%4 else .38
                            dh = .089 if self.close else .16
                            self.face(ICE if (j+k)%6 == 1 else GOLD,
                                      [at(r,mid-dh),at(t,mid-dh),at(t,mid+dh),at(r,mid+dh)],out)
                            if self.close and k%3 == 2:
                                self.face("iron",[at(t,0),at(t+.1/count,0),at(t+.1/count,1),at(t,1)],out)
            last = row
        self.face("carbon",last,(0,0,1))

    def drive(self, x, y, z, r):
        """Compression bands around a flared nozzle with a recessed luminous throat."""
        n = 24 if self.close else 12
        def ring(depth, radius):
            return [(x+cos(i*tau/n)*r*radius,y+sin(i*tau/n)*r*radius,z+r*depth) for i in range(n)]
        rim = [(-1.16,.94),(-.84,1.10),(-.50,1.10),(-.44,1.),(.28,.92),(.42,.94),
               (.53,.90),(.53,.81),(.25,.68),(.18,.48),(.36,.34),(.36,.215)]
        mat = ["iron","silver","carbon","iron","carbon","rail","iron","carbon",ICE,ICE,"void"]
        for i, (start,end) in enumerate(zip(rim,rim[1:])):
            a,b = ring(*start),ring(*end)
            for k in range(n):
                poly = [a[k-1],a[k],b[k],b[k-1]]
                v = sub(mean(poly),(x,y,z))
                sign = 1 if i < 6 else -1
                facing = (sign*v[0],sign*v[1],0.) if start[0]!=end[0] else (0,0,1)
                self.face(mat[i],poly,facing)
        self.face(ICE,ring(.36,.215),(0,0,1))
        if self.close:
            for i in range(12):
                dx,dy = cos(i*tau/12),sin(i*tau/12)
                self.block("carbon",(x+.986*r*dx,y+.986*r*dy,z-.07*r),(.09*r,.19*r,.78*r),.022*r,
                           angle=i*tau/12,axis=2)
            for j in range(6):
                a = j*tau/6
                self.block("rail",(x+.83*r*cos(a),y+.83*r*sin(a),z+.526*r),
                           (.22*r,.094*r,.08*r),.021*r,angle=a,axis=2)

    def vent(self, x, y, z, w, length, up=1):
        self.box("void",x,y,z,w,.071,length,.033)
        count = max(3,round(length/(.26 if self.close else .66)))
        for i in range(count):
            self.box("iron",x,y+.043*up,z+length*((i+.5)/count-.5),w*.92,.082,length*.44/count)

    def mount(self, x, y, z, scale, up=1):
        def p(a,b,c):
            return (x+scale*a,y+scale*b*up,z+scale*c)
        self.tube("carbon",p(0,-.08,0),p(0,.19,0),.78*scale,.72*scale,12)
        self.raft("silver",*p(0,.34,0),1.01*scale,.48*scale,1.2*scale,1.27*scale,.116*scale)
        for i in BOTH:
            self.tube("iron",p(i*.28,.36,-.46),p(i*.28,.36,-2.16),.14*scale,.105*scale,8)
            if self.close:
                self.tube("carbon",p(i*.28,.36,-1.92),p(i*.28,.36,-2.22),.146*scale,sides=8)
                self.box("carbon",*p(i*.38,.59,0),.16*scale,.073*scale,.75*scale)
        if self.close:
            self.box("ash",*p(0,.60,.05),.39*scale,.08*scale,.71*scale)

    def bridge(self, x, y, z, scale, split=False):
        def p(a,b,c):
            return (x+a*scale,y+b*scale,z+c*scale)
        # Inclined glacis panels, a recessed observation gallery and independent
        # pressure cabins. The twin hulls have a real gap above the signal arch.
        def tower(bottom, top, finish):
            rows = []
            for wid, height, start, end in (bottom, top):
                rows.append([p(a*wid,height,b) for a,b in
                             [(-.68,start),(.68,start),(.91,start+.45),(1.,end-.62),
                              (.84,end),(-.84,end),(-1.,end-.62),(-.91,start+.45)]])
            center = mean(rows[0]+rows[1])
            for i in range(8):
                face = [rows[0][i-1],rows[0][i],rows[1][i],rows[1][i-1]]
                self.face(finish if i%2 else "ash",face,sub(mean(face),center))
            self.face(finish,rows[0],(0,-1,0))
            self.face(finish,rows[-1],(0,1,0))

        tower((3.31,-.13,-2.61,2.52),(2.57,.79,-1.62,2.34),"silver")
        tower((2.61,.78,-1.71,2.36),(2.47,1.05,-1.52,2.29),"void")
        tower((2.76,1.04,-1.76,2.5),(1.54,2.24,-.26,2.47),"pearl")
        tower((1.68,2.13,-.31,2.32),(2.08,2.46,-.52,2.44),"iron")
        for i in BOTH:
            self.raft("wine",*p(i*1.12,2.37,1.12),1.18*scale,.48*scale,2.28*scale,1.31*scale)
            self.raft("carbon",*p(i*1.12,2.98,1.14),.81*scale,1.09*scale,1.29*scale,.96*scale)
            if self.close:
                for a in range(5):
                    self.box(GOLD,*p(i*(.26+.26*a),.921,-1.654),.113*scale,.082*scale,.12*scale)
                for a in range(7):
                    self.box("iron",*p(i*(2.61-.075*a),.82+.13*a,1.62),
                             .13*scale,.18*scale,.98*scale)
        for side in BOTH if split else (0,):
            xx = side*1.72
            w = (2.34 if split else 4.07)*scale
            self.raft("ash",*p(xx,3.33,.68),w*.62,.44*scale,3.9*scale,w*.98,.18*scale)
            self.raft("void",*p(xx,3.61,.30),w*.73,.3*scale,4.59*scale,w)
            self.raft("pearl",*p(xx,3.90,.35),w*.79,.39*scale,4.97*scale,w*1.02,.16*scale)
            self.raft("silver",*p(xx,4.14,.90),w*.52,.16*scale,3.14*scale,w*.71)
            for i in range(7):
                self.box(GOLD,*p(xx+(i-3)*w*.095/scale,3.62,-2.0),w*.059,.082*scale,.056)
            if self.close:
                for s in BOTH:
                    for i in range(7):
                        self.box(GOLD,*p(xx+s*(.378+i*.018)*w/scale,3.60,-1.57+i*.61),
                                 .071*scale,.089*scale,.27*scale)
                self.vent(*p(xx,4.226,1.09),w*.408,1.62*scale)
                self.box("wine",*p(xx,4.122,-1.24),w*.628,.072*scale,.38*scale)
                self.tube("rail",p(xx,4.1,2.04),p(xx,4.72,2.18),.062*scale,.014*scale,7)
                self.box(GOLD,*p(xx,4.73,2.18),.074*scale,.08*scale,.089*scale)
        if self.close:
            for i in BOTH:
                self.tube("rail",p(i*.67,1.48,1.67),p(i*.67,3.36,2.14),.077*scale,.052*scale,7)
                self.box("rail",*p(i*.67,2.99,2.04),.67*scale,.083*scale,.10*scale)

    def dock(self, x, y, z, w, length, up=-1):
        self.box("carbon",x,y,z,w,.19,length,.08)
        self.box("void",x,y+.115*up,z,w*.74,.089,length*.86,.045)
        for s in BOTH:
            self.box("ash",x+s*w*.475,y+.105*up,z,w*.105,.25,length*.94,.08)
            self.box(ICE,x+s*w*.35,y+.17*up,z,w*.033,.048,length*.8)
            for i in range(6 if self.close else 3):
                zz = z+length*.25*((i+.5)/(2 if self.close else 1)-1.5)
                self.box("pearl",x+s*w*.43,y+.209*up,zz,w*.14,.12,length*.054)
                self.box(GOLD,x+s*w*.328,y+.19*up,zz,w*.045,.032,length*.029)
