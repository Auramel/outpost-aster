"""Living entrances of the outer hive. The approach is along local +Y and the ground is sampled in world space."""
from math import cos,sin,pi,tau,sqrt,floor
from random import Random
from mathutils import Vector
from kit import mat,materials,local,part,geo
import bpy

def palette():
    for key,color,rough in [
        ('abyss','0D0809',.95),('void','211618',.89),('smoke','382122',.83),
        ('burnt','522C21',.72),('cap','AD6340',.83),('bed','95492E',.88),
        ('slit','211316',.51),('husk','442428',.46),('chitin','5F3327',.38),
        ('edge','9C502E',.42),('scute','BC7445',.44)]:
        mat('dune_'+key,color,0.,rough)
    mat('dune_pulse','ED5B14',0.,.39,1.08)
    mat('dune_amber','FF922A',0.,.33,2.52)

def _sign(x):
    return 1 if x>=0 else -1

def _power(x,t):
    return _sign(x)*abs(x)**t

def _knit(stations,material,closed=False,flip=False,endcaps=False):
    width=len(stations[0])
    rows=[p for section in stations for p in section]
    faces=[]
    for j in range(len(stations)-1):
        for i in range(width if closed else width-1):
            a=j*width+i
            b=j*width+(i+1)%width
            f=(a,b,b+width,a+width)
            faces.append(f[::-1] if flip else f)
    if endcaps:
        ends=[tuple(reversed(range(width))),tuple(range(len(rows)-width,len(rows)))]
        faces.extend([q[::-1] if flip else q for q in ends])
    geo(rows,faces,material)

def _stem(points,radii,m,n=7,flat=1.):
    # Parallel-transport the section to avoid a twist where the stalk curves uphill.
    p=[Vector(q) for q in points]
    rings=[]
    for j,(q,r) in enumerate(zip(p,radii)):
        tangent=(p[min(j+1,len(p)-1)]-p[max(0,j-1)]).normalized()
        if j==0:
            up=Vector((0,1,0)) if abs(tangent.y)<.92 else Vector((0,0,1))
        across=tangent.cross(up).normalized()
        up=across.cross(tangent)
        rings.append([tuple(q+(up*cos(i*tau/n)*flat+across*sin(i*tau/n))*r) for i in range(n)])
    _knit(rings,m,True,endcaps=True)

def _cave(index,X,Y,yaw,ground):
    C,S=cos(yaw),sin(yaw)
    Z=ground(X,Y)
    rng=Random(46453+index*231)
    R=rng.uniform
    # Sparse cache keeps the outer carapace and the vaulted ceiling on the same slope.
    base={(i,j):ground(X+2*(C*i-S*j), Y+2*(S*i+C*j))-Z for i in range(-15,16) for j in range(-16,10)}
    def bed(x,y):
        x*=.5;y*=.5
        i,j=floor(x),floor(y)
        return ((1-x+i)*(base[i,j]*(1-y+j)+base[i,j+1]*(y-j))
                +(x-i)*(base[i+1,j]*(1-y+j)+base[i+1,j+1]*(y-j)))
    seed=R(0,tau)
    royal=index==5
    width=9.25 if royal else R(6.72,7.62)
    height=12.4 if royal else R(8.83,10.02)
    crown=17.87 if royal else R(13.45,15.2)
    bend=rng.choice((-1,1))
    hip=R(-1.35,1.35)
    rift=R(.35,1.2)
    def wav(u):
        return .39*sin(4*u+seed)+.18*cos(9*u+seed*3)+.09*sin(15*u+seed)
    # Hand-shaped interior sections in metres, right lip to left lip.
    # Each follows the grain of its own adjoining plates, including collapsed
    # ridges and oblique splits. The tunnel underneath returns to a common bore.
    lipform=[
     [(8,0),(8.7,5),(5.4,8.5),(1,11),(-3,15),(-4.6,11),(-6,8),(-7,4),(-7.3,0)],
     [(10,0),(9.3,3),(7.7,8),(3,8.7),(.4,7.65),(-4,8),(-7.5,9),(-8,5),(-10,0)],
     [(7.4,0),(6,4),(7,10),(5,12),(4.1,17),(.5,11),(-4.8,9),(-7,6),(-8,0)],
     [(9.3,0),(8,6),(5,8.1),(.4,8.3),(-1,10.3),(-3.6,10),(-7,8),(-8.9,5),(-9,0)],
     [(8.6,0),(7,4),(4.7,8.6),(-1,10),(-4,13),(-7,15.2),(-6.3,10),(-6.7,5),(-6,0)],
     [(11,0),(10.8,6),(8,12),(4,14),(-1.5,12.5),(-4,13),(-9,12.6),(-10.2,6),(-11.1,0)],
     [(8,0),(7,5.5),(8.4,11),(6,12.4),(4.8,18),(.4,12.2),(-5.6,9),(-8,6.6),(-9.8,0)],
     [(10.5,0),(9,3),(7,7.9),(5.4,9),(-.5,7.9),(-4.9,8.2),(-7.7,7.7),(-8.5,5),(-10.6,0)],
     [(6.5,0),(7.1,5),(4.8,10),(1,14.4),(-1.3,16.3),(-4,12),(-6,9),(-5.9,6),(-7.2,0)],
     [(9.9,0),(8,4),(7.4,10.7),(3.3,9.3),(-2.2,8.2),(-6,8.7),(-7.2,6.7),(-8.6,3),(-9.6,0)],
     [(8.4,0),(6.1,5.8),(4.9,8.5),(-1,10.7),(-3.8,15.9),(-6.2,13.2),(-7.6,9.1),(-6.9,6.7),(-6.5,0)],
     [(7.7,0),(8,6.3),(6.4,9.8),(4.5,13.2),(.2,10.7),(-4.1,10.2),(-6.2,8.6),(-8.2,4.6),(-10.2,0)],
    ][index]
    projecting=[-1.6,3.8,.65,1.56,4.1,-.28,3.36,.41,1.28,4.48,-.5,2.1][index]
    def face_section(u):
        a=u*8/pi
        i=min(7,max(0,int(a)));t=a-i
        b,c=lipform[i],lipform[i+1]
        l,r=lipform[max(0,i-1)],lipform[min(8,i+2)]
        if a<0:return b[0],a*5
        if a>8:return c[0],(8-a)*5
        def hermite(k):
            return b[k]*(1-t)**2*(1+2*t)+c[k]*t*t*(3-2*t)+.32*t*(1-t)*((1-t)*(c[k]-l[k])-t*(r[k]-b[k]))
        return hermite(0),hermite(1)
    def advance(u):
        return projecting+1.94*sin(2.2*u+seed)+.72*sin(7.*u+seed)+.67*wav(u)
    def throat(u,depth=0.,dr=0.,face=0.):
        c=cos(u); s=sin(u)
        k=min(1.,max(0.,(depth-6.2)/10.7))
        wt=max(0.,1.-depth/12.)**1.45
        y=-depth+face+advance(u)*wt+.4*wav(u)
        scale=1.+.024*sin(7.*u+depth*.73+seed)-.42*k*k
        a,b=face_section(u)
        x=(a*wt+width*_power(c,.82)*(1.-wt)+dr*c)*scale+bend*6.86*k*k
        z=(b*wt+height*_power(s,.57)*(1.-wt)+dr*s)*scale+.46*wav(u)
        return (x,y,z+bed(x,y))
    def out(u,d,dr=0.):
        f=d/14.
        c=cos(u);s=sin(u)
        w=.96+.025*sin(d*.36+seed)+.018*sin(6*u+seed)+.021*sin(10*u-d*.6)
        k=.972+.267*f
        a,b=face_section(u)
        wt=min(1.,max(0.,1.-d/16.))**1.12
        x=(1.-wt)*((14.8 if royal else 13.38)*w*_power(c,.83)+hip*s)+wt*(a+(4.5+wav(u))*c)+dr*c
        y=-d+sin(3*u+seed)*.79+wav(u)*.44+advance(u)*wt
        z=(1.-wt)*crown*w*k*_power(s,.81)+wt*(b+(4.31+sin(5*u+seed))*s)+dr*s
        return x,y,z+bed(x,y)
    with local(X,Y,Z,yaw),part('Cave_%02d'%index,'18 | Colony • brood mouths'):
        m=40
        angles=[-.061]+[pi*(i+R(-.12,.12))/m for i in range(1,m)]+[pi+.061]
        ins=[]
        for j,d in enumerate([.19,1.51,3.8,6.42,8.35,10.64,12.62,14.35,16.75]):
            section=[throat(u,d) for u in angles]
            if j:
                _knit([ins[-1],section],'dune_'+['','burnt','smoke','void','void','abyss','abyss','abyss','abyss'][j],flip=True)
            ins.append(section)
        geo(ins[-1],[tuple(reversed(range(m+1)))],'dune_abyss')
        outside=[]
        for j,d in enumerate([.0,1.44,2.46,4.14,6.03,7.41,9.22,11.06,13.07,15.8,17.1,18.55]):
            section=[out(u,d,R(-.21,.19)) for u in angles]
            if j:_knit([outside[-1],section],'dune_slit' if j in (2,7) else 'dune_husk')
            outside.append(section)
        # The rear seam is buried inside the mantle.
        _knit([outside[-1],[(x,-19.8,bed(x,-19.8)-1.) for x,y,z in outside[-1]]],'dune_slit')
        inner=ins[0]
        for j,(t,taper,material) in enumerate([(.095,.58,'dune_husk'),(.24,1.37,'dune_chitin'),(.47,1.83,'dune_edge'),(.7,1.6,'dune_chitin'),(.85,1.05,'dune_husk'),(1,0,'dune_slit')]):
            row=[]
            for i,(p,q) in enumerate(zip(ins[0],outside[0])):
                pt=Vector(p).lerp(Vector(q),t)
                pt.y+=taper*(1+wav(angles[i]+.36)*.95)+R(-.24,.24) if t<1 else 0
                row.append(tuple(pt))
            _knit([inner,row],material)
            inner=row
        # Interleaved bands of worn carapace recede into the bend.
        for j,d in enumerate([.43,2.22,4.41,7.25,10.7,14.03]):
            n=19 if j<3 else 14
            phases=[-.036+(pi+.072)*i/n for i in range(n+1)]
            rr=R(.21,.41) if j<3 else .25
            pts=[throat(u,d,-.024) for u in phases]
            _stem(pts,[rr*(1+.29*sin(u*7+seed)) for u in phases],'dune_chitin' if j<2 else 'dune_smoke',7,1.35)
            for s in (0,1):
                a=R(.14,.46)+s*1.68
                b=a+R(.41,1.16)
                knots=[a+(b-a)*t/10 for t in range(11)]
                pts=[throat(u,d,-.092-rr*(1+.28*sin(u*7+seed)),.095) for u in knots]
                _stem(pts,[.014+.105*sin(t*pi/10) for t in range(11)],'dune_pulse' if j in (0,1,3,5) else 'dune_edge',5)
        # Swept shell segments share a backbone and grow down either side.
        # The leading edge is a thickened bevel. Its outline changes with depth.
        for j,d0 in enumerate([.54,4.23,8.35,12.41,16.3]):
            for side in (-1,1):
                arc=[]
                vein=[]
                for k in range(13):
                    t=k/12
                    u=-.144+t*1.77
                    if side<0:u=pi-u
                    d=d0+1.92*cos(t*4.25+.8*seed)+1.55*(1.-t)+R(-.12,.12)
                    rr=(1.61 if j==0 else 1.24)*(.72+.38*sin(pi*t+.21))*(1.+.11*sin(t*9+j))
                    arc.append([out(u,d+v,rr*w) for v,w in [(4.6,-.62),(3.36,.42),(1.4,.95),(.33,1.08),(-.31,.88),(-.54,.56),(-.22,-.46)]])
                    vein.append(out(u,d-.59,rr*.55))
                for u,v,material in [(0,1,'dune_husk'),(1,3,'dune_chitin' if j%2==0 else 'dune_husk'),(3,4,'dune_edge'),(4,6,'dune_slit')]:
                    _knit([section[u:v+1] for section in arc],material,flip=side<0)
                if j in (0,2):
                    _stem(vein[2:11],[.012,.075,.113,.154,.124,.091,.149,.063,.01],'dune_pulse',5)
        # Spurred buttresses fuse with the hive wall, rooting its face in sand.
        for side in (-1,1):
            for j in range(1+(index+side*2)%3):
                x=(abs(lipform[0 if side>0 else 8][0])+1.96+j*1.52)*side
                y=advance(.27 if side>0 else 2.87)+1.55-1.6*j
                rise=crown*R(.87,1.1)
                extent=R(2.34,6.14)
                path=[(x+u*side,y+v,bed(x+u*side,y+v)+z*rise) for u,v,z in [
                    (1.7,extent,-.11),(1.74,extent-.32,.12),(1.08,0,.29),(.12,-3,.56),(-1.35,-7,.76),(-3.23,-12,.94),(-4.11,-17,1.17),(-4.8,-20,1.27)]]
                radii=[1.06,1.33,1.79,1.72,1.58,1.25,.78,.035]
                _stem(path,radii,'dune_chitin' if j==1 else 'dune_husk',11,1.35)
                _stem([(x+.72*side*r,y+.94*r,z) for (x,y,z),r in zip(path,radii)],[.09,.2,.29,.21,.19,.16,.073,.004],'dune_edge',6)
                if j==0:
                    _stem([(x-.65*side*r,y+1.11*r,z) for (x,y,z),r in zip(path,radii)],[.04,.081,.183,.092,.13,.09,.036,.004],'dune_pulse',6)
        # Unequal scutes hook around the rim. Thin light escapes from the seam underneath.
        for s in (-1,1):
            def lip(u,dr,f):
                return throat(u if s==1 else pi-u,0.,dr,f)
            count=3+(index*s)%4
            for i in range(count):
                v0=-.078+i*1.56/count+R(-.043,.03)
                v1=v0+R(.37,.63)
                rho=R(.65,1.43)
                path=[(v0,1.56,.36),(v0+.102,1.31,1.28),(v0+.151,.92,1.89),(v1-.182,.51,2.08),(v1-.101,.21,1.91),(v1,-.11,1.45)]
                _stem([lip(u,dr,f) for u,dr,f in path],[rho*r for r in (.37,.87,1.,.73,.46,.021)],'dune_husk' if i%2 else 'dune_chitin',9,.77)
                _stem([lip(u,dr+.18,f+.77*rho*r) for (u,dr,f),r in zip(path,(.37,.87,1.,.73,.46,.021))],[.021,.17,.22,.21,.122,.016],'dune_edge',5,.52)
                path=[(v0+.082,.52,.78),(v0+.113,.12,1.24),(v0+.21,-.067,1.29),(v0+.305,-.19,1.25),(v0+.355,-.22,.91)]
                _stem([lip(*q) for q in path],[.035,.154,.181,.126,.014],'dune_amber' if i in (0,3) else 'dune_pulse',5)
            # Broken fangs and hooked margins grow on the heavier side only.
            if (s==1)==(index in (0,1,2,5,6,9,11)):
                for j in range(2+index%4):
                    u=R(.45,1.52)
                    xx,yy,zz=lip(u,.29,1.92)
                    ex=xx-s*R(.31,1.48)
                    ez=max(7.11 if not royal else 10.77,zz-R(1.34,4.92))
                    if zz-ez<.35:continue
                    pts=[lip(u,1.56,.54),lip(u,.84,1.7),(xx,yy+.56,zz),(ex+.46*s,yy+.59,zz*.45+ez*.55),(ex,yy,ez)]
                    _stem(pts,[.78,.93,.69,.38,.012],'dune_chitin',8,1.34)
                    _stem([(x+.15,y+r,z) for (x,y,z),r in zip(pts,(.44,1.23,.86,.46,.01))],[.08,.14,.12,.08,.008],'dune_edge',6)
            for k in range((index+2*s)%4):
                # Fin-shaped crests are rooted in living tissue on each shoulder.
                px=s*(abs(lipform[0 if s>0 else 8][0])+R(1.2,2.63))
                py=R(-1.85,-.71)-k*3.4
                basez=bed(px,py)+(2.35 if royal else .0)
                ridge=1 if (index+s)%4 in (0,1) else -1
                rise=R(10.2,14.4) if k else R(13.45,17.00) if ridge==1 else R(9.9,13.48)
                points=[(px+s*dx,py+dy,basez+rise*dz) for dx,dy,dz in [(1.27,.33,.31),(.34,1.02,.52),(-.22,.84,.72),(-1.25*ridge,.04,.89),(-2.64*ridge,-2.14,1)]]
                _stem(points,[1.22,1.39,1.12,.66,.027],'dune_chitin',8,1.38)
                _stem([(x,y+.94*r,z) for (x,y,z),r in zip(points,(1.22,1.39,1.12,.66,.027))],[.09,.22,.31,.25,.031],'dune_edge',6)
    obj=bpy.data.objects['Cave_%02d'%index]
    obj.data.shade_smooth()
    obj.data.set_sharp_from_angle(angle=.64)

def build(caves,ground):
    palette()
    for i,(x,y,yaw) in enumerate(caves):
        _cave(i,x,y,yaw,ground)
