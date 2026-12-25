import os,sys,json
root=os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0,root);os.chdir(root)
from works import *
import geology
def setup():
 init();geology.build()
 yards();tunnel();command()
 extras();landscape();models()
 if os.path.exists(root+'/district.py'):
  import district;district.build()
 import bulkhead;bulkhead.build()
 import basin,rim,marks,hollows
 rim.build()
 marks.build(basin.ground)
 import colony
 hollows.palette()
 import hive,migration,marches
 marches.build()
 for i,coords in enumerate(colony.caves):hollows._cave(i,*coords,marches.height)
 nests=hive.build()
 if not os.getenv('STILL'):
  import strata,paving
  swarm=migration.build(nests)
  # Match the authored scatter pattern even where path lengths changed.
  import numpy as np
  surface=basin.H
  try:
   basin.H=basin.decor_heights
   guides=[np.round(migration._walk(i,side)[0],4).tolist() for i in range(12) for side in (-1,1)]
   guides.append(np.round(migration._walk(12,0)[0],4).tolist())
  finally:
   basin.H=surface
  paving.build(guides)
  strata.build(guides)
def cam(name,p,q,f):
 ca=bpy.data.cameras.new(name);ob=bpy.data.objects.new(name,ca);coll('09 | Camera rig').objects.link(ob);ob.location=p;ob.rotation_euler=(Vector(q)-Vector(p)).to_track_quat('-Z','Y').to_euler();ca.angle=radians(f);ca.clip_start=.055;ca.clip_end=3600
 return ob
def lamp(name,kind,p,q,power,color,size):
 l=bpy.data.lights.new(name,kind);l.color=color;l.energy=power
 if kind=='SUN':l.angle=size
 elif kind=='AREA':l.shape='DISK';l.size=size
 else:l.shadow_soft_size=size
 ob=bpy.data.objects.new(name,l);coll('10 | Illumination').objects.link(ob);ob.location=p;ob.rotation_euler=(Vector(q)-Vector(p)).to_track_quat('-Z','Y').to_euler()
def settings():
 s=bpy.context.scene
 s.render.engine='CYCLES';s.cycles.samples=int(os.getenv('SMP','3'));s.cycles.use_denoising=True;s.cycles.max_bounces=3;s.cycles.diffuse_bounces=2;s.cycles.sample_clamp_indirect=4;s.cycles.sample_clamp_direct=15
 s.render.resolution_x=int(os.getenv('WIDTH','1080'));s.render.resolution_y=int(s.render.resolution_x*.518);s.render.resolution_percentage=100
 s.world=bpy.data.worlds.new('Red Canyon');s.world.use_nodes=True;nt=s.world.node_tree
 b=nt.nodes.get('Background');b.inputs[0].default_value=(.53,.674,.91,1);b.inputs[1].default_value=.77
 # A separate sky gradient for primary rays preserves the calibrated skylight.
 def sky(t): return nt.nodes.new('ShaderNode'+t)
 co=sky('TexCoord');sep=sky('SeparateXYZ');nt.links.new(co.outputs['Generated'],sep.inputs[0])
 gradient=sky('MapRange');gradient.inputs[1].default_value=-.39;gradient.inputs[2].default_value=.034;ab=sky('Math');ab.operation='ABSOLUTE';nt.links.new(sep.outputs['Z'],ab.inputs[0]);rev=sky('Math');rev.operation='MULTIPLY';rev.inputs[1].default_value=-1;nt.links.new(ab.outputs[0],rev.inputs[0]);nt.links.new(rev.outputs[0],gradient.inputs[0])
 ramp=sky('ValToRGB');ramp.color_ramp.elements[0].color=(.092,.228,.416,1);ramp.color_ramp.elements[1].color=(2.18,1.52,.94,1)
 e=ramp.color_ramp.elements.new(.57);e.color=(.556,.809,1.03,1)
 nt.links.new(gradient.outputs[0],ramp.inputs[0]);bg=sky('Background');nt.links.new(ramp.outputs[0],bg.inputs[0])
 light=sky('LightPath');mix=sky('MixShader')
 nt.links.new(light.outputs['Is Camera Ray'],mix.inputs[0]);nt.links.new(b.outputs[0],mix.inputs[1]);nt.links.new(bg.outputs[0],mix.inputs[2]);nt.links.new(mix.outputs[0],nt.nodes.get('World Output').inputs[0])
 lamp('Low sun','SUN',(-84,-52,60),(0,0,0),6.96,(1,.784,.57),.056)
 import colony
 for i,(x,y,yaw) in enumerate(colony.caves):
  lamp('Colony • diffuse','AREA',(x,y+1,28.22),(x,y+6,21.5),1300 if i!=5 else 1850,(1,.35,.08),6.2)
  lamp('Colony • throat','AREA',(x,y-8,25.3),(x,y-3,24),920,(1,.16,.03),6.7)
 lamp('Colony • sunset','AREA',(-104,-1111,144),(0,-1290,45),238000,(1,.54,.27),170)
 for y,h in [(-20,7.44),(-17,7.44),(-11,7.58),(-6,11.50)]:lamp('Transit','AREA',(-8,y,h),(-8,y,0),580,(1,.61,.29),3.5)
 for x in [17,24,31]:
  lamp('Overhead','AREA',(x,-5.5,34.34),(x,-5.5,30),320,(.72,.87,1),4.5)
  lamp('Instruments','AREA',(x,-10.5,34.32),(x,-10.5,31),235,(1,.66,.29),3.5)
 s.view_settings.view_transform='AgX';s.view_settings.look='AgX - Medium High Contrast';s.view_settings.exposure=-.52
 return s
oldviews=[
 ('Каньон',(6,-169,58),(0,-12,16.),57.5),
 ('Со склона',(-98,-149,49),(-4,-7,19.45),57.4),
 ('У ворот',(29,-109,4.8),(1,-7,18.35),73),
 ('Планировка',(-1,-58,121),(-1,-9,16.2),71.5),
 ('Мостик',(23.8,-2.61,33.03),(24,-9.6,32.87),85),
 ('Грузовой тоннель',(-8,-33.5,2.23),(-8,-14,4.36),78),
 ('Западная галерея',(-62,-38,37),(-31,0,25),72),
 ('Станции дронов',(64.3,-5.7,47.76),(50,11.38,30.96),65),
 ('Склад и госпиталь',(-5.8,-2.55,24.19),(-9,17.44,16.17),83),
 ('С высоты',(-5,-64,267),(0,37,8),75),
 ('Нефтехранилище',(22,36,85),(0,104,4),65),
 ('Бункер и лифт',(24.96,14.18,16.56),(17.47,21.4,16.83),89),
 ('Тыльная стена',(22,140,51),(-1,51,24),80),
 ('Крыша командного центра',(18,-54,55),(24,-6,38.52),54),
 ('Нижняя стена',(-47.5,-42,19.5),(-33,-21.5,9.1),64),
 ('Над главными воротами',(-5.3,-87.5,53),(0,-21,10.8),84.5)]
views=[
 ('Долина',(36,192,120),(-12,-296,-14),76),
 ('Материнский улей',(-94,-983,117),(0,-1277,76),77),
 ('Из командного центра',(25.05,-13.02,33.02),(0,-1320,32),77),
 ('Вся карта',(-776,-586,1440),(0,-606,20),62),
 ('Арка на западе',(-99,-144,14),(-136,-224,15),78),
 ('Из пещер',(8,-1171.68,25.99),(18,-1190.68,25.09),68),
 ('Гнёзда',(90,-1183,95),(41,-1241,62),68),
 ('Вдоль русла',(23,-76,12),(-11,-232,10),77),
 ('К форпосту',(-55,-408,95),(7,-111,17),69),
 *oldviews,('С ворот',(-8,-28,24),(0,-1230,41),68)]
if __name__=='__main__':
 setup();import floodlights;floodlights.build();sc=settings();import finish;finish.coat()
 cameras=[cam(*item) for item in views];sc.camera=cameras[0]
 if os.getenv('PACK'):
  with open('sources.glsl','w') as f:f.write(floodlights.table())
  with open('views.json','w') as f:json.dump([dict(title=v[0],eye=v[1],target=v[2],fov=v[3],instant=i in (2,4,5,6,7,13,14,17) or i>=19) for i,v in enumerate(views)],f,ensure_ascii=False)
  bpy.ops.export_scene.gltf(filepath=root+'/Canyon.glb',export_format='GLB',export_apply=False,export_cameras=False,export_lights=False,export_yup=True,export_vertex_color='MATERIAL')
 import gateframes;gateframes.install(sc)
 patina();finish.grain();from mood import mist;mist(sc)
 if not os.getenv("DAY"):
  import night;night.apply(sc);floodlights.illuminate()
 if os.getenv('PACK'):
  sc.cycles.samples=32;sc.render.resolution_x=2400;sc.render.resolution_y=1240;sc.render.filepath='//Canyon.png'
  for area in bpy.context.screen.areas:
   if area.type=='VIEW_3D':
    sp=area.spaces.active;sp.clip_end=3600;sp.region_3d.view_perspective='CAMERA';sp.overlay.show_overlays=False;sp.shading.color_type='MATERIAL';sp.shading.light='STUDIO';sp.shading.show_cavity=True
  for cu in list(bpy.data.curves):
   if cu.users==0:bpy.data.curves.remove(cu)
  for f in list(bpy.data.fonts):
   if f.filepath and f.filepath!="<builtin>":bpy.data.fonts.remove(f,do_unlink=True)
  bpy.ops.wm.save_as_mainfile(filepath=root+'/Canyon.blend',compress=True)
 else:
  if os.getenv('START'):
   for ob in sc.objects:
    if ob.name.startswith('MaxOnly_'):ob.hide_render=True
  for i in os.getenv('VIEWS','0124'):
   sc.camera=cameras[int(i,36)];sc.render.filepath=root+'/'+os.getenv('TAG','look')+i+'.png'
   bpy.ops.render.render(write_still=True)
