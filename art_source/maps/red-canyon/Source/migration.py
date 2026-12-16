"""Looping art-preview paths in the valley. Coordinates in Blender world space.

Twelve cave mouths grow out of the same colony. Each splits into two
continuous paths. The heavy silhouette leaves through the wider of the
two central mouths before taking its own course. The original game handles combat and AI.
"""
import json
from math import atan2, cos, sin, sqrt
from random import Random
import numpy as np
from basin import LANES, site
from colony import caves
import basin, marches
from fauna import spawn

# Last turns on the near side of the valley. The route from
# the western outlet bends under the high arch. The eastern one loops outside
# both windows. The narrower inside lanes wind through the sandstone.
TURNS=[
 [(-122,-365),(-103,-344),(-105,-309),(-96,-262),(-94,-225),(-95,-198)],
 [(-91,-354),(-80,-335),(-88,-303),(-76,-271),(-68,-231)],
 [(-47,-383),(-25,-358),(-22,-337),(-32,-311),(-31,-263)],
 [(-18,-362),(-9,-342),(-14,-308),(-6,-281),(5,-240)],
 [(21,-355),(7,-333),(10,-312),(18,-271),(13,-224)],
 [(44,-364),(21,-340),(20,-311),(36,-262),(33,-230)],
 [(92,-356),(86,-317),(91,-291),(78,-257),(74,-225)],
 [(122,-376),(103,-349),(103,-318),(118,-298),(113,-257)],
 [(-153,-307),(-148,-283),(-132,-254),(-135,-229),(-135,-213),(-132,-198)],
 [(-69,-301),(-67,-277),(-75,-256),(-80,-224)],
 [(56,-287),(53,-269),(41,-242),(48,-218)],
 [(155,-317),(166,-305),(165,-278),(162,-248),(144,-223)]
]
# Offset the shared corridors slightly. These four junctions are shared by
# different cave mouths in the game and would otherwise march in single file.
OFFSETS=[3.5,3.8,0,-3.9,3.1,-3.84,0,-4.,-3.1,-3.38,1.15,3.72]
ENDS=[-55,-44,-28,-10,3,14,39,52,-61,-35,26,59]
# Formation snapshots, spaced in time rather than forming an even grid.
# G ground, S shooter, R ram, C catapult, T tank.
PACKS=[
 [('S',.074),('G',.104),('G',.825),('T',.793)],
 [('R',.256),('G',.311),('G',.881),('S',.866)],
 [('G',.035),('S',.199),('T',.525),('G',.486)],
 [('C',.177),('G',.255),('G',.846),('G',.898)],
 [('G',.063),('C',.437),('G',.554),('S',.672)],
 [('S',.278),('G',.482),('G',.528),('R',.900)],
 [('T',.003),('S',.0104),('G',.01625),('R',.0245),('G',.865),('G',.62)],
 [('G',.103),('G',.126),('T',.474),('S',.561)],
 [('G',.051),('R',.363),('G',.421),('G',.58)],
 [('G',.031),('C',.064),('S',.095),('G',.247),('G',.675)],
 [('R',.082),('G',.269),('T',.397),('G',.944)],
 [('S',.214),('G',.366),('G',.591),('G',.765)]
]
KINDS=dict(G='ground',S='shooter',R='ram',C='catapult',T='tank')


def _spline(waypoints):
    """Cubic Hermite interpolation with tangents bounded by local arc length."""
    p=np.asarray(waypoints,float)
    vec=p[1:]-p[:-1]
    d=np.linalg.norm(vec,axis=1)
    assert min(d)>.1
    u=vec/d[:,None]
    t=np.concatenate((u[:1],.5*(u[:-1]+u[1:]),u[-1:]))
    t*=np.minimum(np.r_[d[0],d],np.r_[d,d[-1]])[:,None]
    pieces=[]
    for i,dist in enumerate(d):
        f=np.linspace(0,1,int(dist*3+9),endpoint=False)[:,None]
        pieces.append((1-f)**2*((1+f*2)*p[i]+f*t[i])+f**2*((3-2*f)*p[i+1]+(f-1)*t[i+1]))
    return np.concatenate([*pieces,p[-1:]])


def _uniform(a,step=1.):
    s=np.r_[0,np.cumsum(np.linalg.norm(np.diff(a,axis=0),axis=1))]
    samples=np.linspace(0,s[-1],1+int(round(s[-1]/step)))
    return np.column_stack([np.interp(samples,s,x) for x in a.T])


def ground(x,y):
    return basin.ground(x,y) if y >= -592.1 else marches.height(x,y)


# The arcade is indexed west to east, the old fan near the gate is not.
DEST = (8,0,1,9,2,3,4,5,10,6,7,11)
def _walk(i,side):
    port=5 if i==12 else i
    x,y,yaw=caves[port]
    knots=[(x-sin(yaw)*d,y+cos(yaw)*d) for d in (-5.5,1.3,7.2,15)]
    # Follow the broken ridge into the salt pan. The long crossing is
    # curved, with both shared meanders and individual departures.
    lane=(port-5.5)/5.5 if i!=12 else -.162
    for j,(d,width,dx) in enumerate([(1135,151,-1),(1054,139,-7),(969,128,9),
                  (904,124,11),(802,133,-4),(722,128,-10),(622,134,5),
                  (552,142,8),(469,149,-2)]):
        wave=sin(i*1.63+j*1.27)
        px=lane*width+dx+5.9*wave+2.7*sin(port*.74-j*.83)
        knots.append((px,-d+8.9*cos(i*1.64+j*.95)))
    if i==12:
        x=site(LANES[2],109)[0]
        knots.extend([(-37,-396),(-39,-345),(x,-288),(x,-240),(x,-191),(x,-153),(x,-122),(-27,-89),(-19,-56)])
    else:
        branch=DEST[i]
        knots.extend(TURNS[branch])
        lane=site(LANES[branch],73)[0]+OFFSETS[branch]
        if branch==8:knots.extend([(-128,-175),(-124,-147),(-108,-115)])
        else:knots.extend([(lane,-191),(lane,-163),(lane,-136)])
        knots.extend([(lane*.74+ENDS[branch]*.26,-106),(lane*.32+ENDS[branch]*.68,-81),
                      (ENDS[branch],-56-2.2*(branch%3))])
    pts=_uniform(_spline(knots),.85)
    if side:
        along=np.arange(len(pts),dtype=float)*.85
        dx,dy=np.gradient(pts,axis=0).T
        ripple=1.18+np.sin(.072*along+i*.7)*.75+.39*np.sin(along*.167+4*i)
        amp=np.interp(along,[0,8,19,57],[0,.68,1.67,1.53])
        if i==6:amp=np.interp(along,[0,6,12,22,47],[0,1.32,2.4,2.84,1.67])
        offset=side*amp+np.minimum(1,along*.024)*(ripple-1.18)
        if i==0:offset*=np.interp(pts[:,1],[-254,-238,-204,-180],[1,.54,.54,1])
        pts+=np.column_stack([dy,-dx])*(offset/np.hypot(dx,dy))[:,None]
    # Sample the floor triangle under the carapace. A three-point filter
    # rounds only the abrupt changes of slope at the edges of sand facets.
    heights=np.array([ground(x,y) for x,y in pts])
    soft=np.convolve(np.pad(heights,1,mode='edge'),[.21,.58,.21],mode='valid')
    path=_uniform(np.column_stack([pts,soft]),1.)
    # Fit the body over a footprint so that steep banks don't leave one
    # tripod suspended in air. The roll stays separate from path coordinates.
    dx,dy,dz=np.gradient(path,axis=0).T
    span=3.45 if i==12 else 1.53
    k=span/np.hypot(dx,dy)
    left=np.array([ground(x-u,y+v) for (x,y,_),u,v in zip(path,dy*k,dx*k)])
    right=np.array([ground(x+u,y-v) for (x,y,_),u,v in zip(path,dy*k,dx*k)])
    rise=(left-right)*np.hypot(dx,dy)
    roll=np.arctan2(rise,2*span)
    roll=np.convolve(np.pad(roll,1,mode='edge'),[.22,.56,.22],mode='valid')
    path[:,2]=.34*(left+right)+.32*path[:,2]-.01
    path[:,2]=np.convolve(np.pad(path[:,2],1,mode='edge'),[.27,.46,.27],mode='valid')
    return path,roll


def _flight(i,nest):
    x,y,z=map(float,nest)
    a=1 if i%2 else -1
    drift=9*sin(i*3.48)
    # Rise out of the nursery first. Even the closest mouths have room
    # to clear the southern rim before reaching the long crossing.
    knots=[(x,y,z),(x+a*1.1,y+1.6,z+8),(x+a*3.8,y+12,z+19),
           (x+a*8,y+28,max(91+1.5*(i%4),z+25))]
    # The flight lines broaden over the high ridge, then recombine as they
    # descend into the valley. Stagger turns across the width of the flock.
    for j,station in enumerate((-1130,-983,-862,-741,-632,-534)):
        bank=sin(i*2.15+j*1.74)
        across=x*(1+.14*sin(j*.92)) + 21*bank + drift
        h=103+9*sin(i*1.93+j*1.22)+4*cos(j*.85)
        knots.append((across,station+12*cos(i*1.7+j*.94),h))
    knots.extend([(x*.92+drift,-451,74+3*(i%4)),
           (x*.78+drift,-363,44+4*(i%4)),
           (x*.7+a*8,-314,27+3*(i%5)),(x*.59-a*12,-255,23+5*(i%4)),
           (x*.63+drift,-194,30+4*cos(i)),(x*.5+drift*1.78,-137,24+4*(i%4)),
           (x*.42-a*9,-96,32+4*(i%3)),(x*.35,-56,31.+3*(i%5))])
    return _uniform(_spline(knots))


def _position(path,phase):
    q=(len(path)-1)*phase
    j=int(q);f=q-j
    p=path[j]*(1-f)+path[j+1]*f
    d=path[j+1]-path[j]
    return p,-atan2(d[0],d[1]),atan2(d[2],sqrt(d[0]**2+d[1]**2))


def build(nests):
    assert len(nests)==13
    rng=Random(71231)
    paths=[];agents=[];rolls=[]
    def include(p):
        if isinstance(p,tuple):
            p,roll=p
            rolls.append(np.round(roll,4).tolist())
        paths.append(np.round(p,4))
        return len(paths)-1
    def add(kind,route,duration,phase,scale):
        agents.append(dict(kind=kind,path=route,duration=duration,phase=phase,scale=round(scale,3)))
    for i,pack in enumerate(PACKS):
        lanes=[include(_walk(i,s)) for s in (-1,1)]
        for j,(k,phase) in enumerate(pack):
            add(KINDS[k],lanes[j%2],168.,phase,rng.uniform(.91,1.12))
    add('super',include(_walk(12,0)),168.,.86,1.)
    phases=[.024,.334,.485,.907,.277,.764,.0025,.423,.859,.638,.136,.045,.527]
    secondary=[.843,.351,.941,.169,.806,.893,.784,.014,.957,.583]
    for i,nest in enumerate(nests):
        k=include(_flight(i,nest))
        duration=84.
        kind='carrier' if i in (0,5,8) else 'kamikaze' if i in (1,3,4,9) else 'flyer'
        add(kind,k,duration,phases[i],rng.uniform(.96,1.11))
        if i<len(secondary):
            add('kamikaze' if i in (2,7) else 'flyer',k,duration,secondary[i],rng.uniform(.92,1.11))
    for idx,agent in enumerate(agents):
        p,yaw,pitch=_position(paths[agent['path']],agent['phase'])
        objects=spawn(agent['kind'],idx,*p,yaw,agent['scale'])
        key=agent['path']
        bank=0.
        if key<len(rolls):
            bank=float(np.interp(agent['phase']*(len(rolls[key])-1),np.arange(len(rolls[key])),rolls[key]))
        for ob in objects:
            # Rz(yaw) Rx(pitch) Ry(bank) in Blender's intrinsic coordinates.
            ob.rotation_mode='YXZ'
            ob.rotation_euler=(pitch,bank,yaw)
    data={'paths':[p.tolist() for p in paths],'agents':agents,'rolls':rolls}
    with open('swarm.json','w',encoding='utf-8') as file:
        json.dump(data,file,separators=(',',':'),allow_nan=False)
    return data
