"""Blender check of packed editing scenes and the optical windows on import."""
from pathlib import Path
import bpy,json,sys
from mathutils import Vector
root=Path(sys.argv[sys.argv.index('--')+1]).resolve()
for f in sorted((root/'blender').glob('*.blend')):
    bpy.ops.wm.open_mainfile(filepath=str(f.resolve()))
    d=json.loads((root/'checks'/(f.stem+'.json')).read_text())
    source=bpy.data.scenes['Source'];game=bpy.data.scenes['GLB']
    layers={a.name for a in game.objects if a.type=='MESH'}
    textures = [img for img in bpy.data.images if img.type=='IMAGE' and img.source=='FILE']
    print("SOURCE",f.name,"scenes",list(bpy.data.scenes.keys()),"objects",len(source.objects),"mesh",len(layers),"maps",len(textures),flush=True)
    assert len(source.objects)>=d["editor_objects"] and layers==set(d['pivots'])
    assert len(textures)==3 and all(i.packed_file for i in textures)
    assert all(not x.library for x in bpy.data.objects)
    assert set(d['sockets'])=={a.name for a in game.objects if a.type=='EMPTY'}
    for k in d['sockets']:
        assert abs(bpy.data.objects[k].location.z-d['sockets'][k][1])<1e-6
        assert abs(bpy.data.objects['socket_'+k].location.z-d['sockets'][k][1])<1e-6
for key,step in [('rifle',.006),('sniper',.0036),('lmg',.0035)]:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(root/'models'/(key+'.glb')))
    scene=bpy.context.scene
    bpy.context.view_layer.update()
    dg=bpy.context.evaluated_depsgraph_get()
    a=bpy.data.objects['Aim'].matrix_world.translation
    g=bpy.data.objects['Glass'].matrix_world.translation
    f=(g-a).normalized()
    right=Vector((0,1,0));up=Vector((0,0,1))
    hits=[]
    for i in [-2,-1,0,1,2]:
        for j in [-2,-1,0,1,2]:
            hit,pos,n,t,u,_=scene.ray_cast(dg,a-f*.24+right*i*step+up*j*step,f,distance=1.4)
            if hit:hits.append([i,j,u.name])
    print("WINDOW",key,'25 rays through centre of optic. Occluded rays:',hits,flush=True)
    assert not hits
print("PASS Blender checks")
