"""Fixed studio lighting and anatomical review cameras for the fauna source files."""
from mathutils import Vector
import bpy


def orient(obj, target):
    obj.rotation_euler = (Vector(target) - obj.location).to_track_quat("-Z", "Y").to_euler()


def collection(name):
    result = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(result)
    return result


def rig(label, parts, layout, collection, *, detail=False):
    """Assemble reusable meshes under the same moving pivots as the game."""
    pivots = {}
    for name, part, parent, location, mirrored in layout:
        anchor = bpy.data.objects.new(name, None)
        collection.objects.link(anchor)
        anchor.empty_display_size = .08
        anchor.parent = pivots.get(parent)
        anchor.location = location
        if mirrored:
            anchor.scale.x = -1
        if name.startswith("Flight hinge"):
            side = int(name.split()[-1])
            anchor.rotation_euler.y = -side * .26
        elif part in ("Fore", "Mid", "Hind"):
            family = collection["flight_family"]
            scales = {"tank":(2.4,1.83,1.71),"super_tank":(2.4,1.83,1.71),
                      "ram":(1.34,1.12,1.13),"catapult":(1.02,1.04,.99)}
            factor=scales.get(family,(1,1,1))
            side=-1 if mirrored else 1
            anchor.scale=(side*factor[0],factor[1],factor[2])

        elif part == "Rock":
            anchor.scale = (.56,.56,.56)
        elif name.startswith("Wing"):
            trailing = name.startswith("WingTrailing")
            family = collection.get("flight_family","flyer")
            factor = {"flyer":1, "kamikaze":.76, "transporter":1.64}[family]
            anchor.scale = (factor*.77,factor*.79,factor*.86) if trailing else (factor,)*3
            if trailing:
                # The hinge carries the mirrored frame, so the local spread is the same on both sides.
                anchor.rotation_euler.z = -.48

        pivots[name] = anchor
        if part is None:
            continue
        members = parts[part][0 if detail else 1]
        for original in members:
            copy = original.copy()
            collection.objects.link(copy)
            copy.parent = anchor
            copy.location = (0,0,0)
    pivots[label].name = label
    if collection["flight_family"] == "super_tank":
        pivots[label].scale = (2.0,2.0,2.0)
    return pivots


def _bounds(assembly):
    view = bpy.context.view_layer
    view.update()
    world = [obj.matrix_world @ Vector(vertex) for obj in assembly.objects
             if obj.type == "MESH" for vertex in obj.bound_box]
    return (Vector(tuple(min(v[i] for v in world) for i in range(3))),
            Vector(tuple(max(v[i] for v in world) for i in range(3))))


def stage(assembly, clay=False, flight=False):
    scene = bpy.context.scene
    gallery = collection("Studio and review cameras")
    family = assembly["flight_family"]
    low, high = _bounds(assembly)
    size = high - low
    target = (low + high)*.5
    scale = max(size.x,size.y,size.z)
    ground_level = -.024 if not flight else low.z - .48

    def area(name, offset, watts, extent, color):
        lamps = bpy.data.lights.new(name, "AREA")
        light = bpy.data.objects.new(name, lamps)
        gallery.objects.link(light)
        light.location = target + Vector(offset)*scale
        light.data.energy = watts * scale**2
        light.data.shape = "DISK"
        light.data.size = extent*scale
        light.data.color = color
        orient(light,target)
    energy = 1.0 if clay else .255
    area("Large key",(-.45, .68, 1.18), 107 * energy, .62, (1.0, .95, .88))
    area("Cool bounce",(.67, .21, .46), 33 * energy, .72, (.82,.91,1))
    area("Neutral rim",(.36, -.72, .82), 113 * energy, .56, (1.0,.96,.90))
    if flight:
        area("Light through cuticle",(-.1,-.28,1.1),54*energy,.74,(1.0,.88,.71))
        area("Lower fill",(.4,.72,-.09),41*energy,.96,(1,.96,.93))
    world = bpy.data.worlds.new("Charcoal stage")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (.13,.122,.121,1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = .37
    scene.world = world
    bpy.ops.mesh.primitive_plane_add(size=scale*160, location=(0,0,ground_level))
    floor = bpy.context.object
    floor.name = "Neutral floor"
    gallery.objects.link(floor)
    for bucket in list(floor.users_collection):
        if bucket != gallery:
            bucket.objects.unlink(floor)
    floor_mat = bpy.data.materials.new("Charcoal ground")
    floor_mat.use_nodes = True
    floor_surface = floor_mat.node_tree.nodes["Principled BSDF"]
    floor_surface.inputs["Base Color"].default_value = (.020,.018,.017,1)
    floor_surface.inputs["Roughness"].default_value = .86
    floor_surface.inputs["Emission Color"].default_value = (.026,.024,.024,1)
    floor_surface.inputs["Emission Strength"].default_value = .83
    floor.data.materials.append(floor_mat)

    if clay:
        material = bpy.data.materials.new("Untextured warm grey clay")
        material.use_nodes = True
        surface = material.node_tree.nodes["Principled BSDF"]
        surface.inputs["Base Color"].default_value = (.19,.176,.160,1)
        surface.inputs["Roughness"].default_value = .65
        for model in assembly.objects:
            if model.type == "MESH":
                model.material_slots[0].link = "OBJECT"
                model.material_slots[0].material = material
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 12 if not clay else 4
    scene.cycles.use_denoising = not clay
    scene.render.resolution_x, scene.render.resolution_y = (1440, 880) if family == "ground" else (1440, 760) if flight else (1440, 646)
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.cycles.max_bounces = 3
    scene.render.image_settings.file_format = "PNG"

    aspect = (scene.render.resolution_x*scene.render.pixel_aspect_x /
              (scene.render.resolution_y*scene.render.pixel_aspect_y))
    if assembly.objects:
        depsgraph = bpy.context.evaluated_depsgraph_get()
        points = []
        for obj in assembly.objects:
            if obj.type != "MESH":
                continue
            evaluated = obj.evaluated_get(depsgraph)
            points.extend(evaluated.matrix_world @ vertex.co for vertex in evaluated.data.vertices)
    else:
        points = [Vector((x,y,z)) for x in (low.x,high.x) for y in (low.y,high.y) for z in (low.z,high.z)]
    front = {
        "thunderwing": (.56,1,-.38),
        "ground": (-.69,1.0,.139),
        "catapult": (-1.28,.315,.060),
        "shooter": (-1.28,.38,.085),
        "ram": (1.29,.40,.065),
        "tank": (1.26,.84,.105),
        "super_tank": (1.26,.84,.105),
        "kamikaze": (1.32,.424,.133),
        "transporter": (.805,1.,.052),
    }.get(family,(-.61,1.0,.042) if flight else (-.96,1.0,.26))
    profile_side = 1 if front[0] > 0 else -1
    views = {
        "three-quarter": front,
        "profile": (1.28*profile_side, .10, .12 if not flight else .30),
        "rear": (.78,-1.05,.74),
        "ventral": (.04,.16,-1),
        "low": (.77, .87, -.095),
    }
    if family == "ground":
        views.update({"face": front, "face-front": (0, 1, .12)})
    cameras = {}
    for view, direction in views.items():
        lens = bpy.data.cameras.new(view)
        lens.type = "ORTHO"
        camera = bpy.data.objects.new(view, lens)
        gallery.objects.link(camera)
        detail = view in ("face", "face-front")
        aim = Vector((0,.93,.49)) if detail else target
        camera.location = aim + Vector(direction).normalized()*scale*3.0
        orient(camera,aim)
        if detail:
            lens.ortho_scale = .88
            cameras[view] = camera
            continue
        inverse = camera.rotation_euler.to_matrix().transposed()
        projected = [inverse @ (point-target) for point in points]
        left, right = min(p.x for p in projected), max(p.x for p in projected)
        bottom, top = min(p.y for p in projected), max(p.y for p in projected)
        extent = max(right-left, (top-bottom)*aspect)
        if projected:
            # Center the visible silhouette in the review frame.
            shift = Vector(((left+right)*.5, (bottom+top)*.5, 0))
            camera.location += camera.rotation_euler.to_matrix() @ shift
        lens.ortho_scale = extent * (1.27 if flight or family=="starbreaker" else 1.14)
        if flight and view == "profile":
            lens.ortho_scale *= 1.37
        cameras[view] = camera
    scene.camera = cameras["three-quarter"]
    return cameras


def render(directory, cameras, views):
    scene = bpy.context.scene
    for name in views:
        scene.camera = cameras[name]
        scene.render.filepath = str(directory/(name+".png"))
        bpy.ops.render.render(write_still=True)
    scene.camera = cameras["three-quarter"]
