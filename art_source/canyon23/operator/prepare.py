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
sys.path.insert(0, str(Path(__file__).resolve().parent))
from gloves import articulate, fit_gloves
from fitting import arm_point
FEED = {'Ribbon cell', 'Bullet cap', 'Brass neck', 'Rim', 'Inset', 'Stud',
        'Obsidian band', 'Joint', 'Clip tongue', 'Band backing'}


# Shape in bind space, before skinning, duplicating plates and baking AO.
# Every point at a given height follows the same section profile, including
# seams, rivets, straps and underlayers. Keep glove dimensions and sole height.
ARM_SHIFT = .071
SHOULDER_RISE = .014


def physique(obj, section, side):
    mesh = obj.data
    coords = np.empty((len(mesh.vertices), 3), dtype='f')
    mesh.vertices.foreach_get('co', coords.ravel())
    x, y, z = coords.T
    if section == 'Arms':
        # Follow the angled sleeve rather than the world axes. The deltoid,
        # biceps and forearm swell independently of the elbow and wrist.
        heights = [1.01, 1.09, 1.185, 1.263, 1.355, 1.415, 1.49, 1.595]
        girth = np.interp(z, heights, [1., 1.16, 1.27, 1.17, 1.34, 1.31, 1.20, 1.16])
        axis_x = side * np.interp(z, [1.01, 1.20, 1.263, 1.47, 1.585], [.351, .295, .267, .212, .19])
        axis_y = np.interp(z, [1.01, 1.263, 1.47], [.032, -.013, 0])
        x += side * ARM_SHIFT + (x-axis_x) * (girth-1)
        y += (y-axis_y) * (girth-1)
        z += np.interp(z, [1.263, 1.512], [0, SHOULDER_RISE])
        if 'sleeves' in obj.name:
            # Tuck loose fabric under the gauntlet, across the wrist blend.
            ease = .78+.22*np.clip((z-1.024)/.055,0,1)
            x[:] = axis_x+side*ARM_SHIFT+(x-axis_x-side*ARM_SHIFT)*ease
            y[:] = axis_y+(y-axis_y)*ease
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
    bone('Spine', 'Pelvis', (0, 0, 1.105), (0, 0, 1.220))
    bone('Thorax', 'Spine', (0, 0, 1.220), (0, 0, 1.335))
    bone('Chest', 'Thorax', (0, 0, 1.335), (0, 0, 1.546))
    bone('Neck', 'Chest', (0, 0, 1.546), (0, 0, 1.576))
    bone('Atlas', 'Neck', (0, 0, 1.576), (0, 0, 1.598))
    bone('Head', 'Atlas', (0, 0, 1.598), (0, .007, 1.851))
    for side, s in [('R', 1), ('L', -1)]:
        # Finger joints, hand and sleeve share the same bind-space alteration.
        def arm_bone(name, parent, start, end):
            bone(name, parent, arm_point(start, s), arm_point(end, s))

        shoulder = arm_point(((.212+ARM_SHIFT)*s, 0, 1.512+SHOULDER_RISE), s)
        elbow = arm_point(((.267+ARM_SHIFT)*s, -.013, 1.263), s)
        wrist = arm_point(((.351+ARM_SHIFT)*s, .032, 1.01), s)
        hip, knee, ankle = (.107*s, 0, 1), (.146*s, .033, .578), (.1836*s, 0, .14)
        # Auxiliary joints share the hinge centres without changing the IK chains.
        roll = Vector(elbow).lerp(Vector(wrist), .53)
        bone('Clavicle'+side, 'Chest', (.038*s, .045, 1.497), shoulder)
        bone('Scapula'+side, 'Clavicle'+side, shoulder, (.117*s, -.086, 1.391))
        bone('Upper'+side, 'Clavicle'+side, shoulder, elbow)
        bone('Elbow'+side, 'Upper'+side, elbow, (.306*s, -.055, 1.168))
        bone('Lower'+side, 'Upper'+side, elbow, roll)
        bone('ForearmRoll'+side, 'Lower'+side, roll, wrist)
        bone('Hand'+side, 'ForearmRoll'+side, wrist, arm_point(((.363+ARM_SHIFT)*s, .044, .88), s))
        articulate(arm_bone, side, s, ARM_SHIFT)
        bone('Thigh'+side, 'Pelvis', hip, knee)
        bone('Patella'+side, 'Thigh'+side, knee, (.151*s, .060, .505))
        bone('Shin'+side, 'Thigh'+side, knee, ankle)
        # Ground pivot 130 mm along the turned-out sole. Keep Foot's bind axes.
        bone('Foot'+side, 'Shin'+side, ankle, (.1836*s, .17, .086))
        bone('Toe'+side, 'Foot'+side, (.2067*s, .12766, 0), (.2219*s, .20622, 0))
    bpy.ops.object.mode_set(mode='OBJECT')
    return rig


def weight(obj, section, label, center):
    side = 'R' if center.x > 0 else 'L'
    z = center.z
    soft = []
    if section == 'Arms':
        rigid = ('Lower' if z < 1.267 else 'Upper') + side
        if any(s in label for s in ('sleeves', 'French seam', 'Compression pleat')):
            soft = [('', 'Hand'+side), (1.01, 'Lower'+side), (1.263, 'Upper'+side)]
    elif section == 'Lower body':
        rigid = 'Pelvis' if z > .95 else ('Thigh' if z > .59 else 'Foot') + side
    else:
        raise ValueError(section)
    if not soft:
        obj.vertex_groups.new(name=rigid).add(list(range(len(obj.data.vertices))), 1, 'REPLACE')
        return
    groups = [obj.vertex_groups.new(name=name) for _, name in soft]
    for v in obj.data.vertices:
        for i, (seam, name) in enumerate(soft[1:]):
            falloff = .138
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


def ambient(parts, sources, floor=.31):
    # Short-range hemisphere sampling onto vertex colors, as in the original GLBs.
    vertices, faces = [], []
    for part in sources:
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
        color[:,:3] = np.minimum(floor+(1.-floor)*amount[:,None]/.44, 1)
        att = mesh.color_attributes.new(name='Ambient', type='BYTE_COLOR', domain='POINT')
        att.data.foreach_set('color', color.ravel())
        mesh.update()


def build(path, output, operator):
    bpy.ops.wm.open_mainfile(filepath=str(SOURCE/path), load_ui=False, use_scripts=False)
    bpy.ops.object.select_all(action='SELECT')
    bpy.context.view_layer.objects.active = bpy.context.selected_objects[0]
    bpy.ops.object.convert(target='MESH')
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if operator:
        from tailor import assemble, check_rig, fabrics, flex_sole, replace, skin_limbs, uniform
        fabrics()
    parts = defaultdict(list)
    for obj in list(bpy.context.selected_objects):
        section = obj.users_collection[0].name
        obj.data.transform(Matrix.Rotation(pi, 4, 'Z'))
        center = Vector((max(v.co[i] for v in obj.data.vertices) + min(v.co[i] for v in obj.data.vertices)) / 2 for i in range(3))
        label = obj.name.split('.')[0]
        if operator:
            # Retire the entire old glove including its unlabelled guard screws.
            retired = section == 'Arms' and ('glove' in label.lower() or center.z < .996)
            hard_shell = section == 'Arms' and any(k in label for k in (
                'Inset |', 'Shoulder | trim', 'Pauldron | shell', 'Gauntlet |',
                'Vambrace |', 'Bicep |', 'Ferrule', 'Hex drive', 'Cinch', 'Webbing |'))
            if retired or hard_shell or replace(section, label, center):
                bpy.data.objects.remove(obj, do_unlink=True)
                continue
            uniform(obj, label)
            weight(obj, section, label, center)
            physique(obj, section, 1 if center.x > 0 else -1)
            if label in ('Toe cap', 'Boot sole', 'Midsole', 'Field boot'):
                flex_sole(obj, 1 if center.x > 0 else -1)
            piece = section.replace(' ', '')
            if section == 'Arms' and center.x < 0:
                piece = 'LeftSleeve'
            parts[piece].append(obj)
        else:
            if section == 'Pedestal':
                section = 'Fork' if center.z > .69 else 'Pedestal'
            elif section == 'Cassette' and label in FEED:
                section = 'Belt'
            parts[section].append(obj)
    if operator:
        fit_gloves(parts, ARM_SHIFT)
        assemble(parts)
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
    if operator:
        # One permanent outfit. Include contact shadows between all layers.
        skin_limbs(joined)
        ambient(joined, joined)
        rig = skeleton()
        check_rig(joined, rig)
        for part in joined:
            part.parent = rig
            part.modifiers.new(name='Bind', type='ARMATURE').object = rig
    else:
        ambient(joined, joined, .54)
    bpy.ops.object.select_all(action='SELECT')
    if operator and '--save-source' in sys.argv:
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/'Operator'/'Barkhan.blend'),
                                    copy=True, compress=True)
    bpy.ops.export_scene.gltf(filepath=str(DESTINATION/output), export_format='GLB', use_selection=True,
                              export_vertex_color='ACTIVE', export_animations=False, export_texcoords=True,
                              export_normals=True, export_materials='EXPORT', export_image_format='AUTO',
                              export_skins=True, export_yup=True)


build('Operator/Aster-Sand.blend', 'operator.glb', True)
if '--operator-only' not in sys.argv:
    build('HMG/Aster-HMG.blend', 'hmg.glb', False)
