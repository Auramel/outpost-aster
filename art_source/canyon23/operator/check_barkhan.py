"""Lightweight pattern check. Pass operator.glb as argv[1] after Blender export."""
from collections import Counter
import json
from math import isfinite
import struct
import sys

from barkhan import draft, span, cross


def patterns():
    count = 0
    links = set()
    for part in draft():
        links.add((part.group, part.joint))
        for mat, verts, faces, _ in part.islands:
            assert all(isfinite(q) for v in verts for q in v)
            if part.joint == 'Spine':
                assert all(y > -180 for x, y, z in verts)
            edges = Counter()
            for face in faces:
                count += len(face)-2
                for i, index in enumerate(face):
                    edges[face[i-1], index] += 1
                a = verts[face[0]]
                for i in range(1, len(face)-1):
                    normal = cross(span(verts[face[i]], a), span(verts[face[i+1]], a))
                    assert sum(x*x for x in normal) > 1e-10, (part.group, mat, face)
            assert all(n == 1 and edges[b, a] == 1 for (a, b), n in edges.items())
    for name in ('Helmet', 'Thermal', 'Balaclava', 'Seal'):
        assert (name, 'Head') in links
    for side in 'LR':
        for bone in ('Foot','Shin','Thigh'):
            assert ('Lowerbody', bone+side) in links
        assert ('ThighGuard', 'Thigh'+side) in links
        assert ('Rank3', 'Upper'+side) in links
        assert ('Rank4', 'Lower'+side) in links
    print('KZ-05 pattern triangles', count)


def gloves(doc, meshes, binary):
    # Read the actual exported accessors. Joining can silently remap vertex
    # groups, so checking Blender objects alone cannot certify the two hands.
    def rows(index):
        accessor = doc['accessors'][index]
        view = doc['bufferViews'][accessor['bufferView']]
        n = {'VEC2': 2, 'VEC4': 4}[accessor['type']]
        fmt = struct.Struct('<'+str(n)+{5121:'B', 5123:'H', 5126:'f'}[accessor['componentType']])
        offset = view.get('byteOffset', 0)+accessor.get('byteOffset', 0)
        step = view.get('byteStride', fmt.size)
        return [fmt.unpack_from(binary,offset+step*i) for i in range(accessor['count'])]

    joints = [doc['nodes'][i]['name'] for i in doc['skins'][0]['joints']]
    required = {'Hand','Lower','Thumb','TipThumb'}
    required.update(prefix+digit for prefix in ('','Pip','Tip')
                    for digit in ('Index','Middle','Ring','Little'))
    materials = [m['name'] for m in doc['materials']]
    glove = materials.index('KZ-05 technical glove')
    material = doc['materials'][glove]
    pbr = material['pbrMetallicRoughness']
    assert 'normalTexture' in material and 'metallicRoughnessTexture' in pbr and 'baseColorTexture' in pbr
    for part,side in [('Arms','R'), ('LeftSleeve','L')]:
        primitive, = [p for p in meshes[part]['primitives'] if p['material']==glove]
        attr = primitive['attributes']
        ids, weights, uv = [rows(attr[key]) for key in ('JOINTS_0','WEIGHTS_0','TEXCOORD_0')]
        assert len(ids) == len(weights) == len(uv)
        used = set()
        for ix,w,coords in zip(ids,weights,uv):
            assert min(w)>=0 and abs(sum(w)-1)<1e-4
            assert all(.01 < v < .99 and abs(v-.5)>.01 for v in coords), (part,coords)
            used.update(joints[i] for i,value in zip(ix,w) if value > .001)
        assert used == {key+side for key in required}, (part,used)
        print(part, len(ids), 'glove vertices and',len(used),'weighted joints')


def inspect(path):
    with open(path, 'rb') as stream:
        magic, version, _, size, kind = struct.unpack('<4sIII4s', stream.read(20))
        assert magic == b'glTF' and version == 2 and kind == b'JSON'
        doc = json.loads(stream.read(size))
        size,kind = struct.unpack('<I4s',stream.read(8))
        assert kind == b'BIN\0'
        binary = stream.read(size)
    meshes = {node['name']: doc['meshes'][node['mesh']] for node in doc['nodes'] if 'mesh' in node}
    names = {'Helmet', 'Cuirass', 'Lowerbody', 'Arms', 'LeftSleeve', 'LeftGuard',
             'Balaclava', 'Seal', 'Thermal', 'WristSeal', 'ThighGuard'}
    names.update(k+str(i) for k in ('Medical', 'Rank') for i in range(1, 6))
    assert names == set(meshes), names ^ set(meshes)
    assert len(doc['skins'][0]['joints']) == 43
    for name, mesh in meshes.items():
        for p in mesh['primitives']:
            assert {'POSITION', 'NORMAL', 'JOINTS_0', 'WEIGHTS_0', 'TEXCOORD_0'} <= p['attributes'].keys(), name
            if name in ('Cuirass', 'Rank1', 'Rank2', 'Rank5'):
                assert doc['accessors'][p['attributes']['POSITION']]['max'][2] < .18
    glass = [doc['materials'][p['material']] for p in meshes['Helmet']['primitives']
             if doc['materials'][p['material']]['name'] == 'smoke']
    assert glass and all(m.get('alphaMode', 'OPAQUE') == 'OPAQUE' for m in glass)
    gloves(doc, meshes, binary)
    print('KZ-05 GLB groups', len(meshes))


if __name__ == '__main__':
    patterns()
    if len(sys.argv) > 1:
        inspect(sys.argv[1])
