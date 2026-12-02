"""Model the revision-01 logistics station and flush command deck in Blender."""

import math
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]
MATERIALS = ROOT / "assets/art/materials"
MODELS = ROOT / "assets/art/models"
SOURCE = ROOT / "art_source"


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0


def finish(name, rgb, roughness, metallic, maps="", emission=0):
    material = bpy.data.materials.new(name)
    material.diffuse_color = (*rgb, 1)
    material.use_nodes = True
    tree = material.node_tree
    shader = tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    if maps:
        # Keep the project's finish in the editable source and share those same maps in Godot.
        for channel, filename, x, y in (
            ("albedo", maps + ".jpg", -650, 400),
            ("normal", maps + "_normal.png", -650, 100),
            ("roughness", maps + "_roughness.png", -650, -210),
        ):
            image = bpy.data.images.load(str(MATERIALS / filename), check_existing=True)
            image.colorspace_settings.name = "sRGB" if channel == "albedo" else "Non-Color"
            image.pack()
            texture = tree.nodes.new("ShaderNodeTexImage")
            texture.label = channel
            texture.location = (x, y)
            texture.image = image
            if channel == "albedo":
                tint = tree.nodes.new("ShaderNodeMixRGB")
                tint.blend_type = "MULTIPLY"
                tint.inputs[0].default_value = 1
                tint.inputs[2].default_value = (*rgb, 1)
                tree.links.new(texture.outputs["Color"], tint.inputs[1])
                tree.links.new(tint.outputs[0], shader.inputs["Base Color"])
            elif channel == "normal":
                normal = tree.nodes.new("ShaderNodeNormalMap")
                normal.inputs["Strength"].default_value = .66
                tree.links.new(texture.outputs["Color"], normal.inputs["Color"])
                tree.links.new(normal.outputs[0], shader.inputs["Normal"])
            else:
                tree.links.new(texture.outputs["Color"], shader.inputs["Roughness"])
    if emission:
        shader.inputs["Emission Color"].default_value = (*rgb, 1)
        shader.inputs["Emission Strength"].default_value = emission
    material["finish_rgb"] = rgb
    material["roughness"] = roughness
    return material


def mesh(name, vertices, faces, material, bevel=0):
    data = bpy.data.meshes.new(name)
    data.from_pydata([(x, -z, y) for x, y, z in vertices], [], faces)
    data.update()
    topology = bmesh.new()
    topology.from_mesh(data)
    bmesh.ops.recalc_face_normals(topology, faces=list(topology.faces))
    topology.to_mesh(data)
    topology.free()
    uv = data.uv_layers.new(name="Finish")
    for polygon in data.polygons:
        axes = sorted(range(3), key=lambda axis: abs(polygon.normal[axis]))[:2]
        for index in polygon.loop_indices:
            coordinate = data.vertices[data.loops[index].vertex_index].co
            uv.data[index].uv = (coordinate[axes[0]] * .72, coordinate[axes[1]] * .72)
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    data.materials.append(material)
    if bevel:
        edge = obj.modifiers.new("Machined edge breaks", "BEVEL")
        edge.width = bevel
        edge.segments = 2
        edge.limit_method = "ANGLE"
        edge.harden_normals = True
        weights = obj.modifiers.new("Face-weighted normals", "WEIGHTED_NORMAL")
        weights.keep_sharp = True
    return obj


def loft(name, sections, material, bevel=.012):
    vertices = [vertex for section in sections for vertex in section]
    count = len(sections[0])
    faces = [tuple(range(count))]
    for section in range(len(sections) - 1):
        start = section * count
        faces.extend((start + index, start + (index + 1) % count,
                      start + count + (index + 1) % count, start + count + index)
                     for index in range(count))
    faces.append(tuple(range(len(vertices) - count, len(vertices))))
    return mesh(name, vertices, faces, material, bevel)


def face_panel(name, outline, front, depth, material, bevel=.008):
    return loft(name, [[(x, y, z) for x, y in outline] for z in (front - depth, front)], material, bevel)


def slab(name, x, z, width, length, low, high, material, chamfer=.04, bevel=.007):
    half_width, half_length = width * .5, length * .5
    contour = [
        (-half_width + chamfer, -half_length), (half_width - chamfer, -half_length),
        (half_width, -half_length + chamfer), (half_width, half_length - chamfer),
        (half_width - chamfer, half_length), (-half_width + chamfer, half_length),
        (-half_width, half_length - chamfer), (-half_width, -half_length + chamfer),
    ]
    return loft(name, [[(x + px, height, z + pz) for px, pz in contour] for height in (low, high)], material, bevel)


def cylinder(name, start, end, radius, material, sides=12):
    origin, tip = Vector(start), Vector(end)
    axis = (tip - origin).normalized()
    right = axis.cross(Vector((0, 0, 1)) if abs(axis.z) < .95 else Vector((0, 1, 0))).normalized()
    up = axis.cross(right)
    profile = [radius * (right * math.cos(index * math.tau / sides) + up * math.sin(index * math.tau / sides))
               for index in range(sides)]
    return loft(name, [[tuple(center + offset) for offset in profile] for center in (origin, tip)], material, .001)


def warehouse():
    reset()
    armor = finish("AsterWarehouseArmor", (.35, .39, .32), .76, .23, "canyon_armor")
    frame = finish("AsterWarehouseFrame", (.18, .19, .19), .75, .40, "parkerized")
    hatch = finish("AsterWarehouseHatch", (.46, .42, .30), .72, .20, "painted")
    steel = finish("AsterWarehouseSteel", (.56, .57, .51), .60, .46, "canyon_armor")
    rubber = finish("AsterWarehouseSeals", (.070, .075, .073), .94, .02, "polymer")
    caution = finish("AsterWarehouseCaution", (.79, .53, .19), .79, .05)
    prism = finish("AsterWarehouseSignal", (.68, .84, .71), .53, .08, emission=.6)
    slab("Sealed skirt", 0, -.015, 2.45, 1.43, .025, .16, frame, .13)
    for x in (-.96, .96):
        slab("Load-bearing foot", x, -.01, .43, 1.26, 0, .13, steel, .08)
    slab("Rear pressure shell", 0, -.30, 2.28, .83, .14, 1.18, armor, .14)
    slab("Continuous roof pressing", 0, -.03, 2.45, 1.38, 1.13, 1.30, armor, .16)

    # The center has an open dock throat, recessed roller bed and two guides.
    slab("Transfer tray", 0, .36, 1.06, .83, .185, .36, frame, .09)
    center_back = [(-.47, .31), (.47, .31), (.47, .96), (.34, 1.08), (-.34, 1.08), (-.47, .96)]
    face_panel("Cargo throat backplate", center_back, .24, .038, rubber)
    for step in range(8):
        z = .29 + step * .055
        cylinder("Powered transfer roller %02d" % step, (-.44, .35, z), (.44, .35, z), .025, steel)
    for sign in (-1, 1):
        x = sign * .47
        slab("Roller bed guide", x, .49, .072, .53, .33, .415, hatch, .023)
        pts = [(sign * a, b) for a, b in ((.42, .16), (1.18, .16), (1.22, .29),
               (1.22, 1.08), (1.09, 1.19), (.50, 1.19), (.39, 1.02), (.39, .34))]
        face_panel("Armored service column", pts, .70, .64, armor, .028)
        gasket = [(sign * a, b) for a, b in ((.51, .28), (1.09, .28), (1.12, .39),
                  (1.12, .97), (1.06, 1.05), (.53, 1.05), (.48, .97), (.48, .39))]
        face_panel("Service hatch compression gasket", gasket, .721, .024, rubber)
        inset = [(sign * a, b) for a, b in ((.54, .31), (1.06, .31), (1.09, .41),
                 (1.09, .948), (1.04, 1.015), (.57, 1.015), (.51, .94), (.51, .41))]
        face_panel("Removable armored hatch", inset, .744, .030, hatch, .016)
        for y in (.39, .93):
            for x in (.57, 1.035):
                cylinder("Captive fastener", (sign * x, y, .743), (sign * x, y, .754), .022, steel, 8)
        x = sign * .87
        cylinder("Recessed hatch handle", (x - .118, .61, .758), (x + .118, .61, .758), .016, frame)
        for x in (sign * .754, sign * .986):
            cylinder("Handle standoff", (x, .61, .73), (x, .61, .760), .021, steel)
        for y in (.726, .774, .822, .87):
            vent = [(sign * a, y + b) for a, b in ((.64, 0), (1.01, 0), (1.029, .017), (.661, .019))]
            face_panel("Recess vent", vent, .749, .009, frame, .002)
        for z in (-.58, .48):
            cylinder("Lifting eye pin", (sign * 1.15, 1.216, z), (sign * 1.221, 1.216, z), .039, steel)
        for index in range(3):
            offset = sign * (.28 + index * .113)
            stripe = [(offset - .052, .178), (offset + .018, .178), (offset + .058, .226), (offset - .013, .226)]
            face_panel("Loading threshold safety marking", stripe, .763, .002, caution, .001)
    dock = [(-.43, 1.075), (.43, 1.075), (.49, 1.16), (.42, 1.227), (-.42, 1.227), (-.49, 1.16)]
    face_panel("Loading header", dock, .704, .10, frame)
    slab("Top access panel", 0, -.21, 1.19, .68, 1.26, 1.303, frame, .08)
    for x in (-.183, -.059, .065, .189):
        for z in (-.42, -.14):
            cylinder("Hatch top captive bolt", (x, 1.299, z), (x, 1.306, z), .019, steel, 8)
    for x in (-.43, .43):
        face_panel("Dock contact strip", [(x - .025, .41), (x + .025, .41), (x + .025, .55), (x - .025, .55)], .743, .025, prism)
    export("logistics_station")


def command_deck():
    reset()
    backing = finish("AsterCommandSubfloor", (.15, .16, .15), .92, .08, "parkerized")
    plate = finish("AsterCommandDeck", (.43, .44, .41), .89, .10, "canyon_armor")
    steel = finish("AsterCommandFasteners", (.26, .27, .25), .84, .24, "canyon_armor")
    slab("Recessed deck backing", 0, 0, 8.70, 4.55, -.34, -.018, backing, .026)
    width, length = 8.70 / 6, 4.55 / 3
    for row in range(3):
        for column in range(6):
            x = (column - 2.5) * width
            z = (row - 1) * length
            slab("Flush plate %02d-%02d" % (row, column), x, z, width - .014, length - .014, -.030, 0, plate, .020, .003)
            for dx in (-.60, .60):
                for dz in (-.64, .64):
                    cylinder("Flush plate fastener", (x + dx, -.005, z + dz), (x + dx, .0007, z + dz), .016, steel, 8)
    export("command_room_deck")


def export(name):
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / (name + ".blend")))
    objects = list(bpy.context.scene.objects)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        for modifier in list(obj.modifiers):
            bpy.ops.object.modifier_apply(modifier=modifier.name)
        obj.select_set(False)
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    objects[0].name = name
    triangles = objects[0].modifiers.new("Game triangles", "TRIANGULATE")
    triangles.keep_custom_normals = True
    bpy.ops.object.modifier_apply(modifier=triangles.name)
    # Godot binds shared PBR finishes by name, so the GLB does not duplicate image maps.
    for material in objects[0].data.materials:
        shader = material.node_tree.nodes["Principled BSDF"]
        tree = material.node_tree
        for socket in ("Base Color", "Roughness", "Normal"):
            for link in list(shader.inputs[socket].links):
                tree.links.remove(link)
        shader.inputs["Base Color"].default_value = (*material["finish_rgb"], 1)
        shader.inputs["Roughness"].default_value = material["roughness"]
    bpy.ops.export_scene.gltf(filepath=str(MODELS / (name + ".glb")), export_format="GLB",
                              export_texcoords=True, export_normals=True, export_tangents=True,
                              export_yup=True, use_selection=True)


warehouse()
command_deck()
