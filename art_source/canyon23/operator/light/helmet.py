"""Refit the existing KZ-05 helmet from the hash-locked source mesh.
Construction coordinates in this module are (right, up, forward), in mm.
The factory tag, visor and original comms system stay on the original rig.
"""
from geo import *
from vest import grid,cord,rr,pad
from array import array
from itertools import chain
from functools import lru_cache
import mic
H=48

def finish(k):
    return {0:'camo',1:'sandcloth',5:'web',8:'dark',12:'rubber',13:'flank',14:'steel',15:'black',16:'visor',17:'shell'}.get(k,k)

# Vertex islands in the original GLB. The build checks the full source hash
# before accessing these ranges. Each split also checks every triangle below.
# Remove old forehead keeper, proud cheek blades, pointed chin, old latch.
cut={
 17:[(1528,3060),(3528,4886),(9700,10301),(10529,11199),(11415,11628)],
 13:[(1292,2570),(5010,6542)],
 9:[(2644,2900),(3132,3540)],
 6:[(516,732),(964,2034)],
 14:[(1144,1378),(2726,3446)],
 15:[(4186,4552),(6592,7628)],
 8:[(3400,3616)]}
# Retain the game's glass, reflector, knurled lens ring and bezel.
# Remove the old battery tube, rail mount, screws and pressure switch.
for key,old in {12:(2082,2745),13:(526,718),14:(776,924),15:(3416,3848),9:(2320,2644),8:(444,704),6:(256,516)}.items():
    cut.setdefault(key,[]).append(old)
lamp={14:(924,1144),15:(3848,4186),8:(704,2680),16:(0,214)}
def fit(x,y,d):
    r=abs(x)
    s=1 if x>=0 else -1
    # Leave the lens and its compression seal in bind space. Move the
    # earcups inboard and taper the lower wings independently of the crown.
    low=1-smooth(1652,1719,y)
    side=1-smooth(30,66,d)
    crown=smooth(1782,1836,y)
    taper=smooth(34,107,r)
    unload=(.073*crown+.13*side*(1-crown)*smooth(41,106,r))
    pinch=.177*low*(1-side*.25)*taper
    shift=max(unload,pinch)*r+max(0,r-99)*.045
    x=s*(r-shift)
    # Trim the nose bridge and roll the mask back to meet the jaw.
    slope=1-smooth(1670,1720,y)
    d-=smooth(47,115,d)*(11.4*slope+11.5*(1-smooth(1610,1661,y))+3.9*smooth(1670,1695,y)*(1-smooth(1695,1718,y))*(1-smooth(10,38,r)))
    # Shorten the lower peak. Protect the face of the rear stamp.
    y+=smooth(28,114,d)*3.1*(1-smooth(1617,1658,y))
    return x,y,d

def torch(x,y,d):
    # Centre of optical axis on the brow, over the centre of the visor.
    return (x+126)*.72,1818+(y-1797)*.72,128+(d-75.6)*.67

@lru_cache(None)
def map_point(x,y,d,t):
    fn=torch if t else fit
    pos=fn(x,y,d)
    # Inverse transpose via cofactors to keep split tangents and thin trim.
    a=sub(fn(x+.015,y,d),pos)
    b=sub(fn(x,y+.015,d),pos)
    c=sub(fn(x,y,d+.015),pos)
    return (pos,cross(b,c),cross(c,a),cross(a,b))

def refit(P):
    for i in range(0,len(P),3):
        x,y,d=fit(P[i]*1000,P[i+1]*1000,-P[i+2]*1000)
        P[i]=x*.001;P[i+1]=y*.001;P[i+2]=-d*.001

def partition(k,P,I,N,U,C,J,W,out):
    # Discard internal parting faces on the joined stamped mask. The
    # original export capped the ends of each section independently. Their
    # centres would poke through the cheek when the nose is pushed back.
    hidden=set()
    if k==17:
        for j in range(0,len(I),3):
            abc=I[j:j+3]
            if not all(6568<=i<10818 for i in abc):continue
            if all(abs(N[3*i])>.92 for i in abc) and max(abs(P[3*i]) for i in abc)<.036:
                if max(abs(P[3*i]) for i in abc)>.022 or max(abs(P[3*i]) for i in abc)<.001: hidden.add(j)
    groups={}
    span=lamp.get(k,(-1,-1))
    by={}
    for i in range(len(P)//3):
        if any(a<=i<b for a,b in cut.get(k,())):continue
        x,y,d=P[3*i]*1000,P[3*i+1]*1000,-P[3*i+2]*1000
        key=finish(k)
        if k==16:
            U[2*i]=.5+(x+126)/28
            U[2*i+1]=.5-(y-1797)/28
        if k==17 and i<1528:
            key='veil'
            t=acos(min(1,(y-1750)/122));a=atan2(x/106,(d-5)/119)
            U[2*i]=.61+sin(a)*t*.337
            U[2*i+1]=.39+cos(a)*t*.337
        if k in (0,1,5):
            factor={0:1.04,1:1.38,5:1.9}[k]
            U[2*i]*=factor;U[2*i+1]*=factor
        if k!=18:
            pos,a,b,c=map_point(x,y,d,span[0]<=i<span[1])
            nx,ny,nz=N[3*i:3*i+3]
            normal=unit(add(add(scale(a,nx),scale(b,ny)),scale(c,-nz)))
            for q in range(3):
                P[3*i+q]=pos[q]*(.001 if q<2 else -.001)
                N[3*i+q]=normal[q]*(1 if q<2 else -1)
        if k==17 and 6568<=i<10818:
            U[2*i]=.44+x/226;U[2*i+1]=.7-y/226
            # Leave through-hole walls hard. Roll the faceted cheek skin
            # into one stamping with a low ridge along the centreline.
            if nz<-.62:
                r=abs(x)
                core=smooth(1646,1692,y)*(1-smooth(1714,1736,y))
                n=unit((x/85+copysign(.24,x)*core*smooth(1,21,r)*(1-smooth(21,43,r)),.34*smooth(1702,1736,y)-.27*(1-smooth(1650,1696,y)),-1))
                for q,v in enumerate(n):N[3*i+q]=v
        by[i]=key
        groups.setdefault(key,[]).append(i)
    for key,ids in groups.items():
        ref={j:i for i,j in enumerate(ids)}
        def compact(a,dim):return array(a.typecode,chain.from_iterable(a[dim*i:dim*i+dim] for i in ids))
        idx=array('I')
        for i in range(0,len(I),3):
            a,b,c=I[i:i+3]
            assert by.get(a)==by.get(b)==by.get(c),(k,i,a,b,c)
            if a in ref and i not in hidden:idx.extend((ref[a],ref[b],ref[c]))
        out(key,compact(P,3),idx,compact(N,3),compact(U,2),compact(C,4),compact(J,4),compact(W,4))

def wrap(u,y,h=0):
    return (108+h)*sin(u/108),y,6+(130+h)*cos(u/108)
def mask(u,y,h=0):
    x,y,d=wrap(u,y,h-3)
    ridge=min(1.,max(0.,(35-abs(u))/23))
    r=max(0.,min(1.,(1735-y)/20,(y-1640)/52))
    return x,y,d+ridge*r*13-max(0.,(1685-y)*.13)
def bolt(at,x,y,d,r=3.0):
    # Elastomer recess, satin ring and a recessed hexagonal drive.
    def ring(key,profile,n):
        grid(key,[[at(x+cos(tau*i/n)*a,y+sin(tau*i/n)*a,b+d) for i in range(n+1)] for a,b in profile],None,H,cap=True)
    ring('rubber',[(r*1.26,-1.7),(r*1.26,.05),(r*1.1,.37)],14)
    ring('steel',[(r*1.04,.13),(r,.62),(.80*r,.93),(.49*r,.93),(.39*r,.62)],14)
    ring('black',[(r*.38,.59),(r*.45,.8)],6)
def jaw():
    # A continuous swept guard, bridging the old visible steps on the
    # lateral plates. Shape each station along the opening independently.
    for sign in (-1,1):
        for mat,off,thick in [('rubber',-2,-.8),('flank',0,1.9),('shell',3,4.7)]:
            rows=[]
            for j in range(26):
                t=j/25
                y=1620+110*t
                inside=28+65*t**1.36+off
                outside=76+65*t+6*sin(pi*t)-off
                edge=y+off*(1-2*t)
                depth=thick+2.2*sin(pi*t)+5.0*(1-smooth(.03,.24,t))
                a=inside;b=outside
                roll=5.5+2*cos(pi*t)
                # Foot curves toward the chin cup, temple sweeps aft.
                seq=[(a+1,-13),(a,-4),(a,depth-2),(a+.5,depth-.85),(a+2,depth),(a+roll,depth+.2),(.55*a+.45*b,depth+1.05),(b-10,depth+.75),(b-3,depth-2.45),(b-.4,depth-4.9),(b,depth-7.5),(b,-14),(a+1,-13)]
                row=[]
                for u,h in seq:
                    k=(u-a)/(b-a)
                    v=edge+k*(15*(1-t)**3-6*t**4)
                    row.append(mask(sign*u,v,h))
                rows.append(row if sign==1 else row[::-1])
            grid(mat,rows,None,H,cap=True)
        for u,y,v,r in [(119,1711,6.8,3.8),(81,1655,7.8,3.1),(39,1707,0,3.3)]:bolt(mask,sign*u,y,v,r)
    # Rounded continuous lower chin cup with a short rubber return.
    for key,h in [('rubber',-2.3),('shell',0)]:
        rows=[]
        for i in range(41):
            u=(i-20)*3.15;a=abs(u)
            lo=1614+3.1*exp(-a*a/170)+19*smooth(28,78,a)+h
            hi=1633+2*smooth(12,21,a)+11*smooth(32,66,a)
            e=10.-8*smooth(30,57,a)+h
            row=[mask(u,y,d) for y,d in [(lo+6,-30),(lo+1,-24),(lo,-14),(lo+1,e-5),(lo+2,e-2.1),(lo+4,e-.6),(lo+7,e),(hi-2,e+.2),(hi-.7,e-.75),(hi,e-2),(hi,-15),(lo+6,-30)]]
            rows.append(row)
        grid(key,rows,None,H,cap=True)
    # The upper guard forms a shallow, uninterrupted trapezoidal nose.
    panel('shell',mask,[(-20,1718),(-14,1725),(-7,1727),(7,1727),(14,1725),(20,1718),(17,1707),(-17,1707)],-6,1.15,1.65)
    for sign in (-1,1):
        # Fine recessed channel at the outer cheek joint.
        def flank(u,y,d):return mask(sign*u,y,d)
        panel('flank',flank,[(78,1649),(104,1678),(129,1708),(127,1713),(101,1684),(77,1656)],1.8,8.35,1.25)

def brow():
    # Round the original sharp V with a protective co-moulded lip. The
    # lens, its lower seal and the side attachment pins stay in place.
    for mat,bias,h in [('rubber',2.,3.),('shell',0.,5.2)]:
        rows=[]
        for i in range(-56,57):
            u=i*2;r=abs(u)
            old=1720+21*max(0.,1-(r/56)**1.45)+.25*max(0.,r-56)
            sill=1741-15.0*smooth(0,59,r)+11*smooth(56,112,r)
            bottom=min(old-4.9,sill-6)
            sill+=bias
            seq=[(bottom,-6),(bottom-.6,1),(bottom,h-1.6),(bottom+.65,h-.4),(bottom+2.2,h),(sill-1.7,h),(sill-.45,h-.55),(sill,h-1.7),(sill,-4),(bottom,-6)]
            rows.append([wrap(u,y,d) for y,d in seq])
        grid(mat,rows,None,H,cap=True)
    # Broader centre lip, rolled sill over the original glass.
    rows=[]
    for i in range(-28,29):
        u=i*4;p=abs(u)/112
        edge=1780-6*p**2-9*p**8
        delta=10.3*(1-smooth(.22,.94,p))
        rows.append([wrap(u,edge+v,d) for v,d in [(1,-9),(-delta+1,-3),(-delta,2),(-delta+.5,4),(-delta+1.7,5.5),(6,5.65),(8,5.1),(9,3.8),(9,-14),(1,-9)]])
    grid('shell',rows,None,H,cap=True)
    for s in (-1,1):
        def at(u,y,h):return wrap(s*u,y,h)
        panel('flank',at,[(90,1730),(94,1742),(94,1757),(88,1772),(106,1777),(114,1766),(114,1737),(103,1726)],-6,3.8,2.1)
        panel('shell',at,[(94,1730),(98,1740),(98,1757),(92,1774),(106,1776),(113,1765),(113,1736),(103,1727)],-3,5.6,2.1)
    pad('flank',wrap,0,1787,47,19,-13,6.2,5,H)
    pad('shell',wrap,0,1787,43,16,5.7,7.6,4,H)
    pad('rubber',wrap,0,1794,31,3,6.8,8,1,H)
    for i in range(-3,4):pad('flank',wrap,i*3.35,1789,1.65,5.2,7.5,8.75,.65,H)
def build():
    mic.build()
    # The boom is a flexible continuous arc. Fair the cable first, then
    # translate it with the cheek. Keep the end of the windscreen parallel.
    for blocks in groups.values():
        for pts,_,_,_ in blocks:
            for i,(x,y,z) in enumerate(pts):
                a=smooth(.008,.102,-z)
                pts[i]=(x*(1+.05*a),y-.0058*a,z-.001*a)
    # Match the original vent strip station-for-station. A fan spanning
    # the whole height would otherwise open two splits as the jaw recedes.
    for sign in (-1,1):
        rows=[]
        for i in range(15):
            u=36+i*4
            bottom=1645+(u-36)*1.25
            top=1714+21*max(0.,1-(u/56)**1.45)+.25*max(0.,u-56)
            v0=1714+21*(1-(36/56)**1.45)
            old=[1645,1652.5,1660,1665,1670,1675,1680,1685,1690,1695,1700,(1700+v0)/2,v0]
            rows.append([mask(sign*u,bottom+(v-1645)*(top-bottom)/(v0-1645)) for v in old])
        grid('shell',rows,(sign*.67,0,1),H,project=lambda i,j,v:(v[0]*1.68,v[1]*1.68))
    jaw()
    brow()
    crown()
def crown():
    # A pressed shell above the hinge, following the actual radius of the
    # game's dome. Two low channels feed the shroud on the forehead.
    def front(x,y,d):
        return x,y,5+119*sqrt(max(.025,1-(x/106)**2-((y-1750)/122)**2))+d
    def mantle(u,y,d):
        t=asin(max(-.99,min(.999,(y-1750)/122)))
        a=u/106
        return (106+d)*cos(t)*sin(a),y,5+(119+d)*cos(t)*cos(a)
    for s in (-1,1):
        def cheek(u,y,d):return mantle(s*u,y,d)
        panel('veil',cheek,[(21,1784),(42,1817),(47,1843),(69,1857),(145,1857),(159,1844),(136,1813),(108,1807),(100,1780),(68,1772),(20,1778)],-5,2.4,1.9)
        panel('flank',cheek,[(27,1783),(49,1817),(56,1840),(63,1842),(61,1814),(34,1782)],-.5,3.8,1.2)
        panel('veil',cheek,[(44,1781),(56,1797),(63,1811),(91,1811),(102,1805),(96,1780),(65,1776)],0,5.1,2.1)
        # A low-profile loop patch and stitched perimeter, clear of the rail.
        def flank(u,v,d):
            a=s*u/106;t=.332+v/122
            return (106+d)*cos(t)*sin(a),1750+(122+d)*sin(t),5+(119+d)*cos(t)*cos(a)
        panel('sandcloth',flank,[(109,23),(120,16),(195,16),(211,29),(211,62),(198,76),(121,76),(109,68)],-6,4.6,2.5)
        cord('edge',[flank(u,v,5.) for u,v in [(113,26),(121,20),(140,20),(164,20),(194,20),(207,31),(207,60),(197,72),(174,72),(148,72),(123,72),(113,65),(113,46)]],.48,H,5,True)
        for k in range(3):
            u=71+k*9
            panel('flank',cheek,[(u-5,1821),(u+3,1828),(u+7,1828),(u-1,1821)],-.4,3.3,.55)
        # Clamp and hook for a braided retention line.
        pad('flank',cheek,103,1794,14,13,-5,6.6,2.4,H)
        bolt(cheek,104,1794,6.7,2.7)
        route=[cheek(106,1796,6),cheek(101,1797,7),cheek(90,1800,7.3),cheek(77,1804,7.3),cheek(64,1808,6.7),cheek(53,1813,6.2),front(s*36,1817,9),front(s*30,1819,10),front(s*29,1822,7)]
        cord('rubber',route,1.65,H,9)
        cord('flank',route[1:4],2.08,H,9)
    # Centre hook strip spanning the crown from front to back.
    def crest(x,z,d):
        return x,1750+(122+d)*sqrt(1-(x/106)**2-(z/119)**2),5+z
    panel('sandcloth',crest,[(-23,46),(-29,20),(-26,-38),(-16,-65),(16,-65),(26,-38),(29,20),(23,46)],-6,2,2.2)
    for s in (-1,1):
        cord('edge',[crest(s*(21+3.4*cos(q*.03)),q,2.4) for q in range(-39,38,7)],.48,H,5)
    # Helmet-mounted light. Use the original game lens on a low, weather-
    # sealed body that keys directly into the forehead mounting plate.
    def seat(x,y,d):
        return x,y,101.2-(y-1822)*.676+d-.0008*x*x
    def plate(x,y,d):
        a,b,c=front(x,y,0)
        return a,b,c*(1-d*.1)+seat(x,y,7)[2]*d*.1
    outline=[(-23,1797),(-40,1808),(-40,1820),(-22,1842),(-9,1851),(9,1851),(22,1842),(40,1820),(40,1808),(23,1797)]
    panel('flank',front,outline,-8,3,2)
    panel('shell',plate,[(x*.94,1821+(y-1821)*.94) for x,y in outline],-2,10,2.8)
    pad('rubber',seat,0,1820,51,43,5.8,9.3,5,H)
    pad('flank',seat,0,1820,46,41,8,11,3,H)
    for s in (-1,1):
        def side(x,y,d):return seat(s*x,y,d)
        pad('dark',side,30,1819,6.6,14,5,10,2,H)
        cord('steel',[side(u,v,h) for u,v,h in [(27,1825,8),(29,1827,11),(32,1825,11),(33,1822,10),(33,1815,10),(32,1812,10),(29,1812,11),(28,1814,8)]],1.3,H,8)
    bolt(seat,0,1845,6.2,2.55)
    def face(x,y,d):return x,1818+y,d
    # Moulded rear saddle, gasket and bevelled front shell.
    pad('black',face,0,0,53,35,93,119,6.5,H,0,3)
    pad('flank',face,0,0,54,34,101,120.4,6,H,0,3)
    pad('rubber',face,0,0,54.6,33.4,119,122,6,H,0,3)
    pad('shell',face,0,0,54,32.8,121,125.3,5.6,H,0,3)
    pad('dark',face,0,0,36.3,32.1,120,125.9,8,H,0,3)
    for s in (-1,1):
        bolt(face,s*22.2,10.6,125.3,1.95)
        bolt(face,s*22.2,-10.6,125.3,1.95)
        for j in range(-1,2):pad('flank',face,s*22.7,j*3.4,6.8,1.95,125,126.2,.9,H)
        # Recessed pivot covers on both ends.
        def end(u,v,d):return s*d,1818+v,112+u
        pad('black',end,0,0,15,21,24,28.6,4.8,H)
        bolt(end,0,0,28.5,3.8)
    # Rubberised power switch between side guards, below the top of the shell.
    def top(x,u,h):return x,1833+h,111+u
    pad('dark',top,0,0,26,13,-2,3.4,4,H)
    pad('rubber',top,0,0,22,10,2,4.7,3,H)
    for i in range(-2,3):pad('black',top,i*3.6,0,1.8,6,4,5.28,.8,H)
    # Two lugs carry the rolled brow hinge.
    for s in (-1,1):
        def hook(u,y,d):return wrap(s*u,y,d)
        pad('flank',hook,25.3,1791,10.5,9.3,-5,5.3,1.7,H)
        pad('shell',hook,25.3,1791,10,7,3,7,2.7,H)

def panel(key,at,outline,back,top,r):
    # Round polygon corners and sample the interior in concentric strips.
    # A triangulated fan alone would cut across the curved crown.
    cx,cy=tuple(sum(ax)/len(ax) for ax in zip(*outline))
    ring=[]
    for i,p in enumerate(outline):
        a,b=outline[i-1],outline[(i+1)%len(outline)]
        def v(q):
            l=hypot(q[0]-p[0],q[1]-p[1])
            return add(p,scale(sub(q,p),min(.32,r*1.35/max(1e-5,l))))
        v1,v2=v(a),v(b)
        for t in (0.,.5,1.):
            ring.append(add(scale(v1,(1-t)**2),add(scale(p,2*(1-t)*t),scale(v2,t*t))))
        w=add(b,scale(sub(p,b),min(.32,r*1.35/max(1e-5,hypot(b[0]-p[0],b[1]-p[1])))))
        div=ceil(hypot(w[0]-v2[0],w[1]-v2[1])/9)
        for j in range(1,div):ring.append(add(v2,scale(sub(w,v2),j/div)))
    wide=max(x for x,y in ring)-min(x for x,y in ring)
    high=max(y for x,y in ring)-min(y for x,y in ring)
    edge=min(r,(top-back)*.42,wide*.25,high*.25)
    rows=[]
    def row(d,f,e):
        return [at(cx+(x-cx)*(1-2*e/wide)*f,cy+(y-cy)*(1-2*e/high)*f,d) for x,y in ring+[ring[0]]]
    for d,e in [(back,edge),(back+edge,0),(top-edge,0),(top-.29*edge,.29*edge),(top,edge)]:
        rows.append(row(d,1,e))
    n=max(1,ceil(max(wide,high)/17))
    for j in range(n-1,-1,-1):rows.append(row(top,j/n,edge))
    # Orient from the actual winding of each parameterization.
    a,b,c=rows[-2][0],rows[-2][1],rows[-1][0]
    normal=sub(at(cx,cy,top),at(cx,cy,back))
    if dot(cross(sub(b,a),sub(c,a)),normal)<0:rows=[row[::-1] for row in rows]
    grid(key,rows,None,H,project=lambda i,j,v:(v[0]+v[2]*.74,v[1]+v[2]*.45))
