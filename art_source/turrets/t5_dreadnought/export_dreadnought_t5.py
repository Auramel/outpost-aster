#!/usr/bin/env python3
import argparse
from collections import defaultdict
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 't1_v2'))
from export_thresher_v2 import Export, read_accessor, read_glb, rotate


HEAD_Y = 0.72
TRUNNION_Y = HEAD_Y + 0.56
TRUNNION_Z = 0.47
RING_PARTS = (
    'Stationary foundation core', 'Maintenance deck joint', 'Stationary shelf above side panels',
    'Recess below the rotation ring', 'Upper rotation collar', 'Armored ring top band', 'Heavy upper seat',
    'Outermost sloped deck segment', 'Sloped tall bastion armor bay', 'Foundation broad side strap',
    'Foundation fixed plate fastener', 'Broad recessed equipment slot', 'Auxiliary slot grille',
    'Ring visible vertical insert', 'Stationary control lamp recessed bed', 'Stationary control lamp',
    'Front walkway upright', 'Forward walkway rail', 'Rear walkway upright', 'Rear walkway rail',
    'Access ladder side', 'Access ladder rung',
)
ELEVATION_PARTS = (
    'Separate armored collar roof', 'Barrel sleeve access hatch', 'Barrel sleeve flush latch',
    'Seated large exterior collar', 'Distinct external collar band', 'Front external trim conduit',
)
RECOIL_PARTS = (
    'Long barrel outer surface', 'Shoulder barrel shroud front', 'Progressive exterior barrel seam',
    'Faded stripe front of barrel shroud', 'Heavy squared muzzle shell', 'Faceted muzzle edge',
    'Opaque dark muzzle face', 'Decorative dark muzzle inset', 'Muzzle top recess',
)
UPGRADE_TARGETS = {'salvos': 'Head', 'damage': 'Recoil', 'range': 'Head', 'radius': 'Head'}


def group_for(node_name):
    rule, name = node_name.split('.', 1)
    if rule == 'fixed':
        detail = name.split('.')[0]
        if detail == 'Base outline amber light':
            return 'FixedWarning', 'Head'
        target = 'Head'
        if detail in RING_PARTS:
            target = 'Ring'
        elif detail in ELEVATION_PARTS:
            target = 'Elevation'
        elif detail in RECOIL_PARTS:
            target = 'Recoil'
        return f'Fixed{target}', target

    branch, rank, detail = name.split('.', 2)
    if rule != 'up' or branch not in UPGRADE_TARGETS or not 1 <= int(rank) <= 5:
        raise ValueError(f'Unexpected Dreadnought visibility rule: {node_name}')
    target = UPGRADE_TARGETS[branch]
    if branch == 'salvos' and detail.startswith('Stationary '):
        target = 'Ring'
    return f'{branch.capitalize()}{int(rank):02d}{target}', target


def fit_position(position, rotation, translation, target):
    x, y, z = (value + delta for value, delta in zip(rotate(position, rotation), translation))
    if target == 'Ring':
        return x, y, z
    if target == 'Head':
        return -x, y - HEAD_Y, -z
    # The archive points along +Z. The moving game nodes use -Z and share the trunnion origin.
    return -x, y - TRUNNION_Y, TRUNNION_Z - z


def merge_surface(export, parts, target, use_uv):
    positions, normals, uvs, indices = [], [], [], []
    for source, binary, node, primitive in parts:
        attrs = primitive['attributes']
        rotation = node.get('rotation', (0, 0, 0, 1))
        translation = node.get('translation', (0, 0, 0))
        first = len(positions) // 3
        for point in read_accessor(source, binary, attrs['POSITION']):
            positions.extend(fit_position(point, rotation, translation, target))
        for vector in read_accessor(source, binary, attrs['NORMAL']):
            x, y, z = rotate(vector, rotation)
            normals.extend((x, y, z) if target == 'Ring' else (-x, y, -z))
        if use_uv:
            for uv in read_accessor(source, binary, attrs['TEXCOORD_0']):
                uvs.extend(uv)
        indices.extend(first + value for value, in read_accessor(source, binary, primitive['indices']))

    attributes = {'POSITION': export.accessor(positions, 'VEC3', bounds=True),
                  'NORMAL': export.accessor(normals, 'VEC3')}
    if use_uv:
        attributes['TEXCOORD_0'] = export.accessor(uvs, 'VEC2')
    return {'attributes': attributes,
            'indices': export.accessor(indices, 'SCALAR', 'H' if max(indices) <= 65535 else 'I', index=True)}


def collect_groups(groups, source, binary, prefix):
    mesh_count = 0
    for node in source['nodes']:
        if not node['name'].startswith(prefix):
            continue
        if node.keys() - {'name', 'mesh', 'rotation', 'translation'}:
            raise ValueError(f'Unexpected source transform or hierarchy: {node["name"]}')
        name, target = group_for(node['name'])
        surfaces = groups.setdefault((name, target), defaultdict(list))
        for primitive in source['meshes'][node['mesh']]['primitives']:
            attrs = primitive['attributes']
            if primitive.get('mode', 4) != 4 or attrs.keys() - {'POSITION', 'NORMAL', 'TEXCOORD_0'}:
                raise ValueError(f'Unexpected source vertex format: {node["name"]}')
            surfaces[primitive['material'], 'TEXCOORD_0' in attrs].append((source, binary, node, primitive))
        mesh_count += 1
    return mesh_count


def main():
    parser = argparse.ArgumentParser(description='Assemble the approved T-5 v2 geometry for Outpost Aster.')
    parser.add_argument('base', type=Path, help='Approved T5-base.glb')
    parser.add_argument('max', type=Path, help='Approved T5-max.glb')
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    base, base_binary = read_glb(args.base)
    maximum, maximum_binary = read_glb(args.max)
    if base['materials'] != maximum['materials'] or base['extensionsUsed'] != maximum['extensionsUsed']:
        raise ValueError('Dreadnought source GLBs use different materials')

    groups = {}
    fixed_count = collect_groups(groups, base, base_binary, 'fixed.')
    upgrade_count = collect_groups(groups, maximum, maximum_binary, 'up.')
    export = Export()
    export.doc['asset']['generator'] = 'Outpost Aster T-5 Dreadnought v2 export'
    export.doc['materials'] = base['materials']
    export.doc['extensionsUsed'] = base['extensionsUsed']
    for (name, target), surfaces in groups.items():
        mesh_id = len(export.doc['meshes'])
        primitives = []
        for (material, use_uv), parts in sorted(surfaces.items()):
            primitive = merge_surface(export, parts, target, use_uv)
            primitive['material'] = material
            primitives.append(primitive)
        export.doc['meshes'].append({'name': name, 'primitives': primitives})
        export.add_node({'name': name, 'mesh': mesh_id})
    export.save(args.output)
    print(f'{fixed_count} fixed and {upgrade_count} upgrade meshes -> {len(groups)} game meshes, '
          f'{sum(len(v) for v in groups.values())} material surfaces')


if __name__ == '__main__':
    main()
