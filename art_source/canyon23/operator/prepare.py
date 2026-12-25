"""Blender 5.3 in background mode. Builds the playable models from the packed files.
Usage from repo root: blender -b -Y -P art_source/canyon23/operator/prepare.py -- <output directory>
Append --operator-only to rebuild the suit without touching the emplacement.
No handoff scripts or external files are evaluated.
"""
from collections import defaultdict
from math import cos, sin, sqrt, pi
from pathlib import Path
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree


SOURCE = Path('art_source/canyon23/operator').absolute()
DESTINATION = Path(sys.argv[sys.argv.index('--') + 1]).absolute()
DESTINATION.mkdir(exist_ok=True, parents=True)
sys.dont_write_bytecode = True
sys.path.insert(0, str(SOURCE))
from field_kit import articulate, fit_field_kit, joints
UPGRADES = {
    # part name, rank, material, offset, scale around center
    'Abdomen · stacked plate': ('Rank1', 'sand_dark', (0, -.014, .001), (1.03, 1, .84)),
    'Rib · sliding plate': ('Rank2', 'sand_light', (.018, -.013, 0), (1.32, 1.48, .96)),
    'Pauldron | shell': ('Rank3', 'sand_light', (.023, -.004, .011), (1.13, 1.15, .95)),
    'Gauntlet | long shield': ('Rank4', 'sand_dark', (.015, -.01, 0), (1.15, 1.12, .76)),
    'Glove | rolled collar': ('WristSeal', 'bronze', (0, 0, -.006), (1.09, 1.09, .78)),
    'Particulate filter': ('Seal', 'bronze', (.009, -.018, 0), (1.11, 1.3, .92)),
    'Intake rim': ('Seal', 'steel', (.01, -.018, 0), (1.25, 1.34, 1.12)),
    'Neck · compression gaiter': ('Seal', 'dark', (0, .001, -.009), (1.13, 1.12, .96)),
}
FEED = {'Ribbon cell', 'Bullet cap', 'Brass neck', 'Rim', 'Inset', 'Stud',
        'Obsidian band', 'Joint', 'Clip tongue', 'Band backing'}


# Shape in bind space, before skinning, duplicating plates and baking AO.
# Every point at a given height follows the same section profile, including
# seams, rivets, straps and underlayers. Keep the glove dimensions, boot sole
# height and helmet unchanged.
ARM_SHIFT = .071
SHOULDER_RISE = .014


def physique(obj, section, side):
    if section == 'Helmet':
        return
    mesh = obj.data
    coords = np.empty((len(mesh.vertices), 3), dtype='f')
    mesh.vertices.foreach_get('co', coords.ravel())
    x, y, z = coords.T
    if section == 'Cuirass':
        # Taper from the belt up to the pectorals, then into the neck seal.
        heights = [1.08, 1.18, 1.29, 1.39, 1.51, 1.555, 1.60, 1.675]
        x *= np.interp(z, heights, [1.04, 1.08, 1.21, 1.33, 1.35, 1.31, 1.20, 1.0])
        y *= np.interp(z, heights, [1.07, 1.08, 1.12, 1.20, 1.19, 1.16, 1.10, 1.0])
        # Fill the trapezius under the shoulder straps without lifting the jaw.
        z += np.interp(z, [1.39, 1.495, 1.55, 1.60], [0, .014, .016, 0])
    elif section == 'Arms':
        # Follow the angled sleeve rather than the world axes. The deltoid,
        # biceps and forearm swell independently of the elbow and wrist.
        heights = [1.01, 1.09, 1.185, 1.263, 1.355, 1.415, 1.49, 1.595]
        girth = np.interp(z, heights, [1., 1.16, 1.27, 1.17, 1.40, 1.38, 1.29, 1.25])
        axis_x = side * np.interp(z, [1.01, 1.20, 1.263, 1.47, 1.585], [.351, .295, .267, .212, .19])
        axis_y = np.interp(z, [1.01, 1.263, 1.47], [.032, -.013, 0])
        x += side * ARM_SHIFT + (x-axis_x) * (girth-1)
        y += (y-axis_y) * (girth-1)
        z += np.interp(z, [1.263, 1.512], [0, SHOULDER_RISE])
    elif section == 'Lower body':
        # Keep the knee and lower edge of the trousers articulated.
        heights = [.14, .35, .47, .578, .76, .85, 1.]
        x *= np.interp(z, heights, [1.08, 1.15, 1.13, 1.09, 1.17, 1.18, 1.07])
        y *= np.interp(z, heights, [1.04, 1.22, 1.17, 1.09, 1.19, 1.20, 1.07])
    mesh.vertices.foreach_set('co', coords.ravel())
    mesh.update()


def skeleton():
    data = bpy.data.armatures.new('Sand')
    rig = bpy.data.objects.new('Operator', data)
    bpy.context.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode='EDIT')

    def bone(name, parent, start, end):
        b = data.edit_bones.new(name)
        b.head, b.tail = start, end
        b.parent = data.edit_bones.get(parent)

    # In Blender the prepared asset faces +Y, exported as Godot -Z.
    bone('Pelvis', '', (0, 0, 1), (0, 0, 1.105))
    bone('Spine', 'Pelvis', (0, 0, 1.105), (0, 0, 1.598))
    bone('Head', 'Spine', (0, 0, 1.598), (0, .007, 1.851))
    for side, s in [('R', 1), ('L', -1)]:
        shoulder = ((.212+ARM_SHIFT)*s, 0, 1.512+SHOULDER_RISE)
        elbow = ((.267+ARM_SHIFT)*s, -.013, 1.263)
        wrist = ((.351+ARM_SHIFT)*s, .032, 1.01)
        hip, knee, ankle = (.107*s, 0, 1), (.146*s, .033, .578), (.1836*s, 0, .14)
        bone('Upper'+side, 'Spine', shoulder, elbow)
        bone('Lower'+side, 'Upper'+side, elbow, wrist)
        bone('Hand'+side, 'Lower'+side, wrist, ((.363+ARM_SHIFT)*s, .044, .88))
        articulate(bone, side, s, ARM_SHIFT)
        bone('Thigh'+side, 'Pelvis', hip, knee)
        bone('Shin'+side, 'Thigh'+side, knee, ankle)
        bone('Foot'+side, 'Shin'+side, ankle, (.1836*s, .17, .086))
    bpy.ops.object.mode_set(mode='OBJECT')
    return rig


def weight(obj, section, label, center):
    side = 'R' if center.x > 0 else 'L'
    z = center.z
    soft = []
    if section == 'Helmet':
        rigid = 'Head'
    elif section == 'Cuirass':
        rigid = 'Spine'
        if 'gaiter' in label or 'Gaiter' in label:
            soft = [('', 'Spine'), (1.598, 'Head')]
    elif section == 'Arms':
        rigid = ('Hand' if 'love' in label or z < 1.012 else 'Lower' if z < 1.267 else 'Upper') + side
        if any(s in label for s in ('sleeves', 'French seam', 'Compression pleat')):
            soft = [('', 'Hand'+side), (1.01, 'Lower'+side), (1.263, 'Upper'+side)]
        if 'Glove |' in label:
            soft = joints(label, center, side)
    elif section == 'Lower body':
        rigid = 'Pelvis' if z > .95 else ('Thigh' if z > .59 else 'Shin' if z > .171 else 'Foot') + side
        if 'Ballistic weave' in label:
            soft = [('', 'Foot'+side), (.14, 'Shin'+side), (.578, 'Thigh'+side), (.97, 'Pelvis')]
    else:
        raise ValueError(section)
    if not soft:
        obj.vertex_groups.new(name=rigid).add(list(range(len(obj.data.vertices))), 1, 'REPLACE')
        return
    groups = [obj.vertex_groups.new(name=name) for _, name in soft]
    for v in obj.data.vertices:
        for i, (seam, name) in enumerate(soft[1:]):
            falloff = .016 if 'Glove' in label else .138
            t = (v.co.z - seam) / falloff + .5
            if t < 1:
                t = max(0, t)
                t = t*t*(3-2*t)
                groups[i].add([v.index], 1-t, 'REPLACE')
                if t:
                    groups[i+1].add([v.index], t, 'REPLACE')
                break
        else:
            groups[-1].add([v.index], 1, 'REPLACE')


def ambient(parts):
    # Short-range hemisphere sampling onto vertex colors, as in the original GLBs.
    vertices, faces = [], []
    for part in parts:
        n = len(vertices)
        vertices.extend(v.co.copy() for v in part.data.vertices)
        faces.extend(tuple(n+i for i in p.vertices) for p in part.data.polygons)
    bvh = BVHTree.FromPolygons(vertices, faces)
    for part in parts:
        mesh = part.data
        count = len(mesh.vertices)
        coords, normals = (np.empty((count,3), dtype='f') for _ in range(2))
        mesh.vertices.foreach_get('co', coords.ravel())
        mesh.vertices.foreach_get('normal', normals.ravel())
        amount = np.zeros(count, dtype='f')
        for d in range(8):
            angle = d*2.39996323
            z = (d+.5)/8
            radius = sqrt(1-z*z)
            focus = np.array([cos(angle)*radius, sin(angle)*radius, z])
            directions = normals+np.sign(normals@focus)[:, None]*focus
            starts = coords+.00042*normals
            rays = zip(starts.tolist(), directions.tolist())
            amount += np.fromiter((bvh.ray_cast(Vector(a),Vector(b),.055)[-1] or .055 for a,b in rays), dtype='f', count=count)
        color = np.ones((count,4), dtype='f')
        color[:,:3] = np.minimum(.54+.46*amount[:,None]/.44, 1)
        att = mesh.color_attributes.new(name='Ambient', type='BYTE_COLOR', domain='POINT')
        att.data.foreach_set('color', color.ravel())
        mesh.update()


def build(path, output, operator):
    bpy.ops.wm.open_mainfile(filepath=str(SOURCE/path), load_ui=False, use_scripts=False)
    bpy.ops.object.select_all(action='SELECT')
    bpy.context.view_layer.objects.active = bpy.context.selected_objects[0]
    bpy.ops.object.convert(target='MESH')
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    parts = defaultdict(list)
    for obj in list(bpy.context.selected_objects):
        section = obj.users_collection[0].name
        obj.data.transform(Matrix.Rotation(pi, 4, 'Z'))
        center = Vector((max(v.co[i] for v in obj.data.vertices) + min(v.co[i] for v in obj.data.vertices)) / 2 for i in range(3))
        label = obj.name.split('.')[0]
        if operator:
            weight(obj, section, label, center)
            physique(obj, section, 1 if center.x > 0 else -1)
            piece = section.replace(' ', '')
            if section == 'Arms' and center.x < 0 and (
                    center.z < 1.267 or 'sleeves' in label or 'French seam' in label):
                piece = 'LeftSleeve'
            parts[piece].append(obj)
            for pattern, (rank, material, offset, scale) in UPGRADES.items():
                if pattern not in label:
                    continue
                # The bevel and the plate must share the fitted shell centre.
                center = Vector((max(v.co[i] for v in obj.data.vertices) + min(v.co[i] for v in obj.data.vertices)) / 2 for i in range(3))
                panel = obj.copy()
                panel.data = obj.data.copy()
                panel.data.materials[0] = bpy.data.materials[material]
                shift = Vector((offset[0] * (1 if center.x > 0 else -1), -offset[1], offset[2]))
                panel.data.transform(Matrix.Translation(center + shift) @ Matrix.Diagonal(Vector((*scale,1))) @ Matrix.Translation(-center))
                bpy.context.collection.objects.link(panel)
                parts[rank].append(panel)
        else:
            if section == 'Pedestal':
                section = 'Fork' if center.z > .69 else 'Pedestal'
            elif section == 'Cassette' and label in FEED:
                section = 'Belt'
            parts[section].append(obj)
    if operator:
        from cuirass import fit_torso
        from arm_kit import fit_arms
        fit_torso(parts, physique)
        fit_arms(parts)
        fit_field_kit(parts)
        # Expose just this bracer with the left sleeve when wiping in F1.
        for panel in tuple(parts['Rank4']):
            if panel.vertex_groups[0].name == 'LowerL':
                parts['Rank4'].remove(panel)
                parts['LeftGuard'].append(panel)
    joined = []
    for name, group in parts.items():
        bpy.ops.object.select_all(action='DESELECT')
        for obj in group:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = group[0]
        if len(group) > 1:
            bpy.ops.object.join()
        piece = bpy.context.object
        piece.name = piece.data.name = name
        joined.append(piece)
        print(name, len(piece.data.polygons), flush=True)
    for mat in bpy.data.materials:
        if mat.node_tree:
            for node in list(mat.node_tree.nodes):
                if node.type == 'BUMP':
                    mat.node_tree.nodes.remove(node)
    ambient(joined)
    if operator:
        rig = skeleton()
        for part in joined:
            part.parent = rig
            part.modifiers.new(name='Bind', type='ARMATURE').object = rig
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.export_scene.gltf(filepath=str(DESTINATION/output), export_format='GLB', use_selection=True,
                              export_vertex_color='ACTIVE', export_animations=False, export_texcoords=True,
                              export_normals=True, export_materials='EXPORT', export_image_format='AUTO',
                              export_skins=True, export_yup=True)


build('Operator/Aster-Sand.blend', 'operator.glb', True)
if '--operator-only' not in sys.argv:
    build('HMG/Aster-HMG.blend', 'hmg.glb', False)
