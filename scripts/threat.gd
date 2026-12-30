class_name AsterThreat
extends RefCounted

const Kind = AsterBug.Kind
const Type = AsterTurretTuning.Type
const Zone = AsterDamage.Zone

var value := 0.0
var _left := 0.0

func update(game: Node, delta: float) -> void:
	_left -= delta
	if _left > 0.0:
		return
	_left = game.balance.threat_period
	var target := estimate(game)
	value = target if target == 0.0 or target - value >= 0.18 else lerpf(value, target, 0.65)

func estimate(game: Node) -> float:
	var tuning: AsterBalance = game.balance
	var ground := Vector4.ZERO
	var air := Vector4.ZERO
	var origin: Vector3 = game.gate.global_position
	for bug: AsterBug in game.assault.enemies:
		if not is_instance_valid(bug) or bug.hp <= 0.0:
			continue
		var sample := _sample(bug.global_position, origin, bug.hp, _armor(bug._zone_armor), _attack_weight(bug.kind, bug._power, tuning), tuning)
		if bug.is_airborne():
			air += sample
		else:
			ground += sample
	var trial: Node = game.assault.battle_trial
	if trial != null and trial.full_native:
		var contacts: Array = trial.pool.contacts()
		var points: PackedVector3Array = contacts[7]
		var health: PackedFloat32Array = contacts[2]
		var kinds: PackedInt32Array = contacts[3]
		var airborne: PackedByteArray = contacts[6]
		var profiles: Dictionary[int, Vector2] = {}
		for i in points.size():
			var kind := kinds[i]
			if not profiles.has(kind):
				var power: float = trial.ground.stats[kind].power if trial.mixed else tuning.ground_damage
				profiles[kind] = Vector2(_armor(tuning.bug_armor(kind)), _attack_weight(kind, power, tuning))
			var profile := profiles[kind]
			var sample := _sample(points[i], origin, health[i], profile.x, profile.y, tuning)
			if airborne[i]:
				air += sample
			else:
				ground += sample
	var enemy_force := ground.x + air.x
	if enemy_force <= 0.0:
		return 0.0

	var breaches := 0
	var barriers := 0.0
	for wall: AsterStructure in game.walls:
		if not wall.blocking:
			breaches += 1
			continue
		var base := tuning.wall_hp
		barriers += (wall.hp / base + wall.armor_rating() / tuning.threat_armor_reference) * tuning.threat_barrier_weight
	var core: AsterStructure = game.core
	barriers += (core.hp / tuning.core_hp + core.armor_rating() / tuning.threat_armor_reference) * 2.0
	enemy_force += ground.x * tuning.threat_breach_gain * minf(1.0, breaches / 3.0)

	var ground_cover := 0.0
	var air_cover := 0.0
	for turret: AsterTurret in game.turrets:
		if turret.rebuilding or turret.hp <= 0.0 or not turret._mount_ready():
			continue
		if turret.tuning.type != Type.DRAGONFLY and ground.w > 0.0:
			ground_cover += _firepower(turret, ground, tuning)
		if (turret.air_pod or turret.tuning.type in [Type.THRESHER, Type.DRAGONFLY]) and air.w > 0.0:
			air_cover += _firepower(turret, air, tuning, true)
	var defense := barriers * (ground.x / (ground.x + air.x)) + 1.0
	defense += minf(ground_cover, ground.x * 2.5) + minf(air_cover, air.x * 2.5)
	var supply: AsterSupply = game.warehouse
	var loaded := float(game.ammo_fleet.drones.size()) / tuning.drone_limit
	var repair := float(game.engineering.robots.size()) / tuning.engineer_limit
	var load_improved: float = game.drone_tuning.stat(AsterDroneTuning.Path.SPEED) / tuning.drone_base_speed
	var repair_improved: float = game.engineering.robot_tuning.stat(AsterEngineeringTuning.Robot.REPAIR) / tuning.engineer_repair
	defense += tuning.threat_support_weight * (loaded * supply.fill_fraction() * sqrt(load_improved) + repair * sqrt(repair_improved))
	if ground.w > 0.0 and game.barrage.can_engage():
		defense += tuning.threat_support_weight
	if not game.daylight.storm_active() and (game.orbital.point.is_finite() or (game.orbital.cooldown <= 0.0 and game.combat_points >= tuning.orbital_price)):
		defense += tuning.threat_support_weight
	if game.recovery_left <= 0.0 and game.combat_points >= tuning.recovery_price:
		defense += tuning.threat_support_weight * 0.5
	return clampf(enemy_force / (enemy_force + defense), 0.0, 1.0)

func _sample(point: Vector3, origin: Vector3, health: float, armor: float, weight: float, tuning: AsterBalance) -> Vector4:
	var distance := AsterArt.horizontal(point - origin).length()
	var at_perimeter := 1.0 - smoothstep(0.0, tuning.threat_approach_distance, distance)
	if point.z < origin.z and absf(point.x) < AsterTerrain.FRONT_HALF_WIDTH:
		at_perimeter = 1.0
	var approach := lerpf(0.16, 1.0, at_perimeter)
	var hp := sqrt(clampf(health / tuning.ground_hp, 0.0, 100.0))
	var load := hp * (1.0 + armor / tuning.threat_armor_reference) * weight * approach
	return Vector4(load, load * armor, load * distance, 1.0)

func _armor(armor: PackedFloat32Array) -> float:
	if armor.size() <= Zone.LEG:
		return 0.0
	return armor[Zone.HEAD] * 0.28 + armor[Zone.BODY] * 0.27 + armor[Zone.BACK] * 0.19 + armor[Zone.SIDE] * 0.16 + armor[Zone.LEG] * 0.10

func _attack_weight(kind: int, power: float, tuning: AsterBalance) -> float:
	match kind:
		Kind.CATAPULT:
			power = tuning.catapult_damage * 2.0 * tuning.bug_attack_period / tuning.catapult_period
		Kind.SHOOTER:
			power = tuning.shooter_damage * tuning.shooter_burst * tuning.bug_attack_period / tuning.shooter_period
		Kind.KAMIKAZE:
			power = tuning.kamikaze_damage
		Kind.TRANSPORTER:
			power = tuning.flyer_damage * 1.8
	return 1.0 + tuning.threat_attack_gain * (sqrt(maxf(power, 0.0) / tuning.ground_damage) - 1.0)

func _firepower(turret: AsterTurret, targets: Vector4, tuning: AsterBalance, flying := false) -> float:
	var air := flying and turret.air_pod != null
	var rounds := turret.air_pod.rounds if air else turret.ground_rounds()
	var capacity := turret.capacity()
	if turret.air_pod:
		capacity = floori(capacity * .5) if air else ceili(capacity * .5)
	var paid_ammo := float(rounds) / capacity
	var readiness := 0.0 if rounds <= 0 or not turret.has_box else 0.30 + 0.70 * sqrt(paid_ammo)
	if turret.reload_left > 0.0 and not turret.air_pod:
		readiness *= 0.2
	var falloff := turret.detection_range() / maxf(targets.z / targets.x, 1.0)
	var reach := clampf(falloff, 0.12, 1.0)
	var rate := turret.tuning.firing_rate()
	if turret.tuning.type == Type.BULBA:
		rate = turret.tuning.stat(AsterTurretTuning.BulbaPath.SALVO_SIZE) / maxf(1.0, rate)
	var damage := AsterDamage.after_armor(tuning.bulba_air_damage if air else turret.tuning.damage(), targets.y / targets.x, turret.tuning.penetration())
	return damage * rate * readiness * reach * turret.hp / turret.max_hp / tuning.threat_turret_dps_unit
