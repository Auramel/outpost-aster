"""Lightweight pattern check. Pass operator.glb as argv[1] after Blender export."""
from collections import Counter
import json
from math import dist, isfinite
import struct
import sys

from barkhan import draft, span, cross
from fitting import arm_point, cap, elbow, kneecap


def patterns():
    count = 0
    links = set()
    for part in draft():
        links.add((part.group, part.joint))
        for mat, verts, faces, _ in part.islands:
            assert all(isfinite(q) for v in verts for q in v)
            if part.group == 'Cuirass':
                assert all(y > -180 for x, y, z in verts)
            if getattr(part, 'fit', '') == 'cap':
                sign = 1 if part.joint.endswith('R') else -1
                for x,y,z in verts:
                    q = x*.001,y*.001,z*.001
                    weights = cap(*q)
                    assert min(weights) >= 0. and abs(sum(weights)-1.) < 1e-6
                    assert .125 < arm_point(q,sign)[0]*sign < .365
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
        for bone in ('Foot','Shin','Patella','Thigh'):
            assert ('Lowerbody', bone+side) in links
        assert ('Cuirass', 'Upper'+side) in links
        assert ('Cuirass', 'Scapula'+side) in links
        assert ('LeftSleeve' if side == 'L' else 'Arms', 'Lower'+side) in links
    assert ('Cuirass', 'Thorax') in links
    # The glove and the wrist move by one rigid translation. Both extensor
    # surfaces bear against their helper more than the inside of the fold.
    for sign in (-1, 1):
        a,b = (.422*sign,.032,1.010), (.398*sign,.074,.893)
        assert dist(arm_point(a,sign),(.377*sign,.032,.982)) < 1e-6
        assert abs(dist(a,b)-dist(arm_point(a,sign),arm_point(b,sign))) < 1e-6
    assert elbow(.338,-.062,1.263) > .9 > elbow(.338,.042,1.263)
    assert kneecap(.095,.578) > .9 > kneecap(-.021,.578)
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
    assert len(matrices) == len(joints) == len(set(joints)) == 59

    def anchor(name, parent, target):
        assert parents.get(name) == parent, (name,parents.get(name),parent)
        b = matrices[joints.index(name)]
        origin = [-sum(b[4*c+r]*b[12+r] for r in range(3)) for c in range(3)]
        assert all(abs(a-t)<1e-5 for a,t in zip(origin,target)), (name,origin)

    assert parents.get('Pelvis') not in joints
    anchor('Pelvis', parents.get('Pelvis'), (0,1,0))
    anchor('Spine', 'Pelvis', (0,1.105,0))
    anchor('Thorax', 'Spine', (0,1.220,0))
    anchor('Chest', 'Thorax', (0,1.335,0))
    anchor('Neck', 'Chest', (0,1.546,0))
    anchor('Atlas', 'Neck', (0,1.576,0))
    anchor('Head', 'Atlas', (0,1.598,0))
    for sign, side in [(-1,'L'), (1,'R')]:
        anchor('Clavicle'+side, 'Chest', (.038*sign,1.497,-.045))
        shoulder = (.238*sign,1.526,0)
        elbow = (.293*sign,1.235,.013)
        wrist = (.377*sign,.982,-.032)
        knee = (.146*sign,.578,-.033)
        anchor('Upper'+side, 'Clavicle'+side, shoulder)
        anchor('Scapula'+side, 'Clavicle'+side, shoulder)
        anchor('Lower'+side, 'Upper'+side, elbow)
        anchor('Elbow'+side, 'Upper'+side, elbow)
        anchor('ForearmRoll'+side, 'Lower'+side, tuple(.47*a+.53*b for a,b in zip(elbow,wrist)))
        anchor('Hand'+side, 'ForearmRoll'+side, wrist)

        # Reconstruct each knuckle relative to the unchanged glove frame.
        def digit(name,parent,x,y,z):
            anchor(name+side,parent+side, (sign*(.377+.000665*x-.0007468*y),
                                          .982-.001*z, -.032+.0007468*x+.000665*y))

        for finger,x,y,z,length,splay,bend in (
                ('Index',-34,3,95,93,-4,6), ('Middle',-11,1,99,101,-1,9),
                ('Ring',12,2,96,93,2,13), ('Little',33,5,89,76,5,16)):
            parent = 'Hand'
            for prefix,t in [('',0.),('Pip',.43),('Tip',.73)]:
                digit(prefix+finger,parent,x+splay*t,y+bend*t*t,z+length*t)
                parent = prefix+finger
        digit('Thumb','Hand',-31,9,36)
        digit('TipThumb','Thumb',-51,32,63)
        anchor('Thigh'+side, 'Pelvis', (.107*sign,1,0))
        anchor('Shin'+side, 'Thigh'+side, knee)
        anchor('Patella'+side, 'Thigh'+side, knee)
        anchor('Foot'+side, 'Shin'+side, (.1836*sign,.14,0))
        anchor('Toe'+side, 'Foot'+side, (.2067*sign,0,-.12766))

    # Require each joint to have real skin influence. The toe hinge, rotating
    # sleeve and collar must have a continuous transition to the parent.
    coverage, blends = set(), Counter()
    # Simulate a 30-degree heel raise around the sole hinge with the toe
    # planted. Catch missing tread weights and mirrored pivots on actual GLB.
    contact, support, rigid = Counter(), Counter(), Counter()
    # Two fitments share the same single lamp material. Only a centred
    # lens in the low-profile front pocket gets the extra bezel clearance.
    emitter, = [p for p in meshes['Helmet']['primitives']
                if doc['materials'][p['material']]['name'] == 'visor']
    lens = rows(emitter['attributes']['POSITION'])
    assert lens
    forehead = all(abs(x) < .010 and 1.808 < y < 1.828 and -.129 < z < -.120
                   for x,y,z in lens)
    if forehead:
        assert max(x for x,y,z in lens) > .009 and min(x for x,y,z in lens) < -.009
        assert all(joints[j[0]] == 'Head' and w[0] > .999 for j,w in zip(
            rows(emitter['attributes']['JOINTS_0']), rows(emitter['attributes']['WEIGHTS_0'])))
    for part,mesh in meshes.items():
        used = set()
        for p in mesh['primitives']:
            attr = p['attributes']
            ids, weights = [rows(attr[key]) for key in ('JOINTS_0','WEIGHTS_0')]
            assert len(ids) == len(weights) == doc['accessors'][attr['POSITION']]['count']
            positions = rows(attr['POSITION'])
            material = doc['materials'][p['material']]['name']
            if part == 'Helmet':
                # Allow the visor latch and flush keeper, with no projecting NVG pods.
                def within_shell(x,y,z):
                    bezel = (forehead and abs(x) < .027 and 1.804 < y < 1.836
                             and -.133 < z <= -.119)
                    return y < 1.88 and (bezel or ((y <= 1.799 or z > -.132)
                                                   and (y <= 1.82 or z > -.119)))
                assert all(within_shell(*v) for v in positions)
                if material == 'fatigue':
                    # The camouflaged shell spans both sides of the neck guard
                    # and leaves space above the soft collar.
                    assert min(y for x,y,z in positions) > 1.64
                    for sign in (-1, 1):
                        assert any(sign*x > .03 and y < 1.66 and z > .075
                                   for x,y,z in positions), 'lower nape'
                        assert any(sign*x > .055 and y > 1.79 and z > .075
                                   for x,y,z in positions), 'rear cowl'
                if material == 'smoke':
                    # One wraparound shield with a raised bridge and two lower wings.
                    bridge = [y for x,y,z in positions if abs(x) < .005]
                    assert bridge and 1.738 < min(bridge) < 1.743 and max(bridge) > 1.778
                    for sign in (-1, 1):
                        assert any(x*sign > .085 for x,y,z in positions)
                        assert any(x*sign > .043 and y < 1.723 for x,y,z in positions)
                if material == 'visor':
                    assert forehead or all(x < -.11 for x,y,z in positions), 'unexpected lamp position'
            for index,(ix,w) in enumerate(zip(ids,weights)):
                assert min(w)>=0 and abs(sum(w)-1)<1e-4
                active = [joints[i] for i,value in zip(ix,w) if value > .01]
                used.update(active)
                x,y,z = positions[index]
                side = 'R' if x > 0 else 'L'
                # At 120° flexion ordinary linear skinning loses half the
                # radius. Project the blended cross-section onto the bisector.
                if part in ('Arms','LeftSleeve') and abs(y-1.235)<.012 and z>.048:
                    hinge = 'Elbow'+side
                elif part == 'Lowerbody' and abs(y-.578)<.012 and z<-.089:
                    hinge = 'Patella'+side
                else:
                    hinge = None
                if hinge and material == 'fatigue':
                    projected = sum(t*(1. if joints[i]==hinge else .5) for i,t in zip(ix,w))
                    assert projected > .84, (hinge,projected)
                    support[hinge] += 1
                if part == 'Lowerbody':
                    if material in ('sand','sand_dark') and .49<y<.67:
                        assert active == ['Patella'+side] and max(w) > .999
                        rigid[side] += 1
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
            assert used == {'Head','Atlas','Neck'}, used
        if part == 'Cuirass':
            assert {'Pelvis','Spine','Thorax','Chest','Neck','ClavicleL','ClavicleR',
                    'ScapulaL','ScapulaR','UpperL','UpperR'} == used, used
        if part in ('Arms','LeftSleeve'):
            side = 'R' if part == 'Arms' else 'L'
            assert {'Scapula'+side,'Clavicle'+side,'Upper'+side,'Elbow'+side,'Lower'+side} <= used
        coverage.update(used)
    assert min(contact['L'],contact['R']) >= 16, contact
    assert coverage == set(joints), set(joints)-coverage
    for side in 'LR':
        assert rigid[side] >= 16, rigid
        assert min(support['Elbow'+side],support['Patella'+side]) >= 8, support
    for name in ('Spine','Thorax','Chest','Neck','Atlas','Head','ClavicleR','ClavicleL',
                 'ScapulaL','ScapulaR','ElbowL','ElbowR','PatellaL','PatellaR',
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
    helmet = {doc['materials'][p['material']]['name'] for p in meshes['Helmet']['primitives']}
    assert {'visor','fatigue','web','sand','sand_dark'} <= helmet, helmet
    glass = [doc['materials'][p['material']] for p in meshes['Helmet']['primitives']
             if doc['materials'][p['material']]['name'] == 'smoke']
    assert len(glass) == 1 and glass[0].get('alphaMode', 'OPAQUE') == 'OPAQUE'
    check_skin(doc, meshes, binary)
    print('KZ-05 GLB groups', len(meshes))


if __name__ == '__main__':
    patterns()
    if len(sys.argv) > 1:
        inspect(sys.argv[1])
