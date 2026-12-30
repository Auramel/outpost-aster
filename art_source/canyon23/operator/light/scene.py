"""Write an intermediate for the studio renderer from final GLB bytes."""
import json,struct,sys,os
from pathlib import Path
from array import array
def dump(src,out):
    f=Path(src).read_bytes()
    l,=struct.unpack_from('<I',f,12)
    g=json.loads(f[20:20+l]);data=memoryview(f)[28+l:]
    def blob(i):
        d=g['bufferViews'][i]; k=d.get('byteOffset',0)
        return data[k:k+d['byteLength']]
    def arr(i,dim):
        d=g['accessors'][i]; t={5126:'f',5125:'I',5123:'H',5121:'B'}[d['componentType']]
        return list(struct.iter_unpack('<'+str(dim)+t,blob(d['bufferView'])))
    prim=[p for m in g['meshes'] for p in m['primitives']]
    cache={}
    with open(out,'wb') as o:
        o.write(struct.pack('<I',len(prim)))
        for p in prim:
            a=p['attributes']
            material=g['materials'][p['material']]
            mat=material['pbrMetallicRoughness']
            def dump_map(t):
                if not t:return ''
                ix=g['textures'][t['index']]['source']
                path=str(Path(out).stem)+str(ix)+'.png'
                if path not in cache:
                    Path(path).write_bytes(blob(g['images'][ix]['bufferView']));cache[path]=1
                return path
            normal=material.get('normalTexture',{})
            path='|'.join([dump_map(mat.get('baseColorTexture')),dump_map(normal),
                           dump_map(mat.get('metallicRoughnessTexture')),str(normal.get('scale',1)),
                           str(int(material['name']=='visor'))])
            assert len(path.encode())<64
            q=arr(a['POSITION'],3); n=arr(a['NORMAL'],3);u=arr(a['TEXCOORD_0'],2)
            if 'COLOR_0' in a:
                typ=g['accessors'][a['COLOR_0']]
                k={5126:1,5123:65535,5121:255}[typ['componentType']]
                col=[c[0]/k for c in arr(a['COLOR_0'],int(typ['type'][-1]))]
            else:col=[1.]*len(q)
            tris=arr(p['indices'],3)
            o.write(struct.pack('<64s5fII',path.encode(),*mat.get('baseColorFactor',[1.,1.,1.])[:3],mat.get('roughnessFactor',1.),mat.get('metallicFactor',1.),len(q),len(tris)))
            pack=struct.Struct('<9f').pack
            o.write(b''.join(pack(*x,*y,*z,c) for x,y,z,c in zip(q,n,u,col)))
            o.write(array('I',(i for t in tris for i in t)).tobytes())
if __name__=='__main__':dump(*sys.argv[1:])
