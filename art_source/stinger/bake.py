"""Bake and export the Stinger prototype using Blender 5.3 and Cycles.

blender --background --python art_source/stinger/bake.py -- --output .tools/stinger
"""

import argparse
import sys
from pathlib import Path
from math import radians

import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build


def select(objects, active=None):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = active or objects[0]


def evaluated_copy(source, parent):
    graph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(source.evaluated_get(graph), depsgraph=graph)
    obj = bpy.data.objects.new(source.name, mesh)
    obj.matrix_world = source.matrix_world
    parent.objects.link(obj)
    return obj


def join(objects, name):
    select(objects)
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    obj.data.name = name
    return obj


def unwrap(obj, tile):
    select([obj])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.quads_convert_to_tris(quad_method="BEAUTY", ngon_method="BEAUTY")
    bpy.ops.uv.smart_project(angle_limit=radians(70), island_margin=.012)
    bpy.ops.object.mode_set(mode="OBJECT")
    x, y, w, h = tile
    for loop in obj.data.uv_layers.active.uv:
        u, v = loop.vector
        loop.vector = (x + .004 + u * (w - .008), y + .004 + v * (h - .008))


def make_pivots(parent, game_parts):
    nodes = {}
    for group, ancestor in [("Fixed", None), ("Yaw", "Fixed"), ("Pitch", "Yaw"),
                            ("Recoil", "Pitch"), ("Magazine", "Pitch")]:
        node = bpy.data.objects.new(group + "Root", None)
        parent.objects.link(node)
        node.empty_display_size = .22
        if ancestor:
            node.parent = nodes[ancestor]
        if group == "Yaw":
            node.location.z = build.PIVOT_Z
        bpy.context.view_layer.update()
        mesh = game_parts[group]
        original = mesh.matrix_world.copy()
        mesh.parent = node
        mesh.matrix_world = original
        mesh.name = group + "Shell"
        nodes[group] = node
    for name, anchor, offset in [
        ("Muzzle", "Recoil", (0, 2.61, .015)),
        ("PayloadMark", "Magazine", (0, -1.043, .094)),
        ("Service", "Fixed", (0, -.75, .77)),
    ]:
        point = bpy.data.objects.new(name, None)
        parent.objects.link(point)
        point.parent = nodes[anchor]
        point.location = offset
        point.empty_display_size = .055
    return nodes


def cpu_setup(width):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.render.bake.margin = 8 if width <= 2048 else 12
    scene.render.bake.target = "IMAGE_TEXTURES"
    scene.world = bpy.data.worlds.new("Neutral studio")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs["Color"].default_value = (.20, .24, .33, 1)
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = .25
    return scene


def image(name, size, data):
    img = bpy.data.images.new(name, width=size, height=size, alpha=False, is_data=data)
    img.colorspace_settings.name = "Non-Color" if data else "sRGB"
    return img


def route_high_material(material, target):
    """Expose scalar inputs to Cycles emission baking without lighting."""
    tree = material.node_tree
    surface = tree.nodes.get("Principled BSDF")
    output = tree.nodes.get("Material Output")
    for link in list(output.inputs["Surface"].links):
        tree.links.remove(link)
    if target is None:
        tree.links.new(surface.outputs[0], output.inputs["Surface"])
        return
    emission = tree.nodes.get("Bake emissions") or tree.nodes.new("ShaderNodeEmission")
    emission.name = "Bake emissions"
    tree.links.new(emission.outputs[0], output.inputs["Surface"])
    dst = emission.inputs["Color"]
    for link in list(dst.links):
        tree.links.remove(link)
    if target == "Base Color":
        tree.links.new(surface.inputs[target].links[0].from_socket, dst)
    elif target == "Roughness and Metallic":
        pack = tree.nodes.get("Bake roughness and metallic") or tree.nodes.new("ShaderNodeCombineColor")
        pack.name = "Bake roughness and metallic"
        pack.inputs["Red"].default_value = 1.0
        rough = surface.inputs["Roughness"].links[0].from_socket
        if not pack.inputs["Green"].is_linked:
            tree.links.new(rough, pack.inputs["Green"])
        pack.inputs["Blue"].default_value = surface.inputs["Metallic"].default_value
        tree.links.new(pack.outputs[0], dst)
    else:
        dst.default_value = tuple(c * surface.inputs["Emission Strength"].default_value
                                  for c in surface.inputs["Emission Color"].default_value[:3]) + (1.0,)


def save(img, directory, key):
    img.file_format = "PNG"
    img.filepath_raw = str(directory / (key + ".png"))
    img.save()
    img.pack()


def bake_maps(width, directory, low, high, ground):
    scene = bpy.context.scene
    dest_mat = bpy.data.materials.new("Bake target")
    dest_mat.use_nodes = True
    low.data.materials.clear()
    low.data.materials.append(dest_mat)
    nodes = dest_mat.node_tree.nodes
    texture = nodes.new("ShaderNodeTexImage")
    texture.select = True
    nodes.active = texture
    sources = list(high.data.materials)
    maps = {}
    for key, mode, override in [
        ("Stinger_BaseColor", "EMIT", "Base Color"),
        ("Stinger_Normal", "NORMAL", None),
        ("Stinger_ORM", "EMIT", "Roughness and Metallic"),
        ("Stinger_AO", "AO", None),
        ("Stinger_Emission", "EMIT", "Emission Color"),
    ]:
        maps[key] = image(key, width, key not in ("Stinger_BaseColor", "Stinger_Emission"))
        texture.image = maps[key]
        for mat in sources:
            route_high_material(mat, override)
        scene.cycles.samples = 24 if mode == "AO" else 4
        ground.hide_render = mode != "AO"
        select([high, low], low)
        bpy.ops.object.bake(type=mode, use_selected_to_active=True, use_clear=True,
                            cage_extrusion=.016, max_ray_distance=.037, normal_space="TANGENT")
        print("BAKED", key, flush=True)
    for mat in sources:
        route_high_material(mat, None)
        for label in ("Bake emissions", "Bake roughness and metallic"):
            if label in mat.node_tree.nodes:
                mat.node_tree.nodes.remove(mat.node_tree.nodes[label])
    pixels = np.empty(width * width * 4, dtype=np.float32)
    occlusion = np.empty_like(pixels)
    maps["Stinger_ORM"].pixels.foreach_get(pixels)
    maps["Stinger_AO"].pixels.foreach_get(occlusion)
    pixels[0::4] = occlusion[0::4]
    maps["Stinger_ORM"].pixels.foreach_set(pixels)
    bpy.data.images.remove(maps.pop("Stinger_AO"))
    for name, img in maps.items():
        save(img, directory, name)
    return maps


def game_material(maps):
    mat = bpy.data.materials.new("T2_Stinger_PBR")
    mat.use_nodes = True
    mat.use_backface_culling = True
    nodes, link = mat.node_tree.nodes, mat.node_tree.links.new
    surface = nodes.get("Principled BSDF")
    textures = {}
    for i, (name, image_data) in enumerate(maps.items()):
        node = nodes.new("ShaderNodeTexImage")
        node.name = name
        node.label = name
        node.image = image_data
        node.location = (-630, 400 - i * 290)
        textures[name] = node
    link(textures["Stinger_BaseColor"].outputs["Color"], surface.inputs["Base Color"])
    normal = nodes.new("ShaderNodeNormalMap")
    normal.uv_map = "UVMap"
    normal.location = (-260, 145)
    link(textures["Stinger_Normal"].outputs["Color"], normal.inputs["Color"])
    link(normal.outputs["Normal"], surface.inputs["Normal"])
    split = nodes.new("ShaderNodeSeparateColor")
    split.location = (-280, -155)
    link(textures["Stinger_ORM"].outputs["Color"], split.inputs["Color"])
    link(split.outputs["Green"], surface.inputs["Roughness"])
    link(split.outputs["Blue"], surface.inputs["Metallic"])
    gltf = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
    gltf.interface.new_socket(name="Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    occlusion = nodes.new("ShaderNodeGroup")
    occlusion.node_tree = gltf
    occlusion.location = (340, -260)
    link(split.outputs["Red"], occlusion.inputs["Occlusion"])
    link(textures["Stinger_Emission"].outputs["Color"], surface.inputs["Emission Color"])
    surface.inputs["Emission Strength"].default_value = 1.0
    return mat


def ground_plane(parent):
    mesh = bpy.data.meshes.new("Cyc seamless floor")
    mesh.from_pydata([(-100, -100, -.002), (100, -100, -.002), (100, 100, -.002),
                      (-100, 100, -.002)], [], [(0, 1, 2, 3)])
    floor = bpy.data.objects.new("Studio floor", mesh)
    mat = bpy.data.materials.new("Studio slate")
    mat.use_nodes = True
    surface = mat.node_tree.nodes.get("Principled BSDF")
    surface.inputs["Base Color"].default_value = (.038, .046, .057, 1)
    surface.inputs["Roughness"].default_value = .77
    mesh.materials.append(mat)
    parent.objects.link(floor)
    return floor


def studio(parent):
    def area(name, at, center, energy, size, color, shape="DISK", size_y=1):
        light = bpy.data.lights.new(name, type="AREA")
        light.energy = energy
        light.color = color
        light.shape = shape
        light.size = size
        if shape == "RECTANGLE":
            light.size_y = size_y
        obj = bpy.data.objects.new(name, light)
        parent.objects.link(obj)
        obj.location = at
        obj.rotation_euler = (Vector(center) - obj.location).to_track_quat("-Z", "Y").to_euler()
    area("Large key", (2.1, 2.4, 5.0), (0, .2, .5), 650, 3.75, (1, .91, .79))
    area("Long soft strip", (-1.6, -2.0, 3.4), (0, .28, 1), 525, 4.0, (.71, .86, 1), "RECTANGLE", 1.4)
    area("Sidelight", (-3.5, 1.0, 2.8), (0, 0, 1), 260, 2.9, (.71, .87, 1))
    area("Bounce", (1.6, -.8, 2.4), (0, -.3, 1), 56, 1.55, (1, .90, .77))
    cameras = {}
    for name, at, focus, scale in [
        ("front", (4.38, 5.39, 3.72), (0, .63, .93), 4.30),
        ("profile", (7.0, .88, 2.36), (0, .68, .93), 4.75),
        ("rear", (-4.2, -4.7, 3.13), (0, .30, .94), 4.12),
        ("muzzle", (1.40, 4.1, 1.97), (0, 1.42, 1.04), 2.30),
    ]:
        lens = bpy.data.cameras.new(name)
        lens.type = "ORTHO"
        lens.ortho_scale = scale
        camera = bpy.data.objects.new(name, lens)
        parent.objects.link(camera)
        camera.location = at
        camera.rotation_euler = (Vector(focus) - camera.location).to_track_quat("-Z", "Y").to_euler()
        cameras[name] = camera
    return cameras


def renders(scene, cameras, directory, draft):
    scene.cycles.samples = 20 if draft else 48
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1040 if draft else 1480
    scene.render.resolution_y = 760 if draft else 1060
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.view_settings.exposure = -.65
    bpy.ops.wm.save_as_mainfile(filepath=str(directory / "stinger_max.blend"))
    for name, camera in cameras.items():
        scene.camera = camera
        scene.render.filepath = str(directory / f"blender-{name}.png")
        bpy.ops.render.render(write_still=True)
    scene.camera = cameras["front"]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--size", type=int, default=4096)
    parser.add_argument("--draft", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    directory = args.output.resolve()
    directory.mkdir(exist_ok=True, parents=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = cpu_setup(args.size)
    high_parent, template = build.build()
    game = build.collection("02 • STINGER / game assembly", scene.collection)
    temporary = build.collection("Bake scratch", scene.collection)
    staging = build.collection("03 • STUDIO / review cameras", scene.collection)
    floor = ground_plane(staging)

    # Pack each moving subassembly into its own part of the shared texture atlas.
    layout = [(0, 0, .5, .5), (.5, 0, .5, .34), (0, .5, .5, .5),
              (.5, .5, .5, .5), (.5, .34, .5, .16)]
    game_parts = {}
    for group, tile in zip(build.GROUPS, layout):
        obj = join([evaluated_copy(part, game) for part in build.PARTS[group]["game"]], group)
        unwrap(obj, tile)
        game_parts[group] = obj
        print("GAME", group, len(obj.data.polygons), "polygons", flush=True)
    high = join([evaluated_copy(part, temporary) for part in high_parent.all_objects], "High bake source")
    low = join([evaluated_copy(part, temporary) for part in game_parts.values()], "UV bake cage")
    print("HIGH", len(high.data.polygons), "polygons", flush=True)
    for obj in high_parent.all_objects:
        obj.hide_render = True
    for obj in template.all_objects:
        obj.hide_render = True
    for obj in game_parts.values():
        obj.hide_render = True
    maps = bake_maps(args.size, directory, low, high, floor)
    bpy.data.objects.remove(high, do_unlink=True)
    bpy.data.objects.remove(low, do_unlink=True)
    bpy.data.collections.remove(temporary)
    for obj in list(template.all_objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for child in list(template.children):
        bpy.data.collections.remove(child)
    bpy.data.collections.remove(template)

    material = game_material(maps)
    for obj in game_parts.values():
        obj.hide_render = False
        obj.data.materials.clear()
        obj.data.materials.append(material)
        for polygon in obj.data.polygons:
            polygon.material_index = 0
    make_pivots(game, game_parts)
    for obj in high_parent.all_objects:
        obj.hide_set(True)
        obj.hide_render = False
    high_parent.hide_render = True
    select(list(game.all_objects))
    bpy.ops.export_scene.gltf(filepath=str(directory / "stinger_max.glb"), export_format="GLB",
                              use_selection=True, export_animations=False, export_tangents=True,
                              export_yup=True)
    cameras = studio(staging)
    floor.hide_render = False
    scene.camera = cameras["front"]
    select([game_parts["Pitch"]])
    for area in bpy.context.screen.areas:
        if area.type == "VIEW_3D":
            area.spaces.active.region_3d.view_rotation = scene.camera.rotation_euler.to_quaternion()
            area.spaces.active.region_3d.view_location = (0, .50, .79)
            area.spaces.active.region_3d.view_distance = 5.7
            area.spaces.active.clip_end = 48
            area.spaces.active.overlay.show_overlays = False
            area.spaces.active.shading.type = "MATERIAL"
    renders(scene, cameras, directory, args.draft)


if __name__ == "__main__":
    main()
