"""Small independent studio backlot for the reference-angle render. No game files."""
import random
rng=random.Random(75)
bk.hide_render=True
bpy.context.view_layer.update()
base=ob.matrix_world.copy()
c.dof.use_dof=True
c.dof.focus_distance=(ob.location-target).length-.015
c.dof.aperture_fstop=8.9
c.dof.aperture_blades=8
# Camera-relative space, upright industrial shapes lining a sandy yard
def paint(name,color,mottle=.0,light=.36,scale=3.0):
    m=bpy.data.materials.new(name);m.use_nodes=True
    nd=m.node_tree.nodes;lk=m.node_tree.links
    bs=nd.get("Principled BSDF")
    bs.inputs['Base Color'].default_value=(*color,1)
    bs.inputs['Roughness'].default_value=.79
    bs.inputs['Emission Color'].default_value=(*color,1)
    bs.inputs['Emission Strength'].default_value=light
    if mottle:
        tex=nd.new('ShaderNodeTexNoise');tex.inputs['Scale'].default_value=scale;tex.inputs['Detail'].default_value=5.
        lk.new(nd.new('ShaderNodeTexCoord').outputs['Object'],tex.inputs['Vector'])
        r=nd.new('ShaderNodeValToRGB')
        for i,k in enumerate([-1.,1.]):
            r.color_ramp.elements[i].position=.5+k*.21
            r.color_ramp.elements[i].color=(*[xx*(1+mottle*k) for xx in color],1)
        lk.new(tex.outputs['Fac'],r.inputs[0])
        lk.new(r.outputs[0],bs.inputs['Base Color']);lk.new(r.outputs[0],bs.inputs['Emission Color'])
    return m
dirt=paint('Sand',(.47,.278,.119),.45,.31,1.8)
concrete=paint('Weathered',(.39,.347,.267),.57,.37,1.27)
pale=paint('Whitewashed',(.696,.637,.542),.32,.42,1.2)
rust=paint('Heat',(.37,.154,.055),.29,.34)
shade=paint('Carbon',(.079,.067,.060),.31,.45)
pane=paint('Polymer glass',(.117,.215,.265),.37,.68,1.4)
trim=paint('Iron',(.184,.164,.144),.26,.42)
under=paint('Deep shadow',(.053,.065,.067),.0,.62)
strip=paint('Lamps',(.88,.81,.62),.0,3.8)
clay=paint('Cliff',(.495,.301,.175),.45,.95,.42)
distant=paint('Mesa',(.69,.544,.451),.34,.83,.28)
slate=paint('Fence',(.268,.24,.211),.18,.72,1.65)
def box(name,loc,sz,mat,tilt=0):
    verts=[(x*sz[0]/2,y*sz[1]/2,z*sz[2]/2) for x in (-1,1) for y in (-1,1) for z in (-1,1)]
    f=[(0,1,3,2),(4,6,7,5),(0,4,5,1),(2,3,7,6),(0,2,6,4),(1,5,7,3)]
    d=bpy.data.meshes.new(name);d.from_pydata(verts,[],f);d.materials.append(mat)
    o=bpy.data.objects.new(name,d);sc.collection.objects.link(o)
    o.matrix_world=base@Matrix.Translation(Vector((loc[0],loc[1],-loc[2])))@Ry(tilt)
    return o
def sun(name,rot,energy,color):
    l=bpy.data.lights.new(name,'SUN');l.energy=energy;l.color=color;l.angle=.13
    so=bpy.data.objects.new(name,l);sc.collection.objects.link(so)
    so.matrix_world=base@rot
sun('Desert light',Ry(21)@Rx(-47),2.0,(1,.86,.7))
# Sky plane beyond distant mesas
sky=paint('Sunlit sky',(.5,.85,1.24),0,1)
nd=sky.node_tree.nodes;lk=sky.node_tree.links
bs=nd.get("Principled BSDF"); tex=nd.new('ShaderNodeTexNoise');tex.inputs['Scale'].default_value=.079;tex.inputs['Detail'].default_value=5.0
lk.new(nd.new('ShaderNodeTexCoord').outputs['Object'],tex.inputs['Vector'])
cr=nd.new('ShaderNodeValToRGB')
cr.color_ramp.elements[0].color=(.18,.542,1.04,1);cr.color_ramp.elements[0].position=.495
cr.color_ramp.elements[1].color=(1.68,1.78,1.85,1);cr.color_ramp.elements[1].position=.634
lk.new(tex.outputs['Fac'],cr.inputs[0]);lk.new(cr.outputs[0],bs.inputs["Emission Color"])
box('Sky',(0,0,85),(120,80,1),sky)
box('Ground',(0,-1.621,27),(85,.15,53),dirt)
for zc,mat,h in [(59,distant,4.7),(46,clay,2.4)]:
    vv=[];ff=[]
    for j in range(90):
        x=(j-45)*.7
        height=h*(1+.19*math.sin(1.02*x)+.12*math.sin(x*.48)+rng.uniform(-.135,.135))
        vv.extend([(x,-2,-zc),(x,height,-zc)])
        if j:ff.append((j*2-2,j*2,j*2+1,j*2-1))
    d=bpy.data.meshes.new('Distant ridge');d.from_pydata(vv,[],ff);d.materials.append(mat)
    mountain=bpy.data.objects.new('Escarpment',d);mountain.matrix_world=base;sc.collection.objects.link(mountain)
box('Wall',(0,-.54,33),(34,3.28,1.5),slate)
for i in range(-6,7):
    box('Revetment',(i*2.7,-.5,32.2),(.27,3.81,.55),concrete)
    box('Crown',(i*2.7+1.35,1.17,32.2),(2.72,.24,.4),trim)
for x in [-1.4,-.92,.5,1.45]:
    box('Comms',(x,1.68,30),(.055,rng.uniform(2.4,4.6),.065),trim)
for side,near,edge,roof in [(-1,4.7,2.1,2.46),(1,10.6,2.91,1.57)]:
    xx=edge*side
    zz=near+10
    box('Warehouse',(xx+side*2.96,roof/2-.8,zz),(5.9,roof+1.59,20),concrete)
    box('Roof',(xx+side*2.67,roof,zz),(6.37,.24,20.56),shade)
    box('Awning lip',(xx+side*2.71,roof+.1,zz),(6.44,.08,20.78),rust)
    box('Foundation',(xx,-1.2,zz),(.46,.79,20.25),trim)
    for i in range(7):
        zc=near+3*i
        box('Pillar',(xx,roof/2-.74,zc),(.34,roof+1.65,.24),pale)
        box('Corbel',(xx-side*.095,roof-.18,zc),(.57,.4,.32),shade)
        box('Trim',(xx,-.61,zc),(.42,.28,.31),rust)
        for j in range(4):
            box('Lites',(xx-side*.04,roof-.84,zc+.5+j*.673),(.16,.76,.634),pane)
        if i%2==1:
            box('Sliding door',(xx-side*.065,-.77,zc+1.5),(.145,2.56,2.55),shade)
    if side==1:
        box('Bay',(xx+2.92,-.45,near-.08),(4.45,2.71,.23),under)
        box('Lintel',(xx+2.7,.94,near-.23),(5.24,.49,.48),trim)
        box('Bay lights',(xx+2.4,.84,near-.49),(1.6,.062,.1),strip)
        for i in range(8):box('Slats',(xx+2.93,.44-i*.147,near-.234),(4.4,.132,.093),shade)
for i in range(11):
    xx=(-1 if i%2 else 1)*rng.uniform(1.82,2.73);dd=rng.uniform(6.7,19);hh=rng.uniform(.36,1.1)
    box('Cargo',(xx,-1.54+hh/2,dd),(.69,hh,1.1),rng.choice([rust,trim,shade,slate]),i*6.6)
    box('Cap',(xx,-1.54+hh,dd),(.72,.081,1.16),shade,i*6.6)
for i in range(90):
    h=rng.uniform(.018,.069)
    box('Gravel',(rng.uniform(-3,3),-1.544,rng.uniform(6.36,12)),(h*1.96,h,h),rng.choice([trim,concrete,clay]),i*7)

