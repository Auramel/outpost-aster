"""Model and export the Environment Revision 01 infrastructure kit with Blender 5.3.

Run from the checkout with:
    blender -b -t 4 --python art_source/environment_r01/build_infrastructure.py

The source can additionally take --textures PATH and --output PATH (a project root)
after Blender's -- separator when staging outside the checkout.
"""

import argparse
from math import cos, pi, sin, tau
from pathlib import Path
from tempfile import TemporaryDirectory
import sys

import bmesh
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
ARGS = argparse.ArgumentParser()
ARGS.add_argument("--textures", type=Path, default=ROOT / "assets/art/materials")
ARGS.add_argument("--output", type=Path, default=ROOT)
OPTIONS = ARGS.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
EXPORT_DIR = OPTIONS.output / "assets/art/models/environment_01/infrastructure"
OUTPUT_SOURCE = OPTIONS.output / "art_source/environment_r01/infrastructure.blend"
EXPORT_DIR.mkdir(parents=True, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)


def game(point):
    x, y, z = point
    return Vector((x, -z, y))


def texture(name, linear=False):
    key = f"Infrastructure trim / {name}"
    image = bpy.data.images.get(key)
    if image is not None:
        return image
    image = bpy.data.images.load(str(OPTIONS.textures / name), check_existing=False)
    image.name = key
    if linear:
        image.colorspace_settings.name = "Non-Color"
    if max(image.size) > 768:
        image.scale(768, 768)
    if linear:
        image.pack()
    else:
        # Blender's JPEG color metadata was rejected by the embedded Godot
        # decoder. Keep the same sRGB image and use lossless PNG for diffuse.
        with TemporaryDirectory(prefix="aster-infra-png-") as directory:
            png = Path(directory) / (Path(name).stem + ".png")
            image.file_format = "PNG"
            image.save(filepath=str(png))
            payload = png.read_bytes()
            image.pack(data=payload, data_len=len(payload))
            image.filepath_raw = str(Path(name).with_suffix(".png"))
    return image


def finish(name, rgb, roughness, metallic, maps=None, glow=0.0):
    material = bpy.data.materials.new(f"R01 Infrastructure {name}")
    material.diffuse_color = (*rgb, 1)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if glow:
        bsdf.inputs["Emission Color"].default_value = (*rgb, 1)
        bsdf.inputs["Emission Strength"].default_value = glow
    if not maps:
        return material

    def map_node(source, position, linear=False):
        node = nodes.new("ShaderNodeTexImage")
        node.image = texture(source, linear)
        node.location = position
        return node

    base, normal_map, arm = maps
    base_color = map_node(base, (-650, 310))
    tint = nodes.new("ShaderNodeMix")
    tint.data_type = "RGBA"
    tint.blend_type = "MULTIPLY"
    tint.inputs[0].default_value = 1.0
    next(socket for socket in tint.inputs if socket.identifier == "B_Color").default_value = (*rgb, 1)
    tint.location = (-400, 310)
    links.new(base_color.outputs["Color"], next(socket for socket in tint.inputs if socket.identifier == "A_Color"))
    links.new(next(socket for socket in tint.outputs if socket.type == "RGBA"), bsdf.inputs["Base Color"])
    normal = nodes.new("ShaderNodeNormalMap")
    normal.inputs["Strength"].default_value = .72
    normal.location = (-410, -220)
    links.new(map_node(normal_map, (-650, -235), True).outputs["Color"], normal.inputs["Color"])
    links.new(normal.outputs["Normal"], bsdf.inputs["Normal"])

    surface_map = map_node(arm, (-650, 35), True)
    channels = nodes.new("ShaderNodeSeparateColor")
    channels.mode = "RGB"
    channels.location = (-415, 28)
    links.new(surface_map.outputs["Color"], channels.inputs["Color"])
    links.new(channels.outputs["Green"], bsdf.inputs["Roughness"])
    group = bpy.data.node_groups.get("glTF Material Output")
    if group is None:
        group = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
        group.interface.new_socket(name="Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    output = nodes.new("ShaderNodeGroup")
    output.node_tree = group
    output.location = (-160, -360)
    links.new(channels.outputs["Red"], output.inputs["Occlusion"])
    return material


CONCRETE_MAPS = tuple(f"fortification/concrete_wall_007_{suffix}_2k.jpg" for suffix in ("diff", "nor_gl", "arm"))
STEEL_MAPS = tuple(f"fortification/blue_metal_plate_{suffix}_2k.jpg" for suffix in ("diff", "nor_gl", "arm"))

CONCRETE = finish("Concrete", (.88, .85, .79), .88, .0, CONCRETE_MAPS)
ARMOR = finish("Armor", (.61, .61, .55), .67, .27, STEEL_MAPS)
BONE = finish("Enamel", (.94, .88, .77), .62, .18, STEEL_MAPS)
FRAME = finish("Frame", (.30, .31, .29), .72, .46, STEEL_MAPS)
SHADE = finish("Recess", (.028, .032, .034), .86, .08)
STEEL = finish("Hardware", (.24, .26, .26), .52, .78)
HAZARD = finish("Ochre", (.51, .29, .080), .72, .07)
CHALK = finish("Chalk", (.59, .54, .43), .79, .04)
CLINIC = finish("Burgundy", (.22, .071, .055), .72, .16)
LIGHT = finish("Lens", (.72, .78, .76), .40, .1, glow=.10)
GASKET = finish("Gasket", (.050, .051, .043), .89, .04)


def module(name):
    model = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(model)
    return model


def mesh(model, name, vertices, faces, material, bevel=0, smooth=False):
    geometry = bpy.data.meshes.new(name)
    geometry.from_pydata([game(point) for point in vertices], [], faces)
    geometry.validate(verbose=False)
    bm = bmesh.new()
    bm.from_mesh(geometry)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(geometry)
    bm.free()
    geometry.update()
    uv = geometry.uv_layers.new(name="Meters")
    for polygon in geometry.polygons:
        polygon.use_smooth = smooth and len(polygon.vertices) == 4
        normal = polygon.normal
        axis = max(range(3), key=lambda index: abs(normal[index]))
        tangents = [i for i in range(3) if i != axis]
        for loop_index in polygon.loop_indices:
            point = geometry.vertices[geometry.loops[loop_index].vertex_index].co
            uv.data[loop_index].uv = (point[tangents[0]] * .51, point[tangents[1]] * .51)
    obj = bpy.data.objects.new(name, geometry)
    model.objects.link(obj)
    geometry.materials.append(material)
    if bevel > 0:
        edge = obj.modifiers.new("Machined radius", "BEVEL")
        edge.width = bevel
        edge.segments = 2 if bevel >= .055 else 1
        edge.affect = "EDGES"
        edge.harden_normals = True
        edge.loop_slide = False
        obj.modifiers.new("Face-weighted normals", "WEIGHTED_NORMAL").keep_sharp = True
    return obj


def loft(model, name, polygons, material, bevel=0, smooth=False, cap=True):
    size = len(polygons[0])
    faces = [tuple(reversed(range(size)))] if cap else []
    for layer in range(len(polygons) - 1):
        for index in range(size):
            first = layer * size + index
            next_index = layer * size + (index + 1) % size
            faces.append((first, next_index, next_index + size, first + size))
    if cap:
        faces.append(tuple((len(polygons) - 1) * size + i for i in range(size)))
    return mesh(model, name, [point for ring in polygons for point in ring],
                faces, material, bevel, smooth)


def rectangle(a, b, width, length, corner):
    x, y = width * .5, length * .5
    k = min(corner, x * .49, y * .49)
    if k <= 0:
        return [(a-x,b-y), (a+x,b-y), (a+x,b+y), (a-x,b+y)]
    return [(a-x+k,b-y), (a+x-k,b-y), (a+x,b-y+k), (a+x,b+y-k),
            (a+x-k,b+y), (a-x+k,b+y), (a-x,b+y-k), (a-x,b-y+k)]


def slab(model, name, x, z, width, depth, bottom, top, material, corner=.04, bevel=.008):
    outline = rectangle(x, z, width, depth, corner)
    return loft(model, name, [[(a,y,b) for a,b in outline] for y in (bottom, top)],
                material, bevel)


def face(model, name, outline, front, depth, material, bevel=.01):
    coords = [(x,y,front(y) if callable(front) else front) for x,y in outline]
    return loft(model, name, [[(x,y,z-depth) for x,y,z in coords], coords], material, bevel)


def plate(model, name, x, y, w, h, z, depth, material, corner=.04, bevel=.008):
    return face(model, name, rectangle(x,y,w,h,corner), z, depth, material, bevel)


def profile(model, name, shape, width, x, material, bevel=.02):
    return loft(model, name, [[(edge+x,y,z) for y,z in shape] for edge in (-width*.5,width*.5)],
                material, bevel)


def pipe(model, name, points, radii, material, sides=12, cap=True):
    positions = [Vector(point) for point in points]
    rings = []
    for index, (at, radius) in enumerate(zip(positions, radii)):
        line = (positions[min(index + 1, len(positions) - 1)] - positions[max(index - 1, 0)]).normalized()
        across = line.cross(Vector((.73, .19, .40))).normalized()
        vertical = line.cross(across).normalized()
        rings.append([tuple(at + radius * (cos(k*tau/sides)*across + sin(k*tau/sides)*vertical))
                      for k in range(sides)])
    return loft(model, name, rings, material, smooth=sides > 8, cap=cap)


def bolt(model, x, y, z, radius=.033, axis=(0,0,1)):
    end = Vector((x,y,z))
    base = end - Vector(axis)*radius*.56
    pipe(model, "Captive fastener", (base,end), (radius*.98,radius*.85), STEEL, 6)


def louver(model, x, y, z, w, h, blades=6, recess=.10):
    plate(model, "Flanged extract hood", x,y,w,h,z,recess,FRAME,min(.135,w*.10),.018)
    plate(model, "Gasketed ventilation throat", x,y,w-.12,h-.10,z+.003,.014,SHADE,.035,.003)
    for k in range(blades):
        center = y + ((k+.5)/blades-.5)*(h-.14)
        height = (h-.14)/blades*.55
        profile(model, "Downward pitched rain blade",
                [(center-height*.35,z+.05),(center-height*.12,z+.075),
                 (center+height*.68,z+.022),(center+height*.36,z+.002)],
                w-.17, x, ARMOR, .003)
    if h > .34:
        for xx in (x-w*.44,x+w*.44):
            for yy in (y-h*.40,y+h*.40):
                bolt(model, xx, yy, z+.012, min(.038,h*.043))


def pipe_with_flange(model, name, points, radius, sides=12):
    pipe(model, name, points, [radius]*len(points), STEEL, sides)
    for location, toward in ((points[0],points[1]),(points[-1],points[-2])):
        at = Vector(location)
        axis = (Vector(toward)-at).normalized()
        pipe(model, "Bolted flange", (at, at+axis*radius*.44), (radius*1.35,radius*1.35), FRAME, sides)


def paint(model, outline, y, material=HAZARD):
    # Markings are near-flush raised inlays. No overlapping coplanar faces.
    return loft(model,"Paint inlay",[[(x,height,z) for x,z in outline] for height in (y-.002,y)],
                material)


def stripe(model, x, z, width, length, y, material=HAZARD):
    paint(model, rectangle(x,z,width,length,.014), y, material)


def command_shell():
    m = module("command_exterior")
    # Local +Z is the existing courtyard-facing glazing plane at 2.275 m.
    profile(m,"Continuous exterior cantilever beam",
            [(-.27,-2.14),(-.047,-2.14),(-.047,2.18),(.31,2.35),(.39,2.58),(.04,2.52),(-.24,1.67)],
            8.86,0,FRAME,.04)
    profile(m,"Armored window brow",
            [(2.974,-2.25),(3.076,-2.25),(3.09,2.01),(2.83,2.58),(2.45,2.55),(2.35,2.32),(2.65,2.34),(2.953,2.17)],
            8.94,0,ARMOR,.045)
    for x in (-3.74,3.74):
        profile(m,"Twin cantilever torsion box",
                [(-.08,1.90),(-.77,1.58),(-2.87,-1.84),(-3.23,-2.28),
                 (-2.32,-2.32),(-.46,-.81),(-.13,-1.09)],
                .61,x,FRAME,.055)
        profile(m,"Torsion box outer armor skin",
                [(-.29,1.68),(-.64,1.49),(-2.66,-1.84),
                 (-2.82,-2.08),(-2.37,-2.09),(-.46,-.28)],
                .055,x+(.322 if x>0 else -.322),ARMOR,.016)
    for x in (-3.06,0,3.06):
        plate(m,"Lower sill access stamping",x,.216,2.57,.246,2.579,.052,ARMOR,.055,.012)
        for dx in (-1.04,1.04):
            bolt(m,x+dx,.225,2.585,.035)
        slab(m,"Cantilever weather light recess",x,1.87,.45,.26,-.226,-.202,FRAME,.046,.006)
        slab(m,"Weather light optic",x,1.87,.33,.15,-.229,-.221,LIGHT,.025,.003)
        plate(m,"Replaceable upper armor",x,2.58,2.50,.27,2.584,.070,FRAME,.063,.012)
        for k in range(5):
            plate(m,"Cooling slot",x+(k-2)*.37,2.592,.25,.052,2.587,.016,SHADE,.018,.002)
    for x in (-4.25,-2.68,-.94,.94,2.68,4.25):
        w = .20 if abs(x) > 4 else .099
        plate(m,"External glass pressure mullion",x,1.56,w,1.44,2.339,.107,FRAME,.018,.006)
        for y in (1.00,2.132):
            bolt(m,x,y,2.345,.027)
    for side in (-1,1):
        face(m,"Armored corner glazing cheek",
             [(side*4.26,.39),(side*4.54,.56),(side*4.54,2.43),(side*4.35,2.57),
              (side*4.25,2.40),(side*4.20,.59)],2.41,.43,ARMOR,.021)
        profile(m,"Rear closure cheek",
                [(.32,-2.31),(2.70,-2.31),(2.70,2.02),(2.42,2.43),(.52,2.31),(.26,1.63)],
                .15,side*4.44,ARMOR,.038)
        for z in (-1.35,-.18,.98):
            profile(m,"Short corner rib",
                    [(.41,z-.09),(2.72,z-.09),(2.72,z+.09),(.51,z+.09)],
                    .14,side*4.55,FRAME,.013)
        plate(m,"Dusty weatherproof corner mark",side*4.35,1.10,.09,.19,2.430,.019,HAZARD,.012,.003)
    louver(m,-2.0,2.02,-2.31,1.25,.42)
    slab(m,"Upturned rear cap",0,-2.19,8.94,.27,2.62,2.96,ARMOR,.042,.032)
    return m


def facade():
    m = module("facade")
    # The current retaining core and its original concave hull remain physics.
    profile(m,"Slip-formed concrete revetment",
            [(0,.25),(1.05,.44),(2.48,.34),(5.68,.09),(9.81,-.66),
             (11.39,-1.14),(11.61,-4.78),(0,-4.78)],6.50,0,CONCRETE,.061)
    profile(m,"Armored folded toe",
            [(0,.29),(.17,.48),(1.01,.50),(2.32,.391),(2.47,.341),(2.36,.18),(.05,.20)],
            6.42,0,FRAME,.042)
    profile(m,"Overlap cap and roofing seam",
            [(9.29,-.54),(9.46,-.25),(9.82,-.32),(10.23,-.70),
             (11.39,-1.14),(11.58,-4.73),(11.38,-4.75),(10.89,-1.24)],
            6.51,0,ARMOR,.051)
    profile(m,"Upper bracing rail",
            [(8.96,-.59),(9.03,-.32),(9.47,-.28),(9.60,-.41),(9.29,-.66)],
            6.48,0,FRAME,.035)
    for x in (-2.91,0,2.91):
        profile(m,"Tapered integral armored buttress",
                [(0,.27),(.17,.72),(1.49,.72),(5.07,.227),(8.44,-.13),
                 (9.73,-.37),(9.84,-.63),(.04,.04)],
                .58 if x else .43,x,ARMOR,.043)
        for y,z,w in ((1.38,.73,.32),(4.79,.272,.31),(8.34,-.109,.28)):
            plate(m,"Shear plate at structural splice",x,y,w,.18,z+.017,.048,FRAME,.042,.013)
            bolt(m,x,y,z+.023,.043)
    for x in (-1.51,1.51):
        y = 4.12
        z_function = lambda height: .37-(height-2.40)*.083
        face(m,"Replaceable sloped apron over cast concrete",
             rectangle(x,y,2.38,2.99,.18),z_function,.105,CONCRETE,.021)
        for zz, yy in ((.30,2.83),(.12,5.40)):
            plate(m,"Panel alignment tongue",x,yy,.46,.085,zz+.026,.036,FRAME,.021,.005)
        z_function = lambda height: .16-(height-5.62)*.17
        face(m,"Upper cold rolled armor facing",
             rectangle(x,7.20,2.34,2.42,.15),z_function,.094,CONCRETE,.021)
        louver(m,x,7.63,-.105,1.88,.60,6)
        profile(m,"Horizontal shelf brace",
                [(4.56,.11),(4.60,.37),(4.79,.40),(4.87,.29),(4.86,.02)],
                2.40,x,FRAME,.026)
        plate(m,"Removable ingress service connector",x,.78,.62,.34,.51,.061,ARMOR,.048,.010)
        for dx in (-.22,.22):
            bolt(m,x+dx,.79,.521,.026)
        for xx in (x-.72,x+.72):
            pipe_with_flange(m,"Below-grade armored conduit",
                            [(xx,.14,.48),(xx,.30,.56),(xx,.97,.56),(xx,1.02,.52)],.052)
    for x in (-2.31,2.31):
        pipe_with_flange(m,"Riser and ingress elbow",
                        [(x,3.78,.149),(x,4.07,.284),(x,7.97,-.072),
                         (x,8.17,-.16),(x,8.18,-.25)],.042)
    # Back and end faces are visible from survey camera, including below the long roof.
    for x in (-2.18,0,2.18):
        plate(m,"Rear exposed rib",x,5.63,.32,10.71,-4.77,.265,FRAME,.073,.028)
        plate(m,"Rear armored utility raceway",x,3.16,1.80,.26,-4.79,.14,ARMOR,.066,.017)
    for y in (2.76,8.50,11.06):
        plate(m,"Rear continuous overlap seam",0,y,6.43,.17,-4.78,.081,FRAME,.041,.013)
    return m


def courtyard():
    m = module("courtyard")
    slab(m,"Continuous foundation",0,0,27.98,22.90,-.178,-.068,FRAME,.11,.020)
    # Large central vehicle lane and side strips stagger their structural joints.
    for center, width, boundaries in (
            (0.,5.36,[-11.41,-5.62,.45,6.79,11.41]),
            (-5.11,4.75,[-11.41,-7.11,-.81,5.29,11.41]),
            (5.11,4.75,[-11.41,-8.70,-2.23,4.85,11.41]),
            (-10.186,5.30,[-11.41,-4.50,2.71,7.92,11.41]),
            (10.186,5.30,[-11.41,-5.25,.86,6.17,11.41])):
        for index,(start,end) in enumerate(zip(boundaries,boundaries[1:])):
            material = ARMOR if abs(center)<6 else CONCRETE
            slab(m,"Interlocking main deck cassette",center,(start+end)*.5,width,
                 end-start-.034,-.112,0.,material,.067,.013)
            if abs(center)>6:
                for s in (-1,1):
                    bolt(m,center+s*(width*.5-.19),-.005,start+.23,.031,(0,1,0))
    for side in (-1,1):
        for start,end in ((-11.39,-5.61),(-5.57,2.29),(2.32,7.21),(7.24,11.39)):
            z=(start+end)*.5
            slab(m,"Dry moat service edge",side*13.611,z,.75,end-start,-.10,.0,CONCRETE,.035,.011)
        for z in (-10.1,-7.86,-4.62,-2.40,1.14,3.38,6.60,9.79):
            x=side*13.035
            slab(m,"Slotted catch basin",x,z,.396,1.36,-.075,-.016,SHADE,.058,.007)
            for grate in range(6):
                slab(m,"Cast trench grate bar",x,z+(grate-2.5)*.198,.33,.063,-.022,-.001,FRAME,.010,.005)
        for z in (-10.23,-7.04,-3.74,-.45,2.79,6.08,9.41):
            stripe(m,side*2.39,z,.070,1.46,.003,HAZARD)
        for z in (-8.59,8.48):
            stripe(m,side*3.13,z,.096,.63,.003,CHALK)
            stripe(m,side*3.50,z+.30,.82,.070,.003,CHALK)
    return m


def logistics_fittings():
    m = module("warehouse_fittings")
    # Preserve the built roller throat, front clearance and stock animation.
    for side in (-1,1):
        x=side*1.183
        profile(m,"External welded exoskeleton",
                [(.15,-.65),(.30,-.61),(.96,-.52),(1.12,-.56),(1.16,-.37),
                 (1.14,.47),(1.025,.58),(.99,.31),(.93,-.33),(.21,-.37)],
                .086,x,ARMOR,.014)
        for z in (-.47,.39):
            slab(m,"Certified sling plate",side*.99,z,.18,.16,1.26,1.313,FRAME,.036,.012)
            pipe(m,"Recessed sling bridge",[(side*.99-.061,1.301,z),(side*.99+.061,1.301,z)],
                 [.019,.019],STEEL,10)
        plate(m,"Logistics side protection stop",side*.97,.184,.22,.059,.764,.04,FRAME,.016,.006)
        bolt(m,side*1.08,.184,.773,.024)
    plate(m,"Rear distribution bus",0,.66,1.91,.56,-.64,.096,ARMOR,.077,.022)
    for x in (-.59,-.13,.32,.71):
        plate(m,"Sealed electrical interface",x,.613,.27,.25,-.711,.03,FRAME,.036,.007)
        bolt(m,x,.57,-.72,.037,(0,0,-1))
    return m


def cargo_pad():
    m = module("cargo_pad")
    slab(m,"Stamped landing pan",0,0,3.31,3.12,.0,.133,ARMOR,.17,.025)
    slab(m,"Conductive landing mat",0,0,2.82,2.64,.133,.160,FRAME,.13,.012)
    for side in (-1,1):
        for end in (-1,1):
            x=side*1.21; z=end*1.16
            paint(m,[(x,z),(x-side*.29,z),(x-side*.29,z-end*.077),
                     (x-side*.07,z-end*.077),(x-side*.07,z-end*.27),(x,z-end*.27)],.163)
            slab(m,"Anchored load-cell escape shackle",side*1.50,end*.89,.21,.36,.065,.150,STEEL,.045,.009)
        for z in (-.63,0,.63):
            slab(m,"Sunk tie down pocket",side*1.26,z,.11,.21,.157,.165,SHADE,.037,.006)
            pipe(m,"Tie down bridge",[(side*1.29,.168,z),(side*1.22,.168,z)],[.016,.016],STEEL,10)
        stripe(m,side*1.37,0,.052,1.22,.164,CHALK)
    for x in (-.49,0,.49):
        stripe(m,x,1.27,.13,.067,.163,CHALK)
    return m


def medical():
    m = module("medical_bay")
    profile(m,"Faceted insulated roof pressing",
            [(2.24,-1.44),(2.50,-1.44),(2.60,-1.21),(2.60,.93),(2.45,1.43),(2.25,1.43)],
            3.86,0,ARMOR,.057)
    plate(m,"Closed insulated rear bulkhead",0,1.14,3.69,2.28,-1.077,.281,BONE,.13,.032)
    for side in (-1,1):
        x=side*1.53
        profile(m,"Insulated sheet side shell",
                [(0,-1.34),(2.31,-1.34),(2.46,.89),(2.31,1.30),(.21,1.31),(0,1.25)],
                .73,x,BONE,.064)
        profile(m,"Dark replaceable impact skirt",
                [(0,-1.33),(.25,-1.31),(.31,1.28),(.02,1.33)],
                .75,x,FRAME,.024)
        plate(m,"External painted medical panel",x,1.249,.61,1.62,1.352,.068,CLINIC,.121,.023)
        plate(m,"Medical insignia horizontal",x,1.46,.368,.091,1.359,.015,CHALK,.013,.004)
        plate(m,"Medical insignia vertical",x,1.46,.091,.368,1.364,.015,CHALK,.013,.004)
        plate(m,"Threshold protective channel",side*1.193,1.064,.16,2.06,1.381,.29,FRAME,.045,.016)
        for y in (.60,1.96):
            bolt(m,x,y,1.365,.037)
        slab(m,"Interior folding care support",side*.99,-.29,.28,1.29,.61,.754,FRAME,.102,.018)
        profile(m,"Closed weatherproof roof duct",
                [(2.53,-.90),(2.685,-.81),(2.685,.32),(2.55,.47)],
                .44,x,FRAME,.034)
    plate(m,"Weather hood over clear passage",0,2.31,2.45,.235,1.455,.29,FRAME,.067,.024)
    plate(m,"Medical intake status strip",0,2.315,1.07,.050,1.469,.018,LIGHT,.017,.004)
    plate(m,"Protected non-interactive care status",0,1.43,1.18,.77,-.989,.18,FRAME,.076,.022)
    plate(m,"Recessed translucent status face",0,1.48,.85,.39,-.962,.033,LIGHT,.046,.012)
    for i in range(5):
        plate(m,"Molded chassis grip",.31-i*.143,1.196,.08,.037,-.953,.014,STEEL,.011,.003)
    return m


def roof_drone_strip():
    m = module("ammo_drone_strip")
    slab(m,"Low locating tray frame",0,.455,5.92,4.32,-.486,-.043,ARMOR,.16,.031)
    slab(m,"Dock acoustic isolation liner",0,.429,5.58,4.06,-.050,-.027,FRAME,.11,.014)
    for row in range(4):
        for lane in range(6):
            x,z=(lane-2.5)*.9,(row-1)*.91
            slab(m,"Slotted electrical cradle",x,z,.75,.765,-.049,.010,FRAME,.10,.011)
            for s in (-1,1):
                slab(m,"Flush guide runner",x+s*.284,z,.063,.532,.007,.023,STEEL,.019,.006)
                stripe(m,x+s*.238,z+.159,.039,.249,.013,HAZARD)
            stripe(m,x,z-.27,.24,.055,.013,CHALK)
    for x in (-2.78,2.78):
        for z in (-1.49,-.47,.48,1.50,2.38):
            slab(m,"Protected guide lamp base",x,z,.182,.20,-.041,.039,ARMOR,.036,.006)
            slab(m,"Runway guide optic",x,z,.073,.098,.039,.049,LIGHT,.023,.004)
    return m


def rear_roof():
    m = module("rear_roof_service")
    for side in (-1,1):
        x=side*7.40
        slab(m,"Welded equipment penetration curb",x,-18.54,2.66,1.54,.012,.154,FRAME,.13,.025)
        profile(m,"Low pressure equalization hood",
                [(.13,-19.22),(.47,-19.18),(.69,-18.86),(.69,-17.98),(.32,-17.78),(.13,-17.78)],
                2.35,x,ARMOR,.061)
        louver(m,x,.342,-17.759,1.82,.31,5,.075)
        for n in range(3):
            px=x+(n-1)*.309
            pipe_with_flange(m,"Roof service feed",
                             [(px,.44,-19.02),(px,.43,-19.26),(px,.23,-19.45),
                              (px,.16,-19.58),(px,.16,-20.71)],.075)
        for z in (-14.14,-16.93,-19.63,-21.65):
            slab(m,"Perimeter inspection manhole",side*12.05,z,1.36,.91,.006,.071,FRAME,.108,.015)
            for dx in (-.46,.46):
                bolt(m,side*12.05+dx,.079,z,.037,(0,1,0))
        for x_back in (side*5.89,side*9.39,side*12.86):
            plate(m,"Roof apron thermal access",x_back,-.61,2.55,.645,-22.575,.15,ARMOR,.109,.024)
            for dx in (-1.05,1.05):
                bolt(m,x_back+dx,-.58,-22.592,.044,(0,0,-1))
    for x in (-4.70,4.70):
        profile(m,"Protected gantry floor raceway",
                [(.046,-20.83),(.46,-20.78),(.51,-20.58),(.51,-18.66),
                 (.32,-18.25),(.049,-18.25)],
                .29,x,ARMOR,.022)
        for z in (-20.54,-19.67,-18.77):
            slab(m,"Embedded preload indicator",x,z,.14,.12,.476,.488,LIGHT,.016,.004)
    for z in (-17.93,-21.40):
        slab(m,"Bonded fabrication fixture plate",0,z,1.56,1.02,-.029,.026,FRAME,.11,.015)
        for side in (-1,1):
            stripe(m,side*.634,z,.061,.57,.031,HAZARD)
            slab(m,"Flush transfer rail",side*.457,z,.069,.76,.019,.032,STEEL,.018,.005)
    return m


def hangar(variant):
    m = module("freight_hangar_dry" if variant == 0 else "freight_hangar_plant")
    plan = [(-9.78,-7.16),(9.78,-7.16),(9.78,4.76),(8.64,6.17),
            (-8.64,6.17),(-9.78,4.76)]
    slab(m,"Cast founding curb",0,-.52,19.82,13.43,0,.32,CONCRETE,.30,.043)
    upper = [(-9.66,-7.16),(9.66,-7.16),(9.66,4.92),(8.57,6.08),
             (-8.57,6.08),(-9.66,4.92)]
    inset = [(x*.946,z*.98) for x,z in upper]
    loft(m,"Enclosed slipform wall carcass",
         [[(x,y,z) for x,z in ring] for y,ring in ((.23,plan),(5.76,plan),(6.34,inset))],
         CONCRETE,.048)
    roof = [(-9.83,-7.24),(9.83,-7.24),(9.83,5.08),(8.95,6.31),
            (-8.95,6.31),(-9.83,5.08)]
    loft(m,"Beveled continuous raised standing seam roof",
         [[(x,y,z) for x,z in ring] for y,ring in ((6.04,upper),(6.31,roof),(6.96,inset))],
         ARMOR,.065)
    for x in (-8.97,0.,8.97):
        profile(m,"Welded wide flange folded jamb",
                [(.14,5.55),(.39,6.51),(5.45,6.50),(6.36,6.10),
                 (6.59,5.66),(6.62,5.12),(.18,5.12)],.82,x,FRAME,.069)
        plate(m,"Lower sacrificial fender",x,.625,.56,.67,6.515,.16,ARMOR,.11,.025)
        plate(m,"Equipment clearance stripe",x,.601,.20,.40,6.547,.014,HAZARD,.039,.005)
        bolt(m,x,5.89,6.251,.065)
    for side in (-1,1):
        x=side*4.50
        outline=rectangle(x,2.95,8.17,5.78,.34)
        face(m,"Sealed rolling closure frame",outline,6.44,.58,FRAME,.087)
        face(m,"Sealed rolling steel shutter",
             rectangle(x,2.51,7.66,4.75,.22),6.467,.20,SHADE,.035)
        for k in range(13):
            y=.38+k*.353
            profile(m,"Formed articulated seal",
                    [(y-.042,6.453),(y-.016,6.534),(y+.047,6.525),(y+.058,6.462)],
                    7.46,x,ARMOR,.012)
        for xx in (x-3.63,x+3.63):
            plate(m,"Captive shutter guide rail",xx,2.73,.14,4.92,6.564,.092,STEEL,.013,.008)
        plate(m,"Dock header lens",x,5.45,1.81,.131,6.506,.071,LIGHT,.039,.008)
        plate(m,"Inspection hatch cover",x,.50,2.01,.31,6.567,.107,FRAME,.066,.016)
        for dx in (-.68,.68):
            bolt(m,x+dx,.51,6.583,.044)

    for x in (-7.10,-3.65,0.,3.65,7.10):
        plate(m,"Sealed rear stud wail",x,2.89,.32,5.58,-7.04,.23,FRAME,.079,.025)
    for side in (-1,1):
        for z in (-5.53,-2.62,1.81,4.15):
            profile(m,"Side wall compression strap",
                    [(.16,z-.28),(5.74,z-.20),(6.25,z+.15),
                     (5.70,z+.24),(.22,z+.28)],.31,side*9.67,ARMOR,.038)
        for z in (-4.2,.65):
            profile(m,"Sealed side access panel",
                    [(1.37,z-.92),(4.59,z-.88),(4.74,z+.70),
                     (4.38,z+.94),(1.44,z+.93)],.12,side*9.83,FRAME,.025)
            for y in (1.61,4.33):
                bolt(m,side*9.906,y,z-.62,.048,(side,0,0))
        for z in (-5.45,-1.45,3.55):
            slab(m,"Expansion cap on standing seam",side*5.44,z,6.80,.095,6.756,6.943,FRAME,.026,.008)
    roof_groups=((-5.80,-3.88,3.18,7.63),(4.24,-3.66,4.22,7.71))
    if variant != 0:
        roof_groups += ((-.81,-.64,3.25,8.19),)
    for x,z,w,h in roof_groups:
        profile(m,"Offset equipment weather cover",
                [(6.70,z-1.42),(h-.34,z-1.42),(h,z-.97),(h,z+.81),
                 (h-.25,z+1.18),(6.72,z+1.22)],w,x,FRAME,.054)
        louver(m,x,(h+6.85)*.5,z+1.246,w-.37,h-6.73,5)
        for xx in (x-w*.25,x+w*.25):
            pipe_with_flange(m,"Pitched conduit to roof penetration",
                            [(xx,h-.29,z-1.34),(xx,h-.28,z-1.62),
                             (xx,7.21,z-1.86),(xx,6.98,z-1.89)],.115)
    if variant != 0:
        for xx in (6.10,6.93,7.76):
            pipe_with_flange(m,"Gutter bridge out of enclosure",
                            [(xx,7.31,2.74),(xx,7.27,3.07),(xx,6.99,3.41),
                             (xx,6.82,3.57),(xx,6.82,4.69)],.109)
    return m


def service_boxes():
    m = module("closed_service_box")
    slab(m,"Precast skids",0,-.03,4.37,3.50,.0,.19,CONCRETE,.08,.019)
    profile(m,"Continuous folded shell",
            [(.12,-1.72),(2.12,-1.72),(2.19,1.64),(2.00,1.72),(.10,1.72)],
            4.31,0,CONCRETE,.047)
    profile(m,"Cantilever weather hood",
            [(2.03,-1.74),(2.28,-1.74),(2.38,-1.62),(2.38,1.55),
             (2.31,1.82),(2.10,1.82)],4.49,0,ARMOR,.051)
    plate(m,"Closed service shutter recessed bezel",0,1.04,3.82,1.80,1.805,.13,FRAME,.165,.025)
    for k in range(8):
        y=.34+k*.177
        profile(m,"Interlocking steel slat",
                [(y-.032,1.793),(y-.017,1.844),(y+.038,1.84),(y+.047,1.800)],
                3.21,0,ARMOR,.009)
    for x in (-1.84,1.84):
        plate(m,"Access department safety slot",x,.487,.18,.42,1.863,.079,HAZARD,.035,.005)
        for y in (.22,1.62):
            bolt(m,x,y,1.868,.036)
    for x in (-1.51,1.51):
        plate(m,"Rear reinforced lifting eye",x,1.65,.42,.29,-1.705,.16,ARMOR,.046,.017)
    slab(m,"Off-center armored ventilation hood",1.20,-.61,1.31,1.66,2.284,2.59,FRAME,.09,.028)
    louver(m,1.20,2.463,.245,1.09,.205,3)
    return m


def reservoir():
    m=module("fuel_reservoir")
    pipe(m,"Pressure vessel spun torispherical ends",
         [(0,.26,0),(0,.32,0),(0,.47,0),(0,.72,0),(0,5.65,0),
          (0,5.89,0),(0,6.16,0),(0,6.30,0)],
         [2.78,3.05,3.22,3.35,3.35,3.34,3.15,2.72],ARMOR,48)
    pipe(m,"Leak containment sump and foundation",
         [(0,0,0),(0,.095,0),(0,.29,0),(0,.34,0)],
         [3.58,3.58,3.48,3.45],CONCRETE,36)
    for y,width in ((.74,.19),(2.12,.10),(4.77,.13),(5.56,.19)):
        pipe(m,"Rolled stiffener and inspection seam",
             [(0,y-width*.50,0),(0,y-width*.23,0),(0,y+width*.24,0),(0,y+width*.50,0)],
             [3.34,3.428,3.428,3.34],FRAME,40,False)
    for x,z in ((-2.27,-1.87),(2.27,-1.87),(-2.27,1.87),(2.27,1.87)):
        slab(m,"Tie down saddle shoe",x,z,.56,.59,.19,.52,FRAME,.069,.023)
    for x,z,r,h in ((.82,0,.73,6.81),(-1.30,-.69,.36,6.52)):
        pipe(m,"Deck access cover flange",
             [(x,6.21,z),(x,h-.14,z),(x,h-.09,z),(x,h,z)],
             [r*.82,r,r,r*.86],FRAME,20)
        for i in range(8):
            angle=i*tau/8
            bolt(m,x+r*.81*cos(angle),h+.018,z+r*.81*sin(angle),.037,(0,1,0))
    pipe_with_flange(m,"Outlet rises to current manifold line",
                     [(0,3.28,3.19),(0,3.30,3.62),(0,3.30,4.11),
                      (0,3.30,4.52)],.203,14)
    for x in (-.74,.74):
        pipe_with_flange(m,"Service ladder upright",
                         [(x,.20,3.51),(x,5.75,3.51),(x,6.28,3.29),(x,6.73,2.70)],.077)
    for i in range(14):
        y=.43+i*.389
        pipe(m,"Textured ladder tread",[(-.74,y,3.51),(.74,y,3.51)],[.040,.040],STEEL,8)
    plate(m,"Lockout annotation panel",1.62,4.20,1.27,.41,2.94,.141,HAZARD,.083,.012)
    return m


def apron():
    m=module("freight_apron")
    slab(m,"Road transition poured steel-reinforced bed",0,0,28,27,-.19,-.026,CONCRETE,.45,.027)
    for index,(a,b) in enumerate(zip((-13.46,-7.55,-.84,5.72,10.05),(-7.55,-.84,5.72,10.05,13.46))):
        for side in (-1,1):
            slab(m,"Staggered prefabricated hardstand slab",
                 side*6.993,(a+b)*.5+side*.012,13.92,b-a-.041,-.052,.017,
                 CONCRETE,.090,.014)
        if index % 2 == 0:
            stripe(m,0,(a+b)*.5,.115,(b-a)*.49,.025,CHALK)
    for side in (-1,1):
        stripe(m,side*12.23,.7,.095,23.0,.026)
        for z in (-11.6,-7.3,-1.65,2.73,7.19,11.63):
            slab(m,"Edge guide lens bed",side*12.92,z,.26,.23,.012,.055,FRAME,.047,.011)
            slab(m,"Thick weather-glass guide lens",side*12.92,z,.083,.088,.054,.066,LIGHT,.021,.005)
        for z in (-7.72,7.77):
            stripe(m,side*7.52,z,3.98,.158,.024,CHALK)
            stripe(m,side*9.51,z-side*1.03,.158,2.21,.025,CHALK)
    return m


def lamp():
    m=module("searchlight")
    body=[(-.54,-.342),(.54,-.342),(.59,-.266),(.59,.249),(.49,.365),
          (-.49,.365),(-.59,.249),(-.59,-.266)]
    front=[(x*.966,y*.938) for x,y in body]
    back=[(x*.827,y*.78) for x,y in body]
    loft(m,"Sand sealed cast searchlight case",
         [[(x,y,z) for x,y in ring] for z,ring in ((-.248,front),(-.115,body),(.47,back),(.555,back))],
         ARMOR,.038)
    plate(m,"Optical rubber gasket backing",0,-.005,1.074,.559,-.245,.061,SHADE,.082,.021)
    for x in (-.451,.451):
        outer = -.578 if x<0 else .578
        loft(m,"External elevation trunnion",[
            [(end,.0+.16*cos(k*tau/18),.108+.16*sin(k*tau/18)) for k in range(18)]
            for end in (x,outer)],STEEL,.021,True)
        bolt(m,outer*1.077,.0,.108,.059,((-1,0,0) if x<0 else (1,0,0)))
    for n in range(5):
        profile(m,"Down-pointing external heat sink fin",
                [(-.332+n*.116,.523),(-.313+n*.117,.614),(-.258+n*.116,.603),
                 (-.252+n*.116,.462)],.833,0,FRAME,.010)
    profile(m,"Bent rain and impact eyebrow",
            [(.296,-.246),(.328,-.483),(.371,-.447),(.373,-.28),(.346,-.041)],
            1.15,0,FRAME,.014)
    for x in (-.467,-.288,-.096,.096,.288,.467):
        plate(m,"Replaceable anti-impact lens guard",x,-.018,.027,.499,-.314,.067,STEEL,.006,.003)
    return m


def fixture_mount():
    m=module("fixture_mount")
    plate(m,"Expansion bolt embedded carrier",0,0,.661,.731,.107,.232,ARMOR,.077,.022)
    for side in (-1,1):
        x=side*.236
        profile(m,"Folded support gusset",
                [(-.275,-.016),(-.194,.379),(-.097,.469),(.073,.469),(.281,-.042)],
                .109,x,FRAME,.018)
        for y in (-.219,.221):
            bolt(m,x,y,.127,.039)
    profile(m,"Scheduled inspection removable central pivot beam",
            [(-.159,.030),(-.139,.40),(-.096,.461),(.136,.477),(.184,.125)],
            .46,0,ARMOR,.028)
    return m


def export(model):
    # Keep stepped surfaces, physical parts and modifiers editable in the source.
    # Join evaluated copies under one mesh in every game file.
    depsgraph = bpy.context.evaluated_depsgraph_get()
    copies = []
    bpy.ops.object.select_all(action="DESELECT")
    for obj in model.objects:
        evaluated = obj.evaluated_get(depsgraph)
        geometry = bpy.data.meshes.new_from_object(evaluated, preserve_all_data_layers=True, depsgraph=depsgraph)
        output = bpy.data.objects.new(obj.name, geometry)
        bpy.context.scene.collection.objects.link(output)
        copies.append(output)
        output.select_set(True)
    bpy.context.view_layer.objects.active = copies[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = model.name
    obj.data.name = model.name
    triangulate = obj.modifiers.new("Triangulate and preserve authored normal splits", "TRIANGULATE")
    triangulate.keep_custom_normals = True
    bpy.ops.object.modifier_apply(modifier=triangulate.name)
    obj.data.calc_loop_triangles()
    print(f"ASTER INFRASTRUCTURE {model.name}: {len(obj.data.loop_triangles)} triangles, {len(obj.data.materials)} finishes", flush=True)
    bpy.ops.export_scene.gltf(
        filepath=str(EXPORT_DIR/f"{model.name}.glb"), use_selection=True,
        export_format="GLB", export_image_format="AUTO", export_jpeg_quality=83,
        export_animations=False, export_lights=False, export_cameras=False,
        export_yup=True, export_materials="EXPORT", export_normals=True,
        export_tangents=True,
    )
    bpy.data.objects.remove(obj, do_unlink=True)


kits = (
    command_shell(), facade(), courtyard(), logistics_fittings(), cargo_pad(),
    medical(), roof_drone_strip(), rear_roof(), hangar(0), hangar(1),
    service_boxes(), reservoir(), apron(), lamp(), fixture_mount(),
)
bpy.context.view_layer.update()
for kit in kits:
    export(kit)
    kit.hide_viewport = True

for image in bpy.data.images:
    if image.name.startswith("Infrastructure trim /"):
        image.filepath = "//../../assets/art/materials/" + image.name.split(" / ", 1)[1]
for kit in kits:
    kit.hide_viewport = kit.name not in {"command_exterior"}
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(OUTPUT_SOURCE), compress=True)
