from scipy.interpolate import PchipInterpolator, CubicSpline
from mathutils import Vector as V
def mm(x,y,z):
    return V((x*.001,y*.001,1.61+z*.001))
def point(x,y,z,s=1):return mm(s*x,y,z)
def off(x,y,z,s=1):return V((s*x*.001,y*.001,z*.001))
def sheet(name,rows,mat,depth,bev=.8,smooth=False,loop=False):
    nr=len(rows);nc=len(rows[0]);assert all(len(k)==nc for k in rows),name
    m=nr*nc;vs=[v for row in rows for v in row]
    vs.extend([depth(v) if callable(depth) else v+depth for v in vs])
    fs=[]
    for j in range(nr-1):
        for i in range(nc if loop else nc-1):
            a=j*nc+i;b=j*nc+(i+1)%nc
            fs.extend([(a,b,b+nc,a+nc),(m+a+nc,m+b+nc,m+b,m+a)])
    l=len(fs)
    for j in [0,nr-1]:
        for i in range(nc if loop else nc-1):
            a=j*nc+i;b=j*nc+(i+1)%nc
            fs.append((a,b,m+b,m+a))
    if not loop:
        for i in [0,nc-1]:
            for j in range(nr-1):
                a=j*nc+i;b=a+nc;fs.append((a,b,b+m,a+m))
    ob=mesh(name,vs,fs,mat,bev*.001,smooth)
    if smooth:
        for i in range(l,len(ob.data.polygons)):ob.data.polygons[i].use_smooth=False
    return ob
def panel(n,pts,mat,d,b=.8):
    k=len(pts)
    vs=pts+[p+d for p in pts]
    fs=[list(range(k)),list(range(k,k*2))]+[(i,(i+1)%k,(i+1)%k+k,i+k) for i in range(k)]
    return mesh(n,vs,fs,mat,b*.001)
def bolt(p,d,r=3.0):
    a=V(d).normalized()*.001
    rod('Flush seat',p-3.0*a,p+.18*a,r*.001,'edge',20,.00018)
    rod('Socket',p-.42*a,p+.32*a,r*.00076,'metal',16,.00012)
    rod('Hex',p+.21*a,p+.4*a,r*.00034,'black',6)
def sym(row):return [(-x,y,z) for x,y,z in row[1:][::-1]]+row
def curve(a,b):return lambda t:float(np.interp(t,a,b))
def pts(row,s=1):return [point(x,y,z,s) for x,y,z in row]
def hem(x,t,d=0):
    r=sqrt(max(.0,1-(x/97.5)**2));t=radians(t)
    return mm(x*(1+d/110),-7-(122+d)*r*cos(t),140+(118+d)*r*sin(t))
def shrink(p,f=.86):
    c=mm(0,-7,140)
    return c+(p-c)*f
def loft(n,rows,ma,nc=48):
    vs=[];fs=[]
    for z,rx,fr,ba in rows:
        for i in range(nc):
            a=tau*i/nc
            vs.append(mm(rx*sin(a),(ba+fr)/2-(ba-fr)/2*cos(a),z))
    for j in range(len(rows)-1):
        for i in range(nc):
            a=j*nc+i;b=j*nc+(i+1)%nc;fs.append((a,b,b+nc,a+nc))
    fs+=[list(range(nc)),list(range(len(vs)-nc,len(vs)))]
    ob=mesh(n,vs,fs,ma,0,True)
    return ob
loft('Sealed compression liner',[(3,12,-99,-84),(10,19,-97,-65),(17,33,-92,-37),(25,43,-88,-10),(40,57,-87,23),(57,70,-84,57),(70,74,-83,70),(87,80,-86,92),(115,90,-102,107),(138,90,-108,113),(151,92,-111,111),(175,87,-111,107),(196,72,-100,95),(220,52,-73,75),(235,30,-44,50)],'rubber')
# upper hemisphere and ear deck
def dome(a,v,d=0):
    t0=curve([0,24,44,65,84,108,144,180],[15,17,18,18,11,8,2,2])(min(a,360-a))
    a=radians(a);t=radians(t0+(90-t0)*v/90)
    return mm((97.5+d)*sin(a)*cos(t),-7-(122+d)*cos(a)*cos(t),140+(118+d)*sin(t))
shell=[[dome(a,e) for a in range(0,360,5)] for e in list(range(0,90,4))+[89.82]]
sheet('Cranial shell',shell,'sand',lambda p:shrink(p,.93),.4,True,True)
ball('Crown seal',mm(0,-7,257.9),(.0007,.0007,.00014),'sand',12,6)
# narrow arching visor. The optics meet the cutout in the nasal guard.
def optic(t,f,d=0):
    a=abs(t)
    x=91.4*sin(radians(t))
    y=-7-120*cos(radians(a))
    low=curve([0,5,7,19,30,44,55,62,70,78,87],[118,118,116,100,106,114,121,125,133,141,142])(a)
    hi=curve([0,10,26,45,58,70,86],[135,143,151,157,157,155,152])(a)
    z=low+(hi-low)*f
    return mm(x+sin(radians(t))*d,y-cos(radians(t))*d+.0028*(z-130)**2,z)
arcs=sorted(set(list(range(-84,85,3))+[-19,19,-7,7,-5,5]))
sheet('Bronze single-piece optics',[[optic(a,j/12,0) for a in arcs] for j in range(13)],'visor',lambda p:shrink(p,.93),.35,True)
for i in [0,1]:
    line('Visor gasket',[optic(a,i,.3) for a in arcs],.0025,'rubber',10)
    line('Seal lip',[optic(a,i,1.95)+off(0,0,(1 if i else -1)*1.6) for a in arcs],.0011,'edge',8)
# peaked brow. Inner edge sweeps from the center to the temples.
brow=[
 [(0,-137,129),(15,-131,135),(32,-125,141),(53,-110,148),(70,-95,152),(82,-75,153),(89,-57,153),(94,-39,153),(96,-20,150),(97,-4,150),(96,9,154),(94,24,164),(91,35,165)],
 [(0,-146,134),(15,-143,140),(32,-135,146),(53,-120,153),(70,-102,157),(82,-81,158),(91,-62,158),(97,-43,158),(99,-22,155),(100,-4,155),(99,11,160),(98,24,169),(95,35,170)],
 [(0,-138,156),(15,-136,160),(32,-130,163),(52,-113,171),(69,-96,177),(80,-79,183),(86,-61,186),(93,-40,190),(95,-22,191),(95,-7,193),(93,8,194),(90,20,190),(89,31,188)],
 [(0,-127,183),(15,-125,185),(32,-119,187),(48,-108,190),(62,-93,192),(74,-77,194),(84,-59,196),(88,-40,197),(89,-21,201),(87,-7,201),(86,8,200),(86,20,196),(86,30,191)]]
sheet('Brow deflector',[pts(sym(r)) for r in brow],'sand',lambda p:shrink(p,.846),1.2)
line('Brow weather strip',pts(sym(brow[0])),.00135,'black',10)
# Laminate central forehead plate
xx=[0,12,24,35,41,52,60];start=[10.9,12.3,14,24,26,28,30];height=[11,10.6,10,9,8,6,5]
def crest(x,t):
    a=abs(x)
    st=curve(xx,start)(a)
    end=curve(xx,[78,78,78,76,71,65,58])(a)
    d=curve(xx,height)(a)*(1-.32*t)
    return hem(x,st+(end-st)*t,d)
xs=[-x for x in xx[1:][::-1]]+xx
sheet('Brow lamella',[[crest(x,t/14) for x in xs] for t in range(15)],'sand',lambda p:shrink(p,.85),1.1)
sheet('Dorsal key',[[hem(x,curve([0,31,39],[80,80,74])(abs(x))+f*(141-curve([0,31,39],[80,80,74])(abs(x))),3.5 if abs(x)<=31 else 2) for x in [-39,-31,-16,0,16,31,39]] for f in np.linspace(0,1,16)],'sand_dark',lambda p:shrink(p,.935),.75)
# Projecting bridge and integrated lower guard
mid=[
 [(0,-99,0),(10,-99,1),(15,-97,3),(20,-91,6)],
 [(0,-111,11),(12,-111,11),(16,-107,12),(21,-101,14)],
 [(0,-121,53),(13,-120,54),(17,-117,55),(24,-112,61)],
 [(0,-138,87),(12,-137,88),(16,-132,85),(25,-120,80)],
 [(0,-133,112),(9,-133,112),(15,-125,107),(28,-117,98)],
 [(0,-129,117),(9,-129,117),(14,-124,112),(29,-116,99)]]
sheet('Keel • impact wedge',[pts(sym(r)) for r in mid],'sand',off(0,20,0),1.35)
# angled cheek plates, air inlets and machined baffles
for s in [-1,1]:
    def p(x,y,z):return point(x,y,z,s)
    def shift(v):return off(*v,s=s)
    def slab(n,rows,ma='sand',d=(-5,10,0),b=.85):
        return sheet(n,[pts(r,s) for r in rows],ma,shift(d),b)
    def poly(n,arr,m='sand',dep=(-6,9,0),b=.9):
        return panel(n,pts(arr,s),m,shift(dep),b)
    for x,f in [(53,.124),(52,.725)]:
        cp=crest(x*s,f);bolt(cp,cp-mm(0,-7,140),3.7)
    # quads around the tapered breathing slots
    A=(30,-114,75);B=(74,-73,99);C1=(54,-69,44);D1=(18,-101,18)
    slab('Cheek • brow',[
       [(22,-119,73),A,(50,-95,88),B,(82,-61,109),(91,-35,126),(94,-6,133)],
       [(24,-122,85),(31,-119,86),(51,-101,99),(72,-82,111),(84,-63,121),(93,-37,134),(95,-5,139)],
       [(27,-118,98),(32,-117,98),(50,-107,105),(70,-87,114),(82,-64,122),(92,-37,136),(94,-5,141)]])
    slab('Cheek • flange',[
       [D1,(16,-107,14),(12,-109,12)],
       [(22,-108,41),(20,-114,41),(13,-118,41)],
       [A,(25,-119,76),(16,-126,77)]],d=(-2,11,0))
    slab('Jaw • lower rim',[
       [(15,-93,2),(22,-88,3),(38,-68,12),(52,-54,23),(60,-43,30)],
       [(12,-109,12),(19,-104,7),(38,-87,20),(55,-70,33),(65,-56,42)],
       [(14,-108,19),D1,(37,-84,31),C1,(60,-56,46)]])
    slab('Cheek • side armor',[
       [C1,(57,-66,40),(62,-53,34),(69,-43,38),(77,-35,61),(82,-20,68),(87,-4,78)],
       [(64,-73,71),(68,-68,69),(74,-57,70),(81,-43,75),(87,-34,84),(90,-19,89),(93,-3,101)],
       [B,(78,-69,104),(82,-61,109),(87,-48,118),(91,-35,126),(93,-19,131),(94,-6,133)]])
    # recessed vent walls and honeycomb
    corners=pts([A,B,C1,D1],s)
    recess=shift((-3.2,5.6,-.3))
    def vf(u,v,depth=0):
        a,b,c,d=corners
        return (a.lerp(b,u)).lerp(d.lerp(c,u),v)+depth*recess
    sheet('Intake rim',[corners,[vf(x,y,.93) for x,y in [(.03,.025),(.97,.025),(.97,.975),(.03,.975)]]],'edge',shift((-1,1,-1.7)),.31,False,True)
    sheet('Particulate filter',[[vf(u,v,1.) for u in [0,.5,1.]] for v in [0,.5,1.]],'black',recess*.9,.27)
    for i in range(1,21):
        u=i/21
        line('Woven screen',[vf(u,j/6,.952) for j in range(7)],.00049,'metal',4)
    for j in range(1,22):
        v=j/22
        line('Woven screen',[vf(k/4,v,.945) for k in range(5)],.00044,'metal',4)
    for v in [.335,.665]:
        sheet('Air vane',[[vf(u,v+dv,z) for u in [-.025,.3,.7,1.028]] for dv,z in [(-.098,.97),(-.035,-.12),(.022,-.17),(.069,1.03)]],'dark',shift((-.95,.74,-.45)),.33)
        line('Vane • trimmed edge',[vf(u,v-.035,-.134) for u in (0.,.3,.7,1.)],.00061,'edge',6)
    bolt(p(25,-97.4,14),(.62*s,-.78,-.22),2.7)
    # Rear shell, temple and mandibular latch
    def hd(a,h,d):
        r=sqrt(1-((h-140.)/118)**2)
        return p((97.5+d)*r*sin(radians(a)),-7-(122+d)*r*cos(radians(a)),h)
    def rear(a,z,d=3.0):
        k=max(0,(96-z)*.08)
        return hd(a,max(z,68),d+k)+shift((0,0,min(0,z-68)))
    def facet(a,idx):
        a0=curve([88,102,125,155,180],[148,161,154,149,148])(a)
        a1=curve([88,103,127,148,180],[182,189,193,194,193])(a)
        a2=curve([88,102,125,155,180],[217,217,209,196,194])(a)
        return hd(a,[a0,a1,a2][idx],[2.5,4.,2.8][idx])
    ang=[87,95,101,108,116,124,134,144,153,162,171,180]
    sheet('Temple cover',[[facet(a,j) for a in ang] for j in range(3)],'sand',lambda v:shrink(v,.91),1.22)
    def low(a):return curve([82,101,114,133,156,180],[71,82,86,93,99,102])(a)
    def upper(a):return curve([82,97,103,120,143,160,180],[131,115,106,135,145,145,144])(a)
    sheet('Nape • shell',[[rear(a,low(a)*(1-k)+upper(a)*k) for a in ang] for k in (0.,.36,.74,1.)],'sand',lambda v:shrink(v,.87),.86)
    sheet('Lower band',[[rear(a,low(a)+k,1.9) for a in ang] for k in (-19,-5,-1.7)],'sand_dark',lambda v:shrink(v,.8),.76)
    for x in range(3):
        z=113+6*x
        line('Nape extract', [rear(a,z+.04*(a-155),3.12) for a in range(137+x*3,170,2)],.00163,'dark',7)
    for a,h in [(140,107),(120,173),(156,164),(169,187)]:
        cp=rear(a,h,3.8);bolt(cp,cp-mm(0,-7,140),2.95)
    slab('Mandible lock',[
        [(52,-54,23),(63,-35,31),(71,-13,42),(79,12,52),(85,31,60),(87,44,63)],
        [(59,-48,32),(72,-32,41),(80,-9,50),(86,12,60),(91,32,63),(92,44,70)],
        [(66,-41,48),(75,-28,59),(84,-9,69),(90,13,81),(93,32,87),(94,45,95)],
        [(72,-38,57),(81,-27,64),(87,-6,77),(93,13,92),(96,32,106),(95,44,108)]],d=(-14,0,0))
    bolt(p(80,-17,54),(s,-.2,-.24),3.4)
    for name,x1,x2,r,ma in [
        ('Communication hub',79,95,33,'rubber'),('Hub boss',89,99,29,'edge'),
        ('Ceramic collar',95,100.7,27.8,'sand'),('Audio isolation',99,102.2,17,'black'),
        ('Axle',101,104.5,15,'metal'),('Outer lip',103,105.5,12,'edge'),
        ('Recess',105,105.8,10.5,'dark'),('Lock',105.4,106.6,6.7,'metal'),('Drive',106,106.95,2.4,'black')]:
        rod(name,p(x1,32,136),p(x2,32,136),r*.001,ma,36 if r>3 else 6,min(r*.00015,.00075))
    if s==1:
        # triangular optical instrument attached to the right of the wearer's brow
        anchor=p(96,-42,178)
        face=V((1,-.38,.22)).normalized();e1=V((.38,1,0)).normalized();e2=face.cross(e1).normalized()
        def fp(y,z,d):return anchor+.001*(y*e1+z*e2+d*face)
        outline=[(-19,13),(15,19),(21,13),(9,-14),(4,-18),(-11,-17),(-17,-9)]
        for dep,scale,ma in [(1.,1.16,'sand'),(1.7,1.,'edge'),(2.1,.94,'black')]:
            panel('Optics bay',[fp(y*scale,z*scale,dep) for y,z in outline],ma,-face*.011,.96)
        for y,z,r in [(-8.3,4,8.),(8,7.2,6.5),(-1,-8.5,6)]:
            for dep,scale,ma in [(3.1,1,'metal'),(4,.86,'edge'),(4.5,.75,'black'),(4.85,.56,'steel'),(5.1,.48,'visor')]:
                rod('Range optic',fp(y,z,1.8),fp(y,z,dep),r*.001*scale,ma,24,.00032)
            ball('Glass lens',fp(y,z,5),(.0020,.0020,.0020),'dark',12,8)
    else:
        bolt(p(96,-24,172),(s,-.22,.16),3.35)
