"""Shared surface library for the Aster viewmodels. Blender Python."""
import bpy, numpy as np, math, zlib, struct, os, tempfile, pathlib
# One finish for every model. Metal, mouldings, rubber, recesses and polished rims.
import sys
skin='black'
PALETTE=[
("Black enamel","303132",.57,.48),("Black oxide","2a2b2c",.69,.44),("Blued","292b2e",.76,.39),
("Steel","202123",.63,.40),("Edge","828480",.82,.33),("Rubber","17181a",.02,.71),
("Void","08090a",.08,.77),("Stock","292a2b",.12,.54),("Web","202122",.04,.69),
("Composite","242526",.09,.49),("Stamp","80705a",.56,.46),("Tab","af9c4a",.28,.56),
("Lens","1b383b",.66,.16),("Ink","bbbcb8",.31,.45),("Grip","262728",.0,.62),("Rim","444647",.70,.41)]
def lin(x): return (x/255/12.92 if x<11 else ((x/255+.055)/1.055)**2.4)
def colors(i):
    return [int(PALETTE[i][1][k:k+2],16) for k in (0,2,4)]
def flat(i):
    m=bpy.data.materials.new(PALETTE[i][0])
    m.diffuse_color=tuple(lin(x) for x in colors(i))+(1,)
    m.metallic=PALETTE[i][2];m.roughness=PALETTE[i][3]
    return m
def chunk(key,data):
    return struct.pack('>I',len(data))+key+data+struct.pack('>I',zlib.crc32(key+data)&0xffffffff)
def encode(a):
    rows=b''.join(b'\x00'+row.tobytes() for row in a[::-1])
    return b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>2I5B',a.shape[1],a.shape[0],8,2,0,0,0))+chunk(b'IDAT',zlib.compress(rows,4))+chunk(b'IEND',b'')
def fields(n=384):
    g=np.random.default_rng(26532)
    albedo=np.zeros((4*n,4*n,3),dtype=np.uint8)
    orm=np.empty_like(albedo);normal=np.empty_like(albedo)
    def noise(s,ratio=1):
        a,b=max(2,int(n/s)),max(2,int(n/s*ratio))
        base=g.normal(size=(a+1,b+1))
        x,y=np.meshgrid(np.arange(n)*b/n,np.arange(n)*a/n)
        ix,iy=x.astype(int),y.astype(int)
        fx,fy=x-ix,y-iy
        fx=fx*fx*(3-2*fx);fy=fy*fy*(3-2*fy)
        return (base[iy,ix]*(1-fx)+base[iy,ix+1]*fx)*(1-fy)+(base[iy+1,ix]*(1-fx)+base[iy+1,ix+1]*fx)*fy
    for i,(_,_,metal,rough) in enumerate(PALETTE):
        sy=slice(i//4*n,(i//4+1)*n);sx=slice(i%4*n,(i%4+1)*n)
        mid=noise(12);grain=g.normal(size=(n,n));cloud=noise(63)
        coating=noise(2.5) if i==14 else noise(5)
        pit=(g.random((n,n))>.997)*g.random((n,n))
        strength=(.25 if i in (6,12,13) else 1.07)
        micro=grain*2.5+coating*1.5+mid*1.7+cloud*2.8-pit*27
        if i in (0,1,2,3,7,9,15):
            yy,xx=np.mgrid[:n,:n]
            for j in range(78):
                x0,y0=g.integers(0,n,2)
                length=g.uniform(1,31)
                a=g.uniform(-.35,.35) if j%3 else g.random()*3.1416
                v=(yy-y0)*math.cos(a)-(xx-x0)*math.sin(a)
                u=(yy-y0)*math.sin(a)+(xx-x0)*math.cos(a)
                micro+=g.uniform(-20,59)*np.maximum(0,1-np.abs(v)/.62)*np.maximum(0,1-np.abs(u)/length)
        if metal>.55:micro+=noise(1,.035)*2.1
        if i==9:micro+=noise(19,2.4)*2
        if i==14:micro+=coating*4.85
        col=np.array(colors(i))+strength*micro[:,:,None]
        albedo[sy,sx]=np.clip(col,0,255).astype(np.uint8)
        orm[sy,sx,0]=255;orm[sy,sx,2]=int(255*metal)
        orm[sy,sx,1]=np.clip(255*rough+strength*(grain*7+mid*9+cloud*10),12,245).astype(np.uint8)
        h=strength*(grain*2.4+coating*(26 if i==14 else 3.8)-pit*24)
        gy,gx=np.gradient(h)
        normal[sy,sx,0]=np.clip(128-gx,1,254).astype(np.uint8)
        normal[sy,sx,1]=np.clip(128-gy,1,254).astype(np.uint8)
        normal[sy,sx,2]=np.sqrt(np.clip(127*127-gx*gx-gy*gy,0,127*127)).astype(np.uint8)+128
    return albedo,orm,normal
def make_finish(temp):
    m=bpy.data.materials.new('Aster_'+sys.argv[sys.argv.index('--')+1]+'_'+skin);m.use_nodes=True;m.use_backface_culling=True
    nd=m.node_tree.nodes;lk=m.node_tree.links;bs=nd.get("Principled BSDF")
    def add(t,x,y):
        v=nd.new(t);v.location=(x,y);return v
    temp=pathlib.Path(temp);temp.mkdir(parents=True,exist_ok=True)
    names=['BlackColor','BlackMR','BlackGrain']
    if not all((temp/(a+'.png')).exists() for a in names):
        for a,b in zip(names,fields()): (temp/(a+'.png')).write_bytes(encode(b))
    maps=[]
    for idx,a in enumerate(names):
        im=bpy.data.images.load(str(temp/(a+'.png')))
        if idx: im.colorspace_settings.name='Non-Color'
        im.pack()
        t=add('ShaderNodeTexImage',-930,450-idx*360);t.image=im
        maps.append(t.outputs[0])
    lk.new(maps[0],bs.inputs['Base Color'])
    sp=add('ShaderNodeSeparateColor',-500,35);lk.new(maps[1],sp.inputs[0])
    lk.new(sp.outputs[1],bs.inputs['Roughness']);lk.new(sp.outputs[2],bs.inputs['Metallic'])
    nm=add('ShaderNodeNormalMap',-500,-220);nm.inputs['Strength'].default_value=.73
    lk.new(maps[2],nm.inputs['Color']);lk.new(nm.outputs[0],bs.inputs['Normal'])
    return m
