"""Read the static concept's visual surface from the current Blender file."""
import sys,json,pathlib,bpy,numpy as np
work=pathlib.Path(sys.argv[sys.argv.index('--')+1])
bpy.context.view_layer.update()
dg=bpy.context.evaluated_depsgraph_get()
metadata=[]; arr=[];materials={}
for o in bpy.context.scene.objects:
    if o.type!='MESH' or o.hide_render: continue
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
    metadata.append([o.users_collection[0].name,o.name,l,[m.name for m in mesh.materials]])
    arr.append(np.hstack([verts.reshape(-1,3)[vt],norms.reshape(-1,3)[nt],np.repeat(mt.astype(np.float32),3).reshape(-1,1)]));ev.to_mesh_clear()
a=np.vstack(arr)
a.tofile(work/'scene.bin')
(work/'source.json').write_text(json.dumps([metadata,materials]),encoding='utf-8')
print(len(metadata),'objects in',sorted(set(row[0] for row in metadata)))
