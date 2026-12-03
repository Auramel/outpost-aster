#!/usr/bin/env python3
import argparse
from array import array
from collections import defaultdict
from copy import deepcopy
import json
from math import sqrt
from pathlib import Path
import struct
import subprocess
from tempfile import TemporaryDirectory


SCALE = 0.55
HEAD_Y = 0.79
SOURCE_AXIS_Y = 1.429
SOURCE_PIVOT_Z = 0.65
FLASH_X = 0.263
MUZZLE_DEPTHS = {'': 2.928, '_r5': 3.027}
UV_TILES_PER_METER = 1.7
TEXTURED_MATERIALS = ('01', '02', '03', '04', '06', '09')
STOCK_KEYS = {
    'base': 'turret_base',
    'head': 'turret_head',
    'elevation': 'thresher_mount',
    'left': 'thresher_left',
    'right': 'thresher_right',
}
PORT_PARTS = ('Independent port cover.', 'Sleeve seat.')
BARREL_PARTS = ('Barrel exterior.', 'Barrel band.', 'Flat muzzle casing.',
                'Muzzle opening.', 'Muzzle dark insert.', 'Segmented exterior ring.')


def read_glb(path):
    raw = path.read_bytes()
    signature, version, length = struct.unpack_from('<4sII', raw)
    if signature != b'glTF' or version != 2 or length != len(raw):
        raise ValueError(f'Unsupported GLB: {path}')
    json_size = struct.unpack_from('<I', raw, 12)[0]
    return json.loads(raw[20:20 + json_size]), raw[28 + json_size:]


def read_accessor(document, binary, index):
    accessor = document['accessors'][index]
    view = document['bufferViews'][accessor['bufferView']]
    component = {5126: 'f', 5125: 'I', 5123: 'H', 5121: 'B'}[accessor['componentType']]
    count = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}[accessor['type']]
    layout = struct.Struct('<' + component * count)
    start = view.get('byteOffset', 0) + accessor.get('byteOffset', 0)
    stride = view.get('byteStride', layout.size)
    return [layout.unpack_from(binary, start + stride * i) for i in range(accessor['count'])]


def group_for(node_name):
    parts = node_name.split('.')
    if parts[0] == 'up':
        _, branch, rank, detail, *side = parts
        if branch == 'stability':
            target = 'base'
        elif branch == 'damage' and rank in ('1', '3'):
            target = 'elevation'
        elif branch == 'damage':
            target = 'left' if side[0] == 'R' else 'right'
        else:
            target = 'head'
        return f'up_{branch}_{rank}_{target}', target

    detail = node_name.removeprefix('fixed.')
    target = 'head'
    if detail.startswith(BARREL_PARTS):
        target = 'left' if parts[2] == 'R' else 'right'
    elif detail.startswith(PORT_PARTS):
        target = 'elevation'
    elif detail.startswith(('Plinth core', 'Foundation armor sector', 'Sector inspection bolt',
                            'Lower circumferential seam', 'Bottom structural collar',
                            'Recessed ring core', 'Inner ring supports', 'Main angled raceway',
                            'Upper ring seam', 'Upper collar core', 'Vertical upper collar blocks',
                            'Head seat', 'Base recessed position lamp', 'Amber position lamp')):
        target = 'base'
    return STOCK_KEYS[target], target


def rotate(vertex, rotation):
    x, y, z = vertex
    qx, qy, qz, qw = rotation
    vx = 2 * (qy * z - qz * y)
    vy = 2 * (qz * x - qx * z)
    vz = 2 * (qx * y - qy * x)
    return (x + qw * vx + qy * vz - qz * vy,
            y + qw * vy + qz * vx - qx * vz,
            z + qw * vz + qx * vy - qy * vx)


def to_group_position(position, rotation, translation, target):
    x, y, z = (value + delta for value, delta in zip(rotate(position, rotation), translation))
    if target != 'base':
        y -= SOURCE_AXIS_Y
    if target in ('elevation', 'left', 'right'):
        z -= SOURCE_PIVOT_Z
    return -x * SCALE, y * SCALE, -z * SCALE


def to_game_normal(normal, rotation):
    x, y, z = rotate(normal, rotation)
    return -x, y, -z


def subtract(a, b):
    return tuple(x - y for x, y in zip(a, b))


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


# One box projection per triangle. Split vertices at projection seams to retain smooth source normals.
PROJECTIONS = (
    ((0, 0, 1), (0, 1, 0)),
    ((1, 0, 0), (0, 0, 1)),
    ((1, 0, 0), (0, 1, 0)),
)


def pack_mesh(document, binary, grouped_meshes):
    slots = {}
    positions, normals, uvs, tangents, indices = [], [], [], [], []
    for node, primitive, target in grouped_meshes:
        attrs = primitive['attributes']
        rotation = node.get('rotation', (0, 0, 0, 1))
        translation = node.get('translation', (0, 0, 0))
        source_positions = [to_group_position(p, rotation, translation, target)
                            for p in read_accessor(document, binary, attrs['POSITION'])]
        source_normals = [to_game_normal(n, rotation)
                          for n in read_accessor(document, binary, attrs['NORMAL'])]
        source_indices = read_accessor(document, binary, primitive['indices'])
        slots.clear()
        for face_offset in range(0, len(source_indices), 3):
            face = [entry[0] for entry in source_indices[face_offset:face_offset + 3]]
            a, b, c = (source_positions[i] for i in face)
            face_normal = cross(subtract(b, a), subtract(c, a))
            plane = max(range(3), key=lambda axis: abs(face_normal[axis]))
            u_axis, v_axis = PROJECTIONS[plane]
            for i in face:
                key = (i, plane)
                if key not in slots:
                    position, normal = source_positions[i], source_normals[i]
                    projected_u = tuple(u - dot(u_axis, normal) * n for u, n in zip(u_axis, normal))
                    length = sqrt(dot(projected_u, projected_u))
                    if length < 1e-6:
                        projected_u = cross(v_axis, normal)
                        length = sqrt(dot(projected_u, projected_u))
                    tangent = tuple(value / length for value in projected_u)
                    sign = 1 if dot(cross(normal, tangent), v_axis) >= 0 else -1
                    slots[key] = len(positions) // 3
                    positions.extend(position)
                    normals.extend(normal)
                    uvs.extend((dot(position, u_axis) * UV_TILES_PER_METER,
                                dot(position, v_axis) * UV_TILES_PER_METER))
                    tangents.extend((*tangent, sign))
                indices.append(slots[key])
    return positions, normals, uvs, tangents, indices


class Export:
    def __init__(self):
        self.binary = bytearray()
        self.doc = {
            'asset': {'version': '2.0', 'generator': 'Outpost Aster T-1 v2 export'},
            'scene': 0,
            'scenes': [{'nodes': []}],
            'nodes': [],
            'materials': [],
            'meshes': [],
            'accessors': [],
            'bufferViews': [],
        }

    def buffer_view(self, payload, target=None):
        self.binary.extend(b'\x00' * (-len(self.binary) % 4))
        view = {'buffer': 0, 'byteOffset': len(self.binary), 'byteLength': len(payload)}
        if target is not None:
            view['target'] = target
        self.binary.extend(payload)
        self.doc['bufferViews'].append(view)
        return len(self.doc['bufferViews']) - 1

    def accessor(self, values, shape, component='f', index=False, bounds=False):
        width = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}[shape]
        view = self.buffer_view(array(component, values).tobytes(), 34963 if index else 34962)
        accessor = {'bufferView': view, 'componentType': {'f': 5126, 'H': 5123, 'I': 5125}[component],
                    'count': len(values) // width, 'type': shape}
        if bounds:
            accessor['min'] = [min(values[i::width]) for i in range(width)]
            accessor['max'] = [max(values[i::width]) for i in range(width)]
        self.doc['accessors'].append(accessor)
        return len(self.doc['accessors']) - 1

    def primitive(self, source, binary, material, grouped_meshes):
        positions, normals, uvs, tangents, indices = pack_mesh(source, binary, grouped_meshes)
        return {
            'attributes': {'POSITION': self.accessor(positions, 'VEC3', bounds=True),
                           'NORMAL': self.accessor(normals, 'VEC3'),
                           'TEXCOORD_0': self.accessor(uvs, 'VEC2'),
                           'TANGENT': self.accessor(tangents, 'VEC4')},
            'indices': self.accessor(indices, 'SCALAR', 'H' if max(indices) <= 65535 else 'I', index=True),
            'material': material,
        }

    def add_mesh(self, name, primitives, target):
        mesh_id = len(self.doc['meshes'])
        self.doc['meshes'].append({'name': name, 'primitives': primitives})
        node = {'name': name, 'mesh': mesh_id}
        if target != 'base':
            node['translation'] = [0, HEAD_Y, 0 if target == 'head' else -SOURCE_PIVOT_Z * SCALE]
        self.add_node(node)

    def add_node(self, node):
        self.doc['scenes'][0]['nodes'].append(len(self.doc['nodes']))
        self.doc['nodes'].append(node)

    def save(self, path):
        self.binary.extend(b'\x00' * (-len(self.binary) % 4))
        self.doc['buffers'] = [{'byteLength': len(self.binary)}]
        json_data = json.dumps(self.doc, ensure_ascii=False, separators=(',', ':')).encode()
        json_data += b' ' * (-len(json_data) % 4)
        header = struct.pack('<4sIIII', b'glTF', 2, 28 + len(json_data) + len(self.binary),
                             len(json_data), 0x4E4F534A)
        path.write_bytes(header + json_data + struct.pack('<I4s', len(self.binary), b'BIN\x00') + self.binary)


def finish_map(source, kind, work):
    bitmap = work / f'{kind}.bmp'
    jpeg = work / f'{kind}.jpg'
    subprocess.run(['sips', '-Z', '1024', '-s', 'format', 'bmp', source, '--out', bitmap],
                   check=True, stdout=subprocess.DEVNULL)
    payload = bytearray(bitmap.read_bytes())
    start = struct.unpack_from('<I', payload, 10)[0]
    width, height, _, bits, compression = struct.unpack_from('<iiHHI', payload, 18)
    if bits != 24 or compression != 0:
        raise ValueError(f'Unexpected BMP format: {bitmap}')
    stride = (width * 3 + 3) & ~3
    for y in range(abs(height)):
        for x in range(width):
            offset = start + stride * y + x * 3
            b, g, r = payload[offset:offset + 3]
            if kind == 'albedo':
                luma = (19 * b + 183 * g + 54 * r) / 256
                neutral = min(255, max(180, round(237 + (luma - 115) * 0.55)))
                payload[offset:offset + 3] = bytes((neutral, neutral, neutral))
            else:
                # Preserve the source AO and roughness detail while reserving metalness for the palette.
                payload[offset:offset + 3] = bytes((min(255, 242 + b), 54 + 4 * g // 5, r))
    bitmap.write_bytes(payload)
    subprocess.run(['sips', '-s', 'format', 'jpeg', '-s', 'formatOptions', '95', bitmap, '--out', jpeg],
                   check=True, stdout=subprocess.DEVNULL)
    return jpeg.read_bytes()


def apply_materials(export, document, directory):
    export.doc['materials'] = deepcopy(document['materials'])
    export.doc['extensionsUsed'] = document.get('extensionsUsed', [])
    if directory is None:
        return
    source = lambda kind: directory / f'blue_metal_plate_{kind}_2k.jpg'
    with TemporaryDirectory() as temporary:
        work = Path(temporary)
        textures = [finish_map(source('diff'), 'albedo', work), source('nor_gl').read_bytes(),
                    finish_map(source('arm'), 'orm', work)]
    export.doc['images'] = [{'bufferView': export.buffer_view(data), 'mimeType': 'image/jpeg', 'name': name}
                            for name, data in zip(('T1 metal color', 'T1 metal normal', 'T1 metal ORM'), textures)]
    export.doc['textures'] = [{'sampler': 0, 'source': index} for index in range(len(textures))]
    export.doc['samplers'] = [{'magFilter': 9729, 'minFilter': 9987, 'wrapS': 10497, 'wrapT': 10497}]
    for material in export.doc['materials']:
        if material['name'].split()[0] in TEXTURED_MATERIALS:
            material['pbrMetallicRoughness']['baseColorTexture'] = {'index': 0}
            material['pbrMetallicRoughness']['metallicRoughnessTexture'] = {'index': 2}
            material['normalTexture'] = {'index': 1, 'scale': 0.31}
            material['occlusionTexture'] = {'index': 2, 'strength': 0.45}


def main():
    parser = argparse.ArgumentParser(description='Bake the approved T-1 maximum GLB for Outpost Aster.')
    parser.add_argument('source', type=Path, help='Approved T1-max.glb')
    parser.add_argument('output', type=Path)
    parser.add_argument('--materials', type=Path, help='Directory containing the existing blue_metal_plate maps')
    args = parser.parse_args()
    source, binary = read_glb(args.source)
    groups = {}
    for node in source['nodes']:
        name, target = group_for(node['name'])
        materials = groups.setdefault((name, target), defaultdict(list))
        for primitive in source['meshes'][node['mesh']]['primitives']:
            materials[primitive['material']].append((node, primitive, target))

    export = Export()
    apply_materials(export, source, args.materials)
    for (name, target), by_material in groups.items():
        primitives = [export.primitive(source, binary, material, parts)
                      for material, parts in sorted(by_material.items())]
        export.add_mesh(name, primitives, target)
    for suffix, depth in MUZZLE_DEPTHS.items():
        for label, side in (('left', -1), ('right', 1)):
            export.add_node({'name': f'muzzle_{label}{suffix}',
                             'translation': [side * FLASH_X * SCALE, HEAD_Y, -depth * SCALE]})
    export.save(args.output)
    print(f'{len(source["nodes"])} source meshes -> {len(groups)} game meshes, '
          f'{sum(len(v) for v in groups.values())} material surfaces')


if __name__ == '__main__':
    main()
