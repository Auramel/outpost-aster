#!/usr/bin/env python3
import argparse
from collections import defaultdict
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 't1_v2'))
from export_thresher_v2 import Export, read_accessor, read_glb, rotate


SCALE = 0.43
HEAD_HEIGHT = 0.97
SOURCE_TRUNNION_Y = 1.36
SOURCE_TRUNNION_Z = -0.006
BASE_PARTS = (
    'Low armored plinth core', 'Turntable mechanical gap', 'Upper rotation raceway',
    'Head landing ring', 'Plinth inset armor segment', 'Integrated radial yoke',
    'Radial yoke fitting', 'Base external vent pocket', 'Base vent grille slat',
    'Rotation collar sloping block', 'Base front marker frame', 'Base front small amber marker',
)
HINGE_PARTS = (
    'Side hinge main body', 'External side hinge segments', 'Side hinge lower fork axle cover',
    'Visible lower fork body', 'Raised curved conduit', 'Conduit seat',
)
UPGRADE_TARGETS = {
    'pause': 'head', 'damage': 'carriage', 'range': 'head',
    'ammo': 'head', 'radius': 'base', 'salvo': 'carriage',
}
FRONT_RIM = 'fixed.Visible launch port rim.'


def group_for(node_name):
    rule, *parts = node_name.split('.')
    if rule == 'fixed':
        detail = parts[0]
        target = 'head'
        if detail in BASE_PARTS:
            target = 'base'
        elif len(parts) > 1 and parts[1] in ('L', 'R') and detail not in HINGE_PARTS:
            target = 'carriage'
        return f'fixed_{target}', target

    branch, rank, *_ = parts
    if rule == 'rank' and branch == 'cluster' and rank in ('0', '1'):
        return f'rank_cluster_{rank}_magazine', 'head'
    if rule != 'up' or branch not in UPGRADE_TARGETS or not 1 <= int(rank) <= (2 if branch == 'salvo' else 5):
        raise ValueError(f'Unexpected Bulba visibility rule: {node_name}')
    target = UPGRADE_TARGETS[branch]
    return f'up_{branch}_{rank}_{target}', target


def fit_position(position, rotation, translation, target):
    x, y, z = (value + delta for value, delta in zip(rotate(position, rotation), translation))
    if target == 'carriage':
        return -x * SCALE, (y - SOURCE_TRUNNION_Y) * SCALE, (SOURCE_TRUNNION_Z - z) * SCALE
    return -x * SCALE, y * SCALE - (HEAD_HEIGHT if target == 'head' else 0.0), -z * SCALE


def front_center(positions):
    front_z = min(point[2] for point in positions)
    rim = [point for point in positions if abs(point[2] - front_z) < 0.00001]
    x, y, _ = zip(*rim)
    return [(min(x) + max(x)) * 0.5, (min(y) + max(y)) * 0.5, front_z]


def muzzle_index(node_name):
    side, row, column = node_name.removeprefix(FRONT_RIM).split('.')
    # The game alternates sides and visits columns in ascending X, lower row first.
    cell = (3 if row == '1' else 0) + (1 - int(column))
    return 2 * cell + int(side == 'R')


def merge_surface(export, source, binary, parts, target, muzzle_tips):
    positions, normals, uvs, indices = [], [], [], []
    use_uv = any('TEXCOORD_0' in primitive['attributes'] for _, primitive in parts)
    for node, primitive in parts:
        attrs = primitive['attributes']
        rotation = node.get('rotation', (0, 0, 0, 1))
        translation = node.get('translation', (0, 0, 0))
        fitted = [fit_position(point, rotation, translation, target)
                  for point in read_accessor(source, binary, attrs['POSITION'])]
        if node['name'].startswith(FRONT_RIM):
            index = muzzle_index(node['name'])
            if index in muzzle_tips:
                raise ValueError(f'Duplicate Bulba launch port {index}')
            muzzle_tips[index] = front_center(fitted)

        first = len(positions) // 3
        for point in fitted:
            positions.extend(point)
        for vector in read_accessor(source, binary, attrs['NORMAL']):
            x, y, z = rotate(vector, rotation)
            normals.extend((-x, y, -z))
        if use_uv:
            coords = read_accessor(source, binary, attrs['TEXCOORD_0']) if 'TEXCOORD_0' in attrs else [(0, 0)] * len(fitted)
            for uv in coords:
                uvs.extend(uv)
        indices.extend(first + value for value, in read_accessor(source, binary, primitive['indices']))

    attributes = {'POSITION': export.accessor(positions, 'VEC3', bounds=True),
                  'NORMAL': export.accessor(normals, 'VEC3')}
    if use_uv:
        attributes['TEXCOORD_0'] = export.accessor(uvs, 'VEC2')
    return {'attributes': attributes,
            'indices': export.accessor(indices, 'SCALAR', 'H' if max(indices) <= 65535 else 'I', index=True)}


def main():
    parser = argparse.ArgumentParser(description='Assemble the approved T-4 variants for Outpost Aster.')
    parser.add_argument('source', type=Path, help='Approved T4-variants.glb')
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    source, binary = read_glb(args.source)
    groups = {}
    for node in source['nodes']:
        if node.keys() - {'name', 'mesh', 'rotation', 'translation'}:
            raise ValueError(f'Unexpected source transform or hierarchy: {node["name"]}')
        name, target = group_for(node['name'])
        materials = groups.setdefault((name, target), defaultdict(list))
        for primitive in source['meshes'][node['mesh']]['primitives']:
            if primitive.get('mode', 4) != 4 or primitive['attributes'].keys() - {'POSITION', 'NORMAL', 'TEXCOORD_0'}:
                raise ValueError(f'Unexpected source vertex format: {node["name"]}')
            materials[primitive['material']].append((node, primitive))

    export = Export()
    export.doc['asset']['generator'] = 'Outpost Aster T-4 Bulba export'
    export.doc['materials'] = source['materials']
    export.doc['extensionsUsed'] = source['extensionsUsed']
    muzzle_tips = {}
    for (name, target), by_material in groups.items():
        mesh_id = len(export.doc['meshes'])
        primitives = []
        for material, parts in sorted(by_material.items()):
            primitive = merge_surface(export, source, binary, parts, target, muzzle_tips)
            primitive['material'] = material
            primitives.append(primitive)
        export.doc['meshes'].append({'name': name, 'primitives': primitives})
        export.add_node({'name': name, 'mesh': mesh_id})

    if set(muzzle_tips) != set(range(12)):
        raise ValueError(f'Unexpected Bulba launch port indices: {sorted(muzzle_tips)}')
    pivot = [0.0, SOURCE_TRUNNION_Y * SCALE - HEAD_HEIGHT, -SOURCE_TRUNNION_Z * SCALE]
    export.add_node({'name': 'pitch_pivot', 'translation': pivot})
    for index, position in sorted(muzzle_tips.items()):
        export.add_node({'name': f'muzzle_{index}', 'translation': position})
    export.save(args.output)
    print(f'{len(source["nodes"])} source meshes -> {len(groups)} game meshes, '
          f'{sum(len(v) for v in groups.values())} material surfaces')


if __name__ == '__main__':
    main()
