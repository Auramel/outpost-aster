import os,bpy
sc=bpy.context.scene
print('Saved cameras ',[o.name for o in sc.objects if o.type=='CAMERA'],flush=True)
print('External',bpy.utils.blend_paths(absolute=True, packed=False),flush=True)
sc.camera=bpy.data.objects['Каньон']
sc.render.resolution_x=2400;sc.render.resolution_y=1240;sc.cycles.samples=12
sc.render.filepath=os.path.abspath('out/Red-Canyon-Floodlights.png');bpy.ops.render.render(write_still=True)
