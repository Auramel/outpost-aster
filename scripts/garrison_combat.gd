extends RefCounted

# One batched query per match and physics step. The native pool chooses
# contacts. Only this scene adapter can pull a trigger or apply a repair.
const Catalog := preload("res://scripts/weapon_tuning.gd")
const Config := preload("res://scripts/operator_config.gd")
const HMG := preload("res://scripts/manual_hmg.gd")
const Bipod := preload("res://scripts/operator_bipod.gd")
const Rest := preload("res://scripts/garrison_rest.gd")
const Fault := preload("res://scripts/sand_fault.gd")
const Audio := preload("res://scripts/garrison_combat_audio.gd")
const P := AsterRifleTuning.Path
const R := AsterRepairTuning.Path
const Payload := AsterTurretTuning.Payload
const COUNT := AsterBalance.GARRISON_MAX
const SOCKETS := [0, 3]
const COVER := AsterArt.SOLID | AsterArt.ACCESS | AsterArt.TURRET_FIRE_COVER
const SAFE := COVER | AsterArt.PLAYER | AsterArt.ENGINEER | AsterBugProjectile.CREW_LAYER
const EYE := Vector3(0, 1.48, 0)
# Coordinates relative to Butt, in metres after WORLD_GRIP. These drive
# non-rendered simulation only. In game, use each model’s actual anchors.
const SHOULDER := Vector3(.109, 1.327, -.119)
const TIP := {&"rifle": Vector3(0, .0617772, -.7945814), &"lmg": Vector3(0, .0380365, -.7678215),
	&"sniper": Vector3(0, .05567981, -.99825945)}
const PORT := {&"rifle": Vector3(.0171768, .0786924, -.4139709), &"lmg": Vector3(.0229508, .03094495, -.3945481),
	&"sniper": Vector3(.01988565, .06840662, -.35714621)}
const SECTOR := Vector3(78., 54., 63.)
const REACTION := .16
const TRAVERSE := 4.7
const POST_TOLERANCE := .54
const REJECT_TIME := .50

class Action:
	var id := 0
	var kind := -1
	var gun: HMG
	var tuning: AsterTuning
	var fault := Fault.new()
	var rng := RandomNumberGenerator.new()
	var query := PhysicsRayQueryParameters3D.new()
	var barrel: AsterEffects.Burst.Barrel
	var salvo: AsterEffects.Fx04Salvo
	var speed := 0.
	var reach := 0.
	var lock := 0
	var rejected := 0
	var retry := 0.
	var continuation := 0
	var settle := 0.
	var trigger := 0.
	var heading := Vector3.ZERO
	var previous_aim := Vector3.INF
	var recoil := 0.
	var reload_left := 0.
	var reload_time := 0.
	var belt_phase := 0.
	var age := INF
	var beam_left := 0.
	var working := false


var people: Array[CharacterBody3D] = []
var guns: Array[Node3D] = []
var shots := PackedInt64Array()
var blocked := 0
var repairs := 0
var target_us := 0
var target_calls := 0
var _game: Node
var _director: Node
var _world: World3D
var _audio := Audio.new()
var _step := 0
var _profile := false
var _action: Array[Action] = []
var _posts := PackedVector3Array()
var _locks := PackedInt64Array()
var _rejected := PackedInt64Array()


func setup(game: Node, director: Node) -> void:
	_game = game
	_director = director
	_world = director.get_world_3d()
	_audio.pool = game.turret_audio
	_profile = "--garrison-profile" in OS.get_cmdline_user_args()
	_action.resize(COUNT)
	_posts.resize(COUNT * 4)
	_locks.resize(COUNT)
	_rejected.resize(COUNT)
	shots.resize(AsterSupply.Ammo.size())
	for i: int in SOCKETS:
		var gun := game.player.emplacements[i] as HMG
		guns.append(gun)
		gun.assigned = true


func release(id: int) -> void:
	for i in _action.size():
		var a := _action[i]
		if a and a.id == id:
			_release(a)
			_action[i] = null
			return


func stop() -> void:
	for gun in guns:
		if is_instance_valid(gun):
			gun.release_crew()
			gun.assigned = false
	guns.clear()
	people.clear()
	_action.clear()
	_world = null
	_game = null
	_director = null
	_audio.pool = null


func _mount(index: int) -> HMG:
	var slot := SOCKETS.find(index)
	if slot < 0 or slot >= guns.size() or not is_instance_valid(guns[slot]):
		return null
	var gun := guns[slot] as HMG
	if gun.is_queued_for_deletion() or not gun.is_inside_tree() or not gun.assigned:
		return null
	return gun


func gun_status(index: int) -> int:
	var gun := _mount(index)
	if not gun or not gun.supported:
		return 0
	if gun.rebuilding:
		return 3
	return 2 if gun.occupied or gun.claim_left > 0. else 1


func at_grips(m: Dictionary) -> bool:
	var gun := _mount(m.gun)
	return gun != null and gun.crew == m.id and gun.crew_spot().distance_squared_to(m.body.global_position) < .22 ** 2


func gun_point(index: int, repair: bool) -> Vector3:
	var gun := _mount(index)
	if not gun:
		return Vector3.INF
	if repair:
		return gun.to_global(Vector3(-1.15 if index == 0 else 1.15, 0, .92))
	return gun.to_global(Vector3(0, 0, 1.27))


func _bind(m: Dictionary) -> Action:
	var a := Action.new()
	a.id = m.id
	a.rng.seed = 1344561 + a.id * 31
	a.fault.rng.seed = 702907 + a.id * 79
	a.query.collision_mask = SAFE
	a.query.hit_from_inside = true
	a.query.exclude = [m.body.get_rid()]
	a.speed = AsterBallistics.OPERATOR_SPEEDS[m.weapon]
	a.heading = m.facing
	if m.weapon == &"hmg":
		a.gun = _mount(m.gun)
		if a.gun:
			a.query.exclude = [m.body.get_rid(), a.gun._collider.get_rid()]
		a.reach = Config.HMG_RANGE
	else:
		a.kind = Catalog.IDS.find(m.weapon)
		a.tuning = _game.player.weapons.tunings[a.kind]
		a.reload_time = Catalog.reload_duration(a.kind, _game.balance)
		if a.kind == Catalog.Kind.LMG and m.view:
			m.view.weapon.feed_fault = a.fault
		a.barrel = AsterEffects.Burst.Barrel.new(true, m.post * 71 + 3)
		if a.kind != Catalog.Kind.RIFLE:
			a.salvo = AsterEffects.Fx04Salvo.new(m.weapon)
	return a


func _release(a: Action) -> void:
	if is_instance_valid(a.gun) and a.gun.crew == a.id:
		a.gun.release_crew()
	a.lock = 0
	a.continuation = 0
	a.reload_left = 0.
	a.belt_phase = 0.
	a.fault.cancel()


func _service(m: Dictionary, a: Action, delta: float) -> void:
	if m.post >= SOCKETS.size() or m.gun != SOCKETS[m.post] or gun_status(m.gun) != 3 or a.gun != _mount(m.gun):
		return
	if gun_point(m.gun, true).distance_squared_to(m.pos) > POST_TOLERANCE ** 2:
		return
	var gun := a.gun
	var point := gun.attack_position()
	m.aim = point
	if not a.working:
		a.working = true
		a.settle = REACTION
		a.beam_left = 0.
	a.settle -= delta
	if a.settle > 0.:
		return
	var tuning: AsterRepairTuning = _game.player.repair_tuning
	var at: Vector3 = m.pos + EYE
	var tip: Vector3 = m.view.muzzle() if m.view else at.move_toward(point, .53)
	if not tip.is_finite() or at.distance_squared_to(point) > tuning.stat(R.RANGE) ** 2:
		return
	a.query.from = at
	a.query.to = tip
	if not _world.direct_space_state.intersect_ray(a.query).is_empty():
		return
	var surface := AsterArt.ray(_world, tip, point, COVER)
	if surface.is_empty() or AsterArt.hit_target(surface.collider) != gun:
		return
	# Do not call work_nearby. The operator is responsible for one gun.
	if not _game.engineering.work(gun, tuning.stat(R.RATE) * delta, false):
		return
	m.repairing = true
	repairs += 1
	a.beam_left -= delta
	if a.beam_left <= 0.:
		a.beam_left = .07
		_game.effects.repair_beam(tip, surface.position)


func _personal_ready(m: Dictionary, a: Action, delta: float) -> bool:
	if a.fault.severity:
		a.fault.begin()
		a.fault.advance(delta)
		m.reload = a.fault.progress()
		return false
	if m.magazine > 0:
		return true
	if m.reserve <= 0:
		return false
	if a.reload_left <= 0.:
		a.reload_left = a.reload_time
		m.reload = .00001
		return false
	var previous := 1. - a.reload_left / a.reload_time
	a.reload_left = Catalog.reload_remaining(a.reload_left, delta)
	var phase := 1. - a.reload_left / a.reload_time
	_audio.reload_progress(m.body, m.weapon, previous, phase, a.reload_time)
	if a.reload_left == 0.:
		return _director.finish_reload(a.id)
	m.reload = phase
	return false


func _station_ready(m: Dictionary, a: Action) -> bool:
	if m.post >= SOCKETS.size() or m.gun != SOCKETS[m.post] or gun_status(m.gun) != 1 or a.gun != _mount(m.gun):
		_release(a)
		return false
	var gun := a.gun
	var boarding := gun.crew != a.id
	var spot := gun_point(m.gun, false) if boarding else gun.crew_spot()
	if spot.distance_squared_to(m.pos) > POST_TOLERANCE ** 2 or not gun.take_crew(a.id):
		_release(a)
		return false
	if boarding:
		# The last operator may have left the grips at a traverse limit.
		a.heading = m.facing
		if not gun.crew_aim(a.heading, m.body):
			_release(a)
			return false
		m.pos = m.body.global_position
	var belt := 1. - gun.reload_left / Config.HMG_RELOAD
	if gun.reload_left > 0. or a.belt_phase > 0.:
		_audio.reload_progress(gun, &"hmg", a.belt_phase, belt, Config.HMG_RELOAD)
		a.belt_phase = belt if gun.reload_left > 0. else 0.
		m.reload = a.belt_phase
	return gun.rounds > 0 and gun.reload_left <= 0. and not gun.fault.severity


func _prepare(i: int, m: Dictionary, delta: float) -> bool:
	var a := _action[i]
	if a and (m.is_empty() or a.id != m.id):
		_release(a)
		_action[i] = null
		a = null
	if m.is_empty() or not is_instance_valid(m.body) or not m.body.alive:
		return false
	people.append(m.body)
	if m.weapon == &"":
		return false
	if a:
		a.previous_aim = m.aim
	m.shot = false
	m.repairing = false
	m.reload = 0.
	m.target = 0
	m.aim = Vector3.INF
	if not a:
		a = _bind(m)
		_action[i] = a
	if a.barrel:
		a.barrel.tick(delta)
		if a.salvo:
			a.salvo.tick(delta)
		if a.kind == Catalog.Kind.SNIPER and a.age < AsterWeaponAudio.BOLT_RETURN:
			_audio.cycle(m.body, a.age, a.age + delta, a.reload_left > 0.)
	a.age += delta
	a.retry = maxf(0., a.retry - delta)
	a.trigger = maxf(-delta, a.trigger - delta)
	if m.braced:
		# Only the M-75 transmits a short impulse through the support.
		var impulse := a.kind == Catalog.Kind.LMG and a.age < Bipod.IMPULSE_TIME
		a.recoil = Bipod.sight_kick(Bipod.impulse_curve(a.age)) if impulse else 0.
	else:
		a.recoil = Catalog.sight_return(a.recoil, delta)
	if m.duty != &"repair":
		a.working = false
	if m.duty != &"fire":
		_release(a)
		if m.duty == &"repair":
			_service(m, a, delta)
		return false
	var eye: Vector3 = m.pos + EYE
	var sector := SECTOR
	if m.weapon == &"hmg":
		if not _station_ready(m, a):
			a.lock = 0
			return false
		eye = a.gun.to_global(Vector3(0, 1.25, 0))
		sector = Vector3(Config.HMG_YAW, Config.HMG_DOWN, Config.HMG_UP)
	else:
		if not _personal_ready(m, a, delta):
			a.lock = 0
			return false
		a.reach = a.tuning.stat(P.RANGE)
		if m.braced:
			# The fixed support is level. Apply the same stops as the player's bipod.
			sector = Vector3(Config.BIPOD_YAW, minf(Config.BIPOD_DOWN, rad_to_deg(-Bipod.MIN_PITCH)),
				minf(Config.BIPOD_UP, rad_to_deg(Bipod.MAX_PITCH)))
	var visible_range: float = _game.daylight.visual_range(a.reach, false)
	_posts[4*i] = eye
	_posts[4*i+1] = m.facing
	_posts[4*i+2] = Vector3(visible_range, cos(deg_to_rad(sector.x)), sin(deg_to_rad(sector.y)))
	_posts[4*i+3] = Vector3(sin(deg_to_rad(sector.z)), float(a.kind == Catalog.Kind.SNIPER), a.continuation)
	_locks[i] = a.lock
	_rejected[i] = a.rejected if a.retry > 0. else 0
	return true


func tick(delta: float, roster: Array) -> void:
	if delta <= 0. or not _game or _game.paused or _game.lost:
		return
	people.clear()
	_step += 1
	var armed := false
	for i in roster.size():
		if _prepare(i, roster[i], delta):
			armed = true
		else:
			_posts[4*i+2] = Vector3.ZERO
			if _action[i]:
				_action[i].continuation = 0
	var trial: Node = _game.assault.battle_trial
	if not armed or not is_instance_valid(trial) or not trial.full_native or trial.pending <= 0:
		for a in _action:
			if a:
				a.lock = 0
				a.continuation = 0
		return
	var pool: AsterSwarmMarch = trial.pool
	var before := Time.get_ticks_usec() if _profile else 0
	var answer := pool.garrison_targets(_posts, _locks, _rejected, _step % 6, SAFE)
	if _profile:
		target_us += Time.get_ticks_usec() - before
		target_calls += 1
	if answer.size() != 3:
		push_error("Garrison received an invalid targeting result")
		return
	var selected: PackedInt64Array = answer[0]
	var points: PackedVector3Array = answer[1]
	var resume: PackedInt32Array = answer[2]
	for i in roster.size():
		var a := _action[i]
		if not a or _posts[4*i+2].x <= 0.:
			continue
		a.continuation = resume[i]
		if selected[i] != a.lock:
			a.lock = selected[i]
			a.settle = REACTION + a.rng.randf() * .075
		if a.lock:
			_track(roster[i], a, pool, points[2*i], points[2*i+1], delta)


func _reject(a: Action, m: Dictionary) -> void:
	blocked += 1
	a.rejected = a.lock
	a.retry = REJECT_TIME
	a.lock = 0
	m.target = 0
	m.aim = Vector3.INF


func _clear(a: Action, eye: Vector3, origin: Vector3, center: Vector3, end: Vector3) -> bool:
	var space := _world.direct_space_state
	a.query.from = eye
	a.query.to = center
	if not space.intersect_ray(a.query).is_empty():
		return false
	a.query.to = origin
	if not space.intersect_ray(a.query).is_empty():
		return false
	return AsterBallistics.clear_path(_world, a.query, origin, end, a.speed)


func _track(m: Dictionary, a: Action, pool: AsterSwarmMarch, center: Vector3, velocity: Vector3, delta: float) -> void:
	var eye := _posts[4 * int(m.post)]
	var focus := AsterBallistics.intercept(eye, center, velocity, a.speed)
	if not pool.garrison_can_aim(_posts, m.post, focus):
		_reject(a, m)
		return
	var wanted := eye.direction_to(focus)
	var error := a.heading.angle_to(wanted)
	var slew := TRAVERSE * delta
	a.heading = a.heading.slerp(wanted, slew / error).normalized() if error > slew else wanted
	m.aim = eye + a.heading * eye.distance_to(focus)
	m.target = a.lock
	a.settle -= delta
	if a.gun:
		if not a.gun.crew_aim(a.heading, m.body):
			a.heading = -a.gun.cradle.global_basis.z
			_reject(a, m)
			return
		m.pos = m.body.global_position
	if error > slew or a.settle > 0. or a.trigger > 0. or (a.gun and a.gun._timer > 0.):
		return
	if pool.resolve(a.lock) < 0 or not m.body.alive or m.id != a.id:
		_reject(a, m)
		return
	# Native acquisition tests the current contact. An outward lead can
	# already be beyond the sights even with the muzzle inside shot range.
	var sight := a.gun.camera.global_position if a.gun else eye
	if sight.distance_squared_to(focus) > _posts[4 * int(m.post) + 2].x ** 2 or (
			m.braced and not Rest.can_aim(_director.points[m.post], focus, a.kind)):
		_reject(a, m)
		return
	var origin: Vector3
	var port: Vector3
	if a.gun:
		origin = a.gun.crew_muzzle()
	elif m.view:
		origin = m.view.muzzle()
		port = m.view.port()
	else:
		var tip: Vector3 = TIP[m.weapon]
		var eject: Vector3 = PORT[m.weapon]
		var aim: Vector3 = a.previous_aim if a.previous_aim.is_finite() else m.aim
		var frame: Transform3D
		if m.braced:
			frame = Rest.frame(_director.points[m.post], aim, a.age, a.kind)
		else:
			var shoulder: Vector3 = m.body.to_global(SHOULDER)
			var line := aim - shoulder
			var length := maxf(.001, line.length())
			var pitch := asin(clampf(line.y / length, -1., 1.)) - asin(clampf(tip.y / length, -.95, .95))
			var kick := smoothstep(0., .025, a.age) * (1. - smoothstep(.026, .106, a.age))
			var basis := Basis.from_euler(Vector3(pitch + .024 * kick, atan2(-line.x, -line.z), 0.))
			frame = Transform3D(basis, shoulder + basis.z * .019 * kick)
		origin = frame * tip
		port = frame * eject
	if not origin.is_finite() or (not a.gun and not port.is_finite()):
		_reject(a, m)
		return
	var solution := AsterBallistics.intercept(origin, center, velocity, a.speed)
	var distance := origin.distance_to(solution)
	if distance > a.reach or distance <= .01:
		_reject(a, m)
		return
	var cone := Config.HMG_SPREAD if a.gun else Catalog.spread_cone(a.kind, a.tuning, 1.)
	var disk := Vector2.from_angle(a.rng.randf() * TAU) * sqrt(a.rng.randf()) * cone
	var direction := origin.direction_to(solution)
	var side := direction.cross(Vector3.UP).normalized()
	if side.is_zero_approx():
		_reject(a, m)
		return
	# Recoil is a sight angle, not an extra term in the dispersion cone.
	direction = direction.rotated(side, a.recoil)
	var rise := side.cross(direction)
	direction = (direction + side * disk.x + rise * disk.y).normalized()
	if not _clear(a, eye, origin, center, origin + direction * distance):
		_reject(a, m)
		return
	if a.gun:
		if not a.gun.crew_trigger(a.id, m.body, direction):
			if not a.gun.fault.severity:
				_reject(a, m)
			return
		shots[HMG.AMMO] += 1
	else:
		if not a.fault.attempt(_game.daylight.storm_strength, Fault.PERSONAL[a.kind]):
			a.fault.begin()
			return
		if not _director.spend_round(a.id):
			return
		if m.magazine == 0 and m.reserve > 0:
			a.reload_left = a.reload_time
			m.reload = .00001
		var sniper := a.kind == Catalog.Kind.SNIPER
		var payload := Payload.PIERCING if sniper else Payload.STANDARD
		_game.ballistics.fire(origin, direction, a.reach, a.tuning.stat(P.DAMAGE), false, port, side, 0.,
			sniper, a.tuning.stat(P.PENETRATION), payload, m.body, not sniper, false, origin, Vector3.ZERO, m.weapon, true)
		var interval := 1. / a.tuning.stat(P.RATE)
		a.trigger = interval if sniper else a.trigger + interval
		if not m.braced:
			var kick: float = Catalog.KICK[a.kind] * (1. - a.tuning.stat(P.RECOIL))
			a.recoil = Catalog.sight_rise(a.recoil, kick, 1.)
		shots[Catalog.caliber(a.kind)] += 1
		a.barrel.fired()
		if a.salvo:
			a.salvo.fired(0, true, true)
		_game.effects.garrison_flash(origin, direction, a.barrel, a.salvo)
		if m.view:
			m.view.fire()
	_audio.shot(a.gun if a.gun else m.body, origin, m.weapon)
	a.age = 0.
	m.shot = true
