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
            if part.joint in ('Spine', 'Chest'):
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
    assert {name for name, joint in links} == {'Helmet','Cuirass','Lowerbody','Arms','LeftSleeve'}
    assert ('Helmet', 'Head') in links
    for side in 'LR':
        for bone in ('Foot','Shin','Thigh'):
            assert ('Lowerbody', bone+side) in links
        assert ('Cuirass', 'Upper'+side) in links
        assert ('LeftSleeve' if side == 'L' else 'Arms', 'Lower'+side) in links
    print('KZ-05 pattern triangles', count)


def check_skin(doc, meshes, binary):
    # Read the actual exported accessors. Joining can silently remap vertex
    # groups, so checking Blender objects alone cannot certify the two hands.
    def rows(index):
        accessor = doc['accessors'][index]
        view = doc['bufferViews'][accessor['bufferView']]
        n = {'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}[accessor['type']]
        fmt = struct.Struct('<'+str(n)+{5121:'B', 5123:'H', 5126:'f'}[accessor['componentType']])
        offset = view.get('byteOffset', 0)+accessor.get('byteOffset', 0)
        step = view.get('byteStride', fmt.size)
        return [fmt.unpack_from(binary,offset+step*i) for i in range(accessor['count'])]

    joints = [doc['nodes'][i]['name'] for i in doc['skins'][0]['joints']]
    # Reconstruct the pivots from rigid inverse binds (column-major glTF).
    skin, = doc['skins']
    parents = {doc['nodes'][child]['name']: node['name'] for node in doc['nodes']
               for child in node.get('children', [])}
    matrices = rows(skin['inverseBindMatrices'])
    assert len(matrices) == len(joints) == len(set(joints)) == 51

    def anchor(name, parent, target):
        assert parents[name] == parent
        b = matrices[joints.index(name)]
        origin = [-sum(b[4*c+r]*b[12+r] for r in range(3)) for c in range(3)]
        assert all(abs(a-t)<1e-5 for a,t in zip(origin,target)), (name,origin)

    anchor('Spine', 'Pelvis', (0,1.105,0))
    anchor('Chest', 'Spine', (0,1.335,0))
    anchor('Neck', 'Chest', (0,1.546,0))
    anchor('Head', 'Neck', (0,1.598,0))
    for sign, side in [(-1,'L'), (1,'R')]:
        anchor('Clavicle'+side, 'Chest', (.038*sign,1.497,-.045))
        anchor('Upper'+side, 'Clavicle'+side, (.283*sign,1.526,0))
        anchor('Lower'+side, 'Upper'+side, (.338*sign,1.263,.013))
        anchor('ForearmRoll'+side, 'Lower'+side, (.38252*sign,1.12891,-.01085))
        anchor('Hand'+side, 'ForearmRoll'+side, (.422*sign,1.01,-.032))
        anchor('Toe'+side, 'Foot'+side, (.2067*sign,0,-.12766))

    # Require each joint to have real skin influence. The toe hinge, rotating
    # sleeve and collar must have a continuous transition to the parent.
    coverage, blends = set(), Counter()
    # Simulate a 30-degree heel raise around the sole hinge with the toe
    # planted. Catch missing tread weights and mirrored pivots on actual GLB.
    contact = Counter()
    for part,mesh in meshes.items():
        used = set()
        for p in mesh['primitives']:
            attr = p['attributes']
            ids, weights = [rows(attr[key]) for key in ('JOINTS_0','WEIGHTS_0')]
            assert len(ids) == len(weights) == doc['accessors'][attr['POSITION']]['count']
            if part == 'Helmet':
                # The forehead is clear above the visor. No NVG pods or bracket.
                positions = rows(attr['POSITION'])
                assert all(y < 1.88 and (y <= 1.792 or z > -.119) for x,y,z in positions)
                if doc['materials'][p['material']]['name'] == 'visor':
                    assert all(x < -.11 for x,y,z in positions), 'only left lamp emits'
            boot = rows(attr['POSITION']) if part == 'Lowerbody' else None
            for index,(ix,w) in enumerate(zip(ids,weights)):
                assert min(w)>=0 and abs(sum(w)-1)<1e-4
                active = [joints[i] for i,value in zip(ix,w) if value > .01]
                used.update(active)
                if boot:
                    x,y,z = boot[index]
                    if y < .02:
                        side,sign = ('R',1) if x>0 else ('L',-1)
                        assert set(active) <= {'Foot'+side, 'Toe'+side}
                        toe = sum(t for i,t in zip(ix,w) if joints[i] == 'Toe'+side)
                        span = .19*(sign*x-.2067)-.982*(z+.12766)
                        height = toe*y+(1.-toe)*(.8660254*y-.5*span)
                        assert height >= -.001, (side, height)
                        if toe > .999 and abs(height) <= .0001:
                            contact[side] += 1
                for key in active:
                    if parents.get(key) in active:
                        blends[key] += 1
        if part == 'Helmet':
            assert used == {'Head','Neck'}, used
        if part == 'Cuirass':
            assert {'Pelvis','Spine','Chest','Neck','ClavicleL','ClavicleR','UpperL','UpperR'} == used
        coverage.update(used)
    assert min(contact['L'],contact['R']) >= 16, contact
    assert coverage == set(joints), set(joints)-coverage
    for name in ('Spine','Chest','Neck','Head','ClavicleR','ClavicleL',
                 'ForearmRollL','ForearmRollR','ToeL','ToeR'):
        assert blends[name] >= 16, (name, blends[name])
    print('KZ-05 GLB weighted joints',len(coverage))

    required = {'Hand','ForearmRoll','Thumb','TipThumb'}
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
    names = {'Helmet', 'Cuirass', 'Lowerbody', 'Arms', 'LeftSleeve'}
    assert names == set(meshes), names ^ set(meshes)
    for name, mesh in meshes.items():
        for p in mesh['primitives']:
            assert {'POSITION', 'NORMAL', 'JOINTS_0', 'WEIGHTS_0', 'TEXCOORD_0'} <= p['attributes'].keys(), name
            if name == 'Cuirass':
                assert doc['accessors'][p['attributes']['POSITION']]['max'][2] < .18
    assert any(doc['materials'][p['material']]['name']=='visor'
               for p in meshes['Helmet']['primitives']), 'lamp lens'
    glass = [doc['materials'][p['material']] for p in meshes['Helmet']['primitives']
             if doc['materials'][p['material']]['name'] == 'smoke']
    assert glass and all(m.get('alphaMode', 'OPAQUE') == 'OPAQUE' for m in glass)
    check_skin(doc, meshes, binary)
    print('KZ-05 GLB groups', len(meshes))


if __name__ == '__main__':
    patterns()
    if len(sys.argv) > 1:
        inspect(sys.argv[1])
