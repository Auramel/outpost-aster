"""Check the night fixtures and their light footprints in the saved scene."""
from pathlib import Path
import bpy,sys
from mathutils import Vector
sys.path.insert(0,str(Path(__file__).parent))
import floodlights
s=bpy.context.scene
dg=bpy.context.evaluated_depsgraph_get()
rig=list(floodlights.rig())
assert len(rig)==7 and [o['mount'] for o in rig].count('Bridge')==3
assert Path(__file__).with_name('sources.glsl').read_text()==floodlights.table()
for o in rig:
 n=o['name'];fixture=s.objects[n]
 assert fixture.data.type=='SPOT' and fixture.data.energy>0
 assert s.objects[n+' • optic'] and s.objects[n+' • mount']
 p=fixture.matrix_world.translation;u=fixture.matrix_world.to_quaternion()@Vector((0,0,-1))
 assert (p-o['source']).length<.001 and u.dot(o['d'])>.99999
 hit,q,_,_,obj,_=s.ray_cast(dg,p,u,distance=95.)
 assert hit and q.z<1.6 and obj.name.startswith(('Sand','Rock','Ground','Dune','Swarm_')),(n,obj.name,q)
 assert q.y < -41.0
 print(n,'on',obj.name,tuple(round(c,2) for c in q))
print('All cones project beyond the lower parapet')
