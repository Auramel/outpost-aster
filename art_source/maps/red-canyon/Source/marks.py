"""Wind cut sandstone ribs and the six weathered obstacles of the outer basin."""
import math
import numpy as np
from numpy import sin, cos, pi
import geology as stone

SITES=((-47.3,55.1),(-28.2,52.4),(-8.6,54.8),(10.8,57.1),(30.7,51.6),(50.3,55.7))
centres=[(a*1.84, -44-(z-17)*2.65) for a,z in SITES]

def _combine(name,pieces):
    vv=[]; ff=[]; start=0
    for v,f in pieces:
        vv.append(v); ff.append(f+start); start+=len(v)
    return stone.shape('Rock • '+name,np.concatenate(vv),np.concatenate(ff))

def _seam(grid,peak=False,flip=False):
    v,f=stone.net(grid,flip)
    lookup=np.arange(len(v)).reshape(grid.shape[:2]);lookup[:,-1]=lookup[:,0]
    if peak: lookup[-1,:]=lookup[-1,0]
    f=lookup.ravel()[f]
    valid=np.all(f!=np.roll(f,1,1),axis=1)
    used,ind=np.unique(f[valid].ravel(),return_inverse=True)
    return v[used],ind.reshape(-1,3)

def _pow(x,pwr):
    return np.sign(x)*np.abs(x)**pwr

def _smooth_ring(path,s):
    t=np.minimum(s*(len(path)-1),len(path)-1.00001)
    i=t.astype(int);t=t[...,None]-i[...,None]
    a,b,c,d=path[np.clip(i-1,0,len(path)-1)],path[i],path[i+1],path[np.clip(i+2,0,len(path)-1)]
    return b+0.5*t*((c-a)+t*((2*a-5*b+4*c-d)+t*(3*(b-c)+d-a)))

def _bridge(ground,xc,yc,ang,path,seed,resolution,depth,main):
    # The roof, jambs and soffit are one eroded surface with no plate seams.
    path=np.array(path,dtype=float)
    u,t=stone.randomnet(np.linspace(-pi,pi,depth+1),np.linspace(0,1,resolution),seed)
    t[:,-1]=t[:,0]
    pt=_smooth_ring(path,t)
    dx,dh=np.gradient(pt[:,:,0],axis=0),np.gradient(pt[:,:,1],axis=0)
    mag=np.maximum(np.hypot(dx,dh),.0001)
    nx,nz=-dh/mag,dx/mag
    nx[:,-1]=nx[:,0];nz[:,-1]=nz[:,0]
    # The overburden is stronger in compression than the undercut softer layers.
    a,b=_pow(cos(u),.69),_pow(sin(u),.60)
    bend=1+.088*stone.n(2.5*a+2.01*b+seed,9*t)+.06*stone.n(5*b,19*t+seed)
    xx=pt[:,:,0]+nx*a*pt[:,:,2]*bend
    yy=pt[:,:,4]+b*pt[:,:,3]*bend
    z=pt[:,:,1]+nz*a*pt[:,:,2]*bend
    phase=seed*.06
    z+=.47*sin(xx*.33+yy*.31+phase)+.29*stone.n(xx*.92,yy*.41)
    yy+=.51*sin(.142*z+.31*xx+phase)
    x=xc+cos(ang)*xx-sin(ang)*yy
    y=yc+sin(ang)*xx+cos(ang)*yy
    z+=ground(xc,yc)
    trace=stone.bed(x,y,z)
    scale=1 if main else .73
    cut=scale*(.86*stone.bedrock(x,y,z)+.22*stone.n(xx*.218,trace*1.36)+.12*sin(trace*1.07))
    x+=cut*(nx*a*cos(ang)-b*sin(ang))
    y+=cut*(nx*a*sin(ang)+b*cos(ang))
    z+=cut*(.31+.64*nz*a)
    if main:
        # Keep the narrow sandstone fin off the open wash.
        x+=3.8*stone.ramp(t,.56,.69)*(1-stone.ramp(z-ground(xc,yc),9,22))
        x=np.where((t>.5)&(z<ground(xc,yc)+18.5),np.maximum(x,-114.4+.22*sin(.68*z+.25*y)),x)
    else:x=np.maximum(133.2,x)
    return _seam(stone.cloud(x,y,z),flip=True)

def _butte(ground,rng,x,y,rx,ry,rise,angle,lean,nu=17,nv=11,cap=.56):
    # A broken torsion-free column. Neighbouring columns have matching bedding
    # planes but independent fault angles and overhangs.
    seed=int(rng.integers(1,32000))
    u,t=stone.randomnet(np.linspace(-pi,pi,nu+1),np.linspace(0,1,nv),seed)
    t[:,-1]=t[:,0]
    a,b=_pow(cos(u),.66),_pow(sin(u),.69)
    h0=ground(x,y)
    base=max(1.02,rise*.23+.57)
    z=t*(base+rise)-base
    top=stone.ramp(t,cap,1)
    texture=stone.n(seed+2.2*a+t*.4,2.1*b+t*.73)
    k=(1.03-.25*stone.ramp(t,.07,.45)-.21*t)*(1-.93*top**2)
    k*=1.+texture*.19+.08*sin(seed+t*13+1.23*a)
    xx=a*rx*k+lean*t
    yy=b*ry*k
    X=x+cos(angle)*xx-sin(angle)*yy
    Y=y+sin(angle)*xx+cos(angle)*yy
    z+=h0+t*(.15*xx+.19*yy+.093*rise*stone.n(X/(rx+.1),Y/(ry+.4)))
    if rise>1.3:
        cut=stone.bedrock(X,Y,z)*min(1.1,min(rx,ry)*.31)*(1-top)
        X+=cut*(a*cos(angle)-b*sin(angle))
        Y+=cut*(b*cos(angle)+a*sin(angle))
        z+=cut*.19
    grid=stone.cloud(X,Y,z)
    grid[-1]=grid[-1].mean(axis=0)
    for p in grid[0]:p[2]=min(p[2],ground(p[0],p[1])-.16)
    return _seam(grid,True)

def _scree(parts,ground,rng,x,y,radx,rady,amount,scale):
    for i in range(amount):
        theta=rng.uniform(-pi,pi)
        d=rng.uniform(.52,1.16)
        rx=rng.uniform(.32,.68)*scale*(1.34-d)
        xx=x+radx*d*cos(theta);yy=y+rady*d*sin(theta)
        parts.append(_butte(ground,rng,xx,yy,rx,rx*rng.uniform(.6,1.7),rx*rng.uniform(.68,1.94),theta,.1*rx,7,5,.46))

def _arches(ground):
    # Profile station = along-valley offset, elevation, radial half-width,
    # transverse half-width, offset of the axial line.
    rng=np.random.default_rng(81499)
    w=[(-18,-11,11,10,1),(-19,4,10.6,8.5,1.7),(-19,14,9.3,6.6,.6),
       (-17,22,8.8,5.9,-1.2),(-13,28.6,8.6,7.3,-1.6),(-6,31.7,6.5,5.1,-.95),
       (4,31.1,4.7,3.8,.72),(10,30.4,3.64,4,.93),(16.8,28.3,3.76,3.5,.4),
       (22,25,4.26,4.43,-.26),(25,20,3.77,4.84,-.73),(26.87,14,4.31,5.19,-1.52),
       (27.84,8,3.76,6.73,-1.23),(29,2,4.58,7.62,.39),(30,-10,5.74,9.,1.)]
    west=[_bridge(ground,-140,-217,.186,w,775,111,30,True)]
    for p in [(-161,-217,8.6,7.7,21.5,.48,2.1),(-164,-211,5.2,5.9,14.4,-.14,-1.52),
              (-159,-228,6.29,5.26,16.91,-.51,2.25),(-151,-217,6.32,6.47,12,.14,-1.87),
              (-144,-214,4.38,4.36,5.96,.79,-.67),(-109,-213,4.27,5.8,15.17,.54,-1.32),
              (-106,-207,5.38,5.62,8.71,.89,-.64),(-109,-221,5.1,6.01,4.7,-.66,-1.78)]:
        west.append(_butte(ground,rng,*p,22,16,.83))
    for x,y,rx,ry in [(-157,-220,15,12),(-108,-212,6.8,10.57)]:
        _scree(west,ground,rng,x,y,rx,ry,44,2.62)
    for v,f in west[1:]:
        if v[:,0].mean()>-125:v[:,0]=np.maximum(v[:,0],-114.57)
    _combine('The long crossing',west)
    east=[]
    e=[(-30,-9,7.35,7,.2),(-28,3,7,7.51,.02),(-27.51,11.1,5.49,5.22,1.75),
       (-22,15.3,6.13,5.39,1.37),(-16,17.1,5.24,4.27,1.29),(-10,16.2,4.12,3.27,-1),
       (-5.35,11.91,4.55,4.71,-1.38),(-4.66,4,4.8,5.79,-.6),(-4.67,-9,5.58,7.19,.25)]
    r=[(-4.8,-9,6.73,7.35,-1.26),(-4.36,4,5.38,5.93,-1.35),(-3.74,9,4.97,5.76,-.88),
       (.8,12,4.43,5.91,-.93),(7,13.07,3.3,3.96,-.21),(13,12.31,3.01,4.13,.71),
       (17,10,4.44,4.93,1.61),(19.15,3,4.89,6.89,1.83),(20.2,-9,5.67,7.37,1.92)]
    for path in [e,r]:
        east.append(_bridge(ground,145,-272,pi/2-.02,path,len(east)+379,68,23,False))
    for x,y,s,h in [(149,-302,6.82,19.28),(141,-301,4.47,9.46),(150,-275,5.8,12.37),(147,-251,6,9.51),(141,-248,4.27,4.15)]:
        east.append(_butte(ground,rng,x,y,s,s*1.1,h,.44,-.69,18,14,.77))
        _scree(east,ground,rng,x,y,s+2,s+3,18,1.84)
    for v,f in east:v[:,0]=np.maximum(133.3+.14*sin(v[:,1]),v[:,0])
    _combine('Twin windows',east)

def _screens(ground):
    rng=np.random.default_rng(2859)
    # Independent local fault orientations break the otherwise repeated rhythm.
    for i,(cx,cy) in enumerate(centres):
        height=(8.66,10.93,5.15,9.1,6.22,10.4)[i]
        angle=(.91,-.24,.39,-.82,-.45,.69)[i]
        sign=(1,-1,1,-1,-1,1)[i]
        pieces=[]
        for j,(u,v,rx,ry,h,shift) in enumerate([
              (-1.6,.39,4.42,3.67,1.,1.22),(2.65,.18,4.56,3.95,.72,-.49),
              (-.89,-3.15,3.01,2.54,.55,1.28),(-4.45,1.56,2.62,2.93,.48,1.11),
              (3.67,3.07,2.98,2.57,.38,.84),(1.4,-4.3,2.86,2.42,.19,.3)]):
            u*=sign
            x=cx+u*cos(angle)-v*sin(angle)
            y=cy+u*sin(angle)+v*cos(angle)
            pieces.append(_butte(ground,rng,x,y,rx,ry,height*h*rng.uniform(.87,1.03),angle+rng.uniform(-.3,.3),shift*sign,
                                 19 if j<2 else 13,14 if j<2 else 10,rng.uniform(.58,.93)))
        _scree(pieces,ground,rng,cx,cy,7.94,7.6,34,2.69)
        for v,f in pieces:
            v[:,0]=np.clip(v[:,0],cx-8.94,cx+8.94)
            v[:,1]=np.clip(v[:,1],cy-9.14,cy+9.14)
        _combine('Wind-cut screen %02d'%(i+1),pieces)

def build(ground):
    _arches(ground)
    _screens(ground)
