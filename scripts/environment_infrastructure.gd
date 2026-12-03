class_name AsterEnvironmentInfrastructure
extends RefCounted

const PARTS := {
	&"facade": preload("res://assets/art/models/environment_01/infrastructure/facade.glb"),
	&"yard_deck": preload("res://assets/art/models/environment_01/infrastructure/courtyard.glb"),
	&"hospital": preload("res://assets/art/models/environment_01/infrastructure/medical_bay.glb"),
	&"warehouse_pad": preload("res://assets/art/models/environment_01/infrastructure/cargo_pad.glb"),
	&"roof_drone_deck": preload("res://assets/art/models/environment_01/infrastructure/ammo_drone_strip.glb"),
	&"wall_searchlight": preload("res://assets/art/models/environment_01/infrastructure/searchlight.glb"),
	&"wall_mount": preload("res://assets/art/models/environment_01/infrastructure/fixture_mount.glb"),
	&"engineer_garage": preload("res://assets/art/models/environment_01/infrastructure/closed_service_box.glb"),
	&"freight_reservoir": preload("res://assets/art/models/environment_01/infrastructure/fuel_reservoir.glb"),
	&"freight_apron": preload("res://assets/art/models/environment_01/infrastructure/freight_apron.glb"),
}
const FREIGHT_SHOPS := [
	preload("res://assets/art/models/environment_01/infrastructure/freight_hangar_dry.glb"),
	preload("res://assets/art/models/environment_01/infrastructure/freight_hangar_plant.glb"),
]
const COMMAND := preload("res://assets/art/models/environment_01/infrastructure/command_exterior.glb")
const WAREHOUSE := preload("res://assets/art/models/environment_01/infrastructure/warehouse_fittings.glb")
const ROOF := preload("res://assets/art/models/environment_01/infrastructure/rear_roof_service.glb")
const ROAD := preload("res://assets/art/models/environment_01/infrastructure/freight_road.gdshader")

const FINISHES := {
	"R01 Infrastructure Concrete": [Color("#b7ad9e"), 0.0, .74],
	"R01 Infrastructure Armor": [Color("#aeb6b0"), .19, .62],
	"R01 Infrastructure Enamel": [Color("#c1bcae"), .13, .52],
	"R01 Infrastructure Frame": [Color("#727777"), .29, .60],
}

static var _road_material: ShaderMaterial

static func install(world: Node3D) -> void:
	# The original factories have already made concave shapes, determined fixture
	# mounts and placed interaction points. Only switch the visible mesh here.
	for child in world.find_children("*", "MeshInstance3D", true, false):
		var part: StringName = child.get_meta(&"model_part", &"")
		if PARTS.has(part):
			(child as MeshInstance3D).mesh = _prepared(PARTS[part])
	for child in world.find_children("*", "MultiMeshInstance3D", true, false):
		var part: StringName = child.get_meta(&"model_part", &"")
		var instances := child as MultiMeshInstance3D
		if part == &"freight_hangar":
			_replace_hangars(instances)
		elif PARTS.has(part):
			instances.multimesh.mesh = _prepared(PARTS[part])

	_mount(world.get_node("CommandRoom/Interior"), COMMAND, &"CommandExterior")
	_mount(world.get_node("Supply"), WAREHOUSE, &"WarehouseFittings")
	var roof := _mount(world.get_node("FortressBuildings/UnifiedRearRoof"), ROOF, &"RoofService")
	roof.position.y = AsterTerrain.REAR_ROOF_HEIGHT


static func _replace_hangars(original: MultiMeshInstance3D) -> void:
	var source := original.multimesh
	var dry: Array[Transform3D] = []
	var plant: Array[Transform3D] = []
	for index in range(source.instance_count):
		var transform := source.get_instance_transform(index)
		if index % 3 == 1:
			plant.append(transform)
		else:
			dry.append(transform)
	original.multimesh = _hangar_batch(FREIGHT_SHOPS[0], dry)
	var second := MultiMeshInstance3D.new()
	second.name = "FreightUtilities"
	second.multimesh = _hangar_batch(FREIGHT_SHOPS[1], plant)
	second.cast_shadow = original.cast_shadow
	second.lod_bias = original.lod_bias
	original.add_child(second)


static func _hangar_batch(model: PackedScene, placements: Array[Transform3D]) -> MultiMesh:
	var result := MultiMesh.new()
	result.transform_format = MultiMesh.TRANSFORM_3D
	result.mesh = _prepared(model)
	result.instance_count = placements.size()
	for index in range(placements.size()):
		result.set_instance_transform(index, placements[index])
	return result


static func _mount(parent: Node3D, model: PackedScene, label: StringName) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = label
	visual.mesh = _prepared(model)
	parent.add_child(visual)
	return visual


static func _prepared(model: PackedScene) -> ArrayMesh:
	var mesh := AsterModels.mesh_from_scene(model)
	for surface in range(mesh.get_surface_count()):
		var material := mesh.surface_get_material(surface) as StandardMaterial3D
		var style: Array = FINISHES.get(material.resource_name, [])
		if style.is_empty():
			continue
		var stone := material.resource_name == "R01 Infrastructure Concrete"
		var diffuse := AsterModels.WALL_CONCRETE if stone else AsterModels.WALL_STEEL
		if material.albedo_texture == diffuse:
			continue
		var arm := AsterModels.WALL_CONCRETE_FINISH if stone else AsterModels.WALL_STEEL_FINISH
		material.albedo_color = style[0]
		material.albedo_texture = diffuse
		material.normal_enabled = true
		material.normal_texture = AsterModels.WALL_CONCRETE_NORMAL if stone else AsterModels.WALL_STEEL_NORMAL
		material.normal_scale = style[2]
		material.metallic = style[1]
		material.metallic_texture = null
		material.roughness = 1.0
		material.roughness_texture = arm
		material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		material.ao_enabled = true
		material.ao_on_uv2 = false
		material.ao_texture = arm
		material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mesh


static func road_finish() -> ShaderMaterial:
	if _road_material == null:
		_road_material = ShaderMaterial.new()
		_road_material.shader = ROAD
		_road_material.set_shader_parameter(&"concrete_color", AsterModels.WALL_CONCRETE)
		_road_material.set_shader_parameter(&"concrete_normal", AsterModels.WALL_CONCRETE_NORMAL)
		_road_material.set_shader_parameter(&"concrete_arm", AsterModels.WALL_CONCRETE_FINISH)
		_road_material.set_shader_parameter(&"deposited_sand", AsterModels.CANYON_GRAVEL)
	return _road_material
