"""Merge by rigid, independently animated part, preserving split normals.
Include a small amount of baked occlusion, edge polishing and material variation."""
from mathutils.bvhtree import BVHTree
def merge():
    bpy.context.view_layer.update()
    dg=bpy.context.evaluated_depsgraph_get()
    combined={}
    raw_n=len(bpy.data.objects)
    for name,pieces in groups.items():
        vs=[];fs=[];uv=[];norms=[];color=[];adj=[];matlist=[]
        for serial,(obj,mat) in enumerate(pieces):
            ev=obj.evaluated_get(dg);me=ev.to_mesh()
            shift=len(vs);arr=[p.co.copy() for p in me.vertices]
            vs.extend(arr)
            nv=[p.vector.copy() for p in me.corner_normals]
            norms.extend(nv)
            # Directional mapping using face normals and independent tile offsets.
            # Keep each polygon away from tile boundaries, including on lower mip levels.
            ax,ay=mat%4,mat//4
            ys=[tuple(q) for q in arr]
            mn=[min(q[k] for q in ys) for k in range(3)]
            mx=[max(q[k] for q in ys) for k in range(3)]
            rng=random.Random(107*serial+mat)
            center=[(a+c)*.5+rng.uniform(-.006,.006) for a,c in zip(mn,mx)]
            sca=[.215/max(.148,c-a+.016) for a,c in zip(mn,mx)]
            var=rng.uniform(.945,.989)
            adj.extend([var]*len(arr));matlist.extend([mat]*len(arr))
            for f in me.polygons:
                fs.append(tuple(shift+j for j in f.vertices))
                k=max(range(3),key=lambda j:abs(f.normal[j]))
                a,b=[(1,2),(0,2),(0,1)][k]
                for li in f.loop_indices:
                    c=arr[me.loops[li].vertex_index]
                    uv.append(((ax+.5)/4+(c[a]-center[a])*sca[a],(ay+.5)/4+(c[b]-center[b])*sca[b]))
                    color.append((max(0.,min(1.,1.-max(0.,f.normal.dot(nv[li]))))*2.5))
            ev.to_mesh_clear()
        combined[name]=(vs,fs,uv,norms,color,adj,matlist)
    allvs=[];allfs=[]
    for vs,fs,*rest in combined.values():
        shift=len(allvs);allvs.extend(vs);allfs.extend([tuple(a+shift for a in f) for f in fs])
    tree=BVHTree.FromPolygons(allvs,allfs)
    # Editable pieces stay independent in the Blender source.
    for name,entries in groups.items():
        ob=bpy.data.objects.new('pivot_'+name,None);collections[name].objects.link(ob)
        ob.location=origin[name];ob.empty_display_size=.012
        for o,m in entries:
            o.parent=ob;o.location=-origin[name]
    for name,pt in marks.items():
        e=bpy.data.objects.new('socket_'+name,None);sc.collection.objects.link(e)
        e.location=pt;e.empty_display_size=.015;e.empty_display_type='ARROWS'
    bpy.context.view_layer.update()
    game=bpy.data.scenes.new("GLB")
    bpy.context.window.scene=game
    finish=make_finish(out.parent/'tmp'/('aster_line_'+key+'_'+skin))
    exported=[]
    for name,(vs,fs,uv,norms,color,adj,matlist) in combined.items():
        pivot=origin[name]
        me=bpy.data.meshes.new(key+'_'+name)
        me.from_pydata([q-pivot for q in vs],[],fs)
        me.update()
        me.calc_loop_triangles()
        ids=[int(k) for tri in me.loop_triangles for k in tri.loops]
        tr=[tuple(f.vertices) for f in me.loop_triangles]
        me.clear_geometry()
        me.from_pydata([q-pivot for q in vs],[],tr)
        me.update()
        uv=[uv[k] for k in ids];norms=[norms[k] for k in ids];color=[color[k] for k in ids]
        if len(me.loops)!=len(uv):raise RuntimeError('invalid loop count')
        ob=bpy.data.objects.new(name,me);game.collection.objects.link(ob)
        ob.location=pivot;exported.append(ob)
        me.materials.append(finish)
        layer=me.uv_layers.new(name='Surface')
        layer.data.foreach_set('uv',np.asarray(uv,dtype=np.float32).ravel())
        me.polygons.foreach_set('use_smooth',np.ones(len(me.polygons),dtype=bool))
        me.normals_split_custom_set(norms)
        tint=me.color_attributes.new(name="Patina",type='BYTE_COLOR',domain='CORNER')
        ao=[]
        for j,point in enumerate(vs):
            u=me.vertices[j].normal.normalized()
            v1=u.orthogonal().normalized();v2=u.cross(v1)
            grey=adj[j]
            if matlist[j] not in [6,12,13]:
                hit=0
                start=point+u*.00020
                for vec in (u,(u+v1*1.6).normalized(),(u-v1*1.6).normalized(),(u+v2*1.6).normalized(),(u-v2*1.6).normalized()):
                    dist=tree.ray_cast(start,vec,.027)[3]
                    if dist is not None:hit+=1.-dist/.027
                grey*=1-.142*hit
            ao.append(grey)
        cols=[]
        for i,k in enumerate(me.loops):
            a=ao[k.vertex_index]
            # A few exposed edges are polished. Leave broad polymer surfaces matte.
            pt=vs[k.vertex_index]; mat_index=matlist[k.vertex_index]
            e=(sin(pt.x*1150+pt.z*1921)+sin(pt.z*796+pt.y*1057)+2.0)*.25
            shine=.19 if mat_index in (0,1,2,3,4,15) else .044
            h=min(1.,a+shine*color[i]*(.36+.84*e));cols.extend((h,h,h,1.))
        tint.data.foreach_set('color',np.array(cols,dtype=np.float32))
        me.color_attributes.active_color_index=0
        me.update()
    if key=='lmg':
        game.objects['Belt'].parent=game.objects['Magazine']
        bpy.data.objects['pivot_Belt'].parent=bpy.data.objects['pivot_Magazine']
    for name,p in marks.items():
        ob=bpy.data.objects.new(name,None);game.collection.objects.link(ob)
        ob.empty_display_size=.015;ob.empty_display_type='ARROWS';ob.location=p
        exported.append(ob)
    bpy.context.view_layer.update()
    def coord(p):return [round(a,6) for a in [p.x,p.z,-p.y]]
    contract={'id':key,'forward':'-X','up':'+Y','editor_objects':raw_n,'pivots':{k:coord(v) for k,v in origin.items()},'sockets':{k:coord(v) for k,v in marks.items()}}
    for ob in exported:
        if ob.name not in list(groups)+list(marks):raise Exception('unexpected node '+ob.name)
    (out/'checks'/(key+'.json')).write_text(json.dumps(contract,indent=2))
    sc.name='Source'
    for area in bpy.context.screen.areas:
        if area.type=='VIEW_3D':
            space=area.spaces.active
            space.overlay.show_overlays=False;space.shading.color_type='MATERIAL'
            space.region_3d.view_distance=1.38
            space.region_3d.view_location=Vector((-.155,0,-.045))
            space.region_3d.view_rotation=(Vector((-.5,1,-.28))).to_track_quat('-Z','Y')
    bpy.ops.wm.save_as_mainfile(filepath=str(out/'blender'/(key+'.blend')),compress=True)
    opt=dict(filepath=str(out/'models'/(key+'.glb')),export_format='GLB',use_active_scene=True,
             export_cameras=False,export_lights=False,export_yup=True,export_animations=False,
             export_tangents=True,export_texcoords=True,export_normals=True,export_image_format='AUTO',
             export_apply=False,export_materials='EXPORT',export_vertex_color='ACTIVE',export_all_vertex_colors=True)
    avail=set(bpy.ops.export_scene.gltf.get_rna_type().properties.keys())
    bpy.ops.export_scene.gltf(**{k:v for k,v in opt.items() if k in avail})
    print('Packed',key,'nodes',list(groups),'markers',list(marks))

