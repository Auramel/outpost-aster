class_name AsterBallistics
extends Node3D

const RIFLE_SPEED := 145.0
const TURRET_SPEED := 162.0
const GAUSS_SPEED := 365.0
const DRAGONFLY_SPEED := 190.0
const ARTILLERY_SPEED := 150.0
const OPERATOR_SPEEDS := {
	&"rifle": RIFLE_SPEED, &"sniper": GAUSS_SPEED, &"launcher": 100.0,
	&"lmg": 158.0, &"shotgun": 115.0, &"hmg": 180.0,
}
const GRAVITY := 9.81
# Bound chord error to 0.35 mm for bullets and 1.46 mm for rockets,
# even if the caller advances several physics ticks at once.
const MAX_STEP := 1.0 / 60.0
enum Projectile { BULLET, SHELL, ROCKET }
# Four fully tuned AA mounts can have about 330 rounds in flight.
const MAX_ROUNDS := 640
# Limit the draw batches independently of the rounds still resolving hits.
const MAX_TRACERS := 256
const TRACER_LENGTH := 0.86
const GAUSS_TRACER_LENGTH := 2.8
const ROCKET_GRAVITY := 42.0
const MAX_CASES := 96
const CASE_LIFE := 2.9
const CASE_MASK := AsterArt.SOLID | AsterArt.ACCESS
const Brass = preload("res://assets/fx01/kit/brass.gd")
const Tracer = preload("res://assets/fx01/kit/tracer.gd")
const Ammo = preload("res://assets/fx02/kit/ammo.gd")
const Burst = preload("res://assets/fx01/kit/burst.gd")
const Flight = preload("res://assets/fx03/kit/flight.gd")
const AirPod = preload("res://scripts/bulba_air.gd")
const OperatorFlight = preload("res://assets/fx04/kit/flight.gd")
enum CaseKind { LEGACY, OPERATOR, THRESHER, DRAGONFLY, CREW }
const BASIC_CASES := [CaseKind.OPERATOR, CaseKind.THRESHER, CaseKind.DRAGONFLY]
const GUARD_CASES := [CaseKind.OPERATOR, CaseKind.CREW, CaseKind.THRESHER, CaseKind.DRAGONFLY]
const Payload = AsterTurretTuning.Payload
const TRACER_COLORS := [Color("#ffe49b"), Color("#ff9250"), Color("#f8edbc"), Color("#fff3db"), Color("#ffbb77"), Color("#ff6439")]

class Round:
	var position: Vector3
	var direction: Vector3
	var projectile := Projectile.BULLET
	var speed: float
	var launch: Vector3
	var initial_velocity: Vector3
	var duration: float
	# Nominal metres left in the weapon's range budget. Rockets use duration.
	var remaining: float
	var damage: float
	var penetration: float
	var heavy: bool
	var blast_radius: float
	var velocity := Vector3.ZERO
	var trail_left := 0.0
	var traveled := 0.0
	var gauss := false
	var dragonfly := false
	var muzzle_delta := Vector3.ZERO
	var tapered := false
	var payload := Payload.STANDARD
	var enhanced := false
	var source: Node3D
	var crew := false
	var fx03 := false
	var marker_point := Vector3.ZERO
	var marker_axis := Vector3.ZERO
	var flight_age := 0.0
	var air_id := 0
	var operator_id: StringName = &""
	var impact_id: StringName = &""
	var operator_visible := false
	var lip_delta := Vector3.ZERO

	func point_at(time: float) -> Vector3:
		var g := ROCKET_GRAVITY if projectile == Projectile.ROCKET else GRAVITY
		var point := launch + initial_velocity * time
		point.y -= 0.5 * g * time * time
		return point

	func flight_pose() -> Transform3D:
		return Flight.pose(position, direction)

class Casing:
	var position: Vector3
	var velocity: Vector3
	var floor_height: float
	var angle := 0.0
	var spin: float
	var size: float
	var life := CASE_LIFE
	var audio_pending := false
	var kind := CaseKind.LEGACY
	var orientation := Basis.IDENTITY
	var spin_axis := Vector3.RIGHT
	var operator_id: StringName = &""

var _rounds: Array[Round] = []
var _cases: Array[Casing] = []
var _case_order := BASIC_CASES
var _crew_cases: RandomNumberGenerator
var _free_rounds: Array[Round] = []
var _free_cases: Array[Casing] = []
var _round_mesh: MultiMesh
var _tapered_mesh: MultiMesh
var _brass := Brass.new()
var _ammo := Ammo.new()
var _flight := Flight.new()
var _operator_fx := OperatorFlight.new()
var _case_time := 0.0
var _case_mesh: MultiMesh
var _gauss_mesh: MultiMesh
var _sniper_mesh: MultiMesh
var _game: Node

func setup(game: Node) -> void:
	_game = game
	var streak := BoxMesh.new()
	streak.size = Vector3(0.022, 0.022, TRACER_LENGTH)
	streak.material = _tracer_material()
	_round_mesh = _batch(streak, MAX_TRACERS, true)
	_tapered_mesh = _batch(Tracer.build(TRACER_LENGTH, 0.022), MAX_TRACERS, true)
	_gauss_mesh = _batch(Tracer.build(GAUSS_TRACER_LENGTH, .030), MAX_TRACERS, true)
	# The operator's sniper rifle shares the Gauss speed, but keeps its needle.
	var needle := BoxMesh.new()
	needle.size = Vector3(0.030, 0.030, GAUSS_TRACER_LENGTH)
	needle.material = _tracer_material()
	_sniper_mesh = _batch(needle, MAX_TRACERS, true)
	var brass := CylinderMesh.new()
	brass.height = 0.11
	brass.top_radius = 0.022
	brass.bottom_radius = 0.025
	brass.radial_segments = 6
	brass.rings = 1
	var alloy := StandardMaterial3D.new()
	alloy.albedo_color = Color("#c38c4b")
	alloy.metallic = 0.53
	alloy.roughness = 0.43
	brass.material = alloy
	_case_mesh = _batch(brass, MAX_CASES)
	_brass.setup(self, MAX_CASES)
	_ammo.setup(self, Tracer, MAX_CASES, Brass.MAX_NEAR, GAUSS_TRACER_LENGTH, TRACER_LENGTH)
	Flight.Flash.prepare(Burst.ATLAS)
	_flight.setup(self, Tracer)
	_operator_fx.setup(self, Tracer, MAX_CASES)

func _exit_tree() -> void:
	_brass.clear_rest()

func _tracer_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	return material

func _batch(mesh: Mesh, limit: int, colored := false) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = colored
	batch.mesh = mesh
	batch.instance_count = limit
	batch.visible_instance_count = 0
	var renderer := MultiMeshInstance3D.new()
	renderer.multimesh = batch
	renderer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(renderer)
	return batch

func fire(origin: Vector3, direction: Vector3, distance: float, damage: float, heavy: bool, port: Vector3,
		ejection: Vector3, blast_radius := 0.0, gauss := false, penetration := 0.0, payload := Payload.STANDARD,
		source: Node3D = null, eject_case := true, dragonfly := false, visual_origin := Vector3.INF,
		case_axis := Vector3.ZERO, operator_id: StringName = &"", crew := false) -> void:
	var bullet := _new_round(origin, direction, distance, damage, heavy, blast_radius, penetration)
	bullet.gauss = gauss
	bullet.payload = payload
	bullet.source = source
	bullet.crew = crew
	if operator_id != &"":
		bullet.operator_id = operator_id
		if source is AsterPlayer:
			bullet.enhanced = source.weapons.has_ammo_upgrade(preload("res://scripts/weapon_tuning.gd").IDS.find(operator_id))
		elif crew:
			bullet.enhanced = _game.player.weapons.has_ammo_upgrade(preload("res://scripts/weapon_tuning.gd").IDS.find(operator_id))
		if operator_id == &"launcher":
			bullet.impact_id = &"RG4_Hit"
		bullet.tapered = not gauss
		# A shot redirected to the eye or a covered lip keeps only its ordinary trail.
		bullet.operator_visible = visual_origin.is_finite() and (not source is AsterPlayer or origin != source.eye.global_position)
		if bullet.operator_visible:
			bullet.lip_delta = visual_origin - origin
	if source is AsterDreadnought and blast_radius > 0.0:
		bullet.fx03 = true
		bullet.tapered = true
		bullet.marker_point = origin
		bullet.marker_axis = bullet.direction
	# Snapshot the final bore before recoil. Flight and impact never read its pose again.
	bullet.dragonfly = heavy and not gauss and blast_radius <= 0.0 and (dragonfly
		or (source is AsterTurret and source.tuning.type == AsterTurretTuning.Type.DRAGONFLY))
	if bullet.dragonfly:
		bullet.tapered = true
		if visual_origin.is_finite():
			bullet.muzzle_delta = visual_origin - origin
	if operator_id in OPERATOR_SPEEDS:
		bullet.speed = OPERATOR_SPEEDS[operator_id]
	elif gauss:
		bullet.speed = GAUSS_SPEED
	elif bullet.dragonfly:
		bullet.speed = DRAGONFLY_SPEED
	elif heavy and blast_radius > 0.0:
		bullet.speed = ARTILLERY_SPEED
	else:
		bullet.speed = TURRET_SPEED if heavy else RIFLE_SPEED
	bullet.projectile = Projectile.SHELL if blast_radius > 0.0 else Projectile.BULLET
	bullet.duration = distance / bullet.speed
	bullet.velocity = bullet.direction * bullet.speed
	bullet.initial_velocity = bullet.velocity
	if eject_case and blast_radius <= 0.0 and not gauss:
		var kind := CaseKind.LEGACY
		if bullet.dragonfly:
			kind = CaseKind.DRAGONFLY
		elif crew:
			kind = CaseKind.CREW
			if not _crew_cases:
				_crew_cases = RandomNumberGenerator.new()
				_crew_cases.seed = 164893
				_case_order = GUARD_CASES
		elif not heavy and source is AsterPlayer:
			kind = CaseKind.OPERATOR
			# Retraction can place Eject behind nearby cover. Keep the case on
			# the operator's side without changing the projectile's launch point.
			if operator_id in [&"rifle", &"lmg", &"shotgun"]:
				var eye: Vector3 = source.eye.global_position
				var cover := AsterArt.ray(get_world_3d(), eye, port, AsterPlayer.WEAPON_COVER)
				if not cover.is_empty():
					port = eye.move_toward(port, maxf(0., eye.distance_to(cover.position) - .04))
		elif heavy and source is AsterTurret and source.tuning.type == AsterTurretTuning.Type.THRESHER:
			kind = CaseKind.THRESHER
		bullet.tapered = kind != CaseKind.LEGACY
		_eject(port, ejection, heavy, kind, case_axis, operator_id)

# Return a virtual aim point above the target. Each iteration solves both
# the changing flight time and the target's displacement during that time.
# Before a mount finishes turning, muzzle_z accounts for the barrel length.
static func intercept(origin: Vector3, target: Vector3, velocity: Vector3, speed: float, muzzle_z := 0.0) -> Vector3:
	var aim := target
	for i in 4:
		var time := maxf(0.0, origin.distance_to(aim) + muzzle_z) / speed
		aim = target + velocity * time
		aim.y += 0.5 * GRAVITY * time * time
	return aim

# The targeting pass is within 1 cm of the curve. Flight always sweeps at MAX_STEP.
static func clear_path(world: World3D, query: PhysicsRayQueryParameters3D, origin: Vector3, aim: Vector3, speed: float) -> bool:
	var time := origin.distance_to(aim) / speed
	var segments := maxi(1, ceili(time / .09))
	var fall := 0.5 * GRAVITY * time * time
	var space := world.direct_space_state
	var previous := origin
	for i in segments:
		var fraction := float(i + 1) / segments
		var point := origin.lerp(aim, fraction)
		point.y -= fall * fraction * fraction
		query.from = previous
		query.to = point
		if not space.intersect_ray(query).is_empty():
			return false
		previous = point
	return true

static func rocket_duration(origin: Vector3, target: Vector3) -> float:
	var distance := AsterArt.horizontal(target - origin).length()
	return clampf(1.08 + distance * 0.019, 1.36, 3.65)

# Keep the existing travel time where possible. At a mechanical stop,
# solve for time again so the elevated tube still hits the chosen point.
static func launch_duration(origin: Vector3, target: Vector3) -> float:
	var duration := rocket_duration(origin, target)
	var distance := AsterArt.horizontal(target - origin).length()
	var height := target.y - origin.y
	var rise := height + .5 * ROCKET_GRAVITY * duration * duration
	var bounded := clampf(rise, distance * tan(AsterBulbaKit.MIN_PITCH), distance * tan(AsterBulbaKit.MAX_PITCH))
	if rise == bounded or bounded <= height:
		return duration
	return sqrt(2. * (bounded - height) / ROCKET_GRAVITY)

static func rocket_velocity(origin: Vector3, target: Vector3, duration := 0.) -> Vector3:
	if duration <= 0.:
		duration = launch_duration(origin, target)
	return (target - origin) / duration + Vector3.UP * (ROCKET_GRAVITY * duration * 0.5)

func fire_rocket(origin: Vector3, target: Vector3, damage: float, radius: float, penetration: float,
		payload := Payload.STANDARD, source: Node3D = null, marker_axis := Vector3.ZERO, air_id := 0) -> Vector3:
	var duration: float
	var velocity: Vector3
	if air_id:
		duration = _game.balance.bulba_air_lifetime
		velocity = marker_axis * _game.balance.bulba_air_speed
	else:
		duration = rocket_duration(origin, target) if marker_axis.is_zero_approx() else launch_duration(origin, target)
		velocity = rocket_velocity(origin, target, duration)
	var rocket := _new_round(origin, velocity, 0.0, damage, true, radius, penetration)
	rocket.projectile = Projectile.ROCKET
	rocket.air_id = air_id
	rocket.duration = duration
	rocket.initial_velocity = velocity
	rocket.speed = velocity.length()
	rocket.velocity = velocity
	rocket.gauss = false
	rocket.payload = payload
	rocket.impact_id = &"Grad_Cluster" if payload == Payload.CLUSTER else &"Grad_Hit"
	rocket.source = source
	rocket.fx03 = true
	rocket.tapered = true
	rocket.marker_point = origin
	rocket.marker_axis = marker_axis.normalized() if not marker_axis.is_zero_approx() else rocket.direction
	rocket.trail_left = Flight.TRAIL_STEP
	return velocity

func rocket_impacts() -> PackedVector3Array:
	var impacts := PackedVector3Array()
	for bullet in _rounds:
		if bullet.projectile == Projectile.ROCKET and not bullet.air_id:
			impacts.append(bullet.point_at(bullet.duration))
	return impacts

func _new_round(origin: Vector3, direction: Vector3, remaining: float, damage: float, heavy: bool, blast_radius: float, penetration: float) -> Round:
	var bullet: Round
	if _rounds.size() == MAX_ROUNDS:
		bullet = _rounds.pop_front()
	elif _free_rounds.is_empty():
		bullet = Round.new()
	else:
		bullet = _free_rounds.pop_back()
	bullet.position = origin
	bullet.launch = origin
	bullet.traveled = 0.0
	bullet.fx03 = false
	bullet.operator_id = &""
	bullet.enhanced = false
	bullet.crew = false
	bullet.impact_id = &""
	bullet.operator_visible = false
	bullet.lip_delta = Vector3.ZERO
	bullet.marker_point = Vector3.ZERO
	bullet.marker_axis = Vector3.ZERO
	bullet.flight_age = 0.0
	bullet.air_id = 0
	bullet.trail_left = 0.0
	bullet.dragonfly = false
	bullet.muzzle_delta = Vector3.ZERO
	bullet.tapered = false
	bullet.direction = direction.normalized()
	bullet.remaining = remaining
	bullet.damage = damage
	bullet.penetration = penetration
	bullet.heavy = heavy
	bullet.blast_radius = blast_radius
	_rounds.append(bullet)
	return bullet

func _recycle_case() -> Casing:
	# Preserve flying operator brass when a wall volley fills the shared pool.
	var eye: Vector3 = _game.player.eye.global_position
	var recycle := 0
	var farthest := -1.0
	for index in _cases.size():
		var candidate := _cases[index]
		if candidate.spin <= 0.0:
			recycle = index
			break
		if candidate.kind == CaseKind.OPERATOR:
			continue
		var distance := candidate.position.distance_squared_to(eye)
		if distance > farthest:
			recycle = index
			farthest = distance
	var casing := _cases[recycle]
	_cases.remove_at(recycle)
	return casing

func _camera_position() -> Vector3:
	var camera := get_viewport().get_camera_3d()
	return camera.global_position if camera != null else _game.player.eye.global_position

func _eject(port: Vector3, ejection: Vector3, heavy: bool, kind: CaseKind, case_axis: Vector3,
		operator_id: StringName = &"") -> void:
	var casing: Casing
	if _cases.size() == MAX_CASES:
		casing = _recycle_case()
	elif _free_cases.is_empty():
		casing = Casing.new()
	else:
		casing = _free_cases.pop_back()
	casing.position = port
	# Cosmetic crew ejections must not shift player spread or the horde’s RNG.
	if kind == CaseKind.CREW:
		casing.velocity = ejection.normalized() * _crew_cases.randf_range(1.55, 2.6) + Vector3.UP * _crew_cases.randf_range(1.25, 2.35)
		casing.angle = _crew_cases.randf_range(-PI, PI)
		casing.spin = _crew_cases.randf_range(11.0, 23.0)
	else:
		casing.velocity = ejection.normalized() * randf_range(1.55, 2.6) + Vector3.UP * randf_range(1.25, 2.35)
		casing.angle = randf_range(-PI, PI)
		casing.spin = randf_range(11.0, 23.0)
	casing.size = 1.0 if heavy else 0.68
	casing.life = CASE_LIFE
	casing.kind = kind
	casing.operator_id = operator_id
	casing.audio_pending = kind != CaseKind.LEGACY
	if kind == CaseKind.LEGACY:
		var settle_point := port + ejection.normalized() * 0.73
		var floor_hit := AsterArt.ray(get_world_3d(), settle_point, settle_point - Vector3.UP * 12.0, CASE_MASK)
		casing.floor_height = float(floor_hit.position.y) + 0.045 if not floor_hit.is_empty() else -3.0
	else:
		# The GLB's +Y mouth starts lengthwise in the slot on either cheek.
		var flak := kind == CaseKind.DRAGONFLY
		var side := ejection.normalized() if flak else AsterArt.horizontal(ejection).normalized()
		if side.is_zero_approx():
			side = Vector3.RIGHT
		var axis := case_axis.slide(side).normalized() if flak else Vector3.ZERO
		if axis.is_zero_approx():
			axis = side.cross(Vector3.UP).normalized()
		casing.orientation = Basis(side, axis, side.cross(axis))
		casing.spin_axis = (side * cos(casing.angle) + Vector3.UP * sin(casing.angle)).normalized()
		casing.floor_height = port.y
		# Shorten lateral travel at adjacent armour while retaining the upward kick.
		var reach := AsterArt.horizontal(casing.velocity).length() * 0.90
		if reach > 0.001 and (not flak or port.distance_squared_to(_camera_position()) <= Ammo.CASE_END_SQ):
			var barrier := AsterArt.ray(get_world_3d(), port, port + side * reach, CASE_MASK)
			if not barrier.is_empty():
				var clearance := maxf(0.0, port.distance_to(barrier.position) - 0.055 * casing.size)
				casing.velocity = side * (clearance / 0.90) + Vector3.UP * casing.velocity.y
	_cases.append(casing)

static func trace(world: World3D, from: Vector3, to: Vector3, mask: int, organs := true) -> Dictionary:
	if (mask & AsterArt.ENEMY) == 0:
		return AsterArt.ray(world, from, to, mask, organs)
	var trial: Node = world.get_meta(&"swarm_battle") if world.has_meta(&"swarm_battle") else null
	if not organs and trial == null:
		return AsterArt.ray(world, from, to, mask, false)
	# Keep cover and splash queries separate from the direct-hit broad phase.
	var cover := mask & ~AsterArt.ENEMY
	var closest := AsterArt.ray(world, from, to, cover if organs else mask, organs) if cover or not organs else {}
	if not closest.is_empty():
		to = closest.position
	# The wall already shortened the segment. Never accept native geometry behind it.
	if trial != null and (organs or trial.full_native):
		var precise: Dictionary = trial.trace(from, to)
		# Full native matches have no AsterBug organ areas. The exact
		# mesh sweep above already stopped at the first piece of cover.
		if trial.full_native:
			return closest if precise.is_empty() else precise
		if not precise.is_empty():
			closest = precise
			to = precise.position
	if not organs:
		return closest
	var query := PhysicsRayQueryParameters3D.create(from, to, AsterArt.BUG_ORGAN)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.hit_from_inside = true
	var excluded: Array[RID] = []
	var space := world.direct_space_state
	while true:
		var candidate := space.intersect_ray(query)
		if candidate.is_empty():
			break
		excluded.append(candidate.rid)
		query.exclude = excluded
		var actor := AsterArt.hit_target(candidate.collider) as AsterBug
		var hit := actor.direct_contact(from, query.to)
		if not hit.is_empty():
			closest = hit
			query.to = hit.position
	return closest

func _detonate(bullet: Round, point: Vector3, normal: Vector3, rocket: bool) -> void:
	var source := bullet.source if is_instance_valid(bullet.source) else null
	if bullet.air_id:
		_game.effects.rocket_impact(point, normal, bullet.blast_radius, true)
		_game.air_burst(point, normal, bullet.damage, bullet.blast_radius, bullet.penetration, source)
	else:
		_game.artillery_impact(point, normal, bullet.damage, bullet.blast_radius, rocket, bullet.penetration, bullet.payload, source)
	if bullet.payload == Payload.HIGH_EXPLOSIVE or (bullet.enhanced and bullet.operator_id == &"launcher"):
		_game.effects.payload_fx.he(_game.effects, point, normal, bullet.blast_radius, bullet.heavy)
	if bullet.impact_id != &"":
		_game.impact_audio.detonation(bullet.impact_id, point)
		bullet.impact_id = &""

# Follow the live generation, including after the launcher's destruction.
# Loss of lock allows a new target only within the remaining flight budget.
func _guide(bullet: Round, delta: float) -> Vector3:
	var pair := AirPod.track(_game, bullet.air_id)
	if pair.is_empty():
		var reach := minf(_game.balance.bulba_air_retarget, (bullet.duration - bullet.flight_age) * bullet.speed)
		var next := AirPod.acquire(_game, bullet.position, reach, _game.assault.enemies)
		if not next:
			return Vector3.INF
		bullet.air_id = next
		pair = AirPod.track(_game, next)
	# Hold the tube axis until the missile has fully cleared the rack.
	if bullet.traveled < Flight.ROCKET_LENGTH:
		return pair[0]
	var time := bullet.position.distance_to(pair[0]) / bullet.speed
	var desired := bullet.position.direction_to(pair[0] + pair[1] * time)
	var angle := bullet.direction.angle_to(desired)
	if angle > .0001:
		var turn: float = _game.balance.bulba_air_turn * delta
		bullet.direction = bullet.direction.slerp(desired, minf(turn / angle, 1.)).normalized()
	bullet.velocity = bullet.direction * bullet.speed
	return pair[0]

func tick(delta: float) -> void:
	var world := get_world_3d()
	for index in range(_rounds.size() - 1, -1, -1):
		var bullet := _rounds[index]
		var rocket := bullet.projectile == Projectile.ROCKET
		var mask := AsterArt.SOLID | AsterArt.ENEMY
		if not bullet.heavy:
			mask |= AsterArt.ACCESS
		var stop := minf(bullet.duration, bullet.flight_age + delta)
		var step := stop - bullet.flight_age
		var hit: Dictionary
		# Evaluate from launch rather than accumulating integration error.
		# Every chord is swept, including the last fraction of a tick.
		while bullet.flight_age < stop:
			var previous := bullet.flight_age
			bullet.flight_age = minf(stop, previous + MAX_STEP)
			var endpoint: Vector3
			var fuse := false
			if bullet.air_id:
				var dt := bullet.flight_age - previous
				var center := _guide(bullet, dt)
				if not center.is_finite():
					bullet.duration = bullet.flight_age
					break
				endpoint = bullet.position + bullet.velocity * dt
				var closest := Geometry3D.get_closest_point_to_segment(center, bullet.position, endpoint)
				if closest.distance_squared_to(center) <= _game.balance.bulba_air_fuse ** 2:
					endpoint = closest
					fuse = true
			else:
				endpoint = bullet.point_at(bullet.flight_age)
			hit = trace(world, bullet.position, endpoint, mask, bullet.projectile == Projectile.BULLET)
			if not hit.is_empty():
				var chord := bullet.position.distance_to(endpoint)
				var traveled := bullet.position.distance_to(hit.position)
				var fraction := clampf(traveled / maxf(chord, .000001), 0., 1.)
				bullet.flight_age = lerpf(previous, bullet.flight_age, fraction)
				bullet.traveled += traveled
				bullet.position = hit.position
				break
			bullet.traveled += bullet.position.distance_to(endpoint)
			bullet.position = endpoint
			if fuse:
				bullet.duration = bullet.flight_age
				break
		if not bullet.air_id:
			bullet.velocity = bullet.initial_velocity
			bullet.velocity.y -= (ROCKET_GRAVITY if rocket else GRAVITY) * bullet.flight_age
		bullet.direction = bullet.velocity.normalized()
		if not rocket:
			bullet.remaining = (bullet.duration - bullet.flight_age) * bullet.speed
		if not hit.is_empty():
			if bullet.blast_radius > 0.0:
				_detonate(bullet, hit.position, hit.normal, rocket)
			else:
				var collider: CollisionObject3D = hit.collider
				var swarm := hit.has("swarm_id")
				var bug := collider as AsterBug if collider is AsterBug or swarm else AsterArt.hit_target(collider) as AsterBug
				var source := bullet.source if is_instance_valid(bullet.source) else null
				var glanced := false
				if swarm or bug != null and bug.hp > 0.0:
					if swarm:
						glanced = _game.assault.battle_trial.bullet(hit, bullet.damage, bullet.penetration, source)
						if bullet.payload == Payload.INCENDIARY and not glanced:
							_game.assault.battle_trial.damage.ignite(hit.swarm_id, hit.position, hit.normal, source)
					else:
						glanced = bug.damage(bullet.damage, hit.position, hit.normal, bullet.penetration, int(hit.get("organ", -1)), false, source, hit.get("surface"))
					if not bullet.heavy and not bullet.crew and _game.player.alive:
						_game.player.hit_flash = 0.16
						_game.player.hit_armored = glanced
				elif bug == null:
					_game.projectile_impact(hit.position, hit.normal)
				if (bullet.heavy and bullet.payload == Payload.PIERCING) or (bullet.enhanced and bullet.operator_id != &"lmg"):
					_game.effects.payload_fx.contact(bullet.operator_id, hit.position, hit.normal, bullet.direction, swarm or bug != null, glanced)
				if bullet.payload != Payload.STANDARD:
					_game.special_round_impact(bullet.payload, hit.position, hit.normal, bullet.damage, bullet.penetration, bug, glanced, source, hit.get("swarm_id", 0))
			_free_rounds.append(bullet)
			_rounds.remove_at(index)
		elif bullet.flight_age >= bullet.duration:
			if bullet.blast_radius > 0.0:
				_detonate(bullet, bullet.position, -bullet.direction, rocket)
			_free_rounds.append(bullet)
			_rounds.remove_at(index)
		elif rocket:
			_game.effects.rocket_trail(bullet, step)
			if bullet.payload == Payload.CLUSTER:
				_game.effects.payload_fx.open_cluster(world, bullet)
		elif bullet.enhanced and bullet.operator_id == &"lmg" and bullet.operator_visible:
			_game.effects.payload_fx.stream(bullet.position, bullet.direction, minf(2.4, bullet.traveled), .039, Color("#8bdffa"))

	_case_time += delta
	for index in range(_cases.size() - 1, -1, -1):
		var casing := _cases[index]
		casing.life -= delta
		if casing.life <= 0.0:
			casing.audio_pending = false
			_free_cases.append(casing)
			_cases.remove_at(index)
			continue
		if casing.spin > 0.0:
			var previous_y := casing.position.y
			casing.velocity.y -= 13.0 * delta
			casing.position += casing.velocity * delta
			if casing.kind != CaseKind.LEGACY:
				if _advance_brass(casing, previous_y, delta):
					casing.audio_pending = false
					_free_cases.append(casing)
					_cases.remove_at(index)
				continue
			casing.angle += casing.spin * delta
			if casing.position.y < casing.floor_height and casing.velocity.y < 0.0:
				casing.position.y = casing.floor_height
				casing.velocity *= Vector3(0.64, -0.24, 0.64)
				casing.spin *= 0.42
				if casing.velocity.y < 0.41:
					casing.angle = PI * 0.5
					casing.spin = 0.0

func _advance_brass(casing: Casing, previous_y: float, delta: float) -> bool:
	# Let the full length leave the cheek before it starts tumbling.
	if casing.life < CASE_LIFE - .03:
		var turn := casing.spin * delta
		casing.orientation = casing.orientation.rotated(casing.spin_axis, turn) * Basis(Vector3.UP, turn * .67)
	if casing.velocity.y >= 0.0 or casing.position.y > casing.floor_height:
		return false
	# A predicted height schedules a probe only. Recheck under the moving
	# centre at each impact, including bounces that carry it off the deck.
	var at := casing.position
	var flak := casing.kind == CaseKind.DRAGONFLY
	if flak and at.distance_squared_to(_camera_position()) > Ammo.CASE_END_SQ:
		return true
	var heavy := casing.kind == CaseKind.THRESHER
	var radius := Ammo.CASE_RADIUS if flak else Brass.rest_height(heavy)
	var from := Vector3(at.x, previous_y + radius + .08, at.z)
	var hit := AsterArt.ray(get_world_3d(), from, at - Vector3.UP * 12.0, CASE_MASK)
	if hit.is_empty() or hit.normal.y < .64:
		casing.floor_height = at.y - 2.0
		return false
	casing.floor_height = hit.position.y + radius
	if at.y > casing.floor_height:
		return false
	casing.position.y = casing.floor_height
	if casing.audio_pending:
		_casing_contact(casing, hit)
	casing.velocity *= Vector3(.64, -.24, .64)
	casing.spin *= .42
	if casing.velocity.y >= .41:
		return false
	if flak:
		return true
	var support := hit.collider as StaticBody3D
	var normal: Vector3 = hit.normal
	if support != null and not support is AnimatableBody3D and normal.y >= .98 \
			and AsterPlayerMovementAudio._surface_at(support, hit.position) != &"sand":
		var axis := casing.orientation.y.slide(normal).normalized()
		if axis.is_zero_approx():
			axis = Vector3.FORWARD.slide(normal).normalized()
		casing.orientation = Basis(axis.cross(normal), axis, normal)
		casing.position = hit.position + normal * radius
		var pose := Transform3D(casing.orientation.scaled(Vector3.ONE * casing.size), casing.position)
		if pose.origin.distance_squared_to(_game.player.eye.global_position) < Brass.REST_SQ and casing.life >= .36:
			pose = OperatorFlight.case_pose(casing.operator_id, pose)
			_brass.remember(pose, heavy, _case_time, support, casing.operator_id)
	return true

func _casing_contact(casing: Casing, hit: Dictionary) -> void:
	casing.audio_pending = false
	if _game.lost:
		return
	var hard := AsterPlayerMovementAudio._surface_at(hit.collider, hit.position) != &"sand"
	match casing.kind:
		CaseKind.OPERATOR:
			if _game.player.alive:
				_game.player.weapon_audio.case_hit(hit.position, hard, casing.operator_id)
		CaseKind.CREW:
			_game.turret_audio.case_hit(&"Operator", hit.position, hard)
		CaseKind.THRESHER:
			_game.turret_audio.case_hit(&"T1", hit.position, hard)
		CaseKind.DRAGONFLY:
			_game.turret_audio.case_hit(&"T3", hit.position, hard)

func _process(_delta: float) -> void:
	var eye := _camera_position()
	_draw_rounds(eye)
	_draw_cases(eye)

func _draw_rounds(eye: Vector3) -> void:
	var regular := 0
	var tapered := 0
	var gauss := 0
	var sniper := 0
	var drawn := 0
	# At full AA saturation shed the longest-flying Dragonfly trails first.
	# Keep the operator's rounds, slower artillery and rockets in the same budget.
	var skip_flak := _rounds.size() - MAX_TRACERS
	if skip_flak > 0:
		for bullet in _rounds:
			if bullet.traveled <= .001:
				skip_flak -= 1
	_ammo.begin_projectiles()
	_flight.begin()
	_operator_fx.begin_projectiles()
	for bullet in _rounds:
		if drawn >= MAX_TRACERS:
			break
		if bullet.traveled <= 0.001:
			continue
		if skip_flak > 0 and bullet.dragonfly:
			skip_flak -= 1
			continue
		drawn += 1
		var color: Color = TRACER_COLORS[bullet.payload]
		if bullet.enhanced and bullet.operator_id == &"lmg":
			color = Color("#99e9ff")
		if bullet.operator_visible and _operator_fx.push_projectile(bullet.operator_id, bullet.position,
				bullet.direction, bullet.traveled, bullet.position.distance_squared_to(eye), color, bullet.lip_delta):
			continue
		var basis: Basis
		var tip := bullet.position
		if bullet.fx03:
			var rocket := bullet.projectile == Projectile.ROCKET
			var special := bullet.payload == (Payload.CLUSTER if rocket else Payload.HIGH_EXPLOSIVE)
			var shot := bullet.flight_pose()
			if _flight.push(rocket, special, shot, bullet.traveled, bullet.flight_age, color,
					shot.origin.distance_squared_to(eye)):
				continue
			# Keep the distant taper on the same visible path when changing detail.
			basis = shot.basis
			tip = shot.origin
		else:
			var up := Vector3.UP if absf(bullet.direction.y) < 0.98 else Vector3.RIGHT
			basis = Basis.looking_at(bullet.direction, up)
		if bullet.gauss:
			var gauss_size := Vector3.ONE if bullet.payload == Payload.STANDARD else Vector3(1.8, 1.8, 1.3)
			var gauss_pose := _tracer_pose(bullet, basis, gauss_size, GAUSS_TRACER_LENGTH)
			if bullet.heavy:
				# Continue the Stinger's cold muzzle tint on both levels of detail.
				color = Color("#c6e7ff") if bullet.payload == Payload.STANDARD else AsterTurretTuning.PAYLOAD_COLORS[bullet.payload]
			elif bullet.payload == Payload.STANDARD:
				color = Color("#ffe3b7")
			if not bullet.heavy:
				_sniper_mesh.set_instance_transform(sniper, gauss_pose)
				_sniper_mesh.set_instance_color(sniper, color)
				sniper += 1
			elif not _ammo.push_projectile(true, gauss_pose, color, bullet.position.distance_squared_to(eye)):
				_gauss_mesh.set_instance_transform(gauss, gauss_pose)
				_gauss_mesh.set_instance_color(gauss, color)
				gauss += 1
			continue
		var size := Vector3(4.2, 4.2, 2.5) if bullet.blast_radius > 0.0 else Vector3.ONE if bullet.heavy else Vector3(0.70, 0.70, 0.78)
		if bullet.projectile == Projectile.ROCKET:
			size = Vector3(2.9, 2.9, 1.6)
		elif bullet.operator_id == &"launcher":
			size = Vector3(2.1, 2.1, 2.5)
		elif bullet.operator_id == &"shotgun":
			size = Vector3(.26, .26, .78)
		if bullet.payload != Payload.STANDARD:
			size *= Vector3(1.66, 1.66, 1.36)
		var pose := _tracer_pose(bullet, basis, size, TRACER_LENGTH, tip)
		if bullet.dragonfly and _ammo.push_projectile(false, pose, color, bullet.position.distance_squared_to(eye)):
			continue
		var batch := _tapered_mesh if bullet.tapered else _round_mesh
		var slot := tapered if bullet.tapered else regular
		batch.set_instance_transform(slot, pose)
		batch.set_instance_color(slot, color)
		if bullet.tapered:
			tapered += 1
		else:
			regular += 1
	_round_mesh.visible_instance_count = regular
	_tapered_mesh.visible_instance_count = tapered
	_gauss_mesh.visible_instance_count = gauss
	_sniper_mesh.visible_instance_count = sniper
	_ammo.finish_projectiles()
	_flight.finish()
	_operator_fx.finish_projectiles()

func _draw_cases(eye: Vector3) -> void:
	var legacy := 0
	var reserved := 0
	for casing in _cases:
		if casing.kind == CaseKind.DRAGONFLY and casing.position.distance_squared_to(eye) <= Ammo.CASE_END_SQ:
			reserved += 1
		if casing.kind != CaseKind.LEGACY:
			continue
		var size := casing.size * minf(1.0, casing.life / 0.36)
		_case_mesh.set_instance_transform(legacy, Transform3D(Basis(Vector3.FORWARD, casing.angle).scaled(Vector3.ONE * size), casing.position))
		legacy += 1
	_case_mesh.visible_instance_count = legacy
	_brass.begin(legacy + reserved)
	_operator_fx.begin_cases()
	for kind in _case_order:
		if kind == CaseKind.DRAGONFLY:
			_ammo.begin_cases(reserved, Brass.MAX_NEAR - _brass._near)
			if reserved == 0:
				break
		for casing in _cases:
			if casing.kind != kind:
				continue
			var distance := casing.position.distance_squared_to(eye)
			if distance > Brass.LIMIT_SQ:
				continue
			var size := casing.size * minf(1.0, casing.life / .36)
			var pose := Transform3D(casing.orientation.scaled(Vector3.ONE * size), casing.position)
			if kind == CaseKind.DRAGONFLY:
				_ammo.push_case(pose, distance)
				continue
			if (kind == CaseKind.OPERATOR or kind == CaseKind.CREW) and casing.operator_id != &"":
				var id := casing.operator_id
				var shown := OperatorFlight.case_pose(id, pose)
				if _operator_fx.push_case(_brass, id, shown, distance):
					continue
			_brass.push(pose, kind == CaseKind.THRESHER, distance)
	_ammo.finish_cases()
	_brass.submit_rest(eye, _case_time, _operator_fx)
	_operator_fx.finish_cases()
	_brass.finish()

static func _tracer_pose(bullet: Round, basis: Basis, size: Vector3, mesh_length: float,
		tip := Vector3.INF) -> Transform3D:
	var length := minf(bullet.traveled, mesh_length * size.z)
	size.z = length / mesh_length
	if not tip.is_finite():
		tip = bullet.position
	var pose := Transform3D(basis.scaled_local(size), tip + basis.z * (length * 0.5))
	if bullet.dragonfly:
		return Ammo.align_t3(pose, bullet.muzzle_delta, bullet.traveled, mesh_length)
	return pose
