"""Blender-side preparation of the unlettered Aster-02 and its rangefinder."""
from collections import defaultdict
from pathlib import Path
import re

import bpy
import numpy as np

ART = Path(__file__).resolve().parents[1] / "art"
LENGTH = 11.368824005126953
AXES = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], dtype=np.float32)


def load(name):
    if not bpy.app.background:
        raise RuntimeError("Run the exporter with blender -b")
    bpy.ops.wm.open_mainfile(filepath=str(ART / name), load_ui=False, use_scripts=False)


def lettering():
    """Identify whole printed shells in the packaged GLB by authored FONT bounds."""
    load("Aster-02-Ranks.blend")
    scene = bpy.context.scene
    control = scene.objects['00   /   RANKS']
    for name in control.keys():
        control[name] = 5
    control.update_tag()
    bpy.context.view_layer.update()
    deps = bpy.context.evaluated_depsgraph_get()
    channels = ['Rate', 'Damage', 'Accuracy', 'Recoil', 'Penetration', 'Magazine']
    marks = defaultdict(list)
    for obj in scene.objects:
        if obj.type != "FONT" or obj.hide_render:
            continue
        match = re.match(r'^([0-5])[.]([1-5]) ', obj.users_collection[0].name)
        if not match:
            continue
        channel, rank = map(int, match.groups())
        evaluated = obj.evaluated_get(deps)
        mesh = evaluated.to_mesh()
        mesh.transform(evaluated.matrix_world)
        points = np.empty((len(mesh.vertices), 3), dtype=np.float32)
        mesh.vertices.foreach_get("co", points.ravel())
        evaluated.to_mesh_clear()
        xyz = points @ AXES.T / LENGTH
        marks[f"{channels[channel]}_R{rank}"].append((xyz.min(axis=0), xyz.max(axis=0)))
    assert sum(map(len, marks.values())) == 19, "Review authored markings"
    return marks


# Padded rectangles in the original 2048px Aster-02-Layers PBR atlas.
# Shared finishes keep the new parts in the same texture set as other ranks.
TILES = {
    'Parker': (0, 0, 856, 400), 'Midnight': (856, 0, 800, 400),
    'Machined': (1656, 0, 272, 184), 'Brown metal': (520, 648, 520, 240),
    'Desert ceramic': (0, 1568, 520, 248), 'Ink': (1640, 648, 400, 176),
    'Blue glass': (520, 888, 128, 128), 'Ice light': (520, 1016, 104, 104),
    'Decor chrome': (0, 648, 520, 312), 'Pale Bronze': (1880, 400, 160, 160)
}


def project(mesh, tile):
    """Match the source exporter’s box projection, preserving worn edges."""
    coords = np.empty((len(mesh.vertices), 3), dtype=np.float32)
    mesh.vertices.foreach_get("co", coords.ravel())
    coords -= coords.min(axis=0)
    extent = coords.max(axis=0)
    size = np.array(tile[2:])
    center = np.array(tile[:2]) + size * .5
    uv = mesh.uv_layers.new().data
    for polygon in mesh.polygons:
        axis = np.argmax(np.abs(polygon.normal))
        axes = sorted((i for i in range(3) if i != axis), key=lambda i: -extent[i])
        scale = min(311., np.min((size-44) / np.maximum(extent[axes], 1e-8)))
        chart = center + (coords[polygon.vertices[:], :][:, axes] - extent[axes] * .5) * scale
        for loop, point in zip(polygon.loop_indices, chart / 2048):
            uv[loop].uv = point
    mesh.calc_tangents()
    mesh.calc_loop_triangles()
    order = np.empty((len(mesh.loop_triangles), 3), dtype=np.int32)
    mesh.loop_triangles.foreach_get("loops", order.ravel())
    corners = np.empty((len(mesh.loops), 12), dtype=np.float32)
    for i, loop in enumerate(mesh.loops):
        corners[i] = (*mesh.vertices[loop.vertex_index].co, *loop.normal,
                      *loop.tangent, loop.bitangent_sign, *uv[i].uv)
    for col in (0, 3, 6):
        corners[:,col:col+3] = corners[:,col:col+3] @ AXES.T
    corners[:,0:3] /= LENGTH
    assert np.isfinite(corners).all() and np.min(np.linalg.norm(corners[:,6:9], axis=1)) > .999
    return corners[order.ravel()]


def range_batches(groups, materials, field_kit=None):
    yield from mounted_batches(groups, materials, 'Aster-02-Range.blend', r'Range_R[1-5]')
    yield from mounted_batches(groups, materials, field_kit or 'Aster-02-Operator-Kit.blend',
                               r'Reserve_R[1-5]|Accuracy_R[12]_Until2')


def mounted_batches(groups, materials, scene, pattern):
    load(scene)
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH":
            triangulate = obj.modifiers.new("Export faces", "TRIANGULATE")
            triangulate.keep_custom_normals = True
    deps = bpy.context.evaluated_depsgraph_get()
    chunks = defaultdict(list)
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH" or obj.hide_render:
            continue
        name = obj.users_collection[0].name
        assert re.fullmatch(pattern, name)
        evaluated = obj.evaluated_get(deps)
        mesh = evaluated.to_mesh()
        mesh.transform(evaluated.matrix_world)
        finish = mesh.materials[0].name
        material = "AsterSkin_" + finish.replace(" ", "_")
        index = materials.index(material) if material in materials else 0
        chunks[name, index].append(project(mesh, TILES[finish]))
        evaluated.to_mesh_clear()
    for (name, index), parts in sorted(chunks.items()):
        vertices, ids = np.unique(np.concatenate(parts), axis=0, return_inverse=True)
        attributes = dict(POSITION=vertices[:,:3], NORMAL=vertices[:,3:6],
                          TANGENT=vertices[:,6:10], TEXCOORD_0=vertices[:,10:])
        yield groups.setdefault(name, len(groups)), index, ids.ravel(), attributes
