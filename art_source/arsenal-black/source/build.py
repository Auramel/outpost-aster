"""OUTPOST ASTER / purely visual game meshes. Run with Blender in background.
All coordinates here are stylized art-space positions. No functional internals."""
import bpy,bmesh,sys,pathlib,os,math,random,json,subprocess
from math import sin,cos,pi,sqrt,tau
from mathutils import Vector,Matrix
from mathutils.geometry import tessellate_polygon
import numpy as np
SRC=pathlib.Path(__file__).resolve().parent
sys.path.insert(0,str(SRC))
from finish import flat,make_finish,skin
args=sys.argv[sys.argv.index('--')+1:]
key=args[0];out=pathlib.Path(args[1]).resolve() if len(args)>1 else SRC.parent
for p in ['models','blender','checks']: (out/p).mkdir(parents=True,exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
sc=bpy.context.scene
sc.unit_settings.system='METRIC'
bpy.context.preferences.filepaths.save_version=0
S,T,G,B,H,R,K,L,E,D,C,O,I,W,Q,F=range(16)
mats=[flat(i) for i in range(16)]
units={'lmg':.6885/825, 'rifle':.5994/627, 'shotgun':.4815/643,'sniper':.9576/930,'launcher':.486/485}[key]
ink=W
part='Body';origin={};groups={};marks={};collections={}
def v(p): return Vector((p[0],-p[2] if len(p)>2 else 0,p[1]))*units
def group(name='Body',o=(0,0,0)):
    global part
    part=name
    if name not in groups:
        groups[name]=[];origin[name]=v(o)
        cl=bpy.data.collections.new(name);sc.collection.children.link(cl);collections[name]=cl
def marker(name,x,z,d=0): marks[name]=v((x,z,d))
group()
def mesh(name,verts,faces,m,b=0,smooth=38,seg=3):
    me=bpy.data.meshes.new(name)
    me.from_pydata(verts,[],faces)
    me.update()
    bm=bmesh.new();bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    bm.to_mesh(me);bm.free()
    me.set_sharp_from_angle(angle=math.radians(smooth))
    me.polygons.foreach_set('use_smooth',np.ones(len(me.polygons),dtype=bool))
    obj=bpy.data.objects.new('Part_'+name,me);collections[part].objects.link(obj)
    me.materials.append(mats[m])
    if b>.01:
        be=obj.modifiers.new('Soft tooling','BEVEL');be.width=b*units;be.segments=min(seg,1 if b < .82 else 2 if b<1.6 else 3);be.limit_method='ANGLE';be.angle_limit=math.radians(33)
        be.harden_normals=True;be.use_clamp_overlap=True;be.use_clamp_overlap=True
        wn=obj.modifiers.new('Weighted faces','WEIGHTED_NORMAL');wn.keep_sharp=True;wn.weight=45
    groups[part].append((obj,m))
    return obj
def rounded(poly,r,n=3):
    if not r:return poly
    acc=[]
    for j,b in enumerate(poly):
        a,b,c=Vector(poly[j-1]),Vector(b),Vector(poly[(j+1)%len(poly)])
        s=b+(a-b).normalized()*min(r,(a-b).length*.43)
        e=b+(c-b).normalized()*min(r,(c-b).length*.43)
        for k in range(n+1):
            t=k/n;acc.append(tuple((1-t)**2*s+2*t*(1-t)*b+t*t*e))
    return acc
def area(p):return sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(p,p[1:]+p[:1]))
def plate(poly,w,m=S,b=1,d=0,r=0,holes=(),name='Panel',axis='y',seg=3):
    contours=[rounded(poly,r)]+list(holes)
    pp=[];edges=[];loops=[]
    for i,c in enumerate(contours):
        c=list(c)
        if (area(c)<0) != bool(i):c=c[::-1]
        k=len(pp);pp+=c
        loops.append([Vector((float(a),float(z),0)) for a,z in c])
        edges.extend([(k+j,k+(j+1)%len(c)) for j in range(len(c))])
    n=len(pp)
    coords=[]
    for delta in [d-w/2,d+w/2]:
        for x,z in pp:
            coords.append(v((x,z,delta) if axis=='y' else ((delta,z,x) if axis=='x' else (x,delta,z))))
    faces=[(a,b,b+n,a+n) for a,b in edges]
    if holes:
        tri=tessellate_polygon(loops)
        if tri and not isinstance(tri[0][0],int):
            ids={tuple(a):i for i,a in enumerate(sum(loops,[]))}
            tri=[tuple(ids[tuple(a)] for a in t) for t in tri]
        faces+=tri+[tuple(n+i for i in reversed(t)) for t in tri]
    else:faces.extend([tuple(range(n)),tuple(reversed(range(n,2*n)))])
    return mesh(name,coords,faces,m,b,seg=seg)
def rect(x1,z1,x2,z2,w,m=S,b=1,d=0,r=0,name='Panel'):
    return plate([(x1,z1),(x2,z1),(x2,z2),(x1,z2)],w,m,b,d,r,name=name,seg=(2 if b<1 else 3))
def line(p,q,r,m=B,r2=None,n=20,b=.15,name='Rod'):
    a,c=v(p),v(q)
    axis=(c-a).normalized()
    side=axis.orthogonal().normalized()
    up=axis.cross(side).normalized()
    cir=[(side*cos(tau*j/n)+up*sin(tau*j/n))*units for j in range(n)]
    verts=[a+x*r for x in cir]+[c+x*(r if r2 is None else r2) for x in cir]
    faces=[(j,(j+1)%n,n+(j+1)%n,n+j) for j in range(n)]+[tuple(range(n)),tuple(range(n,n*2))]
    return mesh(name,verts,faces,m,b,30,2)
def lathe(pairs,z=0,m=B,d=0,n=40,be=.27,name='Collar',close=False):
    if max(p[1] for p in pairs)<12: n=min(n,20)
    vs=[v((x,z+r*sin(tau*i/n),d+r*cos(tau*i/n))) for x,r in pairs for i in range(n)]
    j=len(pairs)
    fs=[(a*n+i,a*n+(i+1)%n,((a+1)%j)*n+(i+1)%n,((a+1)%j)*n+i) for a in range(j if close else j-1) for i in range(n)]
    if not close:fs.extend([tuple(range(n)),tuple(range((j-1)*n,j*n))])
    return mesh(name,vs,fs,m,be,32,2)
def tube(x1,x2,r,z=0,m=B,d=0,b=.32,n=36):
    return lathe([(x1,r),(x2,r)],z,m,d,n,b)
def ring(a,h,r,inner,z=0,m=G,d=0,b=.25,n=36):
    return lathe([(a,inner),(a,r),(a+h,r),(a+h,inner)],z,m,d,n,b,close=True)
def pin(x,z,d,r=3,m=G,slot=True):
    s=1 if d>0 else -1
    line((x,z,d-s*.65),(x,z,d+s*.9),r*1.1,B,n=16,b=.25,name='Washer')
    line((x,z,d+s*.53),(x,z,d+s*1.7),r*.81,m,n=16,b=.25,name='Stud')
    if slot:line((x,z,d+s*1.6),(x,z,d+s*1.8),r*.45,K,n=6,b=0,name='Recess')
def ball(p,r,m):
    x,z,d=p;n=24
    return lathe([(x+r*cos(pi*(.01+.98*i/14)),r*sin(pi*(.01+.98*i/14))) for i in range(15)],z,m,d,n,0)
def path(pts,rad,m,d=0,n=12):
    for a,c in zip(pts,pts[1:]):line((*a,d),(*c,d),rad,m,n=n,b=.05)
def both(x,z,w,r=3,m=G,slot=True):
    for i in [-1,1]:pin(x,z,i*w,r,m,slot)
def frame(x,z,w,h,depth,t,m,corner=3,axis='y',d=0):
    cont=lambda a,b:[(x-a,z-b),(x+a,z-b),(x+a,z+b),(x-a,z+b)]
    return plate(cont(w/2,h/2),depth,m,min(t*.25,.8),d,corner,[rounded(cont(w/2-t,h/2-t),corner*.72)],'Frame',axis)
def bar(x1,z1,x2,z2,w,h,m,d=0,b=.7):
    n=Vector((z1-z2,x2-x1)).normalized()*h*.5
    a,c=Vector((x1,z1)),Vector((x2,z2))
    return plate([tuple(a+n),tuple(c+n),tuple(c-n),tuple(a-n)],w,m,b,d,name='Strut')
def stamp(t,x,z,d,size=6,m=K):
    font_path=os.getenv("OA_FONT","/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf")
    cu=bpy.data.curves.new('Type','FONT');cu.body=t;cu.size=units*size;cu.resolution_u=3
    cu.align_x='CENTER';cu.align_y='CENTER';cu.extrude=.00008
    if os.path.isfile(font_path):cu.font=bpy.data.fonts.load(font_path,check_existing=True)
    obj=bpy.data.objects.new('Mark',cu);collections[part].objects.link(obj)
    obj.location=v((x,z,d));obj.rotation_euler=(pi/2,0,0 if d>=0 else pi)
    bpy.context.view_layer.update()
    me=bpy.data.meshes.new_from_object(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    me.transform(obj.matrix_world)
    bpy.data.objects.remove(obj,do_unlink=True)
    obj=bpy.data.objects.new('Index',me);collections[part].objects.link(obj)
    me.materials.append(mats[m]);groups[part].append((obj,m))

def crest(contour,a,b,m,name='Fold',bevel=1):
    return plate(contour,b-a,m,bevel,(a+b)*.5,0,(),name,'x',seg=2)
def diagonal(a,b,r,mat,d=0,n=14):
    line((a[0],a[1],d),(b[0],b[1],d),r,mat,n=n,b=.3)
def ridge(p,d,rr,m,ns=12):
    # A continuous rounded pressed bead that follows the highlight on a stamped panel.
    p=[Vector(xx) for xx in p]
    vs=[];fs=[]
    for i,pt in enumerate(p):
        direction=(p[min(i+1,len(p)-1)]-p[max(0,i-1)]).normalized()
        nor=Vector((-direction.y,direction.x))
        for j in range(ns):
            u,vv=pt+nor*(rr*math.sin(j*tau/ns))
            vs.append(v((u,vv,d+rr*math.cos(j*tau/ns))))
        if i:
            a=(i-1)*ns
            for j in range(ns):
                k=a+j;l=a+(j+1)%ns
                fs.append((k,l,l+ns,k+ns))
    fs+=[tuple(range(ns)),tuple(range(len(vs)-ns,len(vs)))]
    mesh('Rolled stamping',vs,fs,m,.32,48,2)
def crosspin(xx,yy,depth,rad,m=F,bore=False):
    for s in [-1,1]:
        line((xx,yy,s*(depth-.6)),(xx,yy,s*(depth+.81)),rad,G,n=16,b=.25)
        line((xx,yy,s*(depth+.55)),(xx,yy,s*(depth+2.25)),rad*.83,m,rad*.66,n=16,b=.53)
        if bore:line((xx,yy,s*(depth+2)),(xx,yy,s*(depth+2.43)),rad*.44,K,n=6,b=0)
def roundloop(x,z,w,h,b):
    return rounded([(x-w/2,z-h/2),(x+w/2,z-h/2),(x+w/2,z+h/2),(x-w/2,z+h/2)],b,4)
def pad(x,z,h,w=39):
    rect(x-6,z-h/2,x+10,z+h/2,w,R,2.7,r=5,name='Pad')
    rect(x-8,z-h/2+.5,x-5,z+h/2-.5,w-.5,F,.7,r=2)
    for i in range(int((h-14)/6)):
        zz=z-h/2+8+i*6
        rect(x+8,zz,x+11,zz+2.6,w-5,B,.6)
def feet(x,z,dx,w=17):
    # Slim supports are folded for display. Independent hinge-space origins in GLB.
    for a in [1,-1]:
        d=a*w
        line((x,z,0),(x,z,d),8.5,F,b=.65)
        group('LegL' if a>0 else 'LegR',(x,z,d))
        end=x+dx;s=1 if dx>0 else -1
        tube(min(x,end)+4,max(x,end)-4,5.1,z,B,d)
        line((x,z,d),(x+dx*.60,z,d),6.1,G,b=.5)
        for q in [x+s*14,x+dx*.58,end-18*s]: tube(q-3,q+3,6.8,z,F,d,.4,20)
        line((end-17*s,z,d),(end,z,d),7.4,R,9,n=22,b=.55)
        for j in range(5):tube(end-(3+j*2)*s-0.65,end-(3+j*2)*s+.65,9,z,B,d,.17,16)
        line((x,z,d-a*4),(x,z,d+a*4),8.7,T,n=16,b=.7)
        pin(x,z,d+a*4,4,H)
        group()
def sig(x,z,d,txt,small):
    stamp(txt,x,z,d,8)
    stamp(small,x,z-6.1,d,4.6)
    marker('Mark',x,z,d)
def brake(x,z,r=13,m=G):
    lathe([(x,r*.71),(x+2,r),(x+47,r),(x+51,r*.89),(x+60,r*.89),(x+62,r),(x+74,r),(x+75,r*.83),(x+75,r*.49),(x,r*.49)],z,m,0,36,.42,'Front',True)
    tube(x+16,x+75,r*.54,z,K)
    for j in range(2):
        a=x+6+15*j
        for side in (-1,1):
            rect(a,z-r*.45,a+9,z+r*.45,.85,K,.28,side*(r-.04),2.3)
    for q in (x+45,x+60,x+71):tube(q,q+1.7,r*1.015,z,B)
# Screen-space study. X and Y are points in the supplied profile, not real dimensions.
def x(a):return a-840
def z(a):return 362-a
def pf(P):return [(x(a),z(b)) for a,b in P]
def pt(a,b,d=0):return (x(a),z(b),d)
def ptpoly(P,w,m,b=1,d=0,r=0,holes=(),nm='Shell',seg=3):
    return plate(pf(P),w,m,b,d,r,[pf(h) for h in holes],nm,seg=seg)
def box(a,b,c,y,w,m,bv=1,d=0,r=0):return rect(x(a),z(y),x(c),z(b),w,m,bv,d,r)
def strip(a,b,c,y,w,h,m,d=0,bv=.4):return bar(x(a),z(b),x(c),z(y),w,h,m,d,bv)
def disc(a,b,d,r,m=G,slot=False):pin(x(a),z(b),d,r,m,slot)
def axle(a,b,r,cy=362,m=G,d=0,bv=.35,n=32):tube(x(a),x(b),r,z(cy),m,d,bv,n)
def turn(P,y,m=G,d=0,n=40,be=.42,close=False):
    return lathe([(x(a),b) for a,b in P],z(y),m,d,n,be,'Turned',close)
def callout(t,a,b,d,sz,m=W):stamp(t,x(a),z(b),d,sz,m)
def locate(name,a,b,d=0):marker(name,x(a),z(b),d)
def arch(profile,start,end,m,name,bevel=.6):
    return plate([(d,z(h)) for d,h in profile],end-start,m,bevel,x((start+end)/2),0,(),name,'x',seg=2)
def sidepin(a,b,d,r,m,slot=True):
    for s in (-1,1):disc(a,b,s*d,r,m,slot)
def vented(a,b,rr,count):
    # Curved exterior sculpt. Each island is bent around the same rounded envelope.
    sectors=12; step=tau/sectors; span=(b-a)/count
    vs=[];fs=[]
    for row in range(sectors):
        theta=row*step+.021
        for i in range(count):
            center=a+span*(i+.5)
            base=len(vs)
            # Rounded, punched open windows, interrupted by narrow wraparound webs.
            per=16
            loops=[]
            for j in range(per):
                corner=j//4
                a0=(corner*4+(j%4)*4/3)*tau/per
                u,vv=cos(a0),sin(a0)
                ox,oy=[(1,1),(-1,1),(-1,-1),(1,-1)][corner]
                # Corners of the tile share the same end points between adjacent cells.
                dx=[(1,.0),(1,.5),(1,1),(.5,1),(0,1),(-.5,1),(-1,1),(-1,.5),(-1,0),(-1,-.5),(-1,-1),(-.5,-1),(0,-1),(.5,-1),(1,-1),(1,-.5)][j]
                shf=.78*sin(theta*2)
                uv=[]
                for rr2,w,h,c in [(rr,0,0,0),(rr,span*.419,4.36,3.6),(rr-.52,span*.392,3.73,3.25),(rr-2.85,span*.391,3.6,3.15),(rr-2.85,0,0,0)]:
                    if w==0:du=dx[0]*span/2;angle=theta+dx[1]*step/2
                    else:du=ox*(w-c)+u*c+shf;angle=theta+(oy*(h-c)+vv*c)/rr
                    uv.append(v(pt(center+du,362-rr2*sin(angle),rr2*cos(angle))))
                loops.append(uv)
            for k in range(5):vs.extend([uv[k] for uv in loops])
            for k in range(5):
                o=base+k*per;q=base+((k+1)%5)*per
                for j in range(per):
                    jj=(j+1)%per
                    fs.append((o+j,o+jj,q+jj,q+j))
    mesh('VentedCurve',vs,fs,T,0,32)
def front():
    # Plain, compact dark end cap with deeply shaded recesses.
    axle(248,319,9.9,362,G)
    turn([(213,11),(214,12.3),(216,13.4),(219,13.4),(219,8.5),(213,8.5)],362,G,n=40,close=True)
    axle(218,245,8.9,362,K)
    turn([(239,13.4),(246,13.4),(249,12.3),(251,11.1),(263,11.1),(265,12.3),(271,12.3),(272,10),(270,7.3),(239,7.3)],362,G,n=40,close=True)
    for i in range(6):
        a=tau*(i+.50)/6
        vs=[];fs=[]
        for xx,theta in [(218.6,.516),(219.7,.397),(221.8,.287),(236.2,.287),(238.6,.397),(239.42,.516)]:
            for j in range(10):
                u=(j if j<5 else 9-j)/4
                t=a+(u*2-1)*theta
                rad=13.32 if j<5 else 8.86
                vs.append(v(pt(xx,362-rad*sin(t),rad*cos(t))))
        for n in range(5):
            for j in range(10):
                u=10*n+j;w=10*n+((j+1)%10)
                fs.append((u,w,w+10,u+10))
        fs+=[tuple(range(10)),tuple(range(50,60))]
        mesh("Dark tip",vs,fs,G,.35,34,2)
    for xx in [217,246,251,260,266,270]:
        ring(x(xx),1.2,13.43 if xx==217 else 12.51 if xx in [246,266,270] else 11.48,8.4,0,B)
    axle(285,314,15,362,B)
    axle(292,309,16.3,362,G)
    # Front silhouette, including open ears of the little sight.
    ptpoly([(282,354),(293,329),(295,308),(311,308),(310,326),(317,345),(311,354)],15,G,.93,r=2.3,holes=[rounded([(290,346),(299,328),(305,329),(308,345)],2)])
    for s in [-1,1]:
        line(pt(301,322,s*8),pt(301,309,s*11),6.2,B,6.6,b=.55)
        ptpoly([(295,318),(294,301),(297,298),(306,298),(307,302),(308,319)],3.8,G,.83,11*s,2.4)
    line(pt(302,320),pt(302,301),1.85,G,n=14)
    sidepin(302,319,11,5,F,False)
    box(284,373,312,379,17,B,.7,r=2)
    axle(306,631,13,362,B)
    axle(311,631,14.6,362,K)
    vented(315,453,22.58,7)
    vented(490,576,23.95,4)
    axle(304,316,22.4,362,T);axle(452,457,24.3,362,F)
    axle(457,472,19.5,362,G);axle(466,470,21.5,362,H)
    axle(469,475,23.45,362,B);axle(473,490,23.91,362,T)
    axle(575,610,24.0,362,T)
    for xx in [453,474,600,605]:
        axle(xx,xx+1.35,24.4,362,G,bv=.24)
    # Narrow horizontal flutes catch a bright grazing reflection.
    for j in range(24):
        ang=tau*j/24+.09
        for p,q,rr in [(308,314,22.47),(474,490,23.97),(575,606,24)]:
            line(pt(p,362-rr*sin(ang),rr*cos(ang)),pt(q,362-rr*sin(ang),rr*cos(ang)),.46,T,n=6,b=0)
    # Subtle longitudinal machining on the curved grille.
    for j in range(12):
        t=tau*(j+.50)/12+.021
        for p,q,rr in [(314,451,22.26),(488,576,23.56)]:
            line(pt(p,362-rr*sin(t),rr*cos(t)),pt(q,362-rr*sin(t),rr*cos(t)),.49,G,n=6,b=0)
    for d in [-1,1]:
        ptpoly([(609,340),(627,329),(633,332),(626,382),(613,385),(605,378)],4.85,T,1.2,d*21.6,4)
        disc(614,378,d*24,3.8,B,True)
        for xx in [353,406,505,547]:
            disc(xx,343,15*d,3.35,G,True)
        disc(596,382,14*d,3.25,G,True)
    # Upper sight line and tucked lower rail.
    # Upper sight-line rib and folded support, kept clear of the support hand.
    turn([(388,7.3),(393,10),(490,10),(500,11),(603,11)],329,G)
    axle(392,411,10,329,T)
    box(411,318,590,329,15,G,.61)
    for s in (-1,1):
        ptpoly([(503,324),(510,319),(587,319),(590,335),(507,338)],5.4,T,1.2,s*13,2.8)
        box(513,324,580,333,1.2,G,.4,16*s,2)
        for xx in (516,577):disc(xx,328,16.7*s,1.8,H)
    ptpoly([(585,342),(592,300),(624,298),(636,312),(653,318),(659,349),(625,356)],35,T,1.6,r=2.1)
    sidepin(597,305,17.4,4,H,False)
    box(586,334,630,381,42,F,2,0,5)
    box(603,340,630,384,45,S,2,0,3)
    box(453,383,609,390,21,B,.83,r=2.2)
    box(455,388,610,394,18,G,.7,r=2.5)
    for xx in range(458,608,10):
        arch([(-8,392),(-11.1,395),(-10,398),(10,398),(11.1,395),(8,392)],xx,xx+6,G,'Lower rail',.44)
    for xx in (466,601):sidepin(xx,388,10.44,2.4,F)
    # No extra support, folded leg or grip below either section.
    locate('Muzzle',213,362)
    locate('Grip_L',519,380)
def railset(a,b,y):
    # Sculpted notches in the top profile.
    box(a,y+4,b,y+9.4,17,B,.62)
    n=round((b-a)/10.5)
    for i in range(n):
        xx=a+i*(b-a)/n
        arch([(-8,y+5),(-11.6,y+2),(-10.4,y),(10.4,y),(11.6,y+2),(8,y+5)],xx,xx+6.6,G,'Serration',.32)
def receiver():
    # Tapered stamped side panels, narrow folded edges, visible rivets.
    ptpoly([(626,330),(650,319),(688,318),(930,324),(936,340),(933,413),(906,410),(865,403),(743,394),(625,387)],42.6,S,1.52,r=2.2,nm='Housing')
    for s in (-1,1):
        strip(628,387,928,410,1.68,2.62,T,21.27*s,.49)
        strip(690,393,740,396,1.5,.9,H,22.07*s,.24)
        for xx,yy,rr in [(638,354,3.6),(656,354,4),(652,379,3.6),(676,376,2.9),(704,353,2.7),(918,357,5.4),(912,399,3.5)]:
            disc(xx,yy,s*21.68,rr*1.1,H)
        box(702,373,733,385,1.7,T,.48,21.25*s,5.2)
        box(705,375,731,383,1.6,B,.46,22*s,3.6)
        strip(645,349,929,349,1.15,1.42,B,s*21.7,.3)
        strip(849,353,901,353,.83,.62,H,s*21.46,.16)
    # Pressed receiver, polished lower seam and split groove.
    for d in (-1,1):
        for xx,yy,rr in [(691,381,3.7),(709,358,2.35),(890,367,2.6),(832,355,2.6)]:
            disc(xx,yy,d*21.56,rr,G,False)
        strip(630,385,737,393,1.08,1.2,S,d*22,.25)
        strip(851,399,926,408,1.2,1.08,H,d*22,.2)
        box(700,371,734,385,1.8,G,.65,d*22,5.6)
        box(703,373,731,383,1.2,B,.57,d*23,4.2)
    # Low, planar upper with faceted shoulders and a long understated side ridge.
    arch([(-22.8,348),(-22.8,326),(-20.2,321),(-19.8,313),(-15.3,306),(-11,303),(11,303),(15.3,306),(19.8,313),(20.2,321),(22.8,326),(22.8,348)],649,927,T,'Upper',1.33)
    ptpoly([(914,304),(941,304),(948,307),(950,321),(941,327),(942,337),(951,345),(945,349),(910,349)],40,T,1.37,r=2.2)
    box(920,305.6,954,316,26,B,1.87,r=3.1)
    for j in range(5):box(926+j*5.2,303.4,929+j*5.2,312,28,F,.49,r=1.3)
    for s in (-1,1):
        strip(652,325,941,325,1.25,1.6,T,s*22.95,.42)
        strip(661,327,938,327,1.15,.85,T,s*22.95,.32)
        strip(660,304,922,304,1.32,1.7,F,s*12.23,.32)
        strip(653,346,933,346,1.15,1.12,G,22.78*s,.24)
        strip(668,316,919,316,1.5,.98,S,19.78*s,.25)
    if key=='rifle':railset(425,586,313)
    railset(659,921,296)
    box(610,297,667,305,21,G,.67,r=2.1)
    box(641,298,659,320,23,T,1.6,r=4)
    sidepin(616,301,13,5.8,F,False);sidepin(656,299,13,5.2,G,False)
    for j in range(8):box(617+j*5.35,296,619+j*5.35,300,17,F,.24)
    # Characteristic pressed side bridge with two true openings.
    ptpoly([(739,388),(745,366),(751,361),(866,361),(879,366),(881,380),(870,388),(869,399),(858,402),(834,392),(794,390),(782,397),(748,395)],7.1,F,1.02,24.27,3,[
        rounded([(750,371),(787,369),(787,383),(750,387)],3.8),
        rounded([(807,370),(863,370),(863,389),(843,385),(811,381)],3)],'Side bridge')
    strip(748,363,867,363,1.8,3.35,H,27.7,.51)
    strip(751,389,783,385,2.15,3.25,H,27.8,.46)
    strip(813,385,855,391,2.35,3.25,H,27.9,.45)
    for a,b,r in [(744,390,3.1),(797,378,4.6),(870,373,3.3)]:disc(a,b,28,r,H,True)
    for an,bn,cn,dn in [(751,370,786,369),(809,370,863,370),(791,370,790,385),(866,374,864,390)]:
        strip(an,bn,cn,dn,1.2,1.55,H,27.9,.44)
    # Far side has a separate sliding piece and control lever.
    box(661,328,799,348,2.5,B,.6,-22.85,4)
    strip(917,358,742,382,3,10,G,-23.5,1.3)
    box(735,376,757,389,5,B,.9,-25,2)
    group('Bolt')
    locate('BoltGrip',766,337,-49)
    box(664,329,769,345,2,H,.84,-24.3,4)
    line(pt(761,338,-24),pt(764,337,-52),4.3,G,7,n=22,b=.72)
    box(757,330,775,342,16,G,2.8,-49,3.4)
    group()
    callout('А-02' if key=='rifle' else 'ДК-12',681,363,21.55,8.3,ink)
    callout('6П34.02' if key=='rifle' else 'КС-23.12',681,369,21.55,4.35,ink)
    locate('Mark',681,363,21.5)
    locate('Eject',715,339,-23)

def lower():
    # Simulated one-piece curved magazine. The visible spine follows the supplied artwork.
    group('Magazine')
    locate('MagSeat',730,393)
    def curve(P,t):
        u=1-t
        return Vector(P[0])*u*u*u+Vector(P[1])*3*t*u*u+Vector(P[2])*3*u*t*t+Vector(P[3])*t*t*t
    def pos(t,f):
        front=curve([(691,389),(673,466),(659,525),(606,602)],t)
        back=curve([(767,393),(760,471),(733,572),(698,655)],t)
        return tuple(front.lerp(back,f))
    def band(t,u,p,q,w,m,b,d):
        steps=max(2,round((u-t)*18))
        ptpoly([pos(t+(u-t)*j/steps,p) for j in range(steps+1)]+[pos(t+(u-t)*j/steps,q) for j in range(steps,-1,-1)],w,m,b,d,nm='Magazine mould')
    band(-.036,1.,0,1,33,D,3.8,0)
    band(.973,1.008,-.006,1.018,36.5,B,1.34,0)
    ptpoly([(610,599),(696,646),(703,647),(701,656),(671,654),(617,611)],36.7,D,.82,r=2)
    for s in [-1,1]:
        band(.033,.977,.045,.099,2.1,Q,.72,16.75*s)
        band(.033,.977,.044,.059,.92,Q,.4,17.65*s)
        band(.02,.97,.755,.807,1.68,B,.45,16.5*s)
        band(.012,.975,.807,.973,1.5,B,.6,16.5*s)
        band(.049,.97,.754,.761,.91,D,.25,17.35*s)
        band(.054,.968,.953,.964,1.15,G,.23,17.34*s)
        strip(613,606,671,646,2.4,3.92,G,s*18.31,.72)
        strip(671,651,696,652,1.36,3.61,B,s*18.52,.62)
        band(.017,.048,.03,.976,1.5,B,.39,16.37*s)
    group()
def back_grip():
    # Trigger and guard
    ptpoly([(757,399),(768,397),(785,408),(778,437),(770,442),(760,436)],27,B,1.55,r=3.4)
    sidepin(770,422,14.2,3.9,H)
    strip(766,431,768,453,12,4,G,0,.8)
    ptpoly([(768,398),(840,398),(856,408),(849,451),(842,456),(829,456),(781,446),(773,439)],15,B,.82,0,6,
        [rounded([(779,404),(845,404),(844,442),(840,451),(829,452),(784,443),(777,436)],6)],'Guard')
    ptpoly([(814,402),(824,401),(831,411),(830,423),(824,432),(814,439),(809,438),(818,433),(823,426),(824,418),(822,412)],8.6,F,.75,r=2)
    # Pistol grip. This is the rear hand position, there is no grip on the fore-end.
    ptpoly([(849,400),(914,406),(902,419),(897,435),(905,447),(923,464),(930,487),(939,517),(939,535),(918,540),(866,543),(868,522),(864,502),(864,492),(860,481),(859,471),(856,460),(851,450),(848,432)],40,Q,4.2,0,7,nm='Grip')
    ptpoly([(865,536),(937,529),(941,535),(906,542),(866,544)],42,R,1.7,r=3.5)
    for s in [-1,1]:
        ptpoly([(855,419),(874,419),(889,422),(891,435),(900,449),(865,441),(854,430)],1.9,B,.69,20*s,6)
        ptpoly([(859,421),(885,425),(886,434),(891,441),(862,431)],1.55,D,.46,21*s,4)
        for i in range(11):
            yy=459+i*6.28
            for j in range(6):
                xx=872+min(i,6)*1.6+j*5.9+2.87*(i%2)
                if (yy<470 and xx>900) or (yy>517 and j==0):continue
                line(pt(xx,yy,s*19.72),pt(xx,yy,s*20.55),2.02,R,1.82,n=9,b=0)
                line(pt(xx,yy,s*20.44),pt(xx,yy,s*20.74),1.42,K,n=8,b=0)
        # The grip is continuous under the old screenshot's interface.
        for j in range(3):
            strip(915+j*5.3,488,923+j*4.4,517,1.55,2.4,D,s*19.56,.55)
        strip(857,448,881,455,1.9,2.8,Q,s*19.89,.63)
        for i in range(4):strip(862+2.5*i,467+13*i,871+2.5*i,471+13*i,1.5,2.75,D,s*19.4,.51)
    locate('Grip_R',889,462)
def stock():
    # Tapered stock with a shadow gap at the comb, separate toe and butt textures.
    box(933,348,981,410,45,T,2.1,r=3)
    box(935,350,969,409,49,G,1.32,r=3)
    box(942,352,963,403,51,S,1.55,r=2.2)
    sidepin(950,389,25.9,6.6,F)
    ptpoly([(966,349),(1203,348),(1199,370),(1172,405),(1143,411),(1022,415),(961,412)],45,L,3.24,r=5.1,nm='Comb')
    ptpoly([(978,402),(1168,401),(1224,402),(1208,416),(1147,425),(1136,425),(1021,419)],29,B,1.77,r=3)
    strip(1141,420,1201,408,32,7.3,D,0,1.5)
    # Shoulder gap and diagonal hinge behind the smooth comb.
    box(1182,351,1234,362,27,B,1.6,r=3.1)
    strip(1192,365,1209,364,27,5,G,0,1.2)
    # Continuous top shoulder and two-stage side recess.
    arch([(-23.1,367),(-23.1,358),(-19.1,351),(-12.2,347),(12.2,347),(19.1,351),(23.1,358),(23.1,367)],971,1202,L,'Comb radius',1.31)
    for s in [-1,1]:
        box(991,371,1160,385,1.6,E,.51,22.26*s,2.95)
        box(997,373,1115,383,1.7,L,.42,22.76*s,2.2)
        box(1118,373,1157,383,1.5,K,.48,23.12*s,1.8)
        strip(984,367,1186,367,1.1,1.48,T,22.76*s,.38)
        box(965,372,986,404,3,T,.58,22.63*s,2.7)
        box(969,376,980,399,2,B,.51,24.2*s,2.3)
        for i in range(4):box(970,378+5*i,979,380+5*i,1.5,F,.31,25.4*s)
    ptpoly([(1162,419),(1194,402),(1210,369),(1221,347),(1257,347),(1230,545),(1204,541),(1188,501),(1184,484),(1188,469),(1179,447)],
           40,G,1.56,0,6,[rounded([(1209,380),(1219,367),(1243,367),(1237,405),(1205,406)],8),
           rounded([(1189,493),(1195,484),(1201,487),(1216,536),(1205,535)],3.3)],'Tail brace')
    ptpoly([(1180,412),(1204,396),(1219,397),(1218,424),(1210,440),(1190,454),(1180,450),(1174,429)],42,S,1.22,r=6)
    for s in [-1,1]:
        disc(1200,423,21*s,9.4,B,True)
        strip(1198,416,1203,431,1.9,2.8,G,s*23.1,.3)
        strip(1191,410,1209,380,2.21,3.21,T,s*20.51,.66)
        strip(1218,412,1209,438,1.63,2.72,T,s*21.07,.59)
        disc(1230,387,20*s,11.6,F,False)
        line(pt(1230,387,20.5*s),pt(1230,387,22.2*s),8.8,K,n=20)
        strip(1192,454,1211,443,2.7,3.4,E,21.32*s,.65)
    line(pt(1230,387,-20),pt(1230,387,20),15.8,B,n=24)
    for s in (-1,1):
        for j in range(22):
            a=2*pi*j/22;u=2*pi*(j+1)/22
            line(pt(1230+12.61*cos(a),387+12.61*sin(a),23*s),pt(1230+12.61*cos(u),387+12.61*sin(u),23*s),1.2,F,n=8,b=.12)
    for j in [-1,1]:line(pt(1230,387,20*j),pt(1230,387,22.7*j),10.2,K,n=26)
    ptpoly([(1248,346),(1261,346),(1242,545),(1222,545),(1217,533)],44,T,1.7,r=4)
    ptpoly([(1258,346),(1279,347),(1266,458),(1246,545),(1227,545)],48,R,2.6,r=5.6)
    for s in [-1,1]:
        strip(1263,352,1234,540,2.1,3.5,B,23.6*s,.59)
        strip(1255,353,1226,541,1.86,3.12,G,22*s,.59)
        strip(1217,534,1202,490,1.86,3.62,T,20*s,.5)
    for i in range(19):
        yy=357+9.65*i
        xx=1277-0.114*(yy-350)-.122*max(yy-453,0.)
        strip(xx-11,yy+3,xx+3,yy,50,4.4,B,0,.77)
    locate('Butt',1261,446)
def optic():
    group('Optic',pt(792,301))
    box(740,285,850,303,46,B,1.77,r=3.5)
    box(758,296,821,306,50,G,1.4,r=2.1)
    # Cut-back sight hood. Open arch, nested rear seal and side wheel.
    profile=[(-29,72),(-29,120),(-26,132),(-22,137),(-14,140),(14,140),(22,137),(26,132),(29,120),(29,72)]
    cut=rounded([(-24,79),(-24,122),(-20,131),(-14,135),(14,135),(20,131),(24,122),(24,79)],4)
    plate(profile,40,G,.91,x(798),3,[cut],'Shield','x')
    frame(0,z(251),48.5,51.3,26,3.8,B,13,'x',x(823))
    frame(0,z(251),49,52.3,4,2.1,F,13,'x',x(837.5))
    frame(0,z(251),45.2,48.6,3,2.5,G,11,'x',x(840.1))
    frame(0,z(251),43.1,45.3,3,2,I,10,'x',x(838.41))
    frame(0,z(251),41.6,44.1,3,1.47,B,9,'x',x(834.3))
    frame(0,z(252),53,57,6,2.15,G,12,'x',x(779))
    ptpoly([(776,279),(829,271),(840,269),(850,278),(849,298),(777,298)],47,D,2.7,r=4)
    for s in (-1,1):
        ptpoly([(822,271),(836,250),(840,250),(850,277),(848,289),(828,286)],3.56,D,1.44,s*23.4,2.5)
    box(785,280,851,300,49,G,2,r=4)
    turn([(722,11),(727,15),(734,17),(756,17),(766,15),(789,16)],281,G,n=36)
    axle(728,754,17.4,281,D)
    for i in [724,728,750,762]:axle(i,i+2.4,16.9,281,B)
    for s in (-1,1):
        ptpoly([(750,293),(764,257),(772,231),(779,223),(790,222),(814,222),(821,227),(820,242),(823,261),(831,278),(836,293),(824,301),(773,302)],4.1,F,1.05,27.7*s,4,nm='Sight shield')
        ptpoly([(766,290),(778,277),(809,277),(829,282),(836,289),(828,297),(806,299),(772,299)],2.3,B,.7,29.9*s,3.5)
        disc(766,293,s*30.4,9.3,H,True);disc(812,293,31*s,3.7,H,True)
        box(796,269,828,281,1.05,O,.35,29.5*s,1.6)
        box(796,276,828,280,1.1,E,.28,30.09*s,.45)
        for q in range(2):box(800,270.8+2.1*q,822-5*q,271.6+2.1*q,.47,G,.15,30.18*s)
        strip(765,289,768,296,1.78,1.7,B,32*s,.33)
        box(837,280,851,295,4,F,.65,23*s,1.6)
        for i in range(3):strip(836+i*2.7,267+i*3,838+i*2.7,278+i*3,3.54,1.45,Q,s*23.45,.29)
        line(pt(766,293,s*31.15),pt(766,293,s*32.52),8.09,G,n=32,b=.56)
        strip(759,290,773,296,1.63,1.93,K,33*s,.23)
        strip(759,292,772,298,1.24,1.17,H,33*s,.19)
    callout('АСТЕР',797,245,29.95,10.8,W)
    callout('01',827,293,31.25,4.6,H)
    for d in (-10,10):
        box(849,284,854,296,17,B,.8,d,2)
        for j in range(2):box(853,287+j*4,855,289+j*4,10,F,.3,d,.6)
    locate('Glass',810,248);locate('Aim',842,248)
    group()

def rifle():
    front()
    receiver()
    lower()
    back_grip()
    stock()
    optic()

def draw():
    if key=='lmg':
        scope=globals().copy()
        exec(compile((SRC/'kosar.py').read_text(),'kosar.py','exec'),scope)
        scope['model']()
        return
    globals()[key]()
    # Reuse the game's muzzle location. Parts receiving absolute transforms use root coordinates.
    shift=Vector((0,0,dict(rifle=.0756,shotgun=.0531,sniper=.0405,launcher=.0819)[key]))
    if key=='rifle':
        # The profile in the provided frame is mildly foreshortened.
        cross=Matrix.Diagonal((1,.985,.97,1))
        for name,val in marks.items():marks[name]=cross@val
        for name,val in origin.items():origin[name]=cross@val
        for objlist in groups.values():
            for ob,mat in objlist:ob.data.transform(cross)
    for k,objlist in groups.items():
        for ob,mat in objlist:
            ob.data.transform(Matrix.Translation(shift))
        if k not in ['Magazine','Body','Bolt']:
            origin[k]+=shift
    for name in marks: marks[name]+=shift

def shotgun():
    receiver()
    back_grip()
    # Transition between the forward polymer and the receiver.
    plate([(-255,21),(-248,41),(-233,54),(-213,62),(-177,60),(-175,28),(-215,14)],37,T,2,r=4)
    rect(-235,50,-189,61,28,G,1.3,r=3.1)
    for i in (-1,1):
        pin(-224,42,18.55*i,4.2,F)
        bar(-211,38,-190,38,2.65,5,G,18.4*i,.8)
    tube(-264,-230,14.4,34,G)
    # A shorter, broader fore-end over the round shadow of the barrel jacket.
    lathe([(-637,13.4),(-589,13.4),(-588,14.2),(-492,15.2),(-322,16.3),(-222,17.1)],0,G,n=40)
    ring(-643,10,15.9,12.5,0,B,b=.63,n=40)
    tube(-635,-617,13,0,K)
    lathe([(-634,15.5),(-629,16.3),(-603,16.3),(-601,15.4),(-599,13.2)],0,G,n=36)
    for x1 in [-631,-627,-622,-617,-612,-606]:tube(x1,x1+1.85,16.75,0,B,b=.35,n=32)
    tube(-528,-503,15.7,0,F)
    tube(-506,-484,19,0,G,b=.63)
    tube(-493,-478,20,0,B,b=.72)
    # A petite front blade behind protective ears. No accessories on the bottom.
    plate([(-506,7),(-493,13),(-475,29),(-450,32),(-449,46),(-477,47),(-481,62),(-492,61),(-492,38),(-507,25)],21,G,1.36,r=2)
    tube(-494,-461,11.9,34,G)
    tube(-462,-253,11.45,34,G)
    tube(-474,-465,12.9,34,B)
    tube(-491,-482,14.2,34,G,b=.8,n=18)
    tube(-496,-490,10.4,34,F)
    rect(-496,56,-475,68,25,G,1.44,r=3.7)
    for s in (-1,1):
        plate([(-494,64),(-493,82),(-487,87),(-481,86),(-476,64)],4.8,G,.9,11.2*s,2.4)
        pin(-485,61,12.5*s,4.1,H)
    rect(-488,65,-483,80,3.8,B,.49,r=1)
    rect(-488,78.4,-483,81,4,O,.41)
    # Twin rows of actual openings cut into the side panels of the handguard.
    fore=[(-458,22),(-440,28),(-238,27),(-211,20),(-209,-25),(-233,-37),(-451,-37),(-462,-29)]
    plate([(-459,12),(-447,18),(-229,18),(-209,10),(-217,-29),(-447,-30),(-459,-23)],47,B,3.6,r=6)
    crest([(-29,-25),(-24,-34),(-18,-39),(18,-39),(24,-34),(29,-25)],-449,-224,S,'Rounded handguard',2)
    for s in (-1,1):
        slots=[]
        for i in range(7):
            a=-432+29.7*i
            slots.append(rounded([(a,13),(a+7,23),(a+24,23),(a+18,13)],3.7,3))
        for i in range(5):slots.append(roundloop(-415+i*40,-4,30,9,4.4))
        plate(fore,6.8,S,1.85,27.8*s,6,slots,'Vent panel')
        ridge([(-451,-12),(-436,-13),(-244,-13),(-224,-9)],s*31.1,.94,T)
        for i in range(11):
            a=-437+i*17.6
            bar(a,-33,a+8.8,-18,2.64,6.48,T,31.41*s,.99)
        for xx,zz in [(-450,3),(-224,-13)]:pin(xx,zz,31.5*s,4.15,G)
    for i in range(13):
        xx=-439+i*16.8
        rect(xx,-40,xx+7,-37,37,L,.97,r=1.6)
    # The upper is visibly lower and wider than the rifle's tubular handguard.
    crest([(-22,27),(-20,41),(-14,50),(14,50),(20,41),(22,27)],-440,-244,G,'Heatshield',2)
    for s in [-1,1]:
        for i in range(6):
            a=-423+28.54*i
            bar(a,34,a+19,34,2,6,B,21.04*s,.88)
        bar(-429,41,-256,41,1.96,2,S,20.33*s,.45)
    rect(-462,-26,-448,26,60,T,2,r=4)
    rect(-240,-30,-215,28,58,T,2.67,r=4)
    # Low rear notch. Irons keep the close-range silhouette uncluttered.
    rect(24,64,69,72,29,B,1.2,r=3.4)
    rect(32,69,54,76,23,G,1.23,r=2.2)
    for s in (-1,1):
        plate([(37,71),(46,84),(55,84),(59,72)],8.2,G,.82,s*9,2)
        pin(34,68,15*s,3.3,F)
    # Wide straight-sided box, soft moulded ribs and a thick protective floor.
    plate([(-181,-23),(-84,-29),(-79,-51),(-178,-45)],48,T,2,r=3.4)
    bar(-179,-44,-80,-50,52,6,G,b=1.14)
    group('Magazine')
    plate([(-171,-36),(-88,-43),(-92,-105),(-105,-208),(-111,-239),(-200,-225),(-185,-143)],39,D,4.0,r=4.5,name='Box')
    plate([(-198,-215),(-109,-228),(-105,-233),(-106,-245),(-207,-231),(-207,-222)],43,R,1.7,r=2.2)
    bar(-205,-225,-107,-239,43.6,3,G,b=.72)
    for s in (-1,1):
        plate([(-166,-63),(-97,-68),(-100,-100),(-116,-216),(-193,-206),(-184,-152)],2,Q,.84,s*19.68,6)
        for j in range(5):
            xx=-167+15.4*j
            plate([(xx,-68),(xx+9,-69),(xx-9,-204-j*1.94),(xx-19,-203-j*1.94)],2.3,B,.77,s*20.8,4)
            bar(xx+1,-72,xx-16.5,-198-j*1.94,1.9,2.7,D,s*21.84,.68)
        for j in range(4):bar(-180+j,-182+j*2,-169+j,-183+j*2,.74,.72,G,s*21.9,.2)
        bar(-173,-55,-90,-62,3.2,5.6,G,s*19.9,.73)
        bar(-195,-211,-112,-222,3.2,4.5,G,s*19.7,.78)
        rect(-156,-120,-130,-96,4.7,D,.9,s*21.08,3.4)
        stamp('12',-143,-108,s*23.6,15,H)
    group()
    # Thin, open folding stock with a smooth high polymer comb.
    rect(93,-47,120,21,49,G,2.36,r=2.4)
    rect(101,-43,126,17,51,T,2.02,r=3.2)
    both(112,-25,25.89,6,F)
    plate([(118,12),(401,14),(388,-139),(363,-139),(318,-106),(138,-48),(117,-43)],35,T,2.55,0,6,
        [rounded([(161,-23),(356,-23),(346,-98),(176,-46)],8)],'Open stock')
    plate([(120,13),(143,24),(342,24),(362,18),(353,-15),(138,-17),(119,-8)],44,L,4.44,r=7,name='Cheek')
    for s in [-1,1]:
        rect(147,-7,332,5,1.4,T,.62,s*22.2,5)
        rect(154,-5,329,1,1.5,L,.4,s*22.75,2)
        bar(152,-44,345,-109,2,5,S,s*17.45,1.0)
        pin(371,-18,s*18,8,F)
        pin(364,-107,s*18,5.4,G)
        frame(315,-107,30,11,5,2.7,B,4,d=12*s)
        bar(297,-94,330,-105,4,7,G,s*12,.79)
    plate([(389,16),(402,17),(390,-140),(375,-142)],41,G,1.92,r=4)
    plate([(399,19),(421,19),(418,-48),(405,-142),(385,-142)],44,R,2.73,r=5)
    for i in range(16):
        yy=10-i*9.3
        xx=421-.035*(10-yy)-max(0,-yy-35)*.1
        bar(xx-10,yy-3,xx+1,yy,43.5,3.93,B,b=.9)
    marker('Muzzle',-643,0);marker('Butt',403,-61);marker('Grip_L',-327,-23)
    marker('Aim',64,81);marker('MagSeat',-131,-42)

def sniper():
    # Deep, low, continuous sporting stock and rounded, open thumb grip.
    shell=[(-566,-6),(-301,-6),(-284,-3),(-256,-3),(-245,7),(-53,7),(-27,-3),(9,-11),(53,-6),(106,-6),
           (121,-12),(242,-12),(256,7),(279,7),(284,-148),(241,-148),(226,-125),(161,-119),(107,-120),(73,-128),
           (55,-147),(10,-149),(-8,-145),(-3,-135),(-4,-123),(-13,-90),(-34,-87),(-40,-94),(-86,-94),
           (-101,-81),(-198,-80),(-225,-74),(-270,-68),(-309,-61),(-322,-53),(-355,-53),(-375,-57),
           (-556,-52),(-577,-46)]
    thumb=rounded([(18,-30),(58,-23),(83,-27),(91,-42),(89,-68),(81,-91),(69,-101),(51,-100),(33,-77),(18,-57)],16,7)
    guard=rounded([(-96,-55),(-32,-55),(-33,-85),(-91,-85)],13,5)
    plate(shell,51,L,5.22,0,9.2,[thumb,guard],'Chassis')
    plate([(-61,-51),(-51,-51),(-52,-68),(-56,-76),(-67,-81),(-61,-73),(-57,-64)],9.2,G,.85,r=2)
    # Sculpted grip and broad fore-stock groove. Hardware is kept close to the skin.
    for s in (-1,1):
        for xx,zz,r in [(-550,-28,4.8),(-244,-40,4.9),(-60,-32,4),(-16,-42,5.2),(113,-33,4.9),(263,-31,5),(265,-120,5)]:
            pin(xx,zz,25.9*s,r,F)
        rect(-526,-38,-292,-16,1.22,E,.48,25.63*s,11)
        rect(-520,-35.7,-295,-22,1.61,S,.59,26.26*s,6.7)
        bar(-507,-22,-307,-22,1.73,2.1,D,s*26.24,.49)
        plate([(1,-134),(-9,-87),(-3,-58),(12,-59),(34,-88),(41,-104),(38,-126),(27,-135)],2.3,Q,1.01,25.4*s,11)
        for i in range(10):
            yy=-71-5.62*i
            bar(1.38*i-2,yy-5,min(32,12+i*4),yy+2,1.24,2.26,R,26.6*s,.52)
        ridge([(42,-109),(55,-114),(81,-113),(95,-102),(110,-75),(122,-64)],s*25.55,1.56,L)
        plate([(125,-103),(134,-92),(149,-83),(224,-83),(235,-90),(239,-107),(168,-105)],2.83,D,1.15,25.7*s,7.3)
        plate([(129,-102),(149,-86),(219,-86),(233,-91),(235,-104)],1.74,G,.55,27.23*s,5.2)
        for j in range(9):bar(153+8*j,-100,155+8*j,-90,1.93,3.8,B,27.94*s,.77)
        bar(-214,-23,-83,-23,1.55,3.8,T,25.6*s,.64)
        bar(-212,-60,-111,-60,1.85,2.7,T,25.8*s,.6)
        for j in range(5):bar(-284+j*9,-45,-281+j*9,-57,1.4,2.43,S,25.4*s,.53)
        plate([(-233,0),(-219,6),(-205,6),(-199,1),(-203,-15),(-224,-15)],2.3,T,.86,25.65*s,2)
        pin(-217,-7,26.9*s,3.4,H,False)
        # Recessed lock wheel for the comb.
        line((190,-41,24.3*s),(190,-41,29.3*s),13.1,B,n=28,b=.75)
        line((190,-41,28.5*s),(190,-41,31.7*s),9.2,F,n=24,b=.6)
        bar(184,-46,196,-36,1.9,2.7,K,31.9*s,.38)
    stamp('СВ-12',-156,-37,25.75,12.9,W)
    stamp('6В7.12',-156,-47,25.75,6.68,H)
    marker('Mark',-156,-37,25.75)
    # Separate spacers, pad and riser give the tall back end the SV silhouette.
    for xx,ww,h,m in [(279,7,151,G),(285,5,148,F),(290,11,151,D),(301,4,150,F),(305,8,157,B)]:
        rect(xx,-69-h/2,xx+ww,-69+h/2,48,m,1.45,r=3.1)
    plate([(311,13),(328,11),(332,-8),(328,-49),(328,-115),(332,-145),(325,-151),(312,-149)],51,R,2.96,r=5.1)
    for i in range(20):
        zz=1-i*7.35
        rect(324,zz-3.1,331.5,zz+.31,46,B,.56,r=1.6)
    for xx in (141,222):
        line((xx,-15,0),(xx,24,0),7.4,F)
        line((xx,-10,0),(xx,1,0),12.3,G,n=26,b=.8)
        line((xx,-6,0),(xx,-3,0),12.7,H)
        line((xx,10,0),(xx,14,0),10.42,D)
    plate([(89,24),(101,41),(118,49),(246,49),(259,43),(258,20),(108,20)],54,L,4.1,0,11,name='Cheek riser')
    rect(109,14,246,23,46,B,1.81,r=4)
    for s in [-1,1]:
        bar(108,28,246,28,1.55,2.88,D,27*s,.72)
        bar(117,43,243,43,1.27,1.25,S,26.92*s,.52)
        for xx in [141,222]:pin(xx,23,s*26.6,2.7,G)
    rect(224,-135,246,-114,21,T,2,r=3)
    frame(226,-132,28,14,7,3,G,5,d=0)
    # Long dark barrel, turned end with unobtrusive satin bands.
    lathe([(-888,12.7),(-729,13.2),(-606,13.9),(-574,14.4),(-331,16.9),(-251,18.3)],0,G,n=40)
    lathe([(-930,12),(-930,15.2),(-927,17.4),(-898,17.4),(-893,16.7),(-879,16.7),(-876,14),(-859,14),(-857,12),(-857,8),(-930,8)],0,B,n=44,be=.58,name='End ring',close=True)
    tube(-920,-899,8.35,0,K)
    for xx,r,mat in [(-927,17.68,G),(-897,17.51,G),(-890,17.1,F),(-880,17.05,G),(-872,14.4,G),(-862,14.81,F)]:
        tube(xx,xx+2.25,r,0,mat,b=.33)
    for j in range(18):
        t=tau*j/18
        line((-923,17.08*sin(t),17.08*cos(t)),(-901,17.08*sin(t),17.08*cos(t)),1.02,G,n=7,b=.25)
    for q,r in [(-600,15),(-594,15.4),(-304,17.76),(-276,19.5)]:tube(q,q+6,r,0,B)
    rect(-263,3,-47,24,34,B,2.1,r=3)
    tube(-252,-38,18.5,8,G)
    plate([(-247,0),(-238,24),(-196,26),(-195,-5),(-220,-10)],44,T,1.76,r=3)
    tube(-191,-72,17.24,9,F)
    for s in [-1,1]:
        rect(-192,9,-87,23,2.85,D,1.3,s*16.27,3)
        bar(-188,12,-95,12,1.48,1.44,H,s*18.16,.54)
        bar(-162,4,-78,4,2.03,2,F,s*18,.52)
    rect(-237,23,-54,29,23,G,.75)
    for j in range(17):rect(-235+j*10.77,27,-228+j*10.77,31,26,B,.55)
    group('Magazine')
    rect(-191,-112,-107,-73,36,G,2.38,r=3.4)
    rect(-194,-114,-104,-107,39,B,1.42,r=2.8)
    for s in [-1,1]:
        rect(-181,-104,-117,-81,1.6,T,.36,18.15*s,4.2)
        rect(-177,-102,-119,-83,1.4,D,.46,19.06*s,3.1)
        for xx in [-169,-159,-149,-139,-129]:
            bar(xx,-99,xx,-86,1.4,3.4,G,s*19.7,.64)
    group('Bolt')
    rect(-189,8,-95,20,5,H,1.7,-18,4)
    tube(-68,-25,16.5,9,G)
    tube(-58,-45,17.8,9,B)
    line((-52,13,-13),(-24,-21,-60),5.4,H,4.7,b=.6)
    line((-52,13,-13),(-48,9,-23),8.4,G)
    line((-30,-14,-52),(-23,-21,-61),8,T,11,b=.64)
    ball((-20,-24,-64),14,D)
    group()
    marker('BoltGrip',-20,-24,-64)
    marker('MagSeat',-148,-75)
    # Housed telescopic sight. The whole visual path stays open for the game shader.
    group('Scope',(-120,28,0))
    zz=68
    def shell(points,material,n=48,b=.46,inner=13):
        lathe(points+[(points[-1][0],inner),(points[0][0],inner)],zz,material,0,n,b,'Optical shell',True)
    shell([(-399,34.4),(-346,34.4),(-253,16.7),(-238,16.25),(-53,16.25),(-32,22.4),(36,22.4)],B)
    shell([(-441,36.75),(-437,37.4),(-410,36.7),(-406,36.0),(-391,35.9)],G,56,.61,30)
    for xx,hh,rr,inner,mm in [(-442,5.7,37.5,31,B),(-436,2.8,36.86,31,F),(-426,7,31.3,28.2,B),(-422,6,29.72,24.1,I),(-417,4.4,25.5,16.9,I),(-414,5,17.3,12.2,B),(-409,13.4,31,12,G),(-405,3.4,36.9,31,F)]:
        ring(xx,hh,rr,inner,zz,mm,b=.43,n=44)
    shell([(29,22.65),(33,23.35),(46,23.24),(51,25.7),(61,25.7)],R,48,.65,18.1)
    ring(43,10,19,14.1,zz,I,b=.6,n=44);ring(40,5,18.1,11.31,zz,B,b=.33)
    for xx,r,ln,mat in [(-390,35.3,3,G),(-383,35.1,1.7,F),(-254,17.98,5,G),(-248,17.6,2.3,F),(-39,22.8,6,G),(-28,23.65,14,G),(-9,23.6,10.5,D),(21,23.52,5,F),(29,23.6,2,T),(59,26.,3.2,B)]:
        ring(xx,ln,r,13.3,zz,mat,b=.45,n=40)
    for j in range(27):
        t=tau*j/27
        line((-28,zz+23.45*sin(t),23.45*cos(t)),(-14,zz+23.45*sin(t),23.45*cos(t)),1.28,B,n=8,b=.15)
        line((-402,zz+35.5*sin(t),35.5*cos(t)),(-393,zz+35.5*sin(t),35.5*cos(t)),.98,B,n=7,b=.15)
    for xx in (-211,-88):
        ring(xx-12,24,22.72,15.6,zz,F,b=.79)
        rect(xx-11,27,xx+11,54,32,B,1.5,r=2)
        rect(xx-12,27,xx+12,39,39,G,1,r=2)
        both(xx,33,19.5,4.5,H)
        for d in (-21,21):
            rect(xx-11,65,xx+11,70,10.1,F,.68,d,1.4)
            for x1 in (xx-5.5,xx+5.5):line((x1,69,d),(x1,72,d),2.71,B,n=12)
    ring(-171,47,23.7,13.22,zz,B,b=.82,n=40)
    line((-148,87,0),(-148,98,0),17.3,G,n=34,b=1)
    line((-148,96,0),(-148,113,0),20,B,n=36,b=1.2)
    line((-148,98,0),(-148,101,0),20.55,F,n=32,b=.56)
    line((-148,112,0),(-148,114,0),16.6,F,n=32,b=.64)
    for j in range(28):
        t=tau*j/28;xx=-148+19.7*cos(t);d=19.7*sin(t)
        line((xx,103,d),(xx,111,d),1.04,G,n=8,b=.15)
        if j%2==0:line((xx,96,d),(xx,100,d),.56,H,n=5,b=0)
    for s in [-1,1]:
        line((-148,zz,16*s),(-148,zz,29*s),19.7,G,n=32,b=.65)
        line((-148,zz,24*s),(-148,zz,34*s),17,B,n=30,b=.82)
        line((-148,zz,33*s),(-148,zz,35*s),13.1,F,n=28,b=.44)
        line((-148,zz,34*s),(-148,zz,36*s),11,G,n=28,b=.44)
        bar(-154,66,-142,70,1.27,2.25,B,s*36,.33)
    stamp('АСТЕР',-367,69,34.6,9.45,W)
    stamp('ОП    12',-367,61.7,34.12,6,H)
    group()
    # Slim folded legs and the separate hinge block.
    rect(-438,-61,-337,-49,36,B,1.36,r=2.2)
    rect(-428,-65,-397,-54,42,G,1.65,r=3)
    rect(-414,-71,-391,-55,39,T,1.6,r=3)
    feet(-405,-69,-224,22)
    for s in [-1,1]:
        pin(-405,-69,26.4*s,5.46,F)
        for u in (-371,-350):pin(u,-55,18*s,2.43,G)
    marker('Grip_R',11,-96);marker('Grip_L',-314,-46);marker('Aim',65,zz)
    marker('Glass',-151,zz);marker('Muzzle',-930,0);marker('Butt',325,-70);marker('Eject',-124,16,-25)

def launcher():
    # A single closed prop tube, weather rings, cover, molded pads, open sights.
    lathe([(-465,44),(-458,46),(405,46),(411,44)],0,S,0,64,.55,'Outer sleeve')
    for a,h,rad,mat in [(-473,22,50,B),(-459,18,51,T),(-442,4,50,F),(-421,6,46.6,T),
            (-387,14,47.9,B),(-369,3.8,46.85,G),(-352,6,46.65,T),(-128,13,49,T),
            (-114,4,49,F),(57,14,49,T),(73,4,48.3,G),(184,5,46.6,E),(191,11.4,47.6,T),
            (331,14,47.5,B),(351,4,47.2,T),(370,19,49.5,T),(385,15,51,B)]:
        tube(a,a+h,rad,0,mat,n=52)
    # Recessed rear cap, with a circular rubber foot.
    lathe([(392,44),(392,52),(399,55),(419,55),(424,50),(424,44),(409,44)],0,R,0,56,.82,'Rear pad',True)
    tube(399,414,45,0,G,n=56)
    tube(413,415,36,0,R)
    ring(413,3,40,37,0,F)
    for t in (0,pi/2,pi,pi*1.5):
        line((414,31*sin(t),31*cos(t)),(417,31*sin(t),31*cos(t)),2.9,H,n=14)
    # Short moulded ribs give each rubber cap a distinct, soft perimeter.
    for j in range(24):
        t=tau*j/24
        for a,b,rr in [(-480,-455,54.44),(399,418,54.56)]:
            line((a,rr*sin(t),rr*cos(t)),(b,rr*sin(t),rr*cos(t)),2.41,R,n=8,b=.51)
    for a,h,rr,m in [(-480,3.4,55.23,D),(-461,3.5,55.46,B),(-452,6.6,51.61,G),(-444,2.4,51.25,F),(390,4.6,51.3,G),(396,3.7,54.65,G),(417,3.2,54.7,B)]:
        ring(a,h,rr,48.5,0,m,b=.63,n=48)
    # Front lip and independent closed dust cap.
    ring(-482,28,55,43,0,R,b=1.5,n=56)
    ring(-476,6,55.8,53,0,G,b=.62)
    group('Cover',(-478,-48,0))
    tube(-483,-476,44,0,G,n=56)
    tube(-484,-482,39,0,R,n=56)
    ring(-485,2.4,31,29,0,F)
    ring(-484.6,2.1,43,41,0,B)
    for t in (0,pi/2,pi,pi*1.5):
        line((-484.5,34*sin(t),34*cos(t)),(-482,34*sin(t),34*cos(t)),2.9,G,n=14)
    rect(-484,-53,-464,-42,19,B,1.4,r=4)
    group()
    # Inset rear wrap and finger panels. Only a narrow rib above the shoulder.
    lathe([(90,45.6),(93,47.5),(99,48),(308,48),(315,47),(317,45.4)],0,L,n=64,be=.71)
    for xx in (100,105,109,292,297,303):
        tube(xx,xx+2.6,48.5,0,R,n=48)
    for side in (-1,1):
        for j in range(6):
            a=.68+j*.095
            line((111,-48*sin(a),48*side*cos(a)),(291,-48*sin(a),48*side*cos(a)),.86,D,n=8,b=.28)
        rect(128,-15,277,15,4.74,D,1.12,45.69*side,5)
        rect(134,-10,269,10,2.86,E,.73,47.44*side,3.6)
        for j in range(16):
            p=143+j*7.42
            bar(p,-6,p+4,6,1.75,2.96,Q,48.98*side,.5)
    plate([(-87,-36),(130,-34),(134,-52),(93,-56),(-23,-57),(-58,-65),(-87,-62)],64,E,4.0,0,7,name='Shoulder shoe')
    plate([(-84,-52),(127,-48),(128,-58),(43,-63),(-33,-62),(-55,-71),(-86,-70)],65,R,3.8,0,5,name='Rubber pad')
    for i in range(13):
        a=-37+12*i
        rect(a,-64,a+5,-58,54,B,.9,r=1.3)
    rect(-308,-49,-152,-34,51,T,3,r=8)
    # Slim raised spine beneath the sights, with covered sides.
    rect(-112,40,68,49,44,B,1.84,r=3.63)
    for s in (-1,1):
        rect(-97,46,57,51,3.25,G,.67,s*20.8,2.4)
        pin(-102,45.8,s*21.81,3.06,F)
        pin(59,45.8,s*21.81,3.06,F)
        for j in range(7):
            xx=-10+j*5.98
            bar(xx,53,xx+4,59,2.1,2.95,G,17.21*s,.6)
    for j in range(11):
        x=-297+j*13
        rect(x,-50,x+7,-45,49,E,1.25,r=2)
    plate([(-123,37),(-111,56),(-71,60),(-54,69),(5,69),(29,58),(72,55),(76,37)],35,T,2.5,0,4,name='Sight plinth')
    rect(-78,59,-14,71,26,G,1.6,r=4)
    rect(-64,67,-25,73,18,B,1.4,r=2)
    for j in range(5):rect(-59+j*6,71,-56+j*6,74,16,F,.38)
    for s in [-1,1]:
        pin(-81,53,17.4*s,3.3,G)
        pin(14,53,17.4*s,3.4,G)
        # Compact printed identity panel. No real manufacturer or service instructions.
        rect(-332,-17,-161,17,5.6,S,.9,43.82*s,3.8)
        stamp('РГ-4',-286,1,46.75*s,28.8,W)
        bar(-245,-10,-245,10,.4,1.45,F,46.8*s,.16)
        stamp('АСТЕР',-209,5,46.82*s,12.4,W)
        stamp('6Г30.04',-209,-5,46.82*s,9.7,H)
        # Fine white index on the front and an unnumbered panel opposite.
        for xx in [-324,-167]:
            for yy in (-11,11):
                pin(xx,yy,s*46.54,1.86,F,False)
        rect(-96,-12,29,12,3.44,B,.88,44.98*s,2.45)
        for j in range(19):
            a=-86+j*4.34
            bar(a,-5.56,a,5.56,1.04,1.6 if j%3 else 2.45,G,46.86*s,.26)
        bar(2,-5.5,12,5.5,1.31,2.58,H,46.8*s,.41)
        bar(10,-5.5,20,5.5,1.31,2.58,H,46.8*s,.41)
    for x in (-380,338):
        rect(x-12,-48,x+12,-36,25,G,1.67,r=4.2)
        frame(x,-52.5,26,15,8.8,3.11,F,4)
        rect(x-5,-61,x+5,-53,18,D,.84,r=2)
    # A stowed fabric strap with a shallow natural sag and a single keeper.
    group('Sling')
    contour=[(-380,-55),(-369,-59),(-328,-64),(-195,-76),(-98,-83),(35,-86),(153,-82),(248,-73),(324,-61),(338,-56)]
    for j,((a,h),(c,g)) in enumerate(zip(contour,contour[1:])):
        bar(a-.82,h,c+.82,g,25,3.76,E,b=.65)
        for d in (-12.15,12.15):
            line((a,h+.38,d),(c,g+.38,d),1.19,Q,n=8,b=.15)
        if j==2 or j==7:
            bar(a,h-2.7,c,g-2.7,24,2.9,D,b=.67)
    plate([(-274,-66),(-236,-70),(-239,-86),(-276,-82)],30,G,1.86,r=2.9)
    for s in (-1,1):
        bar(-269,-74,-243,-77,2.01,5.24,B,15.2*s,.92)
        pin(-247,-78,15.65*s,2.2,H,False)
    group()
    rect(-401,40,-345,53,26,B,1.1,r=3)
    rect(-391,48,-365,58,27,G,1.41,r=3.3)
    both(-379,52,15,4,H)
    # Individual scene pivots permit cosmetic sight animation.
    group('FrontSight',(-379,51,0))
    for i in [-1,1]:
        plate([(-389,49),(-375,49),(-379,96),(-383,100),(-388,96)],3.8,G,.83,9*i,2)
    rect(-388,48,-376,65,24,F,.65)
    rect(-390,61,-374,67,26,G,.66,r=2)
    rect(-388,64,-382,90,3.2,B,.38)
    rect(-388,88,-382,90,3.5,L,.3)
    group('RearSight',(45,56,0))
    plate([(32,53),(54,53),(60,79),(52,81),(44,79)],9.4,G,1.35,r=3)
    ring(41,17,14.4,9.3,90,B,b=.61)
    ring(52,10,15,10.4,90,F,b=.53)
    rect(31,52,59,61,26,G,1.2,r=3)
    both(46,57,14,3.5,H)
    group()
    marker('Muzzle',-485,0);marker('Butt',423,0);marker('Shoulder',36,-61)
    marker('Grip_L',-228,-44);marker('Grip_R',-59,51,-19);marker('Aim',71,90)

    marker('Mark',-286,1,46.75)
    marker('Tube',0,0)
