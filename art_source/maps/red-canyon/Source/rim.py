"""Sandstone escarpments, talus and the mesa skyline of the south basin.
Call after geology.build(). Local coordinates use positive distance southward.
"""
from math import pi
import numpy as np
from numpy import sin, cos, abs, minimum, maximum, sqrt, clip
import geology as g
from geology import n, interp, net, shape, cloud, randomnet, ramp, ledge

# The valley opens out and then pinches just short of the great hive.
MARGIN = [(-24,91),(6,84),(40,92),(100,126),(178,163),(265,185),
          (335,190),(412,180),(484,184),(580,205),(675,230),(729,237),(795,268),
          (887,276),(958,246),(1022,249),(1130,313),(1205,327),
          (1285,342),(1360,355),(1430,339),(1555,286),(1715,282)]
# The far basin flares out beyond the narrow pass. Opposing spurs alternate.
WEST_RIM=[(617,37),(696,31),(710,54),(779,56),(788,39),(805,37),
          (825,24),(847,21),(870,36),(882,36),(887,74),(937,76),
          (948,51),(959,46),(972,50),(975,30),(1030,28),(1057,35),
          (1105,33),(1130,47),(1156,45),(1174,27),(1210,24),(1228,31),
          (1251,53),(1260,75),(1327,73),(1344,46),(1390,43),(1416,31),
          (1442,31),(1456,54),(1485,55),(1510,67),(1569,65),(1621,34),
          (1700,28)]
EAST_RIM=[(618,29),(745,32),(759,47),(777,49),(790,61),(851,64),
          (869,38),(934,34),(951,45),(976,44),(994,67),(1042,66),
          (1054,52),(1091,50),(1110,39),(1140,37),(1150,30),(1162,56),
          (1210,58),(1220,39),(1239,36),(1277,27),(1341,28),(1364,45),
          (1371,61),(1414,59),(1427,41),(1450,37),(1461,26),(1506,28),
          (1519,43),(1558,40),(1600,55),(1644,54),(1700,30)]
# Caprock elevations and fault lines. Opposing sides expose different beds.
WEST = [(-20,17),(15,39),(30,45),(34,31),(49,29),(61,21),(88,20),
        (91,29),(100,29),(112,24),(120,25),(136,28),(141,48),(179,50),
        (182,33),(190,29),(207,22),(232,30),(245,33),(252,62),(267,64),
        (272,75),(305,76),(306,62),(312,62),(317,45),(329,44),(350,29),
        (370,21),(385,28),(399,28),(414,38),(422,37),(432,57),(460,55),
        (468,41),(491,38),(509,31),(534,24),(549,39),(575,41),(584,61),
        (618,58),(624,41),(649,39),(701,25),(760,30)]
EAST = [(-20,23),(26,20),(43,27),(61,31),(69,49),(98,51),(102,44),
        (111,40),(121,22),(134,19),(165,25),(173,37),(186,38),
        (191,30),(213,30),(240,24),(252,32),(270,31),(290,21),(304,20),
        (325,30),(343,31),(349,46),(361,49),(363,62),(383,63),(393,50),
        (403,50),(407,32),(428,28),(433,20),(466,24),(473,34),(499,38),
        (525,48),(529,59),(562,62),(569,47),(578,47),(591,36),(609,19),
        (644,22),(652,37),(701,42),(760,30)]

def _edge(p):
    return interp(p,MARGIN)

def _retain(x,p):
    # Keep the foot of every projecting spur out of the central basin.
    inner=_edge(p)-8.45
    a=x-inner
    return inner+.5*(a+sqrt(a*a+6.))

def _front(side,outer=False):
    seed=133+side*41+431*outer
    if outer:
        p,t=randomnet(np.linspace(615.,1688.,235),np.linspace(0.,1.,20),seed)
        shelf_profile=EAST_RIM if side>0 else WEST_RIM
        end=ramp(p,615.,662.)*(1-ramp(p,1590.,1682.))
        cap_steps=[0.,.042,.13,.26,.4,.52,.67,.87,1.]
    else:
        p,t=randomnet(np.linspace(-19.,730.,321),np.linspace(0.,1.,34),seed)
        shelf_profile=EAST if side>0 else WEST
        end=ramp(p,-19.,9.)*(1-ramp(p,674.,728.))
        cap_steps=[0.,.019,.045,.11,.21,.33,.41,.49,.59,.65,.71,.75,.80,.88,.95,1.]
    joint=p+1.6*n(p/29,seed+.9*t)+1.4*t
    top=interp(joint,shelf_profile)
    cracks=(1-ramp(abs(n(joint/8.37,seed-5)),.036,.27))**2.1
    h=top+3.1*n(p/13.,seed)+1.84*n(joint/4.44,seed+7)-5.9*cracks
    h=(h+9)*end
    z=t*h-8.6
    base=_edge(p)
    # Bare fans of broken mudstone under stepped sandstone precipices.
    shelf=18.+8*n(p/68.,seed+7)
    talus=10.+5*n(p/19.,seed+16)
    slope=17.*ramp(z,-7.,13.)+ramp(z,8.,14.)*3.3
    crease=ramp(z,shelf-1.6,shelf+2)*3.54
    crease+=4.3*ramp(z,30.,34.)+2.7*ramp(z,47.5,50.)-1.21*ramp(z,52.,53.7)
    arc=8.+12*n(joint/51,seed+11)+5.7*n(joint/17,seed+4)
    dx=base-3.+.84*slope+arc+crease+talus*(.42+.76*n(joint/26,seed+t))
    dx+=4.32*n(joint/7,seed+t*2)+1.06*n(joint/4,seed+t*8)
    dx+=cracks*(4.4+5.33*t)
    if outer:
        dx+=10.*side*sin((p-650.)/62.)+7.*n(p/62.,seed)+6.
        dx+=9.*ramp(z,0.,20.)-11.*(1-ramp(z,-7.,9.))
    dx-=1.52*ledge(dx*side,-p,z)+1.07*n(p/8.,z*.48)+.32*n(p/2.,z*.91)
    x=side*_retain(dx,p)
    z+=.31*n(.27*p,z*.362)+1.15*n(.036*p,.05*dx)
    cliff=cloud(x,-p,z)
    # Fold the top into a broad broken table. Its back slopes into a second basin.
    _,v=randomnet(np.arange(p.shape[1],dtype=float),np.array(cap_steps),seed+11)
    u=cliff[-1:, :, 0]*side
    q=cliff[-1:, :, 1]+6.*n(p[-1:]/38.+v,seed+27)*sin(pi*v)
    w=u+v*(90.+24*n(q/28,seed+15))
    heights=cliff[-1:,:,2]
    fractures=n(w*.049,q*.038)
    abrasion=n(w*.14,q*.11)
    mask=ramp(v,0.,.075)
    worn=(heights+mask*(4.26*fractures+2.8*abrasion+1.-8.3*ramp(v,.22,.46)))
    back=(worn+8.6)*(1.-ramp(v+.12*fractures,.39,.91))-8.6
    edge_mask=(ramp(p[-1:],615.,636.)*(1-ramp(p[-1:],1650.,1688.)) if outer
               else ramp(p[-1:],-19.,-8.)*(1-ramp(p[-1:],707.,729.)))
    back=back*edge_mask-8.6*(1.-edge_mask)
    face=np.concatenate((cliff,cloud(w*side,q,back)[1:]))
    name='Rock • Sunstep fault' if side>0 else 'Rock • Red bluff'
    if outer:
        name+=' • South'
    shape(name,*net(face,flip=side<0))

def _fins(side):
    # Detached eolian fins and their lower heel blocks. (station, setback,
    # semi-widths, top elevation, summit drift, yaw).
    if side<0:
        fins=[(39,16,14,20,23,1,.12),(78,16,11,14,33,3,.36),
              (110,22,18,24,49,6,-.14),(126,18,12,16,69,2,-.25),
              (137,19,10,9,65,3,.27),(161,16,11,19,38,5,.34),
              (201,24,23,21,34,4,-.23),(235,17,14,22,48,3,-.31),
              (259,16,20,25,48,6,.29),(302,14,13,16,44,3,-.22),
              (332,18,15,12,39,2,.81),(356,14,12,19,26,4,.02),
              (387,15,16,25,45,2,-.71),(420,18,13,18,74,4,.07),
              (434,14,6,9,63,2,-.35),(451,18,18,22,43,3,.14),
              (517,14,12,29,25,4,-.59),(552,20,20,26,52,4,.49),
              (601,18,17,31,37,5,-.4),(654,17,12,24,45,6,.11)]
    else:
        fins=[(33,17,16,28,21,4,.7),(64,26,23,22,39,6,-.34),
              (89,15,14,13,35,3,.28),(101,18,13,17,43,2,-.5),
              (146,16,13,17,34,3,.15),(175,21,18,19,45,7,.6),
              (204,22,18,17,78,6,.32),(213,9,9,12,57,3,-.42),
              (226,17,8,11,69,2,.08),(253,15,13,27,30,4,-.33),
              (284,14,12,26,40,4,.33),(336,19,17,27,38,3,-.24),
              (373,17,14,22,44,5,-.74),(396,24,19,29,36,7,.16),
              (459,17,17,27,49,1,.65),(471,17,10,12,56,4,-.49),
              (510,16,16,27,36,6,.08),(564,23,22,26,45,7,.43),
              (600,18,17,20,28,6,-.13),(631,24,19,22,40,5,.73)]
    fins+=([(730,20,20,35,46,8,.35),(812,26,21,34,40,4,-.16),
            (892,20,16,24,61,6,.22),(987,20,19,30,70,7,-.52),
            (997,32,14,24,56,4,.28),(1140,25,24,37,48,5,.02),
            (1216,24,19,31,35,6,-.61),(1276,23,24,31,60,8,.19),
            (1388,22,18,26,52,5,-.4),(1447,21,23,26,43,7,.27)] if side<0 else
           [(704,16,14,22,59,5,-.23),(729,20,18,27,42,6,.01),
            (857,25,25,34,41,7,-.65),(941,22,21,27,46,6,.06),
            (1011,21,20,23,58,8,.29),(1096,23,19,26,74,7,-.08),
            (1117,21,15,17,68,4,.28),(1224,23,26,46,39,7,-.42),
            (1310,23,19,31,43,5,-.48),(1414,26,25,40,55,7,.13),
            (1502,18,16,22,34,5,-.58)])
    random=np.random.default_rng(1287+side)
    vv,ff=[],[]
    count=0
    def add(desc):
        nonlocal count
        v,f=g.tooth(*desc)
        v[:,0]=side*_retain(v[:,0]*side,-v[:,1])
        vv.append(v);ff.append(f+count);count+=len(v)
    for k,(p,d,rx,ry,h,drift,angle) in enumerate(fins):
        seed=999+side*(k+1)
        hero=h>=55
        nu,nv=(14,15) if p>670 else ((23,31) if hero else (17,17))
        add((side*(_edge(p)+d),-p,rx,ry,h,side*drift,random.uniform(-2.2,3.8),
             angle,seed,nu,nv,1.05,.26))
        for j in range(2 if hero and p<670 else 1):
            q=p+ry*random.uniform(.32,.97)*(-1 if j else 1)
            w=rx*random.uniform(.38,.66)
            add((side*(_edge(q)+w*.84),-q,w,ry*.54,h*random.uniform(.36,.64),
                side*1.83,-2.,angle+.53,seed+223+j,12,12,.73,.13))
    shape('Rock • Flint pinnacles' if side>0 else 'Rock • West needles',np.concatenate(vv),np.concatenate(ff))

def _scree(side):
    # Colluvial spurs and angular slabs fanned out from individual falls.
    rng=np.random.default_rng(3401+side)
    vv,ff=[],[]
    count=0
    for j in range(34):
        p=rng.uniform(45.,637.)
        rx=rng.uniform(4.5,16.9)
        for k in range(6):
            q=p+rng.uniform(-1.6,1.6)*rx
            w=rx*(rng.uniform(.49,.89) if k<2 else rng.uniform(.048,.36))
            cross=rng.uniform(.54,1.41)
            x=side*(_edge(q)+w+rng.uniform(-5.,8.))
            z=rng.uniform(.54,.91)*w+rng.uniform(1.7,5.74)
            a=rng.uniform(-.95,.95)
            u,t=np.meshgrid(np.linspace(0.,2*pi,7,endpoint=False),np.array([.0,.62,.86,1.]))
            u+=rng.uniform(-.18,.18,7)
            r=np.array([1.13,1.,.85,.58])[:,None]
            r=r*rng.uniform(.77,1.31,7)*rng.uniform(.91,1.115,(4,7))
            s=cos(u)*w*r
            b=sin(u)*w*r*cross
            yy=-q+b*cos(a)+s*sin(a)
            xx=side*_retain((x+s*cos(a)-b*sin(a))*side,-yy)
            zz=-4.5+(4.5+z)*t+.26*side*s+.12*b+rng.uniform(-.14,.11,7)*w*t
            verts=cloud(xx,yy,zz).reshape(-1,3)
            t=np.arange(21)
            r=t+1-(t%7==6)*7
            faces=np.concatenate((np.stack((t,r,r+7),1),np.stack((t,r+7,t+7),1),
                     np.array([[21,i,i+1]for i in range(22,27)])))
            vv.append(verts);ff.append(faces+count);count+=len(verts)
    shape('Rock • Fallen ledges '+('E' if side>0 else 'W'),np.concatenate(vv),np.concatenate(ff))

def _apron(side):
    # Slumped aprons break up the contact between vertical beds and the floor.
    # Runoff gouges troughs through the toes of the debris fans.
    seed=94+side*64
    p,t=randomnet(np.linspace(24.,675.,261),np.linspace(0.,1.,16),seed)
    u=p+1.5*n(p/29,seed+.9*t)+1.4*t
    j=1.27*n(u*.029,seed)+.73*n(u*.071,seed+5.)
    fan=ramp(j,-1.34,.63)
    cleft=abs(n(p*.078+1.27*t,seed+1.45*t))
    width=36.+11*n(u*.014,seed+.5*t)
    head=_edge(p)-8.+(1-fan)*18.+5.6*cleft
    dist=head+width*t
    x=side*dist
    y=-p+3.4*sin(t*4.4)*n(p/26,seed+2.)
    c=.54*n(p/6.,dist/8.)+.31*n(p/3.5,dist/1.82)
    height=(1.1+15.3*fan+5.23*n(p/24,seed+6)+1.42*c+4.41*cleft)
    rise=ramp(t,.025,.79)*(1.-ramp(t,.79,1.))
    z=-4.+(height+4.)*rise*ramp(p,24.,58.)*(1-ramp(p,638.,675.))+1.14*c
    x=side*_retain(dist,-y)
    v,f=net(cloud(x,y,z),flip=side<0)
    ob=shape('Rock • Talus fans '+('E' if side>0 else 'W'),v,f)
    # Sand at the tips grades into dark iron-rich scree up the slope.
    attr=ob.data.color_attributes['Col']
    buf=np.empty((len(v),4),dtype=np.float32)
    attr.data.foreach_get('color',buf.ravel())
    blend=clip((1.-ramp(t,.19,.85))*.62+.13*c,.01,.75).reshape(-1,1)
    buf[:,:3]=buf[:,:3]*(1.-blend)+np.array([.48,.277,.138])*blend
    attr.data.foreach_set('color',buf.ravel())

def _distant(south,side,index):
    # Broad mesa shoulders fall to sand, also behind the visible skyline.
    rng=np.random.default_rng(477+side*(index+4)+(11 if south else 0))
    seed=rng.integers(10,109)
    t0=np.array([0.,.08,.22,.38,.43,.48,.54,.73,.85,.93,.97,1.])
    if south:
        s,t=randomnet(np.linspace(-810.,810.,214),t0,seed)
        foot=1539.+index*131.+16*n(s/71,36.+seed)
    else:
        s,t=randomnet(np.r_[np.linspace(-299.,832.,172),np.linspace(842.,1815.,99)],t0,seed)
        foot=_edge(s)+92.+156.*index+23*n(s/68,29.+seed)
    # Tilted, jointed caprock tables with steep, short descents to saddles.
    v=s+3*n(s/39,t*1.7+seed)
    breaks=[(s[0,0],.42)]
    pos=s[0,0]
    while pos<s[0,-1]:
        h=rng.uniform(.64,1.02)
        pos+=rng.uniform(16.,87.)
        breaks.extend([(pos,rng.uniform(.29,.50)),(pos+7.,h)])
        pos+=rng.uniform(31.,138.)
        breaks.extend([(pos,h-.047),(pos+8.,rng.uniform(.33,.51))])
    cap=interp(v,breaks)+.042*n(s/12,13+seed)+.015*n(s/6,12+seed)
    base=(93.+index*39. if south else 79.+index*39.)
    if south:
        # Keep a low saddle in the skyline behind the silhouette of the hive.
        strength=ramp(abs(s),155.,400.)
        base=(47.+index*14.)*(1.-strength)+base*strength
        cap=minimum(cap,1.0)
    z=-9.+t*(base*cap+9.)
    ground=foot+base*(.39*ramp(t,0,.39)+.13*t+.07*ramp(t,.44,.53)
                 +.123*n(v/36.,seed+t)+.052*n(v/8.4,seed+.38*t))
    q=np.array([.06,.27,.54,.62,.75,.90,1.])[:,None]
    u=s[-1:]+6.*sin(pi*q)*n(s[-1:]/71,seed+q*4)
    width=112.+31*n(s[-1:]/44,seed)
    outer=ground[-1:]+q*width
    m=(z[-1:]+9.+q*8.6*n(u/41.,q*4.6))*(1.-ramp(q,.38,.93))-9.
    u=np.concatenate((s,u));w=np.concatenate((ground,outer));m=np.concatenate((z,m))
    extent=ramp(u,s[0,0],s[0,0]+65)*(1.-ramp(u,s[0,-1]-66,s[0,-1]))
    m=(m+9.)*extent-9.
    surface=cloud(u,-w,m) if south else cloud(side*w,-u,m)
    context='South' if south else ('West' if side<0 else 'East')
    shape('Distant • '+context+' Rim '+str(index+1),*net(surface,flip=(south or side<0)),far=.19+index*.17)

def build():
    start=g._count
    for s in (-1,1):
        _front(s)
        _front(s,outer=True)
        _fins(s)
        _scree(s)
        _apron(s)
        for i in range(2):_distant(False,s,i)
    for i in range(2):_distant(True,1,i)
    print('South basin rim:',g._count-start,'triangles')
