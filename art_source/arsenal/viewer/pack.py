"""Build the portable viewer from the exported GLBs and transparent thumbnails.
Run blender -b --python-exit-code 1 -P viewer/pack.py
For live weapons, append -- /path/to/assets /path/to/output.html --rack
"""
from pathlib import Path
import tempfile
import struct
import gzip
import json
import zlib
import base64
import sys
import bpy
import numpy as np

HERE = Path(__file__).resolve().parent
ITEMS = [
    ('sniper', 'S-12 AP', 'Бронебойная винтовка'),
    ('launcher', 'RG-4', 'Гранатомёт'),
    ('lmg', 'M-75', 'Ручной пулемёт'),
    ('shotgun', 'DK-12', 'Помповый дробовик'),
    ('knife', 'K-9', 'Нож'),
    ('frag', 'F-3', 'Осколочная граната'),
    ('pulse', 'P-8', 'Импульсная граната'),
    ('repair', 'RM-4', 'Ремкомплект'),
]


def encode(data):
    return base64.b64encode(data).decode('ascii')


def thumbnail(path):
    if not path.exists():
        return ''
    image = bpy.data.images.load(str(path))
    ratio = 288 / max(image.size)
    image.scale(*(int(v*ratio) for v in image.size))
    with tempfile.TemporaryDirectory() as temp:
        dest = Path(temp)/'tile.png'
        image.filepath_raw = str(dest)
        image.file_format = 'PNG'
        image.save()
        bpy.data.images.remove(image)
        return 'data:image/png;base64,'+encode(dest.read_bytes())


def read_texture(data):
    # The exporter writes PNG predictor 1 and a single RGB8 IDAT chunk.
    w, h = struct.unpack_from('>II',data,16)
    assert data[37:41] == b'IDAT'
    size = struct.unpack_from('>I',data,33)[0]
    rows = np.frombuffer(zlib.decompress(data[41:41+size]),np.uint8).reshape((h,3*w+1))
    assert np.all(rows[:,0]==1)
    return np.cumsum(rows[:,1:].reshape(h,w,3),axis=1,dtype=np.uint8)


def glb(key,path):
    data = path.read_bytes()
    length = struct.unpack_from('<I',data,12)[0]
    doc = json.loads(data[20:20+length])
    body = memoryview(data)[28+length:]

    def buf(i):
        b = doc['bufferViews'][i]
        return body[b['byteOffset']:b['byteOffset']+b['byteLength']]

    def acc(i):
        a = doc['accessors'][i]
        dt = {5123:'<u2',5125:'<u4',5126:'<f4'}[a['componentType']]
        return np.frombuffer(buf(a['bufferView']),dt).reshape(a['count'],-1)

    base = read_texture(buf(doc['images'][0]['bufferView']))
    orm = read_texture(buf(doc['images'][2]['bufferView']))
    # Preserve the exported triangles and split normals. Substitute vertex
    # samples and a procedural fine grain for the full albedo/ORM/normal maps.
    coords, normals, finishes, indices = [], [], [], []
    offset = 0
    for part in doc['meshes']:
        for primitive in part['primitives']:
            a = primitive['attributes']
            p, n, uv = (acc(a[name]) for name in ['POSITION','NORMAL','TEXCOORD_0'])
            if key=='repair':
                p, n = (v[:,[2,1,0]] * [1,1,-1] for v in (p,n))
            coords.append(p)
            normals.append(n)
            x,y = np.floor(uv * [base.shape[1],base.shape[0]]).astype(int).T
            material = doc['materials'][primitive['material']]
            lit = 'emissiveFactor' in material
            # Reduce local variation at coarse triangles.
            def sample(tex):
                value = tex[y,x].astype(np.uint16)*2
                for a,b in [(-2,0),(2,0),(0,2),(0,-2)]:
                    value += tex[y+b,x+a]
                return ((value+3)//6).astype(np.uint8)
            finishes.append(np.column_stack((sample(base), sample(orm)[:,1:],
                                             np.full((len(p),1),255 if lit else 0,'u1'))))
            indices.append(acc(primitive['indices']).ravel().astype('<u4')+offset)
            offset += len(p)
    pos = np.concatenate(coords)
    center = (pos.max(0)+pos.min(0))*.5
    scale = np.ptp(pos,axis=0).max()*.5
    pos = (pos-center)/scale
    verts = np.zeros((offset,16),np.uint8)
    verts[:,:6] = np.round(pos*32767).astype('<i2',order='C').view('u1').reshape(-1,6)
    verts[:,6:9] = np.round(np.vstack(normals)*127).astype('i1').view('u1')
    verts[:,9:15] = np.vstack(finishes)
    tris = np.concatenate(indices)
    assert tris.max() < offset
    # Delta coding and lane separation shrink the viewer payload.
    increments = np.diff(tris,prepend=np.uint32(0)).astype('<u4')
    content = verts.T.tobytes() + increments.view('u1').reshape(-1,4).T.tobytes()
    packed = gzip.compress(content,compresslevel=5,mtime=0)
    print(key, len(verts), 'vertices,',len(tris)//3,'triangles,',len(packed),'bytes',flush=True)
    return dict(extent=np.max(np.abs(pos),axis=0).tolist(),verts=offset,indices=len(tris),
                data=encode(packed))


def main():
    args = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
    root = Path(args[0]).resolve() if args else HERE.parent/'export'
    output = Path(args[1]).resolve() if len(args)>1 else HERE/'Aster.html'
    cards=[]
    rack = '--rack' in args
    items = [('rifle', 'Астер-02', 'Автомат'), *ITEMS[:-1]] if rack else ITEMS
    for key,name,category in items:
        path = root/(key+'.glb')
        if rack:
            folder = root/'art'/'models'
            path = folder/'aster-02'/'carbine.glb' if key == 'rifle' else folder/'arsenal'/(key+'.glb')
        photo = root/'ui'/'armory'/(key+'.png') if rack else path.with_suffix('.png')
        if not path.exists() and '--preview' in args:
            continue
        cards.append(dict(key=key,title=name,type=category,thumb=thumbnail(photo),
                          **glb(key,path)))
    content=(HERE/'template.html').read_text(encoding='utf-8')
    content=content.replace('/*MODELS*/',json.dumps(cards,ensure_ascii=False,separators=(',',':')))
    output.write_text(content,encoding='utf-8')
    print(output,output.stat().st_size)


main()
