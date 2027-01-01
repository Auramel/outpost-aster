class_name AsterRedCanyon
extends RefCounted

const SOURCE_SCALE := 0.52
const SOURCE_ORIGIN := Vector3(4.16, 0.0, 4.096)
const CAVE_THROAT_DEPTH := 26.0
const SAND_STEP := &"r6_sand_step"
const GROUND := preload("res://assets/art/models/red_canyon/authored_ground.glb")
const CLIFFS := preload("res://assets/art/models/red_canyon/authored_cliffs.glb")
const SCREE := preload("res://assets/art/models/red_canyon/authored_scree.glb")
const SHALE := preload("res://assets/art/models/red_canyon/shale.glb")
const RELIEF := preload("res://scripts/canyon_surface.gdshader")
const STRATA := preload("res://assets/art/models/red_canyon/surfaces/strata.png")
const WADI := preload("res://assets/art/models/red_canyon/surfaces/wadi.png")
const HIVE := preload("res://assets/art/models/red_canyon/authored_hive.glb")
const SURVEY := preload("res://assets/art/models/red_canyon/authored_height.tres")
const GUIDES := preload("res://assets/art/models/red_canyon/authored_routes.tres")

static var _dune := _deposit(WADI, 3.2)
static var _stone := _deposit(STRATA, 6.7)
static var _shale := _deposit(STRATA, 1.15)
static var _near := GroundSurvey.new("near")
static var _far := GroundSurvey.new("far")
static var _ground_guides: Array = GUIDES.get_meta(&"ground")
static var _collision_cache: Dictionary[Mesh, Shape3D] = {}

class GroundSurvey extends AsterGroundSurvey:
	var start: Vector2
	var step: float
	var size: Vector2i

	func _init(key: String) -> void:
		start = SURVEY.get_meta(key + "_start")
		step = SURVEY.get_meta(key + "_step")
		size = SURVEY.get_meta(key + "_size")
		setup(start, step, size, SURVEY.get_meta(key + "_height"), SURVEY.get_meta(key + "_diagonal"))

# Shared by the walkers of this map on the physics thread. Only the authored
# Wadi and salt pan may be ignored by the clearance box. The support test uses
# the body's actual capsule and the complete collision mask against Jolt.
class SandStep:
	const MASK := AsterArt.SOLID | AsterArt.TANK
	# Radius, total height, centre Y and signed centre Z. A nonzero Z
	# identifies the longitudinal capsules of the ram and both tanks.
	const STANDARD := Vector4(.52, 1.13, .58, 0.)
	const LIFT := .12
	const DOWN := Vector3.DOWN * (2.0 * LIFT)
	const MIN_UP := .85
	const WADI_WALK_END := 220.0
	const MARCH_STEP := .18

	var faces := PackedVector3Array()
	var _clearance := PhysicsShapeQueryParameters3D.new()
	var _special_clearance: Dictionary[Vector4, PhysicsShapeQueryParameters3D] = {}
	var _sand: Dictionary[RID, bool] = {}
	var _contact := KinematicCollision3D.new()
	var point: Vector3
	var normal: Vector3

	func _init(terrain: Array[RID]) -> void:
		for rid in terrain:
			_sand[rid] = true
		# Radius .52, half height .565. The standard step reaches .10 m
		# from the centre. The longer march sweep is centred at halfway,
		# so both endpoints are within .09 m. Include the vertical sweep.
		var box := BoxShape3D.new()
		box.size = Vector3(1.34, 1.58, 1.34)
		_clearance.shape = box
		_clearance.collision_mask = MASK
		_clearance.exclude = terrain

	# The batch checks the entire capsule against the two sand meshes.
	# Everything else (including rebuilt walls and moving tanks) stays live.
	func clear_step(body: CharacterBody3D, at: Vector3, point_after: Vector3, capsule := STANDARD) -> bool:
		var query := _clearance
		if capsule != STANDARD:
			query = _special_clearance.get(capsule)
			if query == null:
				# Enclose every yaw about the body origin, including the offset
				# nose, and use the same sweep allowance as the standard box.
				var reach := capsule.y * .5 + absf(capsule.w) if capsule.w != 0. else capsule.x
				var half_height := capsule.x if capsule.w != 0. else capsule.y * .5
				var box := BoxShape3D.new()
				box.size = Vector3(reach + .15, half_height + .225, reach + .15) * 2.
				query = PhysicsShapeQueryParameters3D.new()
				query.shape = box
				_special_clearance[capsule] = query
			query.collision_mask = body.collision_mask
			if body.collision_layer & body.collision_mask:
				var skip := _clearance.exclude.duplicate()
				skip.append(body.get_rid())
				query.exclude = skip
			else:
				query.exclude = _clearance.exclude
		query.transform = Transform3D(Basis.IDENTITY, (at + point_after) * .5 + Vector3.UP * capsule.z)
		return body.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

	func support(body: CharacterBody3D, at: Vector3, motion: Vector3, up: Vector3) -> bool:
		var marching := at.z > WADI_WALK_END
		if up.y < MIN_UP or motion.length_squared() > (MARCH_STEP * MARCH_STEP if marching else .01):
			return false
		# The uphill slide stays in the vertical plane of travel. Descents
		# retain their horizontal displacement and snap to the ground.
		if motion.dot(up) < 0.0:
			motion = Vector3.UP.cross(motion).cross(up).normalized() * motion.slide(up).length()
			motion.y = 0.0
		var center := at + Vector3.UP * .58
		if marching:
			center += motion * .5
		_clearance.transform = Transform3D(Basis.IDENTITY, center)
		if not body.get_world_3d().direct_space_state.intersect_shape(_clearance, 1).is_empty():
			return false
		var from := body.global_transform
		from.origin = at + motion + Vector3.UP * LIFT
		if not body.test_move(from, DOWN, _contact, body.safe_margin):
			return false
		normal = _contact.get_normal()
		if not _sand.has(_contact.get_collider_rid()) or normal.y < MIN_UP or normal.dot(up) < .995:
			return false
		# At creases or a recovery from an initial overlap let the normal
		# solver resolve the whole step, starting at the unchanged position.
		var travel := _contact.get_travel()
		point = from.origin + travel
		return absf(travel.x) < .00001 and absf(travel.z) < .00001 and absf(point.y - at.y) < .075 \
			and absf((point - at).dot(up)) < .005

static func authored(point: Vector3) -> Vector3:
	return point * SOURCE_SCALE + SOURCE_ORIGIN

static func build(world: Node3D) -> PackedVector3Array:
	var canyon := Node3D.new()
	canyon.name = "RedCanyon"
	world.add_child(canyon)
	var sand: Array[RID] = []
	var faces := PackedVector3Array()
	_chunk(canyon, GROUND, "Ground", sand, faces)
	if not sand.is_empty():
		var step := SandStep.new(sand)
		step.faces = faces
		world.set_meta(SAND_STEP, step)
	_chunk(canyon, CLIFFS, "Cliffs")
	_chunk(canyon, SCREE, "Scree")
	_chunk(canyon, SHALE, "Shale")
	_chunk(canyon, HIVE, "MotherHive")
	return GUIDES.get_meta(&"nests")

static func _chunk(parent: Node3D, scene: PackedScene, title: String, sand: Array[RID] = [], faces := PackedVector3Array()) -> void:
	var chunk := scene.instantiate() as Node3D
	chunk.name = title
	parent.add_child(chunk)
	for node in chunk.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		# The west courtyard now carries the eighth AA tower on its original tiled deck.
		if title == "Cliffs" and mesh.name == &"Rock • Fore arête":
			mesh.free()
			continue
		_apply_authored_colors(mesh, title)
		# The low-resolution occlusion buffer can reject distant silhouettes
		# at grazing angles. Keep normal frustum and LOD tests on the skyline.
		var bounds := mesh.global_transform * mesh.get_aabb()
		mesh.ignore_occlusion_culling = title == "Scree" or title == "Shale" or bounds.end.z >= 500.0
		if title != "Cliffs":
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if title == "Ground":
			var ground := _contact(mesh, false, &"sand")
			var surface := String(mesh.name)
			if surface.begins_with("Sand • Wadi") or surface.begins_with("Sand • Salt pan and distant ridge"):
				sand.append(ground.get_rid())
				var collision := ground.get_child(0) as CollisionShape3D
				var shape := collision.shape as ConcavePolygonShape3D
				faces.append_array(collision.global_transform * shape.get_faces())
		elif title == "Cliffs":
			_contact(mesh, true, &"stone")
		elif title == "MotherHive":
			if String(mesh.name).begins_with("Cave_"):
				_contact(mesh, true, &"stone")
			else:
				# The visible hive shell hides the launch shafts. It must not
				# block flight, movement, cave validation or weapon traces.
				var screen := _contact(mesh, false, &"stone")
				screen.collision_layer = AsterArt.HIVE_SCREEN

static func _deposit(map: Texture2D, span: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = RELIEF
	mat.set_shader_parameter(&"deposit", map)
	mat.set_shader_parameter(&"bedrock", map == STRATA)
	mat.set_shader_parameter(&"span", span)
	return mat

static func _apply_authored_colors(instance: MeshInstance3D, title: String) -> void:
	var mesh := instance.mesh
	for surface in range(mesh.get_surface_count()):
		if (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) == 0:
			continue
		var material := mesh.surface_get_material(surface) as StandardMaterial3D
		if material != null:
			material.vertex_color_use_as_albedo = true
			var label := material.resource_name
			if title == "Ground" and label.begins_with("Dune face"):
				instance.set_surface_override_material(surface, _dune)
			elif title == "Cliffs" or (title == "Scree" and label.begins_with("Sandstone")):
				instance.set_surface_override_material(surface, _stone)
			elif title == "Shale" or (title == "Scree" and label.ends_with("weathered shale")):
				instance.set_surface_override_material(surface, _shale)

static func _contact(instance: MeshInstance3D, obstacle: bool, surface: StringName) -> StaticBody3D:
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
	return body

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
