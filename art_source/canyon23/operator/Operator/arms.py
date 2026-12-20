# Integrated sleeves, tapered gauntlets and flexible gloves. Local drafting units = 1/440 m.
from math import *
from mathutils import Vector
import bmesh
def pos(p):
    x,y,v=p
    return (side*x/440,y/440,(848-v)/440)
def piece(label,vs,fs,m,bev=0,soft=False):
    a=mesh(tag+label,[pos(v) for v in vs],fs,m,bev/440,soft)
    # Mirror-safe winding of the closed skin
    bm=bmesh.new();bm.from_mesh(a.data)
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    bm.to_mesh(a.data);bm.free()
    return a
def loft(label,rows,m,bev=0,soft=False):
    k=len(rows[0]); n=len(rows)
    fs=[list(range(k))[::-1],list(range(k*(n-1),k*n))]
    for i in range(n-1):
        for j in range(k):
            v=i*k+j; w=i*k+(j+1)%k
            fs.append([v,w,w+k,v+k])
    return piece(label,sum(rows,[]),fs,m,bev,soft)
def tube(label,pts,r,m,n=7,closed=False):
    line(tag+label,[pos(p) for p in pts],r/440,m,n,closed)
def cyl(label,a,b,r,m,n=12,bevel=.12):
    rod(tag+label,pos(a),pos(b),r/440,m,n,bevel/440)
def lerp(a,b,t):
    return Vector(a).lerp(Vector(b),t)
def bolt(start,end,r=1.5):
    u=Vector(start);v=Vector(end);w=(v-u).normalized()
    cyl('Ferrule',u,v,r,'metal',12)
    cyl('Hex drive',v-w*.03,v+w*.16,r*.53,'black',6,.03)
def faceplate(label,polygon,thick,m,bev=.5):
    d=Vector(thick)
    return loft(label,[polygon,[Vector(x)+d for x in polygon]],m,bev)
def sample(t,keys):
    for i in range(len(keys)-1):
        a,b=keys[i:i+2]
        if t<=b[0]:
            f=min(max((t-a[0])/(b[0]-a[0]),0),1)
            return tuple(x+(y-x)*f for x,y in zip(a[1:],b[1:]))
    return tuple(keys[-1][1:])
def sp(x,n):
    return copysign(abs(x)**n,x)
def frames(t):
    return sample(t,[(154,84,0,.26,.055),(200,93,0,.26,.055),(253,108,3,.29,.07),(289,119,6,.29,0),(320,130,2,.268,-.165),(403,152,-13,.25,-.145),(418,154,-15,.15,0)])
def arm(t,a,r,d=None,g=.96):
    x,y,dx,dy=frames(t)
    h=sp(sin(radians(a)),g)*r
    k=-sp(cos(radians(a)),g)*(r if d is None else d)
    return Vector((x+h,y+k,t-h*dx-k*dy))
def sleeve():
    # irregular cloth falls at the elbow and creeping longitudinal seams
    keys=[(154,3,7),(162,11,14),(171,16.8,21),(181,23.5,28),(202,26.8,29.4),(222,24,27),(233,24.5,26.2),(242,23.2,25),(250,22.9,24.3),(265,23.2,24.1),(274,22.2,23.2),(284,21.5,22.1),(291,20.8,21.9),(299,22,22.2),(311,22.1,23.3),(322,21,22.9),(350,18.3,20),(385,15.1,17.1),(402,13.3,14),(409,11,11)]
    def cloth(t,a,e=.0):
        r,d=sample(t,keys)
        th=radians(a)
        wave=t+1.55*sin(2*th+t*.046)+1.2*sin(3*th+t*.116)
        amp=.22+.65*max(0,1-abs(t-220)/28)+1.4*max(0,1-abs(t-292)/42)
        delta=e+amp*(sin(wave*.67)+.43*sin(wave*1.1-.6)+.28*sin(th*7+t*.03))
        return arm(t,a,r+delta,d+delta)
    ts=[154,157,161,165,171,180,191,197,202]+list(range(204,244,2))+[244,256,261]+[264+j*1.45 for j in range(42)]+[327,338,350,380,396,406,414]
    loft('Field suit | sleeves',[[cloth(t,j*12) for j in range(30)] for t in ts],'cloth',0,True)
    for a in (-58,10,109,168):
        for dt in (-1.9,1.9):
            tube('French seam',[cloth(t,a+dt,.05) for t in ts[7:-3]],.50,'clothlight',5)
    for t0 in [217,225,279,287,297,306]:
        tube('Compression pleat',[cloth(t0+1.3*sin(a*.04+t0),a,.12) for a in range(-65,75,5)],.53,'clothlight',5)
def band(t,h,r,d,m,label='Cinch',bev=.47,n=24):
    loft(label,[[arm(w,k*360/n,r,d) for k in range(n)] for w in [t-h*.5,t+h*.5]],m,bev,True)
def arc(label,levels,angles,m,thick,bev=.54,soft=False):
    rows=[]
    for t,r,d in levels:
        rows.append([arm(t,q,r,d) for q in angles]+[arm(t,q,r-thick,d-thick) for q in reversed(angles)])
    # close the arc ends with quads to ensure clean bevel around the concave rim
    k=len(rows[0]);n=len(rows);fs=[]
    for z in [0,k*(n-1)]:
        for i in range(len(angles)-1):
            fs.append([z+i,z+i+1,z+k-2-i,z+k-1-i])
    for i in range(n-1):
        for j in range(k):
            v=i*k+j;w=i*k+(j+1)%k
            fs.append([v,w,w+k,v+k])
    piece(label,sum(rows,[]),fs,m,bev,soft)
def shoulders():
    # Ridge cap with swept medial lip and faceted reverse
    p0=Vector((76,-32,168));p1=Vector((108,-33,177))
    p2=Vector((94,-35,204));p3=Vector((119,-22,175));p4=Vector((120,-25,224))
    apex=Vector((86,-9,146));o=Vector((124,0,180));base=Vector((127,0,216))
    face=[p0,p1,p2,p3,p4,apex]
    vs=face+[(x,-y,v) for x,y,v in face]+[o,base,(77,-8,152),(77,8,152)]
    # outer shell, front and rear, undercut recessed lower lip
    fs=[(0,2,1),(1,2,4),(1,4,3),(0,1,5),(5,1,3),(0,5,14),
        (6,8,7),(7,8,10),(7,10,9),(6,7,11),(11,7,9),(6,11,15),
        (5,11,9,12,3),(3,12,13,4),(12,9,10,13),(14,5,11,15)]
    # subtle medial wall keeps shield spaced off the suit
    ring=[0,14,15,6,8,10,13,4,2]
    offs=len(vs)
    inner=[]
    for i in ring:
        x,y,v=vs[i]
        inner.append((x-3.5,y*.89,v+1.8))
    vs+=inner
    for j in range(len(ring)):
        k=(j+1)%len(ring); fs.append((ring[j],ring[k],offs+k,offs+j))
    pivot=len(vs); vs.append((92,0,174))
    for j in range(len(ring)):
        k=(j+1)%len(ring); fs.append((pivot,offs+j,offs+k))
    piece('Pauldron | shell',vs,fs,'sand',1.25)
    for f in (-1,1):
        # inlaid angular recess
        a,b,c=[Vector((x,abs(y)*f,v)) for x,y,v in (p0,p1,p2)]
        mid=(a+b+c)/3
        def tri(sc,h):
            points=[]
            for w,g in enumerate([a,b,c]):
                for h2 in [(a,b,c)[(w-1)%3],(a,b,c)[(w+1)%3]]:
                    points.append(mid+(lerp(g,h2,.085)-mid)*sc+Vector((0,h*f,0)))
            return points
        loft('Inset | tempered panel',[tri(.83,.0),tri(.77,1.3)],'sand_dark',.18)
        tube('Inset | seal',tri(.756,1.28),.93,'dark',7,True)
        tube('Inset | raised lip',tri(.859,1.4),1.46,'sand_light',8,True)
        bolt((112.75,27.58*f,210.93),(113.24,29.13*f,211.06),1.34)
        bolt((96.8,27.19*f,169.81),(97.13,28.61*f,168.47),1.15)
        # visible underlay over the sleeve
        edge=[(117,23*f,219),(124,0,212),(124,0,221),(117,22*f,226)]
        faceplate('Shoulder | trim',edge,(-4,0,0),'dark',.69)
def latch(t,a,r,d,m='metal',h=11,w=7):
    points=[arm(t+dt,a+da,r,d) for dt,da in ((-h/2,-w),(h/2,-w),(h/2,w),(-h/2,w))]
    tube('Webbing | buckle',points,.94,m,7,True)
    cyl('Webbing | tongue',arm(t,a-w,r,d),arm(t,a+w,r,d),.72,m,7)
def bicep():
    band(253,17,25.1,26.1,'strap')
    for v in (246,260):
        tube('Bicep | welt',[arm(v,k*12,25.2,26.25) for k in range(30)],.52,'leather',5,True)
    arc('Bicep | retainer',[(241,27.7,28.6),(265,27.7,28.6)],[-2,19,38,64,92,118,146],'leather',3.31,1.05)
    arc('Bicep | pad',[(243,29.2,30.1),(262,29.2,30.1)],[3,19,38,64,92,118,139],'clothlight',2,.8)
    latch(253,-17,25.9,27,'steel',18,7)
    latch(253,163,25.9,27,'metal',18,7)
def gauntlet():
    a=[-3,27,64,99,131,150]
    arc('Gauntlet | liner',[(316,24.7,25.6),(337,24,25.1),(382,18.9,21.6),(402,18.5,20.8)],a,'dark',4)
    for t,h,r,d in [(336,15,23.7,25.1),(368,13,19.65,21.5),(388,11,19.3,20.8)]:
        band(t,h,r,d,'strap')
        latch(t,-20,r+1,d+1,'metal',h-1,8)
    arc('Gauntlet | long shield',[(318,26.2,27),(333,25.3,26.8),(375,21.7,24),(401,21.4,23.75)],a,'sand',4.4,.94)
    # sloping turned-over elbow and segmented side shield
    arc('Vambrace | high guard',[(308,27,25.2),(325,25.4,26.4)], [37,65,99,123,152,187], 'sand_dark',4.9,1.12)
    arc('Vambrace | cuff',[(325,27.6,29.2),(341,27.1,28.9)],[-11,14,44,74,103,127,151],'sand_light',4,.94)
    arc('Vambrace | cuff seam',[(341,26.2,28.5),(343,26.1,28.3)],[-7,14,44,74,103,127,148],'dark',2,.33)
    arc('Vambrace | wrist rim',[(382,23.4,25.4),(392,23.1,25.3)],[-7,19,59,101,133,156],'sand_dark',3.2,.73)
    arc('Vambrace | wrist edge',[(393,23,25.4),(401,22.95,25.1)],[-7,19,59,101,133,156],'sand',3.1,.64)
    # clipped raised side panel
    panel=[(307,104,27.6),(305,138,27.3),(310,171,27.9),(334,174,26.4),(355,140,26),(356,111,25.6),(336,96,26)]
    rows=[]
    for off in (-3.7,1.1):
        rows.append([arm(t,a,r+off,r+off) for t,a,r in panel])
    # individual sections rather than one non-planar ngon
    fs=[]
    vs=rows[0]+rows[1]+[arm(328,136,28.4),arm(329,136,31.9)]
    for j in range(7):
        k=(j+1)%7
        fs.extend([(j,k,k+7,j+7),(k,j,14),(j+7,k+7,15)])
    piece('Vambrace | elbow cap',vs,fs,'sand',.77)
    for t,a,r,d in [(330,10,27.7,29.3),(330,76,27.2,29.0),(387,14,23.7,25.9),(387,104,23.2,25.4),(311,125,29.6,29.6),(345,142,29.0,29.0)]:
        bolt(arm(t,a,r-2,d-2),arm(t,a,r,d),1.3)
    for a in (26,99):
        tube('Vambrace | ridge',[arm(t,a,r,d) for t,r,d in [(342,24.4,26.3),(375,21.6,24),(382,21.5,23.9)]],.65,'sand_light',6)
    band(405,9.0,17,18.5,'leather','Glove | rolled collar',.82)
def glove():
    u=Vector((.665,.7468,0)); n=Vector((.7468,-.665,0))
    def hand(x,y,t):
        return Vector((151.5,-13.6,t))+u*x+n*y
    def shape(w,h,t,dx=0,dy=0,p=.78,steps=16):
        return [hand(dx+w*sp(sin(j*tau/steps),p),dy+h*sp(cos(j*tau/steps),p),t) for j in range(steps)]
    palm=[(15.7,13,402),(16,13.7,408),(15,12.7,411),(15.8,12.6,414),(17.2,12.2,420),(18,11.8,425),(19,10.6,433),(19.8,10.3,440),(19.5,9.3,445),(18.8,7.3,449),(15,5,452)]
    loft('Field glove | palm',[shape(*row) for row in palm],'leather',0,True)
    # dorsal protector with an inset border
    corners=[(-13,414),(9,414),(14,417),(16,434),(12,438),(-14,438),(-16,436),(-16,418)]
    def plate(s,dy):
        return [hand(x*s,dy-(t-413)*.096,426+(t-426)*s) for x,t in corners]
    loft('Glove | frame',[plate(1.05,9),plate(1.05,13.4)],'rubber',.88)
    loft('Glove | guard',[plate(1,12),plate(.91,15.4)],'edge',.77)
    for x in [-10,0,10]:
        bolt(hand(x,12.1,433),hand(x,14.2,433),1.1)
    # Thumb saddle
    thumb=[(-11,-1,415,5.5),(-13,-3.3,421,8.5),(-16,-5.7,427,8),(-19,-8,433,7.6),(-20,-10.9,439,6.6),(-22,-12.1,441,6.5),(-22.8,-13.5,444,6),(-23.3,-14,447,5.8),(-23.3,-15.8,453,5.3),(-22.8,-17.5,456,4.4),(-22.2,-18,458,2.4)]
    loft('Glove | thumb',[shape(r,r*.95,t,x,y,.96,12) for x,y,t,r in thumb],'leather',0,True)
    tube('Glove | seam',[hand(x-r*.77,y+r*.54,t) for x,y,t,r in thumb],.38,'clothlight',5)
    for i,(dx,start,l,r) in enumerate([(-14.55,445,43,5.23),(-4.75,445,47,5.38),(5.15,446,42,5.05),(14.6,445,35,4.6)]):
        def pt(f,z):
            dy=-.6-f*1.25**i-(.33+.13*i)*f*f*19.0
            x=dx+f*(i-1.6)*1.6
            return hand(x,dy+z,start+f*l)
        profile=[(-.153,.64),(-.068,1.08),(.03,1.14),(.106,1.02),(.149,.97),(.2,.94),(.35,.91),(.395,.87),(.415,.95),(.46,.93),(.491,.85),(.53,.87),(.67,.84),(.7,.78),(.732,.84),(.779,.80),(.85,.805),(.925,.78),(.97,.64),(1,.4),(1.009,.12)]
        def digit(f,k):
            c=pt(f,0)
            return [c+(u*sp(cos(j*tau/12),.86)+n*sp(sin(j*tau/12),.86))*r*k for j in range(12)]
        loft('Glove | finger %i'%(1+i),[digit(f,k) for f,k in profile],'leather',0,True)
        for f0,f1,k in [(.15,.35,.98),(.53,.66,.92)]:
            p0,p1=pt(f0,r*k),pt(f1,r*k)
            a=r*.68
            faceplate('Glove | finger plate',[p0-u*a,p1-u*a*.88,p1+u*a*.88,p0+u*a],-n*1.84,'dark',.57)
        # Wrapped knuckle and joint guard
        for f,radius in [(.405,.947),(.709,.87)]:
            tube('Glove | joint',digit(f,radius),.37,'clothlight',5,True)
        loft('Glove | knuckle',[shape(w,h,st,dx,dy,.86,12) for w,h,st,dy in [(3.1,2.9,start-6,5.6),(4.8,3.8,start-3,7.8),(4.9,4.1,start,7.9),(4.21,3.8,start+4,6.9),(2.67,2.4,start+6,5.4)]],'dark',0,True)
    tube('Glove | back seam',[hand(x,y,t) for x,y,t in [(-15,4,408),(-16.5,5,421),(-18,4,432),(-18,5,440)]],.6,'clothlight')
for side in [-1,1]:
    tag='R | ' if side==-1 else 'L | '
    sleeve()
    shoulders()
    bicep()
    gauntlet()
    glove()
