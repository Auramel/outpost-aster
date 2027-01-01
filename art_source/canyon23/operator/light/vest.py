"""Close-fitting carrier cut in mm. Positive local d faces the lens."""
from geo import *
from math import *
import random
rng=random.Random(9217)
def xyz(p):return (p[0]*.001,p[1]*.001,-p[2]*.001)
def pathlength(line):
    r=[0.]
    for p,q in zip(line,line[1:]):r.append(r[-1]+length(sub(p,q)))
    return r
def grid(mat,rows,hint=None,bone=3,tiling=None,swap=False,cap=False,project=None,repeat=0):
    # The normal hint applies at the midpoint. Seam columns keep a full tile span.
    m,n=len(rows),len(rows[0]);uv=[];tri=[]
    t=tiling or (100 if mat in ['web','hook','sandcloth','edge'] else 380)
    u,v=rng.random(),rng.random()
    P=[p for row in rows for p in row]
    V=pathlength([row[n//2] for row in rows])
    for j,row in enumerate(rows):
        U=pathlength(row)
        for i,p in enumerate(row):
            a,b=(V[j],U[i]) if swap else (U[i],V[j])
            if repeat:a=repeat*i/(n-1)
            if project:a,b=project(i,j,p)
            uv.append((u+a/t,v-b/t))
            k=j*n+i
            if i and j:tri.extend([(k-n-1,k-n,k),(k-n-1,k,k-1)])
    if cap:
        for i in range(1,n-2):
            k=(m-1)*n
            tri.extend([(0,i+1,i),(k,k+i,k+i+1)])
    if hint:
        j,i=(m-1)//2,(n-1)//2
        k=j*n+i
        if dot(cross(sub(P[k+1],P[k]),sub(P[k+n],P[k])),hint)<0:
            tri=[(i,k,j) for i,j,k in tri]
    # mm space is left handed.
    emit(mat,[xyz(p) for p in P],[(i,k,j) for i,j,k in tri],uv,[bone(*p) for p in P] if callable(bone) else bone)
def cord(mat,line,r=1.5,bone=3,n=6,loop=False):
    if loop:line=line+[line[0]]
    ax=unit(sub(line[1],line[0]));v=(0,1,0) if abs(ax[1])<.9 else (0,0,1)
    rows=[]
    for i,p in enumerate(line):
        a=line[i-1] if i else (line[-2] if loop else p)
        b=line[i+1] if i+1<len(line) else (line[1] if loop else p)
        tangent=unit(sub(b,a));w=unit(cross(tangent,v));v=unit(cross(w,tangent))
        rows.append([add(p,add(scale(v,r*cos(k*tau/n)),scale(w,r*sin(k*tau/n)))) for k in range(n+1)])
    if loop:rows[-1]=rows[0]
    grid(mat,rows,None,bone,cap=not loop)
def strip(mat,line,width,h=2.5,axis=(1,0,0),bone=3,edge=False):
    rows=[];l=[];r=[]
    for i,p in enumerate(line):
        T=unit(sub(line[min(i+1,len(line)-1)],line[max(0,i-1)]))
        W=unit(cross(T,axis));V=unit(cross(W,T));a,b=width*.5,h*.5
        row=[add(p,add(scale(V,dx),scale(W,dy))) for dx,dy in [(a,-b*.48),(a,b*.48),(a-.75,b),(-a+.75,b),(-a,b*.48),(-a,-b*.48),(-a+.75,-b),(a-.75,-b),(a,-b*.48)]]
        rows.append(row)
        l.append(add(p,add(scale(V,a-2.1),scale(W,b))))
        r.append(add(p,add(scale(V,2.1-a),scale(W,b))))
    grid(mat,rows,None,bone,cap=True)
    if edge:
        for side in [l,r]:cord('thread',side,.45,bone,4)
def rr(w,h,r,n=4,k=2):
    # CCW perimeter with explicit straight spans.
    out=[]
    for j,(sx,sy) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)]):
        for i in range(n+1):
            t=pi*.5*(j+i/n)
            out.append((sx*(w/2-r)+r*cos(t),sy*(h/2-r)+r*sin(t)))
        for i in range(1,k):
            a=1-2*i/k
            out.append([(a*(w/2-r),h/2),(-w/2,a*(h/2-r)),(-a*(w/2-r),-h/2),(w/2,-a*(h/2-r))][j])
    return out
def pad(mat,at,x,y,w,h,lo,hi,r=3,bone=3,soft=0,steps=2):
    r=min(r,h*.47,w*.47);D=hi-lo;b=min(D*.29,r*.57,6)
    if not soft and max(w,h)<=33:steps=1
    rows=[]; outline=rr(w,h,r,steps,4 if soft else 1)
    for ds,d in [(b,lo),(0,lo+b),(0,hi-b),(b*.25,hi-b*.36),(b,hi)] + ([(min(w,h)*.085,hi+soft*.6),(min(w,h)*.25,hi+soft)] if soft else []):
        rows.append([at(x+u*(1-ds*2/w),y+v*(1-ds*2/h),d) for u,v in outline+[outline[0]]])
    # Some panel mappings flip, so choose the correct front face once.
    z=at(x,y,hi);N=cross(sub(at(x+1,y,hi),z),sub(at(x,y+1,hi),z))
    if soft:
        rows.append([at(x+u*.025,y+v*.025,hi+soft*1.1) for u,v in outline+[outline[0]]])
    if dot(N,sub(z,at(x,y,lo)))<0:rows=[a[::-1] for a in rows]
    # Separate the bellows and front islands. Project the crown in the original flat pattern.
    grid(mat,rows[:4],None,bone)
    A=at(x,y,hi);e=unit(sub(at(x+1,y,hi),A));f=unit(sub(at(x,y+1,hi),A))
    def flatuv(i,j,p):return dot(sub(p,A),e),dot(sub(p,A),f)
    grid(mat,rows[3:],None,bone,project=flatuv)
    for k in (0,-1):
        outline=rows[k][:-1]; cnt=len(outline)
        ctr=tuple(sum(a)/cnt for a in zip(*outline))
        island=outline+[ctr]
        F=[(cnt,i,(i+1)%cnt) for i in range(cnt)]
        if k==0:F=[(a,c,b) for a,b,c in F]
        t=100 if mat in ['web','hook','sandcloth','edge'] else 380
        U=[(dot(sub(p,A),e)/t+.1,-dot(sub(p,A),f)/t+.1) for p in island]
        if k==-1:
            block=groups[mat][-1]
            U=block[2][-cnt-1:-1]
            U=U+[(sum(u for u,v in U)/cnt,sum(v for u,v in U)/cnt)]
        emit(mat,[xyz(p) for p in island],[(a,c,b) for a,b,c in F],U,[bone(*p) for p in island] if callable(bone) else bone)
def pipe(at,x,y,w,h,r,d,rad=1.45,mat='web',bone=3):
    cord(mat,[at(x+a,y+b,d) for a,b in rr(w,h,r,4,5)],rad,bone,6,True)
def clasp(at,x,y,d,w=26,h=38,bone=3,angle=0):
    # Ladder lock openings, pinch releases and bridged tongue.
    def spot(u,v,t):return at(x+w*(u*cos(angle)-v*sin(angle))*.0333,y+h*(v*cos(angle)+u*sin(angle))*.025,d+t)
    pad('rubber',spot,0,0,27,32,-2,2,4,bone)
    for k in [-1,1]:
        pad('polymer',spot,0,k*17,29,4,0,5,1.8,bone)
        for a in [-1,1]:
            pad('polymer',spot,a*12.7,k*12,4,12,0,5,1.6,bone)
    pad('polymer',spot,0,5.5,29,9,0,7,3,bone)
    pad('polymer',spot,0,-8,28,5,0,6,2,bone)
    pad('polymer',spot,0,-2,18,11,0,6,3,bone)
    for s in [-1,1]:pad('edge',spot,11*s,-2,4,7,0,3.8,1.6,bone)
def zpocket(at,x,y,w,h,lo,hi,bone=3,front=True):
    # Front and gusset cut from separate panels. The seam follows the same creases.
    seed=rng.random()*tau
    def bag(u,v,d):
        a,b=2*(u-x)/w,2*(v-y)/h
        q=(sin(.103*u+.075*v+seed)+.5*sin(.228*v-.057*u))*(.68+2.1*abs(a*b))
        return at(u+2.2*sin(.052*v+seed)*a,v+2.6*cos(.048*u+seed)*b,d+q)
    r=min(18,w*.21,h*.21)
    pad('camo',bag,x,y,w,h,lo,hi-4,r,bone,1.8,5)
    pipe(bag,x,y,w-1,h-1,r,hi-9,3.1,'hook',bone)
    pipe(bag,x,y,w,h,r,hi-8.3,1.22,'edge',bone)
    pad('camo',bag,x,y,w-2,h-2,hi-8,hi,r,bone,2.9,5)
    pipe(bag,x,y,w-6,h-6,r-1,hi-.6,1.72,'sandcloth',bone)
    pipe(bag,x,y,w-11,h-11,r-3,hi+.6,.52,'thread',bone)
    # Pair of metal runners, doubled paracord pulls and knots.
    for j in range(2 if front else 1):
        a=x-w*.5+5+j*13;b=y+h*.5-r*.78+j*8
        pad('steel',bag,a,b,6,12,hi-10,hi+.5,2,bone)
        line=[bag(a+du,b+dv,hi+dd) for du,dv,dd in [(1,4,-4),(-4,-2,1),(-8,-11,4),(-10+j*5,-27,5),(-12+j*6,-37-j*6,5),(-9+j*6,-39-j*6,5),(-6+j*5,-24,5),(-4,-11,5),(2,-3,1)]]
        cord('thread',line,1.18,bone)
        pad('thread',bag,a-10+j*6,b-34-j*6,5.5,5,hi+3,hi+8,2,bone)
def wrap(x,y,d):
    return x,y,132-.00121*x*x-.00039*(y-1355)**2+d
def back(x,y,d):return x,y,-(122-.00123*x*x-.00028*(y-1370)**2+d)
def shirt(x,y,d):
    p=1-smooth(1048,1146,y);b=smooth(1146,1250,y);c=smooth(1245,1348,y)
    neck=.91*smooth(1532,1598,y);k=.85*smooth(1410,1550,y)*smooth(85,230,abs(x))*(1-neck)
    return {0:p,1:(1-p)*(1-b),2:(1-p)*b*(1-c),3:c-k-neck,4 if x<0 else 25:k,46:neck}
def shell():
    form=[(1028,156,100),(1065,163,105),(1108,168,104),(1115,170,104),(1123,168,106),(1130,176,107),(1136,169,102),(1150,172,102),(1164,166,100),(1196,168,103),(1265,179,107),(1335,185,111),(1390,191,114),(1450,209,111),(1496,222,101),(1521,227,96),(1546,204,82),(1557,184,72),(1567,144,65),(1580,94,63),(1600,61,60)]
    ang=[i*tau/56 for i in range(57)]
    grid('camo',[[((a+2.7*sin(6*t+y*.09))*sp(sin(t),.86),y+2.7*sin(3*t+y*.058),(b+3.1*cos(7*t-y*.09))*sp(cos(t),.86)) for t in ang] for y,a,b in form],(0,0,-1),shirt,cap=True,repeat=845)
    for at in (wrap,back):
        profile=[(1165,125),(1168,142),(1176,150),(1200,155),(1272,163),(1345,163),(1385,158),(1412,149),(1455,125),(1490,104),(1506,91),(1509,80)]
        ring=[(i/12,7) for i in range(-11,12)]+[(.975,6),(1,3),(1,-7),(.965,-13)]+[(i/12,-15) for i in range(11,-12,-1)]+[(-.965,-13),(-1,-7),(-1,3),(-.975,6),(-11/12,7)]
        grid('camo',[[at(a*s,y,d+sin(s*10+y*.08)) for s,d in ring] for y,a in profile],(0,0,-1 if at==wrap else 1),3,cap=True)
        for s in [-1,1]:
            for mat,r,off in [('web',2.45,3),('thread',.66,9)]:
                cord(mat,[at(s*(a-off),y,6) for y,a in profile],r)
        for y,a in [profile[0],profile[-1]]:
            cord('sandcloth',[at(a*i/10,y,6) for i in range(-10,11)],2.3)
        for j in range(8):
            y=1198+j*38;count=8 if j<6 else 7 if j==6 else 6
            strip('web',[at(8.7*i,y,9+1.65*sin(i*pi/4)**2) for i in range(-count*2,count*2+1)],21,2.6,(0,1,0))
            for i in range(count+1):
                x=(i-count/2)*34.8
                cord('edge',[at(x,y+q,11) for q in (-11,0,11)],1.2,n=4)
    for s in (-1,1):
        def waist(a,y,d):
            r=179+.047*(y-1200);return s*(r+d)*cos(a),y,(111+d)*sin(a)
        grid('camo',[[waist(i*2.7/22-1.35,y,d) for i in range(23)] for y,d in [(1166,-10),(1166,2),(1171,6),(1190,7),(1250,6),(1315,5),(1332,2),(1336,-11)]],(s,0,0))
        for y in (1183,1225,1267,1309):
            strip('web',[waist(i*.086,y,9+1.6*cos(i*.98)) for i in range(-15,16)],24,2.7,(0,1,0))
        def side(u,v,d):return waist(u/173+.36,v,d)
        dz=15
        zpocket(side,0,1231,98,141,3,dz,front=False)
        strip('web',[side(i,1255,dz+6) for i in range(-48,49,12)],17,2.6,(0,1,0))
        clasp(side,-8,1254,dz+6,23,30,angle=pi/2)
def collar():
    # A low stand under the chin with high swept wings meeting at the rear.
    def prof(t,q,d):
        p=(1-cos(t))*.5
        a=94+18*q+3.2*sin(2*t+q*4)+d
        b=84+18*q+3.1*sin(3*t-q*3)+d
        return a*sin(t),1488+42*p+q*(91+3*p+6*sin(t)**2)+3*sin(3*t+.66*q),b*cos(t)+6+6*cos(t)
    def weight(x,y,d):
        f=.25*smooth(1525,1604,y)
        return {3:1-f,46:f}
    ang=[-pi+tau*i/52 for i in range(53)]
    grid('camo',[[prof(t,q,d) for t in ang] for q,d in [(0,-9),(0,0),(.05,3),(.22,3),(.4,1),(.61,1.6),(.87,2),(.97,1),(1,-3),(.98,-8),(.92,-12),(.42,-13),(.02,-10),(0,-9)]],(0,0,1),weight,repeat=653)
    for q,r in [(.94,2.4),(.85,.65),(.1,1.45)]:cord('sandcloth',[prof(t,q,1.5) for t in ang[:-1]],r,weight,loop=True)
    for s in [-1,1]:
        cord('edge',[prof(s*1.42,i*.12,2.3) for i in range(9)],1.45,weight)
        cord('thread',[prof(s*.72,i*.11,3.2) for i in range(9)],.65,weight)
    for k in (.23,.69):
        cord('sandcloth',[prof(pi-1.42+.067*i,k,2.7) for i in range(43)],.8,weight,5)
    # Gathered hood inside the neck stand.
    rim=[(1520,96,96),(1546,92,95),(1554,92,92),(1564,88,87),(1572,88,85),(1577,79,79),(1585,76,80),(1590,70,76),(1594,68,76),(1604,64,78)]
    def fold(x,y,d):
        k=.94*smooth(1532,1582,y)
        return {3:1-k,46:k}
    grid('hook',[[((rx+2.6*sin(3*t+y*.09))*sin(t),y+3*cos(t*4+y*.075),(rz+1.45*sin(t*5+y*.16))*cos(t)+5) for t in ang] for y,rx,rz in rim],(0,0,1),fold,repeat=537)
def harness():
    for s in (-1,1):
        def joint(x,y,d):
            k=.56*smooth(1495,1575,y)*smooth(110,36,abs(d))
            return {3:1-k,25 if s>0 else 4:k}
        route=[(107,1391,134),(114,1438,127),(124,1486,115),(132,1525,98),(138,1545,84),(143,1563,60),(145,1576,24),(145,1579,-9),(143,1572,-46),(139,1556,-80),(129,1531,-98),(114,1480,-106),(110,1427,-111)]
        def line(off=0,up=0,path=route):
            return [(s*(x+off),y+up*max(0.,1-(d/124)**2),d+up*d/120) for x,y,d in path]
        strip('hook',line(0,-6),62,13,bone=joint)
        strip('camo',line(0,2),60,9,bone=joint,edge=True)
        for k in [-25,25]:
            cord('sandcloth',line(k,6),1.6,joint)
        strip('web',line(0,8),29,3.5,bone=joint,edge=True)
        # Strap end and adjustment keeper.
        def at(x,y,d):return wrap(x,y,d+max(0,y-1420)*.10)
        strip('web',[at(s*x,y,d) for x,y,d in [(105,1334,14),(113,1377,14),(116,1447,18),(128,1488,16),(133,1503,14)]],23,3.3,edge=True)
        clasp(at,117*s,1437,18,31,44,angle=-s*.12)
        strip('sandcloth',[at(x*s,y,d) for x,y,d in [(128,1448,14),(134,1433,20),(138,1405,20),(141,1371,22),(146,1345,20),(146,1336,23),(145,1338,26)]],14.5,3.6)
        for y in (1345,1397):pad('edge',at,s*(145 if y==1345 else 137),y,19,8,19,24,2.4)
        strip('edge',[at(x*s,y,d) for x,y,d in [(107,1436,9),(107,1445,22),(108,1466,24),(110,1476,22),(111,1486,7)]],10,2.4)
        wire=[at(x*s,y,d) for x,y,d in [(131,1426,15),(148,1429,22),(154,1428,26),(157,1410,26),(156,1399,24),(150,1394,20),(134,1396,19),(128,1404,17),(130,1424,14)]]
        cord('dark',wire,2.25)
        cord('steel',wire[2:5],2.65)
    line=[wrap(x,1466+.00055*x*x,16+1.6*cos(.05*x)) for x in range(-126,127,9)]
    strip('web',line,18,3.7,(0,1,0),edge=True)
    clasp(wrap,63,1468,19,22,32,angle=pi/2)
def magazines():
    for s in [-1,0,1]:
        a=73*s
        def at(x,y,d):
            p=x+a
            v=wrap(p,y+2.8*s+.028*s*x+2.7*sin(s*4.3),d)
            return v[0]+s*(d-25)*.071,v[1],v[2]+.76*sin(y*.15+x*.08+s*.37)
        pad('hook',at,0,1248,70,172,8,36,10,soft=2.1,steps=4)
        pad('dark',at,0,1297,60,74,11,35,6,steps=3)
        pad('camo',at,0,1221,69,126,11,42,10,soft=1.5,steps=4)
        for x in (-31,31):
            cord('sandcloth',[at(x+1.3*sin(y*.12),y,40) for y in range(1165,1281,10)],1.5)
        for y in [1242,1254]:
            cord('edge',[at(x,y+sin(x*.09+s),45-8*(x/33.)**6) for x in range(-33,34,3)],1.8)
        strip('web',[at(0,y,d) for y,d in [(1183,41),(1184,49),(1180,51),(1191,51),(1196,47),(1203,47)]],18,3)
        # Curved hood is one continuous strip over the magazine, tapered return.
        prof=[(1307,9,32),(1336,12,32),(1340,16,32),(1343,26,32),(1341,37,32),(1335,42,32),(1323,46,32),(1308,49,32),(1282,49,31),(1265,49,30),(1244,48,28),(1212,47,24),(1201,47.5,22),(1199,47.8,20)]
        def face(u,y,d,b):
            return at(u*b+2*s*sin(.04*y),y+.8*cos(4*u+y*.12),d+1.0*cos(y*.078+4*u)-2.5*u*u)
        grid('camo',[[face(j/6,y,d,r) for j in range(-6,7)] for y,d,r in prof],(0,0,1))
        for t in [-1,1]:
            cord('web',[face(t,*p) for p in prof],1.48)
            cord('thread',[face(t*.89,y,d+.38,r) for y,d,r in prof[4:]],.53,n=4)
            cord('thread',[at(t*x,y,49.34+.42*sin(x*.13)) for x,y in [(-20,1212),(-10,1225),(0,1236),(11,1249),(22,1262)]],.48,n=4)
        cord('edge',[face(j/6,*prof[-1]) for j in range(-6,7)],1.3)
        for y in (1205,1274):
            cord('thread',[at(j*2.7,y,48.95+1.2*(y>1210)-2*(j/8)**2) for j in range(-8,9)],.6,n=4)
    for s in [-1,1]:
        def small(u,v,d):return wrap(139*s+u,v,d)
        pad('camo',small,0,1255,46,144,6,38,10,soft=1.8,steps=3)
        pad('camo',small,0,1293,44,75,29,43,9,soft=2)
        strip('web',[small(0,y,d) for y,d in [(1187,38),(1204,43),(1248,44),(1276,46),(1308,46),(1326,43),(1332,27),(1331,10)]],19,3.3)
        clasp(small,0,1258,46,26,38,angle=-.07*s)
        pad('edge',small,0,1203,23,11,41,46,3)
    zpocket(wrap,0,1401,193,111,12,35)
    for y in (1380,1410):
        strip('web',[wrap(x,y,39+2.7*cos(x*pi/36)**2-.0004*x*x) for x in range(-72,73,6)],19,2.4,(0,1,0))
        for x in (-54,-18,18,54):cord('sandcloth',[wrap(x,y+v,40.5-.0004*x*x) for v in [-10,10]],1.15,n=4)
    pad('hook',wrap,0,1410,80,40,40,46,4)
    pipe(wrap,0,1410,75,35,3,46,.52,'thread')
    # Sewn KZ-05 patch with a mountain and two stencil numerals.
    def insignia(u,v,d):return wrap(-u,1410+v,47.4+d+.00104*u*u)
    def stitch(x1,y1,x2,y2,r=1.38,mat='sandcloth'):
        cord(mat,[insignia(x1+(x2-x1)*i/3,y1+(y2-y1)*i/3,0) for i in range(4)],r,n=5)
    for x1,y1,x2,y2 in [(-31,-8,-21,10),(-21,10,-10,-8),(-25,-4,-17,-4)]:
        stitch(x1,y1,x2,y2,1.76)
    stitch(-4,-10,-4,10,.79,'thread')
    for origin,lines in [(3,'abcdef'),(19,'afgcd')]:
        for seg in lines:
            x,y,u,v=dict(a=(0,8,10,8),b=(10,8,10,0),c=(10,0,10,-8),d=(10,-8,0,-8),e=(0,-8,0,0),f=(0,0,0,8),g=(0,0,10,0))[seg]
            stitch(origin+x,y,origin+u,v,1.42)
    # The outer reinforcement follows the plate, while the inner yoke bends above the belt.
    def drop(x,y,d):
        return x, y+.018*x,132-.00088*x*x+d+14.2*(1-smooth(1030,1146,y))
    def load(x,y,d):
        f=(1-smooth(1128,1179,y))*(1-.88*smooth(128,172,d))
        return {3:1-f,2:f*.64,1:f*.36}
    pad('camo',drop,0,1117,219,135,-19,10,14,load,1.3,4)
    zpocket(drop,0,1091,207,127,5,40,load)
    for s in [-1,1]:
        strip('web',[drop(76*s,y,d) for y,d in [(1145,0),(1167,13),(1174,14),(1181,9)]],31,3,bone=load)
        cord('sandcloth',[drop(83*s,y,35) for y in [1084,1092,1098]],1.6,load)
def pauldrons():
    # The outer cap is asymmetric. It tapers to the sleeve instead of an oversized dome.
    for s in (-1,1):
        clav,blade,arm=(25,26,27) if s>0 else (4,5,6)
        def weights(x,y,d):
            inner=.65*(1-smooth(190,251,abs(x)))*smooth(1445,1548,y)
            outer=.5*smooth(279,348,abs(x))*(1-smooth(1430,1540,y))
            return {clav:inner,blade:1-inner-outer,arm:outer}
        def dome(t,q,d=0):
            a=.21+q*1.63;r=sin(a)
            x=213+39*q+(83+d)*cos(t)*r
            y=1477+(116+d)*cos(a)+q*(27*(1-cos(t))+7*cos(2*t+.45))
            return s*x,y,(87+d)*sin(t)*r+2
        ang=[i*tau/44 for i in range(45)]
        prof=[(-.112,6),(-.07,5),(0,3),(.03,2)]+[(i/11,1.25*sin(1.33*i)) for i in range(1,12)]+[(1.018,-2),(1.018,-6),(.98,-10),(.63,-12),(.25,-12),(0,-9),(-.112,6)]
        def capuv(i,j,p):
            a=ang[i];r=112*(.21+1.63*prof[j][0])
            return r*cos(a),r*sin(a)
        grid('camo',[[dome(t,q,d) for t in ang] for q,d in prof],(-s,.1,0),weights,project=capuv)
        for q,d,r,mat in [(1.01,-1.7,2.62,'edge'),(.97,.55,1.6,'sandcloth'),(.91,1,.69,'thread')]:
            cord(mat,[dome(t,q,d) for t in ang[:-1]],r,weights,loop=True)
        for a in [-1.17,1.17]:
            cord('sandcloth',[dome(a+.077*sin(i*.36),i/14,1.55) for i in range(1,15)],1.25,weights)
        def patch(u,v,d):return dome(u/79,.738-v/172,1+d)
        pad('hook',patch,0,0,64,61,-5,3.5,6,weights,1,3)
        pipe(patch,0,0,58,56,4,4,.63,'thread',weights)
        # Embroidered unit sign follows the curvature of the loop panel.
        for dy in (5,-5):
            grid('sandcloth',[[patch(t,dy+v-abs(t)*.67+7,6.1) for t in range(-18,19,3)] for v in (-2.4,2.4)],(s,0,0),weights)
        cord('edge',[patch(t,-18,6) for t in (-15,-7,0,7,15)],1.1,weights)
        strip('web',[dome(.32+i*.13,.753,4) for i in range(10)],19,3,(0,1,0),weights)
        clasp(patch,74,-4,4,20,30,weights,pi/2)
        def panel(u,v,d):
            a=u/83
            r=75+d-.00085*(v-1372)**2
            return s*(268-.209*(v-1380)+r*cos(a)),v+.062*u-6*cos(a),r*sin(a)-6
        outline=[(1303,31),(1307,54),(1326,83),(1360,99),(1400,103),(1442,100),(1462,76),(1468,59)]
        rows=[]
        for y,b in outline:
            rows.append([panel(i*b/12,y,5+.89*cos(.12*i*b/12+y*.1)) for i in range(-12,13)])
        grid('camo',rows,(s,0,0),arm,repeat=176)
        under=[[panel(i*b/12,y,-1.7) for i in range(-12,13)] for y,b in outline]
        grid('hook',under,(-s,0,0),arm,repeat=176)
        def contour(vals):return vals[0]+[r[-1] for r in vals[1:]]+vals[-1][-2::-1]+[r[0] for r in vals[-2::-1]]
        grid('web',[contour(rows),contour(under)],None,arm)
        cord('edge',[row[0] for row in rows[::-1]]+rows[0][1:]+[row[-1] for row in rows[1:]],2.45,arm)
        for k in [-1,1]:cord('thread',[panel(k*(b-6),y,5.9) for y,b in outline],.81,arm)
        strip('web',[panel(u,1360+2.1*sin(u*.05),8 if abs(u)<110 else 0) for u in range(-260,262,10)],23,3,(0,1,0),arm)
        clasp(panel,64,1361,11,24,34,arm,pi/2)
def pelvic():
    # Bridge behind the two lapped thigh leaves. The bottom floats off the crotch.
    def place(u,y,d):return u,y,125+d-.00153*u*u+.029*(1010-y)+1.4*cos(.099*y+.019*u)
    def bias(x,y,d):
        # Blend across the centre seam, including the piping on both sides.
        k=.16*(1-smooth(840,990,y))
        right=smooth(-55,55,x)
        return {0:1-k,49:k*(1-right),54:k*right}
    outline=[(840,4),(847,22),(863,39),(883,59),(920,85),(956,99),(977,100),(1022,86),(1045,77)]
    def leaf(at,outline,b):
        rims=[]
        for off in [0,-8]:
            rows=[[at(x*w/10,y,off-.00048*(x*w/10)**2) for x in range(-10,11)] for y,w in outline]
            grid('camo',rows,(0,0,1 if off==0 else -1),b,repeat=111 if len(outline)==8 else 185)
            rims.append(rows[0]+[r[-1] for r in rows[1:]]+rows[-1][-2::-1]+[r[0] for r in rows[-2::-1]])
        grid('sandcloth',rims,None,b)
        line=[at(-w,y,-2-.00048*w*w) for y,w in reversed(outline)]+[at(w,y,-2-.00048*w*w) for y,w in outline]
        cord('edge',line,3.8,b);cord('thread',[add(p,(0,0,3.6)) for p in line],.68,b)
    leaf(place,outline,bias)
    for s,leg in [(-1,49),(1,54)]:
        def flap(u,y,d):
            x=s*(63+u+.14*(1027-y))
            return x,y+.22*u,146+d-.00185*(u+13)**2+1.8*cos(.068*y+.035*u)+.014*(1027-y)
        def hanging(x,y,d):
            # Anchor the web loops and their rolled hardware to the belt.
            k=.13*(1-smooth(882,984,y))
            return {0:1-k,leg:k}
        leaf(flap,[(888,4),(895,20),(908,31),(938,51),(971,55),(1014,54),(1047,45),(1056,40)],hanging)
        for k in (-1,1):
            strip('web',[flap(k*23,y,d) for y,d in [(991,1),(1002,4),(1028,4),(1044,2),(1052,-10)]],19,3,bone=hanging)
            pad('edge',flap,23*k,996,21,6,2,6,2,hanging)
        cord('sandcloth',[flap(-34,1010,-1),flap(-36,970,0),flap(-30,946,0),flap(-20,915,1)],1.2,hanging)
def build():
    shell();collar();harness();magazines();pauldrons()
