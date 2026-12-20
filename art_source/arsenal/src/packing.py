"""Based on art_source/carbine/aster-02/Export. Run in Blender using build.py.
Finish tiles share UV space like the carbine. Each assembly is self-contained.
"""
import json
import struct
import bpy
import numpy as np


from desert import apply, png


def export(item, out):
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
    arr=np.vstack(arr).reshape(-1,3,7)
    objs,mats=metadata,materials
    if item in ("launcher", "shotgun", "frag", "pulse", "repair", "power", "focus", "splitter"):
        apply(mats)
    # Use shared finish regions for like surfaces. This UV set is for material sampling.
    # Chart sizing uses the longest two axes of each source object.
    W,H=(2048,1024) if item in ('frag','pulse','knife') else (2048,2048)
    if item in ('power','focus','splitter'):
        W,H=512,512
    padding=14
    def unit(a):
        return a/np.maximum(np.linalg.norm(a,axis=-1,keepdims=True),1e-16)
    dims={k:np.array([.16,.16]) for k in mats}
    j=0
    for g,o,n,names in objs:
        ext=np.sort(np.ptp(arr[j:j+n,:,:3].reshape(-1,3),axis=0))[::-1][:2]
        for key in names: dims[key]=np.maximum(dims[key],ext)
        j+=n
    def pack(ppu):
        free=[(0,0,W,H)]; pos={}
        for k in sorted(dims,key=lambda k:-np.prod(dims[k]+padding*2/ppu)):
            w,h=(np.ceil(dims[k]*ppu/8).astype(int)*8+padding*2+4).tolist()
            cells=[c for c in free if w<=c[2] and h<=c[3]]
            if not cells: return None
            cell=min(cells,key=lambda c:(min(c[2]-w,c[3]-h),c[2]*c[3],c[1],c[0]))
            x,y,a,b=cell;pos[k]=(x,y,w,h)
            free.remove(cell)
            if a-w>b-h:free.extend([(x+w,y,a-w,b),(x,y+h,w,b-h)])
            else:free.extend([(x+w,y,a-w,h),(x,y+h,a,b-h)])
        return pos
    for ppu in range(880,42,-5):
        tiles=pack(ppu)
        if tiles:break
    assert tiles
    print('Atlas:',W,H,'density',ppu)
    # PBR maps. Similar finishes share a procedural variation field with ample edge padding.
    # No studio illumination or viewport shadows are painted onto the mesh.
    rng=np.random.default_rng(41376)
    def field(h,w,dy,dx):
        iy=np.arange(h,dtype='f')/dy;ix=np.arange(w,dtype='f')/dx
        y=iy.astype(int);x=ix.astype(int)
        a=rng.standard_normal((y[-1]+2,x[-1]+2),dtype=np.float32)
        u=ix-x;v=(iy-y)[:,None];u=u*u*(3-2*u);v=v*v*(3-2*v)
        row=a[:,x]+u*(a[:,x+1]-a[:,x])
        return np.asarray(row[y]+v*(row[y+1]-row[y]),np.float32)
    def unorm(q):return np.clip(np.round(q*255),0,255).astype('u1')
    def srgb(a):return np.where(a<.0031308,12.92*a,1.055*np.maximum(a,0)**(1/2.4)-.055)
    base=np.zeros((H,W,3),'u1');orm=np.zeros_like(base);normal=np.zeros_like(base)
    base[:]=[44,48,53];orm[:]=[255,92,173];normal[:]=[128,128,255]
    for key,(x,y,w,h) in tiles.items():
        c=np.array(mats[key][:3],np.float32)
        m,r,e=mats[key][3:]
        extra=.08 if key.endswith(' Edge') else 0
        fine=rng.standard_normal((h,w),dtype=np.float32)
        grit=field(h,w,3,3);wash=field(h,w,43,43);brush=field(h,w,1.4,65)
        a=1 if key not in ('Cold','glass') else .09
        scrape=np.clip((field(h,w,1.1,23)-1.75)*.59,0,1)*m
        mask=(fine*.029+grit*.036+wash*.046+brush*.029)*a
        color=c*(1+mask[:,:,None])+((.017+extra)*scrape*a)[:,:,None]
        base[y:y+h,x:x+w]=unorm(srgb(color))
        region=orm[y:y+h,x:x+w];region[:,:,0]=255
        region[:,:,1]=unorm(r+a*(.028*grit+.015*fine+.017*wash+.013*brush-.046*scrape))
        region[:,:,2]=unorm(m)
        ny,nx=np.gradient((fine*.015+grit*.018+brush*.006-.045*scrape)*a*(1.55 if 'Soot' in key else 1))
        normal[y:y+h,x:x+w]=unorm(unit(np.stack([-nx,ny,np.ones_like(ny)],axis=2))*.5+.5)
    doc={'asset':{'version':'2.0','generator':'Outpost Aster | Operator'},'scene':0,'scenes':[{'nodes':[0]}],
         'nodes':[{'name':'Aster_'+item,'children':[]}],'meshes':[],'materials':[],'textures':[],
         'images':[],'accessors':[],'bufferViews':[],'samplers':[{'magFilter':9729,'minFilter':9987,'wrapS':33071,'wrapT':33071}]}
    buf=bytearray()
    def add(data,target=None):
        idx=len(doc['bufferViews']);loc={'buffer':0,'byteOffset':len(buf),'byteLength':len(data)}
        if target:loc['target']=target
        doc['bufferViews'].append(loc)
        buf.extend(data);buf.extend(bytes((-len(buf))%4))
        return idx
    for i,(k,img) in enumerate([('Color',base),('Normal',normal),('ORM',orm)]):
        dst=png(img)
        doc['images'].append({'bufferView':add(dst),'mimeType':'image/png','name':'Aster_'+item+'_'+k})
        doc['textures'].append({'sampler':0,'source':i})
    lights = [None]+sorted(k for k in mats if mats[k][-1]>0.)
    for led in lights:
        mat={'name':'Aster_'+item+'_'+(led or 'Finish'),
         'pbrMetallicRoughness':{'baseColorTexture':{'index':0},'metallicRoughnessTexture':{'index':2}},
         'normalTexture':{'index':1,'scale':.86}}
        if led:
            mat['emissiveFactor']=np.clip(np.array(mats[led][:3])*mats[led][-1],0,1).tolist()
        doc['materials'].append(mat)
    # Authored long axis -X for the armory, play-space -Z for the replacement tool.
    if item in ('repair','power','focus','splitter'):
        axis=np.array([[0,1,0],[0,0,1],[1,0,0]],'f')
        scale=.14
    else:
        axis=np.array([[1,0,0],[0,0,1],[0,-1,0]],'f')
        scale=.09
    def add_acc(a,t,position=False):
        dt={np.dtype('<f4'):5126,np.dtype('<u2'):5123,np.dtype('<u4'):5125}
        assert np.isfinite(a).all()
        view=add(a.tobytes(),34963 if t=='SCALAR' else 34962)
        acc={'bufferView':view,'componentType':dt[a.dtype],'count':len(a),'type':t}
        if position:acc.update({'min':a.min(axis=0).tolist(),'max':a.max(axis=0).tolist()})
        doc['accessors'].append(acc);return len(doc['accessors'])-1
    batches={};j=0;skips=0
    for g,o,n,names in objs:
        tri=arr[j:j+n];j+=n
        # The BLEND sources keep their original Latin labels. Skip those
        # objects after atlas packing to preserve UVs on all other parts.
        if o.split('.')[0] in ('S - 1 2    A P', 'M-75', 'M 75', 'DK-12',
                               'RG-4', 'K - 9', 'F-3', 'P-8', 'RM-4'):
            print('Replaced factory code:', o, n)
            continue
        p=tri[:,:,:3];lo=p.min(axis=(0,1));hi=p.max(axis=(0,1));extent=hi-lo
        fn=np.cross(p[:,1]-p[:,0],p[:,2]-p[:,0])
        valid=np.linalg.norm(fn,axis=1)>2.e-10
        skips+=np.count_nonzero(~valid)
        face=unit(fn);which=np.argmax(abs(face),axis=1)
        for k,key in enumerate(names):
            for d in range(3):
                selection=(tri[:,0,6]==k)&valid&(which==d)
                if not np.any(selection):continue
                u,v=sorted([m for m in range(3) if m!=d],key=lambda m:-extent[m])
                x,y,w,h=tiles[key]
                coords=p[selection].reshape(-1,3)
                uv=(coords[:,[u,v]]-lo[[u,v]])*ppu
                slack=np.maximum(np.array([w,h])-padding*2-extent[[u,v]]*ppu,0)
                uv+=np.array([x,y])+padding+rng.uniform(.15,.85,2)*slack
                uv/=np.array([W,H])
                normals=tri[selection,:,3:6].reshape(-1,3)
                facen=np.repeat(face[selection],3,0)
                normals=unit(np.where((np.sum(normals*facen,axis=1)>.05)[:,None],normals,facen))
                U=np.eye(3,dtype=np.float32)[u]
                D=np.eye(3,dtype=np.float32)[d]
                along=U-D*(facen[:,u:u+1]/facen[:,d:d+1])
                t=unit(along-normals*np.sum(normals*along,axis=1,keepdims=True))
                assert np.min(np.linalg.norm(t,axis=1))>.9999, o
                sign=np.where(np.cross(normals,t)[:,v:v+1]<0,-1.,1.).astype('f')
                vtx=np.hstack([coords@axis.T*scale,normals@axis.T,t@axis.T,sign,uv]).astype('<f4')
                batches.setdefault((g,lights.index(key) if key in lights else 0),[]).append(vtx)

    total=0
    for i,g in enumerate(sorted(set(g for g,l in batches))):
        name=g
        mesh={'name':name,'primitives':[]}
        for l in range(len(lights)):
            if (g,l) not in batches:continue
            vs=np.vstack(batches[g,l])
            # Drop zero-area facets after float conversion, never decimate visible triangles.
            p=vs[:,:3].reshape(-1,3,3)
            ok=np.linalg.norm(np.cross(p[:,1]-p[:,0],p[:,2]-p[:,0]),axis=1)>1e-13
            skips+=np.count_nonzero(~ok)
            vs=vs.reshape(-1,3,12)[ok].reshape(-1,12)
            # Average tangents only for identical position, shading normal, UV and handedness.
            # Distinct normals and UV seams remain split.
            _,first,indices=np.unique(vs[:,[0,1,2,3,4,5,9,10,11]],axis=0,return_index=True,return_inverse=True)
            indices=indices.ravel()
            uniq=vs[first].copy()
            t_sum=np.zeros((len(uniq),3),dtype=np.float64)
            np.add.at(t_sum,indices,vs[:,6:9])
            nn=uniq[:,3:6]
            tangent=t_sum-nn*np.sum(t_sum*nn,axis=1,keepdims=True)
            uniq[:,6:9]=np.where(np.linalg.norm(tangent,axis=1,keepdims=True)>.0001,unit(tangent),uniq[:,6:9])
            assert np.isfinite(uniq).all() and np.max(np.abs(np.sum(uniq[:,3:6]*uniq[:,6:9],axis=1)))<1.e-4, name
            idx=indices.reshape(-1).astype('<u2' if len(uniq)<65535 else '<u4')
            at={k:add_acc(uniq[:,start:stop],typ,k=='POSITION') for k,start,stop,typ in [
             ('POSITION',0,3,'VEC3'),('NORMAL',3,6,'VEC3'),('TANGENT',6,10,'VEC4'),('TEXCOORD_0',10,12,'VEC2')]}
            mesh['primitives'].append({'attributes':at,'indices':add_acc(idx,'SCALAR'),'material':l})
            total+=len(idx)//3
        doc['nodes'][0]['children'].append(len(doc['nodes']))
        doc['nodes'].append({'name':name,'mesh':len(doc['meshes'])})
        doc['meshes'].append(mesh)
    doc['buffers']=[{'byteLength':len(buf)}]
    js=json.dumps(doc,ensure_ascii=True,separators=(',',':'),allow_nan=False).encode()
    js+=b' '*((-len(js))%4)
    with open(out/(item+'.glb'),'wb') as f:
        f.write(struct.pack('<4sII',b'glTF',2,28+len(buf)+len(js)))
        f.write(struct.pack('<I4s',len(js),b'JSON'));f.write(js)
        f.write(struct.pack('<I4s',len(buf),b'BIN\0'));f.write(buf)
    print('Exported',total,'triangles in',len(doc['meshes']),'groups. Degenerate triangles skipped:',skips)
