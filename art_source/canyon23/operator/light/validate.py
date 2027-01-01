"""Structural and rig checks against the source GLB. Standard Python 3."""
import json,struct,sys,math
from pathlib import Path
from info import g as base, data as raw_base
def fetch(g,data,a):
    d=g['accessors'][a]
    v=g['bufferViews'][d['bufferView']];o=v['byteOffset']
    fmt='<'+{'VEC3':'3','VEC4':'4','SCALAR':'1','VEC2':'2','MAT4':'16'}[d['type']]+{5126:'f',5121:'B',5123:'H',5125:'I'}[d['componentType']]
    assert struct.calcsize(fmt)*d['count']==v['byteLength']
    return list(struct.iter_unpack(fmt,data[o:o+v['byteLength']]))
def check_flex(g,data):
    # Pure hinge rotations in bind space. This tests weights independently
    # of the camera, path following and the game's full IK solve.
    lower = g['meshes'][4]['primitives']
    assert len(lower)==20
    assert g['accessors'][lower[0]['attributes']['POSITION']]['count']==10277
    loops = lower[-1]['attributes']
    assert all(i[0]==0 for i in fetch(g,data,loops['JOINTS_0']))
    assert all(w[0]==1 for w in fetch(g,data,loops['WEIGHTS_0']))

    def limits(part,bones,hinge):
        a = part['attributes']
        p,j,w = [fetch(g,data,a[key]) for key in ('POSITION','JOINTS_0','WEIGHTS_0')]
        indices = [i for i, in fetch(g,data,part['indices'])]
        q = []
        for (x,y,z),ids,weights in zip(p,j,w):
            turn = sum(bones.get(i,1)*t for i,t in zip(ids,weights))
            v = hinge + turn*(complex(y,z)-hinge)
            q.append((x,v.real,v.imag))
        ratios = []
        for start in range(0,len(indices),3):
            a,b,c = indices[start:start+3]
            for i,k in ((a,b),(b,c),(c,a)):
                ratios.append(math.dist(q[i],q[k])/math.dist(p[i],p[k]))
        return min(ratios),max(ratios)

    def rotation(deg):
        return complex(math.cos(math.radians(deg)), math.sin(math.radians(deg)))
    for thigh in (49,54):
        hip = dict.fromkeys(range(thigh,thigh+5),rotation(100))
        knee = dict.fromkeys(range(thigh+2,thigh+5),rotation(-110))
        knee[thigh+1] = rotation(-55)
        samples = [(lower[0],knee,complex(.578,-.033)),(lower[0],hip,1.)]
        samples.extend((part,hip,1.) for part in lower[15:])
        for part,bones,pivot in samples:
            lo,hi = limits(part,bones,pivot)
            assert .25 < lo and hi < 2., (thigh,part['material'],lo,hi)
    print('KZ-05 knee, hip and apron weights OK')


def validate(path):
    f=Path(path).read_bytes()
    sig,version,size,ln,code=struct.unpack_from('<4sIIII',f)
    assert (sig,version,size,code)==(b'glTF',2,len(f),0x4e4f534a)
    g=json.loads(f[20:20+ln])
    data=memoryview(f)[ln+28:]
    assert struct.unpack_from('<II',f,20+ln)==(len(data),0x004e4942)
    assert g['nodes']==base['nodes'] and g['skins'][0]['joints']==base['skins'][0]['joints']
    assert fetch(g,data,g['skins'][0]['inverseBindMatrices'])==fetch(base,raw_base,base['skins'][0]['inverseBindMatrices'])
    assert len(g['meshes'])==5 and len(g['skins'])==1 and not any('uri' in i for i in g['images']+g['buffers'])
    for img in g['images']:
        v=g['bufferViews'][img['bufferView']];o=v['byteOffset']
        assert data[o:o+8]==b'\x89PNG\r\n\x1a\n'
    allj=set()
    V=T=0
    for i,mesh in enumerate(g['meshes']):
        for p in mesh['primitives']:
            a={k:fetch(g,data,v) for k,v in p['attributes'].items()}
            n=len(a['POSITION']);V+=n
            assert all(len(val)==n and all(math.isfinite(x) for line in val for x in line) for val in a.values())
            idx=[v[0] for v in fetch(g,data,p['indices'])]
            assert max(idx)<n and len(idx)%3==0
            T+=len(idx)//3
            for normal,tan,j,w in zip(a['NORMAL'],a['TANGENT'],a['JOINTS_0'],a['WEIGHTS_0']):
                assert abs(sum(x*x for x in normal)-1)<1e-4 and abs(sum(x*x for x in tan[:3])-1)<1e-4
                assert abs(sum(u*v for u,v in zip(normal,tan)))<.002 and abs(tan[3])==1
                assert min(w)>=0 and abs(sum(w)-1)<1e-5 and max(j)<59
                allj.update(k for k,t in zip(j,w) if t>.001)
            if g['materials'][p['material']]['name']=='KZ-05 technical glove':
                old=base['meshes'][i]['primitives'][2]['attributes']
                for z in ('POSITION','JOINTS_0','WEIGHTS_0','TEXCOORD_0'):
                    assert a[z]==fetch(base,raw_base,old[z])
    assert len(allj)==59
    gates=g['meshes'][2]['primitives']
    def surface(material):
        one,=[p for p in gates if g['materials'][p['material']]['name']==material]
        return one
    lamp=surface('visor')['attributes']
    lens=fetch(g,data,lamp['POSITION'])
    assert len(lens)==214 and all(abs(x)<.010 and 1.808<y<1.828 and -.129<z<-.120 for x,y,z in lens)
    assert all(abs((max(ax)+min(ax))*.5-t)<.00001 for ax,t in zip(zip(*lens),(0,1.818,-.124449)))
    assert all(j[0]==48 and w[0]==1 for j,w in zip(fetch(g,data,lamp['JOINTS_0']),fetch(g,data,lamp['WEIGHTS_0'])))
    current=surface('smoke')
    base_glass,=[p for p in base['meshes'][2]['primitives'] if base['materials'][p['material']]['name']=='smoke']
    for key in ('POSITION','JOINTS_0','WEIGHTS_0'):
        assert fetch(g,data,current['attributes'][key])==fetch(base,raw_base,base_glass['attributes'][key])
    assert fetch(g,data,current['indices'])==fetch(base,raw_base,base_glass['indices'])
    assert max(g['accessors'][p['attributes']['POSITION']]['max'][2] for p in g['meshes'][1]['primitives'])<.135
    check_flex(g,data)
    print('Central lamp seated on Head, original shield geometry, no pack.')
    print(Path(path).name,'OK',V,'vertices',T,'triangles',len(g['images']),'images',len(allj),'weighted joints')
for p in sys.argv[1:]:validate(p)
