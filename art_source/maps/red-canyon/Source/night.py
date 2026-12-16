"""Lunar key, practical spill and a directional star field for Red Canyon."""
import bpy
import math
from mathutils import Vector
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).parent))

def sky(scene):
    nt=scene.world.node_tree
    ramps=[node for node in nt.nodes if node.type=='VALTORGB']
    for node in ramps:
        for el,color in zip(node.color_ramp.elements,[(.002,.005,.021,1),(.012,.036,.091,1),(.087,.141,.233,1)]):
            el.color=color
    night=nt.nodes['Background']
    night.inputs[0].default_value=(.062,.121,.254,1)
    night.inputs[1].default_value=1
    bg=next(n for n in nt.nodes if n.type=='BACKGROUND' and n!=night)
    uv=next(n for n in nt.nodes if n.type=='TEX_COORD')
    L=nt.links.new
    def add(t,x,y):
        node=nt.nodes.new('ShaderNode'+t)
        node.location=x,y
        return node
    stars=add('TexVoronoi',-1100,-650)
    stars.inputs['Scale'].default_value=65.0
    L(uv.outputs['Generated'],stars.inputs['Vector'])
    fade=add('MapRange',-870,-690)
    fade.interpolation_type='SMOOTHERSTEP'
    fade.inputs[1].default_value=.006; fade.inputs[2].default_value=.066
    fade.inputs[3].default_value=1.5;fade.inputs[4].default_value=0.
    L(stars.outputs['Distance'],fade.inputs[0])
    nightglow=add('MixRGB',-560,-530)
    nightglow.blend_type='ADD';nightglow.inputs[2].default_value=(.67,.81,1.,1.)
    L(fade.outputs[0],nightglow.inputs[0]);L(ramps[0].outputs[0],nightglow.inputs[1]);L(nightglow.outputs[0],bg.inputs[0])
    # Adjust only the camera-ray, distance-based scattering from mood.mist().
    for ma in bpy.data.materials:
        if not ma.node_tree:continue
        for n in ma.node_tree.nodes:
            if n.type!='EMISSION':continue
            val=n.inputs[0].default_value[0]
            if abs(val-.895)<.0001:n.inputs[0].default_value=(.046,.087,.162,1)
            if abs(val-.084)<.0001:n.inputs[0].default_value=(.004,.008,.023,1)

def lens(scene):
    scene.render.compositor_device='CPU'
    nt=bpy.data.node_groups.new('Optics • low light','CompositorNodeTree')
    scene.compositing_node_group=nt
    nt.interface.new_socket(name='Image',in_out='OUTPUT',socket_type='NodeSocketColor')
    r=nt.nodes.new('CompositorNodeRLayers')
    glare=nt.nodes.new('CompositorNodeGlare')
    glare.inputs['Type'].default_value='Fog Glow'
    glare.inputs['Threshold'].default_value=.82
    glare.inputs['Strength'].default_value=.33
    glare.inputs['Size'].default_value=.43
    glare.location=(260,0)
    out=nt.nodes.new('NodeGroupOutput');out.location=(550,0)
    nt.links.new(r.outputs['Image'],glare.inputs['Image'])
    nt.links.new(glare.outputs['Image'],out.inputs['Image'])

def apply(scene):
    if scene.get('lunar_lighting'):return
    scene['lunar_lighting']=1
    from ramps import WEST,EAST,FLIGHTS
    import skirts
    sky(scene)
    lens(scene)
    scene.view_settings.exposure=-.25
    scene.view_settings.look='AgX - Medium High Contrast'
    for light in bpy.data.lights:
        if light.type=='SUN':
            light.energy=1.17
            light.angle=.054
            light.color=(.31,.545,1)
        elif light.name.startswith('Colony • sunset'):
            light.energy=66000
            light.color=(.52,.245,.155)
        elif light.name.startswith(('Overhead','Instruments','Transit')):
            light.energy*=.36
    col=bpy.data.collections.new('16 | Nightfall')
    scene.collection.children.link(col)
    warm=(1.,.475,.152)
    tungsten=(1.,.658,.355)
    cool=(.53,.738,1.)
    def light(label,p,q,energy,tint,w,spread=106.):
        data=bpy.data.lights.new(label,'AREA')
        data.energy=energy;data.color=tint;data.shape='DISK';data.size=w
        data.spread=math.radians(spread)
        ob=bpy.data.objects.new(label,data)
        col.objects.link(ob)
        ob.location=p
        ob.rotation_euler=(Vector(q)-Vector(p)).to_track_quat('-Z','Y').to_euler()
    # Broad, cool pools beneath the nine existing line poles.
    for i,(x,y,z) in enumerate([(-62,-2.5,23),(-48.4,-12.4,22),(-17.4,-10.4,23),
          (1.36,-10.4,22),(11.79,-19.45,17.8),(23.56,-22.04,17.2),
          (39.15,-20.4,15.9),(44.87,-17.8,17.2),(58.87,-7.9,18)]):
        light('Deck • pole',(x,y,z),(x,y-6,9 if x>5 else 13),1540 if i not in (2,3) else 590,cool,1.3,96)
    for pts,z in ((WEST,13.50),(EAST,10.20)):
        for i,(x,y) in enumerate(pts[1:-1]):
            light('Spandrel • hood',(x,y-3.40,z-.93),(x,y-9.8,4.7),580 if z>11 else 360,tungsten if i%3==2 else warm,1.03,89)
    for j,lo,hi,y,m in skirts.bays():
        for x in (lo+3.,hi-3.):
            a=y+(x-lo)*m
            light('Lower wall • slot',(x,a-5.06,4.18),(x,a-10.0,0),204,warm,1.67,84)
    for s in (-1,1):
        light('Outer doorway',(-8+s*3.72,-23.79,7.68),(-8+s*2.75,-31,0),980,tungsten,1.24,89)
        light('Inner doorway',(-8+s*2.62,-15.99,6.70),(-8+s*1.7,-19.5,0),265,warm,1.17,91)
    for x in (-13.67,-2.33):
        light('Cut-through',(x,-31,3.01),(-8.,-34.2,.2),285,warm,1.64,108)
    for fl in FLIGHTS:
        for j in range(4):
            t=.11+j*.254
            x=fl['x']+1.53*(-1)**j
            y=fl['bottom']+(fl['top']-fl['bottom'])*t
            z=fl['base']+(fl['z']-fl['base'])*t
            light('Stair • reveal',(x,y,z+.38),(fl['x'],y-1.6,z-.95),42,tungsten,.5,120)
    for x,y,z in [(-21.4,15,17),(-5,21,18.55),(11.9,21.5,20.2),(21.54,19.5,18.15),(-25,1.1,19.6),(-54,-1,22.2)]:
        light('Court • service',(x,y,z),(x,y-4.,13.45),740,cool if x<-15 else tungsten,2.,110)
    for x,y,z in [(17,-17.7,27.8),(34,-16.3,27.8),(43.5,-4.5,28),(-42,-3,23.2)]:
        light('Bridge • key',(x,y,z),(x,y-4.,11.7),2100,cool,2.1,78)
    # Spill from strip lights under the command brow and tower windows.
    for x,y,z in [(16,-17.,29.),(26,-18.3,29.),(37,-16.,29.)]:
        light('Bridge • soffit',(x,y,z),(x,y+6.,19.5),780,tungsten,2.1,84)
    for x,y,z in [(-54.,7.76,44.35),(-25.05,7.21,39.65),(-4.9,36.73,42.85),(56.,28.08,43.25)]:
        light('Tower • lower ring',(x,y-4.64,z-3.1),(x,y-3.65,z-10.),385,tungsten,1.7,95)
    for x in (-17.68,1.68):
        light('Gate • service',(x,-21.65,16.58),(x,-26.,7.),520,cool,1.18,89)
    for s in (-1,1):
        for y in (-10.72,-5.24,.23,5.7):
            z=.05+(y+14.4)*13.45/21.9
            light('Ramp • edge',(-8+s*2.7,y,z+.7),(-8,y-.5,z),71,tungsten,.9,90)
    for x in (-46,-29,-6,16,43):
        light('Northern parapet',(x,45.,31.25),(x,40.,17.),1570,warm,2.3,78)
    for x,y in [(-40,82),(-27,82),(-6,82),(22,82),(39,82),(-40,103),(-27,103),(-6,103),(22,110),(39,103),(-34,122),(-4,122),(31,122)]:
        light('Technical district',(x,y,9.9),(x,y-5.,3.12),654,cool if x>6 else tungsten,1.62,104)
    for x in (47,57):
        light('Upper apron',(x,13,22),(x,7,10.2),1430,cool,2.6,100)
    # Cool fill reflected from the canyon onto upper decks.
    light('Moon • cliff bounce',(28.,-53.,61.),(-3.,-4.,21.),23600,(.4,.62,1.),37.,128)
