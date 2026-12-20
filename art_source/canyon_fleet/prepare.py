"""Run in Blender's background mode with the unmodified Aster-Drones.blend."""
import math
from pathlib import Path
from collections import defaultdict

import bpy
import numpy as np
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree


DEST = Path(__file__).resolve().parents[2] / "assets/art/models/canyon_fleet"

# Joint centres in source space relative to each artist's pivot (metres).
CENTERS = {
    "Boom": (0, -.0117, -.3642),
    "Claw": (0, .4763, -.3862),
    "Parcel": (0, .0388, -.1086),
    "Azimuth": (0, -.9381, -.2419),
    "Sensor": (0, -.9591, -.3529),
    "Skids": (0, 0, -.420),
}
PARENTS = {"Claw": "Boom", "Sensor": "Azimuth"}


def group(kind, obj):
    name = obj.name.split(".")[0]
    x, y, z = sum((obj.matrix_local @ Vector(pt) for pt in obj.bound_box), Vector()) / 8
    if kind == "KSM":
        if name.startswith(("Manipulator |", "Jaw |")) or (
                abs(x) < .06 and z < -.455 and y < .1):
            return "Claw"
        if name.startswith(("Arm |", "Elbow |")) or (
                abs(x) < .07 and y > .42 and z < -.25):
            return "Boom"
    if kind == "Loader" and name.startswith("Cassette"):
        return "Parcel"
    if kind == "Scout" and y < -.80 and z < -.222:
        if name.startswith(("Sensor body", "Sensor bumper", "Blackout gasket", "Optical",
                            "Lens", "Inner", "Gimbal shaft")) or y < -1.08:
            return "Sensor"
        if name != "Azimuth bearing":
            return "Azimuth"
    if kind == "Orbital":
        if name in {"Cradle rail", "Pressure pad", "Load pin", "Lock"}:
            return "PortLock" if x < 0 else "StarboardLock"
        if name in {"Skid bar", "Wear collar", "Metal cuff", "Skid bumper", "Approach light",
                    "Skid tie", "Cross brace", "Recoil shoe", "Compression link", "Rear shock",
                    "Shock piston", "Rear suspension strut", "Shock swivel", "Ski", "Sole"} or (
                z < -.719 and y > .95):
            return "Skids"
    return "Hull"


def join(objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.convert(target="MESH")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.ops.object.join()
    return bpy.context.object


def ambient(parts):
    # Short-range ambient occlusion adapted from the supplied finish.py.
    vertices = []
    faces = []
    for obj in parts.values():
        shift = len(vertices)
        vertices.extend(v.co.copy() for v in obj.data.vertices)
        faces.extend(tuple(shift + i for i in p.vertices) for p in obj.data.polygons)
    tree = BVHTree.FromPolygons(vertices, faces)
    for obj in parts.values():
        mesh = obj.data
        count = len(mesh.vertices)
        positions = np.empty((count, 3), dtype="f")
        normals = np.empty_like(positions)
        mesh.vertices.foreach_get("normal", normals.ravel())
        mesh.vertices.foreach_get("co", positions.ravel())
        amount = np.zeros(count, dtype="f")
        starts = positions + .00042 * normals
        for index in range(10):
            angle = index * 2.39996323
            z = (index + .5) / 10
            radius = math.sqrt(1 - z * z)
            focus = np.array([math.cos(angle)*radius, math.sin(angle)*radius, z])
            directions = normals + np.sign(normals @ focus)[:, None] * focus
            amount += np.fromiter((tree.ray_cast(Vector(p), Vector(d), .055)[-1] or .055
                                   for p, d in zip(starts.tolist(), directions.tolist())),
                                  dtype="f", count=count)
        color = np.ones((count, 4), dtype="f")
        color[:, :3] = np.minimum(.54 + .46 * amount[:, None] / .55, 1)
        attribute = mesh.color_attributes.new(name="Ambient", type="BYTE_COLOR", domain="POINT")
        attribute.data.foreach_set("color", color.ravel())
        mesh.update()


def distance_parts(parts):
    """One draw surface per animated joint outside close inspection range."""
    bpy.ops.object.select_all(action="DESELECT")
    color_table = {}
    for material in bpy.data.materials:
        tree = material.node_tree
        if not tree:
            continue
        texture = next((node.image for node in tree.nodes if node.type == "TEX_IMAGE"), None)
        if texture:
            color = np.mean(np.array(texture.pixels[::1]).reshape(-1, 4)[::153], axis=0)
        else:
            bs = tree.nodes.get("Principled BSDF")
            if not bs:
                continue
            color = np.array(bs.inputs["Base Color"].default_value)
            color[:3] *= 1.24
        color_table[material.name] = color[:3]
    for name, origin in parts.items():
        low = origin.copy()
        low.data = origin.data.copy()
        low.name = "Distant" + name
        low.data.name = origin.data.name + "Distant"
        bpy.context.collection.objects.link(low)
        low.parent = origin
        low.matrix_basis = Matrix.Identity(4)
        bpy.context.view_layer.objects.active = low
        modifier = low.modifiers.new(name="Distance", type="DECIMATE")
        modifier.ratio = .14
        modifier.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=modifier.name)
        mesh = low.data
        count = len(mesh.vertices)
        colors = np.ones((count, 4), dtype="f")
        mesh.color_attributes["Ambient"].data.foreach_get("color", colors.ravel())
        base = np.ones_like(colors)
        material_colors = [color_table[material.name] for material in mesh.materials]
        for poly in mesh.polygons:
            base[list(poly.vertices), :3] = material_colors[poly.material_index]
            poly.material_index = 0
        mesh.color_attributes["Ambient"].data.foreach_set("color", (colors * base).ravel())
        for layer in list(mesh.uv_layers):
            mesh.uv_layers.remove(layer)
        mesh.materials.clear()
        mesh.materials.append(far_paint)
        mesh.validate(verbose=False, clean_customdata=False)
        mesh.update()
        print("Distant", name, len(mesh.loop_triangles))
        yield low


far_paint = bpy.data.materials.new("Weathered")
far_paint.use_nodes = True
shader = far_paint.node_tree.nodes.get("Principled BSDF")
shader.inputs["Base Color"].default_value = (1, 1, 1, 1)
shader.inputs["Roughness"].default_value = .46
shader.inputs["Metallic"].default_value = .35


def export(kind, index):
    collection = bpy.data.collections[kind]
    groups = defaultdict(list)
    for obj in list(collection.objects):
        if obj.type != "MESH":
            continue
        groups[group(kind, obj)].append(obj)
        local = obj.matrix_local.copy()
        obj.parent = None
        obj.matrix_world = local
    bpy.context.view_layer.update()
    parts = {name: join(objects) for name, objects in groups.items()}
    ambient(parts)
    bpy.ops.object.select_all(action="DESELECT")
    for name, obj in parts.items():
        obj.name = name
        obj.data.name = kind + name
        pivot = Vector(CENTERS.get(name, (0, 0, 0)))
        obj.data.transform(Matrix.Translation(-pivot))
        if name in PARENTS:
            obj.parent = parts[PARENTS[name]]
            pivot -= Vector(CENTERS[PARENTS[name]])
        obj.location = pivot
        obj.select_set(True)
        print(kind, name, len(obj.data.loop_triangles))
    bpy.context.view_layer.update()
    far = list(distance_parts(parts))
    for obj in [*parts.values(), *far]:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=str(DEST / f"{index:02}-{kind}.glb"),
        export_format="GLB", use_selection=True, export_animations=False,
        export_vertex_color="ACTIVE", export_all_vertex_colors=False,
        export_texcoords=True, export_normals=True, export_materials="EXPORT",
        export_image_format="AUTO", export_yup=True)
    for obj in [*far, *parts.values()]:
        bpy.data.objects.remove(obj, do_unlink=True)


DEST.mkdir(parents=True, exist_ok=True)
for material in bpy.data.materials:
    tree = material.node_tree
    if tree:
        for node in list(tree.nodes):
            if node.type == "BUMP":
                tree.nodes.remove(node)
for i, machine in enumerate(("KSM", "Loader", "Scout", "Orbital"), 1):
    export(machine, i)
