"""Model the fully upgraded fictional T-2 Stinger in Blender.

Blender axes are X across the emplacement, +Y toward the muzzle and +Z up.
Game dimensions are in metres. The neutral yaw, tilt and recoil axes meet at
(0, 0, 0.97). The barrel tip meets the existing game muzzle at Y=2.61.
"""

import bpy
import bmesh
from math import cos, pi, sin
from mathutils import Vector

PIVOT_Z = 0.97
FINISHES = {
    # Base paint, bare edge tint, coat roughness, metallic, emission amount.
    "Armor": ("#47525a", "#929a9d", 0.49, 0.06, 0.0),
    "Trim": ("#67747a", "#a1aaab", 0.47, 0.30, 0.0),
    "Chassis": ("#2d373e", "#6f797d", 0.54, 0.13, 0.0),
    "Steel": ("#687580", "#bac6c8", 0.28, 0.88, 0.0),
    "Graphite": ("#232830", "#555e61", 0.49, 0.28, 0.0),
    "Gasket": ("#1c2021", "#22292a", 0.69, 0.0, 0.0),
    "Amber coat": ("#a56231", "#9d8b73", 0.49, 0.12, 0.0),
    "Stencil": ("#b1b8b2", "#a0a8a6", 0.57, 0.0, 0.0),
    "Glass": ("#182e36", "#497484", 0.16, 0.47, 0.0),
    "Cyan diode": ("#4898ad", "#53afbf", 0.26, 0.15, 0.84),
    "Amber diode": ("#c58643", "#d9a25a", 0.35, 0.15, 0.91),
}
GROUPS = ("Fixed", "Yaw", "Pitch", "Recoil", "Magazine")
PARTS = {group: {"high": [], "game": []} for group in GROUPS}
MATERIALS = {}
COLLECTIONS = {}


def linear_rgba(hex_color):
    values = (value / 255 for value in bytes.fromhex(hex_color[1:]))
    return tuple(value / 12.92 if value < .04045 else ((value + .055) / 1.055) ** 2.4
                 for value in values) + (1.0,)


def shade(finish):
    if finish in MATERIALS:
        return MATERIALS[finish]
    color, edge, roughness, metal, intensity = FINISHES[finish]
    mat = bpy.data.materials.new(finish)
    mat.diffuse_color = linear_rgba(color)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    surface = nodes.get("Principled BSDF")
    surface.inputs["Metallic"].default_value = metal
    surface.inputs["Emission Strength"].default_value = intensity
    surface.inputs["Emission Color"].default_value = linear_rgba(color)
    geometry = nodes.new("ShaderNodeNewGeometry")
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 148
    noise.inputs["Detail"].default_value = 2.2
    link = mat.node_tree.links.new
    link(geometry.outputs["Position"], noise.inputs["Vector"])
    tone = nodes.new("ShaderNodeValToRGB")
    tone.color_ramp.elements[0].position = .12
    tone.color_ramp.elements[0].color = tuple(v * .79 for v in linear_rgba(color)[:3]) + (1.0,)
    tone.color_ramp.elements[1].position = .86
    tone.color_ramp.elements[1].color = linear_rgba(color)
    link(noise.outputs["Fac"], tone.inputs["Fac"])
    # Mineral film is stronger on horizontal faces and breaks up with broad patches.
    orientation = nodes.new("ShaderNodeSeparateXYZ")
    link(geometry.outputs["Normal"], orientation.inputs[0])
    facing_up = nodes.new("ShaderNodeMapRange")
    facing_up.inputs["From Min"].default_value = .18
    facing_up.inputs["From Max"].default_value = .89
    facing_up.inputs["To Max"].default_value = .34 if finish in ("Armor", "Trim", "Chassis") else .09
    link(orientation.outputs["Z"], facing_up.inputs["Value"])
    dust = nodes.new("ShaderNodeTexNoise")
    dust.inputs["Scale"].default_value = 15.0
    dust.inputs["Detail"].default_value = 3.5
    link(geometry.outputs["Position"], dust.inputs["Vector"])
    deposition = nodes.new("ShaderNodeMath")
    deposition.operation = "MULTIPLY"
    link(facing_up.outputs["Result"], deposition.inputs[0])
    link(dust.outputs["Fac"], deposition.inputs[1])
    weathered = nodes.new("ShaderNodeMixRGB")
    link(deposition.outputs[0], weathered.inputs[0])
    link(tone.outputs[0], weathered.inputs[1])
    weathered.inputs[2].default_value = linear_rgba("#77726a")
    wear = nodes.new("ShaderNodeMapRange")
    wear.inputs["From Min"].default_value = .503
    wear.inputs["From Max"].default_value = .553
    wear.inputs["To Max"].default_value = .53 if finish in ("Armor", "Trim", "Chassis") else .19
    link(geometry.outputs["Pointiness"], wear.inputs["Value"])
    blend = nodes.new("ShaderNodeMixRGB")
    blend.inputs[2].default_value = linear_rgba(edge)
    link(wear.outputs["Result"], blend.inputs[0])
    link(weathered.outputs[0], blend.inputs[1])
    link(blend.outputs[0], surface.inputs["Base Color"])
    texture_roughness = nodes.new("ShaderNodeMapRange")
    texture_roughness.inputs["To Min"].default_value = max(.08, roughness - .09)
    texture_roughness.inputs["To Max"].default_value = min(.92, roughness + .15)
    link(noise.outputs["Fac"], texture_roughness.inputs["Value"])
    link(texture_roughness.outputs["Result"], surface.inputs["Roughness"])
    MATERIALS[finish] = mat
    return mat


def collection(name, parent):
    child = bpy.data.collections.new(name)
    parent.children.link(child)
    return child


def part(group, name, finish, points, faces, bevel=0, detail=False, smooth=True, game_mesh=None):
    """Emit the editable high-poly part and its silhouette-matching game cage."""
    for quality in ("high",) if detail else ("high", "game"):
        vertices, polygons = game_mesh if quality == "game" and game_mesh else (points, faces)
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(vertices, [], polygons)
        mesh.update()
        mesh.materials.append(shade(finish))
        for poly in mesh.polygons:
            poly.use_smooth = smooth
        # Ensure closed profiles have outward normals regardless of the construction axis.
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.to_mesh(mesh)
        bm.free()
        obj = bpy.data.objects.new(name, mesh)
        COLLECTIONS[group, quality].objects.link(obj)
        PARTS[group][quality].append(obj)
        if bevel:
            edge = obj.modifiers.new("Machined edge breaks", "BEVEL")
            edge.width = bevel
            edge.segments = 4 if quality == "high" else 1
            edge.limit_method = "ANGLE"
            edge.angle_limit = .36
            edge.harden_normals = True
            edge.use_clamp_overlap = False
        if smooth:
            normals = obj.modifiers.new("Weighted panel normals", "WEIGHTED_NORMAL")
            normals.keep_sharp = True
            normals.weight = 38
    return PARTS[group]["high"][-1]


def ruled(group, name, finish, sections, bevel=.016, detail=False):
    count = len(sections[0])
    faces = [tuple(range(count - 1, -1, -1))]
    for j in range(len(sections) - 1):
        a = j * count
        b = a + count
        faces.extend((a + i, a + (i + 1) % count, b + (i + 1) % count, b + i)
                     for i in range(count))
    faces.append(tuple(range((len(sections) - 1) * count, len(sections) * count)))
    return part(group, name, finish, sum(sections, []), faces, bevel, detail)


def octagon(w, h, cut_x, cut_y):
    return [(-w + cut_x, -h), (w - cut_x, -h), (w, -h + cut_y),
            (w, h - cut_y), (w - cut_x, h), (-w + cut_x, h),
            (-w, h - cut_y), (-w, -h + cut_y)]


def longitudinal(group, name, finish, stations, bevel=.015, detail=False):
    """Loft connected X/Z contours across specified Y stations."""
    sections = [[(cx + x, y, cz + z) for x, z in octagon(w, h, c, d)]
                for y, cx, cz, w, h, c, d in stations]
    return ruled(group, name, finish, sections, bevel, detail)


def plate(group, name, finish, origin, outline, thickness, outward, bevel=.009, detail=False):
    center = Vector(origin)
    normal = Vector(outward).normalized()
    horizontal = abs(normal.z) > .9
    u = Vector((1, 0, 0)) if horizontal or abs(normal.y) > .9 else Vector((0, 1, 0))
    u = (u - normal * normal.dot(u)).normalized()
    v = normal.cross(u)
    if v.dot(Vector((0, 1, 0) if horizontal else (0, 0, 1))) < 0:
        v.negate()
    rings = [[tuple(center + u * x + v * y + normal * offset) for x, y in outline]
             for offset in (-thickness / 2, thickness / 2)]
    return ruled(group, name, finish, rings, bevel, detail)


def cuboid(group, name, finish, at, size, bevel=.011, detail=False):
    x, y, z = [v / 2 for v in size]
    return plate(group, name, finish, at, [(-x, -z), (x, -z), (x, z), (-x, z)],
                 2 * y, (0, 1, 0), bevel, detail)


def turned(group, name, finish, at, axis, profile, segments=32, bore=False, detail=False):
    """Lathe an axial profile, including a real interior when the loop returns."""
    center = Vector(at)
    forward = Vector(axis).normalized()
    u = forward.cross(Vector((0, 0, 1)) if abs(forward.z) < .9 else Vector((1, 0, 0))).normalized()
    v = forward.cross(u)
    def lathe(sides):
        points = []
        for station, radius in profile:
            for j in range(sides):
                angle = 2 * pi * j / sides
                points.append(tuple(center + forward * station + (u * cos(angle) + v * sin(angle)) * radius))
        faces = []
        rings = len(profile)
        for k in range(rings if bore else rings - 1):
            for j in range(sides):
                n = (j + 1) % sides
                end = ((k + 1) % rings) * sides
                faces.append((k * sides + j, k * sides + n, end + n, end + j))
        if not bore:
            faces.extend((tuple(range(sides - 1, -1, -1)),
                          tuple(range((rings - 1) * sides, rings * sides))))
        return points, faces

    points, faces = lathe(segments)
    cage = lathe(max(20, segments * 5 // 8)) if segments >= 32 else None
    return part(group, name, finish, points, faces, 0, detail, game_mesh=cage)


def axial(group, name, finish, start, end, radius, sides=18, detail=False):
    displacement = Vector(end) - Vector(start)
    d = displacement.length
    flange = min(radius * .18, d * .2)
    return turned(group, name, finish, start, displacement,
                  [(0, radius * .85), (flange, radius), (d - flange, radius), (d, radius * .84)],
                  sides, detail=detail)


def conduit(group, name, finish, path, radius=.019, resolution=8):
    curve = bpy.data.curves.new(name, type="CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = radius
    curve.bevel_resolution = 2
    curve.resolution_u = resolution
    curve.use_fill_caps = True
    spline = curve.splines.new("BEZIER")
    spline.bezier_points.add(len(path) - 1)
    for point, co in zip(spline.bezier_points, path):
        point.co = co
        point.handle_left_type = point.handle_right_type = "AUTO"
    obj = bpy.data.objects.new(name, curve)
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph))
    bpy.data.objects.remove(obj, do_unlink=True)
    part(group, name, finish, [tuple(v.co) for v in mesh.vertices],
         [tuple(p.vertices) for p in mesh.polygons], 0)
    bpy.data.meshes.remove(mesh)


def screw(group, at, axis, radius=.022, visible_edge=False):
    n = Vector(axis)
    turned(group, "Captive fastener", "Steel", at, axis,
           [(-.004, radius), (.004, radius), (.008, radius * .8)], 8, detail=not visible_edge)
    c = Vector(at) + n * .008
    turned(group, "Fastener socket", "Gasket", c, axis,
           [(0, radius * .49), (.0015, radius * .45)], 6, detail=True)


def grille(group, at, outward, width, height, count, finish="Steel"):
    bounds = octagon(width / 2, height / 2, .025, .014)
    plate(group, "Cooling duct seat", "Chassis", at, bounds, .034, outward)
    face = Vector(at) + Vector(outward) * .019
    plate(group, "Cooling duct shadow", "Gasket", face, octagon(width * .46, height * .37, .014, .012),
          .006, outward, .001)
    for i in range(count):
        blade = face + Vector((0, 0, (i - (count - 1) / 2) * height * .66 / count))
        plate(group, "Stamped louvre", finish, blade + Vector(outward) * .009,
              [(-width * .415, -.005), (width * .415, -.005), (width * .393, .004),
               (-width * .393, .009)], .016, outward, .002)


def rotor_bearing():
    for finish, profile in [
        ("Gasket", [(0, .63), (.031, .67), (.069, .67)]),
        ("Chassis", [(.041, .67), (.079, .697), (.116, .697), (.144, .666)]),
        ("Armor", [(.127, .665), (.171, .637), (.239, .558), (.268, .540)]),
        ("Steel", [(.244, .544), (.259, .568), (.283, .568), (.295, .558)]),
        ("Graphite", [(.275, .545), (.309, .537), (.325, .505)]),
    ]:
        turned("Fixed", "Crowned azimuth race", finish, (0, 0, 0), (0, 0, 1), profile, 64)
    for i in range(16):
        a = 2 * pi * i / 16
        radial = Vector((cos(a), sin(a), 0))
        sensor_at = radial * .653
        sensor_at.z = .108
        screw("Fixed", sensor_at, Vector((0, 0, 1)), .022, True)
        if i % 4 == 1:
            at = radial * .669
            at.z = .14
            plate("Fixed", "Inspection port", "Trim", at, octagon(.081, .046, .016, .009), .028, radial)
            plate("Fixed", "Index illuminated", "Amber diode", at + radial * .017,
                  octagon(.046, .010, .004, .003), .008, radial, .001)
    for side in (-1, 1):
        for end in (-1, 1):
            foot(side, end)


def foot(side, end):
    direction = Vector((side * .779, end * .627, 0)).normalized()
    tangent = Vector((-direction.y, direction.x, 0))

    def local(r, t, z):
        return direction * r + tangent * t + Vector((0, 0, z))

    for name, finish, contour, depth, width in [
        ("Boxed load arm", "Chassis",
         [(.47, .123), (.57, .074), (1.125, .045), (1.346, .057), (1.342, .126),
          (1.245, .156), (.720, .228), (.557, .212)], .144, 0),
        ("Tapered cover skin", "Armor",
         [(.54, .201), (.63, .224), (1.167, .157), (1.219, .116),
          (1.134, .113), (.636, .177)], .166, 0),
        ("Tongue and toe shoe", "Trim",
         [(1.20, .110), (1.236, .023), (1.44, .022), (1.472, .056), (1.451, .116)], .228, 0),
        ("Anti-skid landing pad", "Gasket",
         [(1.25, .026), (1.273, .002), (1.413, .002), (1.449, .026)], .198, 0),
        ("Service chute window", "Graphite",
         [(.682, .183), (.764, .205), (1.125, .154), (1.164, .13), (1.049, .128)], .012, .080),
    ]:
        sections = [[tuple(local(r, width + offset, z)) for r, z in contour]
                    for offset in (-depth / 2, depth / 2)]
        ruled("Fixed", name, finish, sections, .01)
    axial("Fixed", "Toe lift jack", "Chassis", local(.78, 0, .286), local(1.307, 0, .107), .064)
    axial("Fixed", "Sliding jack rod", "Steel", local(1.04, 0, .224), local(1.359, 0, .118), .027)
    for r, z in [(.75, .269), (1.335, .104)]:
        axial("Fixed", "Greaseable clevis crosspin", "Steel", local(r, -.092, z), local(r, .092, z), .035)
    for offset in (-.063, .063):
        screw("Fixed", local(1.383, offset, .11), (0, 0, 1), .019, True)


def yaw_housing():
    p = (0, 0, 0)
    for finish, rings in [
        ("Chassis", [(.287, .48), (.339, .516), (.405, .516), (.435, .487)]),
        ("Graphite", [(.421, .347), (.741, .347)]),
        ("Armor", [(.669, .402), (.758, .495), (.838, .503), (.889, .445)]),
        ("Steel", [(.832, .424), (.859, .446), (.891, .428)]),
    ]:
        turned("Yaw", "Azimuth bearing and crown", finish, p, (0, 0, 1), rings, 48)
    ribs = [(.43 + i * .041, .42 - (i % 2) * .009) for i in range(6)]
    for z, outer in ribs:
        turned("Yaw", "Drive bellows ring", "Armor" if outer > .415 else "Chassis", p,
               (0, 0, 1), [(z, .357), (z + .005, outer), (z + .026, outer),
                            (z + .032, .358), (z + .028, .347), (z + .001, .347)], 40, bore=True)
    for side in (-1, 1):
        x = side * .56
        plate("Yaw", "Forged pitch fork", "Armor", (x, 0, .915),
              [(-.476, -.091), (-.376, -.241), (-.13, -.245), (.407, -.116),
               (.444, .061), (.308, .194), (-.182, .187), (-.407, .102)],
              .202, (side, 0, 0), .026)
        plate("Yaw", "Fork access plate", "Chassis", (x + side * .105, -.047, .905),
              [(-.306, -.071), (-.224, -.122), (.234, -.099), (.351, -.029),
               (.289, .103), (-.266, .121)], .033, (side, 0, 0), .014)
        for finish, profile in [
            ("Graphite", [(-.02, .211), (.014, .228), (.046, .228)]),
            ("Trim", [(.041, .217), (.074, .220), (.091, .193)]),
            ("Steel", [(.082, .164), (.114, .161), (.119, .151)]),
            ("Chassis", [(.116, .117), (.125, .115)]),
        ]:
            turned("Yaw", "Pitch trunnion face", finish, (side * .655, 0, PIVOT_Z),
                   (side, 0, 0), profile, 40)
        turned("Yaw", "Trunnion gasket", "Gasket", (side * .778, 0, PIVOT_Z), (side, 0, 0),
               [(0, .104), (.014, .102), (.016, .090), (.007, .084), (0, .084)], 28, bore=True)
        turned("Yaw", "Removable trunnion cap", "Trim", (side * .782, 0, PIVOT_Z), (side, 0, 0),
               [(0, .087), (.012, .089), (.020, .071)], 12)
        for i in range(6):
            a = i * pi / 3
            screw("Yaw", (side * .777, .132 * cos(a), PIVOT_Z + .132 * sin(a)),
                  (side, 0, 0), .018, True)
        conduit("Yaw", "Armoured azimuth umbilical", "Gasket",
                [(side * .417, -.18, .41), (side * .474, -.25, .48), (side * .477, -.273, .61),
                 (side * .437, -.29, .72), (side * .492, -.30, .79)], .028)
        axial("Yaw", "Umbilical cable gland", "Trim", (side * .42, -.18, .389),
              (side * .43, -.19, .441), .046)
        axial("Yaw", "Strut", "Steel", (side * .409, .275, .392),
              (side * .533, .251, .751), .036)
    cuboid("Yaw", "Front bearing bridge", "Chassis", (0, .275, .679), (.438, .247, .169), .033)


def cassette_cheeks():
    def stencil(side):
        # The stencil reads outward on both handed access hatches.
        outlines = [
            [(-1, .92), (1, .92), (1, .58), (.20, .58), (.20, -.97),
             (-.20, -.97), (-.20, .58), (-1, .58)],
            [(-.98, -.21), (.98, -.21), (.98, .13), (-.98, .13)],
            [(-.87, .62), (-.50, .95), (.55, .95), (.87, .61), (.87, -.08),
             (.55, -.40), (-.47, -.40), (-.47, -.62), (.88, -.62), (.88, -.95),
             (-.88, -.95), (-.88, -.18), (-.55, .13), (.49, .13), (.49, .63), (-.87, .63)],
        ]
        for offset, outline in zip((-.069, 0, .070), outlines):
            plate("Pitch", "Painted turret index", "Stencil", (side * .781, .153 + side * offset, 1.269),
                  [(side * u * .025, v * .037) for u, v in outline], .0024, (side, 0, 0),
                  bevel=0, detail=True)
    for side in (-1, 1):
        # The cheek blocks and rear bridge pitch as one assembly with the guide.
        longitudinal("Pitch", "Tapered laminated cheek", "Armor", [
            (-.813, side * .46, 1.241, .198, .196, .072, .077),
            (-.69, side * .465, 1.311, .276, .273, .092, .081),
            (-.346, side * .472, 1.318, .299, .296, .112, .106),
            (.11, side * .46, 1.300, .295, .255, .102, .084),
            (.48, side * .444, 1.267, .274, .239, .106, .089),
            (.67, side * .415, 1.235, .204, .192, .077, .074),
        ], .019)
        longitudinal("Pitch", "Lift-out outer cheek slab", "Trim", [
            (-.644, side * .684, 1.299, .049, .132, .020, .034),
            (-.45, side * .702, 1.311, .066, .190, .020, .066),
            (.004, side * .705, 1.287, .068, .177, .022, .057),
            (.409, side * .656, 1.260, .062, .159, .020, .051),
            (.56, side * .588, 1.252, .025, .112, .010, .025),
        ], .013)
        x = side * .779
        grille("Pitch", (x, -.279, 1.323), (side, 0, 0), .305, .180, 6, "Chassis")
        plate("Pitch", "Flush forward access hatch", "Chassis", (side * .758, .156, 1.274),
              octagon(.132, .105, .021, .021), .025, (side, 0, 0), .008)
        plate("Pitch", "Hatch reinforcement", "Armor", (side * .772, .156, 1.274),
              octagon(.109, .077, .018, .021), .012, (side, 0, 0), .004)
        for y, z, px in [(-.485, 1.220, .772), (-.491, 1.416, .751), (.147, 1.167, .752),
                         (.298, 1.374, .746), (.356, 1.197, .735)]:
            screw("Pitch", (side * px, y, z), (side, 0, 0), .018, True)
        for line in range(3):
            plate("Pitch", "Service datum stripe", "Amber coat", (side * .781, .132 + line * .026, 1.209),
                  [(-.006, -.004), (.004, -.004), (.010, .004), (0, .004)],
                  .0024, (side, 0, 0), 0, detail=True)
        longitudinal("Pitch", "Formed upper cheek panel", "Armor", [
            (-.66, side * .474, 1.552, .169, .019, .042, .010),
            (-.514, side * .477, 1.612, .188, .019, .053, .010),
            (-.293, side * .471, 1.610, .190, .018, .054, .009),
            (.069, side * .461, 1.561, .166, .018, .051, .009),
            (.356, side * .447, 1.537, .148, .023, .044, .014),
            (.516, side * .435, 1.462, .123, .021, .034, .012),
        ], .007)
        for y, z in ((-.477, 1.634), (-.297, 1.631), (.082, 1.578), (.33, 1.56)):
            screw("Pitch", (side * .567, y, z), (0, 0, 1), .016, True)
        plate("Pitch", "Recessed optical face shield", "Chassis", (side * .414, .661, 1.233),
              octagon(.164, .148, .034, .042), .028, (0, 1, 0), .010)
        for y in (.22, .38, .50):
            plate("Pitch", "Upper panel shoulder", "Chassis", (side * .588, y, 1.465 - y * .108),
                  octagon(.035, .031, .008, .009), .016, (side * .55, 0, .83), .003)
        stencil(side)
        for lens in (-1, 1):
            z = 1.24 + lens * .069
            x = side * (.399 if lens > 0 else .474)
            r = .062 if lens > 0 else .044
            turned("Pitch", "Recessed rangefinder collar", "Graphite", (x, .663, z), (0, 1, 0),
                   [(-.034, r * 1.09), (.025, r * 1.18), (.055, r * 1.06),
                    (.057, r * .79), (.022, r * .74), (-.029, r * .77)], 28, bore=True)
            turned("Pitch", "Rangefinder blue glass", "Glass", (x, .684, z), (0, 1, 0),
                   [(0, r * .70), (.006, r * .69), (.015, r * .42), (.019, r * .15)], 28)
            if lens > 0:
                turned("Pitch", "Rangefinder indicator", "Cyan diode", (x + side * .065, .682, z - .047),
                       (0, 1, 0), [(0, .008), (.012, .007)], 10, detail=True)
        conduit("Pitch", "Cheek service line", "Gasket",
                [(side * .734, -.526, 1.17), (side * .794, -.468, 1.13), (side * .797, -.292, 1.116),
                 (side * .78, -.132, 1.102), (side * .702, -.066, 1.061)], .017)
    longitudinal("Pitch", "Cross bridge", "Chassis", [
        (-.874, 0, 1.284, .429, .193, .084, .050),
        (-.745, 0, 1.326, .512, .235, .081, .069),
        (-.301, 0, 1.321, .475, .230, .089, .072),
        (-.095, 0, 1.239, .371, .132, .061, .044),
    ], .019)
    plate("Pitch", "Bridge roof and handler skirt", "Trim", (0, -.496, 1.592),
          [(-.356, -.741 + .496), (.361, -.741 + .496), (.49, -.62 + .496),
           (.467, -.255 + .496), (.350, -.125 + .496), (-.348, -.125 + .496),
           (-.47, -.245 + .496), (-.484, -.61 + .496)], .096, (0, 0, 1), .018)
    plate("Pitch", "Oblique mechanical access door", "Armor", (0, -.47, 1.648),
          octagon(.284, .215, .055, .029), .035, (0, 0, 1), .012)
    for x in (-.235, .235):
        for y in (-.625, -.316):
            screw("Pitch", (x, y, 1.667), (0, 0, 1), .020, True)
    grille("Pitch", (0, -.875, 1.362), (0, -1, 0), .545, .179, 6)
    for s in (-1, 1):
        # The arch bolts into both reinforced shoulder plates and stays within the reserve slot.
        conduit("Pitch", "Rear crane loop", "Steel",
                [(s * .296, -.751, 1.617), (s * .305, -.764, 1.669),
                 (s * .376, -.744, 1.679), (s * .411, -.72, 1.617)], .015, 6)
        for x in (.287, .414):
            plate("Pitch", "Lifting point reinforcement", "Chassis", (s * x, -.738, 1.605),
                  octagon(.034, .038, .009, .008), .029, (0, 0, 1), .005)
        axial("Pitch", "Slide guide ram", "Steel", (s * .198, .018, .987),
              (s * .198, .816, .987), .039, 20)
        axial("Pitch", "Stationary guide cylinder", "Chassis", (s * .2, -.215, .987),
              (s * .2, .372, .987), .074, 24)
        for y in (-.179, .318):
            axial("Pitch", "Ram seal gland", "Trim", (s * .2, y - .018, .987),
                  (s * .2, y + .018, .987), .078, 20)
    # A rear sight sits on an actual machined saddle spanning the bridge.
    cuboid("Pitch", "Rangefinder saddle", "Chassis", (0, -.352, 1.675), (.48, .286, .043), .012)
    longitudinal("Pitch", "Long range optical module", "Armor", [
        (-.516, 0, 1.737, .164, .070, .035, .028),
        (-.434, 0, 1.753, .206, .084, .038, .034),
        (-.186, 0, 1.754, .170, .077, .038, .035),
        (-.102, 0, 1.741, .145, .066, .030, .021),
    ], .012)
    plate("Pitch", "Rangefinder lens shelf", "Gasket", (0, -.094, 1.743),
          octagon(.123, .054, .023, .017), .025, (0, 1, 0), .006)
    plate("Pitch", "Rangefinder front window", "Glass", (-.016, -.079, 1.744),
          octagon(.063, .026, .016, .009), .009, (0, 1, 0), .003)
    plate("Pitch", "Rangefinder shutter detector", "Cyan diode", (.069, -.077, 1.742),
          octagon(.012, .013, .005, .005), .008, (0, 1, 0), .002)


def recoil_group():
    longitudinal("Recoil", "Reciprocating rail backbone", "Graphite", [
        (-.397, 0, 1.095, .139, .154, .042, .027),
        (.22, 0, 1.099, .175, .183, .044, .042),
        (.67, 0, 1.112, .184, .176, .043, .048),
        (.923, 0, 1.081, .172, .156, .044, .043),
        (1.468, 0, 1.019, .155, .126, .034, .032),
        (1.963, 0, .999, .137, .102, .028, .029),
        (2.454, 0, .985, .104, .096, .029, .026),
    ], .013)
    longitudinal("Recoil", "Upper induction spine", "Armor", [
        (.249, 0, 1.258, .123, .082, .021, .013),
        (.423, 0, 1.288, .148, .090, .025, .018),
        (.818, 0, 1.283, .142, .081, .031, .025),
        (1.223, 0, 1.199, .131, .068, .027, .020),
        (1.382, 0, 1.146, .102, .049, .025, .021),
    ], .014)
    axial("Recoil", "Inner beam guide", "Steel", (0, 1.17, .985), (0, 2.38, .985), .109, 32)
    for pos, length in ((1.342, .058), (1.740, .05), (2.137, .068)):
        turned("Recoil", "Retention split ring", "Chassis", (0, pos, .985), (0, 1, 0),
               [(0, .119), (.012, .133), (length - .010, .133), (length, .122),
                (length, .111), (0, .111)], 28, bore=True)
    for side in (-1, 1):
        x = side * .146
        plate("Recoil", "Low slung radiator armor", "Chassis", (x, 1.406, .971),
              [(-.425, -.055), (-.367, -.136), (.367, -.138), (.653, -.066),
               (.684, .062), (.434, .103), (-.258, .101)], .073, (side, 0, 0), .014)
        grille("Recoil", (side * .185, 1.47, .955), (side, 0, 0), .518, .149, 5, "Chassis")
        plate("Recoil", "Induction service cover", "Armor", (side * .148, .734, 1.154),
              octagon(.224, .104, .038, .025), .069, (side, 0, 0), .012)
        for y in (.63, .73, .83):
            plate("Recoil", "Isolated readiness channel", "Glass", (side * .185, y, 1.16),
                  octagon(.038, .014, .007, .004), .009, (side, 0, 0), .002)
            plate("Recoil", "Ready indicator", "Cyan diode", (side * .190, y, 1.16),
                  octagon(.021, .005, .004, .002), .004, (side, 0, 0), .001, detail=True)
        # Split tip leaves a real continuous bore and broad machined upper rails.
        longitudinal("Recoil", "Segmented nose collar jaw", "Armor", [
            (2.022, side * .117, .993, .080, .103, .023, .030),
            (2.158, side * .141, 1.004, .091, .161, .031, .035),
            (2.473, side * .132, .997, .090, .147, .027, .036),
            (2.547, side * .118, .988, .063, .111, .024, .023),
        ], .012)
        plate("Recoil", "Nose relief insert", "Trim", (side * .221, 2.323, .991),
              octagon(.139, .057, .028, .018), .025, (side, 0, 0), .005)
        for i in range(3):
            plate("Recoil", "Heat warning", "Amber coat", (side * .235, 2.245 + .058 * i, .991),
                  [(-.012, -.018), (.005, -.018), (.016, .018), (-.001, .018)],
                  .006, (side, 0, 0), .001, detail=True)
    turned("Recoil", "Isolated muzzle and internal throat", "Steel", (0, 0, .985), (0, 1, 0),
           [(2.268, .097), (2.433, .106), (2.49, .141), (2.543, .147), (2.586, .124),
            (2.608, .106), (2.608, .068), (2.581, .062), (2.318, .060), (2.268, .063)],
           48, bore=True)
    turned("Recoil", "Blackened throat insert", "Graphite", (0, 0, .985), (0, 1, 0),
           [(2.302, .070), (2.525, .062), (2.550, .061), (2.550, .059),
            (2.502, .057), (2.302, .055)], 32, bore=True)


def magazine():
    longitudinal("Magazine", "Underslung armoured magazine", "Armor", [
        (-1.005, 0, 1.091, .22, .10, .032, .035),
        (-.960, 0, 1.088, .280, .122, .036, .037),
        (-.691, 0, 1.089, .278, .131, .037, .033),
        (-.60, 0, 1.095, .235, .096, .030, .025),
    ], .012)
    plate("Magazine", "Release block", "Chassis", (0, -1.019, 1.096),
          octagon(.164, .059, .019, .018), .039, (0, -1, 0), .012)
    for x in (-.18, .18):
        screw("Magazine", (x, -.993, 1.106), (0, -1, 0), .018, True)
    axial("Magazine", "Carry handle", "Steel", (-.067, -1.059, 1.112), (.067, -1.059, 1.112), .020)
    for x in (-.076, .076):
        axial("Magazine", "Handle foot", "Trim", (x, -1.060, 1.112), (x, -1.036, 1.112), .022)
    plate("Magazine", "Identification strip", "Amber coat", (0, -.999, 1.044),
          octagon(.139, .012, .010, .004), .009, (0, -1, 0), .003)


def build():
    root = bpy.context.scene.collection
    high_parent = collection("01 • STINGER / high-poly", root)
    game_parent = collection("02 • STINGER / game geometry", root)
    for group in GROUPS:
        COLLECTIONS[group, "high"] = collection(group, high_parent)
        COLLECTIONS[group, "game"] = collection(group, game_parent)
    rotor_bearing()
    yaw_housing()
    cassette_cheeks()
    recoil_group()
    magazine()
    return high_parent, game_parent
