"""Bake local cavity occlusion on the current game meshes in Blender.

blender --background --python art_source/priority_1/bake_contact.py -- \
    --legacy-dir assets/art/models --blend art_source/priority_1/priority_1.blend \
    --export-dir /path/to/exports

Subsequent exports read the editable .blend without importing the legacy GLBs.
"""

import argparse
from math import radians
from pathlib import Path
import sys

import bpy
import numpy as np


GROUPS = {
    "Turrets": (
        "turret_base", "turret_head", "turret_thresher_mount", "turret_thresher_left",
        "turret_thresher_right", "stinger_base", "stinger_head", "stinger_barrel",
        "dragonfly_base", "dragonfly_head", "dragonfly_guns", "bulba_base", "bulba_head",
        "bulba_pods", "dreadnought_ring", "dreadnought_housing", "dreadnought_barrels",
        "turret_cartridge", "turret_ammo_layer", "turret_damage_light", "turret_damage_heavy",
        "turret_wreck", "thresher_drive", "thresher_sleeve", "thresher_optics", "thresher_brace",
        "thresher_dock", "thresher_drum_left", "thresher_drum_right", "stinger_coils",
        "stinger_jacket", "stinger_optics", "stinger_reserve", "stinger_dampers",
        "dragonfly_servos", "dragonfly_clamps", "dragonfly_optics", "dragonfly_reserve",
        "dragonfly_skid", "bulba_cycling", "bulba_nose_armor", "bulba_optics",
        "bulba_reserve", "bulba_expansion", "bulba_salvo_cell",
    ),
    "Beetles": (
        "flying_beetle", "tank_shell", "ram_shell", "catapult_shell",
        "kamikaze_shell", "transporter_shell",
        "beetle_leg_left", "beetle_leg_right", "beetle_claw_left", "beetle_claw_right",
        "beetle_tail", "beetle_sting", "siege_leg", "siege_claw", "catapult_tail",
        "catapult_scoop", "shooter_quills", "transporter_grip", "transporter_tail",
    ),
    "Carbine": (
        "aster_carbine", "aster_carbine_magazine", "aster_carbine_bolt",
        "aster_carbine_grip", "aster_carbine_support", "aster_carbine_chamber",
        "aster_carbine_magwell",
    ),
    "Fortifications": (
        "wall_segment", "perimeter_gate_leaf", "gate_frame", "gate_panels",
        "parapet_wall", "parapet_wings", "fortification_facade",
        "facade_turret_platform", "perimeter_firing_bay", "dragonfly_roof_deck",
        "bulba_triple_deck",
    ),
}
AO_UV = "ContactOcclusion"


def select(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def import_model(path, project):
    bpy.ops.import_scene.gltf(filepath=str(path), merge_vertices=True)
    (obj,) = bpy.context.selected_objects
    if obj.type != "MESH" or len(obj.data.uv_layers) != 1 or obj.parent is not None:
        raise ValueError(f"Expected a single rooted mesh with one UV map in {path}")
    obj.name = path.stem
    for collection in list(obj.users_collection):
        collection.objects.unlink(obj)
    project.objects.link(obj)
    # glTF material names are part of the current Godot material contract.
    obj["material_names"] = [slot.material.name.split(".")[0] for slot in obj.material_slots]
    obj["game_asset"] = path.name
    return obj


def unwrap_contact(obj):
    mesh = obj.data
    original = mesh.uv_layers.active
    contact = mesh.uv_layers.new(name=AO_UV, do_init=False)
    mesh.uv_layers.active = contact
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=radians(72), island_margin=.016,
                             margin_method="FRACTION", area_weight=.35)
    bpy.ops.object.mode_set(mode="OBJECT")
    original.active_render = True


def bake(obj, width, distance, material):
    select(obj)
    unwrap_contact(obj)
    image = bpy.data.images.new(obj.name + "_ContactAO", width, width, alpha=False, is_data=True)
    image.colorspace_settings.name = "Non-Color"
    material.node_tree.nodes["Bake Destination"].image = image
    material.node_tree.nodes["Contact"].inputs["Distance"].default_value = distance
    slots = [slot.material for slot in obj.material_slots]
    for slot in obj.material_slots:
        slot.material = material
    bpy.ops.object.bake(type="EMIT", use_clear=True, uv_layer=AO_UV, margin=4)
    for slot, original in zip(obj.material_slots, slots):
        slot.material = original

    # Keep the worn cavities readable while protecting the main surface response.
    pixels = np.empty(width * width * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    rgba = pixels.reshape((-1, 4))
    rgb = rgba[:, :3]
    rgb[:] = .35 + .65 * rgb
    image.pixels.foreach_set(pixels)
    image.update()
    image.pack()
    return image


def bake_material():
    material = bpy.data.materials.new("Contact bake")
    material.use_nodes = True
    nodes = material.node_tree.nodes
    ao = nodes.new("ShaderNodeAmbientOcclusion")
    ao.name = "Contact"
    ao.samples = 8
    ao.only_local = True
    emission = nodes.new("ShaderNodeEmission")
    material.node_tree.links.new(ao.outputs["AO"], emission.inputs["Color"])
    material.node_tree.links.new(emission.outputs[0], nodes["Material Output"].inputs["Surface"])
    destination = nodes.new("ShaderNodeTexImage")
    destination.name = "Bake Destination"
    nodes.active = destination
    return material


def add_occlusion(obj, image, output_group):
    for slot in obj.material_slots:
        material = slot.material.copy()
        slot.material = material
        nodes = material.node_tree.nodes
        links = material.node_tree.links
        uv = nodes.new("ShaderNodeUVMap")
        uv.uv_map = AO_UV
        uv.location = (-750, 30)
        texture = nodes.new("ShaderNodeTexImage")
        texture.name = "Contact Occlusion"
        texture.image = image
        texture.location = (-525, 30)
        split = nodes.new("ShaderNodeSeparateColor")
        split.location = (-275, 30)
        output = nodes.new("ShaderNodeGroup")
        output.node_tree = output_group
        output.location = (-65, 12)
        links.new(uv.outputs["UV"], texture.inputs["Vector"])
        links.new(texture.outputs["Color"], split.inputs["Color"])
        links.new(split.outputs["Red"], output.inputs["Occlusion"])


def initialize(legacy_dir):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 2
    scene.render.threads_mode = "FIXED"
    scene.render.threads = 8
    library = bpy.data.collections.new("Priority 1 – game meshes")
    scene.collection.children.link(library)
    output = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
    output.interface.new_socket(name="Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    bake_target = bake_material()

    for group, names in GROUPS.items():
        collection = bpy.data.collections.new(group)
        library.children.link(collection)
        for index, name in enumerate(names):
            obj = import_model(legacy_dir / (name + ".glb"), collection)
            width = 512 if group == "Fortifications" or name in ("aster_carbine", "tank_shell") else 256
            distance = max(obj.dimensions) * .065
            add_occlusion(obj, bake(obj, width, distance, bake_target), output)
            print("BAKED", name, width, flush=True)
            # Arrange editable meshes for inspection without disturbing their game origin.
            obj["game_location"] = tuple(obj.location)
            obj.location.x += (index % 10) * 7.0
            obj.location.y -= (index // 10) * 7.0 + list(GROUPS).index(group) * 42.0
    bpy.data.materials.remove(bake_target)
    for material in list(bpy.data.materials):
        if material.users == 0:
            bpy.data.materials.remove(material)
    bpy.ops.object.select_all(action="DESELECT")


def export_models(directory):
    directory.mkdir(parents=True, exist_ok=True)
    filenames = {f"{name}.glb" for names in GROUPS.values() for name in names}
    for obj in bpy.context.scene.objects:
        if obj.get("game_asset") not in filenames:
            continue
        select(obj)
        placement = obj.location.copy()
        obj.location = obj["game_location"]
        named_materials = list(zip(obj.data.materials, obj["material_names"]))
        temporary = [(mat, mat.name) for mat, _ in named_materials]
        displaced = []
        for mat, name in named_materials:
            conflict = bpy.data.materials.get(name)
            if conflict is not None and conflict != mat:
                displaced.append((conflict, conflict.name))
                conflict.name = "Export conflict " + conflict.name
            mat.name = name
        try:
            bpy.ops.export_scene.gltf(filepath=str(directory / obj["game_asset"]), export_format="GLB",
                                      use_selection=True, export_animations=False, export_tangents=True)
        finally:
            obj.location = placement
            for mat, name in temporary + displaced:
                mat.name = name


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--legacy-dir", type=Path)
    parser.add_argument("--blend", type=Path, required=True)
    parser.add_argument("--export-dir", type=Path, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    if args.legacy_dir:
        initialize(args.legacy_dir.resolve())
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()), compress=True)
    else:
        bpy.ops.wm.open_mainfile(filepath=str(args.blend.resolve()))
    export_models(args.export_dir.resolve())


if __name__ == "__main__":
    main()
