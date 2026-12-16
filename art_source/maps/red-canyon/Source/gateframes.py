"""Blender keyframes after GLB export. HTML drives each pair independently."""
import bpy
def install(scene):
 scene.render.fps=30
 scene.frame_start=1;scene.frame_end=132
 for row,travel,start in [('Outer',4.60,8),('Inner',3.40,70)]:
  for wing,side in [('L',1),('R',-1)]:
   ob=bpy.data.objects['Entry'+row+'_'+wing]
   for frame,pos in ((1,travel),(start,travel),(start+40,0.),(132,0.)):
    ob.location.x=side*pos;ob.keyframe_insert(data_path='location',index=0,frame=frame)
 scene.frame_set(1)
