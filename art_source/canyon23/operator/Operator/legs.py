# Desert field suit lower assembly. Local dimensions in drawing units.
from math import *
U=1/440
S=1
def pt(x,y,z):
    return S*x*U,-y*U,z*U
def local(x,y,z,theta=0,slope=0):
    c,d=cos(theta),sin(theta)
    def f(u,v,h):
        u+=slope*h
        return pt(x+u*c+v*d,y+v*c-u*d,z+h)
    return f
def loft(name,rs,m,b=0,smooth=False,q=2):
    nv=len(rs[0])
    faces=[]
    for i in range(len(rs)-1):
        for j in range(nv):
            a=i*nv+j
            d=i*nv+(j+1)%nv
            faces.append((a,d,d+nv,a+nv))
    faces.extend((tuple(reversed(range(nv))),tuple(range((len(rs)-1)*nv,len(rs)*nv))))
    vs=[v for rr in rs for v in rr]
    ob=mesh(name,vs,faces,m,b*U,smooth,q)
    return ob
def sp(a,p):return copysign(abs(a)**p,a)
def tube(name,rows,m,b=0,smooth=True,n=20,p=.94,wr=0,T=pt):
    rs=[]
    for k,(h,x,y,a,d) in enumerate(rows):
        rr=[]
        for i in range(n):
            t=tau*i/n
            f=1+wr*(.038*cos(5*t+.08*h)+.026*sin(3*t-.18*h)+.018*sin(9*t+.45*h))
            g=wr*(1.9*sin(2*t+.071*h)+.79*sin(3*t-.10*h))
            xx=x+sp(cos(t),p)*a*f
            yy=y+sp(sin(t),p)*d*f
            if name=='Ballistic weave':
                if 158<h<310 or 371<h<442:
                    g+=2.45*sin(t+.051*h)+1.2*sin(3*t-.13*h)
                k=1.0-min(1,abs((h-256)/80)**3)
                yy-=max(0,sin(t))*k*5
                xx-=max(0,cos(t))*k*2
                if 300<h<437: yy=min(yy,46)
                if 160<h<216: yy=min(yy,29)
                if 318<h<418: xx=min(xx,94)
            if name=='Tension band' and 201<h<293:
                yy=min(yy, y+0.58*d)
            rr.append(T(xx,yy,h+g))
        rs.append(rr)
    return loft(name,rs,m,b,smooth)
def pad(name,F,u,v,h,w,d,l,m,b=1,q=2):
    return loft(name,[[F(u+x*w/2,v+y*d/2,h+z*l/2) for x,y in [(-1,-1),(1,-1),(1,1),(-1,1)]] for z in [-1,1]],m,b,False,q)
def cord(F,ps,r=.53,m='strap',closed=False):
    if closed:ps=ps+[ps[0]]
    line('Welt',[F(*v) for v in ps],r*U,m,6)
def bolt(F,u,v,h,r=1.3,mat='metal'):
    rod('Flush socket',F(u,v-1.6,h),F(u,v+.32,h),r*U,mat,10,.16*U)
    rod('Bolt inset',F(u,v+.29,h),F(u,v+.43,h),r*.48*U,'black',6)
def buckle(F,u,v,h,w,l,m='edge'):
    for s in (-1,1):
        pad('Buckle side',F,u+s*(w/2-.6),v,h,1.3,2.1,l,m,.45,1)
        pad('Buckle bar',F,u,v,h+s*(l/2-.6),w,2.1,1.25,m,.45,1)
    pad('Buckle pin',F,u,v+.6,h,1.55,1.25,l,m,.38,1)
def shield(name,F,outline,sections,m,b=0,sweep=0):
    rs=[]
    for row in sections:
        if len(row)==3:a,d,v=row;off=0
        else:a,d,v,off=row
        rs.append([F(u*a,v+(extra[0] if extra else 0)-sweep*abs(u*a),h*d+off) for u,h,*extra in outline])
    return loft(name,rs,m,b)
def strap(h,x,y,w,d,l,ang=1.72):
    tube('Tension band',[(h-l/2,x+.5,y,w,d),(h+l/2,x-.5,y,w,d)],'strap',.7,False,20)
    F=local(x+w*sin(ang),y+d*cos(ang),h,ang)
    pad('Adjuster backing',F,0,1.4,0,22,3,l+1,'leather',.9)
    buckle(F,-2,3.55,0,10,l+3,'metal')
    pad('Keeper',F,8,2.85,0,4.2,2.7,l+2,'leather',.55)
S=1
tube('Jacket hem',[(392,0,1,55,31),(404,0,-1,76,45),(418,0,-2,81,51),(435,0,-3,83,56),(453,0,-2,80,54),(470,0,-1,77,52),(488,0,-1,71,48)],'cloth',n=32,p=.78,wr=.4)
tube('Harness',[(458,0,0,77,58),(490,0,0,76,58)],'leather',1.8,False,32,.8)
tube('Harness webbing',[(462,0,0,78,59),(486,0,0,77,59)],'strap',1.2,False,32,.8)
for a in [0,.49,.93,-.49,-.93,2.32,-2.32,1.7,-1.7]:
    F=local(77*sp(sin(a),.8),58*sp(cos(a),.8),474,a)
    pad('Belt keeper',F,0,0,0,10,7,33,'leather',1.1)
    bolt(F,0,3.55,-8)
# Front and rear central flaps
F=local(0,59,441)
gs=[(-31,34),(31,34),(35,-20),(18,-37),(-18,-37),(-35,-20)]
shield('Guard backing',F,gs,[(1.12,1.13,-13),(1.1,1.1,0)],'leather',1.4,.15)
shield('Pelvic guard',F,gs,[(1.04,1.05,-6),(1.04,1.05,3),(.91,.93,6)],'sand_dark',1,.15)
shield('Pelvic panel',F,gs,[(.9,.92,3),(.91,.91,6.6),(.79,.81,8)],'sand',.8,.15)
for side in [-1,1]:
    pad('Latch recess',F,side*18,5,21,7.4,3.9,22,'sand_dark',1.7)
    pad('Latch',F,side*18,7,22,4.8,3,21,'leather',1.2)
    bolt(F,side*20,4.9,-19,1.25)
F=local(0,-60,450,pi)
rg=[(-34,29),(34,29),(37,-19),(29,-26),(-29,-26),(-37,-19)]
shield('Rear guard pad',F,rg,[(1.03,1.05,-12),(1.07,1.09,0)],'leather',1)
shield('Rear guard',F,rg,[(1.02,1.02,-5),(1,1,5),(.90,.90,7)],'sand',1,.13)
for side in [-1,1]:
    pad('Guard catch',F,side*24,4,22,12,6,16,'sand_dark',1.1)
    bolt(F,side*24,7,22,1.6)
    bolt(F,side*28,3.4,-17,1.5)
for S in [1,-1]:
    for x,y,az,w,d,l in [(71,30,1.03,49,26,65),(69,-36,2.22,43,23,56)]:
        F=local(x,y,457,az,.085)
        pad('Cargo pouch',F,0,4,0,w,d,l,'leather',5.9,3)
        v=d/2+4
        pad('Pouch bellows',F,0,v-1,-3,w-6,7,l-5,'clothlight',3)
        pad('Pouch flap',F,0,v+2,l*.26,w-1,9,l*.51,'leather',3.3,3)
        pad('Retainer',F,0,v+5,5,10,5,l*.78,'strap',1.4)
        strapline=[(-w*.39,v+6.6,l*.4),(-w*.39,v+6.6,6),(-w*.31,v+6.6,4),(w*.31,v+6.6,4),(w*.39,v+6.6,6),(w*.39,v+6.6,l*.4)]
        cord(F,strapline,.48,'clothlight')
        buckle(F,0,v+8,2,11,9)
        pad('Loop',F,0,v+8,-10,11,2,4,'leather',.65)
    # trouser sleeve
    tube('Ballistic weave',[
        (47,74,0,20,20),(82,73,-1,22,23),(120,72,-1,23,26),(145,71,-2,25,27),
        (159,70,-3,27,26),(166,71,-2,26,27),(169,71,-1,32,31),(175,71,-2,36,36),
        (181,70,0,36,35),(184,69,0,37,35),(188,69,-1,35,33),
        (191,69,-2,32,31),(196,69,0,34,34),(200,68,0,35,34),(204,67,0,32,32),(210,68,-1,33,32),
        (219,67,0,33,32),(224,66,2,35,31),(228,66,2,32,28),(234,65,4,34,32),
        (238,65,4,34,33),(242,64,5,32,31),(247,64,7,34,33),
        (255,64,8,33,32),(260,64,8,34,32),(264,63,8,32,32),(268,63,8,35,33),(273,63,8,33,34),(280,63,8,32,32),
        (284,62,7,34,33),(290,61,6,35,34),(294,61,6,38,38),(298,60,6,39,38),(302,60,6,35,35),(308,59,4,38,40),(311,59,4,38,40),
        (316,57,4,37,39),(326,56,4,38,39),(348,54,4,40,44),(362,52,4,41,46),
        (381,50,3,43,48),(397,48,1,45,49),(407,45,-1,46,51),(428,43,-3,45,51),
        (443,42,-2,43,50),(452,40,-2,40,47),(465,38,-1,36,45)],'cloth',n=24,p=.9,wr=1)
    cord(pt,[(87,-14,452),(89,-18,423),(89,-13,395),(87,-13,374),(86,-12,352),(83,-12,327),(84,-10,306),(85,-12,292),(82,-11,284)],.74,'clothlight')
    cord(pt,[(84,-10,241),(81,-9,223),(79,-12,199),(83,-13,186),(86,-13,175),(84,-8,169),(75,-7,157),(74,-5,130),(75,-3,84),(76,1,57)],.83,'clothlight')
    F=local(46,-51,420,pi-.16,.07)
    flap=[(-23,23),(24,23),(24,-17),(12,-23),(-22,-17)]
    shield('Rear pocket',F,flap,[(1.03,1,-14),(1,1,7)],'cloth',2.4,.22)
    shield('Rear pocket fold',F,flap,[(1.04,.49,3,14),(1.04,.46,10,14)],'clothlight',1.45,.2)
    cord(F,[(-20,3.8,14),(-20,3.8,-14),(11,5.9,-20),(21,3.5,-16),(21,3.5,14)],.62,'strap')
    strap(361,52,4,45,49,13,2.03)
    strap(324,56,4,42,44,12,2.03)
    strap(284,63,6,38,38,10,2.1)
    strap(249,64,6,36,36,10,1.97)
    strap(210,68,0,36,35,12,1.95)
    strap(146,71,-2,30,32,11,1.84)
    strap(111,72,-1,28,30,10,1.84)
    # Tactical leg plates
    F=local(52,51,362,.188,-.12)
    out=[(-28,37),(-20,46),(22,49),(29,45),(27,-37),(18,-47),(-17,-47),(-26,-39)]
    shield('Thigh mount',F,out,[(1.14,1.07,-17),(1.11,1.06,2)],'leather',1.8,.22)
    shield('Thigh armor',F,out,[(1.055,1.02,-5),(1.03,1.02,6),(.96,.97,9)],'sand_dark',1.25,.25)
    shield('Thigh cheek',F,out,[(.975,.965,4),(.952,.963,9),(.84,.9,11)],'sand',1,.25)
    # raised longitudinal step
    outline=[(-15,37),(-10,47),(14,48),(18,43),(16,-39),(11,-45),(-10,-45),(-15,-39)]
    shield('Reinforced thigh',F,outline,[(1,1,5),(1,.99,10),(.82,.92,14)],'sand',.78,.26)
    pad('Keyway surround',F,0,13,-21,10,4,31,'sand_dark',1.8)
    pad('Keyway',F,0,14,-21,7.8,4,28,'dark',1.65)
    pad('Rib',F,0,16,-22,4,2,22,'metal',.85)
    bolt(F,0,17,-31,4.3)
    for u,h in [(-20,32),(20,38),(20,-20),(-15,-38),(13,-38)]:
        bolt(F,u,11-.25*abs(u),h)
    F=local(98,12,351,pi/2-.13,-.045)
    outline=[(-22,41),(-10,56),(20,52),(24,38),(23,-61),(15,-58),(-18,-40)]
    shield('Side backing',F,outline,[(1.06,1.04,-11),(1.05,1.02,0)],'leather',1,.15)
    shield('Side plate',F,outline,[(1,1,-3),(1,1,5),(.84,.91,7)],'sand_dark',.94,.18)
    shield('Side infill',F,outline,[(.75,.92,6),(.62,.85,8)],'sand',.88,.18)
    for h in [-28,38]:bolt(F,-8,5.6,h,1.4)
    # Layered patellar protection
    F=local(63,45,258,.12,-.115)
    outline=[(-19,39),(19,39),(33,16),(32,-4),(23,-30),(10,-40),(-10,-40),(-23,-30),(-32,-4),(-33,16)]
    shield('Knee cradle',F,outline,[(1.12,1.08,-25),(1.08,1.04,-3),(.91,.97,2)],'rubber',1.8,.51)
    rr=[]
    for a,d,v,off,sweep in [(1.02,1.02,-21,0,.53),(1,1,1,0,.62),(.72,.83,9,0,.43),(.52,.61,16,2,.29),(.37,.21,19,4,.015)]:
        rr.append([F(u*a,v-sweep*abs(u*a)*(.48 if h>30 else 1),h*d+off) for u,h in outline])
    loft('Faceted kneecap',rr,'sand',.95)
    knee_slot=[(-11,1),(-9,5),(9,5),(11,1),(8,-4),(-8,-4)]
    shield('Kneecap insert',F,knee_slot,[(1,1,15,4),(.985,.90,19.5,4)],'sand_dark',.8,.06)
    for k in (-1,1):
        for h in [-18,-11]:
            bolt(F,k*(19 if h==-18 else 22),1 if h==-18 else -.9,h,1.22)
    # floating upper shin shield
    F=local(68,36,198,.148,-.08)
    outline=[(-23,27,-4),(-15,19,-2),(0,14,0),(15,19,-2),(23,27,-4),(22,-11,-4),(13,-20,-1),(0,-23,0),(-13,-20,-1),(-22,-11,-4)]
    shield('Knee apron',F,outline,[(1.08,1.08,-10),(1,1,7),(.86,.85,10)],'sand_dark',1.25,.4)
    shield('Knee apron face',F,outline,[(.93,.89,8),(.61,.71,12),(.39,.60,13)],'sand',.91,.37)
    for k in (-1,1):bolt(F,k*18,-2,-6)
    # Shin plates
    F=local(72,26,125,.157,-.04)
    outline=[(-19,37),(0,39),(19,37),(22,31),(20,-34),(0,-37),(-20,-34),(-22,31)]
    shield('Greave padding',F,outline,[(1.09,1.08,-10),(1.04,1.02,4)],'leather',1.25,.44)
    shield('Greave',F,outline,[(1.07,1.05,-6),(1,1,8),(.89,.94,11),(.54,.91,12)],'sand',.88,.43)
    for k in (-1,1):
        bolt(F,k*13,6,-29)
        for h in [-14,21]:
            T=local(72+21*k-.04*h,17-4*k,125+h,.15+k*.86,-.04)
            pad('Greave clasp',T,0,0,0,21,6,11.4,'sand_dark',1)
            pad('Greave clasp cap',T,0,3.8,0,16,3,9,'sand',.85)
            bolt(T,-3*k,5.4,0)
    F=local(74,31,83,.162,-.03)
    outline=[(-20,17),(20,17),(24,-14),(18,-11),(0,-9),(-18,-11),(-24,-14)]
    shield('Ankle panel',F,outline,[(1.09,1,-9),(1.01,1,4),(.78,.93,6)],'sand_dark',.77,.5)
    for k in [-1,1]:bolt(F,k*17,-2,-5)
    # Boots with heel cup, reinforced toe and short lug outsole
    F=local(74,0,0,.19)
    sole=[(-20,-32),(20,-32),(25,-23),(25,-7),(23,15),(24,30),(29,48),(29,70),(25,82),(15,90),(0,92),(-15,90),(-25,82),(-29,70),(-29,48),(-24,30),(-23,15),(-25,-7),(-25,-23)]
    def solepart(name,rows,mat,bevel):
        loft(name,[[F(x*a,27+(y-27)*d,z) for x,y in sole] for a,d,z in rows],mat,bevel)
    solepart('Boot sole',[(.96,.98,4),(1,1,8),(1,1,13),(.97,.99,16)],'rubber',1.0)
    solepart('Midsole',[(1,1,9),(1.01,1.005,11),(.985,.99,15)],'strap',.7)
    for i,(dy,w) in enumerate([(-25,20),(-15,24),(-5,24),(5,23),(33,24),(44,27),(55,29),(66,29),(77,26),(85,19)]):
        for sg in (-1,1):
            t=.055*sg*(1 if i<4 else -1)
            x=sg*w*.52
            def T(u,v,h):return F(x+u,dy+v+t*u,h)
            pad('Lug',T,0,0,4,w*.91,7.6,8,'rubber',.88,1)
    cord(F,[(.954*x,27+(y-27)*.969,15) for x,y in sole],.86,'leather',True)
    tube('Field boot',[(14,0,20,23,51),(19,0,20,24,51),(27,0,20,24,49),(34,0,18,24,44),
        (39,0,16,23,39),(43,0,11,23,37),(46,0,7,23,34),(51,0,3,23,32),
        (58,0,3,23,29),(63,0,2,23,28),(75,0,1,23,27),(83,0,0,22,25)],'leather',n=24,p=.64,T=F)
    tube('Toe cap',[(12,0,66,26.8,24.1),(17,0,66,27,24.5),(24,0,66,26.6,23.9),
            (30,0,65,25.9,22),(35,0,64,24.5,21.2),(38,0,63,21.5,20),(39,0,62,16,18)],'dark',n=24,p=.72,T=F)
    tube('Heel bumper',[(13,0,-12,24.5,19),(24,0,-11,25,21),(32,0,-10,24,21),(34,0,-11,23,19.5)],'strap',n=16,p=.67,T=F)
    tube('Ankle collar',[(49,0,1,25,29),(53,0,1,26.5,30.5),(61,0,1,26.8,31),(65,0,1,25,29)],'rubber',n=16,p=.85,T=F)
    for sg in [-1,1]:
        cord(F,[(sg*22,-28,16),(sg*24,-22,27),(sg*23,-17,31),(sg*24,8,35),(sg*25,19,34),(sg*26,42,18)],.8,'strap')
        cord(F,[(sg*26,50,16),(sg*26.5,50,24),(sg*22,50,34),(sg*17,50,39),(sg*12,50,41),(0,50,41)],1,'strap')
    # Instep band
    rr=[]
    for u,h,d in [(-27,18,4),(-27,32,4),(-23,42,4),(-15,46,4),(0,48,4),(15,46,4),(23,42,4),(27,32,4),(27,18,4)]:
        rr.append([F(u*(1+k*.05),43+v,h+k*(1.9 if abs(u)<24 else .85)-v*.27) for v,k in [(-5,-1),(5,-1),(5,1),(-5,1)]])
    loft('Instep webbing',rr,'sand_dark',.76)
    for sg in [-1,1]:
        def T(u,v,h):return F(sg*(27+v*.78-.62*h),43+u,36+h*.78+.62*v)
        buckle(T,0,0,0,12,10)
    for i in range(3):
        y=35-1.6*i;z=51+4*i
        cord(F,[(-17,y,z-4),(-11,y+1,z),(0,y+1,z+.8),(11,y+1,z),(17,y,z-4)],1.2,'rubber')
