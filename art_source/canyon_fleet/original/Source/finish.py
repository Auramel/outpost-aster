from scipy.ndimage import gaussian_filter as gf
outname=os.path.abspath(os.path.join(P,'package','Aster-Drones'))
rng=np.random.default_rng(42)
def tile(key,col,typ):
    n={'coating':512,'weave':256,'alloy':192,'lens':256}[typ]
    def noise(s):
        a=gf(rng.normal(size=(n,n)),sigma=s,mode='wrap',truncate=3) if s else rng.normal(size=(n,n))
        return (a-a.mean())/a.std()
    # Procedural PBR surface albedo, sampled per metre.
    freq={'coating':.51,'weave':.24,'alloy':.22,'lens':.35}[typ]
    if typ=='weave':
        y,x=np.mgrid[:n,:n]*tau/n
        thread=np.cos(x*112)*np.sin(y*96)+.4*np.sin((x+y)*48)+.17*np.sin((x-y)*160)
        q=1.05+thread*.2+.091*noise(0)+.078*noise(4)+.083*noise(16)
    elif typ=='lens':
        q=1.0+.006*noise(0)+.015*noise(3)+.014*noise(13)
        q+=.05*np.clip(noise(.42)-2.5,0,1.8)
    elif typ=='alloy':
        q=1.03+.048*noise(0)+.029*noise(5)+.055*noise(1)
    else:
        q=.995+.032*noise(16)+.035*noise(6)+.041*noise(2.4)+.051*noise(.7)+.04*noise(0)
        q-=.34*np.clip(.7*noise(1.0)+.25*noise(0)+.3*noise(9)-1.4,0,1.8)
        q+=.3*np.clip(noise(.7)-2.02,0,1.7)
        for ii in range(36):
            length=rng.uniform(3,16)
            a=rng.uniform(-pi,pi)
            dl=np.arange(0,length,.51)
            xx=np.round(rng.uniform(0,n)+cos(a)*dl).astype(int)%n
            yy=np.round(rng.uniform(0,n)+sin(a)*dl).astype(int)%n
            q[yy,xx]*=rng.uniform(.40,1.43)
    data=np.ones((n,n,4),dtype='f')
    data[:,:,:3]=np.clip(q[:,:,None]*np.array(lin(col)[:3])[None,None,:],0,1)
    img=bpy.data.images.new('Aster '+key,width=n,height=n,alpha=False,float_buffer=False)
    img.colorspace_settings.name='sRGB'
    rgb=data[:,:,:3]
    rgb[:]=np.where(rgb<.0031308,12.92*rgb,1.055*np.power(rgb,1/2.4)-.055)
    img.pixels.foreach_set(data.ravel());img.update()
    img.file_format='PNG';img.filepath_raw=P+'/pbr_'+key+'.png';img.save()
    bpy.data.images.remove(img)
    im=bpy.data.images.load(P+'/pbr_'+key+'.png');im.pack()
    return im,freq
freq={}
for k,m in mats.items():
    if k in ['ivory','cyan','amber']:continue
    typ='weave' if k in ['cloth','clothlight','strap'] else 'lens' if k in ['visor','glass'] else 'coating' if k in ['sand','sand_light','sand_dark'] else 'alloy'
    im,freq[k]=tile(k,pal[k][0],typ)
    t=m.node_tree;bs=t.nodes.get('Principled BSDF');tn=t.nodes.new('ShaderNodeTexImage');tn.location=(-600,250)
    tn.image=im
    t.links.new(tn.outputs[0],bs.inputs['Base Color'])
    if k in ['cloth','clothlight','strap','sand','sand_light','sand_dark','leather','rubber','visor']:
        bump=t.nodes.new('ShaderNodeBump');bump.location=(-260,-130);bump.inputs['Strength'].default_value=.21 if k!='visor' else .003
        bump.inputs['Distance'].default_value=.0013 if k.startswith('sand') else .004
        t.links.new(tn.outputs[0],bump.inputs['Height']);t.links.new(bump.outputs[0],bs.inputs['Normal'])
print('PROCEDURAL SURFACES READY',flush=True)
def getfield(seq,name,columns,kind='f'):
    out=np.empty(len(seq)*columns,dtype=kind)
    seq.foreach_get(name,out)
    return out.reshape((-1,columns)) if columns>1 else out
def uvbox(ob):
    me=ob.data
    xyz=getfield(me.vertices,'co',3)
    world=np.array(ob.matrix_world)
    xyz=(xyz@world[:3,:3].T)+world[:3,3]
    face=np.repeat(np.arange(len(me.polygons)),getfield(me.polygons,'loop_total',1,'i'))
    norm=getfield(me.polygons,'normal',3)@world[:3,:3].T
    meanaxes=np.argmax(np.abs(norm),1)
    idx=getfield(me.loops,'vertex_index',1,'i')
    uv=np.take_along_axis(xyz[idx],np.array([[1,2],[0,2],[0,1]])[meanaxes[face]],axis=1)
    uv/=freq.get(me.materials[0].name,.32)
    uv+=rng.random(2)
    u=me.uv_layers.new(name='Surface',do_init=False)
    u.data.foreach_set('uv',np.asarray(uv,dtype=np.float32).ravel())
    me.update()
bpy.context.view_layer.update()
for ob in list(sc.objects):uvbox(ob)
print('Mapped all parts',flush=True)
for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type=='VIEW_3D':
            vs=area.spaces.active;vs.overlay.show_overlays=False;vs.shading.color_type='MATERIAL';vs.shading.light='STUDIO'
            vs.shading.show_cavity=True;vs.shading.cavity_type='WORLD'
            v=vs.region_3d;v.view_distance=7.75;v.view_location=(.15,.0,.38)
            v.view_rotation=Vector((.18,.82,-.67)).to_track_quat('-Z','Y')
            v.view_perspective='ORTHO'
names=dict(ksm='KSM',loader='Loader',scout='Scout',orbital='Orbital')
for k in items:
    bpy.data.collections[k].name=names[k]
sc.render.engine='CYCLES';sc.cycles.samples=48;sc.cycles.use_denoising=False
sc.view_settings.view_transform='AgX';sc.view_settings.look='AgX - Medium High Contrast'
bpy.ops.object.select_all(action='DESELECT')
bpy.context.preferences.filepaths.save_version=0
bpy.context.view_layer.update()
anchors=[]
for item,offset in zip(items,[(-1.47,1.59,1.16),(1.02,1.59,1.16),(-1.67,-1.1,.05),(1.65,-1.1,.05)]):
    coll=bpy.data.collections[names[item]]
    vv=np.array([list(ob.matrix_world @ Vector(v)) for ob in coll.objects for v in ob.bound_box])
    centre=Vector((vv.max(axis=0)+vv.min(axis=0))/2)
    anchor=bpy.data.objects.new(names[item]+' • Pivot',None)
    anchor.empty_display_type='PLAIN_AXES';anchor.empty_display_size=.21
    anchor.location=Vector(offset)
    for ob in list(coll.objects):
        ob.location-=centre
        ob.parent=anchor
    coll.objects.link(anchor)
    anchors.append(anchor)
bpy.context.view_layer.update()
bpy.ops.wm.save_as_mainfile(filepath=outname+'.blend',compress=True)
print('SOURCE saved',flush=True)
for anchor in anchors:
    for ob in list(anchor.children):
        ob.parent=None;ob.location+=anchor.location
    bpy.data.objects.remove(anchor,do_unlink=True)
bpy.context.view_layer.update()
parts=[]
for k in items:
    bpy.ops.object.select_all(action='DESELECT')
    objs=list(bpy.data.collections[names[k]].objects)
    for o in objs:o.select_set(True)
    bpy.context.view_layer.objects.active=objs[0]
    bpy.ops.object.convert(target='MESH')
    bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
    bpy.ops.object.join()
    part=bpy.context.object
    part.name=names[k];part.data.name=names[k]
    parts.append(part)
    print('JOINT PART',part.name,len(part.data.polygons),flush=True)
for m in mats.values():
    t=m.node_tree
    for node in list(t.nodes):
        if node.type=='BUMP':t.nodes.remove(node)
def ao():
    # A short range AO ray pass on original geometry in linear space
    from mathutils.bvhtree import BVHTree
    vs=[];fs=[]
    for o in parts:
        n=len(vs);me=o.data
        vs.extend([v.co.copy() for v in me.vertices])
        fs.extend([tuple(n+i for i in p.vertices) for p in me.polygons])
    tree=BVHTree.FromPolygons(vs,fs)
    for o in parts:
        me=o.data;N=len(me.vertices)
        normals=getfield(me.vertices,'normal',3)
        coords=getfield(me.vertices,'co',3)
        amount=np.zeros(N,dtype='f')
        for d in range(10):
            ang=d*2.39996323
            z=(d+.5)/10;r=sqrt(1-z*z)
            focus=np.array([cos(ang)*r,sin(ang)*r,z])
            dirs=normals+np.sign(normals@focus)[:,None]*focus
            starts=coords+.00042*normals
            amount+=np.fromiter((tree.ray_cast(Vector(ps),Vector(dr),.055)[-1] or .055 for ps,dr in zip(starts.tolist(),dirs.tolist())),dtype='f',count=N)
        mask=.54+.46*amount/.55
        col=np.ones((N,4),dtype='f')
        col[:,:3]=np.minimum(mask[:,None],1)
        att=me.color_attributes.new(name='Ambient',type='BYTE_COLOR',domain='POINT')
        att.data.foreach_set('color',col.ravel())
        me.update()
        print('AO applied',o.name,N,mask.mean(),flush=True)
ao()
for ob in parts:
    xyz=getfield(ob.data.vertices,'co',3)
    mid=(xyz.min(axis=0)+xyz.max(axis=0))/2
    ob.data.transform(Matrix.Translation(-Vector(mid)))
    ob.data.update()
    print('MODEL',ob.name,'SIZE',xyz.max(axis=0)-xyz.min(axis=0),'FACETS',sum(len(p.vertices)-2 for p in ob.data.polygons),flush=True)
for m in mats.values():
    if m.name in ['ivory','cyan','amber']:continue
    t=m.node_tree;bs=t.nodes.get('Principled BSDF')
    tex=next(n for n in t.nodes if n.type=='TEX_IMAGE')
    attr=t.nodes.new('ShaderNodeVertexColor');attr.layer_name='Ambient'
    mix=t.nodes.new('ShaderNodeMixRGB');mix.blend_type='MULTIPLY';mix.inputs[0].default_value=1
    t.links.new(tex.outputs['Color'],mix.inputs[1]);t.links.new(attr.outputs['Color'],mix.inputs[2])
    t.links.new(mix.outputs[0],bs.inputs['Base Color'])
def write_glb(path):
    bpy.ops.export_scene.gltf(filepath=path,export_format='GLB',use_selection=True,export_vertex_color='ACTIVE',export_animations=False,export_all_vertex_colors=False,export_texcoords=True,export_normals=True,export_materials='EXPORT',export_image_format='AUTO',export_yup=True)
    print('GLB SAVED',path,flush=True)
bpy.ops.object.select_all(action='SELECT')
write_glb(os.path.join(P,'Aster-Drones.glb'))
for j,ob in enumerate(parts):
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True);bpy.context.view_layer.objects.active=ob
    write_glb(os.path.join(P,'package',str(j+1).zfill(2)+'-'+ob.name+'.glb'))
