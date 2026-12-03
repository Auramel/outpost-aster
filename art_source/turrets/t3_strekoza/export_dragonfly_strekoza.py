#!/usr/bin/env python3
import argparse
from collections import defaultdict
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 't1_v2'))
from export_thresher_v2 import Export, read_accessor, read_glb, rotate


SCALE = 0.66
HEAD_Y = 1.04
SOURCE_TRUNNION_Y = 1.326
SOURCE_TRUNNION_Z = -0.106
BASE_PARTS = (
    'Foundation dark core', 'Lower inset raceway', 'Shaded raised rotation collar',
    'Upper rotation plate', 'Outer slope panel.', 'Wide radial tie.', 'Tie fastener.',
    'Foundation recessed port.', 'Foundation port louvers.', 'Upper collar mounting shoe.',
    'Front lamp recess.', 'Front amber position light.',
)
FIXED_SIDE_PARTS = (
    'Side trunnion carrier.', 'Trunnion visible bearing ring.', 'Upper wing cover socket.',
    'Two shoulder arched pipes.', 'Conduit front saddle.', 'Conduit rear saddle.',
)
UPGRADE_TARGETS = {'rate': 'head', 'range': 'head', 'ammo': 'magazine', 'stability': 'base'}
SIDE_TARGETS = {'L': 'right', 'R': 'left'}
ROWS = {'0': 'lower', '1': 'upper'}
FRONT_RING = 'fixed.Muzzle front ring.'


def group_for(node_name):
    rule, *parts = node_name.split('.')
    if rule == 'fixed':
        detail = node_name.removeprefix('fixed.')
        target = 'head'
        if detail.startswith(BASE_PARTS):
            target = 'base'
        elif len(parts) > 1 and parts[1] in SIDE_TARGETS and not detail.startswith(FIXED_SIDE_PARTS):
            target = SIDE_TARGETS[parts[1]]
        return f'fixed_{target}', target

    branch, rank, _, *suffix = parts
    if rule == 'rank' and branch == 'frag' and rank in ('0', '1'):
        return f'rank_frag_{rank}_magazine', 'magazine'
    if rule != 'up' or rank not in ('1', '2', '3', '4', '5'):
        raise ValueError(f'Unexpected Dragonfly visibility rule: {node_name}')
    target = SIDE_TARGETS[suffix[0]] if branch == 'damage' else UPGRADE_TARGETS[branch]
    return f'up_{branch}_{rank}_{target}', target


def fit_position(position, rotation, translation, target):
    x, y, z = (value + delta for value, delta in zip(rotate(position, rotation), translation))
    if target in SIDE_TARGETS.values():
        return -x * SCALE, (y - SOURCE_TRUNNION_Y) * SCALE, (SOURCE_TRUNNION_Z - z) * SCALE
    return -x * SCALE, y * SCALE - (0.0 if target == 'base' else HEAD_Y), -z * SCALE


def front_center(positions):
    front_z = min(point[2] for point in positions)
    rim = [point for point in positions if abs(point[2] - front_z) < 0.00001]
    x, y, _ = zip(*rim)
    return [(min(x) + max(x)) * 0.5, (min(y) + max(y)) * 0.5, front_z]


def merge_surface(export, source, binary, parts, target, muzzle_tips):
    positions, normals, uvs, indices = [], [], [], []
    use_uv = any('TEXCOORD_0' in primitive['attributes'] for _, primitive in parts)
    for node, primitive in parts:
        attrs = primitive['attributes']
        rotation = node.get('rotation', (0, 0, 0, 1))
        translation = node.get('translation', (0, 0, 0))
        fitted = [fit_position(point, rotation, translation, target)
                  for point in read_accessor(source, binary, attrs['POSITION'])]
        if node['name'].startswith(FRONT_RING):
            _, row = node['name'].removeprefix(FRONT_RING).split('.')
            muzzle_tips[f'muzzle_{target}_{ROWS[row]}'] = front_center(fitted)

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
        source_indices = read_accessor(source, binary, primitive['indices']) if 'indices' in primitive else zip(range(len(fitted)))
        indices.extend(first + value for value, in source_indices)

    attributes = {'POSITION': export.accessor(positions, 'VEC3', bounds=True),
                  'NORMAL': export.accessor(normals, 'VEC3')}
    if use_uv:
        attributes['TEXCOORD_0'] = export.accessor(uvs, 'VEC2')
    return {'attributes': attributes,
            'indices': export.accessor(indices, 'SCALAR', 'H' if max(indices) <= 65535 else 'I', index=True)}


def main():
    parser = argparse.ArgumentParser(description='Assemble the approved T-3 variants for Outpost Aster.')
    parser.add_argument('source', type=Path, help='Approved T3-variants.glb')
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
    export.doc['asset']['generator'] = 'Outpost Aster T-3 Strekoza export'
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

    if len(muzzle_tips) != 4:
        raise ValueError(f'Expected four Dragonfly muzzle rings, found {len(muzzle_tips)}')
    for name, position in sorted(muzzle_tips.items()):
        export.add_node({'name': name, 'translation': position})
    export.save(args.output)
    print(f'{len(source["nodes"])} source meshes -> {len(groups)} game meshes, '
          f'{sum(len(v) for v in groups.values())} material surfaces')


if __name__ == '__main__':
    main()
