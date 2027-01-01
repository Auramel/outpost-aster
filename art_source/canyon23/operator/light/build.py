from info import *
from pathlib import Path
import copy,ctypes,sys,math,subprocess
from array import array
import geo,helmet,vest,scene,garment
from geo import smooth
from itertools import chain
from functools import lru_cache
name='Barkhan'
out=Path(name+'.glb')
glb=copy.deepcopy(g)
glb['asset']={'version':'2.0','generator':'Outpost Aster / KZ-05 Barkhan Light / forehead light'}
glb['accessors']=[];glb['bufferViews']=[];glb['materials']=[];glb['images']=[];glb['textures']=[]
bin=bytearray()
lib=ctypes.CDLL('./frames.dylib')
def view(buf,target=0):
    while len(bin)%4:bin.append(0)
    idx=len(glb['bufferViews'])
    item={'buffer':0,'byteOffset':len(bin),'byteLength':len(buf)}
    if target:item['target']=target
    glb['bufferViews'].append(item)
    bin.extend(buf)
    return idx
def accessor(a,dim,kind='',norm=False):
    key=len(glb['accessors'])
    obj={'bufferView':view(a.tobytes(),34963 if dim==1 else 34962 if dim!=16 else 0),'componentType':{'f':5126,'I':5125,'H':5123,'B':5121}[a.typecode],'type':{1:'SCALAR',2:'VEC2',3:'VEC3',4:'VEC4',16:'MAT4'}[dim],'count':len(a)//dim}
    if norm:obj['normalized']=True
    if kind=='POSITION':
        obj['min']=[min(a[i::dim]) for i in range(dim)];obj['max']=[max(a[i::dim]) for i in range(dim)]
    glb['accessors'].append(obj)
    return key
def raw(a):
    d=g['accessors'][a]
    v=g['bufferViews'][d['bufferView']];k=v.get('byteOffset',0)
    return array({5126:'f',5121:'B',5123:'H',5125:'I'}[d['componentType']],data[k:k+v['byteLength']].tobytes())
glb['skins'][0]['inverseBindMatrices']=accessor(raw(g['skins'][0]['inverseBindMatrices']),16)
@lru_cache(None)
def tex(name):
    if isinstance(name,int):
        src=g['images'][g['textures'][name]['source']]
        v=g['bufferViews'][src['bufferView']];k=v['byteOffset']
        buf=data[k:k+v['byteLength']];label=src['name']
    else:
        buf=Path(name+'.png').read_bytes();label='OA_Scout_'+name
    idx=len(glb['textures'])
    glb['images'].append({'bufferView':view(buf),'mimeType':'image/png','name':label})
    glb['textures'].append({'source':idx,'sampler':0})
    return idx
@lru_cache(None)
def mat(key):
    if isinstance(key,int) or key in ('steel','black','rubber','dark','visor'):
        if isinstance(key,str):key=next(i for i,x in enumerate(g['materials']) if x['name']==key)
        d=copy.deepcopy(g['materials'][key])
        for sub in [d,d['pbrMetallicRoughness']]:
            for k,v in sub.items():
                if k.endswith('Texture') and key!=16:v['index']=tex(v['index'])
        if key==16:
            d['pbrMetallicRoughness'].update(baseColorTexture={'index':tex('optic')},metallicFactor=.25,roughnessFactor=.19)
        if key==18:
            d['pbrMetallicRoughness'].update(baseColorFactor=[.009,.013,.017,1],roughnessFactor=.156,metallicFactor=.115)
        if key in [6,7,9,13,17]:d['pbrMetallicRoughness']['baseColorFactor']=[.72,.72,.69,1]
    else:
        d={'name':{'camo':'fatigue','web':'web'}.get(key,'OA_'+key),'doubleSided':True,'pbrMetallicRoughness':{}}
        pm=d['pbrMetallicRoughness']
        pm['metallicFactor']=0.;pm['roughnessFactor']=.82
        if key in ('shell','flank','veil'):
            d['name']={'shell':'sand','flank':'sand_dark','veil':'OA_shell_camo'}[key]
            pm.update(baseColorTexture={'index':tex('camo' if key=='veil' else 'shell')},roughnessFactor=1.,metallicFactor=0.,metallicRoughnessTexture={'index':tex('shell_orm')})
            pm['baseColorFactor']={'shell':[1,.99,.97,1],'flank':[.71,.69,.66,1],'veil':[1.,1.,1.,1]}[key]
            d['normalTexture']={'index':tex('shell_n'),'scale':.78}
        elif key=='camo':
            pm['baseColorTexture']={'index':tex(key)}
            pm['roughnessFactor']=1.
            pm['metallicRoughnessTexture']={'index':tex('fabric_orm')}
            d['occlusionTexture']={'index':tex('fabric_orm')}
            d['normalTexture']={'index':tex('fabric_n'),'scale':.89}
        elif key in ['web','edge','sandcloth','hook','thread']:
            pm['baseColorTexture']={'index':tex('web')}
            pm['baseColorFactor']={'web':[.71,.66,.59,1.],'edge':[.33,.29,.26,1.],'sandcloth':[1.,.93,.89,1.],'hook':[.4,.42,.33,1.],'thread':[1.,1.,1.,1.]}[key]
            d['normalTexture']={'index':tex('web_n'),'scale':.92}
        elif key=='polymer':
            pm.update(baseColorFactor=[.315,.239,.147,1.],roughnessFactor=.52,metallicFactor=.055)
            d['normalTexture']={'index':tex('web_n'),'scale':.095}
        else:raise KeyError(key)
    idx=len(glb['materials']);glb['materials'].append(d);return idx
colorblocks=[]
def surface(key,P,I,N,U,C,J,W):
    n=len(P)//3;recalc=N is None
    if recalc:N=array('f',[0])*(n*3)
    T=array('f',[0])*(n*4)
    assert len(U)==n*2 and len(C)==len(J)==len(W)==n*4, (key,n,len(U),len(C),len(J),len(W))
    count=lib.frames(n,len(I)//3,*[ctypes.c_void_p(a.buffer_info()[0]) for a in [P,U,I,N,T]],int(recalc))
    del I[3*count:]
    if n<=65535:I=array('H',I)
    att={name:accessor(a,x,name,name=='COLOR_0') for name,a,x in [('POSITION',P,3),('NORMAL',N,3),('TANGENT',T,4),('TEXCOORD_0',U,2),('COLOR_0',C,4),('JOINTS_0',J,4),('WEIGHTS_0',W,4)]}
    colorblocks.append((glb['bufferViews'][glb['accessors'][att['COLOR_0']]['bufferView']]['byteOffset'],n))
    return {'attributes':att,'indices':accessor(I,1),'material':mat(key)}
def original(index,p):
    key=p['material'];a=p['attributes']
    P,N,U,J,W=[raw(a[x]) for x in ('POSITION','NORMAL','TEXCOORD_0','JOINTS_0','WEIGHTS_0')]
    J=array('B',J);idx=array('I',raw(p['indices']))
    col=raw(a['COLOR_0']) if 'COLOR_0' in a else [65535]*(len(J))
    C=array('B',(min(255,round(255*(.56+.44*i/65535))) for i in col))
    if index==4:
        from lower import leaf_ids, fit as skin_fit
        remove=leaf_ids(P,idx,g["materials"][key]["name"])
        if remove:
            keep=[k for k in range(len(P)//3) if k not in remove]; remap={k:i for i,k in enumerate(keep)}
            def compact(a,dim):return array(a.typecode,chain.from_iterable(a[dim*k:dim*k+dim] for k in keep))
            P,N,U,C,J,W=[compact(a,d) for a,d in [(P,3),(N,3),(U,2),(C,4),(J,4),(W,4)]]
            idx=array('I',(remap[j] for j in idx if j in remap))
    if key in (13,17):key=helmet.finish(key)
    if key in (0,1,5):
        U=array('f',(i*({0:1.04,1:1.38,5:1.9}[key]) for i in U))
        key={0:'camo',1:'sandcloth',5:'web'}[key]
    elif key in (8,12,14,15,16):key=g['materials'][key]['name']
    for k in range(0,len(P),3):
        x,y,z=P[k:k+3];s=1 if x>0 else -1
        if index==4:
            # Compact belt gear and hips. Feet, knee cap and ankle hinge unchanged.
            fx=1-.092*smooth(.635,.97,y)
            fz=1-.155*smooth(.70,1.025,y)
            P[k]=x*fx;P[k+2]=z*fz
            N[k]/=fx;N[k+2]/=fz
        elif index in (0,3) and y>1.031:
            # Leave the glove and roll bones intact. Reshape around the humeral axis.
            fit=smooth(1.034,1.153,y)*(1-smooth(1.151,1.219,y)+smooth(1.267,1.346,y))
            f=1-.121*fit;cx=.238+.203*(1.526-y)+.12*max(0,1.23-y)
            P[k]=x*f+s*cx*(1-f)-s*.008*smooth(1.267,1.33,y)*(1-smooth(1.40,1.56,y));P[k+2]=z*f
            N[k]/=f;N[k+2]/=f
    if index==4:
        skin_fit(key,P,N,J,W)
        garment.tailor_lower(key,P,idx,N)
    elif index in (0,3) and key!='KZ-05 technical glove':
        garment.deform(garment.sleeve,P,N)
        garment.armscye(P,J,W)
    return surface(key,P,idx,N,U,C,J,W)
def built(fn,save=False):
    geo.groups.clear()
    fn()
    for key,items in geo.groups.items():
        P=array('f');U=array('f');I=array('I');J=array('B');W=array('f')
        for pts,tri,uv,joints in items:
            base=len(P)//3
            P.extend(chain.from_iterable(pts));U.extend(chain.from_iterable(uv))
            I.extend(base+i for i in chain.from_iterable(tri))
            for j in joints:
                if isinstance(j,int):
                    J.extend([j,0,0,0]);W.extend([1.,0.,0.,0.]);continue
                pairs=sorted([(i,w) for i,w in j.items() if w>1e-6],key=lambda a:-a[1])[:4]
                pairs.extend([(0,0)]*(4-len(pairs)))
                den=sum(w for _,w in pairs)
                J.extend(i for i,w in pairs);W.extend(w/den for i,w in pairs)
        if fn==torso:
            for k in range(0,len(P),3):
                x,y,z=P[k:k+3];d=abs(x);s=1 if x>0 else -1
                side=.011*smooth(.145,.195,d)*(1-smooth(.210,.241,d))*(1-smooth(1.29,1.36,y))
                arm=(.0155-.008*smooth(1.374,1.492,y))*smooth(.245,.351,d)*smooth(1.19,1.32,y)*(1-smooth(1.494,1.59,y))
                P[k]-=s*(side+arm)
        if fn==torso:garment.deform(garment.shoulder,P,None)
        C=array('B',[255])*(len(P)//3*4)
        if save:yield key,P,I,U,C,J,W
        else:yield surface(key,P,I,None,U,C,J,W)
def head():
    # Keep one primitive per finish. All attached fittings use the skin's
    # actual Head joint. Keep authored normals on glass and side mechanisms.
    buckets={}
    def append(key,P,I,N,U,C,J,W):
        if key not in buckets:buckets[key]=[array(t) for t in 'fIffBBf']
        combined=buckets[key];base=len(combined[0])//3
        if N is None:
            n=len(P)//3;N=array('f',[0])*(n*3);T=array('f',[0])*(n*4)
            count=lib.frames(n,len(I)//3,*[ctypes.c_void_p(a.buffer_info()[0]) for a in [P,U,I,N,T]],1)
            del I[3*count:]
        # Remap unreferenced vertices left by invisible joining faces.
        ids=sorted(set(I))
        if len(ids)*3 !=len(P):
            refs={j:i for i,j in enumerate(ids)}
            I=array('I',(refs[j] for j in I))
            def keep(A,d):return array(A.typecode,chain.from_iterable(A[i*d:i*d+d] for i in ids))
            P,N,U,C,J,W=[keep(a,d) for a,d in [(P,3),(N,3),(U,2),(C,4),(J,4),(W,4)]]
        for target,src in zip(combined,[P,(base+i for i in I),N,U,C,J,W]):target.extend(src)
    for p in g['meshes'][2]['primitives']:
        a=p['attributes']
        P,N,U,J,W=[raw(a[x]) for x in ('POSITION','NORMAL','TEXCOORD_0','JOINTS_0','WEIGHTS_0')]
        col=raw(a['COLOR_0'])
        C=array('B',(min(255,round(255*(.78+.22*i/65535))) for i in col))
        helmet.partition(p['material'],P,array('I',raw(p['indices'])),N,U,C,array('B',J),W,append)
    rng=vest.rng.getstate()
    for key,P,I,U,C,J,W in built(helmet.build,True):
        helmet.refit(P)
        append(helmet.finish(key),P,I,None,U,C,J,W)
    vest.rng.setstate(rng)
    for key,bufs in buckets.items():
        if key=='rubber':garment.deform(garment.gaiter,bufs[0],bufs[2])
        yield surface(key,*bufs)
def torso():
    vest.build()
for i,m in enumerate(glb['meshes']):
    if i in (0,3,4):pp=[original(i,p) for p in g['meshes'][i]['primitives']]
    elif i==2:pp=list(head())
    else:pp=list(built(torso))
    if i==4:pp.extend(built(vest.pelvic))
    m['primitives']=pp
    print(m['name'],sum(glb['accessors'][p['indices']]['count']//3 for p in pp),flush=True)
def write():
    while len(bin)%4:bin.append(0)
    glb['buffers']=[{'byteLength':len(bin)}]
    j=json.dumps(glb,separators=(',',':'),allow_nan=False).encode()
    j+=b' '*((-len(j))%4)
    out.write_bytes(struct.pack('<4s4I',b'glTF',2,len(j)+len(bin)+28,len(j),0x4e4f534a)+j+struct.pack('<2I',len(bin),0x004e4942)+bin)
write()
dst=name+'.bin'
scene.dump(out,dst)
if '--ao' in sys.argv:
    ao=name+'.ao'
    subprocess.run(['./ao',dst,ao],check=True)
    values=array('f',Path(ao).read_bytes())
    assert len(values)==sum(n for _,n in colorblocks)
    it=iter(values)
    for k,n in colorblocks:
        for i in range(k,k+4*n,4):
            value=next(it)
            assert math.isfinite(value)
            c=round(bin[i]*(.33+.67*min(1.,max(value,0.))))
            bin[i:i+3]=bytes([c]*3)
    write();scene.dump(out,dst)
print(out,out.stat().st_size)
