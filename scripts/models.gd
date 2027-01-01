class_name AsterModels
extends RefCounted

const VIEWMODEL_LAYER := 1 << 19
const CONTACT_MODELS := "res://assets/art/models/priority_1/"
const PLATING := preload("res://assets/art/materials/orbital_plating.png")
const PLATING_NORMAL := preload("res://assets/art/materials/orbital_plating_normal.png")
const PLATING_ROUGHNESS := preload("res://assets/art/materials/orbital_plating_roughness.png")
const ALLOY := preload("res://assets/art/materials/field_alloy.jpg")
const ALLOY_NORMAL := preload("res://assets/art/materials/field_alloy_normal.png")
const PARKERIZED := preload("res://assets/art/materials/parkerized.jpg")
const PARKERIZED_NORMAL := preload("res://assets/art/materials/parkerized_normal.png")
const PARKERIZED_ROUGHNESS := preload("res://assets/art/materials/parkerized_roughness.png")
const PAINTED := preload("res://assets/art/materials/painted.jpg")
const PAINTED_NORMAL := preload("res://assets/art/materials/painted_normal.png")
const PAINTED_ROUGHNESS := preload("res://assets/art/materials/painted_roughness.png")
const POLYMER := preload("res://assets/art/materials/polymer.jpg")
const POLYMER_NORMAL := preload("res://assets/art/materials/polymer_normal.png")
const POLYMER_ROUGHNESS := preload("res://assets/art/materials/polymer_roughness.png")
const ARMORY := preload("res://assets/art/materials/armory.jpg")
const ARMORY_NORMAL := preload("res://assets/art/materials/armory_normal.png")
const ARMORY_ROUGHNESS := preload("res://assets/art/materials/armory_roughness.png")
# Imported R5 and fauna meshes carry their own maps. Resolve legacy finishes
# only when requested. A material that uses one keeps the texture alive.
static var CHITIN: Texture2D:
	get: return load("res://assets/art/materials/dune_chitin.png") as Texture2D
static var CHITIN_NORMAL: Texture2D:
	get: return load("res://assets/art/materials/dune_chitin_normal.png") as Texture2D
static var SIEGE_ROUGHNESS: Texture2D:
	get: return load("res://assets/art/materials/dune_siege_roughness.png") as Texture2D
static var SIEGE_OCCLUSION: Texture2D:
	get: return load("res://assets/art/materials/dune_siege_occlusion.png") as Texture2D
static var WING: Texture2D:
	get: return load("res://assets/art/materials/dune_wing.png") as Texture2D
static var CANYON_GRAVEL: Texture2D:
	get: return load("res://assets/art/materials/canyon_gravel.jpg") as Texture2D
static var CANYON_GRAVEL_NORMAL: Texture2D:
	get: return load("res://assets/art/materials/canyon_gravel_normal.png") as Texture2D
static var CANYON_GRAVEL_ROUGHNESS: Texture2D:
	get: return load("res://assets/art/materials/canyon_gravel_roughness.png") as Texture2D
static var CANYON_ROCK: Texture2D:
	get: return load("res://assets/art/materials/canyon_sandstone.jpg") as Texture2D
static var CANYON_ROCK_NORMAL: Texture2D:
	get: return load("res://assets/art/materials/canyon_sandstone_normal.png") as Texture2D
static var CANYON_ROCK_ROUGHNESS: Texture2D:
	get: return load("res://assets/art/materials/canyon_sandstone_roughness.png") as Texture2D
static var CANYON_CONCRETE: Texture2D:
	get: return load("res://assets/art/materials/canyon_bunker.jpg") as Texture2D
static var CANYON_CONCRETE_NORMAL: Texture2D:
	get: return load("res://assets/art/materials/canyon_bunker_normal.png") as Texture2D
static var CANYON_CONCRETE_ROUGHNESS: Texture2D:
	get: return load("res://assets/art/materials/canyon_bunker_roughness.png") as Texture2D
const CANYON_ARMOR := preload("res://assets/art/materials/canyon_armor.jpg")
const CANYON_ARMOR_NORMAL := preload("res://assets/art/materials/canyon_armor_normal.png")
const CANYON_ARMOR_ROUGHNESS := preload("res://assets/art/materials/canyon_armor_roughness.png")
static var WALL_CONCRETE: Texture2D:
	get: return load("res://assets/art/materials/fortification/concrete_wall_007_diff_2k.jpg") as Texture2D
static var WALL_CONCRETE_NORMAL: Texture2D:
	get: return load("res://assets/art/materials/fortification/concrete_wall_007_nor_gl_2k.jpg") as Texture2D
static var WALL_CONCRETE_FINISH: Texture2D:
	get: return load("res://assets/art/materials/fortification/concrete_wall_007_arm_2k.jpg") as Texture2D
static var WALL_STEEL: Texture2D:
	get: return load("res://assets/art/materials/fortification/blue_metal_plate_diff_2k.jpg") as Texture2D
static var WALL_STEEL_NORMAL: Texture2D:
	get: return load("res://assets/art/materials/fortification/blue_metal_plate_nor_gl_2k.jpg") as Texture2D
static var WALL_STEEL_FINISH: Texture2D:
	get: return load("res://assets/art/materials/fortification/blue_metal_plate_arm_2k.jpg") as Texture2D
const SKY := preload("res://assets/art/materials/day_panorama.jpg")
const PARTS := {
	&"canyon_horizon": "res://assets/art/models/canyon_horizon.glb",
	&"carbine": "res://assets/art/models/priority_1/aster_carbine.glb",
	&"carbine_bolt": "res://assets/art/models/priority_1/aster_carbine_bolt.glb",
	&"carbine_magazine": "res://assets/art/models/priority_1/aster_carbine_magazine.glb",
	&"carbine_chamber": "res://assets/art/models/priority_1/aster_carbine_chamber.glb",
	&"carbine_magwell": "res://assets/art/models/priority_1/aster_carbine_magwell.glb",
	&"carbine_support": "res://assets/art/models/priority_1/aster_carbine_support.glb",
	&"carbine_grip": "res://assets/art/models/priority_1/aster_carbine_grip.glb",
	&"binoculars": "res://assets/art/models/aster_binoculars.glb",
	&"repair": "res://assets/art/models/field_repair_tool.glb",
	&"repair_power": "res://assets/art/models/field_repair_power.glb",
	&"repair_focus": "res://assets/art/models/field_repair_focus.glb",
	&"repair_splitter": "res://assets/art/models/field_repair_splitter.glb",
	&"operator_mobility": "res://assets/art/models/operator_mobility.glb",
	&"operator_medical": "res://assets/art/models/operator_medical.glb",
	&"operator_armor": "res://assets/art/models/operator_armor.glb",
	&"operator_interface": "res://assets/art/models/operator_interface.glb",
	&"turret_base": "res://assets/art/models/priority_1/turret_base.glb",
	&"stinger_base": "res://assets/art/models/priority_1/stinger_base.glb",
	&"stinger_barrel": "res://assets/art/models/priority_1/stinger_barrel.glb",
	&"dragonfly_base": "res://assets/art/models/priority_1/dragonfly_base.glb",
	&"dragonfly_head": "res://assets/art/models/priority_1/dragonfly_head.glb",
	&"dragonfly_guns": "res://assets/art/models/priority_1/dragonfly_guns.glb",
	&"dragonfly_deck": "res://assets/art/models/priority_1/dragonfly_roof_deck.glb",
	&"bulba_base": "res://assets/art/models/priority_1/bulba_base.glb",
	&"bulba_head": "res://assets/art/models/priority_1/bulba_head.glb",
	&"bulba_pods": "res://assets/art/models/priority_1/bulba_pods.glb",
	&"turret_head": "res://assets/art/models/priority_1/turret_head.glb",
	&"thresher_mount": "res://assets/art/models/priority_1/turret_thresher_mount.glb",
	&"thresher_left": "res://assets/art/models/priority_1/turret_thresher_left.glb",
	&"thresher_right": "res://assets/art/models/priority_1/turret_thresher_right.glb",
	&"turret_emitters": "res://assets/art/models/turret_emitters.glb",
	&"turret_cartridge": "res://assets/art/models/priority_1/turret_cartridge.glb",
	&"thresher_drive": "res://assets/art/models/priority_1/thresher_drive.glb",
	&"thresher_sleeve": "res://assets/art/models/priority_1/thresher_sleeve.glb",
	&"thresher_optics": "res://assets/art/models/priority_1/thresher_optics.glb",
	&"thresher_brace": "res://assets/art/models/priority_1/thresher_brace.glb",
	&"thresher_dock": "res://assets/art/models/priority_1/thresher_dock.glb",
	&"thresher_drum_left": "res://assets/art/models/priority_1/thresher_drum_left.glb",
	&"thresher_drum_right": "res://assets/art/models/priority_1/thresher_drum_right.glb",
	&"dragonfly_servos": "res://assets/art/models/priority_1/dragonfly_servos.glb",
	&"dragonfly_clamps": "res://assets/art/models/priority_1/dragonfly_clamps.glb",
	&"dragonfly_optics": "res://assets/art/models/priority_1/dragonfly_optics.glb",
	&"dragonfly_reserve": "res://assets/art/models/priority_1/dragonfly_reserve.glb",
	&"dragonfly_skid": "res://assets/art/models/priority_1/dragonfly_skid.glb",
	&"bulba_cycling": "res://assets/art/models/priority_1/bulba_cycling.glb",
	&"bulba_nose_armor": "res://assets/art/models/priority_1/bulba_nose_armor.glb",
	&"bulba_optics": "res://assets/art/models/priority_1/bulba_optics.glb",
	&"bulba_reserve": "res://assets/art/models/priority_1/bulba_reserve.glb",
	&"bulba_expansion": "res://assets/art/models/priority_1/bulba_expansion.glb",
	&"bulba_salvo_cell": "res://assets/art/models/priority_1/bulba_salvo_cell.glb",
	&"turret_ammo_layer": "res://assets/art/models/priority_1/turret_ammo_layer.glb",
	&"turret_damage_light": "res://assets/art/models/priority_1/turret_damage_light.glb",
	&"turret_damage_heavy": "res://assets/art/models/priority_1/turret_damage_heavy.glb",
	&"dreadnought_ring": "res://assets/art/models/priority_1/dreadnought_ring.glb",
	&"dreadnought_housing": "res://assets/art/models/priority_1/dreadnought_housing.glb",
	&"dreadnought_barrels": "res://assets/art/models/priority_1/dreadnought_barrels.glb",
	&"facade": "res://assets/art/models/priority_1/fortification_facade.glb",
	&"turret_platform": "res://assets/art/models/priority_1/facade_turret_platform.glb",
	&"hospital": "res://assets/art/models/field_hospital.glb",
	&"nest": "res://assets/art/models/cliff_nest.glb",
	&"scan_rock": "res://assets/art/models/rock_face_02.glb",
	&"approach_boulder": "res://assets/art/models/boulder_01.glb",
	&"flank_ledge": "res://assets/art/models/namaqualand_cliff_02.glb",
	&"turret_wreck": "res://assets/art/models/priority_1/turret_wreck.glb",
	&"leg_left": "res://assets/art/models/priority_1/beetle_leg_left.glb",
	&"leg_right": "res://assets/art/models/priority_1/beetle_leg_right.glb",
	&"claw_left": "res://assets/art/models/priority_1/beetle_claw_left.glb",
	&"claw_right": "res://assets/art/models/priority_1/beetle_claw_right.glb",
	&"bug_tail": "res://assets/art/models/priority_1/beetle_tail.glb",
	&"bug_sting": "res://assets/art/models/priority_1/beetle_sting.glb",
	&"flyer": "res://assets/art/models/priority_1/flying_beetle.glb",
	&"flyer_tail": "res://assets/art/models/flying_beetle_tail.glb",
	&"flyer_wing": "res://assets/art/models/flying_beetle_wing.glb",
	&"tank_shell": "res://assets/art/models/priority_1/tank_shell.glb",
	&"ram_shell": "res://assets/art/models/priority_1/ram_shell.glb",
	&"catapult_shell": "res://assets/art/models/priority_1/catapult_shell.glb",
	&"siege_leg": "res://assets/art/models/priority_1/siege_leg.glb",
	&"siege_claw": "res://assets/art/models/priority_1/siege_claw.glb",
	&"catapult_tail": "res://assets/art/models/priority_1/catapult_tail.glb",
	&"catapult_scoop": "res://assets/art/models/priority_1/catapult_scoop.glb",
	&"shooter_quills": "res://assets/art/models/priority_1/shooter_quills.glb",
	&"bug_quill": "res://assets/art/models/bug_quill.glb",
	&"bug_rock": "res://assets/art/models/eroded_boulder_1.glb",
	&"kamikaze_shell": "res://assets/art/models/priority_1/kamikaze_shell.glb",
	&"kamikaze_sac": "res://assets/art/models/kamikaze_sac.glb",
	&"transporter_shell": "res://assets/art/models/priority_1/transporter_shell.glb",
	&"transporter_tail": "res://assets/art/models/priority_1/transporter_tail.glb",
	&"transporter_grip": "res://assets/art/models/priority_1/transporter_grip.glb",
	&"wall": "res://assets/art/models/priority_1/wall_segment.glb",
	&"gate_frame": "res://assets/art/models/priority_1/gate_frame.glb",
	&"gate_panels": "res://assets/art/models/priority_1/gate_panels.glb",
	&"gate_leaf": "res://assets/art/models/priority_1/perimeter_gate_leaf.glb",
	&"parapet_wall": "res://assets/art/models/priority_1/parapet_wall.glb",
	&"parapet_wings": "res://assets/art/models/priority_1/parapet_wings.glb",
	&"thresher_deck": "res://assets/art/models/thresher_half_deck.glb",
	&"stinger_armor": "res://assets/art/models/stinger_breastwork.glb",
	&"bulba_deck": "res://assets/art/models/priority_1/bulba_triple_deck.glb",
	&"corner_stile": "res://assets/art/models/fortress_corner_stile.glb",
	&"relay": "res://assets/art/models/relay_bunker.glb",
	&"upper_service_deck": "res://assets/art/models/upper_service_deck.glb",
	&"upper_guardrail": "res://assets/art/models/upper_guardrail.glb",
	&"recessed_stair_tread": "res://assets/art/models/recessed_stair_tread.glb",
	&"recessed_access": "res://assets/art/models/recessed_access_bastion.glb",
	&"firing_bay": "res://assets/art/models/priority_1/perimeter_firing_bay.glb",
	&"wall_terminal": "res://assets/art/models/wall_command_console.glb",
	&"freight_portal": "res://assets/art/models/logistics_portal.glb",
	&"freight_gantry": "res://assets/art/models/vehicle_gate_gantry.glb",
	&"freight_leaf": "res://assets/art/models/vehicle_gate_lift_panel.glb",
	&"freight_hangar": "res://assets/art/models/freight_service_hangar.glb",
	&"freight_reservoir": "res://assets/art/models/orbital_fuel_reservoir.glb",
	&"freight_apron": "res://assets/art/models/orbital_freight_apron.glb",
	&"station": "res://assets/art/models/field_terminal.glb",
	&"yard_deck": "res://assets/art/models/courtyard_deck.glb",
	&"wall_searchlight": "res://assets/art/models/wall_searchlight.glb",
	&"wall_mount": "res://assets/art/models/fixture_wall_mount.glb",
	&"engineer_garage": "res://assets/art/models/engineer_garage.glb",
	&"roof_drone_deck": "res://assets/art/models/roof_drone_deck.glb",
	&"logistics_station": "res://assets/art/models/logistics_station.glb",
	&"command_room_deck": "res://assets/art/models/command_room_deck.glb",
	&"warehouse_pad": "res://assets/art/models/warehouse_cargo_pad.glb",
	&"orbital_cruiser": "res://assets/art/models/aster_orbital_cruiser.glb",
	&"orbital_frigate": "res://assets/art/models/aster_orbital_frigate.glb",
	&"orbital_corvette": "res://assets/art/models/aster_orbital_corvette.glb",
	&"orbital_fighter": "res://assets/art/models/aster_orbital_fighter.glb",
	&"orbital_escort": "res://assets/art/models/aster_orbital_escort.glb",
	&"orbital_carrier": "res://assets/art/models/aster_orbital_carrier.glb",
	&"cargo_drone": "res://assets/art/models/orbital_cargo_drone.glb",
	&"supply": "res://assets/art/models/supply_rack.glb",
	&"drone": "res://assets/art/models/supply_drone.glb",
	&"breach": "res://assets/art/models/breach_debris.glb",
	&"canyon_ridge": "res://assets/art/models/canyon_ridge.glb",
	&"canyon_spur": "res://assets/art/models/canyon_spur.glb",
	&"canyon_cut": "res://assets/art/models/canyon_cut.glb",
	&"canyon_bastion": "res://assets/art/models/canyon_bastion.glb",
	&"stone_1": "res://assets/art/models/eroded_boulder_1.glb",
	&"stone_2": "res://assets/art/models/eroded_boulder_2.glb",
	&"stone_3": "res://assets/art/models/eroded_boulder_3.glb",
	&"scrub": "res://assets/art/models/ironleaf_scrub.glb",
}

static var _part_bounds: Dictionary[StringName,AABB] = {}
static var _meshes: Dictionary = {}
static var _parts: Dictionary[StringName, ArrayMesh] = {}
static var _finishes: Dictionary = {}
static var _perimeter_meshes: Dictionary[ArrayMesh, ArrayMesh] = {}
static var _perimeter_finishes: Dictionary[StringName, StandardMaterial3D] = {}
static var _ground_material: StandardMaterial3D
static var _cliff_material: StandardMaterial3D
static var _deck_material: StandardMaterial3D

static func attach(parent: Node3D, part: StringName, center := Vector3.ZERO, size := Vector3.ONE, casts_shadow := true) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = String(part)
	instance.mesh = _get_mesh(part)
	instance.position = center
	instance.scale = size
	if not casts_shadow:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance

static func bounds(part: StringName) -> AABB:
	# Collision dimensions depend on the original mesh, not on its paint.
	# Avoid holding earlier models and their texture sets for the entire game.
	if not _part_bounds.has(part):
		var source := load(PARTS[part]) as PackedScene
		var state := source.get_state()
		for i in state.get_node_count():
			if state.get_node_type(i) != &"MeshInstance3D":
				continue
			for j in state.get_node_property_count(i):
				if state.get_node_property_name(i,j) == &"mesh":
					var mesh := state.get_node_property_value(i,j) as Mesh
					_part_bounds[part] = mesh.get_aabb()
					return _part_bounds[part]
			break
		_part_bounds[part] = mesh_from_scene(source).get_aabb()
	return _part_bounds[part]

static func scatter(parent: Node3D, part: StringName, placements: Array[Transform3D]) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = _get_mesh(part)
	batch.instance_count = placements.size()
	for index in range(placements.size()):
		batch.set_instance_transform(index, placements[index])
	var instances := MultiMeshInstance3D.new()
	instances.name = String(part)
	instances.multimesh = batch
	instances.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instances)

static func floor_finish() -> StandardMaterial3D:
	if _ground_material == null:
		_ground_material = StandardMaterial3D.new()
		_ground_material.vertex_color_use_as_albedo = true
		_ground_material.albedo_color = Color("#fff5e5")
		_ground_material.roughness = 0.94
		_ground_material.metallic_specular = 0.22
		_set_maps(_ground_material, CANYON_GRAVEL, CANYON_GRAVEL_NORMAL, 0.67, CANYON_GRAVEL_ROUGHNESS)
	return _ground_material

static func cliff_finish() -> StandardMaterial3D:
	if _cliff_material == null:
		_cliff_material = StandardMaterial3D.new()
		_cliff_material.vertex_color_use_as_albedo = true
		_cliff_material.roughness = 0.91
		_cliff_material.metallic_specular = 0.23
		_set_maps(_cliff_material, CANYON_ROCK, CANYON_ROCK_NORMAL, 0.72, CANYON_ROCK_ROUGHNESS)
	return _cliff_material

static func deck_finish() -> StandardMaterial3D:
	if _deck_material == null:
		_deck_material = StandardMaterial3D.new()
		_deck_material.albedo_color = Color("#a9ada6")
		_deck_material.metallic = 0.46
		_deck_material.metallic_specular = 0.38
		_deck_material.roughness = 0.72
		_set_maps(_deck_material, CANYON_ARMOR, CANYON_ARMOR_NORMAL, 0.78, CANYON_ARMOR_ROUGHNESS)
		_deck_material.uv1_scale = Vector3(2.0, 2.0, 1.0)
	return _deck_material

static func perimeter_deck() -> StandardMaterial3D:
	var finish := deck_finish().duplicate() as StandardMaterial3D
	finish.resource_name = "BunkerArmor"
	return _perimeter_finish(finish)

static func refinish_perimeter(instance: MeshInstance3D) -> void:
	var original := instance.mesh as ArrayMesh
	if not _perimeter_meshes.has(original):
		var revised := original.duplicate() as ArrayMesh
		for surface in range(revised.get_surface_count()):
			var base := original.surface_get_material(surface) as StandardMaterial3D
			if base != null and base.resource_name in [&"BunkerConcrete", &"BunkerArmor", &"BunkerRim"]:
				revised.surface_set_material(surface, _perimeter_finish(base))
		_perimeter_meshes[original] = revised
	instance.mesh = _perimeter_meshes[original]

static func _perimeter_finish(base: StandardMaterial3D) -> StandardMaterial3D:
	var name := base.resource_name
	if _perimeter_finishes.has(name):
		return _with_contact_occlusion(_perimeter_finishes[name], base)
	var finish := base.duplicate() as StandardMaterial3D
	if name == &"BunkerConcrete":
		_set_maps(finish, WALL_CONCRETE, WALL_CONCRETE_NORMAL, .79, WALL_CONCRETE_FINISH)
		finish.albedo_color = Color("#e6ded2")
		finish.roughness = .98
		finish.metallic = 0.0
		finish.metallic_specular = .24
		finish.uv1_scale = Vector3(.94, 1.38, 1.0)
		finish.uv1_offset = Vector3(.21, .16, 0.0)
	else:
		_set_maps(finish, WALL_STEEL, WALL_STEEL_NORMAL, .63, WALL_STEEL_FINISH)
		finish.albedo_color = Color("#aeb6b4") if name == &"BunkerArmor" else Color("#bfc4bc")
		finish.roughness = 1.0
		finish.metallic = .16 if name == &"BunkerArmor" else .25
		finish.metallic_specular = .38
		finish.uv1_scale = Vector3(.87, 1.28, 1.0)
		finish.uv1_offset = Vector3(.22, .35, 0.0)
	finish.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	finish.ao_enabled = true
	finish.ao_on_uv2 = false
	finish.ao_texture = finish.roughness_texture
	finish.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	_perimeter_finishes[name] = finish
	return _with_contact_occlusion(finish, base)

# The first shooter can release a whole volley in one physics step. Read
# the mesh and the four lazy DunePlateEdge maps during scene preparation.
static func request_quill() -> Array[String]:
	var requests: Array[String] = []
	if _parts.has(&"bug_quill"):
		return requests
	# Keep DummyMesh creation on one thread while building the canyon.
	if DisplayServer.get_name() == "headless":
		_get_mesh(&"bug_quill")
		return requests
	for path: String in [PARTS[&"bug_quill"], "res://assets/art/materials/dune_chitin.png",
			"res://assets/art/materials/dune_chitin_normal.png", "res://assets/art/materials/dune_siege_roughness.png",
			"res://assets/art/materials/dune_siege_occlusion.png"]:
		if ResourceLoader.load_threaded_request(path) == OK:
			requests.append(path)
	return requests

static func finish_quill(requests: Array[String]) -> void:
	if requests.is_empty():
		return
	var ready: Array[Resource] = []
	for path in requests:
		ready.append(ResourceLoader.load_threaded_get(path))
	# Keep the entire batch alive until _finish has bound the textures.
	_get_mesh(&"bug_quill")

static func _get_mesh(part: StringName) -> ArrayMesh:
	if not _parts.has(part):
		_parts[part] = mesh_from_scene(load(PARTS[part]) as PackedScene)
	return _parts[part]

static func mesh_from_scene(source: PackedScene) -> ArrayMesh:
	if not _meshes.has(source):
		var nodes := source.instantiate()
		var visual := nodes as MeshInstance3D
		if visual == null:
			visual = nodes.find_children("*", "MeshInstance3D", true, false).front() as MeshInstance3D
		var mesh := visual.mesh as ArrayMesh
		var contact_map: Texture2D
		if source.resource_path.begins_with(CONTACT_MODELS):
			var first := mesh.surface_get_material(0) as StandardMaterial3D
			contact_map = first.ao_texture
		for surface in range(mesh.get_surface_count()):
			var original := mesh.surface_get_material(surface) as StandardMaterial3D
			if contact_map != null:
				# The GLB has no tiled material maps yet. Its imported AO uses the
				# primary slot, so restore the authored UV2 when adding the tiled maps.
				original.ao_on_uv2 = true
				original.ao_texture = contact_map
			mesh.surface_set_material(surface, _with_contact_occlusion(_finish(original), original))
		_meshes[source] = mesh
		nodes.free()
	return _meshes[source]

static func _finish(original: StandardMaterial3D) -> StandardMaterial3D:
	var finish := original.resource_name
	if not _finishes.has(finish):
		var material := original.duplicate() as StandardMaterial3D
		if material.ao_on_uv2:
			material.ao_texture = null
			material.ao_enabled = false
			material.ao_on_uv2 = false
		match finish:
			"OrbitalPaint":
				material.vertex_color_use_as_albedo = true
				_set_maps(material, PLATING, PLATING_NORMAL, .68, PLATING_ROUGHNESS)
				material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			"OrbitalFrame":
				material.vertex_color_use_as_albedo = true
				_set_maps(material, PLATING, PARKERIZED_NORMAL, .51, PARKERIZED_ROUGHNESS)
			"AsterWarehouseArmor", "AsterWarehouseSteel", "AsterCommandDeck", "AsterCommandFasteners":
				_set_maps(material, CANYON_ARMOR, CANYON_ARMOR_NORMAL, .68, CANYON_ARMOR_ROUGHNESS)
				if finish.begins_with("AsterCommand"):
					material.roughness_texture = null
					material.roughness = .88
					material.metallic_specular = .20
			"AsterWarehouseFrame", "AsterCommandSubfloor":
				_set_maps(material, PARKERIZED, PARKERIZED_NORMAL, .55, PARKERIZED_ROUGHNESS)
			"AsterWarehouseHatch":
				_set_maps(material, PAINTED, PAINTED_NORMAL, .78, PAINTED_ROUGHNESS)
			"AsterWarehouseSeals":
				_set_maps(material, POLYMER, POLYMER_NORMAL, .55, POLYMER_ROUGHNESS)
			"Graphite", "Black", "Steel":
				var tone := 0.79 if finish == "Graphite" else (0.60 if finish == "Black" else 1.0)
				material.albedo_color = Color(tone, tone, tone)
				material.metallic_specular = 0.44
				_set_maps(material, PARKERIZED, PARKERIZED_NORMAL, 0.83, PARKERIZED_ROUGHNESS)
			"Alloy", "Ceramic", "OliveMetal":
				var tone := 0.91 if finish == "Alloy" else (0.77 if finish == "OliveMetal" else 1.0)
				material.albedo_color = Color(tone, tone, tone)
				material.metallic = 0.27
				_set_maps(material, PAINTED, PAINTED_NORMAL, 0.91, PAINTED_ROUGHNESS)
			"BarrelSteel":
				_set_maps(material, PARKERIZED, PARKERIZED_NORMAL, 0.7, PARKERIZED_ROUGHNESS)
			"ThresherBarrelSteel":
				material.metallic_specular = 0.42
				_set_maps(material, PARKERIZED, PARKERIZED_NORMAL, 0.88, PARKERIZED_ROUGHNESS)
			"TurretPlate", "TurretArmor":
				material.albedo_color *= Color("#cbd0cb")
				material.metallic = 0.22
				_set_maps(material, CANYON_ARMOR, CANYON_ARMOR_NORMAL, 0.62, CANYON_ARMOR_ROUGHNESS)
			"TurretEnamel":
				material.albedo_color *= Color("#d1cfb9")
				_set_maps(material, PAINTED, PAINTED_NORMAL, 0.78, PAINTED_ROUGHNESS)
			"HospitalEnamel", "HospitalRed":
				_set_maps(material, PAINTED, PAINTED_NORMAL, 0.78, PAINTED_ROUGHNESS)
			"TurretCast", "TurretForged", "CharredTurret":
				material.metallic_specular = 0.41
				_set_maps(material, PARKERIZED, PARKERIZED_NORMAL, 0.61, PARKERIZED_ROUGHNESS)
			"TurretScanLamp":
				material.metallic_specular = 0.48
			"CarbineSatin":
				material.metallic_specular = 0.47
				_set_maps(material, PARKERIZED, PARKERIZED_NORMAL, 0.69, PARKERIZED_ROUGHNESS)
			"CarbineAccent":
				_set_maps(material, PAINTED, PAINTED_NORMAL, 0.73, PAINTED_ROUGHNESS)
			"GripPolymer", "GloveFabric":
				material.metallic_specular = 0.28
				_set_maps(material, POLYMER, POLYMER_NORMAL, 0.5, POLYMER_ROUGHNESS)
			"ColdReceiver":
				material.albedo_color = Color("#b0c2dd")
				material.metallic_specular = 0.49
				_set_maps(material, PARKERIZED, PARKERIZED_NORMAL, 0.79, PARKERIZED_ROUGHNESS)
			"Cowl":
				material.albedo_color = Color("#b9c5bc")
				_set_maps(material, PAINTED, PAINTED_NORMAL, 0.82, PAINTED_ROUGHNESS)
			"ScuffedEdge":
				_set_maps(material, ALLOY, ALLOY_NORMAL, 0.39)
			"Hazard":
				_set_maps(material, ALLOY, ALLOY_NORMAL, 0.56, PAINTED_ROUGHNESS)
			"Rubber", "Fabric":
				material.albedo_color = Color.WHITE
				material.metallic_specular = 0.32
				_set_maps(material, POLYMER, POLYMER_NORMAL, 0.74, POLYMER_ROUGHNESS)
			"Concrete":
				material.albedo_color = Color("#cfcbc1")
				_set_maps(material, ARMORY, ARMORY_NORMAL, 0.91, ARMORY_ROUGHNESS)
			"BunkerConcrete":
				_set_maps(material, CANYON_CONCRETE, CANYON_CONCRETE_NORMAL, 0.82, CANYON_CONCRETE_ROUGHNESS)
			"BunkerArmor", "BunkerRim":
				_set_maps(material, CANYON_ARMOR, CANYON_ARMOR_NORMAL, 0.76, CANYON_ARMOR_ROUGHNESS)
			"SteelSkirt":
				material.albedo_color = Color("#8393a4")
				material.metallic = 0.52
				_set_maps(material, CANYON_ARMOR, CANYON_ARMOR_NORMAL, 0.52, CANYON_ARMOR_ROUGHNESS)
			"rock_face_02":
				material.albedo_color = Color(1.25, 1.03, 0.80)
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			"Rock", "StoneDark", "CanyonLedge", "CanyonShade":
				material.metallic_specular = 0.26
				_set_maps(material, CANYON_ROCK, CANYON_ROCK_NORMAL, 0.72, CANYON_ROCK_ROUGHNESS)
			"DuneChitin":
				material.metallic_specular = 0.39
				_set_maps(material, CHITIN, CHITIN_NORMAL, 0.76, SIEGE_ROUGHNESS)
				material.ao_enabled = true
				material.ao_texture = SIEGE_OCCLUSION
			"DuneSiegeChitin", "DunePlateEdge", "DuneTendon":
				material.metallic_specular = 0.43
				_set_maps(material, CHITIN, CHITIN_NORMAL, 0.73 if finish != "DuneTendon" else 0.39, SIEGE_ROUGHNESS)
				material.ao_enabled = true
				material.ao_texture = SIEGE_OCCLUSION
			"DuneSac", "DuneSacVein":
				_set_maps(material, CHITIN, CHITIN_NORMAL, 0.35 if finish == "DuneSac" else 0.58)
				material.clearcoat_enabled = true
				material.clearcoat = 0.36
				material.emission_enabled = finish == "DuneSac"
				material.emission = Color("#6b340b")
				material.emission_energy_multiplier = 0.37
			"DuneSinew":
				material.normal_enabled = true
				material.normal_texture = ARMORY_NORMAL
				material.normal_scale = 0.32
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			"DuneWing":
				material.albedo_texture = WING
				material.backlight_enabled = true
				material.backlight = Color("#523520")
				material.metallic_specular = 0.22
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.cull_mode = BaseMaterial3D.CULL_DISABLED
				material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			"DryLeaf", "RedLeaf":
				material.cull_mode = BaseMaterial3D.CULL_DISABLED
		if finish.ends_with("Lamp"):
			material.emission_enabled = true
			material.emission = material.albedo_color
			if finish == "TurretScanLamp":
				material.emission_energy_multiplier = 0.55
			elif finish == "DuneEyeLamp":
				material.emission_energy_multiplier = 0.84
			else:
				material.emission_energy_multiplier = 1.25
		_finishes[finish] = material
	return _finishes[finish]

static func _with_contact_occlusion(finish: StandardMaterial3D, source: StandardMaterial3D) -> StandardMaterial3D:
	if not source.ao_enabled or not source.ao_on_uv2 or source.ao_texture == null:
		return finish
	var material := finish.duplicate() as StandardMaterial3D
	material.ao_enabled = true
	material.ao_on_uv2 = true
	material.ao_texture = source.ao_texture
	material.ao_texture_channel = source.ao_texture_channel
	material.ao_light_affect = 0.30
	return material

static func _set_maps(material: StandardMaterial3D, diffuse: Texture2D, normal: Texture2D, strength: float, roughness: Texture2D = null) -> void:
	material.albedo_texture = diffuse
	material.roughness_texture = roughness
	if roughness != null:
		material.roughness = 1.0
	material.normal_enabled = true
	material.normal_texture = normal
	material.normal_scale = strength
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
