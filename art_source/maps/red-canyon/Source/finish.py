"""Sand-scoured alloy. The large deposits are in COLOR_0; close detail is procedural."""
import bpy
import numpy as np
from kit import lin,mat
# Base colour, metallic fraction, perceptual roughness, affinity for deposits.
palette={
 'crete':('62564E',.57,.58,1.),  'stone':('726052',.59,.54,1.),
 'shale':('51453E',.52,.62,.86), 'soot':('413A36',.41,.63,.79),
 'light':('827161',.62,.50,.84), 'armor':('584F47',.62,.50,.72),
 'shell':('776655',.61,.50,.68), 'iron':('383636',.63,.49,.35),
 'steel':('897D6B',.69,.43,.42), 'rim':('302D2B',.58,.53,.27),
 'ceramic':('978776',.44,.55,.72),'rust':('883F22',.48,.57,.53),
 'vermilion':('BA4925',.41,.56,.27),'olive':('61563C',.46,.65,.41)}
protect=('Sand','Rock','Distant','Mesa','Arch','Cave','Hive','Nest','Swarm_',
         'Bridge_ConsoleDesk','Terminal_','StationUI_','Status_','Lock •')
def coat():
 # Work per face corner, not per shared vertex. The seams and up-facing
 # ledges retain fine layers of ochre while vertical metal stays dark.
 alloys={}
 for key,(h,m,r,affinity) in palette.items():
  ma=alloys[key]=mat('Oxide | '+key,h,m,r)
  node=ma.node_tree.nodes.new('ShaderNodeVertexColor')
  node.layer_name='Wind deposits';node.location=(-540,380)
  ma.node_tree.links.new(node.outputs['Color'],ma.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
 for ob in bpy.context.scene.objects:
  if ob.type!='MESH' or ob.name.startswith(protect):continue
  mesh=ob.data
  slots=[(j,k.name) for j,k in enumerate(mesh.materials) if k.name in alloys]
  if not slots or not len(mesh.loops):continue
  mesh.update()
  def arr(source,d,field,dtype=np.float32):
   a=np.empty(len(source)*d,dtype=dtype);source.foreach_get(field,a)
   return a.reshape(-1,d) if d>1 else a
  pts=arr(mesh.vertices,3,'co')[arr(mesh.loops,1,'vertex_index',np.int32)]
  x,y,z=pts.T
  rep=arr(mesh.polygons,1,'loop_total',np.int32)
  nz=np.repeat(arr(mesh.polygons,3,'normal')[:,2],rep)
  ids=np.repeat(arr(mesh.polygons,1,'material_index',np.int32),rep)
  rgb=np.ones((len(pts),4),'f')
  acc=np.clip(nz,0.,1.)**3
  wind=.5+.19*np.sin(.52*x+.26*y+.074*z)+.16*np.sin(.63*y-.27*x+.41*z)+.13*np.cos(.17*x+.13*y-.19*z)
  toe=np.maximum.reduce([np.maximum(0.,1.-abs(z-h)/t) for h,t in [(0.,2.15),(4.70,.96),(10.2,.51),(13.5,.57)]])
  # Walked edges of the treads, glass, displays and the tunnel stay clear.
  wear=.29 if 'treads' in ob.name else .4 if ob.name.startswith(('Bored','Drive','Portal ramp','Entry')) else 1.
  grain=.94+wind*.105+.042*np.cos(x*1.3-y*2.7+.3*z)
  amount=wear*np.clip(.026+acc*(.097+.292*wind)+np.sqrt(acc)*.042+toe*(.11+wind*.23),0.,.61)
  sand=np.array(lin('B57C4D')[:3])
  for j,key in slots:
   mesh.materials[j]=alloys[key]
   group=(ids==j);mask=amount[group,None]*palette[key][3]
   rgb[group,:3]=np.array(lin(palette[key][0])[:3])*grain[group,None]*(1-mask)+sand*mask
  layer=mesh.color_attributes.new(name='Wind deposits',type='FLOAT_COLOR',domain='CORNER')
  layer.data.foreach_set('color',rgb.ravel())
  mesh.color_attributes.active_color=layer
  mesh.update()

def grain():
 # Close-scale changes to dust cover, roughness and normal for Cycles.
 for key,(hex,m,r,a) in palette.items():
  ma=bpy.data.materials['Oxide | '+key];nodes=ma.node_tree.nodes;L=ma.node_tree.links.new
  p=nodes.get('Principled BSDF');base=p.inputs['Base Color'].links[0].from_socket
  base.node.location=(-1130,350)
  def node(kind,x,y):
   n=nodes.new('ShaderNode'+kind);n.location=(x,y);return n
  g=node('NewGeometry',-1480,-100)
  v=node('VectorMath',-1270,-135);v.operation='MULTIPLY';v.inputs[1].default_value=(.53,.81,.27);L(g.outputs['Position'],v.inputs[0])
  ns=node('TexNoise',-1040,-123);ns.inputs['Scale'].default_value=.94;ns.inputs['Detail'].default_value=5.;ns.inputs['Roughness'].default_value=.68;L(v.outputs[0],ns.inputs[0])
  ramp=node('ValToRGB',-776,262);c=ramp.color_ramp;c.elements[0].position=.305;c.elements[0].color=(.54,.56,.61,1)
  c.elements[1].position=.69;c.elements[1].color=(1.34,1.21,1.14,1);L(ns.outputs[0],ramp.inputs[0])
  mix=node('MixRGB',-315,350);mix.blend_type='MULTIPLY';mix.inputs[0].default_value=.38+.48*a;L(base,mix.inputs[1]);L(ramp.outputs[0],mix.inputs[2])
  L(mix.outputs[0],p.inputs['Base Color'])
  rr=node('MapRange',-545,-22);rr.inputs[1].default_value=.31;rr.inputs[2].default_value=.68;rr.inputs[3].default_value=r-.118;rr.inputs[4].default_value=r+.155;L(ns.outputs[0],rr.inputs[0]);L(rr.outputs[0],p.inputs['Roughness'])
  fine=node('TexNoise',-935,-505);fine.inputs['Scale'].default_value=26.;fine.inputs['Detail'].default_value=4.;L(g.outputs['Position'],fine.inputs[0])
  bp=node('Bump',-300,-236);bp.inputs['Strength'].default_value=.22;bp.inputs['Distance'].default_value=.026;L(fine.outputs[0],bp.inputs['Height']);L(bp.outputs[0],p.inputs['Normal'])
