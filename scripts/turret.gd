class_name AsterTurret
extends Node3D

const MUZZLE := Vector3(0.410, 0.014, -1.617)
const CASE_PORT := Vector3(0.552, 0.077, -0.223)
const STINGER_MUZZLE := Vector3(0, 0.015, -2.61)
const DRAGONFLY_MUZZLE := Vector3(0.72, 0.12, -1.69)
const BULBA_MUZZLE := Vector3(0.61, 0.37, -0.79)
const Type = AsterTurretTuning.Type
const Path = AsterTurretTuning.Path
const Stinger = AsterTurretTuning.StingerPath
const Bulba = AsterTurretTuning.BulbaPath
const MODEL_PARTS := [
	[&"turret_base", &"turret_head", &"thresher_mount", &"thresher_cartridge", &"thresher_wreck"],
	[&"stinger_base", &"stinger_head", &"stinger_barrel", &"stinger_cartridge", &"stinger_wreck"],
	[&"dragonfly_base", &"dragonfly_head", &"dragonfly_guns", &"dragonfly_cartridge", &"dragonfly_wreck"],
	[&"bulba_base", &"bulba_head", &"bulba_pods", &"bulba_cartridge", &"bulba_wreck"],
]
const HEAD_HEIGHTS := [0.79, 0.97, 1.04, 0.97]
const REST_ELEVATIONS := [0.0, 0.0, 15.0, 56.0]
var title: String
var hp: float
var max_hp: float
var rounds: int
var has_box := true
var rebuilding := false
var wall: AsterStructure
var site: AsterTurretSite
var direct_ramp := false
var facing := Vector3.BACK
var target: Node3D
var shots_fired := 0
var delivery_drone: AsterAmmoDrone
var reload_left := 0.0
var _reload_rounds := 0
var tuning: AsterTurretTuning
var _game: Node
var _balance: AsterBalance
var _head := Node3D.new()
var _elevation := Node3D.new()
var _carriage := Node3D.new()
var _kit: AsterTurretKit
var _cartridge: MeshInstance3D
var _stinger_magazine: Node3D
var _stinger_muzzle: Node3D
var _drive_until_still := 0.0
var _drive_motion := false
var _special_magazine: MeshInstance3D
var _salvo_sequencers: Array[Node3D] = []
var _specialist_parts: Array[MeshInstance3D] = []
var _base_model: MeshInstance3D
var _kick := 0.0
var _barrels: Array[MeshInstance3D] = []
var _complete := Node3D.new()
var _wreck := Node3D.new()
var _damage_light: MeshInstance3D
var _damage_heavy: MeshInstance3D
var _search := 0.0
var _shot_timer := 0.0
var _salvo_left := 0
var _salvo_started := false
var _salvo_aim := Vector3.ZERO
var _tracking_exclusions: Array[RID] = []
var _muzzle_exclusions: Array[RID] = []
var _fire_cover: CollisionObject3D

static func base_health(balance: AsterBalance, kind: int) -> float:
	return balance.turret_hp if kind == Type.THRESHER else balance.specialized_turret_hp[kind - 1]

func setup(game: Node, name_on_base: String, base_wall: AsterStructure, via_ramp: bool, upgrades: AsterTurretTuning) -> void:
	_game = game
	_balance = game.balance
	tuning = upgrades
	title = name_on_base
	wall = base_wall
	direct_ramp = via_ramp
	if is_instance_valid(wall):
		wall.support = self
		facing = wall.outward
		if is_instance_valid(wall.turret_bay_cover):
			_tracking_exclusions.append(wall.turret_bay_cover.get_rid())
	max_hp = site.fortified_health()
	hp = max_hp
	_game.fortification_tuning.upgraded.connect(_upgrade_fortification)
	rounds = capacity()
	add_child(_complete)
	add_child(_wreck)
	_complete.add_child(_head)
	_head.position.y = HEAD_HEIGHTS[tuning.type]
	_head.add_child(_elevation)
	_elevation.rotation_degrees.x = REST_ELEVATIONS[tuning.type]
	_head.rotation.y = atan2(-facing.x, -facing.z)
	var parts: Array = MODEL_PARTS[tuning.type]
	_elevation.add_child(_carriage)
	_base_model = AsterTurretMeshes.attach(self, tuning.type, parts[0])
	var head_model := AsterTurretMeshes.attach(_head, tuning.type, parts[1])
	var weapon := AsterTurretMeshes.attach(_carriage, tuning.type, parts[2])
	if tuning.type == Type.THRESHER:
		_barrels.append(AsterTurretMeshes.attach(_carriage, Type.THRESHER, &"thresher_left"))
		_barrels.append(AsterTurretMeshes.attach(_carriage, Type.THRESHER, &"thresher_right"))
		if is_instance_valid(wall) and wall.is_outwork:
			_fire_cover = AsterArt.collider(self, Vector3(1.54, 1.18, 1.68), Vector3(0, .76, -.04), AsterArt.TURRET_FIRE_COVER)
			_tracking_exclusions.append(_fire_cover.get_rid())
			_muzzle_exclusions.append(_fire_cover.get_rid())
		_kit = AsterTurretKit.new()
		_kit.setup(_head, _complete, _base_model, head_model, weapon, _barrels)
		_kit.update_rank(AsterTurretKit.DRONE_DOCK, 0, AsterTurretTuning.MAX_LEVEL)
		_damage_light = AsterTurretMeshes.attach(_head, Type.THRESHER, &"turret_damage_light")
		_damage_heavy = AsterTurretMeshes.attach(_head, Type.THRESHER, &"turret_damage_heavy")
		AsterTerrain.headlight(_elevation, Vector3(0, 0.065, -0.46), Vector3(0, 0.0, -8), 2.15, 10.5, 23.0, 0.17)
		AsterArt.collider(self, Vector3(1.74, 1.55, 1.61), Vector3(0, 0.73, 0), AsterArt.TARGET, self, true)
	else:
		_stinger_magazine = Node3D.new() if tuning.type == Type.STINGER else null
		var magazine_pivot := _head
		if _stinger_magazine != null:
			_head.add_child(_stinger_magazine)
			magazine_pivot = _stinger_magazine
			AsterTurretMeshes.attach(_elevation, Type.STINGER, &"stinger_breech")
			_stinger_muzzle = Marker3D.new()
			_stinger_muzzle.position = STINGER_MUZZLE
			_carriage.add_child(_stinger_muzzle)
		var family: String = AsterTurretMeshes.FLEET[tuning.type]
		var optic := AsterTurretMeshes.attach(_head, tuning.type, StringName(family + "_optic"))
		_cartridge = AsterTurretMeshes.attach(magazine_pivot, tuning.type, StringName(family + "_supply"),
			Vector3(0, 0.02, 0.74))
		_specialist_parts.assign([head_model, weapon, optic, _cartridge, _base_model])
		AsterArt.collider(self, Vector3(1.86, 1.71, 1.72), Vector3(0, 0.85, 0), AsterArt.TARGET, self, true)
		if not is_instance_valid(wall) and position.y < 1.0:
			AsterArt.collider(self, Vector3(1.74, 0.50, 1.62), Vector3(0, 0.25, 0), AsterArt.SOLID, self)
	if _kit != null:
		_game.drone_tuning.visual_rank_changed.connect(_show_drone_dock)
		_show_drone_dock(AsterDroneTuning.Path.RELOAD, _game.drone_tuning.visual_rank(AsterDroneTuning.Path.RELOAD))
	tuning.visual_rank_changed.connect(_show_upgrade)
	for path in range(tuning.path_count()):
		var rank := tuning.visual_rank(path)
		if rank > 0.0:
			_show_upgrade(path, rank)
	AsterTurretMeshes.attach(_wreck, tuning.type, parts[4])
	_wreck.hide()
	_refresh_visual()

func _show_drone_dock(path: int, rank: float) -> void:
	if path == AsterDroneTuning.Path.RELOAD:
		_kit.update_rank(AsterTurretKit.DRONE_DOCK, rank, AsterTuning.MAX_LEVEL)

func _show_upgrade(path: int, rank: float) -> void:
	if path == Path.SPECIAL_AMMO:
		var payload: AsterTurretTuning.Payload = AsterTurretTuning.SPECIAL_PAYLOADS[tuning.type]
		if _kit != null:
			_kit.mark_special_ammo(payload, rank)
		else:
			if _special_magazine == null:
				var name := StringName(AsterTurretMeshes.FILES[tuning.type] + "_payload")
				_special_magazine = AsterTurretMeshes.attach(_cartridge, tuning.type, name)
			AsterTuning.reveal_piece(_special_magazine, rank)
			AsterTurretKit.mark_cartridge(_cartridge, payload, rank)
	elif _kit != null:
		_kit.update_rank(path, rank, AsterTurretTuning.MAX_LEVEL)
		if path == Path.CAPACITY:
			_kit.set_loaded(has_box, float(rounds) / capacity())
	elif tuning.type == Type.BULBA and path == Bulba.SALVO_SIZE:
		_show_salvo_sequencers(rank)
	elif path < _specialist_parts.size():
		var piece := _specialist_parts[path]
		AsterTurretMeshes.set_rank(piece, tuning.type, floori(rank))
		if tuning.type == Type.STINGER:
			var total := 0.0
			for branch in range(Stinger.size()):
				total += tuning.visual_rank(branch)
			AsterTurretMeshes.set_rank(_base_model, tuning.type, floori(total / Stinger.size()))

func _show_salvo_sequencers(rank: float) -> void:
	if _salvo_sequencers.is_empty():
		for side: float in [-1, 1]:
			var sequencer := Node3D.new()
			sequencer.position = Vector3(side * 0.61, 0.43, 0.43)
			_carriage.add_child(sequencer)
			AsterArt.box(sequencer, Vector3(0.24, 0.085, 0.19), Vector3.ZERO, AsterArt.DARK)
			AsterArt.box(sequencer, Vector3(0.13, 0.023, 0.11), Vector3(0, 0.052, 0), AsterArt.AMBER, true)
			_salvo_sequencers.append(sequencer)
	for index in range(_salvo_sequencers.size()):
		AsterTuning.reveal_piece(_salvo_sequencers[index], rank - index)

func capacity() -> int:
	return roundi(tuning.stat(AsterTurretTuning.Path.CAPACITY))

func needs_drone_ammo(payload: int) -> bool:
	return not rebuilding and reload_left <= 0.0 and payload > 0 and capacity() - rounds >= payload

func start_drone_reload(amount: int) -> int:
	if amount <= 0 or rebuilding or reload_left > 0.0:
		return 0
	_reload_rounds = clampi(capacity() - rounds, 0, amount)
	if _reload_rounds > 0:
		reload_left = _game.drone_tuning.reload_time(float(_reload_rounds) / capacity())
		_game.sound.emit_event(&"turret_reload", service_position(), 1.0, 1.0, Vector3.ZERO, self)
	return _reload_rounds

func _advance_reload(delta: float) -> void:
	if reload_left <= 0.0:
		return
	reload_left = maxf(0.0, reload_left - delta)
	if reload_left <= 0.00001:
		reload_left = 0.0
		has_box = true
		rounds = mini(capacity(), rounds + _reload_rounds)
		_reload_rounds = 0
		_game.sound.play_service(&"turret_seat", service_position(), self)

func attack_position() -> Vector3:
	return global_position + Vector3.UP * 0.58

func closest_point(point: Vector3) -> Vector3:
	var local := to_local(point)
	return to_global(Vector3(clampf(local.x, -0.87, 0.87), clampf(local.y, 0.0, 1.50), clampf(local.z, -0.80, 0.80)))

func service_position() -> Vector3:
	return global_position - facing * 0.75 + Vector3.UP * 0.77

func ready_to_fire() -> bool:
	return not rebuilding and reload_left <= 0.0 and has_box and rounds > 0

func _mount_ready() -> bool:
	return not is_instance_valid(wall) or wall.supports_turret()

func _upgrade_fortification(path: int, _level: int) -> void:
	if path != AsterFortificationTuning.branch(AsterFortificationTuning.Kind.TURRET, AsterFortificationTuning.Path.HP):
		return
	var previous := max_hp
	max_hp = site.fortified_health()
	if hp > 0.0 and not rebuilding:
		hp += max_hp - previous

func damage(amount: float, penetration := 0.0) -> void:
	if hp <= 0.0 or amount <= 0.0:
		return
	var armor: float = _game.fortification_tuning.turret_armor()
	hp = maxf(0.0, hp - AsterDamage.after_armor(amount, armor, penetration))
	if hp == 0.0:
		destroy()
	else:
		_game.sound.emit_event(&"structure_crack", attack_position(), 0.70, 1.2, Vector3.ZERO, self)

func destroy() -> void:
	if not rebuilding:
		_game.sound.emit_event(&"machine_break", attack_position(), 1.0, 1.0, Vector3.ZERO, self)
		_game.sound.end_motion(AsterSound.emitter_key(self))
	hp = 0.0
	rebuilding = true
	if _fire_cover != null:
		_fire_cover.set_deferred(&"collision_layer", 0)
	has_box = false
	rounds = 0
	reload_left = 0.0
	_reload_rounds = 0
	if is_instance_valid(delivery_drone):
		delivery_drone.cancel_delivery()
	target = null
	_salvo_left = 0
	_salvo_started = false
	_complete.hide()
	if tuning.type != Type.THRESHER:
		_base_model.hide()
	_wreck.show()

func repair(amount: float) -> bool:
	if hp >= max_hp or (rebuilding and not _mount_ready()):
		return false
	hp = minf(max_hp, hp + amount)
	if rebuilding and hp >= max_hp:
		rebuilding = false
		_game.sound.emit_event(&"work_done", service_position(), 1.0, 1.0, Vector3.ZERO, self)
		if _fire_cover != null:
			_fire_cover.set_deferred(&"collision_layer", AsterArt.TURRET_FIRE_COVER)
		_wreck.hide()
		_complete.show()
		_base_model.show()
	return true

func _refresh_visual() -> void:
	if _kit != null:
		_kit.set_loaded(has_box, float(rounds) / capacity())
		_damage_light.visible = hp < max_hp * 0.83
		_damage_heavy.visible = hp < max_hp * 0.46
	else:
		if _stinger_magazine != null:
			_stinger_magazine.visible = has_box
		else:
			_cartridge.visible = has_box

func tick(delta: float, enemies: Array) -> void:
	_drive_until_still = maxf(0.0, _drive_until_still - delta)
	if _drive_motion and _drive_until_still <= 0.0:
		_drive_motion = false
		_game.sound.emit_event(&"servo_stop", _elevation.global_position, 1.0, 1.0, Vector3.ZERO, self)
		_game.sound.end_motion(AsterSound.emitter_key(self))
	_shot_timer = maxf(-delta, _shot_timer - delta)
	_kick = maxf(0.0, _kick - delta * 2.6)
	_carriage.position.z = _kick
	_carriage.rotation.x = _kick * 0.56
	for index in range(_barrels.size()):
		var travel := _barrels[index].position.z
		if travel > 0.0:
			_set_barrel_travel(index, move_toward(travel, 0.0, delta * 1.12))
	_advance_reload(delta)
	_refresh_visual()
	if not ready_to_fire():
		if _salvo_left > 0:
			_finish_bulba_salvo()
		return
	var pivot := _head.global_position
	var detection := detection_range()
	if _salvo_left > 0:
		_launch_bulba(detection)
		return
	_search -= delta
	if _search <= 0.0:
		_search = 0.15
		target = _find_enemy(enemies, pivot)
	if not is_instance_valid(target) or target.hp <= 0.0:
		return
	var current_hit: Vector3 = target.hit_point()
	var indirect := tuning.type == Type.BULBA
	if pivot.distance_squared_to(current_hit) > detection * detection:
		target = null
		_search = 0.0
		return
	var side := 1.0 if shots_fired % 2 == 0 else -1.0
	var muzzle := _muzzle(side)
	var speed := AsterBallistics.GAUSS_SPEED if tuning.type == Type.STINGER else AsterBallistics.TURRET_SPEED
	var flight_time := AsterBallistics.rocket_duration(pivot, current_hit) * 0.75 if indirect else maxf(0.0, pivot.distance_to(current_hit) + muzzle.z) / speed
	var intercept: Vector3 = current_hit + target.velocity * flight_time
	if indirect:
		intercept.z = maxf(intercept.z, AsterTerrain.FRONT_APPROACH_Z)
		intercept.y = AsterTerrain.surface_height(intercept.x, intercept.z) + 0.20
	var direction := (AsterBallistics.rocket_velocity(pivot, intercept) if indirect else intercept - pivot).normalized()
	var yaw := atan2(-direction.x, -direction.z)
	var pitch := asin(direction.y)
	var turn_speed: float = _balance.turret_turn_speed * [1.0, 0.50, 1.47, 0.68][tuning.type]
	var tolerance := 0.055 if tuning.type == Type.STINGER else 0.16
	var old_yaw := _head.rotation.y
	var old_pitch := _elevation.rotation.x
	_head.rotation.y = rotate_toward(old_yaw, yaw, turn_speed * delta)
	_elevation.rotation.x = move_toward(old_pitch, pitch, turn_speed * delta)
	var travel := absf(angle_difference(old_yaw, _head.rotation.y)) + absf(old_pitch - _elevation.rotation.x)
	if travel > 0.0025:
		if not _drive_motion:
			_game.sound.emit_event(&"servo_start", _elevation.global_position, 1.0, 1.0, Vector3.ZERO, self)
		_drive_motion = true
		_drive_until_still = 0.13
		var drive_load := clampf(travel / maxf(turn_speed * delta, 0.001), 0.08, 1.0)
		_game.sound.mechanism(AsterAudioCatalog.TURRET_SERVOS[tuning.type], self, 0, _elevation.global_position, 0.44 + drive_load * 0.50, 0.89 + drive_load * 0.21)
	if _shot_timer > 0.0 or absf(angle_difference(_head.rotation.y, yaw)) > tolerance or absf(_elevation.rotation.x - pitch) > tolerance:
		return
	if indirect:
		_salvo_left = mini(roundi(tuning.stat(Bulba.SALVO_SIZE)), rounds)
		_salvo_aim = intercept
		_launch_bulba(detection)
		return
	var tip := _carriage.to_global(muzzle)
	var world := get_world_3d()
	if not _clear_shot_path(world, pivot, tip, intercept):
		if tuning.type == Type.STINGER:
			return
		side = -side
		tip = _carriage.to_global(_muzzle(side))
		if not _clear_shot_path(world, pivot, tip, intercept):
			return
	var stinger := tuning.type == Type.STINGER
	var steadiness := 1.0 if stinger else 1.0 - tuning.stat(Path.STABILITY)
	var spread: float = _game.balance.stinger_spread if stinger else [0.008, 0.0, 0.013][tuning.type] * steadiness
	var aim := (intercept - tip).normalized()
	aim = (aim + _head.global_basis.x * randf_range(-spread, spread) + Vector3.UP * randf_range(-spread, spread)).normalized()
	var port := Vector3(side * CASE_PORT.x, CASE_PORT.y, CASE_PORT.z)
	if tuning.type == Type.DRAGONFLY:
		port = Vector3(side * 0.98, 0.22, -0.03)
	_shot_timer += 1.0 / tuning.firing_rate()
	_game.audio_contact(target.kind)
	_game.fire_round(tip, aim, detection + 3.0, tuning.stat(Path.DAMAGE), true, _carriage.to_global(port), _carriage.global_basis.x * side, tuning.type, self, _carriage.to_global(_visual_muzzle(side)))
	_record_shot(steadiness, 0.058 if stinger else 0.13)
	if tuning.type == Type.THRESHER:
		_set_barrel_travel(0 if side < 0.0 else 1, lerpf(.052, .095, steadiness))

func _set_barrel_travel(index: int, offset: float) -> void:
	_barrels[index].position.z = offset

func _launch_bulba(detection: float) -> void:
	var side := 1.0 if shots_fired % 2 == 0 else -1.0
	var tip := _carriage.to_global(_muzzle(side))
	const DISPERSION := 1.4
	var aim := _salvo_aim + Vector3(randf_range(-DISPERSION, DISPERSION), 0, randf_range(0.0, DISPERSION))
	aim.y = AsterTerrain.surface_height(aim.x, aim.z) + 0.20
	if _game.daylight.storm_strength > 0.0 and _head.global_position.distance_squared_to(aim) > detection * detection:
		_finish_bulba_salvo()
		return
	if not _game.fire_rocket(tip, aim, tuning.stat(Path.DAMAGE), self, _carriage.to_global(_visual_muzzle(side))):
		return
	if is_instance_valid(target):
		_game.audio_contact(target.kind)
	_salvo_started = true
	_salvo_left -= 1
	_record_shot(1.0, 0.13)
	if _salvo_left == 0:
		_finish_bulba_salvo()

func _finish_bulba_salvo() -> void:
	if _salvo_started:
		_shot_timer = tuning.stat(Bulba.SALVO_PAUSE)
	_salvo_left = 0
	_salvo_started = false

func _record_shot(steadiness: float, recoil: float) -> void:
	rounds -= 1
	if rounds == 0:
		_game.sound.emit_event(&"turret_empty", service_position(), 1.0, 1.0, Vector3.ZERO, self)
	shots_fired += 1
	_kick = minf(_kick + recoil * steadiness, 0.21)
	_carriage.position.z = _kick
	_carriage.rotation.x = _kick * 0.56

func _muzzle(side: float) -> Vector3:
	match tuning.type:
		Type.STINGER:
			return STINGER_MUZZLE
		Type.DRAGONFLY:
			var row := (shots_fired / 2) % 3
			return Vector3(side * DRAGONFLY_MUZZLE.x, DRAGONFLY_MUZZLE.y + 0.16 * float(row), DRAGONFLY_MUZZLE.z + 0.06 * float(row))
		Type.BULBA:
			var cell := (shots_fired / 2) % 6
			return Vector3(side * BULBA_MUZZLE.x + (0.12 if cell % 2 == 0 else -0.12), BULBA_MUZZLE.y - 0.24 * float(cell / 2), BULBA_MUZZLE.z)
	return Vector3(side * MUZZLE.x, MUZZLE.y, MUZZLE.z)

func _visual_muzzle(side: float) -> Vector3:
	# Presentation follows the hollow tubes. The cover and ballistic origins
	# remain in _muzzle() so the new silhouette cannot change hit outcomes.
	match tuning.type:
		Type.THRESHER:
			var travel := _barrels[0 if side < 0.0 else 1].position.z
			return Vector3(side * 0.11914, MUZZLE.y, -1.529395 + travel)
		Type.DRAGONFLY:
			var upper := (shots_fired / 2) % 2 == 1
			return Vector3(side * DRAGONFLY_MUZZLE.x, 0.44 if upper else 0.12, -1.63 if upper else -1.69)
		Type.BULBA:
			var cell := (shots_fired / 2) % 6
			return Vector3(side * BULBA_MUZZLE.x + 0.208 * (cell % 3 - 1), 0.132 + (0.121 if cell >= 3 else -0.121), BULBA_MUZZLE.z)
	return STINGER_MUZZLE

func _clear_shot_path(world: World3D, pivot: Vector3, tip: Vector3, point: Vector3) -> bool:
	const COVER := AsterArt.SOLID | AsterArt.TURRET_FIRE_COVER
	return (AsterArt.ray(world, pivot, tip, COVER, false, _tracking_exclusions).is_empty()
		and AsterArt.ray(world, tip, point, COVER, false, _muzzle_exclusions).is_empty())

func detection_range() -> float:
	return _game.daylight.turret_detection_range(tuning.stat(Path.RANGE))

func sees(point: Vector3) -> bool:
	if hp <= 0.0 or rebuilding:
		return false
	var origin := _head.global_position
	return origin.distance_squared_to(point) <= detection_range() ** 2 \
		and AsterArt.ray(get_world_3d(), origin, point, AsterArt.SOLID | AsterArt.TURRET_FIRE_COVER, false, _tracking_exclusions).is_empty()

func _find_enemy(enemies: Array, pivot: Vector3) -> AsterBug:
	var selected: AsterBug
	var detection := detection_range()
	var limit := detection * detection
	var best_distance := limit
	var best_hp := -INF
	var best_group := -1
	var world := get_world_3d()
	var side := 1.0 if shots_fired % 2 == 0 else -1.0
	var muzzle := _muzzle(side)
	var alternate_muzzle := _muzzle(-side)
	var clusters: Dictionary[AsterBug, int]
	if tuning.type == Type.BULBA:
		clusters = _game.assault.ground_clusters(enemies, tuning.rocket_radius() ** 2)
	for enemy: AsterBug in enemies:
		if not is_instance_valid(enemy) or enemy.hp <= 0.0:
			continue
		var flying := enemy.is_airborne()
		if (tuning.type == Type.DRAGONFLY and not flying) or (tuning.type == Type.BULBA and flying):
			continue
		var point := enemy.hit_point()
		var distance := pivot.distance_squared_to(point)
		if distance >= limit:
			continue
		if tuning.type == Type.BULBA:
			if point.z < AsterTerrain.FRONT_APPROACH_Z or enemy.state == &"incoming":
				continue
			var group := int(clusters.get(enemy, 1))
			if group < best_group or (group == best_group and distance >= best_distance):
				continue
			best_group = group
		else:
			if tuning.type == Type.STINGER:
				if enemy.max_hp < best_hp or (enemy.max_hp == best_hp and distance >= best_distance):
					continue
			elif distance >= best_distance:
				continue
			var direction := pivot.direction_to(point)
			var aim := Basis(Vector3.UP, atan2(-direction.x, -direction.z)) * Basis(Vector3.RIGHT, asin(direction.y))
			if not _clear_shot_path(world, pivot, pivot + aim * muzzle, point) and (tuning.type == Type.STINGER
				or not _clear_shot_path(world, pivot, pivot + aim * alternate_muzzle, point)):
				continue
		selected = enemy
		best_distance = distance
		best_hp = enemy.max_hp
	return selected
