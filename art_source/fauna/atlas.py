"""Shared Blender helpers from the project baking pipeline."""

from math import radians

import bpy


def select(objects, active=None):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = active or objects[0]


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

    # A thin facet meeting a smooth fold can have its tangent parallel to
    # the averaged vertex normal. Use the facet normal only on that triangle.
    mesh = obj.data
    mesh.calc_tangents()
    affected = [face for face in mesh.polygons
                if any(mesh.loops[i].tangent.length_squared < 1e-8 for i in face.loop_indices)]
    mesh.free_tangents()
    for face in affected:
        face.use_smooth = False
    if affected:
        mesh.update()
        print("Facet normal correction",obj.name,len(affected))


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


def save(img, directory, key):
    img.file_format = "PNG"
    img.filepath_raw = str(directory / (key + ".png"))
    img.save()
    img.pack()
