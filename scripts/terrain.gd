class_name AsterTerrain
extends RefCounted

const FRONT_Z := 12.0
const OUTWORK_Z := 15.6192
const OUTWORK_BREACH_Z := FRONT_Z + 1.40
const MAIN_WALL_APPROACH := FRONT_Z + 1.02
const OUTWORK_APPROACH_Z := OUTWORK_Z + 2.1
const OUTWORK_BACK := OUTWORK_Z + AsterStructure.OUTER_FACE - AsterStructure.WALL_DEPTH
const FRONT_HALF_WIDTH := 35.0
const FRONT_APPROACH_Z := FRONT_Z + 2.10
const BUNKER_GATE := Vector3(10.348, 7.02, -7.6768)
const ARENA_EDGE := 229.0
const FAR_EDGE := 853.0
const FLANK_PASS_Z := 25.5
const FLANK_PASS_X := FRONT_HALF_WIDTH - 1.65
const DRONE_STRIP := Vector3(31.4384, 16.3176, -1.6916)
const AMMO_PAD_SCALE := Vector3(2.6, 1, 2.4114)
const ENGINEER_STRIP := Vector3(31.2884, 16.3176, -5.5864)
const ENGINEER_PAD_SPACING := 1.8616
const RAMP_START := 13.42
const RAMP_END := 3.85
const LANDING_EDGE := AsterStructure.WALL_DEPTH - AsterStructure.OUTER_FACE - 0.03

static func build(world: Node3D) -> PackedVector3Array:
	AsterCanyonFortress.build(world)
	AsterCanyonGuardrails.build(world)
	_build_canyon_boundary(world)
	return AsterRedCanyon.build(world)

static func _build_canyon_boundary(world: Node3D) -> void:
	var bounds := Node3D.new()
	bounds.name = "CanyonBoundary"
	world.add_child(bounds)
	for side: float in [-1, 1]:
		AsterArt.collider(bounds, Vector3(0.5, 70, ARENA_EDGE + FAR_EDGE + 2.0), Vector3(side * ARENA_EDGE, 8, (FAR_EDGE - ARENA_EDGE) * 0.5), AsterArt.SOLID)
	for edge: float in [-ARENA_EDGE, FAR_EDGE]:
		AsterArt.collider(bounds, Vector3(ARENA_EDGE * 2.0 + 2.0, 70, 0.5), Vector3(0, 8, edge), AsterArt.SOLID)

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

static func surface_height(x: float, z: float) -> float:
	return AsterRedCanyon.height(x, z)

static func ramp_point(wall: AsterStructure, depth: float) -> Vector3:
	var fraction := clampf((RAMP_START - depth) / (RAMP_START - RAMP_END), 0.0, 1.0)
	return wall.global_position - wall.outward * depth + Vector3.UP * wall.ceiling * fraction

static func ramp_depth(wall: AsterStructure, at: Vector3) -> float:
	return -(at - wall.global_position).dot(wall.outward)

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
