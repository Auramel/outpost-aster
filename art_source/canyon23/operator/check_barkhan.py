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
        assert ('ThighGuard', 'Thigh'+side) in links
        assert ('Rank3', 'Upper'+side) in links
        assert ('Rank4', 'Lower'+side) in links
    print('KZ-05 pattern triangles', count)


def inspect(path):
    with open(path, 'rb') as stream:
        magic, version, _, size, kind = struct.unpack('<4sIII4s', stream.read(20))
        assert magic == b'glTF' and version == 2 and kind == b'JSON'
        doc = json.loads(stream.read(size))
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
    print('KZ-05 GLB groups', len(meshes))


if __name__ == '__main__':
    patterns()
    if len(sys.argv) > 1:
        inspect(sys.argv[1])
