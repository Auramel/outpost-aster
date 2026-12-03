class_name AsterEnvironmentCanyon
extends RefCounted

const GEOLOGY := preload("res://assets/art/models/environment_01/canyon/canyon_geology.glb")
const COLONY := preload("res://assets/art/models/environment_01/canyon/nest_colony.glb")
const TOPOGRAPHY := preload("res://assets/art/models/environment_01/canyon/canyon_topography.glb")
const BEDDING := preload("res://assets/art/canyon_bedding.gdshader")
const TERRANE := [&"canyon_ridge", &"canyon_spur", &"canyon_cut"]
const SCREE := [&"stone_1", &"stone_2", &"stone_3"]
const ROCK_GROUPS := [^"ScreeningRidges", ^"ErodedOutcrops", ^"MountainNests", ^"CanyonDressing"]

static var _geology: Dictionary[StringName, ArrayMesh] = {}
static var _colony: Dictionary[StringName, ArrayMesh] = {}
static var _topography: ArrayMesh
static var _rock_replacements: Dictionary[Mesh, ArrayMesh] = {}
static var _bedding: ShaderMaterial
static var _cave_bedding: ShaderMaterial

static func install(world: Node3D) -> void:
	_load_assets()

	# The assembly above this pass has already captured the physics triangles,
	# terrain heights and nest anchors from the established map.
	_replace_rocks(world)
	for path: NodePath in ROCK_GROUPS:
		var group := world.get_node(path)
		_replace_rocks(group)

	var nest_index := 0
	var old_nest := AsterModels.mesh_from_scene(AsterModels.PARTS[&"nest"])
	for child in world.get_node(^"MountainNests").get_children():
		var visual := child as MeshInstance3D
		if visual == null or visual.mesh != old_nest:
			continue
		visual.mesh = _colony[StringName("Nest%02d" % (nest_index % 3 + 1))]
		visual.lod_bias = 0.9
		nest_index += 1

	var legacy_cave_caps := AsterModels.mesh_from_scene(AsterModels.PARTS[&"scan_rock"])
	for child in world.get_children():
		var visual := child as MeshInstance3D
		if visual == null:
			continue
		if visual.mesh == legacy_cave_caps:
			# Direct scan instances were visual rim inserts from the old cave
			# skin. Their partial intersections cut through the new roof.
			visual.hide()
			continue
		if not visual.name.begins_with("DuneCave"):
			continue
		var number := String(visual.name).trim_prefix("DuneCave").to_int()
		visual.mesh = _geology[StringName("Cave%02d" % number)]
		visual.material_override = _cave_bedding
		visual.lod_bias = 0.9

	var sand := AsterTerrain._approach_finish()
	for tile: MeshInstance3D in world.get_node(^"CanyonBasin").get_children():
		tile.material_override = sand
	for child in world.get_node(^"CanyonBoundary").get_children():
		if child is MeshInstance3D:
			child.material_override = _bedding

	var daylight: AsterDaylight = world.get(&"daylight")
	daylight._horizon.mesh = _topography

static func _replace_rocks(parent: Node) -> void:
	for child in parent.get_children():
		if child is MeshInstance3D and _rock_replacements.has(child.mesh):
			child.mesh = _rock_replacements[child.mesh]
		elif child is MultiMeshInstance3D and _rock_replacements.has(child.multimesh.mesh):
			child.multimesh.mesh = _rock_replacements[child.multimesh.mesh]

static func _load_assets() -> void:
	if not _geology.is_empty():
		return
	_geology = _mesh_library(GEOLOGY)
	_colony = _mesh_library(COLONY)
	_topography = _mesh_library(TOPOGRAPHY)[&"Horizon"]
	for index in range(TERRANE.size()):
		_rock_replacements[AsterModels.mesh_from_scene(AsterModels.PARTS[TERRANE[index]])] = _geology[StringName("Ridge%02d" % (index + 1))]
		_rock_replacements[AsterModels.mesh_from_scene(AsterModels.PARTS[SCREE[index]])] = _geology[StringName("Scree%02d" % (index + 1))]
	_bedding = ShaderMaterial.new()
	_bedding.shader = BEDDING
	_bedding.set_shader_parameter(&"rock_color", AsterModels.CANYON_ROCK)
	_bedding.set_shader_parameter(&"rock_normal", AsterModels.CANYON_ROCK_NORMAL)
	_bedding.set_shader_parameter(&"rock_roughness", AsterModels.CANYON_ROCK_ROUGHNESS)
	_cave_bedding = _bedding.duplicate()
	_cave_bedding.set_shader_parameter(&"cave_skin", true)

static func _mesh_library(asset: PackedScene) -> Dictionary[StringName, ArrayMesh]:
	var library: Dictionary[StringName, ArrayMesh] = {}
	var root := asset.instantiate()
	if root is MeshInstance3D:
		library[root.name] = root.mesh
	else:
		for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			library[node.name] = node.mesh
	root.free()
	return library
