"""Render actual GLB imports in Blender. Does not read concept paintings."""
import bpy,sys,math,pathlib,os
from mathutils import Vector,Matrix
from math import pi,radians as rad
args=sys.argv[sys.argv.index('--')+1:];id=args[0];root=pathlib.Path(args[1]).resolve();width=int(args[2]);quality=int(args[3])
mode,_,key=id.partition('_')
fps=mode in ['field','operator']
catalog={'rifle':'А-02    /    КРЕЧЕТ','lmg':'М-75    /    КОСАРЬ','sniper':'СВ-12    /    КОПЬЁ','shotgun':'ДК-12    /    ОТБОЙНИК','launcher':'РГ-4    /    ГРАНАТОМЁТ'}
ratio={'hero':.494,'profile':.48,'operator':.563,'field':.563,'trio':1.005,'line':1.62}[mode]
bpy.ops.wm.read_factory_settings(use_empty=True)
sc=bpy.context.scene
sc.render.engine='CYCLES';sc.cycles.samples=quality;sc.cycles.use_denoising=False
sc.cycles.use_adaptive_sampling=True;sc.cycles.adaptive_threshold=.038;sc.cycles.adaptive_min_samples=min(12,quality)
sc.cycles.max_bounces=4;sc.cycles.diffuse_bounces=1;sc.cycles.glossy_bounces=2
sc.render.resolution_x=width;sc.render.resolution_y=round(width*ratio)
sc.render.resolution_percentage=100
sc.render.image_settings.file_format='PNG';sc.render.image_settings.color_mode='RGB'
sc.view_settings.view_transform='AgX';sc.view_settings.look='AgX - Medium High Contrast'
target_dir=root/'previews' if quality>=8 else root.parent/'tmp'
target_dir.mkdir(exist_ok=True,parents=True)
sc.render.filepath=str(target_dir/(id+'.png'))
w=bpy.data.worlds.new('Studio');w.use_nodes=True;sc.world=w
w.node_tree.nodes.get('Background').inputs[0].default_value=(.21,.21,.23,1)
w.node_tree.nodes.get('Background').inputs[1].default_value=.65
def lamp(name,point,power,size,size_y,aim,color):
    l=bpy.data.lights.new(name,'AREA');l.energy=power;l.shape='RECTANGLE';l.size=size;l.size_y=size_y;l.color=color
    obj=bpy.data.objects.new(name,l);sc.collection.objects.link(obj)
    obj.location=point;obj.rotation_euler=(Vector(aim)-Vector(point)).to_track_quat('-Z','Y').to_euler()
def label(s,x,z,h,color='cream',align='LEFT',mono=False,track=1.02):
    f=bpy.data.curves.new('Ink','FONT');f.size=h;f.body=s;f.align_x=align;f.align_y='CENTER';f.space_character=track
    ffile=os.getenv("OA_MONO" if mono else "OA_FONT","/usr/share/fonts/truetype/dejavu/"+('DejaVuSansMono.ttf' if mono else 'DejaVuSans-Bold.ttf'))
    if os.path.isfile(ffile):f.font=bpy.data.fonts.load(ffile,check_existing=True)
    obj=bpy.data.objects.new('Label',f);sc.collection.objects.link(obj)
    obj.location=(x,-1.7,z);obj.rotation_euler.x=pi*.5
    m=bpy.data.materials.new('Letter');m.use_nodes=True
    nd=m.node_tree.nodes;nd.clear();emit=nd.new('ShaderNodeEmission')
    emit.inputs[0].default_value={'cream':(.91,.82,.68,1),'brass':(.85,.51,.23,1),'dim':(.47,.47,.45,1)}[color]
    m.cycles.emission_sampling='NONE';m.node_tree.links.new(emit.outputs[0],nd.new('ShaderNodeOutputMaterial').inputs[0])
    f.materials.append(m)
    obj.visible_shadow=False;obj.visible_diffuse=False;obj.visible_glossy=False
def load(k):
    path=root/'models'/(k+'.glb')
    bpy.ops.import_scene.gltf(filepath=str(path))
    obs=[ob for ob in bpy.context.selected_objects if ob.type=='MESH']
    for ob in obs:
        mat=ob.matrix_world.copy()
        ob.parent=None
        ob.matrix_world=mat
    return obs
def place(ls,x,z,rot,span,height,depth=0,original=False):
    pts=[rot @ (o.matrix_world @ q.co) for o in ls for q in o.data.vertices]
    mi=Vector([min(a[i] for a in pts) for i in range(3)])
    ma=Vector([max(a[i] for a in pts) for i in range(3)])
    center=(mi+ma)*.5
    scale=min(span/(ma.x-mi.x),height/(ma.z-mi.z))
    mat=Matrix.Translation((x,depth,z)) @ Matrix.Scale(scale,4) @ Matrix.Translation(-center) @ rot
    for ob in ls:
        o=ob if original else ob.copy()
        if not original:sc.collection.objects.link(o)
        o.matrix_world=mat @ ob.matrix_world
    return (ma-mi)*scale
def Rx(a):return Matrix.Rotation(rad(a),4,'X')
def Ry(a):return Matrix.Rotation(rad(a),4,'Y')
def Rz(a):return Matrix.Rotation(rad(a),4,'Z')

def line_art(t,x,z,dx,dz,col='brass'):
    # A quiet registration rule, made from a flat unlit shape.
    me=bpy.data.meshes.new('Rule')
    me.from_pydata([(x,-1.7,z),(x+dx,-1.7,z),(x+dx,-1.7,z+dz),(x,-1.7,z+dz)],[],[(0,1,2,3)])
    o=bpy.data.objects.new('Rule',me);sc.collection.objects.link(o)
    m=bpy.data.materials.new('Ink');m.use_nodes=True;nt=m.node_tree;nt.nodes.clear()
    emit=nt.nodes.new('ShaderNodeEmission')
    emit.inputs[0].default_value=(.82,.49,.21,1) if col=='brass' else (.103,.106,.102,1)
    m.cycles.emission_sampling='NONE';nt.links.new(emit.outputs[0],nt.nodes.new('ShaderNodeOutputMaterial').inputs[0])
    me.materials.append(m)
    o.visible_shadow=False;o.visible_diffuse=False;o.visible_glossy=False

if mode in ['trio','line']:
    top=.60*ratio
    label('ФОРПОСТ АСТЕР',-.545,top-.056,.036,track=1.04)
    label('АРСЕНАЛ     /     ЧЁРНАЯ СЕРИЯ',.545,top-.056,.022,'dim','RIGHT',True)
    keys=['shotgun','sniper','launcher'] if mode=='trio' else ['rifle','lmg','shotgun','sniper','launcher']
    heights=[.385,.37,.31] if mode=='trio' else [.428,.387,.343,.337,.285]
    baseline=top-.106
    for i,(k,h) in enumerate(zip(keys,heights)):
        line_art('line',-.546,baseline,1.092,.0009,'dim')
        line_art('line',-.546,baseline,.028,.0022)
        text=catalog[k].split('    /    ')
        label(text[0],-.543,baseline-.031,.028,'brass')
        label(text[1],-.445,baseline-.031,.023,'cream',mono=True,track=1.09)
        objects=load(k)
        place(objects,0,baseline-h/2-(.015 if k in ['shotgun','rifle','lmg'] else .022),Rx(4.5)@Rz(-10.5),1.052,min(h-.067,.426),original=True)
        baseline-=h
elif fps: load(key)
elif mode in ['hero','profile']:
    objects=load(key)
    place(objects,0,0,Rx(.83)@Rz(-15.35) if key=='rifle' else Rx(4.)@Rz(-11.5),1.117,.512,original=True)
else: raise ValueError(id)
c=bpy.data.cameras.new('Studio');c.type='ORTHO';c.ortho_scale=1.2*max(1.,ratio)
ob=bpy.data.objects.new('Studio',c);ob.location=(0,-4,0);ob.rotation_euler=(pi*.5,0,0)
sc.collection.objects.link(ob);sc.camera=ob
# Matte backing
bpy.ops.mesh.primitive_plane_add(size=6,location=(0,.63,0),rotation=(pi/2,0,0))
bk=bpy.context.object
m=bpy.data.materials.new('Backdrop');m.use_nodes=True;bs=m.node_tree.nodes.get('Principled BSDF')
bs.inputs['Base Color'].default_value=(.038,.037,.036,1);bs.inputs['Roughness'].default_value=.97
bs.inputs['Specular IOR Level'].default_value=.08
bk.data.materials.append(m)
bs.inputs["Emission Color"].default_value=(.042,.04,.039,1);bs.inputs["Emission Strength"].default_value=.84
# Uniform lighting of the sweep, dark neutral falloff, isolated from reflections.
nd=m.node_tree.nodes;lk=m.node_tree.links;nd.clear()
co=nd.new('ShaderNodeTexCoord');dist=nd.new('ShaderNodeVectorMath');dist.operation='DISTANCE'
dist.inputs[1].default_value=(.0,.0,0.)
lk.new(co.outputs['Object'],dist.inputs[0]);ramp=nd.new('ShaderNodeValToRGB')
ramp.color_ramp.elements[0].color=(.049,.052,.049,1)
ramp.color_ramp.elements[1].color=(.004,.006,.007,1)
ramp.color_ramp.elements[1].position=.9
lk.new(dist.outputs['Value'],ramp.inputs[0])
em=nd.new('ShaderNodeEmission');lk.new(ramp.outputs[0],em.inputs[0]);lk.new(em.outputs[0],nd.new('ShaderNodeOutputMaterial').inputs[0])
m.cycles.emission_sampling='NONE'
lamp('Softbox' ,(-.4,-.78,1.08),32,1.09,.42,(0,0,0),(1,.927,.806))
lamp('Front',(0,-1.25,0),6,1.6,.38,(0,0,-.1),(.98,.96,1))
lamp('Sill',(.6,.32,.72),27,1.25,.25,(0,0,.04),(.78,.87,1))
lamp('Warm bounce',(-.7,-.06,-.68),5,1.08,.32,(0,.02,0),(1,.79,.59))
lamp('Knife',(-.96,-.3,.24),13,.25,.68,(-.2,.02,.02),(.87,.93,1))
lamp('Bar',(.04,.555,.38),2.2,1.28,.227,(0,0,.0),(1,.963,.894))
lamp('Edge',(.92,-.42,-.22),7,.15,.88,(0,.02,0),(1,.96,.89))
if mode in ['line','trio']:
    ramp.color_ramp.elements[0].color=(.064,.071,.071,1)
    ramp.color_ramp.elements[1].color=(.026,.028,.029,1)
    ramp.color_ramp.elements[1].position=1.39
    lamp('Long key',(-.76,-.55,-.84),14,.48,1.56,(-.10,0,-.52),(.93,.975,1))
    lamp('Lower rim',(.14,.47,-.08),6,1.15,.22,(-.03,0,-.76),(.94,.97,1))
    lamp('Top rim',(-.34,.33,1.14),8,.92,.19,(-.04,0,.49),(.92,.97,1))
    lamp('Full height',(.47,-1.37,0),12,1.,2.,(-.02,0,0),(.96,.975,1))
    bpy.data.objects['Sill'].data.energy=0.0
    for o in sc.objects:
        if o.type=='LIGHT':
            o.visible_camera=False
            o.data.energy*=.76 if o.name not in ['Bar','Edge','Lower rim','Full height'] else .34
    bpy.data.objects['Knife'].data.energy=6
    bpy.data.objects['Top rim'].data.energy=4
    bpy.data.objects['Softbox'].data.energy=18
    bpy.data.objects['Front'].data.energy=6.2
if fps:
    # Perspective study after the author's reference. Background is a studio gradient.
    c.type='PERSP';c.lens=43;c.clip_start=.025
    poses={
      'lmg':((.038,-.773,.090),(-.264,0,.048),16.7),
      'rifle':((.180,-.997,.138),(-.114,0,.083),13.3),
      'shotgun':((.198,-.934,.154),(-.088,0,.049),14.7),
      'sniper':((.378,-1.03,.236),(-.256,0,.047),13.45),
      'launcher':((.247,-.871,.242),(-.098,0,.098),12.8)}
    ob.location,focus,angle=poses[key]
    target=Vector(focus)
    if mode=='operator':
        c.lens=38;ob.location=(.321,-.121,.221);target=Vector((-.246,-.031,.126));angle=0
    rot=(target-Vector(ob.location)).to_track_quat('-Z','Y').to_matrix().to_4x4()
    ob.rotation_euler=(rot@Rz(angle)).to_euler()
    bk.rotation_euler=rot.to_euler()
    bk.location=target+(target-ob.location).normalized()*.95
    ramp.color_ramp.elements[0].color=(.16,.184,.198,1)
    ramp.color_ramp.elements[1].color=(.037,.041,.045,1)
    ramp.color_ramp.elements[1].position=1.24
    for o in sc.objects:
        if o.type=='LIGHT':o.data.energy*=.36 if o.name=='Bar' else .79
    lamp('Crest',(-.4,.15,.25),4,.45,.05,(-.08,0,.03),(1,.83,.62))
    lamp('Strip',(-.08,-.28,.64),8,.8,.14,(-.12,0,.03),(.88,.93,1))
if mode=='operator':
    for light in sc.objects:
        if light.type=='LIGHT':
            light.data.energy*=.37 if light.name in ['Crest','Knife','Bar','Sill'] else .61
if mode=='profile':
    sc.render.film_transparent=True
    sc.render.image_settings.color_mode='RGBA'
    bk.visible_camera=False
    bpy.data.objects['Bar'].data.energy=2.4

if mode=='hero':
    ramp.color_ramp.elements[0].color=(.034,.040,.038,1)
    ramp.color_ramp.elements[1].color=(.004,.006,.007,1)
    ramp.color_ramp.elements[1].position=.682
    for l in sc.objects:
        if l.type=='LIGHT':l.data.energy*={'Softbox':.53,'Front':.26,'Sill':.52,'Warm bounce':.28,'Knife':.58,'Bar':.8,'Edge':.31}[l.name]
    lamp('Shallow',(-.38,-.55,.29),5.2,.36,.076,(-.16,0,.03),(.93,.97,1))
    lamp('High',(.31,.03,.448),6,.77,.081,(.076,0,.036),(.91,.929,1))
    lamp('Side',(-.45,-.03,-.35),1.1,.48,.166,(-.09,0,0),(.93,.89,.82))
if mode=='field':exec((pathlib.Path(__file__).parent/'outpost.py').read_text())
bpy.ops.render.render(write_still=True)
