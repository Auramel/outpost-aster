class_name AsterCanyonFortress
extends RefCounted

# Visual sections and collision surfaces are baked in world metres.
const Finish := preload("res://scripts/fortress_finish.gd")
const AUTHORED_STATIC := preload("res://assets/art/models/red_canyon/fortress_static.glb")
const AUTHORED_SECTIONS := preload("res://assets/art/models/red_canyon/fortress_sections.glb")
const AUTHORED_COLLISION := preload("res://assets/art/models/red_canyon/fortress_collision.glb")
const DEFENSE_POSTS := preload("res://assets/art/models/red_canyon/defense_posts.glb")
const R5_VISUAL := preload("res://assets/art/models/red_canyon/fortress_r5.glb")
const R5_COLLISION := preload("res://assets/art/models/red_canyon/fortress_r5_collision.glb")

const THRESHER_HEADINGS := [-.13354, .06590, -.46365, .57095, -.06937, -.13540]
const THRESHER_BAYS := [2, 5, 1, 6, 3, 4]
const FORTRESS_STAIR_FLIGHTS := [
	[Vector3(-33.30, 4.70, 28.42), Vector3(-33.30, 13.484, 13.92)],
	[Vector3(25.80, 4.70, 32.48), Vector3(25.80, 10.184, 23.20)],
]
# Center points and tangent angles from the authored terrace profiles. Front
# coordinates follow the rake at an attacker's height instead of the crest.
const MAIN_BAY_CONTACTS := {
	1: Vector3(-60.0, 0, 18.18), 2: Vector3(-41.5, 0, 22.76),
	3: Vector3(-22.0, 0, 21.76), 5: Vector3(10.0, 0, 26.65),
	6: Vector3(36.5, 0, 28.58), 7: Vector3(54.0, 0, 19.25),
}
# Foundation plan viewed from above. Scene geometry remains routed in authored units.
const OUTWORK_OUTLINE := [
	Vector2(-82, 9.5), Vector2(-46.8, 27.1), Vector2(-30.2, 29.33), Vector2(-14.08, 30.45),
	Vector2(-8, 13.80), Vector2(-1.92, 30.65), Vector2(19, 33.5), Vector2(44, 31.85), Vector2(83, 6.8),
]
const MAIN_BAY_HEADINGS := {1: -.63, 2: -.055, 3: -.24, 5: -.30, 6: .23, 7: .65}
# East edge of each main bay in the source plan (canyon_segments.py).
# The middle gap between the wings contains the two-stage gate.
const MAIN_BAY_EDGES := [-53.0, -30.0, -17.0, 1.0, 21.0, 49.0, 70.0]

static var _mesh_cache: Dictionary[PackedScene, Dictionary] = {}
static var _physical_cache: Dictionary[String, ConcavePolygonShape3D] = {}


static func build(world: Node3D) -> void:
	var fortress := AUTHORED_STATIC.instantiate() as Node3D
	fortress.name = "RedCanyonFortress"
	world.add_child(fortress)
	var revision := R5_VISUAL.instantiate() as Node3D
	revision.name = "R5"
	fortress.add_child(revision)
	for part: MeshInstance3D in fortress.find_children("*", "MeshInstance3D", true, false):
		Finish.apply(part)
	for light: Light3D in fortress.find_children("*", "Light3D", true, false):
		light.light_energy *= 1.8
		AsterDaylight.fixture(light)


static func west_crown_source_height(height: float) -> float:
	return 23.70 + (height - 23.70) * 0.50


static func behind_inner_wall(at: Vector3) -> bool:
	var local := (at - AsterRedCanyon.SOURCE_ORIGIN) / AsterRedCanyon.SOURCE_SCALE
	for index in MAIN_BAY_EDGES.size():
		if local.x > MAIN_BAY_EDGES[index]:
			continue
		var bay := index + 1
		if bay == 4:
			return at.z < AsterTerrain.FRONT_Z
		var centre: Vector3 = MAIN_BAY_CONTACTS[bay]
		return local.z < centre.z - (local.x - centre.x) * tan(MAIN_BAY_HEADINGS[bay])
	return false


static func perimeter_depth(world_x: float) -> float:
	var x := (world_x - AsterRedCanyon.SOURCE_ORIGIN.x) / AsterRedCanyon.SOURCE_SCALE
	for index in range(1, OUTWORK_OUTLINE.size()):
		var end: Vector2 = OUTWORK_OUTLINE[index]
		if x <= end.x:
			var start: Vector2 = OUTWORK_OUTLINE[index - 1]
			var z := lerpf(start.y, end.y, clampf(inverse_lerp(start.x, end.x, x), 0.0, 1.0))
			return AsterRedCanyon.authored(Vector3(0, 0, z + 8.29)).z
	return AsterRedCanyon.authored(Vector3(0, 0, OUTWORK_OUTLINE.back().y + 8.29)).z


static func add_post(parent: Node3D, key: String, at: Vector3) -> MeshInstance3D:
	var post := _attach(parent, DEFENSE_POSTS, key)
	post.global_position = at
	Finish.apply(post)
	return post


static func add_section(parent: Node3D, key: String) -> MeshInstance3D:
	var mesh := _attach(parent, AUTHORED_SECTIONS, key)
	mesh.global_transform = Transform3D.IDENTITY
	Finish.apply(mesh)
	return mesh


static func add_collision(parent: Node3D, key: String, surface: StringName, target = null) -> StaticBody3D:
	return _add_collision(parent, AUTHORED_COLLISION, key, key + "Collision", surface, target)


static func add_r5_collision(parent: Node3D, key: String, surface: StringName, target = null) -> StaticBody3D:
	return _add_collision(parent, R5_COLLISION, key, key, surface, target)


static func _add_collision(parent: Node3D, source: PackedScene, key: String, body_name: String,
		surface: StringName, target: Node) -> StaticBody3D:
	if not _physical_cache.has(key):
		var mesh := _attach(parent, source, key)
		var faces := mesh.mesh.get_faces()
		mesh.free()
		var hull := ConcavePolygonShape3D.new()
		hull.set_faces(faces)
		hull.backface_collision = true
		_physical_cache[key] = hull
	var body := StaticBody3D.new()
	body.name = body_name
	body.collision_layer = AsterArt.SOLID
	body.collision_mask = 0
	body.set_meta(AsterArt.FOOTSTEP_SURFACE, surface)
	if target != null:
		body.set_meta(&"target", target)
	var shape := CollisionShape3D.new()
	shape.shape = _physical_cache[key]
	body.add_child(shape)
	parent.add_child(body)
	body.global_transform = Transform3D.IDENTITY
	return body


static func _attach(parent: Node3D, source: PackedScene, key: String) -> MeshInstance3D:
	if not _mesh_cache.has(source):
		var reference := source.instantiate()
		var meshes := {}
		for child in reference.get_children():
			if child is MeshInstance3D:
				meshes[String(child.name)] = child.mesh
		reference.free()
		_mesh_cache[source] = meshes
	var mesh := _mesh_cache[source].get(key) as Mesh
	assert(mesh != null, "Missing Red Canyon mesh: " + key)
	var part := MeshInstance3D.new()
	part.name = key
	part.mesh = mesh
	parent.add_child(part)
	return part
