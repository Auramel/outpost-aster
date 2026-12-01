"""Bake a reusable Blender armature of material-sharing rigid turret meshes."""
import argparse
import sys
from math import radians
from pathlib import Path

import bpy
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent))
import stages  # also makes the Stinger baking utilities importable
import bake
import naval_thresher


def at_slot(index):
    return Matrix.Translation(((index % 8) * 18, (index // 8) * 18, 0))


def separate_parts(joined, game):
    grid_copy = bake.evaluated_copy(joined, game)
    bake.select([grid_copy])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.separate(type="MATERIAL")
    bpy.ops.object.mode_set(mode="OBJECT")
    parts = {}
    for obj in game.objects:
        group = obj.data.materials[obj.data.polygons[0].material_index]
        index, name = group.name.removeprefix("tile_").split("_", 1)
        obj.data.transform(at_slot(int(index)).inverted())
        obj.data.materials.clear()
        for polygon in obj.data.polygons:
            polygon.material_index = 0
        parts[name] = obj
    return parts


def preview_parts(game, parts, family):
    # GLB parts keep their local coordinates. The editable file is posed on the game pivots.
    stacks = {
        "thresher": ("turret_base", "turret_head", .79, 0,
                     ("thresher_mount", "thresher_left", "thresher_right"), (.41, 1.617, .014)),
        "stinger": ("stinger_base", "stinger_head", .97, 0,
                    ("stinger_barrel",), (0, 2.61, .015)),
        "dragonfly": ("dragonfly_base", "dragonfly_head", 1.04, 15,
                       ("dragonfly_guns",), (.72, 1.69, .12)),
        "bulba": ("bulba_base", "bulba_head", .97, 56, ("bulba_pods",), (.61, .79, .37)),
        "dreadnought": ("dreadnought_ring", "dreadnought_housing", .72, 0,
                        ("dreadnought_barrels",), (.73, 4.70, 0)),
    }
    base, head, height, pitch, weapons, muzzle = stacks[family]

    def empty(name, parent=None, location=(0, 0, 0)):
        node = bpy.data.objects.new(name, None)
        game.objects.link(node)
        node.parent = parent
        node.location = location
        node.empty_display_size = .08
        return node

    carrier = empty("Azimuth pivot", location=(0, 0, height))
    tilt = empty("Elevation pivot", carrier, (0, .47, .56) if family == "dreadnought" else (0, 0, 0))
    tilt.rotation_euler.x = radians(pitch)
    recoil = empty("Recoil pivot", tilt)
    x, y, z = muzzle
    for side in (-1, 1) if x else (1,):
        empty("Muzzle %s" % ("L" if side < 0 else "R"), recoil, (side * x, y, z))
    parts[head].parent = carrier
    for name in weapons:
        parts[name].parent = recoil
    mounted = {base, head, *weapons}
    cartridge = parts.get(f"{family}_cartridge")
    if cartridge is not None:
        cartridge.parent = carrier
        cartridge.location = (0, -.545, -.058) if family == "thresher" else (0, -.62, -.18)
        if family != "thresher":
            cartridge.scale = (.84, .84, .84)
        mounted.add(f"{family}_cartridge")
    if family == "stinger":
        parts["stinger_breech"].parent = tilt
        mounted.add("stinger_breech")

    bindings = {
        "thresher": {
            "drive": (recoil, (0, .44, .179)),
            "sleeve": (recoil, (.41, 1.28, .014)),
            "optics": (carrier, (-.262, -.269, .450)),
            "brace": (None, (0, -.28, .22)),
            "dock": (None, (.74, 1.04, .46)),
        },
        "stinger": {"coil": (tilt, (0, 0, 0)), "jacket": (recoil, (0, 0, 0))},
        "dragonfly": {"servos": (recoil, (0, 0, 0)), "clamps": (recoil, (0, 0, 0)),
                      "skid": (None, (0, 0, 0))},
        "bulba": {"cycling": (recoil, (0, 0, 0)), "nose_armor": (recoil, (0, 0, 0)),
                  "expansion": (recoil, (0, 0, 0)), "salvo_cell": (recoil, (.60, .49, .628))},
        "dreadnought": {
            "salvos": (carrier, (0, -1.77, 1.15)),
            "damage": (recoil, (0, 2.55, 0)),
            "range": (carrier, (0, .22, 1.75)),
            "radius": (carrier, (0, -1.32, .66)),
        },
    }[family]
    extras = stages.mesh.collection("04 Upgrade and damage assemblies", bpy.context.scene.collection)
    ranks = {str(rank): stages.mesh.collection(f"Rank {rank}", extras) for rank in range(1, 6)}
    damages = stages.mesh.collection("Damage", extras)
    payload = stages.mesh.collection("Special ammunition", extras)
    for name, obj in parts.items():
        if name in mounted:
            continue
        key = name.removeprefix(family + "_")
        suffix = key.rsplit("_r", 1)
        stage, rank = suffix if len(suffix) == 2 and suffix[1].isdigit() else (key, "1")
        bucket = ranks[rank]
        obj.parent, obj.location = bindings.get(stage, (carrier, (0, 0, 0)))
        if key == "payload":
            obj.parent = cartridge
            bucket = payload
        if key == "wreck" or name.startswith("turret_damage"):
            obj.parent = None if key == "wreck" else carrier
            bucket = damages
        bucket.objects.link(obj)
        game.objects.unlink(obj)
        if stage == "sleeve" or key == "salvo_cell":
            twin = obj.copy()
            twin.location.x *= -1
            bucket.objects.link(twin)
    for group in (*ranks.values(), damages, payload):
        group.hide_viewport = True
        group.hide_render = True


def preview_naval(game, parts):
    def pivot(name, parent=None, location=(0, 0, 0)):
        node = bpy.data.objects.new(name, None)
        game.objects.link(node)
        node.parent = parent
        node.location = location
        node.empty_display_size = .08
        return node

    carrier = pivot("Azimuth pivot", location=(0, 0, .79))
    aim = pivot("Elevation pivot", carrier)
    recoil = pivot("Recoil pivot", aim)
    for side, label in ((-1, "left"), (1, "right")):
        tube = pivot("Recoil " + label, recoil)
        pivot("Muzzle " + label, tube, (side * .41, 1.617, .014))
        for rank in naval_thresher.RANKS:
            parts[naval_thresher.name_at("thresher_" + label, rank)].parent = tube
    for rank in naval_thresher.RANKS:
        for name in ("turret_head", "thresher_sight", "thresher_feed"):
            parts[naval_thresher.name_at(name, rank)].parent = carrier
        parts[naval_thresher.name_at("thresher_mount", rank)].parent = recoil
    for stage in naval_thresher.RANKS:
        group = stages.mesh.collection(f"Rank {stage} alternatives", game)
        for part in naval_thresher.CHANGING:
            obj = parts[naval_thresher.name_at(part, stage)]
            group.objects.link(obj)
            game.objects.unlink(obj)
        group.hide_viewport = stage != 0
        group.hide_render = stage != 0
    magazine = parts["thresher_cartridge"]
    magazine.parent = carrier
    magazine.location = (0, -.545, -.058)
    parts["thresher_dock"].location = (.74, 1.04, .46)
    extras = stages.mesh.collection("Ammo and damage states", game)
    for name in naval_thresher.FIXED:
        if name != "thresher_cartridge":
            obj = parts[name]
            extras.objects.link(obj)
            game.objects.unlink(obj)
    extras.hide_viewport = True
    extras.hide_render = True


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("family", choices=(*stages.RANK_TRAINS, "thresher_naval"))
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--size", type=int, default=2048)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    directory = args.output.resolve()
    directory.mkdir(exist_ok=True, parents=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bake.cpu_setup(args.size)
    naval = args.family == "thresher_naval"
    high, cage, names = naval_thresher.create() if naval else stages.create(args.family)
    assets = stages.mesh.collection("03 Assembled game model", scene.collection)
    proxy = stages.mesh.collection("Bake scratch", scene.collection)
    floor = bake.ground_plane(proxy)
    floor.location.z = -20

    # Snapshot all modifier results before linking any temporary meshes. This keeps
    # a large Blender scene from re-evaluating the dependency graph per part.
    graph = bpy.context.evaluated_depsgraph_get()
    copies = {}
    for part in names:
        for quality in ("game", "high"):
            batch = []
            for source in stages.mesh.PARTS[part][quality]:
                data = bpy.data.meshes.new_from_object(source.evaluated_get(graph), depsgraph=graph)
                obj = bpy.data.objects.new(source.name, data)
                obj.matrix_world = source.matrix_world
                batch.append(obj)
            copies[part, quality] = batch
    print("Baked modifier stacks", len(names), flush=True)
    for objects in copies.values():
        for obj in objects:
            proxy.objects.link(obj)
    low_parts, high_parts = [], []
    for index, name in enumerate(names):
        for quality, result in (("game", low_parts), ("high", high_parts)):
            objects = copies[name, quality]
            assert objects, (name, quality)
            obj = bake.join(objects, name) if len(objects) > 1 else objects[0]
            obj.data.transform(at_slot(index))
            if quality == "game":
                material = bpy.data.materials.new(f"tile_{index:03}_{name}")
                obj.data.materials.clear()
                obj.data.materials.append(material)
                for polygon in obj.data.polygons:
                    polygon.material_index = 0
            result.append(obj)
        if naval:
            column, row = index % 8, index // 8
            bake.unwrap(low_parts[-1], (column / 8, row / 7, 1 / 8, 1 / 7))
        if naval and index % 10 == 9:
            print("Prepared", index + 1, "naval assemblies", flush=True)
    low = bake.join(low_parts, "UV targets")
    source = bake.join(high_parts, "High-poly donors")
    if not naval:
        bake.unwrap(low, (0, 0, 1, 1))
    parts = separate_parts(low, assets)
    assert parts.keys() == set(names)
    print("GEOMETRY", args.family, len(parts), len(low.data.polygons), len(source.data.polygons), flush=True)
    for collection in (high, cage, assets):
        collection.hide_render = True
    material = bake.game_material(bake.bake_maps(args.size, directory, low, source, floor))
    material.name = args.family.title() + "_PBR"
    for obj in parts.values():
        obj.data.materials.append(material)
    for obj in list(proxy.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.collections.remove(proxy)
    for obj in list(cage.all_objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for child in list(cage.children):
        bpy.data.collections.remove(child)
    bpy.data.collections.remove(cage)
    assets.hide_render = False
    high.hide_viewport = True
    for name, obj in parts.items():
        obj.name = name + "Mesh"
        obj.data.name = name + "Mesh"
    bake.select(list(parts.values()))
    bpy.ops.export_scene.gltf(filepath=str(directory / (args.family + ".glb")),
                              export_format="GLB", use_selection=True, export_animations=False,
                              export_tangents=True, export_yup=True)
    if naval:
        preview_naval(assets, parts)
    else:
        preview_parts(assets, parts, args.family)
    for obj in parts.values():
        if obj.users_collection[0] == assets:
            obj.select_set(False)
    for area in bpy.context.screen.areas:
        if area.type == "VIEW_3D":
            area.spaces.active.overlay.show_overlays = False
            area.spaces.active.region_3d.view_distance = 13 if args.family == "dreadnought" else 4.8
            area.spaces.active.region_3d.view_location.z = 1.0
            area.spaces.active.shading.type = "MATERIAL"
    bpy.ops.wm.save_as_mainfile(filepath=str(directory / (args.family + ".blend")))


if __name__ == "__main__":
    main()
