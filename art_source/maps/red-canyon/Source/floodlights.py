"""Cantilever luminaires. Local forward is -Y, tilt trunnion is X."""
from kit import *
from pathlib import Path
import json
RIG = '17 | Front lighting'
# style, anchor on hull, mounting plate rotation, centre of spill, transverse half width
units = [
 ('Drum', (-54.,3.207,40.), 0., (-54.5,-47.,0.), 14.8),
 ('Drum', (-25.05,3.238,35.5), 0.,(-34.5,-51.8,0.),14.3),
 ('Gate', (-17.5,-20.447,17.4), 0.,(-16.5,-51.3,0.),12.7),
 ('Gate', (1.5,-20.447,17.4), 0.,(.4,-53.,0.),12.6),
 ('Bridge',(13.,-15.68,28.38),-.477,(16.1,-54.4,0.),12.4),
 ('Bridge',(24.,-17.43,28.38),0.,(33.,-55.,0.),13.4),
 ('Bridge',(35.,-16.12,28.38),.25,(52.7,-48.3,0.),14.2)
]
def rig():
 for i,(style,a,roll,to,r) in enumerate(units):
  size={'Bridge':1.,'Drum':1.16,'Gate':.88}[style]
  p=Vector(a)+Vector((0,-1.02,-1.40) if style=='Bridge' else (0,-1.74*size,-.65*size))
  q=Vector(to)
  d=(q-p).normalized()
  origin=p+d*.562*size
  length=(q-origin).length
  yield dict(name='Flood_%02d_%s'%(i+1,style),mount=style,anchor=Vector(a),plate=roll,p=p,q=q,
             yaw=atan2(d.x,-d.y),tilt=asin(-d.z),source=origin,d=d,size=size,r=r*.925,length=length)
def body(o):
 name=o['name'];s=o['size'];a=o['anchor'];p=o['p']
 hanging=o['mount']=='Bridge'
 with part(name+' • mount',RIG,.012):
  if hanging:
   with local(*a,a=o['plate']):
    box(0,0,-.045,1.52,.244,.145,'iron',.033)
    for dx in [-.63,-.43,.43,.63]:cyl(dx,0,-.144,.049,.072,'steel',6)
   with local(*a):
    box(0,-.43,-.217,.77,1.4,.221,'rim',.124)
    for dx in [-.29,.29]:
     beam((dx,.015,-.176),(dx,-1.01,-.43),.151,.232,'shell')
     box(dx,-.995,-.377,.215,.44,.193,'steel',.04)
  else:
   with local(*a,s=s):
    with local(rx=.365 if o['mount']=='Drum' else -.348):
     box(0,.00,0,.68,.225,1.25,'rim',.08)
     for dx in [-.227,.227]:
      for z in [-.48,.48]:tube((dx,-.082,z),(dx,-.168,z),.055,'steel',6)
    box(0,-.92,.449,.62,1.914,.208,'armor',.058)
    for dx in [-.208,.208]:
     beam((dx,.077,-.37),(dx,-1.45,.42),.117,.155,'iron')
     box(dx,-1.63,.362,.192,.513,.106,'steel',.02)
  with local(*p,a=o['yaw'],s=s):
   cyl(0,0,.942,.33,.238,'iron',16);cyl(0,0,.837,.38,.089,'shell',16)
   box(0,0,.736,2.24,.311,.143,'steel',.071)
   for k in (-1,1):
    box(k*1.042,0,.323,.146,.299,.89,'armor',.048)
    tube((k*.88,0,0),(k*1.15,0,0),.212,'iron',16)
    tube((k*1.127,0,0),(k*1.184,0,0),.127,'steel',12)
    tube((k*1.17,0,0),(k*1.196,0,0),.074,'rim',6)
    box(k*1.118,0,.49,.032,.24,.093,'safety')
 with part(name+' • optic',RIG,.008):
  with local(*p,a=o['yaw'],rx=o['tilt'],s=s):
   box(0,.092,0,1.851,.62,1.02,'iron',.16)
   box(0,-.207,0,1.931,.224,1.16,'shell',.044)
   box(0,-.328,0,1.818,.113,1.051,'black',.023)
   for k in (-1,1):
    box(k*.927,-.344,0,.066,.329,1.062,'rim',.022)
    box(0,-.36,k*.551,1.88,.382 if k>0 else .254,.059,'iron',.025)
   for col in (-1,0,1):
    for row in (-1,1):
     with local(col*.581,-.39,row*.246):
      box(0,0,0,.558,.116,.462,'steel',.027)
      box(0,-.049,0,.504,.077,.409,'blueglass',.021)
      box(0,-.089,0,.461,.043,.356,'Xenon',.019)
   for j in range(13):box((j-6)*.119,.444,0,.049,.138,.786,'rim',.016)
   for k in (-1,1):box(k*.8,.354,0,.139,.163,.918,'steel',.029)
   box(0,.496,.065,.63,.162,.32,'armor',.046)
   box(0,.589,.065,.52,.051,.23,'iron',.015)
   tube((-.153,.601,.06),(-.32,.642,.27),.039,'black')
   tube((-.32,.642,.27),(-.29,.395,.5),.041,'black')
def build():
 mat('Xenon','CEE6FC',.03,.22,0 if os.getenv('DAY') else 12.)
 for o in rig():body(o)
def glow(o):
 # Emission-only aerosol volume, restricted to camera rays. Radius and
 # inverse-square falloff vary continuously within the light shaft.
 name=o['name'];lg=o['length'];K=o['r']/lg
 L=lg*1.55
 m=bpy.data.materials.new(name+' • suspended dust');m.use_nodes=True
 nt=m.node_tree;nt.nodes.clear();link=nt.links.new
 def add(name,x,y):
  node=nt.nodes.new('ShaderNode'+name);node.location=x,y;return node
 def f(op,a,b,x,y):
  node=add('Math',x,y);node.operation=op
  for i,s in enumerate([a,b]):
   if isinstance(s,(float,int)):node.inputs[i].default_value=s
   else:link(s,node.inputs[i])
  return node.outputs[0]
 def ramp(a,s,t,lo,hi,x,y):
  node=add('MapRange',x,y);node.interpolation_type='SMOOTHERSTEP';link(a,node.inputs[0])
  for i,v in enumerate([s,t,lo,hi]):node.inputs[i+1].default_value=v
  return node.outputs[0]
 coord=add('TexCoord',-1300,250)
 sep=add('SeparateXYZ',-1100,250);link(coord.outputs['Object'],sep.inputs[0])
 x,y,z=sep.outputs[:3];r2=f('ADD',f('MULTIPLY',x,x,-910,340),f('MULTIPLY',y,y,-910,170),-730,290)
 width=f('ADD',f('MULTIPLY',z,K,-910,-80),.60,-730,-85)
 u=f('DIVIDE',r2,f('MULTIPLY',width,width,-560,-50),-370,220)
 fall=ramp(u,.015,1.,1.,0.,-180,230)
 den=f('ADD',f('MULTIPLY',width,width,-545,-310),.75,-365,-280)
 strength=f('DIVIDE',.136,den,-157,-166)
 lightpath=add('LightPath',-157,-400)
 optical=f('MULTIPLY',strength,lightpath.outputs['Is Camera Ray'],23,-183)
 power=f('MULTIPLY',optical,fall,205,185)
 node=add('VolumePrincipled',409,213)
 node.inputs['Density'].default_value=0.
 if 'Density Attribute' in node.inputs:node.inputs['Density Attribute'].default_value=''
 node.inputs['Emission Color'].default_value=(.51,.748,1.,1.)
 link(power,node.inputs['Emission Strength'])
 output=add('OutputMaterial',694,308);link(node.outputs['Volume'],output.inputs['Volume'])
 mesh=bpy.data.meshes.new(name+' • air')
 r0=.66;r1=.66+K*L
 verts=[(r*cos(t*tau/32),r*sin(t*tau/32),h) for r,h in [(r0,0),(r1,L)] for t in range(32)]
 faces=[(j,(j+1)%32,32+(j+1)%32,32+j) for j in range(32)]+[tuple(range(31,-1,-1)),tuple(range(32,64))]
 mesh.from_pydata(verts,[],faces);mesh.materials.append(m);mesh.update()
 ob=bpy.data.objects.new(name+' • air',mesh);coll(RIG).objects.link(ob)
 ob.location=o['source'];ob.rotation_euler=o['d'].to_track_quat('Z','Y').to_euler()
 ob.display_type='WIRE';ob.hide_select=True;ob.hide_viewport=True
 ob.visible_shadow=False;ob.visible_glossy=False;ob.visible_diffuse=False
def illuminate():
 for o in rig():
  data=bpy.data.lights.new(o['name'],'SPOT')
  data.energy=32.*o['length']**2 / (-o['d'].z)
  data.color=(.692,.852,1.);data.shadow_soft_size=.47*o['size']
  data.spot_size=2*atan(o['r']/o['length']);data.spot_blend=.94
  ob=bpy.data.objects.new(o['name'],data);coll(RIG).objects.link(ob)
  ob.location=o['source'];ob.rotation_euler=o['d'].to_track_quat('-Z','Y').to_euler()
  glow(o)
def table():
 # Shader parameters are derived from the exact world transforms of each fixture.
 def v(p):return 'vec3(%.5f,%.5f,%.5f)'%(p.x,p.z,-p.y)
 return ',\n'.join('  Flood(%s,%s,%.6f,%.5f)'%(v(o['source']),v(o['d']),o['r']/o['length'],o['length']) for o in rig())
