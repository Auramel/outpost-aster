class_name AsterBug
extends CharacterBody3D

signal died(bug: AsterBug)

enum Kind { GROUND, FLYER, TANK, CATAPULT, KAMIKAZE, TRANSPORTER, RAM, SHOOTER, SUPER_TANK, REAPER, STARBREAKER, THUNDERWING, STORMCALLER }

const Zone = AsterDamage.Zone

class Organ:
	var zone: int
	var hp: float
	var max_hp: float
	var visuals: Array[MeshInstance3D]

class DirectPart:
	var visual: MeshInstance3D
	var surface: TriangleMesh
	var box: AABB
	var organ := -1

const SURFACE_SCALE := 1024.0
static var _surfaces: Dictionary[Mesh, TriangleMesh] = {}
static var _bounds: Dictionary[int, BoxShape3D] = {}
var _parts: Array[DirectPart] = []
var _direct_area := Area3D.new()

const ATTACK_REACH := 1.25
const ENGINEER_NOTICE_RANGE := 4.2
const WINDUP_TIME := 0.21
const STRIKE_TIME := 0.25
const FALL_TIME := 0.42

var rig: RefCounted
var veil_source: AsterBug
var veil_radius := 0.
var jamming := false
var _spacing_slot := -1
var _spacing_points := PackedVector3Array()
var hp: float:
	set(value):
		var changed := (hp > 0.) != (value > 0.)
		hp = value
		if changed and _spacing_slot >= 0:
			_spacing_points[_spacing_slot] = global_position if hp > 0. else Vector3.INF
var max_hp: float
var generation := 0:
	set(value):
		if generation != value:
			_forget_spacing()
		generation = value
var motion_goal := Vector3.INF
var kind: Kind
var transport: AsterFlyingBug
var awards_kill := true
var killed_by: Node3D
var _burn_source: Node3D
var _burn_left := 0.0
var _burn_tick_left := 0.0
var state: StringName = &"front"
var wall: AsterStructure
var _power: float
var _zone_armor: PackedFloat32Array
var _organs: Array[Organ] = []
var _leg_damage := 0.0
var _tail_disabled := false
var _speed: float
var _formation_offset := Vector2.ZERO
var _entry := PackedVector3Array()
var _entry_index := 0
var _march_anchor := Vector3.INF
var _march_check := 0.
var _march_retries := 0
var _confined_entry_points := 0
var march_scale := 1.0
var horde_number := 0
var lethal_area := false
var _march_exit_z := 0.0
var _rock_block_time := 0.0
var _ground_director: AsterAssault
var _sand: AsterRedCanyon.SandStep
var _sand_capsule := Vector4.ZERO
var _sand_legacy := false
var _sand_normal := Vector3.ZERO
var _sand_stride := 0.0
var _detached_shell := false
var _walk_end := Vector3.INF
var _walk_state: StringName
var _detour := PackedVector3Array()
var _detour_index := 0
var _detour_goal := Vector3.INF
var _game: Node
var _balance: AsterBalance
var _look := Node3D.new()
var _shell_parts: Array[MeshInstance3D] = []
var _close_view := false
var _thermal := false
var _legs: Array[Node3D] = []
var _jaws: Array[Node3D] = []
var _shell: MeshInstance3D
var _tail := Node3D.new()
var _sting: Node3D
var _forks: Array[Node3D] = []
var _phase := 0.0
var _flash := 0.0
var _hit_recoil := Vector3.ZERO
# The broad-phase area stays on _look and follows every physics tick.
# Joints have no physics children. Consume their latest phase on demand.
# Shared, absolute local channels. Only the time and selected clip are per actor.
const SUPPORT := preload("res://assets/art/models/fauna/support.res")
var _run_clip: Animation
var _melee_clip: Animation
var _fall_clip: Animation
var _pose_clip: Animation
var _pose_time := 0.
var _melee_strike := false
var _pending_joints := false
var _defer_support := false
var _joint_moving := false
var _joint_carried := false
var _joint_windup := 0.
var _joint_strike := 0.
var _run_cycle := 0
var _stride_phase := 0.0
var _stride_weight := 0.0
var _death_left := 0.0
var _fall_time := FALL_TIME
var _wounds: Array[MeshInstance3D] = []
var _next_wound := 0
var _bleed_time := 0.0
var _drip_timer := 0.0
var _ground_tilt := Vector2.ZERO
var _windup_left := 0.0
var _strike_left := 0.0
var _attack_target: Node
var _attack_contact := false
var _chassis_lift := 0.0
var _attack := 0.25
var _updated := 0.0
var _ramp_turret: AsterTurret
var _past_outwork := false
var _breached_outwork: AsterStructure
var _cross_blocked := 0.0
var _transit_return := PackedVector3Array()
var _transit_index := 0
var _landing_stun := 0.0
var _airborne_corpse := false
var _sight_left := 0.0
var _player_visible := false
var _last_seen_player := Vector3.INF
var _player_search_left := 0.0

# The assault and its bodies share this packed array until the next grid
# revision. Only the main thread writes. Local transform notifications are
# synchronous, including move_and_collide, transport and explicit teleports.
func _track_spacing(points: PackedVector3Array, slot: int) -> void:
	# Only the two original walkers have a standalone vertical probe.
	# Special bodies join the sand solver once a batch is available.
	if _sand == null and not _sand_legacy and _sand_capsule != Vector4.ZERO \
			and points.size() >= AsterAssault.WALK_BATCH_MIN and _game.has_meta(AsterRedCanyon.SAND_STEP):
		_sand = _game.get_meta(AsterRedCanyon.SAND_STEP)
	_spacing_points = points
	if _spacing_slot < 0:
		set_notify_local_transform(true)
	_spacing_slot = slot

func _forget_spacing() -> void:
	_walk_end = Vector3.INF
	_sand_normal = Vector3.ZERO
	if _spacing_slot >= 0:
		_spacing_points[_spacing_slot] = Vector3.INF
		_spacing_slot = -1
		_spacing_points = PackedVector3Array()
		set_notify_local_transform(false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED:
		if _spacing_slot >= 0 and hp > 0.:
			_spacing_points[_spacing_slot] = global_position
	elif what == NOTIFICATION_EXIT_TREE:
		_forget_spacing()

func setup(game: Node, enemy_kind: Kind, formation_offset: Vector2) -> void:
	generation += 1
	motion_goal = Vector3.INF
	_game = game
	_balance = game.balance
	kind = enemy_kind
	_zone_armor = _balance.bug_armor(kind)
	_formation_offset = formation_offset
	max_hp = _balance.ground_hp
	hp = max_hp
	_power = _balance.ground_damage
	_speed = _balance.ground_speed
	collision_layer = AsterArt.ENEMY
	collision_mask = AsterArt.SOLID | AsterArt.TANK
	floor_snap_length = 0.20
	_build_hitbox()
	_sand_legacy = kind == Kind.GROUND or kind == Kind.SHOOTER
	if _sand_legacy and game.has_meta(AsterRedCanyon.SAND_STEP):
		_sand = game.get_meta(AsterRedCanyon.SAND_STEP)
	add_child(_look)
	add_to_group(&"wall_occupants")
	_build_shell()
	var family: String = AsterFaunaModels.FAMILIES[kind]
	var run := family + "_run_planted_loop"
	if SUPPORT.has_animation(run):
		_run_clip = SUPPORT.get_animation(run)
		_melee_clip = SUPPORT.get_animation(family + "_melee_planted")
		_fall_clip = SUPPORT.get_animation(family + "_death_planted")
	_build_target()
	_phase = float(get_instance_id() % 37)
	_stride_phase = fmod(_phase * 0.27, 1.0)
	_sight_left = fmod(_phase, 7.0) * 0.018

func _build_hitbox() -> void:
	var hitbox := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	var standard := AsterRedCanyon.SandStep.STANDARD
	capsule.radius = standard.x
	capsule.height = standard.y
	hitbox.shape = capsule
	hitbox.position.y = standard.z
	add_child(hitbox)
	_set_sand_capsule(hitbox)

func _set_sand_capsule(body: CollisionShape3D) -> void:
	var shape := body.shape as CapsuleShape3D
	_sand_capsule = Vector4(shape.radius, shape.height, body.position.y, body.position.z)
	_walk_end = Vector3.INF
	_sand_normal = Vector3.ZERO

func _build_shell() -> void:
	_shell = _new_part(_look, &"Body", &"bug")
	_build_jaws()
	_shell.lod_bias = 0.76
	_tail.position = Vector3(0.0, 0.67, 0.57)
	_look.add_child(_tail)
	var tail_model := _new_part(_tail, &"Tail", &"bug_tail", Vector3.ZERO, Vector3.ONE, false, &"bug_tail")
	tail_model.lod_bias = 0.78
	_sting = Node3D.new()
	_sting.position = Vector3(0.0, 0.48, 0.51)
	_tail.add_child(_sting)
	var sting_model := _new_part(_sting, &"Sting", &"bug_sting", Vector3.ZERO, Vector3.ONE, false, &"bug_sting")
	sting_model.lod_bias = 0.78
	var tail_parts: Array[MeshInstance3D] = [tail_model, sting_model]
	if kind == Kind.GROUND:
		for sign_x: float in [-1.0, 1.0]:
			var fork := _hinge(_sting, Vector3(.035 * sign_x, .744, -1.12))
			_forks.append(fork)
			tail_parts.append(_new_part(fork, &"Fork", &"caudal_lancet", Vector3.ZERO,
				Vector3(sign_x, 1, 1), false, &"bug_sting"))
	_register_organ(Zone.TAIL, _balance.tail_hp, tail_parts)
	for side: float in [-1.0, 1.0]:
		var foot_mesh: StringName = &"leg_left" if side < 0.0 else &"leg_right"
		var claw_mesh: StringName = &"claw_left" if side < 0.0 else &"claw_right"
		var sockets: Array[Vector3] = [
			Vector3(side * 0.260, 0.538, -0.535),
			Vector3(side * 0.315, 0.579, -0.155),
			Vector3(side * 0.295, 0.573, 0.403),
		]
		for index in range(sockets.size()):
			var joint := Node3D.new()
			joint.position = sockets[index]
			_look.add_child(joint)
			_legs.append(joint)
			var part := claw_mesh if index == 0 else foot_mesh
			var module: StringName = [&"Fore", &"Mid", &"Hind"][index]
			var limb := _new_part(joint, module, part, Vector3.ZERO, Vector3(side, 1, 1), false, part)
			limb.lod_bias = 0.72
			_register_organ(Zone.LEG, _balance.leg_hp, [limb])

func _new_part(parent: Node3D, module: StringName, node_name: StringName,
		at := Vector3.ZERO, size := Vector3.ONE, shadows := true, legacy := &"") -> MeshInstance3D:
	var part := AsterFaunaModels.attach(kind, parent, module, node_name, at, size, shadows, legacy)
	if not _surfaces.has(part.mesh):
		_surfaces[part.mesh] = _direct_surface(part.mesh)
	var piece := DirectPart.new()
	piece.visual = part
	piece.surface = _surfaces[part.mesh]
	piece.box = part.mesh.get_aabb()
	_parts.append(piece)
	if module in AsterFaunaModels.SHELLS:
		_shell_parts.append(part)
	return part

# Joint positions are traversed by _build_target. Only the child mesh is mirrored.
func _hinge(parent: Node3D, at: Vector3) -> Node3D:
	var joint := Node3D.new()
	joint.position = at
	parent.add_child(joint)
	return joint

func _build_jaws(head: Node3D = null) -> void:
	var socket: Vector3 = AsterFaunaModels.JAWS[kind]
	for side: float in [-1, 1]:
		var joint := Node3D.new()
		joint.position = socket * Vector3(side, 1, 1)
		if head == null:
			_look.add_child(joint)
		else:
			joint.position -= head.position
			head.add_child(joint)
		_jaws.append(joint)
		_new_part(joint, &"Jaw", &"mandible", Vector3.ZERO, Vector3(side, 1, 1), false)

func _pose_jaws(openness: float, impact: float) -> void:
	var pitch := .035 * sin(_phase * 1.23) + openness * .087
	var yaw := -.10 - openness * .26 + impact * .20
	_jaws[0].rotation = Vector3(pitch, -yaw, 0)
	_jaws[1].rotation = Vector3(pitch, yaw, 0)

func set_entry_path(points: PackedVector3Array, confined_points := 0) -> void:
	if not points.is_empty():
		_entry = points
		_entry_index = 0
		_confined_entry_points = confined_points
		_march_exit_z = global_position.z - AsterRedCanyon.CAVE_THROAT_DEPTH
		march_scale = 1.0
		state = &"incoming"

func hit_point() -> Vector3:
	return global_position + Vector3.UP * 0.64

func _register_organ(zone: int, strength: float, visuals: Array[MeshInstance3D]) -> void:
	var organ := Organ.new()
	organ.zone = zone
	organ.hp = strength
	organ.max_hp = strength
	organ.visuals = visuals
	for piece in _parts:
		if piece.visual in visuals:
			piece.organ = _organs.size()
	_organs.append(organ)

# Read meshes on the main thread. Each worker only sees its own detached
# arrays and TriangleMesh. Publish the cache after all tasks have returned.
class OpeningSurfaces:
	var _tasks: Array[int] = []
	var _ready: Dictionary[Mesh, TriangleMesh] = {}

	func _init() -> void:
		for family in [Kind.FLYER, Kind.GROUND]:
			for mesh: Mesh in AsterFaunaModels.parts(family).values():
				if AsterBug._surfaces.has(mesh) or _ready.has(mesh):
					continue
				var tree := TriangleMesh.new()
				var build := AsterBug._build_surface.bind(tree, AsterBug._buffers(mesh))
				_tasks.append(WorkerThreadPool.add_task(build))
				_ready[mesh] = tree

	func finish() -> void:
		for task in _tasks:
			WorkerThreadPool.wait_for_task_completion(task)
		AsterBug._surfaces.merge(_ready)

static func _buffers(mesh: Mesh) -> Array[Array]:
	var buffers: Array[Array] = []
	for i in mesh.get_surface_count():
		buffers.append(mesh.surface_get_arrays(i))
	return buffers

static func _direct_surface(mesh: Mesh) -> TriangleMesh:
	var surface := TriangleMesh.new()
	_build_surface(surface, _buffers(mesh))
	return surface

static func _build_surface(surface: TriangleMesh, buffers: Array[Array]) -> void:
	# TriangleMesh snaps input vertices to a fixed grid. Build from the raw
	# indexed buffers in smaller units to preserve thin edges and normals.
	var faces := PackedVector3Array()
	for arrays in buffers:
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if arrays[Mesh.ARRAY_INDEX] == null:
			faces.append_array(vertices)
		else:
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var offset := faces.size()
			faces.resize(offset + indices.size())
			for index in indices.size():
				faces[offset + index] = vertices[indices[index]]
	surface.create_from_faces(Transform3D.IDENTITY.scaled(Vector3.ONE * SURFACE_SCALE) * faces)

func _setup_anubis() -> void:
	var stats := _balance.anubis_stats[kind - Kind.REAPER]
	max_hp = stats.x
	hp = max_hp
	_speed = stats.y
	_power = stats.z
	for organ in _organs:
		var key: String = rig.organ_key(organ)
		var fraction := _balance.anubis_leg_fraction if organ.zone == Zone.LEG else _balance.anubis_organ_fraction
		if key.begins_with("egg"):
			fraction = .045
		elif key.begins_with("Fan"):
			fraction = .095
		organ.max_hp = max_hp * fraction
		organ.hp = organ.max_hp

func veil_core_squared() -> float:
	var core := veil_radius * _balance.veil_core_fraction
	return core * core

func turret_visible() -> bool:
	if hp <= 0. or state == &"burrowing":
		return false
	if not is_instance_valid(veil_source) or veil_source.hp <= 0. or veil_source.veil_radius <= 0.:
		return true
	return global_position.distance_squared_to(veil_source.global_position) >= veil_source.veil_core_squared()

func _build_target() -> void:
	if rig != null and not _bounds.has(kind):
		var proxy_bounds := BoxShape3D.new()
		proxy_bounds.size = rig.extent() * 2.
		_bounds[kind] = proxy_bounds
	# Enclose the full sweep of each joint once, in rig space. Only this
	# coarse box moves in physics. It can never confirm a direct contact.
	if not _bounds.has(kind):
		var extent := Vector3.ZERO
		for piece in _parts:
			var visual := piece.visual
			var box := visual.transform * piece.box
			var reach := box.position.abs().max(box.end.abs())
			var joint := visual.get_parent_node_3d()
			if joint != _look:
				var radius := reach.length()
				while joint.get_parent_node_3d() != _look:
					radius += joint.position.length()
					joint = joint.get_parent_node_3d()
				if kind == Kind.KAMIKAZE and joint == _tail:
					radius *= 1.125 # sac pulse during a dive
				reach = joint.position.abs() + Vector3.ONE * radius
			elif piece.organ >= 0:
				reach = Vector3.ONE * reach.length() # rotating quills
			extent = extent.max(reach)
		var shape := BoxShape3D.new()
		shape.size = extent * 2.0
		_bounds[kind] = shape
	_direct_area.collision_layer = AsterArt.BUG_ORGAN
	_direct_area.collision_mask = 0
	_direct_area.monitoring = false
	_direct_area.monitorable = false
	_direct_area.set_meta(&"target", self)
	var proxy := CollisionShape3D.new()
	proxy.shape = _bounds[kind]
	_direct_area.add_child(proxy)
	_look.add_child(_direct_area)

func direct_contact(from: Vector3, to: Vector3) -> Dictionary:
	sync_joints()
	var closest := {}
	if hp <= 0.0 or not _look.is_visible_in_tree():
		return closest
	for piece in _parts:
		if not piece.visual.is_visible_in_tree():
			continue
		var placement := piece.visual.global_transform
		if (placement * piece.box).intersects_segment(from, to) == null:
			continue
		var inverse := placement.basis.inverse()
		var start := inverse * (from - placement.origin)
		var end := inverse * (to - placement.origin)
		var hit := piece.surface.intersect_segment(start * SURFACE_SCALE, end * SURFACE_SCALE)
		if hit.is_empty():
			continue
		var point := placement * (Vector3(hit.position) / SURFACE_SCALE)
		if point.distance_squared_to(from) > to.distance_squared_to(from):
			continue
		var normal := (inverse.transposed() * Vector3(hit.normal)).normalized()
		if normal.dot(to - from) > 0.0:
			normal = -normal
		closest = {"collider":self, "collider_id":get_instance_id(), "rid":get_rid(), "shape":0,
			"position":point, "normal":normal, "face_index":hit.face_index, "surface":piece.visual, "organ":piece.organ}
		to = point
	return closest

func is_tank() -> bool:
	return kind == Kind.TANK or kind == Kind.SUPER_TANK

func hit_zone(hit: Vector3, normal: Vector3) -> int:
	var local := _look.to_local(hit)
	var facing := (_look.global_basis.inverse() * normal).normalized()
	if facing.y < -0.45:
		return Zone.BELLY
	if facing.y > 0.50:
		return Zone.BACK
	var head_line := -0.62 if is_tank() else -0.32
	if local.z < head_line and facing.z < -0.36:
		return Zone.HEAD
	if absf(facing.x) > 0.46 and local.y < (0.53 if is_tank() else 0.37):
		return Zone.JOINT
	return Zone.SIDE

func damage(amount: float, hit := Vector3.INF, normal := Vector3.UP, penetration := 0.0, organ_index := -1, area_damage := false, source: Node3D = null, surface: MeshInstance3D = null) -> bool:
	if hp <= 0.0 or amount <= 0.0:
		return false
	sync_joints()
	var organ: Organ = _organs[organ_index] if organ_index >= 0 and organ_index < _organs.size() else null
	var zone := Zone.BODY
	if organ != null:
		zone = organ.zone
	elif hit.is_finite() and not area_damage:
		zone = hit_zone(hit, normal)
	var dealt := AsterDamage.after_armor(amount, _zone_armor[zone], penetration)
	var glanced := hit.is_finite() and not area_damage and dealt <= amount * AsterDamage.MIN_FRACTION
	hp = maxf(0.0, hp - dealt)
	if organ != null and organ.hp > 0.0 and (hp > 0.0 or zone == Zone.WING):
		_damage_organ(organ, dealt)
	if hit.is_finite():
		if glanced:
			var contact := _shell_contact(hit, normal) if surface == null and organ == null else hit
			_game.effects.ricochet(contact, normal)
		else:
			_flash = 0.16
			_hit_recoil = -(global_basis.transposed() * normal)
			if organ == null:
				_add_wound(hit, normal, surface)
			_game.bug_fx.spray(hit + normal * 0.036, normal, hp == 0.0)
	if hp <= 0.0:
		killed_by = source
		lethal_area = area_damage
		_finish_death()
	return glanced

func _shell_contact(hit: Vector3, normal: Vector3) -> Vector3:
	# Movement capsules can sit underneath the visible carapace.
	var bounds := _shell.get_aabb()
	var radii := (bounds.size * 0.5).max(Vector3.ONE * 0.001)
	var center := bounds.get_center()
	var offset := (_shell.to_local(hit) - center) / radii
	if offset.length_squared() >= 1.0:
		return hit
	var local_normal := _shell.global_basis.inverse() * normal
	var axis := local_normal.abs().max_axis_index()
	offset[axis] = 0.0
	offset[axis] = signf(local_normal[axis]) * sqrt(maxf(0.0, 1.0 - offset.length_squared()))
	var surface := _shell.to_global(center + offset * radii)
	return hit + (surface - hit).limit_length(0.70) if (surface - hit).dot(normal) > 0.0 else hit

func _damage_organ(organ: Organ, amount: float) -> void:
	var previous := organ.hp
	organ.hp = maxf(0.0, previous - amount)
	if rig != null:
		if organ.zone == Zone.LEG:
			_leg_damage = minf(1., _leg_damage + (previous - organ.hp) / organ.max_hp * .20)
		if organ.hp <= 0.:
			rig.disable(organ)
		_organ_hit(organ)
		return
	if organ.zone == Zone.LEG:
		_leg_damage += (previous - organ.hp) / organ.max_hp / _legs.size()
	_organ_hit(organ)
	if organ.hp > 0.0:
		return
	for visual in organ.visuals:
		visual.hide()
	if organ.zone == Zone.TAIL:
		_tail_disabled = true
	elif organ.zone == Zone.SAC or organ.zone == Zone.WING:
		hp = 0.0

func _organ_hit(_organ: Organ) -> void:
	pass

func set_thermal(material: ShaderMaterial) -> void:
	_thermal = material != null
	for piece in _parts:
		piece.visual.material_override = material
	if not _thermal and _close_view:
		_apply_shell_finish()

func _finish_death() -> void:
	sync_joints()
	if _detached_shell:
		_shell.top_level = false
		_shell.transform = Transform3D.IDENTITY
		_detached_shell = false
	if _thermal:
		set_thermal(null)
	_direct_area.set_deferred(&"collision_layer", 0)
	remove_from_group(&"wall_occupants")
	set_deferred(&"collision_layer", 0)
	_airborne_corpse = state == &"carried" or state == &"transport_fall"
	if state == &"carried":
		_game.passenger_changed.emit()
	if _airborne_corpse:
		_fall_time = 1.2
	_death_left = _fall_time
	set_physics_process(true)
	_on_death()
	died.emit(self)

func _on_death() -> void:
	pass

func begin_carry() -> void:
	_sand_stride = 0.0
	march_scale = 1.0
	state = &"carried"
	velocity = Vector3.ZERO
	wall = null
	_game.passenger_changed.emit()

func release_from_transport(carry_velocity: Vector3, stun: float) -> void:
	transport = null
	state = &"transport_fall"
	velocity = carry_velocity
	_landing_stun = stun
	_game.passenger_changed.emit()

func _add_wound(hit: Vector3, normal: Vector3, surface: MeshInstance3D) -> void:
	var patch: MeshInstance3D
	if _wounds.size() < 2:
		patch = AsterBugFX.wound(_look)
		_wounds.append(patch)
	var slot := _next_wound % _wounds.size()
	patch = _wounds[slot]
	_next_wound = slot + 1
	# Keep the decal on the visible body in local space as the actor flinches.
	var contact := _look.to_local(hit if surface != null else _shell_contact(hit, normal))
	if patch.get_parent() != _look:
		patch.reparent(_look, false)
	var outward := (_look.global_basis.inverse() * normal).normalized()
	if outward.is_zero_approx():
		outward = Vector3.UP
	var up := Vector3.RIGHT if absf(outward.y) > 0.92 else Vector3.UP
	var size := randf_range(0.24, 0.38)
	patch.transform = Transform3D(
		Basis.looking_at(-outward, up).rotated(outward, randf_range(-PI, PI)).scaled_local(Vector3.ONE * size),
		contact + outward * .017)
	if surface != null and surface != _shell:
		patch.reparent(surface)
	_bleed_time = 1.30
	_drip_timer = 0.065

func _bleed(delta: float) -> void:
	if _bleed_time <= 0.0:
		return
	_bleed_time -= delta
	_drip_timer -= delta
	if _drip_timer <= 0.0:
		_drip_timer = 0.14
		sync_joints()
		_game.bug_fx.drip(_wounds[_next_wound - 1].global_position, velocity)

func ignite(source: Node3D = null) -> void:
	if hp <= 0.0:
		return
	if _burn_left <= 0.0:
		_burn_tick_left = maxf(0.01, _balance.incendiary_tick_period)
	_burn_source = source
	_burn_left = _balance.incendiary_duration

func _tick_burn(delta: float) -> void:
	if _burn_left <= 0.0:
		return
	_burn_tick_left -= minf(delta, _burn_left)
	_burn_left = maxf(0.0, _burn_left - delta)
	if _burn_tick_left > 0.00001:
		return
	var period := maxf(0.01, _balance.incendiary_tick_period)
	var ticks := 1 + floori(maxf(0.0, -_burn_tick_left) / period)
	_burn_tick_left += period * ticks
	_game.effects.burning_chitin(hit_point(), velocity)
	damage(_balance.incendiary_tick_damage * ticks, Vector3.INF, Vector3.UP, INF, -1, false, _burn_source)

# A diving or passing insect can cross the camera near plane. Keep the
# original two-sided finish in reach of the eye, even during the death fall.
func _process(_delta: float) -> void:
	sync_joints()
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var close := global_position.distance_squared_to(camera.global_position) < (49.0 if _close_view else 36.0)
	if close == _close_view:
		return
	_close_view = close
	if not _thermal:
		_apply_shell_finish()

func _apply_shell_finish() -> void:
	if rig != null:
		rig.apply_shell_finish(_close_view)
		return
	var finish := AsterFaunaModels.inside_finish(kind) if _close_view else null
	for part in _shell_parts:
		part.material_override = finish

# The shell mesh is at the rig origin. Leave the live broad-phase proxy,
# wounds and other physics consumers on _look. Only the rendered body and
# its joints wait for a frame, a damage event or a precise ray query.
func _detach_shell() -> void:
	for child in _look.get_children():
		if child == _tail or child in _jaws or child in _legs:
			child.reparent(_shell, false)
	_shell.top_level = true
	_detached_shell = true

func _physics_process(delta: float) -> void:
	if hp <= 0.0:
		_death_left -= delta
		if _death_left <= 0.0:
			queue_free()
		else:
			_update_fall(delta)
			_bleed(delta)
		return
	if _game.lost:
		return
	if _burn_left > 0.:
		_tick_burn(delta)
		if hp <= 0.0:
			return
	if _attack != 0.:
		_attack = maxf(0.0, _attack - delta)
	if _windup_left != 0.:
		_windup_left = maxf(0.0, _windup_left - delta)
	if _strike_left != 0.:
		_strike_left = maxf(0.0, _strike_left - delta)
	if _strike_left == 0.:
		_melee_strike = false
	_attack_contact = false
	if _flash != 0.:
		_flash = maxf(0.0, _flash - delta)
	if _bleed_time > 0.:
		_bleed(delta)
	_update_player_sight(delta)
	if _ground_director != null:
		if not _detached_shell and _ground_director._dense_march:
			_detach_shell()
		_ground_director.ground_ticks += 1
	_move(delta)
	if not _attack_contact:
		_attack_target = null
		_windup_left = 0.0
	_update_pose(delta)

func is_ground_target() -> bool:
	return hp > 0.0 and state != &"burrowing" and not is_airborne() and state != &"carried" and state != &"transport_fall"

func is_heavy() -> bool:
	return is_tank() or kind == Kind.RAM or kind == Kind.CATAPULT or kind == Kind.STARBREAKER

func is_rocket_target() -> bool:
	return is_ground_target() and global_position.z >= AsterTerrain.FRONT_APPROACH_Z \
		and (state != &"incoming" or _entry_index >= _confined_entry_points)

func can_throw_rock() -> bool:
	return kind == Kind.CATAPULT and not _tail_disabled

func body_armor() -> float:
	return _zone_armor[Zone.BODY]

func is_airborne() -> bool:
	return false

func player_sight_range() -> float:
	var reach := _balance.air_sight_range if is_airborne() else _balance.ground_sight_range
	var lit: bool = _game.player.flashlight.visible or _game.player._firing_visual > 0.
	return _game.daylight.visual_range(reach, false, lit)

func _update_player_sight(delta: float) -> void:
	var player: AsterPlayer = _game.player
	if not player.alive or state == &"carried" or state == &"launch":
		_player_visible = false
		_player_search_left = 0.0
		return
	_player_search_left = maxf(0.0, _player_search_left - delta)
	_sight_left -= delta
	if _sight_left > 0.0:
		return
	_sight_left = 0.13
	var range_limit := player_sight_range()
	if _player_visible:
		range_limit *= _balance.sight_tracking_multiplier
	_player_visible = _can_see_player(range_limit)
	if _player_visible:
		_last_seen_player = player.global_position
		_player_search_left = _balance.player_search_time

func _can_see_player(reach: float) -> bool:
	var player: AsterPlayer = _game.player
	var from := hit_point()
	var point := player.global_position + Vector3.UP * (.29 if player.prone else 0.56 if player.crouching else 0.92)
	if not player.alive or from.distance_squared_to(point) > reach * reach:
		return false
	return AsterArt.ray(get_world_3d(), from, point, AsterArt.SOLID | AsterArt.ACCESS).is_empty()

func _update_fall(delta: float) -> void:
	if _airborne_corpse:
		velocity.y -= 18.0 * delta
		move_and_slide()
	if _fall_clip != null and (not _airborne_corpse or is_on_floor()):
		_pose_clip = _fall_clip
		_pose_time = .20 + minf(FALL_TIME, _fall_time - _death_left)
		_apply_support()
		if (kind == Kind.GROUND or kind == Kind.SHOOTER) and is_physics_processing() and Engine.is_in_physics_frame():
			_pending_joints = true
		else:
			_write_support()
		return
	var fall := 1.0 - _death_left / _fall_time
	_look.rotation.z = fall * fall * 1.39
	_look.position.y = -fall * 0.36
	_tail.rotation.x = move_toward(_tail.rotation.x, 0.48, delta * 2.8)
	_sting.rotation.x = move_toward(_sting.rotation.x, -0.47, delta * 3.0)

func _move(delta: float) -> void:
	if state == &"carried":
		return
	if state == &"transport_fall" or state == &"transport_stun":
		_land_from_transport(delta)
		return
	if (_player_search_left <= 0.0 or not _engage_player(delta)) and not (state == &"inside" and _engage_engineer(delta)):
		match state:
			&"incoming":
				_follow_entry(delta)
			&"front":
				_seek_front(delta)
			&"approach":
				_approach_wall(delta)
			&"cross":
				_cross_wall(delta)
			&"return_to_transit":
				_return_to_transit(delta)
			&"ledge":
				_ledge(delta)
			&"drop":
				_drop(delta)
			&"inside":
				_attack_core(delta)
			&"ramp":
				_attack_platform(delta)

func _land_from_transport(delta: float) -> void:
	if state == &"transport_fall":
		_sand_normal = Vector3.ZERO
		velocity.y -= 18.0 * delta
		move_and_slide()
		if not is_on_floor():
			return
		state = &"transport_stun"
		velocity = Vector3.ZERO
		return
	_landing_stun = maxf(0.0, _landing_stun - delta)
	if _landing_stun > 0.0:
		return
	_resume_ground_assault()

func _resume_ground_assault() -> void:
	state = &"front" if global_position.z >= AsterTerrain.FRONT_Z or global_position.y < _game.core.global_position.y - 0.5 else &"inside"
	_past_outwork = state == &"inside" or global_position.z < AsterCanyonFortress.perimeter_depth(global_position.x) - 0.6
	if global_position.y > AsterTerrain.surface_height(global_position.x, global_position.z) + 0.6:
		var floor_hit := AsterArt.ray(get_world_3d(), global_position + Vector3.UP * 0.25, global_position + Vector3.DOWN * 0.28, AsterArt.SOLID)
		if not floor_hit.is_empty():
			var section := AsterArt.hit_target(floor_hit.collider) as AsterStructure
			if section != null and not section.is_core:
				wall = section
				state = &"ledge"

func _march_factor() -> float:
	if march_scale <= 1.0 or _entry_index < _confined_entry_points or hp < max_hp or _leg_damage > 0.0:
		return 1.0
	var at := global_position
	var weight := AsterBalance.march_weight(at.z, _march_exit_z)
	if weight > 0.0 and _game.player.alive:
		var reach := AsterBalance.MARCH_COMBAT_RADIUS
		weight *= smoothstep(reach, reach + 30.0, at.distance_to(_game.player.global_position))
	return lerpf(1.0, march_scale, weight)

func _follow_entry(delta: float) -> void:
	if horde_number > 0 and _entry_index >= _confined_entry_points and global_position.z > AsterTerrain.FRONT_APPROACH_Z:
		_march_check -= delta
		if _march_check <= 0.:
			_march_check = 2.
			var at := global_position
			# Sliding against a slope can alternate between two detours and
			# reset the per-collision timer without making net progress.
			if at.distance_squared_to(_march_anchor) < 1. and _leg_speed_factor() > 0.:
				_march_retries += 1
				var path: PackedVector3Array = _game.assault.horde.escape(self, _rock_clearance(), _march_retries)
				if not path.is_empty():
					_entry = path
					_entry_index = 0
					_confined_entry_points = 0
					_detour = PackedVector3Array([path[0]])
					_detour_index = 0
					_detour_goal = path[0]
			else:
				_march_retries = 0
			_march_anchor = at
	var goal := _entry[_entry_index]
	var arrival_squared := 0.13 if _entry_index < _confined_entry_points else 0.25
	# On open slopes an elongated tank capsule may straddle a bend without
	# its centre reaching the pin. Keep precision at cave throats and exits.
	if is_tank() and _entry_index >= _confined_entry_points and _entry_index + 1 < _entry.size():
		var reach := minf(1.48, _rock_clearance() + .43)
		arrival_squared = reach * reach
	if _walk(goal, delta, arrival_squared, _march_factor()):
		_entry_index += 1
		if _entry_index >= _entry.size():
			state = &"front"

func _choose_wall(inner_only := false) -> AsterStructure:
	var best := INF
	var chosen: AsterStructure
	var outside_outworks := not inner_only and not _past_outwork
	var x := global_position.x
	var tank := is_tank()
	for section: AsterStructure in _game.walls:
		if section.is_outwork != outside_outworks:
			continue
		var cost := absf(section.global_position.x - x)
		if tank and section.is_gate and not section.blocking:
			# The heavy shell cannot fit underneath the last beam of the freight ramp.
			cost += 70.0
		if section.blocking:
			cost += 7.0 + 3.5 * section.hp / section.max_hp
		if cost < best:
			best = cost
			chosen = section
	return chosen

func _seek_front(delta: float) -> void:
	_updated -= delta
	if not is_instance_valid(wall) or _updated <= 0.0:
		_updated = 0.44
		wall = _choose_wall()
	if not is_instance_valid(wall):
		_stop(delta)
		return
	var point := AsterArt.horizontal(global_position)
	var depth := maxf(AsterTerrain.FRONT_APPROACH_Z - AsterTerrain.FRONT_Z, _wall_standoff())
	var ready_line := _wall_point(depth + _formation_offset.y)
	if point.distance_to(AsterArt.horizontal(ready_line)) < 0.38:
		state = &"approach"
		return
	_walk(_wall_waypoint(ready_line), delta)

func _wall_waypoint(goal: Vector3) -> Vector3:
	var at := global_position
	if wall.is_gate and at.z >= wall.global_position.z - .20 and absf(at.x) > 1.14:
		var outer_edge := maxf(wall.global_position.z + 1.30, _game.outer_gate.global_position.z + 1.55)
		if at.z < outer_edge - .24:
			return Vector3(at.x, at.y, outer_edge)
		return Vector3(clampf(goal.x, -.85, .85), at.y, at.z)
	return goal

func _wall_point(depth: float) -> Vector3:
	var tangent := Vector3(wall.outward.z, 0, -wall.outward.x)
	var point := wall.global_position + wall.outward * depth + tangent * _formation_offset.x
	if wall.is_gate:
		point.x = clampf(point.x, -1.13, 1.13)
	return point

func _approach_wall(delta: float) -> void:
	if wall.blocking:
		_updated -= delta
		if _updated <= 0.0:
			_updated = 0.44
			var entry := _choose_wall()
			if is_instance_valid(entry) and not entry.blocking:
				wall = entry
				state = &"front"
				return
	var outside := _wall_point(_wall_standoff() + _formation_offset.y)
	var distance := AsterArt.horizontal(global_position - outside).length()
	if distance > 0.20:
		_walk(_wall_waypoint(outside), delta)
		return
	if not wall.blocking:
		if wall.hp > 0.0 and not wall.gate_open:
			_hit(wall)
		_cross_blocked = 0.0
		state = &"cross"
	else:
		_turn(-wall.outward, delta)
		_stop(delta)
		_hit(wall)

func _cross_wall(delta: float) -> void:
	var breach_depth := 2.4 if wall.is_gate else AsterStructure.INSIDE_CLEARANCE
	var inside := _wall_point(-breach_depth)
	if wall.blocking and (global_position - wall.global_position).dot(wall.outward) > -0.45:
		state = &"approach"
		return
	if AsterArt.horizontal(global_position - inside).length() <= 0.22:
		_past_outwork = true
		state = &"approach" if wall.is_outwork else &"inside"
		if wall.is_outwork:
			_breached_outwork = wall
			wall = _game.gate if wall.is_gate and not is_tank() else _choose_wall(true)
		elif not wall.is_gate and global_position.y < _game.core.global_position.y - .85:
			_recover_from_terrace()
		_updated = 0.0
		return
	if wall.hp > 0.0 and not wall.gate_open and not wall.blocking and global_position.distance_to(wall.global_position) < 1.2:
		_hit(wall)
	var remaining := AsterArt.horizontal(global_position - inside).length()
	_walk(inside, delta)
	if wall.is_gate:
		return
	if remaining - AsterArt.horizontal(global_position - inside).length() > .015:
		_cross_blocked = 0.0
	else:
		_cross_blocked += delta
		if _cross_blocked > .65:
			_recover_from_terrace()

func _recover_from_terrace() -> void:
	if is_tank():
		# Above the wing breach is an intact high retaining shelf. A tank
		# cannot advance up it or through the low ceiling in the transit.
		_past_outwork = false
		_breached_outwork = null
		state = &"front"
		_updated = 0.0
		return
	var exit_point := global_position
	if is_instance_valid(_breached_outwork) and not _breached_outwork.blocking:
		exit_point = _breached_outwork.global_position + _breached_outwork.outward * 2.45
	else:
		exit_point.z = maxf(exit_point.z, AsterCanyonFortress.perimeter_depth(exit_point.x) + 2.5)
	var approach := maxf(28.0, exit_point.z + 1.65)
	_transit_return = PackedVector3Array([exit_point, Vector3(exit_point.x, 0, approach),
		Vector3(0, 0, approach), _game.outer_gate.global_position + Vector3.BACK * 2.15])
	_transit_index = 0
	state = &"return_to_transit"

func _return_to_transit(delta: float) -> void:
	var point := _transit_return[_transit_index]
	if AsterArt.horizontal(global_position - point).length_squared() > .13:
		_walk(point, delta)
		return
	_transit_index += 1
	if _transit_index < _transit_return.size():
		return
	_past_outwork = false
	wall = _game.outer_gate
	state = &"approach"
	_updated = .44

func _ledge(delta: float) -> void:
	var turret := wall.nearest_turret(global_position)
	if turret != null and wall.blocking:
		_turn(-wall.outward, delta)
		_hit(turret)
		return
	var inside := wall.global_position - wall.outward * AsterStructure.INSIDE_CLEARANCE
	inside.y = global_position.y
	global_position = global_position.move_toward(inside, _speed * _leg_speed_factor() * delta)
	if global_position.distance_to(inside) < 0.10:
		state = &"drop"

func _drop(delta: float) -> void:
	var floor_y := AsterTerrain.surface_height(global_position.x, global_position.z)
	var ground := AsterArt.ray(get_world_3d(), global_position + Vector3.UP * .12,
		global_position + Vector3.DOWN * 8.0, AsterArt.SOLID)
	if not ground.is_empty() and AsterArt.hit_target(ground.collider) != wall:
		floor_y = (ground.position as Vector3).y
	global_position.y = move_toward(global_position.y, floor_y + .035, delta * 6.2)
	if global_position.y <= floor_y + .04:
		if (global_position - wall.global_position).dot(wall.outward) < 0.0:
			state = &"front" if wall.is_outwork else &"inside"
			_updated = 0.0
		else:
			state = &"approach"

func _attack_core(delta: float) -> void:
	if wall == _game.gate and global_position.y < _game.core.global_position.y - .30:
		var ramp_top := AsterRedCanyon.authored(Vector3(-8.0, 13.50, -7.80))
		ramp_top.x = clampf(global_position.x, -.50, .50)
		_walk(ramp_top, delta)
		return
	if _find_nearby_platform():
		return
	var core: AsterStructure = _game.core
	var face := core.closest_point(global_position + Vector3.UP * .70)
	face.y = core.global_position.y
	var direction := AsterArt.horizontal(face - global_position)
	if direction.length() <= _melee_reach():
		_turn(direction, delta)
		_stop(delta)
		_hit(core)
	else:
		_walk(_game.path_past_warehouse(global_position, face + Vector3.BACK * 0.73), delta)

func _find_nearby_platform() -> bool:
	var found: AsterTurret
	var closest := 10.24
	for turret: AsterTurret in _game.turrets:
		if not turret.direct_ramp or not is_instance_valid(turret.wall) or turret.hp <= 0.0 or turret.rebuilding:
			continue
		var foot := AsterTerrain.ramp_point(turret.wall, AsterTerrain.RAMP_START)
		var distance := global_position.distance_squared_to(foot)
		if distance < closest and AsterArt.ray(get_world_3d(), hit_point(), foot + Vector3.UP * .55, AsterArt.SOLID).is_empty():
			found = turret
			closest = distance
	if found == null:
		return false
	_ramp_turret = found
	state = &"ramp"
	return true

func _attack_platform(delta: float) -> void:
	var mount := _ramp_turret.wall
	var depth := AsterTerrain.ramp_depth(mount, global_position)
	var foot := AsterTerrain.ramp_point(mount, AsterTerrain.RAMP_START)
	if _ramp_turret.hp <= 0.0 or _ramp_turret.rebuilding:
		if global_position.y < 0.08:
			state = &"inside"
			return
		_move_on_platform(mount, depth, AsterTerrain.RAMP_START, delta)
		return
	if global_position.y < 0.08 and AsterArt.horizontal(global_position - foot).length() > 0.20:
		_walk(foot, delta)
		return
	var station_depth := 1.36
	if depth > station_depth + 0.08:
		_move_on_platform(mount, depth, station_depth, delta)
	else:
		var target := _ramp_turret.attack_position()
		_turn(target - global_position, delta)
		if AsterArt.ray(get_world_3d(), hit_point(), target, AsterArt.SOLID).is_empty():
			_hit(_ramp_turret)

func _move_on_platform(mount: AsterStructure, depth: float, destination: float, delta: float) -> void:
	var point := AsterTerrain.ramp_point(mount, move_toward(depth, destination, _speed * _leg_speed_factor() * delta * 0.72))
	_turn(point - global_position, delta)
	global_position = point + Vector3.UP * 0.035
	velocity = Vector3.ZERO

func _engage_player(delta: float) -> bool:
	if _player_search_left <= 0.0:
		return false
	var player: AsterPlayer = _game.player
	var point := player.global_position if _player_visible else _last_seen_player
	var offset := point - global_position
	if absf(offset.y) > 1.55:
		return false
	offset.y = 0.0
	var distance := offset.length_squared()
	var on_platform := state in [&"ramp", &"ledge", &"drop"]
	var reach := _melee_reach()
	if _player_visible and distance <= reach * reach and _can_see_player(reach + 1.1):
		_turn(offset, delta)
		if on_platform:
			velocity = Vector3.ZERO
		else:
			_stop(delta)
		_hit(player)
	elif on_platform or (not _player_visible and distance < 0.30):
		return false
	else:
		_walk(point, delta)
	return true

func _engage_engineer(delta: float) -> bool:
	if kind != Kind.GROUND:
		return false
	var robot: Node3D = _game.closest_support(global_position, ENGINEER_NOTICE_RANGE)
	if robot == null or absf(robot.global_position.y - global_position.y) > 1.2:
		return false
	if not AsterArt.ray(get_world_3d(), hit_point(), robot.attack_position(), AsterArt.SOLID | AsterArt.ACCESS).is_empty():
		return false
	var reach := _melee_reach()
	if global_position.distance_squared_to(robot.global_position) <= reach * reach:
		_turn(robot.global_position - global_position, delta)
		_stop(delta)
		_hit(robot)
	else:
		_walk(robot.global_position, delta)
	return true

func _melee_reach() -> float:
	return ATTACK_REACH

func _wall_standoff() -> float:
	return 1.02

func _hit(target_node: Node) -> void:
	_attack_contact = true
	if _attack_target == target_node:
		if _windup_left > 0.0:
			return
		_attack_target = null
		_strike_left = STRIKE_TIME
		_melee_strike = true
		var power := _power * _balance.claw_damage_factor if _tail_disabled else _power
		_apply_strike(target_node, power)
		return
	if _attack_target != null:
		_attack_target = null
		_windup_left = 0.0
	if _attack > 0.0:
		return
	_attack_target = target_node
	_windup_left = WINDUP_TIME
	var period := _balance.reaper_attack_period if kind == Kind.REAPER else _balance.bug_attack_period
	_attack = maxf(period, WINDUP_TIME + STRIKE_TIME)

func _apply_strike(target_node: Node, power: float) -> void:
	target_node.damage(power, _balance.melee_penetration)
	var contact := hit_point() - global_basis.z * 0.67
	var section := target_node as AsterStructure
	if section != null and not section.authored_section.is_empty():
		contact = section.closest_point(contact)
	elif section != null and not section.is_core:
		var local_contact := section.to_local(contact)
		var outside := section.to_local(global_position).z >= AsterStructure.WALL_CENTER
		local_contact.x = clampf(local_contact.x, -AsterStructure.WALL_LENGTH * 0.5, AsterStructure.WALL_LENGTH * 0.5)
		local_contact.z = AsterStructure.OUTER_FACE if outside else AsterStructure.OUTER_FACE - AsterStructure.WALL_DEPTH
		if section.is_gate:
			local_contact.z = AsterStructure.GATE_PANEL_DEPTH * (0.5 if outside else -0.5)
		contact = section.to_global(local_contact)
	var on_player := target_node is AsterPlayer
	if not on_player:
		_game.dust.impact(contact)

func _stop(delta: float) -> void:
	motion_goal = Vector3.INF
	_walk(global_position, delta)

func _walk(point: Vector3, delta: float, arrival_squared := 0.0, march := 1.0) -> bool:
	if _ground_director != null:
		_ground_director.ground_walks += 1
	motion_goal = point
	var at := global_position
	var confined := state == &"incoming" and _entry_index < _confined_entry_points
	var direction: Vector3
	var gait: Vector3
	var distance: float
	var can_detour: bool
	var outcome := 0.
	var speed_limit := _speed * _leg_speed_factor() * march
	if (_sand_legacy or (_spacing_slot >= 0 and _sand != null and _sand_capsule != Vector4.ZERO)) \
			and not confined and _detour_index >= _detour.size() and (
			state == &"incoming" or state == &"front" or state == &"approach" or state == &"inside"):
		var director: AsterAssault = _game.assault
		var plan: Basis
		# Only a continuing standard walk can commit inside the call. Keep
		# gameplay state here and leave new contacts and special poses alone.
		if _sand_legacy and _sand_normal != Vector3.ZERO and at == _walk_end and state == _walk_state \
				and state != &"inside" and _sand != null and _sand_capsule == AsterRedCanyon.SandStep.STANDARD \
				and _spacing_slot >= 0 and _spacing_points.size() >= AsterAssault.WALK_BATCH_MIN and director._sand_ready \
				and hp > 0. and _player_search_left <= 0. and _attack_target == null and at.z > AsterTerrain.FLANK_PASS_Z \
				and (at.z <= AsterRedCanyon.SandStep.WADI_WALK_END or (state == &"incoming" and at.z <= 590. and director._dense_march)):
			plan = director._spacing.walk_body(director._spacing_points, director._spacing_epoch,
				_spacing_slot, self, at, point, arrival_squared, speed_limit, delta, _sand_normal, generation, _sand._clearance)
			outcome = plan.z.z
			if outcome == 1.:
				director.sand_attempts += 1
				director.sand_applied += 1
				_sand_normal = plan.x
				_walk_end = plan.y
				_sand_stride = plan.z.x
				_rock_block_time = 0.
				return false
			# -1 vertical probe, -2 full slide, -3 live blocker, -4 no query.
			if outcome < 0. and outcome > -4.:
				director.sand_attempts += 1
				if outcome == -3.:
					director.sand_blocked += 1
		else:
			plan = director._spacing.walk(director._spacing_points, director._spacing_epoch,
				_spacing_slot, get_instance_id(), at, point, arrival_squared)
		if plan.z.x < arrival_squared:
			return true
		direction = plan.x
		gait = plan.y
		distance = plan.z.y
		can_detour = at.z > AsterTerrain.FRONT_APPROACH_Z and plan.z.x > 0.8
	else:
		var offset := point - at
		offset.y = 0.0
		var distance_sq := offset.length_squared()
		if distance_sq < arrival_squared:
			return true
		can_detour = at.z > AsterTerrain.FRONT_APPROACH_Z and not confined and distance_sq > 0.8
		if _detour_index < _detour.size() and (not can_detour or AsterArt.horizontal(point - _detour_goal).length_squared() > 16.0):
			_detour_index = _detour.size()
		if _detour_index < _detour.size():
			offset = AsterArt.horizontal(_detour[_detour_index] - at)
			if offset.length_squared() < 0.20:
				_detour_index += 1
				offset = AsterArt.horizontal((_detour[_detour_index] if _detour_index < _detour.size() else point) - at)
		direction = offset.normalized()
		distance = offset.length()
		var stagger := smoothstep(0.48, 1.85, distance)
		gait = direction
		if not confined and _detour_index >= _detour.size() and stagger > 0.0 and (state == &"incoming" or state == &"front" or state == &"approach" or state == &"inside"):
			var director: AsterAssault = _game.assault
			gait = direction.lerp(director.spacing_velocity(self, direction), stagger)
	var speed_now := minf(speed_limit, distance / delta)
	var vertical := velocity.y
	if not is_on_floor():
		vertical -= 18.0 * delta
	velocity = Vector3(gait.x * speed_now, vertical, gait.z * speed_now)
	# A longitudinal capsule must use the same facing in the sweep and
	# in the full solver. Retain the tank's slower turn, even on refusal.
	var turned := _sand_capsule.w != 0.
	if turned:
		_turn(gait, delta)
	if outcome >= -1. and _sand != null and not confined and _detour_index >= _detour.size() \
			and _step_on_sand(at, delta, direction, speed_now, gait, outcome == -1.):
		_rock_block_time = 0.0
		return false
	if not turned:
		_turn(gait, delta)
	_sand_normal = Vector3.ZERO
	if _ground_director != null:
		_ground_director.ground_slides += 1
	move_and_slide()
	_walk_end = global_position
	_walk_state = state
	if can_detour and (_walk_end - at).dot(direction) < speed_now * delta * 0.38:
		_rock_block_time += delta
		if _rock_block_time >= 0.40:
			_rock_block_time = -0.72
			_replan_around_rock(point, direction)
	else:
		_rock_block_time = 0.0
	return false

func _step_on_sand(at: Vector3, delta: float, heading := Vector3.ZERO, speed_now := 0.0, gait := Vector3.ZERO, legacy_only := false) -> bool:
	if at.z <= AsterTerrain.FLANK_PASS_Z or delta > .017 or velocity.y != 0.0:
		return false
	# A transport, a tank push or a state change invalidates the previous support.
	if at != _walk_end or state != _walk_state:
		return false
	var marching := at.z > AsterRedCanyon.SandStep.WADI_WALK_END
	if marching:
		# Only on open approach lanes. Small groups and cave exits continue
		# to use the native slide at accelerated march speed.
		if state != &"incoming" or at.z > 590.0:
			return false
		var assault: AsterAssault = _game.assault
		if not assault._dense_march:
			return false
	if state != &"incoming" and state != &"front" and state != &"approach":
		return false
	if _player_search_left > 0.0 or _attack_target != null or not is_on_floor() or is_on_wall() or is_on_ceiling():
		return false
	var mask := AsterRedCanyon.SandStep.MASK
	if kind == Kind.RAM:
		mask |= AsterArt.ACCESS
		if state != &"incoming":
			return false
	if collision_mask != mask or velocity.length_squared() < .25 or _sand_capsule == Vector4.ZERO or floor_max_angle < .7853:
		return false
	# Starts, stops and all ambiguous contacts go through move_and_slide.
	# Movement audio tests native real velocity for motion and then uses the
	# actual displacement and tripod phase while walking.
	var up := _sand_normal
	if up == Vector3.ZERO:
		if AsterArt.horizontal(get_real_velocity()).length_squared() < .25:
			return false
		up = get_floor_normal()
	var motion := velocity * delta
	var point: Vector3
	var normal: Vector3
	var director: AsterAssault = _game.assault
	var standard := _sand_capsule == AsterRedCanyon.SandStep.STANDARD
	# Bound the effect of accumulated scale roundoff on wider capsules.
	var tolerance := .00025 if standard else .00013 / (_sand_capsule.y * .5 + absf(_sand_capsule.w))
	if not legacy_only and director != null and director._sand_ready and _spacing_slot >= 0 and _spacing_points.size() >= AsterAssault.WALK_BATCH_MIN \
			and hp > 0. and is_equal_approx(safe_margin, .001) and global_basis.y.is_equal_approx(Vector3.UP) \
			and global_basis.get_scale().distance_squared_to(Vector3.ONE) <= tolerance * tolerance:
		director.sand_attempts += 1
		var step := director._spacing.sand_step(_spacing_slot, get_instance_id(), at, motion, up, generation,
			speed_now, delta, _sand_capsule, global_rotation.y if _sand_capsule.w != 0. else 0.)
		if step.z.y == 1.:
			return false
		if step.z.x == 1.:
			if not _sand.clear_step(self, at, step.x, _sand_capsule):
				director.sand_blocked += 1
				return false
			point = step.x
			normal = step.y
	var native_step := normal != Vector3.ZERO
	if not native_step:
		# The legacy vertical probe only encloses the standard capsule.
		if not standard or not _sand_legacy:
			return false
		if director != null:
			director.sand_legacy += 1
		if not _sand.support(self, at, motion, up):
			return false
		point = _sand.point
		normal = _sand.normal
	# A stalled march must still trigger the normal rock / detour logic.
	if marching and (point - at).dot(heading) < speed_now * delta * .38:
		return false
	if native_step:
		director.sand_applied += 1
	elif director != null:
		director.sand_legacy_applied += 1
	# Upright capsules can commit facing and position together. Longitudinal
	# ones have already turned before checking support.
	if _sand_capsule.w != 0.:
		global_position = point
	elif native_step and gait.length_squared() > .0001:
		var yaw := rotate_toward(rotation.y, atan2(-gait.x, -gait.z), 10.0 * delta)
		global_transform = Transform3D(Basis(Vector3.UP, yaw), point)
	else:
		_turn(gait, delta)
		global_position = point
	_walk_end = global_position
	_sand_stride = AsterArt.horizontal(_walk_end - at).length()
	_sand_normal = normal
	return true

func _replan_around_rock(goal: Vector3, direction: Vector3) -> void:
	# If the first step of a detour is itself blocked, another ray query
	# from the same pocket can keep returning that identical first step.
	var marching := horde_number > 0 and state == &"incoming" and _entry_index >= _confined_entry_points and goal == _entry[_entry_index]
	if marching and _detour_index < _detour.size():
		_rejoin_march(goal)
		return
	for index in range(get_slide_collision_count()):
		var contact := get_slide_collision(index)
		var body := contact.get_collider() as StaticBody3D
		if body == null:
			continue
		var normal := contact.get_normal()
		var is_rock := (body.collision_layer & AsterArt.SPAWN_SCREEN) != 0 or body.has_meta(&"assault_rock")
		var steep_slope: bool = body.get_meta(AsterArt.FOOTSTEP_SURFACE, &"") == &"sand" and normal.y < 0.71
		if not is_rock and not steep_slope:
			continue
		normal = AsterArt.horizontal(normal).normalized()
		if normal.dot(direction) >= -0.12:
			continue
		var path: PackedVector3Array = _game.assault.rock_detour(global_position, goal, normal, _rock_clearance())
		if not path.is_empty():
			_detour = path
			_detour_index = 0
			_detour_goal = goal
			return

	# Rejoin a clear adjacent route on foot, or retrace the previous segment.
	if marching:
		_rejoin_march(goal)

func _rejoin_march(goal: Vector3) -> void:
	var alternate: PackedVector3Array = _game.assault.horde.rejoin(global_position, _rock_clearance(), goal)
	if alternate.is_empty():
		# A replacement route may itself be blocked before the first waypoint.
		# Retry the local detour instead of using index -1 across the valley.
		_detour = PackedVector3Array([_entry[_entry_index - 1], goal]) if _entry_index > 0 else PackedVector3Array()
	else:
		_entry = alternate
		_entry_index = 0
		_confined_entry_points = 0
		_detour = PackedVector3Array([_entry[0]])
	_detour_index = 0
	_detour_goal = _entry[_entry_index]

func _rock_clearance() -> float:
	return 0.63

func _leg_speed_factor() -> float:
	return 1.0 - _leg_damage * _balance.leg_speed_loss

func _turn(direction: Vector3, delta: float) -> void:
	if direction.length_squared() > 0.0001:
		# Avoid pushing a duplicate rotation to the body on straight runs.
		# Compare after Vector3 rounding, with no angular tolerance.
		var angles := rotation
		var previous := angles.y
		angles.y = rotate_toward(previous, atan2(-direction.x, -direction.z), 10.0 * delta)
		if angles.y != previous:
			rotation = angles

func _update_pose(delta: float) -> void:
	var moving := velocity.length_squared() > 0.3 or state == &"ledge" or state == &"ramp"
	var step := 0.0
	if kind == Kind.GROUND or kind == Kind.SHOOTER:
		step = _sand_stride if _sand_normal != Vector3.ZERO else AsterArt.horizontal(get_position_delta()).length()
	if kind == Kind.GROUND:
		var stride := _stride_phase + step / 1.36
		_run_cycle = (_run_cycle + floori(stride)) % 10
		_stride_phase = fmod(stride, 1.0)
		_stride_weight = move_toward(_stride_weight, smoothstep(0.20, 1.95, step / delta), delta * 7.0)
	var cadence := 15.2 if moving else 4.2
	if kind == Kind.SHOOTER and moving and state == &"incoming" and _march_factor() > 1.0:
		cadence *= maxf(1.0, step / (_speed * delta))
	_phase += delta * cadence
	var bob := 0.038 if moving else 0.009
	if kind == Kind.GROUND:
		bob = lerpf(.008, .028, _stride_weight)
	_chassis_lift = lerpf(_chassis_lift, bob, minf(1.0, delta * 9.0))
	var windup := smoothstep(0.0, 1.0, 1.0 - _windup_left / WINDUP_TIME) if _attack_target != null else 0.0
	var strike := smoothstep(0.0, 1.0, _strike_left / STRIKE_TIME)
	var flinch := _flash / 0.16
	var slope_tilt := Vector2.ZERO
	if _sand_normal != Vector3.ZERO or is_on_floor():
		var floor_up := _sand_normal if _sand_normal != Vector3.ZERO else get_floor_normal()
		var up := global_basis.transposed() * floor_up
		slope_tilt = Vector2(atan2(up.z, up.y), -atan2(up.x, up.y)).limit_length(0.59)
	_ground_tilt = _ground_tilt.lerp(slope_tilt, minf(1.0, delta * 8.5))
	var clip: Animation
	if _run_clip != null and (_sand_normal != Vector3.ZERO or is_on_floor()) and _can_plant():
		if _attack_target != null or _melee_strike:
			clip = _melee_clip
		elif moving and (kind != Kind.GROUND or _stride_weight >= .95):
			clip = _run_clip
	# A procedural pose may read the last authored angle (e.g. ram prow).
	# Resolve it before overwriting either the clip or its sample time.
	if _pending_joints and _pose_clip != null and _pose_clip != clip:
		sync_joints()
	_pose_clip = clip
	if clip != null:
		if clip == _melee_clip:
			_pose_time = .39 - _windup_left if _attack_target != null else .39 + STRIKE_TIME - _strike_left
		else:
			_pose_time = fposmod((_run_cycle + _stride_phase - .27) * .34, _run_clip.length) if kind == Kind.GROUND else fposmod((_phase - 1.) / 15.2, _run_clip.length)
	var phase_sine := sin(_phase) if clip == null or flinch > 0. else 0.
	if _pose_clip != null:
		_apply_support()
	else:
		_pose_body(windup, strike, phase_sine)
	if state == &"carried" and is_instance_valid(transport):
		_seat_passenger()
	elif flinch > 0.:
		if kind == Kind.GROUND:
			_look.position += _hit_recoil * flinch * .062
			_look.rotation.z += _hit_recoil.x * flinch * .11
		else:
			_look.position.z += flinch * .06
			_look.rotation.z += phase_sine * flinch * .065
	var defer_joints := (kind == Kind.GROUND or kind == Kind.SHOOTER) and is_physics_processing() and Engine.is_in_physics_frame()
	if clip != null:
		# Absolute support tracks need only clip and time, no procedural inputs.
		_pending_joints = defer_joints or _defer_support
		if not _pending_joints:
			_write_support()
		return
	if defer_joints:
		_pending_joints = true
		_joint_moving = moving
		_joint_carried = state == &"carried"
		_joint_windup = windup
		_joint_strike = strike
		return
	_pending_joints = false
	_write_joints(moving, windup, strike, phase_sine, state == &"carried")

func _can_plant() -> bool:
	return state != &"carried" and state != &"transport_fall" and state != &"ledge" and state != &"drop"

func _seat_passenger() -> void:
	var seat := Transform3D(Basis(Vector3.RIGHT, .442).rotated(Vector3.BACK, .004 * sin(_phase)), Vector3(0, -1.217, -.451))
	_look.global_transform = transport._look.global_transform * seat

func _apply_support() -> void:
	var slope := Quaternion.from_euler(Vector3(_ground_tilt.x, 0, _ground_tilt.y))
	var origin := slope * _pose_clip.position_track_interpolate(0, _pose_time)
	var axes := Basis(slope * _pose_clip.rotation_track_interpolate(1, _pose_time))
	if kind == Kind.SUPER_TANK:
		axes = axes.scaled(Vector3.ONE * _balance.super_tank_scale)
	# Move the live proxy just once. The joints can wait for sync_joints().
	_look.transform = Transform3D(axes, origin)

func _pose_body(windup: float, strike: float, phase_sine: float) -> void:
	var heave := cos(_phase * 2.0)
	var sway := phase_sine
	if kind == Kind.GROUND:
		heave = lerpf(heave, cos(_stride_phase * TAU * 2.0), _stride_weight)
		sway = lerpf(sway, sin(_stride_phase * TAU), _stride_weight)
	var offset := Vector3(0.0, heave * _chassis_lift + windup * 0.086,
		windup * 0.11 - strike * 0.23)
	var tilt := Vector3(_ground_tilt.x + windup * 0.19 - strike * 0.28, 0.,
		_ground_tilt.y + sway * _chassis_lift * 0.87)
	_look.position = offset
	_look.rotation = tilt

# Order defined once by art_source/fauna/r2/bake.gd. The mirrored scale stays on the meshes.
func _write_support() -> void:
	for i in 6:
		_legs[i].quaternion = _pose_clip.rotation_track_interpolate(i + 2, _pose_time)
	_jaws[0].quaternion = _pose_clip.rotation_track_interpolate(8, _pose_time)
	_jaws[1].quaternion = _pose_clip.rotation_track_interpolate(9, _pose_time)
	if kind == Kind.GROUND or kind == Kind.SHOOTER or kind == Kind.CATAPULT:
		_tail.quaternion = _pose_clip.rotation_track_interpolate(10, _pose_time)
		_sting.quaternion = _pose_clip.rotation_track_interpolate(11, _pose_time)
	if kind == Kind.GROUND:
		_forks[0].quaternion = _pose_clip.rotation_track_interpolate(12, _pose_time)
		_forks[1].quaternion = _pose_clip.rotation_track_interpolate(13, _pose_time)

func sync_joints() -> void:
	if _detached_shell:
		_shell.global_transform = _look.global_transform
	if _pending_joints:
		_pending_joints = false
		if _pose_clip != null:
			_write_support()
		else:
			_write_joints(_joint_moving, _joint_windup, _joint_strike, sin(_phase), _joint_carried)

func _write_joints(moving: bool, windup: float, strike: float, phase_sine: float, carried: bool) -> void:
	# Tank and ram rigs have no geometry or organ on these sockets.
	if kind == Kind.GROUND or kind == Kind.SHOOTER or kind == Kind.CATAPULT:
		_tail.rotation = Vector3(0.04 + windup * 0.20 - strike * 0.27 + cos(_phase) * (0.071 if moving else 0.028),
			sin(_phase * 0.62) * 0.095, -phase_sine * 0.058)
		_sting.rotation = Vector3(-0.063 - windup * 0.18 + strike * 0.29 + sin(_phase - 0.58) * 0.091, 0, 0)
	_pose_jaws(windup, strike)
	if carried:
		_tail.rotation.x += .54
		_sting.rotation.x += 1.12
	if kind == Kind.GROUND:
		if not _tail_disabled:
			var opening := .038 + windup * .105 - strike * .062 + .012 * phase_sine
			_forks[0].rotation = Vector3(0, opening, 0)
			_forks[1].rotation = Vector3(0, -opening, 0)
		_pose_tripods(windup, strike)
		return
	# On each side the front and middle legs move in phase.
	var reach := .055 + windup * .58 - strike * .49
	var spread := .045 + windup * .44 - strike * .30
	var claw := .13 if moving else .026
	var stride := .35 if moving else .024
	for index in range(0, 6, 3):
		var side := -1.0 if index == 0 else 1.0
		var phase := _phase if index == 0 else _phase + PI
		var motion := phase_sine if index == 0 else sin(phase)
		var lift := maxf(0.0, cos(phase))
		var fore := Vector3(reach + motion * claw, side * spread, side * (lift * claw - windup * .18))
		var mid := Vector3(stride * motion, side * .12 + side * motion * stride * .21,
			side * lift * stride * .57)
		phase += 2.66
		motion = sin(phase)
		var hind := Vector3(stride * motion, side * -.44 + side * motion * stride * .21,
			side * maxf(0.0, cos(phase)) * stride * .57)
		if kind == Kind.TANK:
			# Shorten the stride after Vector3 rounding, before committing each joint.
			fore.x *= .72
			mid.x *= .72
			hind.x *= .72
		_legs[index].rotation = fore
		_legs[index+1].rotation = mid
		_legs[index+2].rotation = hind

func _pose_tripods(windup: float, strike: float) -> void:
	const STANCE := 0.61
	const FORE_YAW := 0.045
	const MID_YAW := 0.12
	const HIND_YAW := -0.44
	# _update_pose already wrapped the stride to [0, 1). Half a cycle
	# separates the tripods, so at most one is in swing (STANCE > 0.5).
	var phase_a := _stride_phase + .50
	if phase_a >= 1.0:
		phase_a -= 1.0
	var phase_b := _stride_phase
	var sweep_a := lerpf(-1.0, 1.0, minf(1.0, phase_a / STANCE))
	var sweep_b := lerpf(-1.0, 1.0, minf(1.0, phase_b / STANCE))
	var roll_a := 0.0
	var roll_b := 0.0
	if phase_a > STANCE:
		var swing := (phase_a - STANCE) / (1.0 - STANCE)
		sweep_a -= 2.0 * smoothstep(0.0, 1.0, swing)
		roll_a = sin(PI * swing) * _stride_weight * .19
	elif phase_b > STANCE:
		var swing := (phase_b - STANCE) / (1.0 - STANCE)
		sweep_b -= 2.0 * smoothstep(0.0, 1.0, swing)
		roll_b = sin(PI * swing) * _stride_weight * .19
	sweep_a *= _stride_weight
	sweep_b *= _stride_weight
	var pitch_a := sweep_a * .055
	var pitch_b := sweep_b * .055
	var yaw_a := sweep_a * .46
	var yaw_b := sweep_b * .46
	var reach := 0.055 + windup * 0.58 - strike * 0.49
	var spread := windup * 0.44 - strike * 0.30
	var lift := windup * .18
	_legs[0].rotation = Vector3(pitch_a + reach, yaw_a - FORE_YAW - spread, lift - roll_a)
	_legs[1].rotation = Vector3(pitch_b, yaw_b - MID_YAW, -roll_b)
	_legs[2].rotation = Vector3(pitch_a, yaw_a - HIND_YAW, -roll_a)
	_legs[3].rotation = Vector3(pitch_b + reach, FORE_YAW - yaw_b + spread, roll_b - lift)
	_legs[4].rotation = Vector3(pitch_a, MID_YAW - yaw_a, roll_a)
	_legs[5].rotation = Vector3(pitch_b, HIND_YAW - yaw_b, roll_b)
