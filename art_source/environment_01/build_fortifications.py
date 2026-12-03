"""Model and export the Environment 01 structural kit in Blender.

blender --background --python art_source/environment_01/build_fortifications.py
The texture option is useful when generating in an isolated delivery directory.
Coordinates below are written in Godot axes and metres, with Y up.
"""
from argparse import ArgumentParser
from math import cos, pi, sin, tau
from pathlib import Path
from random import Random
import sys

import bmesh
import bpy
from mathutils import Vector

SOURCE = Path(__file__).resolve().parents[2]
parser = ArgumentParser()
parser.add_argument("--root", type=Path, default=SOURCE)
parser.add_argument("--texture-root", type=Path, default=SOURCE / "assets/art/materials/fortification")
options = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
exports = options.root / "assets/art/models/environment_01/fortification"
exports.mkdir(exist_ok=True, parents=True)

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
for collection in list(bpy.data.collections):
    bpy.data.collections.remove(collection)

# The shared CC0 PBR maps are bound in Godot. Colour here is linear reflectance.
palette = {
    "EnvConcrete": ((.42, .39, .33), 0.0, .94),
    "EnvConcreteFoot": ((.28, .265, .239), 0.0, .93),
    "BunkerArmor": ((.23, .241, .228), .21, .78),
    "BunkerRim": ((.29, .30, .29), .35, .69),
    "EnvSandArmor": ((.32, .29, .237), .10, .82),
    "EnvGraphite": ((.086, .095, .097), .35, .75),
    "EnvSeal": ((.024, .031, .031), .0, .91),
    "EnvFastener": ((.30, .308, .30), .71, .59),
    "EnvHazard": ((.54, .273, .062), .10, .75),
    "EnvReflector": ((.66, .39, .15), .07, .64),
}
materials = {}
for material_name, (color, metallic, roughness) in palette.items():
    material = bpy.data.materials.new(material_name)
    material.diffuse_color = (*color, 1)
    material.use_nodes = True
    shader = material.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = material.diffuse_color
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    if material_name == "EnvReflector":
        shader.inputs["Emission Color"].default_value = (.86, .34, .086, 1)
        shader.inputs["Emission Strength"].default_value = .37
    materials[material_name] = material


def blender_point(point):
    x, y, z = point
    return (x, -z, y)


class Kit:
    def __init__(self, part):
        self.part = part
        self.collection = bpy.data.collections.new(part)
        bpy.context.scene.collection.children.link(self.collection)

    def mesh(self, name, vertices, faces, material, bevel=0):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([blender_point(point) for point in vertices], [], faces)
        mesh.update()
        adjacency = bmesh.new()
        adjacency.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(adjacency, faces=list(adjacency.faces))
        adjacency.to_mesh(mesh)
        adjacency.free()

        obj = bpy.data.objects.new(name, mesh)
        self.collection.objects.link(obj)
        mesh.materials.append(materials[material])
        if bevel:
            modifier = obj.modifiers.new("Machined edge", "BEVEL")
            modifier.width = bevel
            modifier.segments = 2 if bevel >= .013 else 1
            modifier.limit_method = "ANGLE"
            modifier.harden_normals = True
            for polygon in mesh.polygons:
                polygon.use_smooth = True
            normals = obj.modifiers.new("Area-weighted normals", "WEIGHTED_NORMAL")
            normals.keep_sharp = True
        return obj

    def profile(self, name, outline, extent, axis, material, bevel=0):
        if axis == 0:
            world = lambda a, b, d: (d, a, b)
        elif axis == 1:
            world = lambda a, b, d: (a, d, b)
        else:
            world = lambda a, b, d: (a, b, d)
        points = [world(a, b, d) for d in extent for a, b in outline]
        count = len(outline)
        polygons = [tuple(reversed(range(count))), tuple(range(count, 2 * count))]
        polygons += [(i, (i + 1) % count, (i + 1) % count + count, i + count) for i in range(count)]
        return self.mesh(name, points, polygons, material, bevel)

    def box(self, name, x, y, z, width, height, depth, material, bevel=0):
        return self.profile(name, [(x-width/2, y-height/2), (x+width/2, y-height/2),
                                  (x+width/2, y+height/2), (x-width/2, y+height/2)],
                            (z-depth/2, z+depth/2), 2, material, bevel)

    def round(self, name, end_a, end_b, lower, upper, material, sides=10, cap=True):
        a, b = Vector(end_a), Vector(end_b)
        shaft = (b-a).normalized()
        radial = shaft.cross(Vector((0, 1, 0) if abs(shaft.y) < .92 else (0, 0, 1))).normalized()
        tangent = shaft.cross(radial)
        circle = [radial * cos(tau*i/sides) + tangent * sin(tau*i/sides) for i in range(sides)]
        vertices = [point + offset * radius for point, radius in [(a, lower), (b, upper)] for offset in circle]
        faces = [(i, (i+1) % sides, (i+1) % sides+sides, i+sides) for i in range(sides)]
        if cap:
            faces += [tuple(reversed(range(sides))), tuple(range(sides, sides*2))]
        return self.mesh(name, vertices, faces, material)

    def collar(self, name, x, z, profile, material, segments=32):
        points = [(x+radius*cos(tau*i/segments), height, z+radius*sin(tau*i/segments))
                  for radius, height in profile for i in range(segments)]
        polygons = []
        for j in range(len(profile)):
            a = j * segments
            b = (j+1) % len(profile) * segments
            for i in range(segments):
                k = (i+1) % segments
                polygons.append((a+i, a+k, b+k, b+i))
        ring = self.mesh(name, points, polygons, material)
        for polygon in ring.data.polygons:
            polygon.use_smooth = abs(polygon.normal.z) < .7
        return ring

    def bolt(self, x, y, z, axis, sign=1, radius=.033):
        neighbor = [x, y, z]
        neighbor[axis] += sign * radius * .44
        self.round("Captured fastener", (x, y, z), neighbor, radius, radius * .85, "EnvFastener", 8)

    def frame(self, name, left, bottom, right, top, z, thick, material, cut=.10):
        outline = [(left+cut, bottom), (right-cut, bottom), (right, bottom+cut),
                   (right, top-cut), (right-cut, top), (left+cut, top),
                   (left, top-cut), (left, bottom+cut)]
        return self.profile(name, outline, (z-thick/2, z+thick/2), 2, material, min(.025, thick*.18))

    def hash_marks(self, x, y, z, count, scale=1, side=1):
        for i in range(count):
            at = x + i * .17 * scale
            self.profile("Painted safety stripe",
                         [(at, y), (at+.082*scale, y), (at+.16*scale, y+.115*scale), (at+.078*scale, y+.115*scale)],
                         (z-.0018, z+.0018), 2, "EnvHazard")

    def vent(self, x, y, z, width, height, side=1, bars=5):
        self.frame("Recessed air plenum", x-width/2, y-height/2, x+width/2, y+height/2,
                   z, .065, "EnvSeal", min(.10, height*.18))
        for row in range(bars):
            level = y + height * (.68*(row+.5)/bars-.34)
            shape = [(level-.022, z+side*.027), (level+.037, z+side*.034),
                     (level+.022, z+side*.084), (level-.021, z+side*.071)]
            self.profile("Air deflector", shape, (x-width*.42, x+width*.42), 0, "BunkerRim", .008)
        for off in (-.44, .44):
            self.bolt(x+off*width, y+height*.31, z+side*.033, 2, side, min(.029, height*.08))

    def deck(self, span_x, span_z, depth, top=0, spacing=1.1, lip=.11):
        nx = max(1, round(span_x / spacing))
        bay_width = span_x / nx
        panel_depth = span_z * .5
        self.box("Continuous deck substructure", 0, top-depth*.52, 0, span_x, depth*.96, span_z, "EnvGraphite", .035)
        for i in range(nx):
            x = (i+.5-nx*.5)*bay_width
            for j in (-1, 1):
                self.box("Replaceable walking panel", x, top-.026, j*panel_depth*.5,
                         bay_width-.018, .052, panel_depth-.014, "BunkerArmor", .012)
            for z in (-span_z*.42, span_z*.42):
                self.bolt(x+bay_width*.365, top-.004, z, 1, 1, .018)
        for side in (-1, 1):
            self.box("Deck edge extrusion", 0, top-depth*.34, side*(span_z*.5-lip*.5),
                     span_x-.036, depth*.51, lip, "BunkerRim", .018)
            z = side*(span_z*.5-.101)
            self.box("Inset drain channel", 0, top-.007, z, span_x-.16, .017, .11, "EnvSeal", .003)
            for k in range(min(34, int(span_x/.19))):
                x = (k+.5-min(34, int(span_x/.19))*.5)*.19
                self.box("Drain crossbar", x, top-.001, z, .030, .015, .099, "BunkerRim", .002)

    def install_uv(self, mesh):
        uv = mesh.uv_layers.new(name="Metric trim projection")
        for polygon in mesh.polygons:
            normal = polygon.normal
            axis = max(range(3), key=lambda index: abs(normal[index]))
            uv_axes = ((1, 2), (0, 2), (0, 1))[axis]
            material = mesh.materials[polygon.material_index].name
            density = .47 if material.startswith("EnvConcrete") else .73
            for index in polygon.loop_indices:
                p = mesh.vertices[mesh.loops[index].vertex_index].co
                uv.data[index].uv = (p[uv_axes[0]]*density, p[uv_axes[1]]*density)

    def export(self):
        bpy.ops.object.select_all(action="DESELECT")
        copies = []
        graph = bpy.context.evaluated_depsgraph_get()
        for original in list(self.collection.objects):
            evaluated = original.evaluated_get(graph)
            baked = bpy.data.meshes.new_from_object(evaluated, preserve_all_data_layers=True, depsgraph=graph)
            copy = bpy.data.objects.new(original.name + " · export", baked)
            self.collection.objects.link(copy)
            copies.append(copy)
        for copy in copies:
            copy.select_set(True)
        bpy.context.view_layer.objects.active = copies[0]
        bpy.ops.object.join()
        visual = bpy.context.object
        original_name = visual.name
        visual.name = self.part
        bpy.ops.object.material_slot_remove_unused()
        triangulate = visual.modifiers.new("Export triangulation", "TRIANGULATE")
        triangulate.keep_custom_normals = True
        bpy.ops.object.modifier_apply(modifier=triangulate.name)
        self.install_uv(visual.data)
        visual.data.calc_loop_triangles()
        count = len(visual.data.loop_triangles)
        bpy.ops.export_scene.gltf(
            filepath=str(exports / (self.part + ".glb")),
            export_format="GLB",
            use_selection=True,
            export_apply=True,
            export_tangents=True,
            export_image_format="NONE",
        )
        print(f"ASTER FORTIFICATION {self.part}: {count} triangles, {len(visual.data.materials)} surfaces")
        visual.name = original_name
        bpy.data.objects.remove(visual, do_unlink=True)


def wall(part, heavy):
    m = Kit(part)
    m.profile("Reinforced casting", [(.027, -3.30), (.027, .388), (2.70, .386), (3.15, .320),
              (3.159, -3.235), (2.73, -3.30)], (-1.975, 1.975), 0, "EnvConcrete", .031)
    m.profile("Foundation rail and toe", [(.027, -3.43), (.027, .488), (.223, .54),
              (.377, .35), (.377, -3.31), (.220, -3.43)], (-1.979, 1.979), 0, "EnvConcreteFoot", .037)
    for side in (-1, 1):
        skin = .39 if side > 0 else -3.306
        m.box("Upper structural spine", 0, 2.873, skin+side*.007, 3.95, .355, .264, "EnvGraphite", .029)
        m.box("Steel-clad upper edge", 0, 3.014, skin+side*.091, 3.94, .163, .145, "BunkerRim", .026)
        m.box("Toe protection", 0, .285, skin+side*.082, 3.95, .39, .148, "BunkerArmor", .025)
        for x in (-1.71, 1.71):
            z = lambda offset: skin + offset*side
            brace = [(0.063, z(-.118)), (.088, z(.277 if side > 0 else .222)),
                     (.459, z(.355 if side > 0 else .207)), (1.354, z(.325 if side > 0 else .182)),
                     (2.679, z(.153)), (2.925, z(.112)), (2.76, z(-.102))]
            m.profile("Tapered buttress web", brace, (x-.218, x+.218), 0, "BunkerArmor", .030)
            m.profile("Outer buttress flange", [(y, depth+side*.021) for y, depth in brace[1:6]] +
                      [(2.60,z(.045)),(.405,z(.09)),(.125,z(.19))],
                      (x-.101,x+.101), 0, "BunkerRim", .018)
            for y, depth in ((.42,.335),(1.23,.312),(2.592,.168)):
                z_mount = skin+side*(depth if side > 0 else min(depth, .197))
                m.box("Buttress anchor nut plate", x, y, z_mount, .217, .10, .036, "EnvGraphite", .009)
                for off in (-.055,.055):
                    m.bolt(x+off, y, z_mount+side*.019, 2, side, .020)
        for bay in (-1, 1):
            x = bay*.747
            m.frame("Recessed panel gasket", x-.718, .38, x+.718, 2.757, skin+side*.020, .080, "EnvSeal", .147)
            panel = "BunkerArmor" if heavy and side < 0 else "EnvSandArmor"
            m.frame("Replaceable blast plate", x-.672, .418, x+.672, 2.709, skin+side*.066,
                    .103, panel, .154)
            for dx in (-.492,.492):
                for height in (.592, 2.487):
                    m.bolt(x+dx, height, skin+side*.110, 2, side, .027)
            if (heavy and bay > 0) or (side < 0 and bay < 0):
                m.vent(x, 2.25 if heavy else 1.72, skin+side*.07, .87, .28, side, 4)
            else:
                m.frame("Inspection recess", x-.26, .646, x+.26, 1.072,
                        skin+side*.119, .028, "EnvGraphite", .063)
                m.frame("Gasketed service lid", x-.213, .69, x+.213, 1.028,
                        skin+side*.139, .029, "BunkerRim", .054)
                m.box("Service latch", x+.128,.861,skin+side*.161,.053,.141,.032,"EnvSeal",.008)
                for dx in (-.154,.154):
                    m.bolt(x+dx,.739,skin+side*.153,2,side,.018)
        m.hash_marks(-1.43, .315, skin+side*.161, 17)
        if heavy:
            for x in (-1.453,1.453):
                route_p = [(x,.45,skin+side*.083),(x,1.84,skin+side*.106),
                           (x,2.52,skin+side*.134),(x,2.76,skin+side*.222)]
                for a,b in zip(route_p,route_p[1:]):
                    m.round("Protected services riser",a,b,.027,.027,"EnvGraphite",8)
                for height in (.75,1.57,2.43):
                    m.box("Cable saddle",x,height,skin+side*.118,.113,.053,.068,"BunkerRim",.006)
    wall_top(m)
    return m


def wall_top(m):
    # The walkable datum stays at 3.18 m in the short walls and 6.36 m in the scaled walls.
    m.box("Deck backing plate",0,3.072,-1.46,3.99,.209,3.695,"EnvGraphite",.022)
    for row in range(5):
        z=-3.296+(row+.5)*.736
        for x in (-.992,.992):
            m.box("Flush nonskid walk plate",x,3.151,z,1.965,.059,.720,"BunkerArmor",.012)
        for x in (-1.819,1.819):
            m.bolt(x,3.177,z+.224,1,1,.022)
    for z in (-3.265,.348):
        m.box("Continuous edge channel",0,3.163,z,3.97,.049,.112,"EnvGraphite",.008)
        for n in range(17):
            m.box("Drain grate web", (n-8)*.223,3.182,z,.040,.010,.093,"BunkerRim",.002)
    return m


def parapet(wings):
    m=Kit("parapet_wings" if wings else "parapet_wall")
    spans=[(-1.665,.67),(1.665,.67)] if wings else [(0,3.96)]
    for x,width in spans:
        left,right=x-width*.5,x+width*.5
        m.profile("Desert blast shield", [(-.035,-.281),(.58,-.227),(1.032,-.165),(1.121,.072),
                  (.959,.270),(.792,.344),(.115,.422),(-.035,.291)], (left,right),0,"BunkerArmor",.034)
        m.profile("Replaceable weather cap",[(.989,-.163),(1.052,-.188),(1.121,-.113),
                  (1.118,.162),(1.065,.182),(1.009,.122)], (left+.018,right-.018),0,"BunkerRim",.018)
        for n in range(max(1,round(width/.98))):
            count=max(1,round(width/.98))
            step=width/count
            panel=left+(n+.5)*step
            m.frame("Inner shield plate",panel-step*.438,.182,panel+step*.438,.882,-.205,.112,"EnvSandArmor",.068)
            for dx in (-step*.345,step*.345):
                m.bolt(panel+dx,.683,-.257,2,-1,.026)
        for dx in (-width*.30,width*.30):
            m.profile("Toe gusset",[(.010,-.29),(.196,-.275),(.612,-.211),
                      (.647,-.143),(.135,-.109)],(x+dx-.057,x+dx+.057),0,"BunkerRim",.012)
        m.box("Lower rear steel strip",x,.067,-.281,width-.043,.104,.023,"EnvGraphite",.009)
        m.box("External lower clamp",x,.228,.347,width-.072,.088,.105,"BunkerRim",.017)
        if width > 1:
            m.hash_marks(x-1.42,.175,-.305,3,.57,-1)
            m.hash_marks(x+1.23,.175,-.305,3,.57,-1)
    return m


def plates(core=False):
    m = Kit("gate_panels" if core else "gate_leaf")
    for direction in (-1,1) if core else (1,):
        x=direction*.872
        m.frame("Load bearing door leaf", x-.857,.0415,x+.857,3.1625,0,.644,"EnvGraphite",.133)
        for side in (-1,1):
            z = lambda offset: side*offset
            ribs = 4 if core else 3
            for i in range(ribs):
                y = .43+i*(2.43/ribs)
                inset = .044 if core else .082
                m.frame("Replaceable impact shield",x-.754,y,x+.754,y+2.32/ribs,z(.351),.13,
                        "BunkerArmor" if core else "EnvSandArmor",inset)
                for xbolt in (x-.673,x+.673):
                    m.bolt(xbolt,y+.11,z(.407),2,side,.027)
            for sign in (-1,1):
                corner=x+sign*.75
                m.box("Leaf extrusion",corner,1.59,z(.345),.142,2.953,.177,"BunkerRim",.030)
                for height in (.668,1.537,2.343):
                    m.box("Shear stop",corner,height,z(.432),.136,.16,.061,"EnvGraphite",.009)
            m.box("Lower wear rail",x,.265,z(.371),1.552,.14,.123,"EnvGraphite",.018)
            m.hash_marks(x-.66,.207,z(.435),8,.91,side)
            m.box("Door status slot carrier",x,2.98,z(.377),1.11,.103,.08,"EnvSeal",.013)
            for n in range(4 if core else 3):
                m.box("Low-output reflector",x+(n-1)*.242,2.98,z(.421),.178,.023,.013,"EnvReflector",.003)
    return m


def gate_frame(core):
    m = Kit("core_frame" if core else "gate_frame")
    m.box("Sealed floor guide" if core else "Recessed floor track",0,.027,0,3.978,.052,1.145,"EnvGraphite",.013)
    m.frame("Ceiling transfer beam",-1.995,3.146,1.995,3.602,0,1.04,"BunkerArmor",.171)
    for side in (-1,1):
        m.frame("Protected inspection chamber",-1.54,3.26,1.54,3.55,side*.526,.113,"EnvGraphite",.071)
        for x in (-1.14,-.38,.38,1.14):
            m.box("Header anchor",x,3.409,side*.585,.145,.154,.027,"BunkerRim",.011)
            m.bolt(x,3.414,side*.600,2,side,.025)
    if core:
        for i in range(-4, 5):
            m.box("Protected core header vent", i*.284,3.546,.590,.112,.069,.032,"EnvSeal",.004)
        for side in (-1,1):
            m.box("Interior guide cover",0,3.17,side*.531,3.47,.138,.152,"BunkerRim",.013)
    for sign in (-1,1):
        x=sign*1.871
        m.profile("Captured jamb mechanism",[(.049,-.496),(.31,-.568),(2.75,-.483),(3.30,-.435),
                  (3.49,.409),(2.89,.544),(.391,.588),(.055,.432)],(x-.129,x+.129),0,"BunkerRim",.020)
        for side in (-1,1):
            m.box("Guideway recess",x,1.622,side*.486,.151,2.335,.093,"EnvSeal",.015)
            m.round("Shielded actuator rod",(x,.57,side*.543),(x,2.87,side*.543),.032,.032,"EnvFastener",12)
            for y in (.525,1.43,2.891):
                m.box("Guideway retaining shoe",x,y,side*.539,.205,.172,.089,"EnvGraphite",.012)
                m.bolt(x,y,side*.584,2,side,.027)
            m.hash_marks(x-.067,.892,side*.593,2,.48,side)
    return m


def cargo(leaf):
    m = Kit("freight_leaf" if leaf else "freight_gantry")
    if leaf:
        m.frame("Sealed freight gate skin",-6.79,.004,6.79,8.10,0,.741,"EnvGraphite",.29)
        for i in range(5):
            y=(i+.5)*1.566+.13
            m.frame("Stacked lift panel",-6.631,y-.709,6.631,y+.722,.400,.13,"BunkerArmor",.233)
            m.box("Extruded transverse rail",0,y+.573,.485,12.85,.238,.101,"BunkerRim",.026)
            for x in (-5.35,-2.62,0,2.62,5.35):
                m.bolt(x,y+.577,.54,2,1,.061)
        for x in [-5.62,5.62]:
            m.vent(x,6.404,.445,1.233,.73,1,5)
            m.hash_marks(x-.38,.472,.485,4,1.0)
        m.frame("Centre lock spine",-.239,.37,.239,7.828,.490,.172,"EnvGraphite",.071)
        for y in (1.01,2.67,4.35,6.03,7.37):
            m.box("Locking shoe",0,y,.594,.29,.185,.085,"BunkerRim",.013)
        return m
    m.profile("Overhead load transfer box",[(8.17,-4.65),(16.35,-4.60),(16.99,-3.93),
               (16.98,.823),(16.35,1.479),(9.113,1.48),(8.143,.61)],(-10.40,10.40),0,"EnvConcrete",.26)
    m.frame("Armoured overhead header",-10.34,8.41,10.34,10.67,1.631,1.37,"BunkerArmor",.58)
    m.frame("Steel weather brow",-10.33,15.46,10.33,16.79,1.41,.844,"BunkerRim",.41)
    for x in (-8.59,8.59):
        m.profile("Flared structural leg",[(.01,-4.46),(.01,2.12),(1.58,2.83),(7.22,2.31),
                   (8.59,1.58),(12.48,1.52),(12.52,-4.53)],(x-1.78,x+1.78),0,"EnvConcrete",.19)
        m.frame("Jamb armour",-1.62+x,.24,1.62+x,8.471,2.11,.573,"EnvSandArmor",.38)
        m.frame("Jamb return",-1.50+x,.39,1.50+x,3.23,2.426,.41,"BunkerArmor",.31)
        m.vent(x,6.736,2.408,2.86,1.255,1,7)
        m.hash_marks(x-1.2,.561,2.678,8,1.83)
        for p in (-1.12,1.12):
            m.round("Shielded power conduit",(x+p,3.28,2.43),(x+p,5.489,2.19),.093,.079,"EnvGraphite",10)
            for y in (3.492,4.375,5.112):
                m.box("Conduit clamp",x+p,y,2.382,.407,.115,.231,"BunkerRim",.03)
    for i in range(7):
        x=(i-3)*2.71
        m.vent(x,13.586,1.548,2.479,2.413,1,8)
        m.box("Slatted chamber sill",x,11.865,1.64,2.466,.23,.342,"EnvGraphite",.029)
        for sign in (-1,1):
            m.bolt(x+sign*.978,11.889,1.815,2,1,.06)
    for x in (-6.715,-4.04,4.04,6.715):
        m.frame("Recessed dock reflector",x-.79,9.135,x+.79,9.549,2.19,.11,"EnvSeal",.075)
        m.box("Dock reflector",x,9.34,2.253,1.315,.138,.049,"EnvReflector",.021)
    for x in (-8.22,-4.11,0,4.11,8.22):
        m.frame("Rear maintenance bay",x-1.87,9.123,x+1.87,15.61,-4.609,.105,"BunkerArmor",.30)
        m.vent(x,12.942,-4.647,3.34,1.89,-1,7)
    return m


def platform(kind):
    m = Kit(kind)
    if kind == "turret_platform":
        m.deck(3.76, 3.70, .435, spacing=1.3, lip=.13)
        for x in (-1.24, 1.24):
            m.profile("Hinged triangular foundation brace",[(-2.135,-2.07),(-2.135,-1.77),
                      (-.78,.71),(-.39,1.51),(-.28,1.63),(-.31,-2.11)],
                      (x-.158,x+.158),0,"BunkerArmor",.045)
            for y in (-1.91,-1.19,-.49):
                m.box("Anchor saddle",x,y,-1.833,.36,.176,.085,"BunkerRim",.02)
                for off in (-.11,.11):
                    m.bolt(x+off,y,-1.789,2,1,.030)
        return m
    if kind == "firing_bay":
        m.deck(3.864, 2.71, .414, spacing=1.3)
        for z in (-.293, 1.26):
            m.box("Slab anchor",0,-.409,z,2.52,.392,.179,"BunkerRim",.028)
        m.profile("Outward protected observation ledge",
                  [(.01,2.119),(.161,2.143),(.685,2.157),(.754,2.224),
                   (.753,2.285),(.667,2.321),(-.035,2.285)],
                  (-1.91,1.91),0,"BunkerArmor",.04)
        for x in (-1.47, 0, 1.47):
            m.box("Recessed blast shield toe",x,.237,2.109,.233,.397,.106,"BunkerRim",.025)
        for obj in m.collection.objects:
            if obj.name.startswith(("Continuous deck","Replaceable walking","Drain","Inset drain","Deck edge","Captured fastener")):
                for vertex in obj.data.vertices:
                    vertex.co.y -= .96
        return m
    if kind == "bulba_deck":
        m.deck(6.65, 3.36, .44, spacing=1.128)
        for station in (-2.12,0,2.12):
            m.collar("Flush armament transfer collar",station,0,
                     [(1.002,-.060),(1.017,-.011),(.945,.001),(.885,-.038),(.880,-.059)],"BunkerRim",24)
            for side in (-1,1):
                for offset in (-.67,.67):
                    m.box("Armament mount pin slot",station+offset,-.001,side*.986,.158,.029,.134,"EnvSeal",.008)
                    m.bolt(station+offset,-.001,side*.986,1,1,.042)
        for x in (-2.38,2.38):
            m.profile("Deep reinforced cross frame",[(-.736,-.95),(-.423,-1.475),(-.20,-1.49),
                      (-.21,1.48),(-.424,1.33),(-.731,.80)],(x-.17,x+.17),0,"BunkerRim",.038)
        return m
    if kind == "upper_service_deck":
        m.deck(3.80, 4.0, .51, spacing=1.23)
        for side in (-1,1):
            m.box("Underslung joint cleat",side*1.632,-.37,0,.346,.152,3.8,"BunkerRim",.037)
            m.box("Tie rod port",side*1.216,-.229, 1.986,.317,.231,.022, "EnvSeal",.006)
        return m
    if kind == "ramp":
        m.box("Ramp spine",0,-.118,0,2.38,.224,.994,"BunkerArmor",.019)
        for side in (-1,1):
            x=side*1.075
            m.box("Continuous extruded ramp rim",x,-.028,0,.185,.054,.992,"BunkerRim",.013)
            m.box("Recessed drain strip",x-.142*side,-.020,0,.075,.035,.969,"EnvGraphite",.006)
        for section in range(12):
            z=(section+.5-6)/12
            m.box("Flush perforated ramp panel",0,-.028,z,1.984,.056,.0763,"BunkerArmor",.011)
            m.box("Recessed traction seam",0,-.003,z-.032,1.961,.011,.009,
                  "EnvHazard" if section in (0,11) else "EnvGraphite",.002)
        for z in (-.477,.477):
            m.box("Machined ramp threshold",0,-.027,z,2.351,.057,.046,"BunkerRim",.007)
        return m
    raise ValueError(kind)


def ring(kind):
    m = Kit(kind)
    if kind == "plinth":
        radius, height, radius_scale = 1.1944, .64, 1.0
        m.collar("Keyed cast foot",0,0,[(.19,.02),(1.12,.01),(radius,.088),(1.08,.283),(.97,.337),(.19,.317)],
                 "BunkerArmor",20)
        m.collar("Bearing shroud",0,0,[(.826,.282),(1.051,.275),(1.106,.394),(1.035,.518),
                 (.943,.549),(.815,.486)],"BunkerRim")
        m.collar("Occupied or empty mounting face",0,0,[(.23,.474),(.932,.486),(.952,.551),(.894,height),
                 (.33,height),(.23,.591)],"EnvGraphite")
        m.collar("Recessed splined service drive",0,0,[(.191,.611),(.421,.611),(.45,.755),
                 (.412,.845),(.21,.842)],"EnvSeal",24)
        m.collar("Captive connector cap",0,0,[(.383,.634),(.493,.637),(.545,.83),(.546,.932),
                 (.511,.991),(.455,.993),(.412,.861)],"BunkerRim",24)
        collar_h = .542
        lock_r = .97
    else:
        radius, height, radius_scale = 1.76, .01, 1.72/1.76
        m.collar("Air defence deck bearing casting",0,0,[(.19,-.28),(1.52,-.281),(1.76,-.132),(1.72,-.026),
                 (1.63,0),(.19,0)],"BunkerArmor",32)
        m.round("Closed landing surface",(0,-.095,0),(0,0,0),1.53,1.51,"BunkerArmor",32)
        m.collar("Inspection channel around bearing",0,0,[(.89,-.026),(1.09,-.03),(1.08,-.007),(.895,.006)],
                 "BunkerRim",32)
        lock_r, collar_h = 1.09,.008
        # The four gaps stay on the original ring's service plane. This rim follows the old envelope.
        for quadrant in range(4):
            center = pi*.5*quadrant
            angles = [center+(i-4.5)*.169 for i in range(10)]
            guard_outline = [(1.57*cos(a),1.57*sin(a)) for a in angles]
            guard_outline += [(1.734*cos(a),1.734*sin(a)) for a in reversed(angles)]
            m.profile("Curved fragment shield",guard_outline,(-.02,.277),1,"BunkerArmor",.026)
            m.profile("Curved replacement cap",guard_outline,(.258,.306),1,"BunkerRim",.018)
            xa,za=1.64*cos(center),1.64*sin(center)
            m.box("Visibility stripe",xa,.308,za,.168,.012,.069,"EnvHazard",.003)
    for index in range(12):
        a=index*tau/12
        x,z=lock_r*cos(a),lock_r*sin(a)
        m.bolt(x,collar_h,z,1,1,.035 if kind=="plinth" else .019)
        if index % 3 == 0:
            lower = .001 if kind=="plinth" else -.45
            upper = .221 if kind=="plinth" else -.14
            r = radius*.816
            m.box("Shear transfer lug",r*cos(a),(lower+upper)*.5,r*sin(a),
                  .368 if kind=="plinth" else .492,upper-lower,.428,"EnvGraphite",.032)
    if radius_scale != 1.0:
        for obj in m.collection.objects:
            for vertex in obj.data.vertices:
                vertex.co.y *= radius_scale
    return m


def stinger_seat():
    m = Kit("stinger_seat")
    m.collar("Recessed Stinger bearing seat",0,0,[(.63,-.067),(1.063,-.069),(1.056,-.028),
             (.99,.004),(.75,.004),(.668,-.027)],"BunkerRim",28)
    for index in range(8):
        angle = tau*index/8
        m.bolt(.926*cos(angle),.004,.926*sin(angle),1,1,.023)
    return m


def corner():
    m = Kit("corner_stile")
    silhouette = [(-.01,-.573),(-.01,.446),(.776,.575),(5.94,.459),
                  (9.94,.324),(10.79,.138),(10.79,-.49)]
    m.profile("Concrete cladding return",silhouette,(-.479,.479),0,"EnvConcrete",.045)
    for x in (-.382,.382):
        m.profile("Service jamb extrusion",[(.176,.367),(.628,.59),(9.992,.414),
                  (10.53,.125),(10.29,.028),(.197,.258)],(x-.114,x+.114),0,"BunkerRim",.025)
        for y,z in ((.5,.57),(2.93,.529),(5.32,.481),(7.81,.423),(9.92,.403)):
            m.bolt(x,y,z,2,1,.038)
    m.box("Weather sealed cable cavity",0,4.417,.444,.265,7.44,.106,"EnvGraphite",.023)
    for x in (-.076,.042):
        m.round("Protected cable", (x,.784,.496),(x,8.068,.457),.025,.023,"BunkerRim",8)
    for y in (1.071,2.581,4.912,7.521,8.109):
        m.box("Cable saddle",0,y,.493,.259,.10,.079,"BunkerArmor",.009)
    m.hash_marks(-.281,.488,.55,4,.83)
    return m


def bastion():
    m = Kit("canyon_bastion")
    frontal=[(.02,-.15),(2.32,.12),(7.28,-.43),(8.44,-1.13),
             (8.68,-1.35),(8.21,-4.14),(.02,-4.69)]
    m.profile("Sloping bastion formwork",frontal,(-2.605,2.605),0,"EnvConcrete",.107)
    m.profile("Main bearing deck",[(8.255,-4.22),(8.255,-.07),(8.584,-.08),
              (8.761,-.499),(8.868,-1.06),(8.868,-3.66),(8.60,-4.22)],
              (-2.66,2.66),0,"BunkerRim",.073)
    m.profile("Sealed deck seat",[(8.54,-3.69),(8.54,-.39),(8.782,-.39),
              (8.874,-.64),(8.874,-3.562)],
              (-2.36,2.36),0,"BunkerArmor",.052)
    for side in (-1,1):
        x=side*1.851
        m.profile("Tapered deck support rib",[(.103,-.55),(.223,.278),(1.42,.344),(7.05,-.384),
                  (8.22,-.51),(8.355,-.852),(7.94,-1.19),(.188,-1.19)],
                  (x-.299,x+.299),0,"BunkerArmor",.055)
        m.profile("Rib outer flange",[(.518,.287),(1.62,.307),(7.18,-.399),
                  (7.897,-.589),(7.56,-.760),(.724,-.018)],(x-.17,x+.16),0,"BunkerRim",.025)
        for y,z in ((.78,.281),(2.20,.236),(3.8,.051),(5.51,-.137),(6.92,-.323)):
            m.box("Bastion armoured service block",x,y,z,.265,.182,.123,"EnvGraphite",.012)
            m.bolt(x,y,z+.064,2,1,.041)
        for y,z in ((1.15,-4.55),(3.28,-4.39),(5.37,-4.30),(7.22,-4.22)):
            m.frame("Rear anchor access plate",x-.332,y-.221,x+.332,y+.221,z,.185,"BunkerRim",.079)
            m.bolt(x,y,z-.084,2,-1,.048)
    for bay in (-.83,.83):
        m.profile("Recessed warm painted blast coat",[(.55,-.037),(.68,.015),
                  (2.31,.123),(6.63,-.35),(7.31,-.433),(7.40,-.64),(.55,-.33)],
                  (bay-.674,bay+.674),0,"EnvSandArmor",.052)
        m.vent(bay,2.01,.118,.818,.629,1,5)
    for x in (-1.5,1.5):
        m.round("Service terminal exhaust",(x,8.845,-2.26),(x,9.21,-2.26),.086,.072,"EnvGraphite",10)
    m.hash_marks(-1.48,.668,.021,17)
    m.box("Recessed task strip",0,7.502,-.280,2.72,.238,.164,"EnvGraphite",.026)
    for x in (-.88,0,.88):
        m.box("Amber strip diffuser",x,7.503,-.193,.72,.055,.024,"EnvReflector",.006)
    return m


def breach():
    m = Kit("breach")
    random = Random(38941)
    for n in range(31):
        x = random.uniform(-1.89,1.56)
        z = random.uniform(-.347,.356)
        taper = 1 - abs(x)*.20
        width = random.uniform(.065,.236) * taper
        height = random.uniform(.026,.238) * taper
        depth = random.uniform(.031,.094)
        sides = 6 if n % 2 else 5
        a = random.uniform(0,tau)
        outline = [(x+width*random.uniform(.72,1.14)*cos(a+i*tau/sides),
                    z+depth*random.uniform(.67,1.12)*sin(a+i*tau/sides)) for i in range(sides)]
        frag = m.profile("Fractured aggregate", outline,(-.025,height),1,
                         ("EnvConcrete","EnvConcreteFoot","EnvSandArmor")[n%3],.005)
        for vertex in frag.data.vertices:
            if vertex.co.z >= 0:
                vertex.co.z *= random.uniform(.58,1.28)
    for x in (-1.56,-.38,.46,1.22):
        m.round("Sheared rebar end",(x,.035,-.145),(x+.145,.183,-.174),.009,.008,"EnvGraphite",6)
    return m


kits = [
    wall("wall", True), wall("wall_outwork", False), parapet(False), parapet(True),
    gate_frame(False), gate_frame(True), plates(), plates(core=True),
    cargo(False), cargo(True), corner(), bastion(), breach(), ring("plinth"),
    ring("dragonfly_deck"), stinger_seat(),
]
kits += [platform(name) for name in ("turret_platform","firing_bay","bulba_deck","upper_service_deck","ramp")]

for kit in kits:
    kit.export()

# The Blender source uses the exact project tile maps, packed for portability.
# These repeated textures are assigned once in Godot rather than embedded 21 times.
for name, material in materials.items():
    if name in {"EnvHazard", "EnvReflector", "EnvSeal"}:
        continue
    set_name = "concrete_wall_007" if name.startswith("EnvConcrete") else "blue_metal_plate"
    diffuse = bpy.data.images.load(str(options.texture_root / (set_name + "_diff_2k.jpg")), check_existing=True)
    normal = bpy.data.images.load(str(options.texture_root / (set_name + "_nor_gl_2k.jpg")), check_existing=True)
    packed = bpy.data.images.load(str(options.texture_root / (set_name + "_arm_2k.jpg")), check_existing=True)
    normal.colorspace_settings.name = "Non-Color"
    packed.colorspace_settings.name = "Non-Color"
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    for image, vertical in [(diffuse,180),(normal,-170),(packed,-490)]:
        tile = nodes.new("ShaderNodeTexImage")
        tile.image = image
        tile.location = (-780, vertical)
        if image == diffuse:
            mix = nodes.new("ShaderNodeMixRGB")
            mix.blend_type = "MULTIPLY"
            mix.inputs[0].default_value = 1
            mix.inputs[2].default_value = (*palette[name][0],1)
            mix.location = (-419,180)
            links.new(tile.outputs["Color"],mix.inputs[1])
            links.new(mix.outputs["Color"],bsdf.inputs["Base Color"])
        elif image == normal:
            convert = nodes.new("ShaderNodeNormalMap")
            convert.inputs["Strength"].default_value = .66
            convert.location = (-445,-150)
            links.new(tile.outputs["Color"],convert.inputs["Color"])
            links.new(convert.outputs["Normal"],bsdf.inputs["Normal"])
        else:
            split = nodes.new("ShaderNodeSeparateColor")
            split.location = (-492,-460)
            links.new(tile.outputs["Color"],split.inputs[0])
            links.new(split.outputs["Green"],bsdf.inputs["Roughness"])
            multiplier = nodes.new("ShaderNodeMath")
            multiplier.operation = "MULTIPLY"
            multiplier.inputs[1].default_value = palette[name][1]
            multiplier.location = (-290,-385)
            links.new(split.outputs["Blue"],multiplier.inputs[0])
            links.new(multiplier.outputs[0],bsdf.inputs["Metallic"])
for i, kit in enumerate(kits):
    objects=list(kit.collection.objects)
    pivot=bpy.data.objects.new(kit.part+" · metre pivot",None)
    kit.collection.objects.link(pivot)
    pivot.empty_display_size=.42
    pivot.location=(25*(i%4),-16*(i//4),0)
    for component in objects:
        kit.install_uv(component.data)
        component.parent=pivot

for section in bpy.data.screens:
    for area in section.areas:
        if area.type == "VIEW_3D":
            area.spaces.active.region_3d.view_distance = 51
            area.spaces.active.region_3d.view_location = (12,-6,2)
            area.spaces.active.shading.color_type = "MATERIAL"
bpy.ops.file.pack_all()
source_model = options.root / "art_source/environment_01/fortifications.blend"
source_model.parent.mkdir(exist_ok=True, parents=True)
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(source_model),compress=True)
