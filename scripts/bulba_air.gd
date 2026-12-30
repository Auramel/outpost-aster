extends RefCounted

# AsterSwarmMarch::BULBA_AIR is a sensor, not a sixth turret family.
const SENSOR := 5
const PORTS := AsterBulbaKit.PORTS_PER_POD
const Kind = AsterBug.Kind
const Scan = AsterTurret.TargetScan

var rounds := 0
var ground_gap := 0.
var ground_port := 0
var air_port := 0
var wait := 0.
var fired := 0
var raising := false

func reset(stock: int) -> void:
	rounds = stock / 2
	ground_gap = 0.
	raising = false
	wait = 0.
	fired = 0
	ground_port = 0
	air_port = 0

# Only distribute incoming stock. A quiet pod never lends its reserve.
func load_delivery(stock: int, amount: int) -> void:
	for i in amount:
		if rounds < stock + i - rounds:
			rounds += 1

func tick(gun: AsterTurret, delta: float, enemies: Array, scan: Scan) -> void:
	wait = maxf(0., wait - delta)
	if not gun.ready_to_fire() or not gun._mount_ready() or rounds <= 0:
		raising = false
		if fired:
			_finish(gun)
		return
	if fired:
		gun._bulba_aiming = true
	if wait > 0.:
		return
	# Both packs share the cradle. A ground salvo sets its pitch. An
	# independent intercept raises it once, then rechecks the live target.
	if gun._bulba_aiming:
		raising = false
		if gun._elevation.rotation.x < AsterBulbaKit.MIN_PITCH - .00001:
			return
	elif raising:
		if not gun._slew_bulba(gun._head.rotation.y, AsterBulbaKit.AIR_PITCH, delta):
			return
		raising = false
	var game: Node = gun._game
	var marker := gun._bulba_kit.muzzle(1., air_port)
	var origin := marker.global_position
	var id := acquire(game, origin, gun.detection_range(), enemies, scan)
	if not id:
		if fired:
			_finish(gun)
		else:
			wait = .15
		return
	if not gun._bulba_aiming:
		raising = true
		gun._slew_bulba(gun._head.rotation.y, AsterBulbaKit.AIR_PITCH, delta)
		return
	if not gun.fault.feed(game.daylight.storm_strength, gun.tuning.type):
		_finish(gun)
		return
	var axis := -marker.global_basis.z.normalized()
	if not game.fire_rocket(origin, origin + axis, game.balance.bulba_air_damage, gun, axis, id):
		return
	air_port = (air_port + 1) % PORTS
	rounds -= 1
	fired += 1
	gun._record_shot(1., .13)
	if fired == PORTS or not rounds:
		_finish(gun)
	else:
		wait = gun.tuning.launch_interval()

func _finish(gun: AsterTurret) -> void:
	wait = gun.tuning.stat(AsterTurretTuning.BulbaPath.SALVO_PAUSE)
	fired = 0

static func track(game: Node, id: int) -> PackedVector3Array:
	var trial: Node = game.assault.battle_trial
	if trial != null and trial.full_native:
		return trial.pool.gun_track(id, SENSOR, 0.)
	var bug := instance_from_id(id) as AsterBug
	if is_instance_valid(bug) and bug.is_airborne() and bug.turret_visible():
		return PackedVector3Array([bug.hit_point(), bug.velocity])
	return PackedVector3Array()

static func _priority(bug: AsterBug) -> float:
	match bug.kind:
		Kind.THUNDERWING: return 5.
		Kind.KAMIKAZE: return 4.
		Kind.TRANSPORTER: return 3. if bug is AsterSpecialFlyer and bug.has_passenger() else 0.
	return 2. if bug.state == &"dive" else 1.

static func acquire(game: Node, origin: Vector3, reach: float, enemies: Array, scan: Scan = null) -> int:
	var trial: Node = game.assault.battle_trial
	var native: bool = trial != null and trial.full_native
	var ids := PackedInt64Array()
	if native:
		ids = trial.pool.rank_gun(origin, reach, 0., 0., 0, 0., PackedVector3Array(), SENSOR)
	else:
		if scan == null:
			scan = Scan.new()
		if not scan.prepared:
			scan.prepare(enemies)
		if not scan.weights.has(SENSOR):
			var weights := PackedFloat32Array()
			weights.resize(enemies.size())
			for i in enemies.size():
				if scan.masks[i] & Scan.AIR:
					weights[i] = _priority(enemies[i])
			scan.weights[SENSOR] = weights
		for i in scan.order.rank_direct(scan.points, scan.masks, scan.weights[SENSOR], Scan.AIR, origin, reach * reach):
			ids.append(enemies[i].get_instance_id())
	if ids.is_empty():
		return 0
	# Read live rounds so every launcher and every retarget sees earlier
	# assignments in this very tick. Removed missiles release their claim.
	var committed := {}
	for shot: AsterBallistics.Round in game.ballistics._rounds:
		if shot.air_id:
			committed[shot.air_id] = committed.get(shot.air_id, 0.) + shot.damage * game.balance.bulba_air_expected_fraction
	for id in ids:
		var hp: float = trial.pool.health(id) if native else (instance_from_id(id) as AsterBug).hp
		if hp <= committed.get(id, 0.):
			continue
		var pair := track(game, id)
		if not pair.is_empty() and AsterArt.ray(game.get_world_3d(), origin, pair[0], AsterArt.SOLID).is_empty():
			return id
	return 0
