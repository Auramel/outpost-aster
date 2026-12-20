import os, sys, math, mathutils, bpy, bmesh, time, collections, random
import numpy as np
from math import *
from mathutils import Vector, Matrix, Euler, Quaternion
P=os.path.abspath(os.path.dirname(__file__))
os.chdir(P)
bpy.ops.wm.read_factory_settings(use_empty=True)
sc=bpy.context.scene
C=sc.collection
pal={
'sand':('bc976a',.26,.5),
'sand_light':('d9b786',.22,.46),
'sand_dark':('937554',.3,.52),
'edge':('79644d',.5,.4),
'dark':('393839',.52,.47),
'metal':('514e4a',.68,.37),
'steel':('9f9e97',.78,.31),
'cloth':('322f2d',.0,.86),
'clothlight':('4b4540',.0,.80),
'strap':('46403a',.02,.78),
'leather':('3d3630',.1,.61),
'rubber':('242221',.02,.69),
'black':('1a1918',.22,.48),
'visor':('88532c',.85,.19),
'ivory':('fff9ec',.16,.27),
'bronze':('9c6e43',.64,.42),
'glass':('164662',.68,.145),
'cyan':('6cd6ff',.1,.19),
'amber':('ff9d35',.1,.22)
}
def lin(col):
    return tuple(((v/255+.055)/1.055)**2.4 if v>10 else v/3294.6 for v in bytes.fromhex(col))+(1.0,)
mats={}
for k,(col,met,rgh) in pal.items():
    ma=bpy.data.materials.new(k);ma.use_nodes=True
    ma.diffuse_color=lin(col);ma.metallic=met;ma.roughness=rgh
    bs=ma.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value=lin(col);bs.inputs['Metallic'].default_value=met;bs.inputs['Roughness'].default_value=rgh
    if k=='ivory':
        bs.inputs['Emission Color'].default_value=lin('fff6e2');bs.inputs['Emission Strength'].default_value=.36
    if k in ['cyan','amber']:
        bs.inputs['Emission Color'].default_value=lin(col);bs.inputs['Emission Strength'].default_value=2.4
    mats[k]=ma
def mesh(name,verts,faces,mat,bevel=0,smooth=False,segments=2):
    me=bpy.data.meshes.new(name)
    me.from_pydata(list(verts),[],list(faces));me.update()
    bm=bmesh.new();bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    bm.to_mesh(me);bm.free()
    me.materials.append(mats[mat] if isinstance(mat,str) else mat)
    ob=bpy.data.objects.new(name,me);C.objects.link(ob)
    if smooth:me.polygons.foreach_set('use_smooth',np.ones(len(me.polygons),dtype=bool))
    if bevel>0:
        be=ob.modifiers.new('Finish','BEVEL');be.width=bevel;be.segments=segments;be.limit_method='ANGLE';be.angle_limit=.49;be.harden_normals=True
        if not smooth:
            w=ob.modifiers.new('Plane normals','WEIGHTED_NORMAL');w.keep_sharp=True
    return ob
def box(name,loc,size,mat,bevel=0,rot=(0,0,0),segments=2):
    v=[(a*size[0]/2,b*size[1]/2,c*size[2]/2) for c in (-1,1) for a,b in [(-1,-1),(1,-1),(1,1),(-1,1)]]
    f=[[3,2,1,0],[4,5,6,7]]+[[i,(i+1)%4,(i+1)%4+4,i+4] for i in range(4)]
    o=mesh(name,v,f,mat,bevel,False,segments)
    o.location=loc;o.rotation_euler=rot;return o
def rod(name,a,b,r,mat,n=12,bevel=0):
    a=Vector(a);b=Vector(b);d=b-a
    v=[(cos(i*tau/n)*r,sin(i*tau/n)*r,z) for z in (-d.length*.5,d.length*.5) for i in range(n)]
    f=[list(range(n-1,-1,-1)),list(range(n,n*2))]+[[i,(i+1)%n,(i+1)%n+n,i+n] for i in range(n)]
    ob=mesh(name,v,f,mat,bevel)
    ob.rotation_euler=d.to_track_quat('Z','Y').to_euler();ob.location=(a+b)*.5
    return ob
def ball(name,loc,scale,mat,n=24,rings=16):
    x,y,z=scale
    v=[(cos(i*tau/n)*x*sin(j*pi/rings),sin(i*tau/n)*y*sin(j*pi/rings),z*cos(j*pi/rings)) for j in range(1,rings) for i in range(n)]
    m=len(v);v.extend([(0,0,z),(0,0,-z)])
    f=[[j*n+i,j*n+(i+1)%n,(j+1)*n+(i+1)%n,(j+1)*n+i] for j in range(rings-2) for i in range(n)]
    f+=[[m,i,(i+1)%n] for i in range(n)]+[[m+1,m-n+i,m-n+(i+1)%n] for i in range(n)]
    ob=mesh(name,v,f,mat,smooth=True);ob.location=loc;return ob
def line(name,points,r,mat,n=8,closed=False):
    ps=[Vector(p) for p in points]
    if closed and (ps[0]-ps[-1]).length<1e-6:ps.pop()
    m=len(ps);v=[];f=[];axis=None
    for j,p in enumerate(ps):
        t=((ps[(j+1)%m] if j<m-1 or closed else p)-(ps[j-1] if j>0 or closed else p)).normalized()
        if axis is None:axis=t.orthogonal().normalized()
        side=t.cross(axis).normalized();axis=side.cross(t).normalized()
        for i in range(n):
            v.append(p+r*(axis*cos(tau*i/n)+side*sin(tau*i/n)))
            if closed or j<m-1:f.append([j*n+i,j*n+(i+1)%n,((j+1)%m)*n+(i+1)%n,((j+1)%m)*n+i])
    if not closed:f+=[list(range(n-1,-1,-1)),list(range(n*(m-1),n*m))]
    return mesh(name,v,f,mat,smooth=True)
def studio(path,aim=(0,0,.94),diam=2.06,turn=.37,slope=.03,w=760,h=1140,samples=6,ground=False):
    aim=Vector(aim)
    def place(ob,loc,target):
        sc.collection.objects.link(ob);ob.location=loc;ob.rotation_euler=(Vector(target)-Vector(loc)).to_track_quat('-Z','Y').to_euler()
    ca=bpy.data.cameras.new('Studio');ca.type='ORTHO';ca.ortho_scale=diam
    camera=bpy.data.objects.new('Studio',ca);place(camera,aim+Vector((sin(turn)*5,-cos(turn)*5,5*slope)),aim);sc.camera=camera
    for pos,pwr,size,clr in [((-2.5,-3.2,3.8),460,3,(1.,.945,.84)),((3.1,-1.7,1.1),205,2.4,(.85,.9,1.)),((-.5,2.3,2.3),540,2.,(1.,.9,.76))]:
        l=bpy.data.lights.new('Softbox','AREA');l.energy=pwr;l.size=size;l.color=clr
        place(bpy.data.objects.new(l.name,l),aim+Vector(pos),aim)
    world=bpy.data.worlds.new('Studio');world.use_nodes=True;sc.world=world
    world.node_tree.nodes.get('Background').inputs[0].default_value=(.24,.23,.22,1.)
    if ground:box('Floor',(0,0,-.013),(50,50,.022),'edge')
    sc.render.engine='CYCLES';sc.cycles.samples=samples;sc.cycles.max_bounces=3;sc.cycles.use_denoising=False
    sc.render.resolution_x=w;sc.render.resolution_y=h;sc.render.resolution_percentage=100
    sc.view_settings.view_transform='AgX';sc.view_settings.look='AgX - Medium High Contrast'
    sc.render.filepath=os.path.join(P,path);bpy.ops.render.render(write_still=True)
def run(part):
    global C
    C=bpy.data.collections.new(part);sc.collection.children.link(C)
    path=os.path.join(P,part+'.py')
    exec(compile(open(path).read(),path,'exec'),globals().copy())
    bpy.context.view_layer.update()
    print('COMPONENT',part,len(C.objects),sum(len(o.data.polygons) for o in C.objects if o.type=='MESH'),flush=True)
if __name__=='__main__' and '--' in sys.argv:
    args=sys.argv[sys.argv.index('--')+1:]
    if args[0]=='test':
        part=args[1];run(part)
        turn=float(args[2]);slope=float(args[3]) if len(args)>3 else .25
        vv=np.array([list(o.matrix_world @ Vector(v)) for o in C.objects for v in o.bound_box])
        aim=(vv.max(axis=0)+vv.min(axis=0))/2;ext=vv.ptp(axis=0) if hasattr(vv,'ptp') else np.ptp(vv,axis=0)
        print("BOUNDS",aim,ext,flush=True)
        ds=max(ext)*1.25
        if len(args)>4:ds=float(args[4])
        studio(part+args[2]+'-test.png',aim=aim,diam=ds,turn=turn,slope=slope,w=840,h=840,samples=6)
