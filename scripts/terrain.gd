class_name AsterTerrain
extends RefCounted

const FRONT_Z := 12.0
const OUTWORK_Z := FRONT_Z + AsterStructure.WALL_DEPTH - .035
const OUTWORK_BREACH_Z := FRONT_Z + 1.40
const MAIN_WALL_APPROACH := FRONT_Z + 1.02
const OUTWORK_APPROACH_Z := OUTWORK_Z + 2.1
const OUTWORK_BACK := OUTWORK_Z + AsterStructure.OUTER_FACE - AsterStructure.WALL_DEPTH
const FRONT_HALF_WIDTH := 14.0
const FRONT_APPROACH_Z := FRONT_Z + 2.10
const BUNKER_GATE := Vector3(0, 0, -13.65)
const ARENA_EDGE := 91.0
const FAR_EDGE := 195.0
const BASTION_X := 16.65
const BASTION_SPACING := 11.10
const BASTIONS_PER_SIDE := 3
const BASTION_Z := 16.25
const BASTION_DECK := 8.88
const FLANK_PASS_Z := BASTION_Z + 2.60
const FLANK_PASS_X := FRONT_HALF_WIDTH - 1.65
const FACADE_ROOF_CENTER_Z := -2.96
const FLANK_ROOF_HEIGHT := 11.08
const FLANK_BAY_SPACING := 6.45
const FLANK_BAY_COUNT := 5
const REAR_ROOF_HEIGHT := 13.74
const DRONE_STRIP := Vector3(0, REAR_ROOF_HEIGHT + .065, -15.48)
const AMMO_PAD_SCALE := Vector3(1.42, 1, 1.27)
const ENGINEER_STRIP := Vector3(0, REAR_ROOF_HEIGHT, -19.63)
const ENGINEER_PAD_SPACING := 1.72
const CAVE_SITES := [Vector2(-70, 148), Vector2(-51, 143), Vector2(-31, 154), Vector2(-11, 147),
	Vector2(11, 141), Vector2(31, 150), Vector2(51, 145), Vector2(70, 153),
	Vector2(-78, 122), Vector2(-29, 123), Vector2(25, 117), Vector2(76, 124)]
const CAVE_LANES := [-64.0, -37.7, -18.4, 0.55, 1.65, 20.75, 40.7, 62.9, -67.0, -37.7, 22.1, 66.0]
const CAVE_CROSSOVERS := {0: 9.0, 2: -14.0, 5: 9.0, 6: -5.0, 7: -5.0}
const NEST_SITES := [Vector2(-78, 172), Vector2(-62, 175), Vector2(-45, 171), Vector2(-28, 177),
	Vector2(-13, 173), Vector2(5, 169), Vector2(23, 175), Vector2(40, 170), Vector2(58, 175), Vector2(77, 176),
	Vector2(-86, 184), Vector2(-21, 186), Vector2(86, 184)]
const CAVE_PASSAGE := [Vector2(0, 0), Vector2(-0.25, 2.15), Vector2(0.68, 4.55), Vector2(3.24, 6.74), Vector2(6.23, 8.30), Vector2(7.45, 10.23)]
const SCREEN_Z := 53.8
const SCREEN_SITES := [
	Vector2(-47.3, 55.1), Vector2(-28.2, 52.4), Vector2(-8.6, 54.8),
	Vector2(10.8, 57.1), Vector2(30.7, 51.6), Vector2(50.3, 55.7),
]
const RIDGE_MODELS := [&"canyon_ridge", &"canyon_spur", &"canyon_cut"]
const APPROACH_SURFACE := preload("res://assets/art/canyon_approach.gdshader")
const CANYON_SURFACE_BOUNDS := AABB(Vector3(-78, -2, 14), Vector3(156, 16, 97))
const GROUND_STEP := 2.0
const GROUND_RADIUS := 117
const GROUND_TILE_STEPS := 39
const RAMP_START := 13.42
const RAMP_END := 3.85
const WALL_SUPPORT_HEIGHT := AsterStructure.WALL_HEIGHT - .16
const LANDING_EDGE := AsterStructure.WALL_DEPTH - AsterStructure.OUTER_FACE - 0.03

static var _ground_tiles: Array[ArrayMesh] = []
static var _ground_collision: ConcavePolygonShape3D
static var _approach_material: ShaderMaterial

class TurretMounts:
	var dragonflies := PackedVector3Array()
	var flank_dragonflies := PackedVector3Array()
	var bulbas := PackedVector3Array()

static func build(world: Node3D, mounts: TurretMounts) -> PackedVector3Array:
	_sand(world)
	_build_yard_deck(world)
	_build_fortifications(world, mounts)
	_build_night_lighting(world)
	_build_screening_ridges(world)
	_build_desert_dressing(world)
	_build_eroded_outcrops(world)
	_build_bastions(world)
	for index in range(CAVE_SITES.size()):
		_build_cave(world, index)
	_build_canyon_boundary(world)
	return _build_nests(world)

static func _build_canyon_boundary(world: Node3D) -> void:
	var bounds := Node3D.new()
	bounds.name = "CanyonBoundary"
	world.add_child(bounds)
	for side: float in [-1, 1]:
		var flank := Vector3(side * ARENA_EDGE, 0, -ARENA_EDGE)
		var outward := Vector3.RIGHT * side
		_cliff(bounds, flank, flank + Vector3.BACK * (ARENA_EDGE + FAR_EDGE + 2.0), outward, 209 + int(side), 16.0)
		AsterArt.collider(bounds, Vector3(0.5, 70, ARENA_EDGE + FAR_EDGE + 2.0), Vector3(side * ARENA_EDGE, 8, (FAR_EDGE - ARENA_EDGE) * 0.5), AsterArt.SOLID)
	for edge: float in [-ARENA_EDGE, FAR_EDGE]:
		var wall_z := edge + signf(edge) * 2.7
		var start := Vector3(-ARENA_EDGE - 1.0, 0, wall_z)
		_cliff(bounds, start, start + Vector3.RIGHT * (ARENA_EDGE * 2.0 + 2.0), Vector3.BACK * signf(edge), roundi(edge) + 304, 16.5)
		AsterArt.collider(bounds, Vector3(ARENA_EDGE * 2.0 + 2.0, 70, 0.5), Vector3(0, 8, edge), AsterArt.SOLID)

static func _build_yard_deck(world: Node3D) -> void:
	var deck := AsterModels.attach(world, &"yard_deck", Vector3(0, 0.018, -2.18))
	deck.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var surface := AsterArt.collider(world, Vector3(28, 0.14, 22.90), deck.position + Vector3.DOWN * 0.07, AsterArt.SOLID)
	surface.name = "SteelCourtyard"
	surface.set_meta(AsterArt.FOOTSTEP_SURFACE, &"metal")
	var ramp := Vector3(0, 0.006, 10.79)
	var size := Vector3(3.99, 0.018, 3.16)
	AsterArt.box(world, size, ramp, AsterArt.METAL).material_override = AsterModels.deck_finish()
	AsterArt.collider(world, size, ramp, AsterArt.SOLID).set_meta(AsterArt.FOOTSTEP_SURFACE, &"metal")

static func _height_profile(x: float, z: float) -> float:
	var apron := smoothstep(18.5, 34.0, z)
	var shoulder := smoothstep(12.7, 32.0, absf(x))
	var ground := 0.24 * sin(x * 0.32 + z * 0.23) + 0.128 * cos(z * 0.45 - x * 0.14)
	ground += 0.16 * sin(x * 0.71 - z * 0.313) * smoothstep(17.0, 24.0, absf(x))
	var terraces := 1.05 + 0.65 * sin(z * 0.176 + x * 0.077) + 0.29 * cos(x * 0.19 - z * 0.13)
	var ridge_center := -27.3 + 2.5 * sin(z * 0.139) if x < 0.0 else 29.0 + 3.1 * cos(z * 0.121)
	var ridge_width := 18.6 + 1.7 * sin(z * 0.123 - x * 0.048)
	var ridge_profile := 1.0 - smoothstep(2.75, ridge_width, absf(x - ridge_center))
	var ascent := smoothstep(24.0, 50.0, z) * (1.0 - smoothstep(60.0, 77.0, z))
	var ridge_height := (3.36 if x < 0.0 else 4.27) + sin(z * 0.27 + x * 0.13) * 0.67
	var channel := 2.5 + sin(z * 0.154) * 3.2 + cos(z * 0.29) * 1.34
	var wash := 0.76 * (1.0 - smoothstep(1.35, 5.5, absf(x - channel)))
	var foothills := smoothstep(69.0, 92.0, z) * (1.0 - smoothstep(116.0, 132.0, z))
	var swell := 1.7 + 1.06 * sin(x * 0.12 + z * 0.09) + 0.58 * cos(x * 0.25 - z * 0.121)
	var gullies := 0.45 * sin(x * 0.38 + z * 0.105) * sin(z * 0.33)
	return apron * (ground + shoulder * terraces - wash * smoothstep(23.0, 38.0, z)) + ridge_height * ascent * ridge_profile + foothills * (swell + gullies)

static func _build_desert_dressing(world: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 16014
	# Keep the existing foreground scatter after removing the old distant instances.
	rng.state = -4674097202128815178
	var dressing := Node3D.new()
	dressing.name = "CanyonDressing"
	world.add_child(dressing)

	var shale: Array[Transform3D] = []
	var rubble: Array[Transform3D] = []
	var scrub: Array[Transform3D] = []
	for field in range(99):
		var angle := rng.randf_range(-1.50, 1.50)
		var distance := rng.randf_range(8.4, 140.0)
		var center := Vector2(sin(angle) * distance, FRONT_Z + cos(angle) * distance * 0.89)
		for index in range(rng.randi_range(2, 6)):
			var point := center + Vector2(rng.randf_range(-2.7, 2.7), rng.randf_range(-2.3, 2.3))
			if point.y < 15.1 or (absf(point.x - 2.0) < 2.8 and point.y < 35.0):
				continue
			var size := rng.randf_range(0.13, 0.71) * (1.72 if index == 0 else 1.0)
			var at := Vector3(point.x, surface_height(point.x, point.y) - size * 0.04, point.y)
			shale.append(_scatter_transform(at, Vector3(size * 1.31, size * rng.randf_range(0.29, 0.59), size), rng.randf() * TAU))
		if field % 6 == 0 and absf(center.x) > 6.6:
			var at := Vector3(center.x, surface_height(center.x, center.y), center.y)
			scrub.append(_scatter_transform(at, Vector3.ONE * rng.randf_range(0.65, 1.19), rng.randf() * TAU))
	for side in [-1.0, 1.0]:
		for index in range(14):
			var x: float = side * (23.5 + 4.18 * sin(index * 0.73) + rng.randf_range(-1.3, 1.3))
			var z := 26.7 + index * 1.64 + rng.randf_range(-0.85, 0.85)
			var ground := surface_height(x, z)
			rubble.append(_scatter_transform(Vector3(x, ground - 0.22, z),
				Vector3(rng.randf_range(0.9, 2.25), rng.randf_range(0.27, 0.53), rng.randf_range(0.67, 1.5)),
				rng.randf() * TAU))
	AsterModels.scatter(dressing, &"stone_2", rubble)
	AsterModels.scatter(dressing, &"stone_3", shale)
	AsterModels.scatter(dressing, &"scrub", scrub)

static func _build_eroded_outcrops(world: Node3D) -> void:
	var outcrops := Node3D.new()
	outcrops.name = "ErodedOutcrops"
	world.add_child(outcrops)
	var scrub: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 26371
	var sites := [Vector2(-21, 26), Vector2(-26, 35), Vector2(28, 32), Vector2(47, 69), Vector2(-49, 83),
		Vector2(13, 85), Vector2(34, 98), Vector2(-27, 105), Vector2(52, 118), Vector2(-84, 117), Vector2(2, 124)]
	for rock_index in range(sites.size()):
		var position: Vector2 = sites[rock_index]
		var at := Vector3(position.x, surface_height(position.x, position.y) - 0.24, position.y)
		var size := Vector3(rng.randf_range(1.55, 3.3), rng.randf_range(0.83, 1.53), rng.randf_range(1.34, 2.23))
		var yaw := rng.randf_range(-PI, PI)
		var rock: MeshInstance3D
		match rock_index:
			0:
				rock = _scanned_rock(outcrops, &"approach_boulder", at, Vector3(6.2, 5.5, 8.5), 1.32)
			2:
				rock = _scanned_rock(outcrops, &"approach_boulder", at, Vector3(7.5, 6.3, 5.7), -0.34)
			_:
				rock = AsterModels.attach(outcrops, RIDGE_MODELS[rock_index % RIDGE_MODELS.size()], at,
					Vector3(size.x * 0.23, size.y * 0.53, size.z * 0.33), false)
				rock.rotation.y = yaw
		_rock_collision(rock, AsterArt.SOLID | AsterArt.SPAWN_SCREEN)
		for step in range(3):
			var x := at.x + rng.randf_range(-3.4, 3.4)
			var z := at.z - rng.randf_range(2.8, 5.5)
			scrub.append(_scatter_transform(Vector3(x, surface_height(x, z), z), Vector3.ONE * rng.randf_range(0.8, 1.66), rng.randf() * TAU))
	AsterModels.scatter(world, &"scrub", scrub)

static func _scanned_rock(parent: Node3D, model: StringName, foot: Vector3, size: Vector3, yaw: float) -> MeshInstance3D:
	var rock := AsterModels.attach(parent, model, foot)
	var bounds := rock.get_aabb()
	rock.rotation.y = yaw
	rock.scale = size / bounds.size
	rock.position = foot - rock.basis * Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
	rock.position.y -= 0.52
	var stone := rock.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
	stone.albedo_color = Color(1.12, 1.04, 0.91) if model == &"approach_boulder" else Color(1.13, 1.00, 0.88)
	stone.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	rock.material_override = stone
	return rock

static func _scatter_transform(at: Vector3, size: Vector3, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw).scaled_local(size), at)

static func _build_screening_ridges(world: Node3D) -> void:
	var ridge := Node3D.new()
	ridge.name = "ScreeningRidges"
	world.add_child(ridge)
	var talus: Array[Transform3D] = []
	for index in range(SCREEN_SITES.size()):
		var site: Vector2 = SCREEN_SITES[index]
		var rock_floor := surface_height(site.x, site.y)
		for edge: Vector2 in [Vector2(-5.8, 0), Vector2(5.8, 0), Vector2(-3.5, -3.1), Vector2(3.5, 3.1)]:
			rock_floor = minf(rock_floor, surface_height(site.x + edge.x, site.y + edge.y))
		var center := Vector3(site.x, rock_floor - 0.47, site.y)
		var rock: MeshInstance3D
		match index:
			0:
				rock = _scanned_rock(ridge, &"flank_ledge", center + Vector3.LEFT * 1.5, Vector3(15.7, 9.6, 8.9), PI + .12)
			1:
				rock = _scanned_rock(ridge, &"scan_rock", center, Vector3(13.9, 6.8, 7.9), .59)
			4:
				rock = _scanned_rock(ridge, &"scan_rock", center, Vector3(15.9, 6.9, 8.1), PI - .58)
			5:
				rock = _scanned_rock(ridge, &"flank_ledge", center + Vector3.RIGHT * 1.4, Vector3(17.0, 8.3, 8.5), -.27)
			_:
				var profile := &"canyon_cut" if index == 2 else &"canyon_spur"
				rock = AsterModels.attach(ridge, profile, center, Vector3(1.0, .62 if index == 2 else .64, 1.0))
				rock.rotation.y = PI
		rock.lod_bias = 0.72
		_rock_collision(rock, AsterArt.SOLID | AsterArt.SPAWN_SCREEN)
		for step in range(4):
			var x := center.x + (-1.0 if index % 2 else 1.0) * (2.42 + step * 1.07)
			var z := center.z - 2.71 - step * 0.76
			talus.append(_scatter_transform(Vector3(x, surface_height(x, z) - 0.11, z),
				Vector3(2.32 - step * 0.33, 1.12 - step * 0.19, 1.21), index + step * 0.79))
	AsterModels.scatter(ridge, &"stone_1", talus)

static func _rock_collision(rock: MeshInstance3D, layers: int, surface := &"sand") -> StaticBody3D:
	var solid := StaticBody3D.new()
	solid.set_meta(AsterArt.FOOTSTEP_SURFACE, surface)
	solid.collision_layer = layers
	solid.collision_mask = 0
	solid.position = rock.position
	solid.rotation = rock.rotation
	var faces := rock.mesh.get_faces()
	for vertex in range(faces.size()):
		faces[vertex] *= rock.scale
	var hull := ConcavePolygonShape3D.new()
	hull.set_faces(faces)
	hull.backface_collision = true
	var shape := CollisionShape3D.new()
	shape.shape = hull
	solid.add_child(shape)
	rock.get_parent().add_child(solid)
	return solid

static func bastion_anchors() -> PackedVector3Array:
	var anchors := PackedVector3Array()
	for index in range(BASTIONS_PER_SIDE):
		for side: float in [-1, 1]:
			anchors.append(Vector3(side * (BASTION_X + index * BASTION_SPACING), 0.0, BASTION_Z))
	return anchors

static func front_waypoint(from: Vector3, goal: Vector3, lane_offset: float, pass_line := FLANK_PASS_Z) -> Vector3:
	if absf(from.x) <= FLANK_PASS_X + 0.22 or from.z < FRONT_Z - 0.45 or absf(goal.x) > FLANK_PASS_X + 0.01:
		return goal
	var pass_z := pass_line + lane_offset
	if goal.z >= pass_z:
		return goal
	# Walk out from between the bastions before moving toward the center.
	if from.z < pass_z - 0.23:
		return Vector3(from.x, from.y, pass_z)
	return Vector3(signf(from.x) * FLANK_PASS_X, from.y, clampf(from.z, pass_z, pass_z + 1.4))

static func _build_bastions(world: Node3D) -> void:
	var approach := Node3D.new()
	approach.name = "FortressBastions"
	world.add_child(approach)
	for anchor in bastion_anchors():
		var side := signf(anchor.x)
		var shoulder := AsterModels.attach(approach, &"canyon_bastion", anchor, Vector3(1.10, 1, 1.14))
		shoulder.rotation.y = side * -0.075
		_rock_collision(shoulder, AsterArt.SOLID, &"concrete").set_meta(&"assault_rock", true)
		# Close the shallow recess where the rear of the buttress meets the façade.
		# The clear space between neighboring bastions stays wide enough to turn.
		var infill := Vector3(6.05, 2.8, 2.82)
		var abutment := Vector3(anchor.x, 1.39, FRONT_Z + 1.74)
		AsterArt.box(approach, infill, abutment, AsterArt.CONCRETE).material_override = AsterModels.deck_finish()
		AsterArt.collider(approach, infill, abutment, AsterArt.SOLID).set_meta(&"assault_rock", true)
		var outward := shoulder.basis.z.normalized()
		var foot := shoulder.transform * Vector3(0, 6.75, 0.16)
		var mount := _wall_surface([shoulder], foot, outward, 4.0)
		floodlight(approach, mount, outward, Vector3(anchor.x - side * 8.65, 0, 35.0), 7.8, 45.0, 37.0, 1.12)
	for side: float in [-1, 1]:
		var joint := Vector3(side * (FRONT_HALF_WIDTH + 0.60), 1.52, FRONT_Z + 0.25)
		var seam := Vector3(1.31, 3.03, 1.18)
		AsterArt.box(approach, seam, joint, AsterArt.METAL).material_override = AsterModels.deck_finish()
		AsterArt.collider(approach, seam, joint, AsterArt.SOLID).set_meta(AsterArt.FOOTSTEP_SURFACE, &"metal")

static func _build_facade_balconies(walls: Node3D, facades: Array[MeshInstance3D]) -> void:
	_balcony(walls, facades, Vector3(-11.55, 7.24, -12.05), 0.0, 3.72)
	_balcony(walls, facades, Vector3(11.55, 7.24, -12.05), 0.0, 3.72)

static func _balcony(world: Node3D, facades: Array[MeshInstance3D], at: Vector3, yaw: float, width: float) -> void:
	var balcony := Node3D.new()
	balcony.name = "ServiceBalcony"
	balcony.position = at
	balcony.rotation.y = yaw
	world.add_child(balcony)
	AsterArt.box(balcony, Vector3(width, 0.26, 2.05), Vector3(0, 0, 0.52), AsterArt.METAL).material_override = AsterModels.deck_finish()
	AsterArt.collider(balcony, Vector3(width, 0.26, 2.05), Vector3(0, 0, 0.52), AsterArt.SOLID).set_meta(AsterArt.FOOTSTEP_SURFACE, &"metal")
	AsterArt.box(balcony, Vector3(width - 0.16, 1.88, 0.64), Vector3(0, 0.88, -0.31), AsterArt.METAL).material_override = AsterModels.deck_finish()
	AsterArt.box(balcony, Vector3(0.90, 1.47, 0.13), Vector3(-width * 0.22, 0.74, 0.03), AsterArt.DARK)
	AsterArt.box(balcony, Vector3(0.10, 0.10, 0.04), Vector3(-width * 0.22 + 0.30, 0.74, 0.11), AsterArt.AMBER, true)
	AsterArt.box(balcony, Vector3(width, 0.075, 0.075), Vector3(0, 0.99, 1.51), AsterArt.PALE)
	AsterArt.box(balcony, Vector3(width, 0.044, 0.044), Vector3(0, 0.54, 1.51), AsterArt.METAL)
	for x: float in [-width * 0.48, 0.0, width * 0.48]:
		AsterArt.box(balcony, Vector3(0.074, 0.88, 0.074), Vector3(x, 0.56, 1.51), AsterArt.METAL)
	for x: float in [-width * 0.34, width * 0.34]:
		var outward := balcony.basis.z
		var foot := _wall_surface(facades, balcony.transform * Vector3(x, -1.55, 0), outward)
		var mount := AsterModels.attach(world, &"wall_mount", foot, Vector3(0.70, 0.76, 0.65))
		mount.rotation.y = yaw
		var end := balcony.transform * Vector3(x, -0.22, 1.37)
		var start := foot + outward * 0.18
		var brace := AsterArt.box(world, Vector3(0.26, 0.27, start.distance_to(end) + 0.10), (start + end) * 0.5, AsterArt.METAL)
		brace.material_override = AsterModels.deck_finish()
		brace.basis = Basis.looking_at(end - start, Vector3.UP)
		AsterArt.box(balcony, Vector3(0.44, 0.16, 0.54), Vector3(x, -0.17, 1.15), AsterArt.DARK).material_override = AsterModels.deck_finish()
	for x: float in [-width * 0.48, width * 0.48]:
		AsterArt.box(balcony, Vector3(0.075, 0.075, 1.52), Vector3(x, 0.99, 0.76), AsterArt.PALE)
	var outward := balcony.basis.z
	var foot := _wall_surface(facades, balcony.transform * Vector3(width * 0.16, -0.59, 0), outward)
	floodlight(world, foot, outward, balcony.transform * Vector3(width * 0.44, -9.4, 8.0), 4.1, 23.0, 38.0, 0.94)

static func _wall_surface(meshes: Array[MeshInstance3D], at: Vector3, outward: Vector3, range_in := 2.5) -> Vector3:
	var nearest := at
	var distance := -INF
	for mesh in meshes:
		var inverse := mesh.transform.affine_inverse()
		var start := inverse * (at + outward * range_in)
		var end := inverse * (at - outward * range_in)
		if not mesh.get_aabb().intersects_segment(start, end):
			continue
		var faces := mesh.mesh.get_faces()
		for vertex in range(0, faces.size(), 3):
			var hit: Variant = Geometry3D.segment_intersects_triangle(start, end, faces[vertex], faces[vertex + 1], faces[vertex + 2])
			if hit != null:
				var local: Vector3 = mesh.transform * hit
				var offset := (local - at).dot(outward)
				if offset > distance:
					distance = offset
					nearest = local
	return nearest

static func floodlight(parent: Node3D, at: Vector3, outward: Vector3, target: Vector3, energy: float, reach := 26.0, angle := 32.0, size := 1.0) -> void:
	var mount := AsterModels.attach(parent, &"wall_mount", at - outward * (0.075 * size), Vector3.ONE * size)
	mount.name = "SearchlightWallMount"
	mount.rotation.y = atan2(outward.x, outward.z)
	var lamp := Node3D.new()
	lamp.name = "Floodlight"
	lamp.position = at + outward * (0.44 * size)
	parent.add_child(lamp)
	lamp.look_at(parent.to_global(target))
	AsterModels.attach(lamp, &"wall_searchlight", Vector3.ZERO, Vector3.ONE * size)
	var glass := AsterArt.box(lamp, Vector3(0.91, 0.44, 0.022) * size, Vector3.FORWARD * (0.316 * size), Color("#e2f5ff"), true)
	_fixture_beam(lamp, glass, 0.36 * size, energy, reach, angle)

static func headlight(parent: Node3D, at: Vector3, target: Vector3, energy: float, reach: float,
		angle: float, size: float, show_housing := true) -> void:
	var lamp := Node3D.new()
	lamp.position = at
	parent.add_child(lamp)
	lamp.look_at(parent.to_global(target))
	var glass: MeshInstance3D
	if show_housing:
		AsterArt.box(lamp, Vector3(0.77, 0.46, 0.32) * size, Vector3.ZERO, AsterArt.DARK).material_override = AsterModels.deck_finish()
		glass = AsterArt.box(lamp, Vector3(0.67, 0.34, 0.04) * size, Vector3.FORWARD * (0.166 * size), Color("#e2f5ff"), true)
	_fixture_beam(lamp, glass, 0.22 * size, energy, reach, angle)

static func _fixture_beam(lamp: Node3D, glass: MeshInstance3D, offset: float, energy: float, reach: float, angle: float) -> void:
	var beam := SpotLight3D.new()
	beam.position.z = -offset
	beam.light_color = Color("#cce8ff")
	beam.light_energy = energy
	beam.spot_range = reach
	beam.spot_angle = angle
	beam.shadow_enabled = reach >= 20.0
	beam.shadow_bias = 0.07
	lamp.add_child(beam)
	AsterDaylight.fixture(beam, glass)

static func task_light(parent: Node3D, at: Vector3, width: float, reach: float, energy: float, warm := false) -> void:
	AsterArt.box(parent, Vector3(width + .12, .13, .25), at + Vector3.UP * .09, AsterArt.DARK)
	var lens := AsterArt.box(parent, Vector3(width, .039, .17), at, AsterArt.PALE, true)
	var lamp := OmniLight3D.new()
	lamp.position = at + Vector3.DOWN * .11
	lamp.light_color = Color("#ffe3b9") if warm else Color("#d4ebff")
	lamp.light_energy = energy
	lamp.omni_range = reach
	parent.add_child(lamp)
	AsterDaylight.fixture(lamp, lens)

static func _mount_task_light(parent: Node3D, foot: Vector3, outward: Vector3) -> void:
	var holder := Node3D.new()
	holder.position = foot
	holder.rotation.y = atan2(outward.x, outward.z)
	parent.add_child(holder)
	AsterModels.attach(holder, &"wall_mount", Vector3(0, .09, -.035), Vector3(1.10, .45, .70))
	task_light(holder, Vector3(0, -.025, .27), 1.03, 7.9, 2.1, true)

static func _build_night_lighting(world: Node3D) -> void:
	var fixtures := Node3D.new()
	fixtures.name = "BaseServiceLighting"
	world.add_child(fixtures)
	for side in [-1.0, 1.0]:
		for x in [3.9, 8.0, 11.65]:
			var at := Vector3(side * x, AsterStructure.WALL_HEIGHT + .24, 9.18)
			var post := AsterArt.box(fixtures, Vector3(.18, .58, .21), at + Vector3.UP * .045, AsterArt.DARK)
			post.material_override = AsterModels.deck_finish()
			headlight(fixtures, at + Vector3.UP * .32, at + Vector3(0, -.29, 1.62), 3.3, 3.5, 50.0, .58)
			var fill := OmniLight3D.new()
			fill.name = "ParapetDeckLight"
			fill.position = at + Vector3(0, .74, .75)
			fill.light_color = Color("#f0e6d5")
			fill.light_energy = 2.75
			fill.omni_range = 4.3
			fill.omni_attenuation = 1.45
			fixtures.add_child(fill)
			AsterDaylight.fixture(fill)
		for x in [17.9, 25.3, 34.8, 42.8]:
			var at := Vector3(side * x, FLANK_ROOF_HEIGHT + 1.30, FRONT_Z - 3.91)
			_roof_mast(fixtures, at, 8.4)
		for x in [5.3, 11.6]:
			for z in [-13.35, -20.75]:
				_roof_mast(fixtures, Vector3(side * x, REAR_ROOF_HEIGHT + 1.40, z), 8.8)
		_sky_searchlight(fixtures, Vector3(side * 10.5, REAR_ROOF_HEIGHT + 1.32, -17.82), side)
	for z in [-31.0, -61.0]:
		for x in [-63.0, -38.0, -13.0, 13.0, 38.0, 63.0]:
			_roof_mast(fixtures, Vector3(x, 5.2, z - 3.6), 16.2, true)

static func _roof_mast(parent: Node3D, at: Vector3, reach: float, warm := false) -> void:
	var height := at.y - surface_height(at.x, at.z) + 0.06 if warm else 1.44
	AsterArt.box(parent, Vector3(.14, height, .16), at - Vector3.UP * height * .5, AsterArt.METAL)
	task_light(parent, at, .65 if warm else .45, reach, 5.4 if warm else 3.2, warm)

static func _sky_searchlight(parent: Node3D, at: Vector3, side: float) -> void:
	AsterArt.box(parent, Vector3(.81, 1.33, .76), at - Vector3.UP * .66, AsterArt.METAL)
	var holder := Node3D.new()
	holder.position = at
	holder.rotation.z = side * .19
	holder.rotation.x = -.12
	parent.add_child(holder)
	AsterArt.primitive(holder, "cylinder", Vector3(.75, .42, .75), Vector3.ZERO, AsterArt.DARK)
	var lens := AsterArt.primitive(holder, "cylinder", Vector3(.60, .053, .60), Vector3.UP * .24, AsterArt.CYAN, true)
	var light := SpotLight3D.new()
	light.position.y = .27
	light.rotation.x = PI * .5
	light.light_energy = 7.0
	light.light_color = Color("#c2dcff")
	light.spot_range = 38.0
	light.spot_angle = 6.5
	holder.add_child(light)
	AsterDaylight.fixture(light, lens)
	var air := CylinderMesh.new()
	air.height = 38.0
	air.bottom_radius = .25
	air.top_radius = 4.6
	air.cap_top = false
	air.cap_bottom = false
	air.radial_segments = 24
	var beam := MeshInstance3D.new()
	beam.mesh = air
	beam.position.z = -19.1
	beam.rotation.x = -PI * .5
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = preload("res://assets/art/searchlight_beam.gdshader")
	beam.material_override = material
	light.add_child(beam)

static func cave_transform(index: int) -> Transform3D:
	var site: Vector2 = CAVE_SITES[index]
	var scale_factor := 0.81 + 0.048 * (index % 4)
	var scale := Vector3.ONE * scale_factor
	var yaw := 0.145 * sin(index * 2.66)
	if index >= 8:
		scale = Vector3(.70, .87, .84)
		yaw = [0.89, .50, -.54, -.88][index - 8]
	return Transform3D(Basis(Vector3.UP, yaw).scaled_local(scale), Vector3(site.x, surface_height(site.x, site.y), site.y))

static func _build_cave(world: Node3D, site_index: int) -> void:
	var passage := [Vector2(-2.63, -0.83), Vector2(-2.46, 1.37), Vector2(-1.89, 2.74), Vector2(-0.68, 3.46),
		Vector2(0.86, 3.34), Vector2(1.96, 2.60), Vector2(2.43, 1.22), Vector2(2.51, -0.79)]
	var ridge := [Vector2(-11.40, -0.86), Vector2(-9.75, 2.20), Vector2(-6.90, 5.14), Vector2(-2.76, 7.40),
		Vector2(2.41, 7.66), Vector2(7.88, 5.84), Vector2(11.64, 3.51), Vector2(14.15, -0.86)]
	var inside: Array[PackedVector3Array] = []
	var outside: Array[PackedVector3Array] = []
	for index in range(CAVE_PASSAGE.size()):
		var station: Vector2 = CAVE_PASSAGE[index]
		var inner := PackedVector3Array()
		var outer := PackedVector3Array()
		for edge in range(passage.size()):
			var opening: Vector2 = passage[edge]
			var rock: Vector2 = ridge[edge]
			var height := sin(index * 1.06 + edge * 0.64 + site_index * 1.84)
			var above_floor := smoothstep(-0.7, 2.0, opening.y)
			inner.append(Vector3(station.x + opening.x, opening.y + height * above_floor * 0.16, station.y))
			var spread := 0.96 + sin(index * 0.77 + 0.21) * 0.15
			var setback := sin(edge * 1.14 + index * 0.52 + site_index * 0.70) * 1.25
			outer.append(Vector3(station.x * 0.62 + rock.x * spread, rock.y + height * above_floor * 0.88, station.y + setback))
		inside.append(inner)
		outside.append(outer)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var entrance := PackedVector3Array()
	var ledges := [-1.65, -2.15, -1.36, -0.60, -1.82, -1.02, -2.32, -1.90]
	for edge in range(passage.size()):
		var ledge := inside[0][edge].lerp(outside[0][edge], 0.38 + 0.14 * sin(edge * 2.5))
		ledge.z = ledges[edge] + 0.35 * sin(edge * 2.8 + site_index * 1.1)
		entrance.append(ledge)
	for edge in range(passage.size() - 1):
		var opening: Vector2 = passage[edge].lerp(passage[edge + 1], 0.5)
		var facing := Vector3(opening.x, opening.y - 0.32, 0).normalized()
		var color := Color("#d2c4af").lerp(Color("#9c8574"), 0.18 + 0.16 * cos(edge * 2.7))
		for index in range(CAVE_PASSAGE.size() - 1):
			var shade := color.darkened(0.19 + 0.06 * index)
			_cave_face(surface, [inside[index][edge], inside[index + 1][edge], inside[index + 1][edge + 1], inside[index][edge + 1]], -facing, shade)
			_cave_face(surface, [outside[index][edge], outside[index + 1][edge], outside[index + 1][edge + 1], outside[index][edge + 1]], facing, color)
		_cave_face(surface, [inside[0][edge], inside[0][edge + 1], entrance[edge + 1], entrance[edge]], Vector3.FORWARD, color.darkened(0.09))
		_cave_face(surface, [entrance[edge], entrance[edge + 1], outside[0][edge + 1], outside[0][edge]], Vector3.FORWARD, color)
		_cave_face(surface, [inside[-1][edge], inside[-1][edge + 1], outside[-1][edge + 1], outside[-1][edge]], Vector3.BACK, color)
		var center := Vector3(CAVE_PASSAGE[-1].x, -0.84, CAVE_PASSAGE[-1].y)
		_cave_face(surface, [inside[-1][edge], inside[-1][edge + 1], center], Vector3.FORWARD, color.darkened(0.37))
	surface.generate_tangents()
	var cave := MeshInstance3D.new()
	cave.name = "DuneCave%d" % (site_index + 1)
	cave.transform = cave_transform(site_index)
	cave.mesh = surface.commit()
	cave.material_override = AsterModels.cliff_finish()
	world.add_child(cave)
	_rock_collision(cave, AsterArt.SOLID | AsterArt.SPAWN_SCREEN)
	var rim := AsterModels.attach(world, &"scan_rock", cave.transform * Vector3(1.65, 3.24, -0.94), Vector3(2.34, 1.18, 1.58))
	rim.rotation.y = cave.rotation.y - 0.11 * sin(site_index * 2.0)
	for side: float in [-1, 1]:
		var buttress := AsterModels.attach(world, &"scan_rock", cave.transform * Vector3(side * 5.1, 0.03, -0.93), Vector3(2.10, 2.33, 2.14))
		buttress.rotation.y = cave.rotation.y + (0.16 if side < 0 else -PI + 0.17 * sin(site_index))
		for step in range(4):
			var position_in_cave := Vector3(side * (3.9 + step * 1.93), 0, -1.25 - 0.68 * step + 0.53 * sin(step * 1.5 + site_index))
			var at := cave.transform * position_in_cave
			at.y = surface_height(at.x, at.z) - 0.14
			var size := Vector3(3.25, 2.46, 2.61) * (1.0 - step * 0.17)
			var rubble := AsterModels.attach(world, &"stone_1" if step % 2 == 0 else &"stone_2", at, size)
			rubble.rotation.y = side * step * 1.08 + site_index

static func _build_nests(world: Node3D) -> PackedVector3Array:
	var group := Node3D.new()
	group.name = "MountainNests"
	world.add_child(group)
	var locations := PackedVector3Array()
	for index in range(NEST_SITES.size()):
		var site: Vector2 = NEST_SITES[index]
		var size := Vector3(1.72, 1.38 + 0.14 * (index % 5), 1.71)
		var rock := AsterModels.attach(group, RIDGE_MODELS[index % RIDGE_MODELS.size()], Vector3(site.x, -0.47, site.y), size)
		rock.rotation.y = 0.14 * sin(index * 2.2)
		_rock_collision(rock, AsterArt.SOLID | AsterArt.SPAWN_SCREEN)
		var faces := rock.mesh.get_faces()
		var center := Vector3(0.25, 0.0, -0.17)
		var top := 0.0
		for vertex in range(0, faces.size(), 3):
			var hit: Variant = Geometry3D.segment_intersects_triangle(center + Vector3.UP * 25.0, center, faces[vertex], faces[vertex + 1], faces[vertex + 2])
			if hit != null:
				top = maxf(top, hit.y)
		center.y = top
		var nest := AsterModels.attach(group, &"nest", rock.transform * center - Vector3.UP * 0.15, Vector3(0.80, 0.84, 0.82))
		nest.rotation.y = index * 0.38
		locations.append(nest.position + Vector3.UP * 0.30)
	return locations

static func _cave_face(surface: SurfaceTool, points: Array, facing: Vector3, tint: Color) -> void:
	for index in range(2, points.size()):
		var a: Vector3 = points[0]
		var b: Vector3 = points[index - 1]
		var c: Vector3 = points[index]
		var normal := (c - a).cross(b - a).normalized()
		var vertices := [a, b, c]
		if normal.dot(facing) < 0.0:
			normal = -normal
			vertices = [a, c, b]
		for vertex: Vector3 in vertices:
			var uv := Vector2(vertex.x, vertex.z)
			if absf(normal.y) < 0.60:
				uv = Vector2(vertex.z if absf(normal.x) > absf(normal.z) else vertex.x, -vertex.y)
			surface.set_uv(uv * 0.29)
			surface.set_color(tint)
			surface.set_normal(normal)
			surface.add_vertex(vertex)

static func _build_fortifications(world: Node3D, mounts: TurretMounts) -> void:
	var rear := -FRONT_Z
	var toe := FRONT_Z + 0.43
	var far_edge := ARENA_EDGE + 6.0
	var built_edge := 46.35
	var opening := 2.76
	var recess_back := BUNKER_GATE.z - 2.7
	var foundation_back := -17.16
	var walls := Node3D.new()
	walls.name = "FortressBuildings"
	world.add_child(walls)
	var facades: Array[MeshInstance3D] = []
	for side: float in [-1, 1]:
		var back_x := opening if side > 0 else -FRONT_HALF_WIDTH
		var rear_size := Vector3(FRONT_HALF_WIDTH - opening, 14, rear - foundation_back)
		AsterArt.collider(walls, rear_size, Vector3(back_x, -4, foundation_back) + rear_size * 0.5, AsterArt.SOLID)
		for bay in range(2):
			var end_bay := bay == 1
			var x := 11.64 if end_bay else 6.05
			var building := _facade(walls, Vector3(side * x, 0, rear), 0.0, 0.93 + 0.19 * bay, 0.73 if end_bay else 1.0)
			facades.append(building)
			if end_bay:
				var at := Vector3(building.position.x, REAR_ROOF_HEIGHT + .08, rear + FACADE_ROOF_CENTER_Z)
				var roof_deck := AsterModels.attach(walls, &"bulba_deck", at)
				_rock_collision(roof_deck, AsterArt.SOLID, &"metal")
				for offset: float in [0.0, -side * 2.12, side * 2.12]:
					mounts.bulbas.append(at + Vector3.RIGHT * offset)
		var inner_edge := side * FRONT_HALF_WIDTH
		var outer_edge := side * far_edge
		var flank_x := FRONT_HALF_WIDTH if side > 0 else -built_edge
		var flank_size := Vector3(built_edge - FRONT_HALF_WIDTH, 12, toe - foundation_back)
		AsterArt.collider(walls, flank_size, Vector3(flank_x, -4, foundation_back) + flank_size * 0.5, AsterArt.SOLID)
		if side < 0:
			AsterArt.collider(walls, Vector3(far_edge - built_edge, 38, toe - foundation_back),
				Vector3(-(built_edge + far_edge) * 0.5, 15, (toe + foundation_back) * 0.5), AsterArt.SOLID)
		for bay in range(4):
			var z := rear + 2.97 + bay * 6.10 + (0.25 if bay == 0 else 0.0)
			var building := _facade(walls, Vector3(inner_edge, 0, z), -side * PI * 0.5, 0.83 + 0.08 * ((bay + 1) % 3))
			facades.append(building)
		var stile := AsterModels.attach(walls, &"corner_stile", Vector3(side * 13.91, 0, rear - 0.43))
		_rock_collision(stile, AsterArt.SOLID, &"concrete")
		_build_flank_roof(walls, side, toe, mounts)
		if side < 0:
			_cliff(world, Vector3(-built_edge, 0, toe), Vector3(outer_edge, 0, toe), Vector3.FORWARD, 128, 15.2)
		else:
			var freight := AsterBaseExtension.FREIGHT_X
			_facade(walls, Vector3(freight - 10.35, 0, toe), 0, 0.94, 1.03)
			_facade(walls, Vector3(freight + 11.34, 0, toe), 0, 1.02, 1.04)
			var cliff_edge := freight + 14.62
			_cliff(world, Vector3(cliff_edge, 0, toe), Vector3(outer_edge, 0, toe), Vector3.FORWARD, 130, 15.2)
			AsterArt.collider(walls, Vector3(far_edge - cliff_edge, 38, toe - foundation_back),
				Vector3((far_edge + cliff_edge) * 0.5, 15, (toe + foundation_back) * 0.5), AsterArt.SOLID)
	AsterArt.collider(world, Vector3(opening * 2.0, 14, recess_back - foundation_back),
		Vector3(0, 3, (recess_back + foundation_back) * 0.5), AsterArt.SOLID)
	AsterArt.collider(world, Vector3(opening * 2.0, 7.4, rear - recess_back), Vector3(0, 8.3, (rear + recess_back) * 0.5), AsterArt.SOLID)
	var bunker := _facade(walls, Vector3(0, 4.62, rear - 0.1), 0.0, 0.77)
	facades.append(bunker)
	_build_rear_roof(walls)
	_build_gate_recess(world, rear)
	for side: float in [-1, 1]:
		var at := Vector3(side * 6.13, 5.25, rear + 0.53)
		var foot := _wall_surface(facades, at, Vector3.BACK)
		floodlight(walls, foot, Vector3.BACK, Vector3(side * 6.0, 0.25, -6.0), 5.4, 22.0, 43.0, 0.74)
	for side: float in [-1.0, 1.0]:
		var outward := Vector3.LEFT * side
		for z in [-8.0, -1.5, 4.8]:
			var high := _wall_surface(facades, Vector3(side * 13.72, 5.30, z), outward)
			floodlight(walls, high, outward, Vector3(side * 4.3, .35, z + .5), 7.8, 19.0, 50.0, .82)
			var low := _wall_surface(facades, Vector3(side * 13.72, 2.35, z + .4), outward)
			_mount_task_light(walls, low, outward)
	_build_facade_balconies(walls, facades)
	AsterBaseExtension.build_freight_yard(world, toe)

static func _build_rear_roof(parent: Node3D) -> void:
	var roof := Node3D.new()
	roof.name = "UnifiedRearRoof"
	parent.add_child(roof)
	const FRONT_EDGE := -12.24
	const REAR_EDGE := -22.52
	const MODULE_WIDTH := 3.76
	var depth := FRONT_EDGE - REAR_EDGE
	var center := Vector3(0, REAR_ROOF_HEIGHT, (FRONT_EDGE + REAR_EDGE) * .5)
	for column in range(8):
		var x := (float(column) - 3.5) * MODULE_WIDTH
		AsterModels.attach(roof, &"upper_service_deck", center + Vector3.RIGHT * x,
			Vector3(MODULE_WIDTH / 3.8, 1, depth / 4.0))
	var size := Vector3(8.0 * MODULE_WIDTH, 2.20, depth)
	var shell := center - Vector3.UP * (size.y * .5 + .04)
	AsterArt.box(roof, size, shell, AsterArt.METAL).material_override = AsterModels.deck_finish()
	AsterArt.collider(roof, size, shell, AsterArt.SOLID).set_meta(AsterArt.FOOTSTEP_SURFACE, &"metal")
	AsterArt.collider(roof, Vector3(size.x, .62, depth), center - Vector3.UP * .31,
		AsterArt.SOLID).set_meta(AsterArt.FOOTSTEP_SURFACE, &"metal")
	var strip := AsterModels.attach(roof, &"roof_drone_deck", DRONE_STRIP, AMMO_PAD_SCALE)
	strip.name = "AmmoDroneDeck"
	for zone in range(5):
		var x := (float(zone) - 2.0) * ENGINEER_PAD_SPACING
		AsterModels.attach(roof, &"warehouse_pad", ENGINEER_STRIP + Vector3(x, 0, 0), Vector3(.48, .31, .51), false)

static func _facade(parent: Node3D, at: Vector3, yaw: float, height: float, width := 1.0, part := &"facade") -> MeshInstance3D:
	var facade := AsterModels.attach(parent, part, at, Vector3(width, height, 1.0))
	facade.rotation.y = yaw
	_rock_collision(facade, AsterArt.SOLID, &"concrete")
	return facade

static func _build_flank_roof(parent: Node3D, side: float, toe: float, mounts: TurretMounts) -> void:
	var first_x := FRONT_HALF_WIDTH + 3.10
	var deck_z := toe + FACADE_ROOF_CENTER_Z
	var width := FLANK_BAY_COUNT * FLANK_BAY_SPACING
	var center := Vector3(side * (first_x + (FLANK_BAY_COUNT - 1) * FLANK_BAY_SPACING * 0.5), FLANK_ROOF_HEIGHT, deck_z)
	var slab := Vector3(width, .69, 3.93)
	AsterArt.box(parent, slab, center - Vector3.UP * .47, AsterArt.METAL).material_override = AsterModels.deck_finish()
	AsterArt.collider(parent, Vector3(width, .84, 3.95), center - Vector3.UP * .42, AsterArt.SOLID).set_meta(AsterArt.FOOTSTEP_SURFACE, &"metal")
	for bay in range(FLANK_BAY_COUNT):
		var x := side * (first_x + bay * FLANK_BAY_SPACING)
		_facade(parent, Vector3(x, 0, toe), 0.0, 0.92)
		var floor := Vector3(x, FLANK_ROOF_HEIGHT, deck_z)
		AsterModels.attach(parent, &"upper_service_deck", floor, Vector3(FLANK_BAY_SPACING / 3.8, 1, 1))
		if bay % 2 == 0:
			var at := floor + Vector3.UP * .28
			var deck := AsterModels.attach(parent, &"dragonfly_deck", at)
			_rock_collision(deck, AsterArt.SOLID, &"metal")
			if bay == 0:
				mounts.dragonflies.append(at)
			else:
				mounts.flank_dragonflies.append(at)

static func _turret_platform(parent: Node3D, at: Vector3, yaw: float) -> void:
	var platform := AsterModels.attach(parent, &"turret_platform", at)
	platform.rotation.y = yaw
	_rock_collision(platform, AsterArt.SOLID, &"metal")

static func _build_gate_recess(world: Node3D, rear: float) -> void:
	var recess := Node3D.new()
	recess.name = "BunkerRecess"
	recess.position = Vector3(0, 0, BUNKER_GATE.z)
	world.add_child(recess)
	var depth := rear - BUNKER_GATE.z + 0.78
	AsterArt.box(recess, Vector3(6.42, 0.47, depth), Vector3(0, 4.87, 0.56), AsterArt.DARK).material_override = AsterModels.deck_finish()
	var entrance := OmniLight3D.new()
	entrance.position = Vector3(0, 4.40, 1.38)
	entrance.light_color = Color("#ffe6bd")
	entrance.light_energy = 2.0
	entrance.omni_range = 6.8
	var lens := AsterArt.box(recess, Vector3(1.18, 0.08, 0.24), Vector3(0, 4.61, 1.38), AsterArt.AMBER, true)
	recess.add_child(entrance)
	AsterDaylight.fixture(entrance, lens)
	AsterArt.box(recess, Vector3(5.64, 4.64, 0.26), Vector3(0, 2.32, -1.24), AsterArt.DARK)
	for side: float in [-1.0, 1.0]:
		AsterArt.box(recess, Vector3(0.76, 4.70, depth), Vector3(side * 3.02, 2.35, 0.56), AsterArt.METAL).material_override = AsterModels.deck_finish()
		AsterArt.box(recess, Vector3(0.18, 3.8, 0.14), Vector3(side * 3.14, 2.0, 1.81), AsterArt.DARK)
		AsterArt.box(recess, Vector3(0.09, 0.65, 0.08), Vector3(side * 3.14, 3.50, 1.90), AsterArt.AMBER, true)

static func _cliff(world: Node3D, start: Vector3, finish: Vector3, outward: Vector3, seed: int, height: float) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = seed
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segments := maxi(6, roundi(start.distance_to(finish) / 1.17))
	var beds := [
		Vector2(0.04, 0.00), Vector2(0.20, 0.09), Vector2(0.38, 0.19), Vector2(0.58, 0.23),
		Vector2(0.24, 0.29), Vector2(0.71, 0.32), Vector2(1.00, 0.44), Vector2(1.36, 0.48),
		Vector2(0.95, 0.54), Vector2(1.68, 0.57), Vector2(2.05, 0.67), Vector2(2.62, 0.71),
		Vector2(1.97, 0.76), Vector2(2.94, 0.80), Vector2(3.65, 0.91), Vector2(4.55, 1.00),
		Vector2(5.45, 0.995), Vector2(6.65, 0.96),
	]
	var rock := Color("#e1d7c9")
	var seam := Color("#ac9688")
	var columns: Array[PackedVector3Array] = []
	for segment in range(segments + 1):
		var t := float(segment) / segments
		var center := start.lerp(finish, t)
		var edge := smoothstep(0.0, 0.08, minf(t, 1.0 - t))
		var roll := 3.10 * sin(segment * 0.132 + seed) + 1.96 * sin(segment * 0.31 + 1.4) + 0.70 * sin(segment * 0.61)
		var width_break := sin(segment * 0.57 + seed) * 0.95 + sin(segment * 0.23) * 0.98
		var column := PackedVector3Array()
		for row in range(beds.size()):
			var bed: Vector2 = beds[row]
			var y := -0.065 + (height + edge * roll) * bed.y
			y += random.randf_range(-0.27, 0.27) * minf(1.0, bed.y * 6.0) * edge
			if row > 0 and row < beds.size() - 2:
				y = maxf(y, column[row - 1].y + 0.079)
			var depth := bed.x + edge * (width_break + random.randf_range(-0.30, 0.30)) * minf(1.0, bed.y * 2.2)
			column.append(center + outward * maxf(-0.30, depth) + Vector3.UP * y)
		columns.append(column)
	var end_direction := (finish - start).normalized()
	var orientation := signf(end_direction.cross(Vector3.UP).dot(-outward))
	for segment in range(segments):
		var left := columns[segment]
		var right := columns[segment + 1]
		for row in range(beds.size() - 1):
			var compress := row in [4, 8, 12]
			var tint := (seam if compress else rock).lerp(Color("#e6dace"), 0.10 + 0.09 * sin(segment * 0.41 + row))
			var n_left := _bed_normal(columns, segment, row) * orientation
			var n_right := _bed_normal(columns, segment + 1, row) * orientation
			_cliff_triangle(mesh, [left[row], right[row], right[row + 1]], [n_left, n_right, n_right], outward, orientation > 0.0, tint)
			_cliff_triangle(mesh, [left[row], right[row + 1], left[row + 1]], [n_left, n_right, n_left], outward, orientation > 0.0, tint)
	_cliff_endcap(mesh, columns[0], outward, -end_direction)
	_cliff_endcap(mesh, columns[segments], outward, end_direction)
	mesh.generate_tangents()
	var cliff := MeshInstance3D.new()
	cliff.mesh = mesh.commit()
	cliff.material_override = AsterModels.cliff_finish()
	world.add_child(cliff)

static func _cliff_endcap(surface: SurfaceTool, section: PackedVector3Array, outward: Vector3, facing: Vector3) -> void:
	var outline := section.duplicate()
	var bottom := outline[-1]
	bottom.y = outline[0].y
	outline.append(bottom)
	var local := PackedVector2Array()
	var origin := outline[0]
	for vertex in outline:
		local.append(Vector2((vertex - origin).dot(outward), vertex.y - origin.y))
	var indices := Geometry2D.triangulate_polygon(local)
	for triangle in range(0, indices.size(), 3):
		var a := outline[indices[triangle]]
		var b := outline[indices[triangle + 1]]
		var c := outline[indices[triangle + 2]]
		var flip := (c - a).cross(b - a).dot(facing) < 0.0
		_cliff_triangle(surface, [a, b, c], [facing, facing, facing], facing, flip, Color("#d7c9b8"))

static func _bed_normal(columns: Array[PackedVector3Array], column: int, row: int) -> Vector3:
	var previous := columns[maxi(0, column - 1)]
	var following := columns[mini(columns.size() - 1, column + 1)]
	var along := (following[row] + following[row + 1]) - (previous[row] + previous[row + 1])
	var bed := columns[column]
	return along.cross(bed[row + 1] - bed[row]).normalized()

static func _cliff_triangle(surface: SurfaceTool, points: Array, normals: Array, facing: Vector3, reverse_winding: bool, color: Color) -> void:
	var order := [0, 2, 1] if reverse_winding else [0, 1, 2]
	for index: int in order:
		var vertex: Vector3 = points[index]
		surface.set_color(color)
		surface.set_normal(normals[index])
		var along := vertex.z if absf(facing.x) > 0.5 else vertex.x
		surface.set_uv(Vector2(along * 0.195, -vertex.y * 0.255 + along * 0.007))
		surface.add_vertex(vertex)

static func mark_gate(world: Node3D, gate: Vector3) -> void:
	_approach_tracks(world, gate)

static func _approach_tracks(world: Node3D, gate: Vector3) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var widths := [-0.52, -0.22, 0.24, 0.51]
	var opacity := [0.0, 0.37, 0.31, 0.0]
	for side: float in [-1.0, 1.0]:
		for row in range(52):
			for lane in range(widths.size() - 1):
				var corners := [
					Vector2i(lane, row), Vector2i(lane + 1, row), Vector2i(lane + 1, row + 1),
					Vector2i(lane, row), Vector2i(lane + 1, row + 1), Vector2i(lane, row + 1),
				]
				for corner: Vector2i in corners:
					var distance := corner.y * 0.54
					var z := gate.z + 0.47 + distance
					var x: float = gate.x + side * 0.96 + widths[corner.x] + 1.48 * sin((z - 13.0) * 0.14)
					var wear := smoothstep(0.0, 1.55, distance) * (1.0 - smoothstep(15.0, 28.0, distance))
					var grain := 0.82 + sin(z * 2.3 + side) * 0.18
					surface.set_color(Color(0.44, 0.38, 0.33, opacity[corner.x] * wear * grain))
					surface.set_normal(Vector3.UP)
					surface.set_uv(Vector2(x, z) * 0.48)
					surface.add_vertex(Vector3(x, surface_height(x, z) + 0.018, z))
	surface.generate_tangents()
	var tracks := MeshInstance3D.new()
	tracks.name = "GateApproachTracks"
	tracks.mesh = surface.commit()
	var finish := AsterModels.floor_finish().duplicate() as StandardMaterial3D
	finish.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	finish.albedo_color = Color.WHITE
	tracks.material_override = finish
	tracks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(tracks)

static func surface_height(x: float, z: float) -> float:
	var left := floorf(x / GROUND_STEP) * GROUND_STEP
	var near := floorf(z / GROUND_STEP) * GROUND_STEP
	var horizontal := (x - left) / GROUND_STEP
	var depth := (z - near) / GROUND_STEP
	var a := _height_profile(left, near)
	var c := _height_profile(left + GROUND_STEP, near + GROUND_STEP)
	if horizontal >= depth:
		var b := _height_profile(left + GROUND_STEP, near)
		return lerpf(a, b, horizontal) + depth * (c - b)
	var d := _height_profile(left, near + GROUND_STEP)
	return lerpf(a, d, depth) + horizontal * (c - d)

static func _sand(world: Node3D) -> void:
	if _ground_tiles.is_empty():
		_bake_basin()
	var terrain := Node3D.new()
	terrain.name = "CanyonBasin"
	world.add_child(terrain)
	for mesh in _ground_tiles:
		var tile := MeshInstance3D.new()
		tile.mesh = mesh
		tile.material_override = _approach_finish() if mesh.get_aabb().intersects(CANYON_SURFACE_BOUNDS) else AsterModels.floor_finish()
		tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		terrain.add_child(tile)
	var floor_body := StaticBody3D.new()
	floor_body.name = "CanyonWalkableSurface"
	floor_body.set_meta(AsterArt.FOOTSTEP_SURFACE, &"sand")
	floor_body.collision_layer = AsterArt.SOLID
	floor_body.collision_mask = 0
	var collision := CollisionShape3D.new()
	collision.shape = _ground_collision
	floor_body.add_child(collision)
	world.add_child(floor_body)

static func _approach_finish() -> ShaderMaterial:
	if _approach_material == null:
		_approach_material = ShaderMaterial.new()
		_approach_material.shader = APPROACH_SURFACE
		var maps := {
			&"basin_color": AsterModels.CANYON_GRAVEL,
			&"basin_normal": AsterModels.CANYON_GRAVEL_NORMAL,
			&"basin_roughness": AsterModels.CANYON_GRAVEL_ROUGHNESS,
			&"grit_color": preload("res://assets/art/materials/approach/gravelly_sand_diff_2k.jpg"),
			&"grit_normal": preload("res://assets/art/materials/approach/gravelly_sand_nor_gl_2k.png"),
			&"grit_surface": preload("res://assets/art/materials/approach/gravelly_sand_arm_2k.jpg"),
			&"stone_color": preload("res://assets/art/materials/approach/dry_riverbed_rock_diff_2k.jpg"),
			&"stone_normal": preload("res://assets/art/materials/approach/dry_riverbed_rock_nor_gl_2k.png"),
			&"stone_surface": preload("res://assets/art/materials/approach/dry_riverbed_rock_arm_2k.jpg"),
		}
		for parameter in maps:
			_approach_material.set_shader_parameter(parameter, maps[parameter])
	return _approach_material

static func _bake_basin() -> void:
	var stride := GROUND_RADIUS * 2 + 1
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var shades := PackedColorArray()
	for ix in range(-GROUND_RADIUS, GROUND_RADIUS + 1):
		for iz in range(-GROUND_RADIUS, GROUND_RADIUS + 1):
			var x := ix * GROUND_STEP
			var z := iz * GROUND_STEP
			points.append(Vector3(x, _height_profile(x, z), z))
			var nx := _height_profile(x - 0.4, z) - _height_profile(x + 0.4, z)
			var nz := _height_profile(x, z - 0.4) - _height_profile(x, z + 0.4)
			normals.append(Vector3(nx, 0.8, nz).normalized())
			var mineral := 0.91 + 0.048 * sin(x * 0.17 + z * 0.28) + 0.045 * cos(z * 0.32 - x * 0.19) + 0.031 * sin(x * 0.73 - z * 0.34)
			var road_axis := 2.0 + 1.48 * sin((z - 13.0) * 0.14)
			var packed_distance := absf(x - road_axis)
			var trail := (1.0 - smoothstep(1.25, 3.73, packed_distance)) * smoothstep(8.4, 14.2, z) * (1.0 - smoothstep(24.0, 41.0, z))
			var floor_color := Color(mineral, mineral * 0.989, mineral * 0.98)
			shades.append(floor_color.lerp(Color("#aaa69e"), trail * 0.43))
	var faces := PackedVector3Array()
	for tile_x in range(0, stride - 1, GROUND_TILE_STEPS):
		for tile_z in range(0, stride - 1, GROUND_TILE_STEPS):
			var surface := SurfaceTool.new()
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			for ix in range(tile_x, mini(tile_x + GROUND_TILE_STEPS, stride - 1)):
				for iz in range(tile_z, mini(tile_z + GROUND_TILE_STEPS, stride - 1)):
					var a := ix * stride + iz
					var b := a + stride
					for corner: int in [a, b, b + 1, a, b + 1, a + 1]:
						var at := points[corner]
						surface.set_color(shades[corner])
						surface.set_normal(normals[corner])
						surface.set_uv(Vector2(at.x, at.z) * 0.40)
						surface.add_vertex(at)
						faces.append(at)
			surface.index()
			surface.generate_tangents()
			_ground_tiles.append(surface.commit())
	_ground_collision = ConcavePolygonShape3D.new()
	_ground_collision.set_faces(faces)
	_ground_collision.backface_collision = true

static func service_platform(world: Node3D, wall: AsterStructure) -> void:
	var landing := Node3D.new()
	world.add_child(landing)
	landing.global_position = wall.global_position - wall.outward * 3.56
	var platform_size := Vector3(2.78, 0.25, 0.82)
	var platform_center := Vector3(0, AsterStructure.WALL_HEIGHT - 0.119, 0)
	AsterArt.box(landing, platform_size, platform_center, AsterArt.METAL).material_override = AsterModels.deck_finish()
	for side: float in [-1.12, 1.12]:
		AsterArt.box(landing, Vector3(0.18, WALL_SUPPORT_HEIGHT, 0.19), Vector3(side, WALL_SUPPORT_HEIGHT * .5, 0.28), AsterArt.DARK)
		AsterArt.box(landing, Vector3(0.10, 0.05, 0.80), Vector3(side, AsterStructure.WALL_HEIGHT + .04, 0), AsterArt.AMBER)
	var incline := Node3D.new()
	world.add_child(incline)
	var rise := AsterStructure.WALL_HEIGHT
	var pitch := atan2(rise, RAMP_START - RAMP_END)
	incline.rotation.x = -pitch * wall.outward.z
	incline.global_position = wall.global_position - wall.outward * ((RAMP_START + RAMP_END) / 2.0) + Vector3.UP * (rise / 2.0)
	var ramp_size := Vector3(2.38, 0.23, Vector2(rise, RAMP_START - RAMP_END).length())
	AsterArt.box(incline, ramp_size, Vector3.DOWN * ramp_size.y * 0.5, AsterArt.CONCRETE).material_override = AsterModels.deck_finish()
	for i in range(12):
		var tone := AsterArt.AMBER if i == 0 or i == 11 else AsterArt.DARK
		var position_on_ramp := (float(i) / 11.0 - 0.5) * (ramp_size.z - 0.30)
		AsterArt.box(incline, Vector3(2.19, 0.022, 0.085), Vector3(0, 0.012, position_on_ramp), tone)
	_build_ramp_surface(world, wall)

static func ramp_point(wall: AsterStructure, depth: float) -> Vector3:
	var fraction := clampf((RAMP_START - depth) / (RAMP_START - RAMP_END), 0.0, 1.0)
	return wall.global_position - wall.outward * depth + Vector3.UP * wall.ceiling * fraction

static func ramp_depth(wall: AsterStructure, at: Vector3) -> float:
	return -(at - wall.global_position).dot(wall.outward)

static func _build_ramp_surface(world: Node3D, wall: AsterStructure) -> void:
	var points := [ramp_point(wall, RAMP_START), ramp_point(wall, RAMP_END), ramp_point(wall, LANDING_EDGE)]
	var strip := walkable_strip(world, points, [1.19, 1.19, 1.38])
	strip.set_meta(AsterArt.FOOTSTEP_SURFACE, &"concrete")
	# The concrete ramp and steel landing share one collision shape.
	strip.set_meta(AsterArt.FOOTSTEP_METAL_FROM, Plane(wall.outward, points[1]))

static func seal_outwork_ends(world: Node3D) -> void:
	var joints := Node3D.new()
	joints.name = "OutworkBastionJoints"
	world.add_child(joints)
	for side: float in [-1.0, 1.0]:
		var x := side * (FRONT_HALF_WIDTH + .48)
		var at := Vector3(x, 0, OUTWORK_Z + .02)
		AsterModels.attach(joints, &"wall", at, Vector3(.29, 1.0, 1.06))
		AsterArt.collider(joints, Vector3(1.29, AsterStructure.OUTWORK_HEIGHT, AsterStructure.WALL_DEPTH + .32),
			at + Vector3(0, AsterStructure.OUTWORK_HEIGHT * .5, AsterStructure.WALL_CENTER), AsterArt.SOLID)

static func walkable_strip(world: Node3D, points: Array, half_widths: Array, width_axis := Vector3.RIGHT) -> StaticBody3D:
	var vertices := PackedVector3Array()
	for index in range(points.size() - 1):
		var left: Vector3 = points[index] - width_axis * half_widths[index]
		var right: Vector3 = points[index] + width_axis * half_widths[index]
		var far_left: Vector3 = points[index + 1] - width_axis * half_widths[index + 1]
		var far_right: Vector3 = points[index + 1] + width_axis * half_widths[index + 1]
		vertices.append_array(PackedVector3Array([left, right, far_right, left, far_right, far_left]))
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(vertices)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var body := StaticBody3D.new()
	body.collision_layer = AsterArt.ACCESS
	body.collision_mask = 0
	body.add_child(collision)
	world.add_child(body)
	return body
