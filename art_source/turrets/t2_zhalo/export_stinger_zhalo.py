#!/usr/bin/env python3
import argparse
from collections import defaultdict
from math import atan2, hypot, sqrt
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 't1_v2'))
from export_thresher_v2 import Export, PROJECTIONS, UV_TILES_PER_METER, apply_materials
from export_thresher_v2 import cross, dot, read_accessor, read_glb, rotate, subtract


HEAD_Y = 0.97
MUZZLE_Y = 0.985
SOURCE_AXIS_Y = 1.303
SOURCE_MUZZLE_Z = 4.132
SCALE = 2.61 / SOURCE_MUZZLE_Z
DECK_OFFSET = MUZZLE_Y - SOURCE_AXIS_Y * SCALE
BASE_SKIRT_Y = 0.18
SLEEVE_BACK_Z = 0.16
SLEEVE_OVERLAP = 0.02
METAL_MATERIALS = ('01', '02', '03', '04')
BASE_PARTS = (
    'Low plinth inner shell', 'Yaw shaded gap', 'Yaw bearing edge', 'Cap platform',
    'Outer slope segment.', 'Raised radial brace.', 'Brace metal cap.', 'Radial brace bolt.',
    'Plinth recessed vent.', 'Plinth vent bar.', 'Bearing segmented trim.', 'Base service notch.',
    'Base status light.', 'Service loop carrier',
)
MOUNTING_STEPS = 'Heavy barrel mounting steps'
ELEVATION_PARTS = (MOUNTING_STEPS, 'Rear fitted barrel ring')
CARRIAGE_PARTS = (
    'Barrel broad root casing', 'Root casing fins.', 'Single exterior barrel',
    'Forward housing upper node', 'Thin middle strip', 'Ochre barrel end mark',
    'End cap outer rim', 'End cap shadow', 'Barrel upper plate',
)


def group_for(node_name):
    rule, *parts = node_name.split('.')
    if rule == 'fixed':
        detail = node_name.removeprefix('fixed.')
        if detail.startswith(BASE_PARTS):
            target = 'base'
        elif detail in ELEVATION_PARTS:
            target = 'elevation'
        elif detail.startswith(CARRIAGE_PARTS):
            target = 'carriage'
        else:
            target = 'head'
        return f'fixed_{target}', target

    branch, rank = parts[:2]
    if rule == 'rank' and branch == 'ap' and rank in ('0', '1'):
        return f'rank_ap_{rank}_magazine', 'magazine'
    if rule != 'up' or rank not in ('1', '2', '3', '4', '5'):
        raise ValueError(f'Unexpected Stinger visibility rule: {node_name}')
    target = {
        'base': 'base', 'penetration': 'head', 'damage': 'carriage', 'range': 'head',
        'ammo': 'head' if rank == '1' else 'magazine',
    }[branch]
    return f'up_{branch}_{rank}_{target}', target


def fit_vertex(position, normal, rotation, translation, target):
    x, y, z = (value + delta for value, delta in zip(rotate(position, rotation), translation))
    nx, ny, nz = rotate(normal, rotation)
    vertical_scale = SCALE
    deck_offset = DECK_OFFSET
    if target == 'base' and y < BASE_SKIRT_Y:
        vertical_scale += DECK_OFFSET / BASE_SKIRT_Y
        deck_offset = 0.0
    origin_y = 0.0 if target == 'base' else HEAD_Y
    position = (-x * SCALE, y * vertical_scale + deck_offset - origin_y, -z * SCALE)
    normal = (-nx / SCALE, ny / vertical_scale, -nz / SCALE)
    length = sqrt(dot(normal, normal))
    return position, tuple(value / length for value in normal)


def extend_sleeve(positions, normals, indices):
    # Carry the original rear profile back inside the hull to the stock elevation axis.
    rear_face_z = min(z for x, y, z in positions)
    profile = sorted({(x, y) for x, y, z in positions if z == rear_face_z},
                     key=lambda point: atan2(point[1] - SOURCE_AXIS_Y, point[0]))
    rear = len(positions)
    for z in (SLEEVE_BACK_Z, rear_face_z + SLEEVE_OVERLAP):
        for x, y in profile:
            dy = y - SOURCE_AXIS_Y
            radius = hypot(x, dy)
            positions.append((x, y, z))
            normals.append((x / radius, dy / radius, 0.0))
    width = len(profile)
    front = rear + width
    for index in range(width):
        following = (index + 1) % width
        indices.extend((rear + index, rear + following, front + index,
                        rear + following, front + following, front + index))
    cap = len(positions)
    for x, y in profile:
        positions.append((x, y, SLEEVE_BACK_Z))
        normals.append((0.0, 0.0, -1.0))
    for index in range(1, width - 1):
        indices.extend((cap, cap + index + 1, cap + index))


def pack_mesh(source, binary, parts, target, textured):
    positions, normals, uvs, tangents, indices = [], [], [], [], []
    for node, primitive in parts:
        attrs = primitive['attributes']
        rotation = node.get('rotation', (0, 0, 0, 1))
        translation = node.get('translation', (0, 0, 0))
        source_positions = read_accessor(source, binary, attrs['POSITION'])
        source_normals = read_accessor(source, binary, attrs['NORMAL'])
        source_indices = [entry[0] for entry in read_accessor(source, binary, primitive['indices'])]
        if node['name'] == f'fixed.{MOUNTING_STEPS}':
            extend_sleeve(source_positions, source_normals, source_indices)
        vertices = [fit_vertex(p, n, rotation, translation, target)
                    for p, n in zip(source_positions, source_normals)]
        if not textured:
            first = len(positions) // 3
            for position, normal in vertices:
                positions.extend(position)
                normals.extend(normal)
            indices.extend(first + entry for entry in source_indices)
            continue
        slots = {}
        for face_offset in range(0, len(source_indices), 3):
            face = source_indices[face_offset:face_offset + 3]
            a, b, c = (vertices[i][0] for i in face)
            face_normal = cross(subtract(b, a), subtract(c, a))
            plane = max(range(3), key=lambda axis: abs(face_normal[axis]))
            u_axis, v_axis = PROJECTIONS[plane]
            for i in face:
                key = (i, plane)
                if key not in slots:
                    position, normal = vertices[i]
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


def merge_surfaces(export, source, binary, by_material, target):
    primitives = []
    for material, parts in sorted(by_material.items()):
        pbr = export.doc['materials'][material]['pbrMetallicRoughness']
        textured = 'baseColorTexture' in pbr
        positions, normals, uvs, tangents, indices = pack_mesh(source, binary, parts, target, textured)
        attributes = {'POSITION': export.accessor(positions, 'VEC3', bounds=True),
                      'NORMAL': export.accessor(normals, 'VEC3')}
        if textured:
            attributes['TEXCOORD_0'] = export.accessor(uvs, 'VEC2')
            attributes['TANGENT'] = export.accessor(tangents, 'VEC4')
        primitives.append({
            'attributes': attributes,
            'indices': export.accessor(indices, 'SCALAR', 'H' if max(indices) <= 65535 else 'I', index=True),
            'material': material,
        })
    return primitives


def main():
    parser = argparse.ArgumentParser(description='Assemble the approved T-2 variants for Outpost Aster.')
    parser.add_argument('source', type=Path, help='Approved T2-variants.glb')
    parser.add_argument('output', type=Path)
    parser.add_argument('--materials', type=Path, help='Directory containing the existing blue_metal_plate maps')
    args = parser.parse_args()
    source, binary = read_glb(args.source)
    groups = {}
    for node in source['nodes']:
        if node.keys() - {'name', 'mesh', 'rotation', 'translation'}:
            raise ValueError(f'Unexpected source transform or hierarchy: {node["name"]}')
        name, target = group_for(node['name'])
        materials = groups.setdefault((name, target), defaultdict(list))
        for primitive in source['meshes'][node['mesh']]['primitives']:
            materials[primitive['material']].append((node, primitive))

    export = Export()
    export.doc['asset']['generator'] = 'Outpost Aster T-2 Zhalo export'
    apply_materials(export, source, args.materials)
    for index, material in enumerate(source['materials']):
        if material['name'].split()[0] not in METAL_MATERIALS:
            export.doc['materials'][index] = material
    for (name, target), by_material in groups.items():
        mesh_id = len(export.doc['meshes'])
        primitives = merge_surfaces(export, source, binary, by_material, target)
        export.doc['meshes'].append({'name': name, 'primitives': primitives})
        export.add_node({'name': name, 'mesh': mesh_id})
    export.save(args.output)
    print(f'{len(source["nodes"])} source meshes -> {len(groups)} game meshes, '
          f'{sum(len(v) for v in groups.values())} material surfaces')


if __name__ == '__main__':
    main()
