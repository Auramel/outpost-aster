"""Collect evaluated cosmetic rank geometry, including curved graphics and text. Blender 4.3.2."""
import sys,json,pathlib,bpy,numpy as np
work=pathlib.Path(sys.argv[sys.argv.index('--')+1])
keys=['Rate','Damage','Accuracy','Recoil','Penetration','Magazine']
scene=bpy.context.scene
ctrl=scene.objects['00   /   RANKS']
for prop in ctrl.keys():
    ctrl[prop]=5
ctrl.update_tag()
bpy.context.view_layer.update()
dg=bpy.context.evaluated_depsgraph_get()
metadata=[]; arr=[];materials={}
skipped=[]
import re
for o in scene.objects:
    if o.type not in ('MESH','CURVE','FONT') or o.hide_render: continue
    col=o.users_collection[0].name
    m=re.match(r"^([0-5])[.]([1-5]) ",col)
    if not m: continue
    channel,step=map(int,m.groups())
    group=keys[channel]+"_R"+str(step)
    # This concept-only opaque fill must never enter the game art export.
    if channel==2 and step==5 and o.type=='MESH' and any(mat.name=='Blue glass' for mat in o.data.materials):
        skipped.append(o.name)
        continue
    ev=o.evaluated_get(dg);mesh=ev.to_mesh();mesh.transform(ev.matrix_world);mesh.calc_loop_triangles()
    l=len(mesh.loop_triangles)
    if not l: ev.to_mesh_clear();continue
    verts=np.empty(len(mesh.vertices)*3,np.float32);mesh.vertices.foreach_get('co',verts)
    norms=np.empty(len(mesh.corner_normals)*3,np.float32);mesh.corner_normals.foreach_get('vector',norms)
    vt=np.empty(l*3,np.int32);nt=np.empty(l*3,np.int32);mt=np.empty(l,np.int32)
    mesh.loop_triangles.foreach_get('vertices',vt);mesh.loop_triangles.foreach_get('loops',nt);mesh.loop_triangles.foreach_get('material_index',mt)
    for m in mesh.materials:
        if m.name in materials:continue
        p=next(n for n in m.node_tree.nodes if n.type=='BSDF_PRINCIPLED')
        materials[m.name]=[*m.diffuse_color[:3],p.inputs['Metallic'].default_value,p.inputs['Roughness'].default_value,p.inputs['Emission Strength'].default_value]
    metadata.append([group,o.name,l,[m.name for m in mesh.materials]])
    arr.append(np.hstack([verts.reshape(-1,3)[vt],norms.reshape(-1,3)[nt],np.repeat(mt.astype(np.float32),3).reshape(-1,1)]));ev.to_mesh_clear()
assert len(skipped)==1, ("Check decorative fill(s)", skipped)
print("Concept filler omitted:",skipped)
assert {s[0] for s in metadata}=={k+"_R"+str(i) for k in keys for i in range(1,6)}
a=np.vstack(arr)
a.tofile(work/'scene.bin')
(work/'source.json').write_text(json.dumps([metadata,materials]),encoding='utf-8')
print(len(metadata),'objects in',sorted(set(row[0] for row in metadata)))
