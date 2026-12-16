"""Standalone route and gate verification on the delivered scene, meters in Blender space."""
import bpy
import math
from mathutils import Vector
from mathutils.bvhtree import BVHTree
sc=bpy.context.scene
start=sc.frame_current
def frame(n):
 sc.frame_set(n)
 bpy.context.view_layer.update()
 return bpy.context.evaluated_depsgraph_get()
dg=frame(132)
gates=[('Entry'+nm+'_'+wing,sign*travel) for nm,travel in [('Outer',4.6),('Inner',3.4)] for sign,wing in [(1,'L'),(-1,'R')]]
for name,_ in gates:
 assert abs(sc.objects[name].location.x)<.001
for x in [-10,-9.5,-9,-8.5,-8,-7.5,-7,-6.5,-6]:
 for i in range(921):
  y=-38+i*.05
  z=.05+max(0,min(1,(y+14.4)/21.9))*13.45
  a=sc.ray_cast(dg,(x,y,z+.23),(0,0,-1),distance=.63)
  b=sc.ray_cast(dg,(x,y,z+.23),(0,0,1),distance=2.12)
  assert a[0],(x,y,z,'gap')
  assert not b[0],(x,y,z,b[1],b[4].name)
print('Verified route from desert to court in 8289 samples')
# All baked static meshes near the aperture. Body geometry, sill, recesses and jambs.
blocks=[]
for ob in sc.objects:
 if ob.type!='MESH' or ob.name.endswith(' • air') or ob.name.startswith('Entry') or not ob.matrix_world.is_identity:continue
 bb=ob.bound_box
 if max(p[1] for p in bb)<-23 or min(p[1] for p in bb)>-14 or min(p[0] for p in bb)>2 or max(p[0] for p in bb)<-18:continue
 if min(p[2] for p in bb)>8 or max(p[2] for p in bb)<.07:continue
 blocks.append((ob.name,BVHTree.FromObject(ob,dg)))
for name,travel in gates:
 mesh=sc.objects[name].data
 points=[v.co.copy() for v in mesh.vertices]
 faces=[tuple(f.vertices) for f in mesh.polygons]
 for j in range(25):
  shape=BVHTree.FromPolygons([p+Vector((travel*j/24,0,0)) for p in points],faces)
  for other,block in blocks:
   assert not block.overlap(shape),(name,j,other)
print('25 positions for each of the four gate leaves are clear')
for n,a,b in [(1,1,1),(57,0,1),(132,0,0)]:
 dg=frame(n)
 for name,travel in gates:
  assert abs(sc.objects[name].location.x-travel*(a if 'Outer' in name else b))<.001
for n,axis,label in [(1,-25.,'EntryOuter'),(57,-19.,'EntryInner')]:
 dg=frame(n)
 for x in (-9.8,-8.5,-7.2,-6.2):
  hit=sc.ray_cast(dg,(x,axis,1.7),(0,1,0),distance=5)
  assert hit[0] and hit[4].name.startswith(label),(x,label,hit)
frame(start)
print('Gate keyframes and both individual closures OK')
