import os,bpy
s=bpy.context.scene
cams=[bpy.data.objects[w['title']] for w in __import__('json').load(open('views.json'))]
s.render.resolution_x=1440;s.render.resolution_y=746;s.cycles.samples=5
for v in os.getenv('VIEWS','obne21c05').strip():
 s.frame_set(132 if v=='e' else 1);s.camera=cams[int(v,36)]
 s.render.filepath=os.path.abspath('look'+v+'.png')
 bpy.ops.render.render(write_still=True)
