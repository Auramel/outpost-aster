"""Linked valley fauna. Metres, +Y forward, Z up. No external resources.

Each actor has a body and either two alternating leg groups or two wings.
All three share the same local origin and can be articulated separately.
"""
from math import cos, sin, tau
from mathutils import Vector
import bpy
import kit

SIZES = dict(ground=3.2, shooter=3.8, ram=4.4, catapult=5.1, tank=5.0,
             super=10., flyer=3.6, kamikaze=4.6, carrier=6.2)
WINGS = dict(flyer=6.4, kamikaze=7.6, carrier=11.)
PALETTE = {
    'tissue':'251920', 'joint':'452C27', 'shell':'884320', 'crown':'AF5E25',
    'copper':'C57731', 'tip':'F4C278', 'basalt':'38252A', 'bronze':'603937',
    'tendon':'8D3A27', 'sac':'CD5522', 'silk':'A86537', 'smoke':'694138',
    'vein':'E39B44', 'glow':'FF7210', 'eye':'FFAD29'}
_cache={}
_palette={}


class Skin:
    def __init__(self):
        self.v=[]; self.f=[]; self.slots={}; self.ids=[]; self.smooth=[]
    def face(self, inds, mat, smooth=False):
        self.f.append(tuple(inds)); self.ids.append(self.slots.setdefault(mat,len(self.slots)))
        self.smooth.append(smooth)
    def strips(self, rings, materials, smooth=True):
        n=len(rings[0]); first=len(self.v)
        for pts in rings:self.v.extend(pts)
        if isinstance(materials,str):materials=[materials]*(len(rings)-1)
        for j,m in enumerate(materials):
            a=first+j*n
            for i in range(n):
                b=a+(i+1)%n
                self.face([a+i,b,b+n,a+i+n],m,smooth)
        self.face(range(first+n-1,first-1,-1),materials[0])
        last=first+(len(rings)-1)*n
        self.face(range(last,last+n),materials[-1])
    def curve(self, path, color, n=6, squash=1., smooth=True):
        """Oriented, tapering segments with transported elliptical rings."""
        rings=[]; p=[Vector(c[:3]) for c in path];u=None
        for i,c in enumerate(p):
            d=(p[min(i+1,len(p)-1)]-p[max(0,i-1)]).normalized()
            if u is None:u=Vector((1,0,0)) if abs(d.x)<.85 else Vector((0,1,0))
            v=d.cross(u).normalized();u=v.cross(d).normalized()
            rings.append([tuple(c+path[i][3]*(cos(j*tau/n)*u+sin(j*tau/n)*v*squash)) for j in range(n)])
        self.strips(rings,color,smooth)
    def oval(self,x,y,z,w,d,h,m,n=8):
        self.curve([(x,y-d,z,.18*w),(x,y-d*.64,z,.8*w),(x,y,z,w),
                    (x,y+d*.64,z,.8*w),(x,y+d,z,.18*w)],m,n,h/w)
    def scale(self,x,y,z,w,d,h,m,edge='copper',lean=0.):
        """A swept longitudinal crest and pointed lateral skirts."""
        rings=[]
        # Looking along Y, +X around to -Z produces an outward oriented ring.
        profile=[(1,-.28),(.67,-.4),(0,-.42),(-.67,-.4),(-1,-.28),
                 (-.79,.27),(-.36,.74),(0,1),(.36,.74),(.79,.27)]
        for t,k,c in [(-1.,.28,.04),(-.53,1.,.075),(-.4,.99,.14),(.48,.78,.06),(.9,.32,-.18)]:
            rings.append([(x+a*w*k+lean*t,y+t*d-.33*d*abs(a),z+h*(b*k+c)) for a,b in profile])
        self.strips(rings,[m,edge,m,m],False)
    def objdata(self,name,sx,sy,sz):
        me=bpy.data.meshes.new(name)
        me.from_pydata([(x*sx,y*sy,z*sz) for x,y,z in self.v],[],self.f)
        for m in self.slots:me.materials.append(_palette[m])
        me.polygons.foreach_set('material_index',self.ids)
        me.polygons.foreach_set('use_smooth',self.smooth)
        me.update()
        return me


def jaw(a,b,z,r,heavy=False):
    for s in (-1,1):
        a.curve([(.19*s,b-.16,z,.115*r),(.35*s,b+.12,z+.03,.115*r),
                 (.37*s,b+.28,z-.04,.085*r),(.25*s,b+.47,z-.10,.067*r),
                 (.081*s,b+.56,z-.016,.008)],['joint','crown','copper','tip'],6,.78,False)
        a.curve([(.33*s,b+.22,z-.04,.065),(.17*s,b+.29,z-.03,.01)],'tip',5)
        a.oval(.265*s,b-.128,z+.148,.102*r,.155,.095*r,'basalt',7)
        a.oval(.286*s,b-.037,z+.161,.057*r,.099,.044*r,'eye',6)
        a.curve([(.217*s,b-.15,z+.21,.038),(.39*s,b+.16,z+.37,.023),
                 (.63*s,b+.24,z+.5,.006)],'joint',4)
    if heavy:
        a.scale(0,b-.21,z+.28,.5,.5,.31,'crown','tip')
    else:
        a.scale(0,b-.175,z+.218,.312,.401,.161,'crown','copper')


def legs(a,s,j,k,heavy,low):
    e=j-1; t=1 if heavy else 0
    f=(.84 if low else 1.)*(.92 if heavy else 1.)
    y=[-.57,.012,.59][j]
    shoulder=(.39*s,y,.74*f); knee=((1.16+.14*t-.20*abs(e))*s,y+.24*e,(1.28-.06*e)*f)
    ankle=((1.49+.15*t-.16*abs(e))*s,y+.58*e,.27)
    foot=((1.58+.18*t-.12*abs(e))*s,y+.69*e+.055,.02)
    width=.11+.06*t
    def at(p,q,t,r):return (*Vector(p).lerp(Vector(q),t),r*width)
    a.curve([(*shoulder,width),at(shoulder,knee,.30,1.32),at(shoulder,knee,.74,1.18),
             (*knee,.76*width)],['joint',k,'copper'],6,.87)
    a.oval(*knee,width*1.08,width,width,'basalt',6)
    a.curve([(*knee,width*.72),at(knee,ankle,.14,1.15),at(knee,ankle,.25,1.21),
             at(knee,ankle,.67,.61),(*ankle,.46*width)],['joint','copper',k,'joint'],6,.71,False)
    a.curve([(*ankle,.57*width),at(ankle,foot,.5,.63),(*foot,.41*width),
             (foot[0]+s*.054,foot[1]+.14,.005,.006)],['joint','basalt','tip'],5)
    a.curve([at(knee,ankle,.18,.47),(knee[0]+.13*s,knee[1]+e*.14,knee[2]+.12,.007)],'tip',5)


def ground(kind):
    a=Skin();A=Skin();B=Skin()
    heavy=kind in ('tank','super','ram'); low=kind in ('ram','shooter')
    giant=kind=='super'
    shell,top=('basalt','bronze') if giant else ('shell','crown')
    z=.64 if low else .86
    a.oval(0,0,z,.715 if heavy else .533,1.08,.44 if heavy else .335,'tissue',10)
    a.oval(0,.92,z-.05,.37,.45,.27,'joint')
    jaw(a,1.21,z-.09,1.19 if heavy else 1.,heavy)
    for s in (-1,1):
        for j in range(3):
            legs(A if (s==1)==(j%2==0) else B,s,j,shell,heavy,low)
        for j in range(2):
            a.oval(.51*s if not heavy else .68*s,-.30+.54*j,z,.073,.15,.059,'glow',6)
    if kind=='ground':
        a.scale(0,-.56,z+.22,.52,.62,.406,shell)
        a.scale(0,.16,z+.25,.714,.91,.46,top,'tip')
        for s in (-1,1):
            a.curve([(.11*s,-.58,z,.21),(.186*s,-1.03,z+.23,.173),
                     (.24*s,-1.32,z+.62,.136),(.28*s,-1.33,z+.97,.091),
                     (.42*s,-1.16,z+1.27,.009)],['joint',shell,'copper','tip'],7,.72)
            a.curve([(.49*s,.26,z+.32,.106),(.813*s,-.47,z+.5,.014)],'tip',6)
    elif kind=='shooter':
        for j in range(4):
            y=-.82+j*.445
            a.scale(0,y,z+.23,.46+.095*j,.53,.27,top if j==3 else shell)
            for s in (-1,1):
                a.curve([(.24*s,y,z+.37,.122),(.4*s,y-.28,z+.68,.068),
                         ((.49+.064*j)*s,y-.68,z+.93+.13*j,.006)],['basalt','tip'],6)
        for s in (-1,1):
                a.curve([(.36*s,.89,z,.123),(.431*s,1.14,z+.035,.101),
                         (.51*s,1.34,z+.09,.07)],['tendon','copper'],6)
    elif kind=='ram':
        for j in range(3):a.scale(0,-.75+.42*j,z+.23,.67+.083*j,.53,.355,shell)
        a.scale(0,.85,z+.46,1.125,.97,.56,top,'tip')
        for s in (-1,1):
            a.curve([(.27*s,.65,z+.64,.173),(.30*s,1.17,z+.58,.157),
                     (.11*s,1.76,z+.36,.08),(.024*s,2.1,z+.41,.006)],['copper',shell,'tip'],7)
            a.curve([(.74*s,.39,z+.4,.198),(1.05*s,.52,z+.29,.147),
                     (1.19*s,.9,z+.22,.009)],['copper','tip'],6)
    elif kind=='catapult':
        for j in range(3):a.scale(0,-.79+j*.649,z+.234,.62+j*.04,.62,.3,shell)
        a.curve([(0,-.43,z+.16,.32),(0,-1.03,z+.36,.28),(0,-1.33,z+1.11,.22),
                 (0,-1.16,z+1.61,.175),(0,-.94,z+1.88,.184)],['joint',shell,'joint','crown'],8)
        for s in [-1,1]:
            a.curve([(.26*s,-.84,z+.32,.135),(.223*s,-1.295,z+1.06,.106),
                     (.172*s,-1.165,z+1.58,.08),(.25*s,-1.,z+1.9,.075)],['crown','shell','tip'])
        rings=[]
        for r,h in [(.084,1.7),(.452,1.94),(.55,2.23),(.48,2.23),(.388,1.99),(.05,1.86)]:
            rings.append([(r*cos(i*tau/10),-.94+r*sin(i*tau/10),z+h) for i in range(10)])
        a.strips(rings,[shell,'crown','tip','tendon','tissue'])
    else:
        a.oval(0,-.26,z+.156,.899,1.27,.73,'joint',10)
        for j in range(4):
            y=-1.+.535*j
            w=[.74,1.,1.04,.91][j]
            a.scale(0,y,z+.53,w,.677,.591*w,top if j in (0,3) else shell)
            for s in (-1,1):
                a.scale(s*w*.83,y-.076,z+.151,.34,.54,.35,shell,'copper',-s*.15)
                if giant:
                    a.curve([(.363*s,y,z+.75,.193),(.482*s,y-.231,z+1.21,.091),
                             (.578*s,y-.334,z+1.39,.012)],[top,'copper'],7,.76,False)
        a.scale(0,1.007,z+.33,.78,.54,.53,top,'tip')
        for s in [-1,1]:
            a.curve([(.32*s,1.09,z+.09,.148),(.624*s,1.35,z+.13,.103),
                     (.686*s,1.69,z+.38,.017)],[shell,'tip'],7)
    return dict(body=a, legA=A, legB=B)


def wing(a,s,offset,length,depth,bend,back=False):
    """Continuous cambered wing, copper rim and tapered radial veins."""
    def at(t,f):
        span=.21+length*t
        chord=depth*(.19+.83*sin(t*3.13)**.68)
        leading=offset+bend*t+.26*depth*sin(t*3.13)
        z=.075+.24*sin(t*3.24)+.08*sin(f*3.14)+.1*t-.18*t*f
        if back:z-=.1
        return s*span,leading-f*chord,z
    stations=(0.,.21,.4,.56,.71,.86,.97,1.)
    # Boundary order around wing section, oriented along the span.
    profile=[(0.,0.),(.08,.02),(.38,.009),(.72,.006),(1.,0.),(.62,-.016),(.12,-.018)]
    rings=[]
    for t in stations:
        ring=[]
        for f,thickness in profile:
            x,y,z=at(t,f)
            ring.append((x,y,z+thickness))
        rings.append(ring if s>0 else list(reversed(ring)))
    a.strips(rings,['joint','smoke','silk','silk','silk','smoke','copper'],False)
    for f,base,col in [(0,.106,'copper'),(.82,.034,'bronze')]:
        path=[(*at(t,f),base*(1.12-.856*t)) for t in stations]
        a.curve(path,col,5)
    for i,t in enumerate((.21,.41,.61,.8)):
        p=(*at(t,.035),.038-.003*i)
        m=(*at(t+.10,.393),.023)
        q=(*at(t+.185,.98),.009)
        a.curve([p,m,q],'bronze',4)
        a.curve([m,(*at(t+.066,.925),.008)],'vein',4)


def air(kind):
    a=Skin();A=Skin();B=Skin()
    large=kind=='carrier'
    thin=kind=='flyer'
    r=.475 if large else .36
    a.oval(0,.29,0,r,.76,.35,'tissue',9)
    a.oval(0,.85,-.055,.33,.442,.284,'joint',8)
    jaw(a,1.08,-.12,.91)
    a.scale(0,.42,.183,r+.065,.65,.324,'shell','copper')
    if thin:
        a.curve([(0,-.08,.005,.264),(0,-.66,-.039,.28),(0,-1.13,-.29,.214),
                 (0,-1.51,-.687,.112),(0,-1.64,-1.116,.038)],['joint','crown','shell','tip'],8)
        for j in range(3):a.scale(0,-.39-.35*j,.214-.117*j,.364-.051*j,.349,.16,'crown')
    elif not large:
        a.oval(0,-.823,-.098,.572,.997,.62,'sac',12)
        for j in range(4):
            w=[.43,.548,.612,.516][j]
            y=-1.413+j*.38
            a.scale(0,y,.163,w,.437,.327,'bronze','copper')
            for s in [-1,1]:
                a.curve([(.15*s,y,.335,.043),(w*s,y-.12,.06,.052),(.866*w*s,y-.16,-.418,.043),
                         (.18*s,y-.102,-.67,.019)],'basalt',5)
        for s in (-1,1):
            a.curve([(.374*s,-1.21,.008,.057),(.266*s,-1.618,-.039,.034),
                     (.166*s,-1.83,-.263,.008)],'glow',5)
    else:
        a.oval(0,-.42,.03,.565,1.136,.433,'joint')
        for j in range(4):
            a.scale(0,-1.22+.42*j,.294,.468+.073*j,.541,.27,'shell','copper')
        for s in (-1,1):
            for j in range(2):
                y=-.775+j*1.12
                a.curve([(.382*s,y,.156,.132),(.672*s,y-.172,-.42,.11),
                         (.56*s,y-.116,-1.021,.067),(.20*s,y,-1.18,.014)],
                        ['shell','basalt','tip'],6)
                a.curve([(.57*s,y-.18,-.973,.049),(.344*s,y-.255,-1.144,.008)],'tip',5)
        a.curve([(0,-.9,.05,.22),(0,-1.56,-.075,.152),(0,-1.83,-.31,.016)],'copper',6)
    for s,w in [(-1,A),(1,B)]:
        for j in range(2):
            by=.032+.34*j
            a.curve([(.156*s,by,-.162,.039),(.366*s,by-.195,-.342,.065),
                     (.312*s,by-.46,-.638,.012)],'joint',5)
        a.oval(.32*s,.30,.112,.129,.288,.137,'crown',7)
        if thin:
            wing(w,s,.69,2.77,1.043,.114)
        elif not large:
            wing(w,s,.77,2.78,.975,.097)
            wing(w,s,.076,2.39,.782,-.85,True)
        else:
            wing(w,s,.815,2.84,.981,.227)
            wing(w,s,-.048,2.62,1.113,-.824,True)
    return dict(body=a,left=A,right=B)


def _template(kind):
    pieces = air(kind) if kind in WINGS else ground(kind)
    points=[p for m in pieces.values() for p in m.v]
    length=max(p[1] for p in points)-min(p[1] for p in points)
    width=max(p[0] for p in points)-min(p[0] for p in points)
    sy=SIZES[kind]/length
    sx=WINGS[kind]/width if kind in WINGS else sy
    return {part:m.objdata('Fauna • '+kind+' • '+part,sx,sy,sy) for part,m in pieces.items()}


def spawn(kind,idx,x,y,z,yaw,scale=1.):
    """Create one linked three-object animal, returning [body, A, B]."""
    if not _palette or not bpy.data.materials.get('Fauna • shell'):
        _cache.clear();_palette.clear()
        for key,col in PALETTE.items():
            _palette[key]=kit.mat('Fauna • '+key,col,0.0,.38 if key not in ('joint','tissue') else .61,
                                  2.45 if key=='eye' else .91 if key=='glow' else 0.)
    if kind not in _cache:
        _cache[kind]=_template(kind)
    group=kit.coll('20 | Swarm • '+kind)
    actors=[]
    for part,mesh in _cache[kind].items():
        obj=bpy.data.objects.new('Swarm_%d_%s'%(idx,part),mesh)
        group.objects.link(obj)
        obj.location=(x,y,z)
        obj.rotation_euler.z=yaw
        obj.scale=(scale,scale,scale)
        actors.append(obj)
    return actors
