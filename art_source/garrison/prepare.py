"""Pack full-detail skinned NPCs by material. No baking, mesh simplification or image conversion."""
from array import array
from collections import defaultdict
from copy import deepcopy
from hashlib import sha256
import json
from pathlib import Path
import struct
import sys

HERE = Path(__file__).resolve().parent
MODELS = HERE.parents[1] / 'assets/art/models/canyon23'
OUTPUT = MODELS / 'garrison'
SOURCE = MODELS / 'operator/operator.glb'


def read(path):
    with path.open('rb') as src:
        magic, version, length, size, kind = struct.unpack('<4sIII4s', src.read(20))
        assert (magic, version, length, kind) == (b'glTF', 2, path.stat().st_size, b'JSON')
        doc = json.loads(src.read(size))
        size, kind = struct.unpack('<I4s', src.read(8))
        data = src.read()
        assert kind == b'BIN\0' and size == len(data)
        return doc, memoryview(data)


def view(doc, data, index):
    buf = doc['bufferViews'][index]
    assert buf['buffer'] == 0 and 'byteStride' not in buf
    start = buf.get('byteOffset', 0)
    return data[start:start + buf['byteLength']]


def collect(doc, data, index):
    acc = doc['accessors'][index]
    assert not acc.get('byteOffset') and 'sparse' not in acc
    return view(doc, data, acc['bufferView'])


def pack(path, rig, bind, check):
    src, data = read(path)
    out = deepcopy(src)
    # The five original mesh nodes are untransformed siblings bound to one skeleton.
    assert src['skins'] == rig['skins'] and src['nodes'] == rig['nodes']
    assert collect(src, data, 0) == bind and len(src['skins'][0]['joints']) == 59
    assert src['scenes'] == [{'name': 'Scene', 'nodes': [64]}]
    assert len(src['meshes']) == 5 and not src.get('animations')
    for image in out['images']:
        filename = 'operator_' + image['name'] + '.png'
        assert (SOURCE.parent / filename).read_bytes() == view(src, data, image.pop('bufferView'))
        image['uri'] = '../operator/' + filename
    out['nodes'] = src['nodes'][:59] + [dict(mesh=0, name='Uniform', skin=0),
                                      dict(name='Operator', children=[59, 58])]
    out['scenes'][0]['nodes'] = [60]
    out['accessors'], out['bufferViews'] = [], []
    binary = bytearray()

    def append(parts, accessor, target=None):
        first = len(binary)
        for block in parts:
            binary.extend(block)
        descriptor = dict(buffer=0, byteOffset=first, byteLength=len(binary) - first)
        if target:
            descriptor['target'] = target
        binary.extend(b'\0' * (-len(binary) % 4))
        index = len(out['accessors'])
        out['bufferViews'].append(descriptor)
        out['accessors'].append(dict(accessor, bufferView=index))
        return index

    append([bind], src['accessors'][0])
    groups = defaultdict(list)
    for mesh in src['meshes']:
        for part in mesh['primitives']:
            assert part.get('mode', 4) == 4 and 'targets' not in part
            groups[part['material']].append(part)
    surfaces = []
    triangles = 0
    for material, group in groups.items():
        attributes = {}
        for name in group[0]['attributes']:
            ids = [part['attributes'][name] for part in group]
            rows = [src['accessors'][i] for i in ids]
            layout = {key: value for key, value in rows[0].items() if key not in
                      ('bufferView', 'count', 'min', 'max')}
            assert all(all(row[k] == v for k, v in layout.items()) for row in rows)
            layout['count'] = sum(row['count'] for row in rows)
            if name == 'POSITION':
                for key, fn in (('min', min), ('max', max)):
                    layout[key] = list(map(fn, zip(*(r[key] for r in rows))))
            attributes[name] = append((collect(src, data, i) for i in ids), layout, 34962)
        indices = array('I')
        first = 0
        for part in group:
            acc = src['accessors'][part['indices']]
            kind = {5123: 'H', 5125: 'I'}[acc['componentType']]
            raw = collect(src, data, part['indices']).cast(kind)
            count = src['accessors'][part['attributes']['POSITION']]['count']
            assert len(raw) == acc['count'] and max(raw) < count and len(raw) % 3 == 0
            indices.extend(i + first for i in raw)
            first += count
        triangles += len(indices) // 3
        idx = append([indices.tobytes()], dict(componentType=5125, type='SCALAR', count=len(indices)), 34963)
        surfaces.append(dict(attributes=attributes, indices=idx, material=material))

    out['meshes'] = [dict(name='Uniform', primitives=surfaces)]
    out['buffers'] = [dict(byteLength=len(binary))]
    header = json.dumps(out, separators=(',', ':')).encode()
    header += b' ' * (-len(header) % 4)
    packed = (struct.pack('<4sIII4s', b'glTF', 2, 28 + len(header) + len(binary), len(header), b'JSON')
              + header + struct.pack('<I4s', len(binary), b'BIN\0') + binary)
    dest = OUTPUT / path.name
    if check:
        assert dest.read_bytes() == packed, dest
    else:
        dest.write_bytes(packed)
    print(path.name, sum(map(len, groups.values())), '->', len(surfaces), 'surfaces,', triangles, 'triangles')


if __name__ == '__main__':
    assert sys.byteorder == 'little' and array('I').itemsize == 4
    assert sys.argv[1:] in ([], ['--check'])
    paths = [SOURCE]
    for line in (HERE / 'MODELS.sha256').read_text().splitlines():
        digest, filename = line.split()
        path = HERE / filename
        assert sha256(path.read_bytes()).hexdigest() == digest
        paths.append(path)
    rig, source_data = read(SOURCE)
    bind_pose = bytes(collect(rig, source_data, 0))
    del source_data
    OUTPUT.mkdir(exist_ok=True)
    for path in paths:
        pack(path, rig, bind_pose, '--check' in sys.argv)
