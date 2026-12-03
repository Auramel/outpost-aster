"""Refine the canyon and sculpt the existing nest skins in Blender 5.3.

Blender --background --python art_source/environment_01/build_canyon.py
For a separate asset staging tree add -- --project PATH --output PATH.
The output meshes use the original origin and metres, with Y-up on export.
"""

import argparse
import math
from pathlib import Path
from random import Random
import sys

import bmesh
import bpy
from mathutils import Vector, noise


ROOT = Path(__file__).resolve().parents[2]
ARGS = argparse.ArgumentParser()
ARGS.add_argument("--project", type=Path, default=ROOT)
ARGS.add_argument("--output", type=Path, default=ROOT)
OPTIONS = ARGS.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
SOURCE = OPTIONS.project / "assets/art"
MODELS = OPTIONS.output / "assets/art/models/environment_01/canyon"
BLENDS = OPTIONS.output / "art_source/environment_01"
STRATA = ("canyon_ridge", "canyon_spur", "canyon_cut")
SCREE = ("eroded_boulder_1", "eroded_boulder_2", "eroded_boulder_3")
PASSAGE = ((0, 0), (-.25, 2.15), (.68, 4.55), (3.24, 6.74), (6.23, 8.30), (7.45, 10.23))
OPENING = ((-2.63, -.83), (-2.46, 1.37), (-1.89, 2.74), (-.68, 3.46),
           (.86, 3.34), (1.96, 2.60), (2.43, 1.22), (2.51, -.79))
OUTLINE = ((-11.4, -.86), (-9.75, 2.20), (-6.90, 5.14), (-2.76, 7.40),
           (2.41, 7.66), (7.88, 5.84), (11.64, 3.51), (14.15, -.86))
TAU = math.tau


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name, color, roughness, maps=None):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    shader = nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = roughness
    if maps is None:
        return mat
    for role, filename in maps.items():
        texture = nodes.new("ShaderNodeTexImage")
        texture.name = role
        image = bpy.data.images.load(str(SOURCE / "materials" / filename), check_existing=True)
        if role != "Base Color":
            image.colorspace_settings.name = "Non-Color"
        texture.image = image
        if role == "Normal":
            tangent = nodes.new("ShaderNodeNormalMap")
            tangent.inputs["Strength"].default_value = .42 if "Membrane" not in name else .28
            mat.node_tree.links.new(texture.outputs["Color"], tangent.inputs["Color"])
            mat.node_tree.links.new(tangent.outputs["Normal"], shader.inputs["Normal"])
        elif role == "Occlusion":
            if "glTF Material Output" not in bpy.data.node_groups:
                group = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
                group.interface.new_socket(name="Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
            outlet = nodes.new("ShaderNodeGroup")
            outlet.node_tree = bpy.data.node_groups["glTF Material Output"]
            mat.node_tree.links.new(texture.outputs["Color"], outlet.inputs["Occlusion"])
        else:
            mat.node_tree.links.new(texture.outputs["Color"], shader.inputs[role])
    return mat


def texture_uv(mesh):
    uv = mesh.uv_layers.new(name="StoneUV")
    for polygon in mesh.polygons:
        # Project each bed at a common world scale even around fractured roof faces.
        normal = polygon.normal
        axis = max(range(3), key=lambda index: abs(normal[index]))
        for index in polygon.loop_indices:
            p = mesh.vertices[mesh.loops[index].vertex_index].co
            if axis == 2:
                pair = (p.x + .21 * p.y, p.y)
            elif axis == 1:
                pair = (p.x + .10 * p.z, p.z)
            else:
                pair = (p.y + .10 * p.z, p.z)
            uv.data[index].uv = (pair[0] * .34, pair[1] * .32)


def create(name, vertices, faces, materials, tags=None, colors=None, with_uv=True, relax=0):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, (), faces)
    mesh.validate()
    mesh.update()
    shape = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(shape)
    for slot in materials:
        mesh.materials.append(slot)
    if tags is not None:
        for poly in mesh.polygons:
            poly.material_index = tags[poly.index]
    # Merge patch corners so normals run across the layered cave skins.
    surface = bmesh.new()
    surface.from_mesh(mesh)
    bmesh.ops.remove_doubles(surface, verts=list(surface.verts), dist=.00003)
    bmesh.ops.dissolve_degenerate(surface, edges=list(surface.edges), dist=.000005)
    for _ in range(relax):
        soften = [v for v in surface.verts if v.co.z > .05 and not v.is_boundary]
        bmesh.ops.smooth_vert(surface, verts=soften, factor=.21,
                             use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bmesh.ops.recalc_face_normals(surface, faces=list(surface.faces))
    bmesh.ops.triangulate(surface, faces=list(surface.faces), quad_method='BEAUTY', ngon_method='BEAUTY')
    surface.to_mesh(mesh)
    surface.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    if with_uv:
        texture_uv(mesh)
    if colors is not None:
        tint = mesh.color_attributes.new(name="Weathering", type="FLOAT_COLOR", domain="POINT")
        for vertex in mesh.vertices:
            tint.data[vertex.index].color = (*colors(vertex.co), 1)
    return shape


def sandstone_color(point):
    x, y, z = point
    rock = noise.fractal(point * .31, .68, 2.12, 3)
    bed_height = z + x * .088 + y * .065 + rock * .46
    bedding = .5 + .5 * math.sin(bed_height * 8.4)
    dark_shale = (.5 + .5 * math.sin(bed_height * 2.94 + .71)) ** 7
    rim = max(0, 1 - abs(z) * .81)
    shade = .86 + .21 * rock + .21 * bedding - .20 * dark_shale
    return (shade + .06 * rim, shade * (.94 + .07 * rim), shade * (.84 + .14 * rim))


def import_single(key):
    prior = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(SOURCE / "models" / f"{key}.glb"))
    imported = [obj for obj in bpy.data.objects if obj not in prior]
    meshes = [obj for obj in imported if obj.type == "MESH"]
    assert len(meshes) == 1, (key, meshes)
    obj = meshes[0]
    transform = obj.matrix_world.copy()
    shell = bmesh.new()
    shell.from_mesh(obj.data)
    bmesh.ops.transform(shell, matrix=transform, verts=list(shell.verts))
    for node in imported:
        bpy.data.objects.remove(node, do_unlink=True)
    bmesh.ops.remove_doubles(shell, verts=list(shell.verts), dist=.00005)
    bmesh.ops.recalc_face_normals(shell, faces=list(shell.faces))
    return shell


def refine(old_key, name, stone, small=False):
    surface = import_single(old_key)
    lower = [min(v.co[axis] for v in surface.verts) for axis in range(3)]
    upper = [max(v.co[axis] for v in surface.verts) for axis in range(3)]
    # Use the established rock footprint, then refine the coarse silhouette with
    # a softer base pass and concentrated bedding breaks around the hard ledges.
    bmesh.ops.smooth_vert(surface, verts=list(surface.verts), factor=.15,
                         use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bmesh.ops.subdivide_edges(surface, edges=list(surface.edges), cuts=1,
                             use_grid_fill=True)
    surface.normal_update()
    for vertex in surface.verts:
        position = vertex.co.copy()
        frequency = 3.8 if small else .69
        volume = noise.fractal(position * frequency, .72, 2.2, 4)
        channels = noise.ridged_multi_fractal(position * (frequency * .73), .8, 2.1, 3, 1.04, 1.47)
        bed = position.z + .08 * position.x + .065 * position.y + volume * (.055 if small else .32)
        flakes = max(0, math.sin(bed * (31 if small else 9.2))) ** 5
        shape = (volume * .62 + (channels - 1.0) * .34 + flakes * .46 - .10)
        vertex.co += vertex.normal * shape * (.075 if small else .39)
    mesh_lower = [min(v.co[axis] for v in surface.verts) for axis in range(3)]
    mesh_upper = [max(v.co[axis] for v in surface.verts) for axis in range(3)]
    for vertex in surface.verts:
        for axis in range(3):
            relative = (vertex.co[axis] - mesh_lower[axis]) / (mesh_upper[axis] - mesh_lower[axis])
            vertex.co[axis] = lower[axis] + (upper[axis] - lower[axis]) * relative
    surface.verts.index_update()
    coordinates = [v.co.copy() for v in surface.verts]
    faces = [tuple(v.index for v in face.verts) for face in surface.faces]
    surface.free()
    return create(name, coordinates, faces, [stone], colors=sandstone_color)


def smoothstep(start, end, value):
    u = min(1.0, max(0.0, (value - start) / (end - start)))
    return u * u * (3 - 2 * u)


def cave_instance(number, stone):
    inner, outer = [], []
    for row, (x, z) in enumerate(PASSAGE):
        ring_in, ring_out = [], []
        for edge, (opening, rock) in enumerate(zip(OPENING, OUTLINE)):
            wave = math.sin(row * 1.06 + edge * .64 + number * 1.84)
            high = smoothstep(-.7, 2.0, opening[1])
            spread = .96 + math.sin(row * .77 + .21) * .15
            setback = math.sin(edge * 1.14 + row * .52 + number * .70) * 1.25
            ring_in.append(Vector((x + opening[0], -z, opening[1] + wave * high * .16)))
            ring_out.append(Vector((x * .62 + rock[0] * spread, -(z + setback), rock[1] + wave * high * .88)))
        inner.append(ring_in)
        outer.append(ring_out)
    ledges = (-1.65, -2.15, -1.36, -.60, -1.82, -1.02, -2.32, -1.90)
    brow = []
    for edge, depth in enumerate(ledges):
        lip = inner[0][edge].lerp(outer[0][edge], .38 + .14 * math.sin(edge * 2.5))
        lip.y = -(depth + .35 * math.sin(edge * 2.8 + number * 1.1))
        brow.append(lip)

    vertices, faces = [], []

    def masonry(a, b, c, d, amplitude, outward, segments=4):
        offset = len(vertices)
        normal = (b - a).cross(d - a).normalized()
        if normal.dot(outward) < 0:
            normal = -normal
            reverse = True
        else:
            reverse = False
        for row in range(segments + 1):
            v = row / segments
            for column in range(segments + 1):
                u = column / segments
                p = a.lerp(b, u).lerp(d.lerp(c, u), v)
                ripple = noise.fractal(p * .51 + Vector((number, 0, 0)), .76, 2.0, 4)
                bedding = p.z * 6.46 - p.x * .66 + p.y * .21 + ripple * 1.47
                crest = smoothstep(.18, .72, math.sin(bedding))
                fracture = max(0, math.sin(bedding + 1.77)) ** 7
                grain = noise.ridged_multi_fractal(p * .84, .83, 2.13, 3, 1.02, 1.36)
                depth = (ripple * .68 + crest * .59 - fracture * .42 + (grain - .75) * .28 - .14) * amplitude
                # Zero displacement at module borders carries the joined rim and
                # original entrance profile over to every variant.
                p += normal * depth * math.sin(math.pi * u) * math.sin(math.pi * v)
                vertices.append(p)
        step = segments + 1
        for row in range(segments):
            for column in range(segments):
                start = offset + row * step + column
                face = (start, start + 1, start + step + 1, start + step)
                faces.append(tuple(reversed(face)) if reverse else face)

    for edge in range(len(OPENING) - 1):
        next_edge = edge + 1
        opening = Vector((OPENING[edge][0] + OPENING[next_edge][0], 0,
                          OPENING[edge][1] + OPENING[next_edge][1] - .64))
        for row in range(len(PASSAGE) - 1):
            masonry(inner[row][edge], inner[row + 1][edge], inner[row + 1][next_edge], inner[row][next_edge],
                    .083, -opening)
            masonry(outer[row][edge], outer[row + 1][edge], outer[row + 1][next_edge], outer[row][next_edge],
                    .76, opening)
        masonry(inner[0][edge], inner[0][next_edge], brow[next_edge], brow[edge], .37, Vector((0, 1, 0)))
        masonry(brow[edge], brow[next_edge], outer[0][next_edge], outer[0][edge], .66, Vector((0, 1, 0)))
        masonry(inner[-1][edge], inner[-1][next_edge], outer[-1][next_edge], outer[-1][edge],
                .31, Vector((0, -1, 0)))
        void = Vector((PASSAGE[-1][0], -PASSAGE[-1][1], -.84))
        index = len(vertices)
        vertices.extend((inner[-1][edge], void, inner[-1][next_edge]))
        faces.append((index, index + 1, index + 2))
    def cave_color(point):
        depth = -point.y
        axis = PASSAGE[-1][0]
        for (start_x, start_z), (end_x, end_z) in zip(PASSAGE, PASSAGE[1:]):
            if depth <= end_z:
                t = max(0, (depth - start_z) / (end_z - start_z))
                axis = start_x + t * (end_x - start_x)
                break
        within_recess = (1 - smoothstep(2.6, 3.6, abs(point.x - axis))) * (1 - smoothstep(3.35, 4.0, point.z))
        cover = within_recess * (.13 + .59 * smoothstep(-1.3, 10.1, depth))
        return tuple(channel * (1 - cover) for channel in sandstone_color(point))

    return create(f"Cave{number + 1:02d}", vertices, faces, [stone], colors=cave_color, relax=3)


def nest_variant(variant, materials):
    seed = Random(89215 + variant * 577)
    vertices, faces, tags = [], [], []
    turned = variant * .68
    bed = ((.0, -.26), (.22, -.249), (.61, -.208), (.99, -.114), (1.30, .061), (1.55, .34),
           (1.72, .522), (1.86, .445), (2.03, .254), (2.24, .083), (2.44, -.179), (2.64, -.41))
    divisions = 72
    pores = ((1.45, -.28, .42, .285), (-1.25, .75, .35, .261), (.76, 1.26, .29, .192),
             (-.42, -1.50, .26, .165))
    chambers = tuple((x * math.cos(turned) - y * math.sin(turned),
                      x * math.sin(turned) + y * math.cos(turned), span, depth)
                     for x, y, span, depth in pores)

    def form_radius(u):
        index = min(int(u), len(bed) - 2)
        f = u - index
        p0 = Vector(bed[max(index - 1, 0)])
        p1, p2 = Vector(bed[index]), Vector(bed[index + 1])
        p3 = Vector(bed[min(index + 2, len(bed) - 1)])
        return (2 * p1 + (p2 - p0) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f
                + (3 * p1 - p0 - 3 * p2 + p3) * f * f * f) * .5

    skin_rows = (len(bed) - 1) * 2 + 1
    skin_center = len(vertices)
    vertices.append(Vector((0, 0, bed[0][1])))
    pit_depths = []
    for row in range(1, skin_rows):
        radius, height = form_radius(row * .5)
        for step in range(divisions):
            angle = step / divisions * TAU + turned
            crest = max(0, math.cos(angle * 17 - row * .12)) ** 4
            edge_peel = smoothstep(1.70, 2.64, radius)
            angle_warp = .046 * math.cos(angle * 5 + turned) + .043 * math.sin(angle * 9 - row * .12)
            r = radius * (1 + angle_warp * (.51 + edge_peel))
            x = math.cos(angle) * r
            y = math.sin(angle) * r * .87
            pit = max(depth * math.exp(-((x - px) ** 2 + (y - py) ** 2) / (span * span))
                      for px, py, span, depth in chambers)
            z = height - pit + (crest * .044 + math.sin(angle * 3 - turned) * .052) * radius
            z += edge_peel * (.13 * math.cos(angle * 4 + .62) + .081 * math.sin(angle * 11))
            vertices.append(Vector((x, y, z)))
            pit_depths.append(pit)
    for step in range(divisions):
        faces.append((skin_center, 1 + step, 1 + (step + 1) % divisions))
        tags.append(0)
    for row in range(skin_rows - 2):
        for step in range(divisions):
            a = 1 + row * divisions + step
            b = 1 + row * divisions + (step + 1) % divisions
            faces.append((a, a + divisions, b + divisions, b))
            pit = max(pit_depths[a - 1], pit_depths[a + divisions - 1])
            tags.append(0 if row > 17 or row < 7 or pit > .16 else 1)

    def tapered_fiber(points, widths, material_index, edges=8):
        start = len(vertices)
        for index, (point, radius) in enumerate(zip(points, widths)):
            tangent = points[min(index + 1, len(points) - 1)] - points[max(index - 1, 0)]
            bitangent = tangent.cross(Vector((0, 0, 1))).normalized()
            up = bitangent.cross(tangent.normalized()).normalized()
            for step in range(edges):
                angle = step / edges * TAU
                vertices.append(point + radius * (math.cos(angle) * bitangent + math.sin(angle) * up))
        for row in range(len(points) - 1):
            for step in range(edges):
                a = start + row * edges + step
                b = start + row * edges + (step + 1) % edges
                faces.append((a, b, b + edges, a + edges))
                tags.append(material_index)
        faces.extend([tuple(reversed(range(start, start + edges))),
                      tuple(range(len(vertices) - edges, len(vertices)))])
        tags.extend([material_index, material_index])

    for i in range(25):
        angle = TAU * (i + seed.uniform(-.26, .26)) / 25 + turned
        reach = seed.uniform(1.95, 2.64)
        surge = seed.uniform(.43, .73)
        spin = seed.uniform(.10, .29)
        points = []
        for step in range(13):
            u = step / 12
            radius = .72 + (reach - .72) * u
            bend = angle + spin * math.sin(u * math.pi + i)
            arch = math.sin(u * math.pi) ** 2 * surge
            points.append(Vector((math.cos(bend) * radius, math.sin(bend) * radius * .85,
                                  -.14 + arch - .11 * u)))
        root = seed.uniform(.06, .145)
        tapered_fiber(points, [root * math.sin(.13 + v * .24) ** .70 * (1 - v / 13.2) + .005
                              for v in range(13)], 1 if i % 4 else 2, edges=10)

    for i in range(11 + variant):
        n = len(vertices)
        angle = i * 2.39996 + turned
        radial = .12 + .86 * math.sqrt(i / (10 + variant))
        center = Vector((math.cos(angle) * radial, math.sin(angle) * radial * .83, -.041))
        size = seed.uniform(.135, .30) * (1.13 if i < 3 else 1)
        lean = seed.uniform(-.28, .32)
        # Pearl chambers are tapered and ridged with closed poles.
        count = 16
        cap = len(vertices)
        vertices.append(center + Vector((-lean * size, 0, -.65 * size)))
        for row in range(1, 11):
            v = row / 11
            width = math.sin(math.pi * v) ** .72 * (1.02 - v * .23)
            for column in range(count):
                phase = column / count * TAU
                shell = width * (1 + .055 * math.cos(8 * phase + v * 3.2))
                vertices.append(center + Vector((math.cos(phase) * size * shell + lean * (2 * v - 1) * size,
                    math.sin(phase) * size * shell * .89, size * (v * 2.49 - .65))))
        crown = len(vertices)
        vertices.append(center + Vector((lean * size, 0, size * 1.84)))
        for column in range(count):
            next_column = (column + 1) % count
            faces.append((cap, n + 1 + next_column, n + 1 + column))
            tags.append(3)
            for row in range(9):
                a = n + 1 + row * count
                faces.append((a + column, a + next_column, a + count + next_column, a + count + column))
                tags.append(3)
            end = n + 1 + 9 * count
            faces.append((end + column, end + next_column, crown))
            tags.append(3)
    # Clamp spread by fitting the entire contact skin to the former bounds.
    vertices = [Vector((x * .89, y * .91, z)) for x, y, z in vertices]

    def tissue_color(point):
        flake = noise.fractal(point * 4.0, .72, 2.1, 3)
        amber = .56 + .18 * flake + .36 * smoothstep(-.14, .52, point.z)
        vein = .06 * math.sin(19 * point.x + 23 * point.z + 7 * flake) * smoothstep(.16, .6, point.z)
        return (amber * .94 + vein, amber * (.68 + .18 * flake) + vein, amber * .39 + vein * .25)

    return create(f"Nest{variant + 1:02d}", vertices, faces, materials, tags, tissue_color)


def horizon():
    shape = import_single("canyon_horizon")
    bmesh.ops.smooth_vert(shape, verts=list(shape.verts), factor=.16,
                         use_axis_x=False, use_axis_y=False, use_axis_z=True)
    bmesh.ops.rotate_edges(shape, edges=[edge for edge in shape.edges if edge.is_manifold and
                                        edge.calc_face_angle(2.0) < .07 and edge.index % 27 == 0])
    shape.verts.index_update()
    ground = material("Outer canyon terrane", (.21, .15, .108), .94)
    mesh = create("Horizon", [v.co.copy() for v in shape.verts],
                  [tuple(v.index for v in face.verts) for face in shape.faces], [ground], with_uv=False)
    shape.free()
    return mesh


def save(name):
    bpy.ops.file.pack_all()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(BLENDS / f"{name}.blend"))
    bpy.ops.export_scene.gltf(filepath=str(MODELS / f"{name}.glb"), export_format="GLB",
                              export_yup=True, export_tangents=name != "canyon_topography", export_vertex_color="ACTIVE",
                              export_cameras=False, export_lights=False)
    for obj in bpy.context.scene.objects:
        obj.data.calc_loop_triangles()
        print(f"ASTER CANYON {obj.name} triangles={len(obj.data.loop_triangles)} surfaces={len(obj.data.materials)}")


MODELS.mkdir(parents=True, exist_ok=True)
BLENDS.mkdir(parents=True, exist_ok=True)
reset()
stone = material("Eolian sandstone", (.55, .38, .25), .90, {
    "Base Color": "canyon_sandstone.jpg",
    "Normal": "canyon_sandstone_normal.png",
    "Roughness": "canyon_sandstone_roughness.png",
})
for index, key in enumerate(STRATA):
    refine(key, f"Ridge{index + 1:02d}", stone)
for index, key in enumerate(SCREE):
    refine(key, f"Scree{index + 1:02d}", stone, small=True)
for index in range(12):
    cave_instance(index, stone)
bpy.ops.outliner.orphans_purge(do_recursive=True)
save("canyon_geology")

reset()
membrane_maps = {"Normal": "dune_chitin_normal.png", "Occlusion": "dune_siege_occlusion.png"}
organics = [
    material("Silicified scar", (.12, .060, .036), .90, {**membrane_maps, "Base Color": "dune_chitin.png"}),
    material("Amber chitin", (.27, .103, .034), .60, {**membrane_maps, "Base Color": "dune_chitin.png"}),
    material("Anchoring Membrane", (.39, .219, .087), .51, {**membrane_maps, "Base Color": "dune_chitin.png"}),
    material("Mineralized chamber", (.63, .34, .119), .41, membrane_maps),
]
for index in range(3):
    nest_variant(index, organics)
save("nest_colony")
reset()
horizon()
save("canyon_topography")
