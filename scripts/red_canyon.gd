class_name AsterRedCanyon
extends RefCounted

const SOURCE_SCALE := 0.52
const SOURCE_ORIGIN := Vector3(4.16, 0.0, 4.096)
const CAVE_THROAT_DEPTH := 26.0
const GROUND := preload("res://assets/art/models/red_canyon/authored_ground.glb")
const CLIFFS := preload("res://assets/art/models/red_canyon/authored_cliffs.glb")
const SCREE := preload("res://assets/art/models/red_canyon/authored_scree.glb")
const HIVE := preload("res://assets/art/models/red_canyon/authored_hive.glb")
const SURVEY := preload("res://assets/art/models/red_canyon/authored_height.tres")
const GUIDES := preload("res://assets/art/models/red_canyon/authored_routes.tres")

static var _near := GroundSurvey.new("near")
static var _far := GroundSurvey.new("far")
static var _ground_guides: Array = GUIDES.get_meta(&"ground")
static var _collision_cache: Dictionary[Mesh, Shape3D] = {}

class GroundSurvey:
	var start: Vector2
	var step: float
	var size: Vector2i
	var heights: PackedFloat32Array
	var diagonal: PackedByteArray

	func _init(key: String) -> void:
		start = SURVEY.get_meta(key + "_start")
		step = SURVEY.get_meta(key + "_step")
		size = SURVEY.get_meta(key + "_size")
		heights = SURVEY.get_meta(key + "_height")
		diagonal = SURVEY.get_meta(key + "_diagonal")

	func sample(position: Vector2, fallback: float) -> float:
		var offset := (position - start) / step
		if (offset.x < 0.0 or offset.y < 0.0
				or offset.x > size.x - 1 + .001 or offset.y > size.y - 1 + .001):
			return fallback
		var cell := Vector2i(offset.floor()).clamp(Vector2i.ZERO, size - Vector2i(2, 2))
		var coord := (offset - Vector2(cell)).clamp(Vector2.ZERO, Vector2.ONE)
		var left := cell.x * size.y + cell.y
		var a := heights[left]
		var b := heights[left + size.y]
		var c := heights[left + size.y + 1]
		var d := heights[left + 1]
		if diagonal[cell.x * (size.y - 1) + cell.y] != 0:
			if coord.x >= coord.y:
				return lerpf(a, b, coord.x) + coord.y * (c - b)
			return lerpf(a, d, coord.y) + coord.x * (c - d)
		if coord.x + coord.y <= 1.0:
			return a + coord.x * (b - a) + coord.y * (d - a)
		return c + (1.0 - coord.x) * (d - c) + (1.0 - coord.y) * (b - c)

static func authored(point: Vector3) -> Vector3:
	return point * SOURCE_SCALE + SOURCE_ORIGIN

static func build(world: Node3D) -> PackedVector3Array:
	var canyon := Node3D.new()
	canyon.name = "RedCanyon"
	world.add_child(canyon)
	_chunk(canyon, GROUND, "Ground")
	_chunk(canyon, CLIFFS, "Cliffs")
	_chunk(canyon, SCREE, "Scree")
	_chunk(canyon, HIVE, "MotherHive")
	return GUIDES.get_meta(&"nests")

static func _chunk(parent: Node3D, scene: PackedScene, title: String) -> void:
	var chunk := scene.instantiate() as Node3D
	chunk.name = title
	parent.add_child(chunk)
	for node in chunk.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		_apply_authored_colors(mesh.mesh)
		# The low-resolution occlusion buffer can reject distant silhouettes
		# at grazing angles. Keep normal frustum and LOD tests on the skyline.
		var bounds := mesh.global_transform * mesh.get_aabb()
		mesh.ignore_occlusion_culling = title == "Scree" or bounds.end.z >= 500.0
		if title != "Cliffs":
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if title == "Ground":
			_contact(mesh, false, &"sand")
		elif title == "Cliffs":
			_contact(mesh, true, &"stone")
		elif title == "MotherHive" and String(mesh.name).begins_with("Cave_"):
			_contact(mesh, true, &"stone")

static func _apply_authored_colors(mesh: ArrayMesh) -> void:
	for surface in range(mesh.get_surface_count()):
		if (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) == 0:
			continue
		var material := mesh.surface_get_material(surface) as StandardMaterial3D
		if material != null:
			material.vertex_color_use_as_albedo = true

static func _contact(instance: MeshInstance3D, obstacle: bool, surface: StringName) -> void:
	var mesh := instance.mesh
	if not _collision_cache.has(mesh):
		var concave := mesh.create_trimesh_shape()
		concave.backface_collision = true
		_collision_cache[mesh] = concave
	var body := StaticBody3D.new()
	body.name = "Contact_%s" % instance.name
	body.collision_layer = AsterArt.SOLID
	body.collision_mask = 0
	body.set_meta(AsterArt.FOOTSTEP_SURFACE, surface)
	if obstacle:
		body.collision_layer |= AsterArt.SPAWN_SCREEN
		body.set_meta(&"assault_rock", true)
	var shape := CollisionShape3D.new()
	shape.shape = _collision_cache[mesh]
	body.add_child(shape)
	instance.get_parent().add_child(body)
	body.transform = instance.transform

static func ground_size() -> int:
	return _ground_guides.size() / 2

static func route(index: int, variation := 0) -> PackedVector3Array:
	return _ground_guides[index * 2 + variation].duplicate()

static func heavy_route() -> PackedVector3Array:
	var guide: PackedVector3Array = GUIDES.get_meta(&"heavy")
	return guide.duplicate()

static func height(x: float, z: float, fallback := -.10) -> float:
	var coordinate := Vector2(x, z)
	if z < _far.start.y:
		return _near.sample(coordinate, fallback)
	return _far.sample(coordinate, fallback)
