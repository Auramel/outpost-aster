class_name AsterTurret
extends Node3D

const THRESHER_VISUAL_PIVOT := Vector3(0.0, 0.0, -0.3575)
const THRESHER_VISUAL_MUZZLE := Vector3(0.14465, 0.0, -1.2529)
const STINGER_MUZZLE := Vector3(0, 0.015, -2.61)
const DRAGONFLY_VISUAL_PIVOT := Vector3(0, -0.16484, 0.06996)
const DRAGONFLY_VISUAL_SLIDE := 0.34
const BULBA_VISUAL_RECOIL := 0.076
const Burst = preload("res://assets/fx01/kit/burst.gd")
const Heat = preload("res://assets/fx01/kit/heat.gd")
const Charge = preload("res://assets/fx03/kit/charge.gd")
const Salvo = preload("res://assets/fx02/kit/salvo.gd")
const BARREL_SKINS := [
	preload("res://assets/fx01/masks/thresher_left.res"),
	preload("res://assets/fx01/masks/thresher_right.res"),
]
const Kind = AsterBug.Kind
const Type = AsterTurretTuning.Type
const Path = AsterTurretTuning.Path
const Bulba = AsterTurretTuning.BulbaPath
const AirPod = preload("res://scripts/bulba_air.gd")
const MODEL_PARTS := [
	[&"turret_base", &"turret_head", &"thresher_mount", &"thresher_cartridge", &"thresher_wreck"],
	[&"fixed_base", &"fixed_head", &"fixed_carriage", &"rank_ap_0_magazine", &"stinger_wreck"],
	[&"fixed_base", &"fixed_head", &"fixed_left", &"rank_frag_0_magazine", &"dragonfly_wreck"],
	[&"fixed_base", &"fixed_head", &"fixed_carriage", &"rank_cluster_0_magazine", &"bulba_wreck"],
]
const HEAD_HEIGHTS := [0.79, 0.97, 1.04, 0.97]
const REST_ELEVATIONS := [0.0, 0.0, 15.0, AsterBulbaKit.REST_DEGREES]
# Valid only between the projectile step and the end of one turret loop.
# Building this lazily keeps idle ticks free and preserves roster order on ties.
class TargetScan:
	const GROUND := 1
	const AIR := 2
	const ROCKET := 4
	const DIRECT := GROUND | AIR

	var order := AsterTargetOrder.new()
	var weights := {}
	var prepared := false
	var points := PackedVector3Array()
	var masks := PackedByteArray()
	var candidates: Array[Vector4] = []

	func prepare(enemies: Array) -> void:
		weights.clear()
		points.resize(enemies.size())
		masks.resize(enemies.size())
		for index in range(enemies.size()):
			var enemy: AsterBug = enemies[index]
			if not is_instance_valid(enemy) or enemy.hp <= 0.0 or not enemy.turret_visible():
				masks[index] = 0
				continue
			var point := enemy.hit_point()
			points[index] = point
			var mask := 0
			if enemy.is_airborne():
				mask = AIR
			elif enemy.is_ground_target():
				mask = GROUND
				if enemy.is_rocket_target():
					mask |= ROCKET
			masks[index] = mask
		prepared = true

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
var target: AsterBug
var _swarm_id := 0
var fault := preload("res://scripts/sand_fault.gd").new()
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
var _visual_elevation: Node3D
var _visual_carriage: Node3D
var _kit: AsterTurretKit
var _stinger_kit: AsterStingerKit
var _dragonfly_kit: AsterDragonflyKit
var _bulba_kit: AsterBulbaKit
var air_pod: AirPod
var _stinger_magazine: Node3D
var _stinger_muzzle: Node3D
var _base_model: MeshInstance3D
var _kick := 0.0
var _barrels: Array[MeshInstance3D] = []
var _barrel_states: Array[Burst.Barrel] = []
var _barrel_heat: Array[Heat] = []
var charge: Charge
var _salvo: Salvo
var _fire_fx_visible := true
var _complete := Node3D.new()
var _wreck := Node3D.new()
var _defense := preload("res://scripts/defense_kit.gd").new()
var _damage_light: MeshInstance3D
var _damage_heavy: MeshInstance3D
var _search := 0.0
var _shot_timer := 0.0
var _salvo_left := 0
var _salvo_started := false
var _salvo_aim := Vector3.ZERO
var _salvo_point := Vector3.INF
var _bulba_aiming := false
var _tracking_query := PhysicsRayQueryParameters3D.new()
var _muzzle_query := PhysicsRayQueryParameters3D.new()
var _fire_cover: CollisionObject3D
var _target_box: CollisionObject3D

static func base_health(balance: AsterBalance, kind: int) -> float:
	return balance.turret_hp if kind == Type.THRESHER else balance.specialized_turret_hp[kind - 1]

func setup(game: Node, name_on_base: String, base_wall: AsterStructure, via_ramp: bool, upgrades: AsterTurretTuning) -> void:
	_game = game
	fault.attach(self, 2.4)
	_balance = game.balance
	tuning = upgrades
	if tuning.type == Type.DRAGONFLY:
		game.passenger_changed.connect(_refresh_air_targets)
	title = name_on_base
	wall = base_wall
	direct_ramp = via_ramp
	var tracking_exclusions: Array[RID] = []
	var muzzle_exclusions: Array[RID] = []
	if is_instance_valid(wall):
		wall.mounted_turrets.append(self)
		facing = wall.outward
		if is_instance_valid(wall.turret_bay_cover):
			tracking_exclusions.append(wall.turret_bay_cover.get_rid())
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
	AsterTurretMeshes.attach(_head, tuning.type, parts[1])
	if tuning.type == Type.THRESHER:
		_base_model.rotation.y = _head.rotation.y
		_setup_visual_pivots(THRESHER_VISUAL_PIVOT)
		AsterTurretMeshes.attach(_visual_elevation, Type.THRESHER, parts[2])
		_barrels.append(AsterTurretMeshes.attach(_visual_carriage, Type.THRESHER, &"thresher_left"))
		_barrels.append(AsterTurretMeshes.attach(_visual_carriage, Type.THRESHER, &"thresher_right"))
		if is_instance_valid(wall) and wall.is_outwork:
			_fire_cover = AsterArt.collider(self, Vector3(1.54, 1.18, 1.68), Vector3(0, .76, -.04), AsterArt.TURRET_FIRE_COVER)
			tracking_exclusions.append(_fire_cover.get_rid())
			muzzle_exclusions.append(_fire_cover.get_rid())
		_kit = AsterTurretKit.new()
		_kit.setup(_head, _complete, _base_model, _visual_elevation, _barrels)
		Heat.prepare()
		for index in _barrels.size():
			_barrel_states.append(Burst.Barrel.new(true, site.ordinal * 4 + index * 2 + 1))
			var tint := Heat.new()
			tint.mount(_barrels[index], BARREL_SKINS[index])
			tint.piece.visibility_range_end = 24.0
			_barrel_heat.append(tint)
		_damage_light = AsterTurretMeshes.attach(_head, Type.THRESHER, &"turret_damage_light")
		_damage_heavy = AsterTurretMeshes.attach(_head, Type.THRESHER, &"turret_damage_heavy")
		AsterTerrain.headlight(_elevation, Vector3(0, 0.065, -0.46), Vector3(0, 0.0, -8), 2.15, 10.5, 23.0, 0.17)
		_target_box = AsterArt.collider(self, Vector3(1.74, 1.55, 1.61), Vector3(0, 0.73, 0), AsterArt.TARGET, self, true)
	elif tuning.type == Type.STINGER:
		_base_model.rotation.y = _head.rotation.y
		_stinger_magazine = Node3D.new()
		_head.add_child(_stinger_magazine)
		_stinger_muzzle = Marker3D.new()
		_stinger_muzzle.position = STINGER_MUZZLE
		_carriage.add_child(_stinger_muzzle)
		_stinger_kit = AsterStingerKit.new()
		_stinger_kit.setup(_base_model, _head, _elevation, _carriage, _stinger_magazine)
		_salvo = Salvo.new(true, Burst, site.ordinal * 2 + 103)
		_salvo.mount(Heat, _stinger_kit.fixed_carriage)
	elif tuning.type == Type.DRAGONFLY:
		_base_model.rotation.y = _head.rotation.y
		_setup_visual_pivots(DRAGONFLY_VISUAL_PIVOT)
		_dragonfly_kit = AsterDragonflyKit.new()
		_dragonfly_kit.setup(_base_model, _head, _visual_carriage)
		_salvo = Salvo.new(false, Burst, site.ordinal * 2 + 103)
		_salvo.mount(Heat, _dragonfly_kit.fixed_left, _dragonfly_kit.fixed_right)
	elif tuning.type == Type.BULBA:
		_base_model.rotation.y = _head.rotation.y
		_setup_visual_pivots(AsterTurretMeshes.bulba_marker(&"pitch_pivot"))
		_bulba_kit = AsterBulbaKit.new()
		_bulba_kit.setup(_base_model, _head, _visual_carriage)
		charge = Charge.new(true)
		charge.mount(Heat, _bulba_kit.fixed_carriage)
		_set_elevation(_elevation.rotation.x)
	if tuning.type != Type.THRESHER:
		_target_box = AsterArt.collider(self, Vector3(1.86, 1.71, 1.72), Vector3(0, 0.85, 0), AsterArt.TARGET, self, true)
		if not is_instance_valid(wall) and position.y < 1.0:
			AsterArt.collider(self, Vector3(1.74, 0.50, 1.62), Vector3(0, 0.25, 0), AsterArt.SOLID, self)
	if _kit != null:
		_game.drone_tuning.visual_rank_changed.connect(_show_drone_dock)
		_show_drone_dock(AsterDroneTuning.Path.RELOAD, _game.drone_tuning.visual_rank(AsterDroneTuning.Path.RELOAD))
	if _stinger_kit != null:
		tuning.upgraded.connect(_show_stinger_upgrade)
		_stinger_kit.update_ranks(tuning)
	elif _dragonfly_kit != null:
		tuning.upgraded.connect(_dragonfly_kit.update_rank)
		for path in range(tuning.path_count()):
			_dragonfly_kit.update_rank(path, tuning.upgrade_level(path))
	elif _bulba_kit != null:
		tuning.upgraded.connect(_bulba_kit.update_rank)
		tuning.upgraded.connect(_install_air_pod)
		_install_air_pod(Bulba.AIR_MISSILES, tuning.upgrade_level(Bulba.AIR_MISSILES))
		for path in range(tuning.path_count()):
			_bulba_kit.update_rank(path, tuning.upgrade_level(path))
	else:
		tuning.visual_rank_changed.connect(_show_upgrade)
		for path in range(tuning.path_count()):
			var rank := tuning.visual_rank(path)
			if rank > 0.0:
				_show_upgrade(path, rank)
	var debris := AsterTurretMeshes.attach(_wreck, tuning.type, parts[4])
	_wreck.hide()
	AsterOperatorSurface.equipment(debris)
	AsterOperatorSurface.turret_base(_base_model, tuning.type)
	AsterOperatorSurface.turret_head(_head, tuning.type)
	match tuning.type:
		Type.THRESHER:
			AsterOperatorSurface.equipment(_kit._dock)
			for barrel in _barrels:
				AsterOperatorSurface.equipment(barrel, true)
		Type.STINGER:
			AsterOperatorSurface.equipment(_elevation.get_node("fixed_elevation"), true)
			AsterOperatorSurface.equipment(_stinger_kit.fixed_carriage, true)
		Type.DRAGONFLY, Type.BULBA:
			AsterOperatorSurface.turret_guns(_visual_carriage, tuning.type)
	preload("res://scripts/battery_marks.gd").mount(_head, AsterTurretMeshes.FLEET[tuning.type], site.ordinal)
	_tracking_query.collision_mask = AsterArt.SOLID | AsterArt.TURRET_FIRE_COVER
	_muzzle_query.collision_mask = _tracking_query.collision_mask
	_tracking_query.exclude = tracking_exclusions
	_muzzle_query.exclude = muzzle_exclusions
	_defense.install_turret(self, game.fortification_tuning)
	_refresh_visual()

func _setup_visual_pivots(offset: Vector3) -> void:
	_visual_elevation = Node3D.new()
	_visual_elevation.position = offset
	_visual_elevation.rotation.x = _elevation.rotation.x
	_head.add_child(_visual_elevation)
	_visual_carriage = Node3D.new()
	_visual_elevation.add_child(_visual_carriage)

func _show_drone_dock(path: int, rank: float) -> void:
	if path == AsterDroneTuning.Path.RELOAD:
		_kit.update_rank(AsterTurretKit.DRONE_DOCK, rank, AsterTuning.MAX_LEVEL)

func _show_stinger_upgrade(_path: int, _level: int) -> void:
	_stinger_kit.update_ranks(tuning)

func _show_upgrade(path: int, rank: float) -> void:
	_kit.update_rank(path, rank, tuning.level_cap(path))
	if path == Path.CAPACITY:
		_kit.set_loaded(has_box, float(rounds) / capacity())

func _install_air_pod(path: int, level: int) -> void:
	if path != Bulba.AIR_MISSILES or not level or air_pod != null:
		return
	# Honour an already paid twelve-round order before splitting the stock.
	if _game.support.reserved(self):
		return
	_finish_bulba_salvo()
	air_pod = AirPod.new()
	air_pod.reset(rounds)
	_search = 0.

func ground_rounds() -> int:
	return rounds - air_pod.rounds if air_pod else rounds

func ground_gap() -> float:
	return air_pod.ground_gap if air_pod else _game._rocket_launch_wait

func capacity() -> int:
	return roundi(tuning.stat(AsterTurretTuning.Path.CAPACITY))

func drone_stock() -> Vector2i:
	return Vector2i(rounds, capacity())

func needs_drone_ammo(payload: int) -> bool:
	var request := mini(payload, AsterBulbaKit.PORTS_PER_POD) if air_pod else payload
	return not rebuilding and reload_left <= 0.0 and request > 0 and capacity() - rounds >= request and not _game.support.reserved(self)

func fill_for_test() -> void:
	reload_left = 0.0
	_reload_rounds = 0
	rounds = capacity()
	if air_pod:
		air_pod.reset(rounds)
	has_box = true
	_refresh_visual()

func start_drone_reload(amount: int) -> int:
	if amount <= 0 or rebuilding or reload_left > 0.0 or _game.support.reserved(self):
		return 0
	_reload_rounds = clampi(capacity() - rounds, 0, amount)
	if _reload_rounds > 0:
		reload_left = _game.drone_tuning.reload_time(float(_reload_rounds) / capacity())
	return _reload_rounds

func _advance_reload(delta: float) -> void:
	if reload_left <= 0.0:
		return
	reload_left = maxf(0.0, reload_left - delta)
	if reload_left <= 0.00001:
		reload_left = 0.0
		has_box = true
		if air_pod:
			air_pod.load_delivery(rounds, mini(_reload_rounds, capacity() - rounds))
		rounds = mini(capacity(), rounds + _reload_rounds)
		_reload_rounds = 0

func attack_position() -> Vector3:
	return global_position + Vector3.UP * 0.58

func closest_point(point: Vector3) -> Vector3:
	var local := to_local(point)
	return to_global(Vector3(clampf(local.x, -0.87, 0.87), clampf(local.y, 0.0, 1.50), clampf(local.z, -0.80, 0.80)))

func service_position() -> Vector3:
	return global_position - facing * 0.75 + Vector3.UP * 0.77

func ready_to_fire() -> bool:
	return fault.severity == 0 and not rebuilding and (reload_left <= 0.0 or air_pod != null) and has_box and rounds > 0

func _mount_ready() -> bool:
	return not is_instance_valid(wall) or wall.supports_turret()

func _upgrade_fortification(path: int, _level: int) -> void:
	if path != AsterFortificationTuning.branch(AsterFortificationTuning.Kind.TURRET, AsterFortificationTuning.Path.HP):
		return
	var previous := max_hp
	max_hp = site.fortified_health()
	if hp > 0.0 and not rebuilding:
		hp += max_hp - previous
		_defense.condition(hp / max_hp)

func damage(amount: float, penetration := 0.0) -> void:
	if hp <= 0.0 or amount <= 0.0:
		return
	var armor: float = _game.fortification_tuning.turret_armor()
	hp = maxf(0.0, hp - AsterDamage.after_armor(amount, armor, penetration))
	_defense.condition(hp / max_hp)
	if hp == 0.0:
		destroy()

func set_foundation_visible(present: bool) -> void:
	if visible != present:
		visible = present
		_target_box.set_deferred(&"collision_layer", AsterArt.TARGET if present else 0)

func destroy() -> void:
	hp = 0.0
	rebuilding = true
	if _fire_cover != null:
		_fire_cover.set_deferred(&"collision_layer", 0)
	has_box = false
	rounds = 0
	if air_pod:
		air_pod.reset(0)
	reload_left = 0.0
	_reload_rounds = 0
	if is_instance_valid(delivery_drone):
		delivery_drone.cancel_delivery()
	target = null
	_salvo_left = 0
	_salvo_started = false
	_salvo_point = Vector3.INF
	_complete.hide()
	if _salvo != null:
		_salvo.reset()
	if charge != null:
		charge.reset()
	if _kit != null:
		_kit.set_loaded(false, 0.0)
		for index in _barrels.size():
			_barrel_states[index].reset()
			_barrel_heat[index].update(0.0)
			_set_barrel_travel(index, 0.0)
	if tuning.type != Type.THRESHER:
		_base_model.hide()
	_wreck.show()

func repair(amount: float) -> bool:
	if hp >= max_hp or (rebuilding and not _mount_ready()):
		return false
	hp = minf(max_hp, hp + amount)
	_defense.condition(hp / max_hp)
	if rebuilding and hp >= max_hp:
		rebuilding = false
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
	elif _stinger_magazine != null:
		_stinger_magazine.visible = has_box

func set_fire_fx_visible(active: bool) -> void:
	_fire_fx_visible = active
	if _salvo != null:
		_salvo.set_view(active, _game.daylight.sky_brightness)
	if charge != null:
		charge.set_view(active, _game.daylight.sky_brightness)
	if _dragonfly_kit != null:
		_dragonfly_kit.set_fire_fx_visible(active)
	if _kit != null:
		_kit.set_fire_fx_visible(active)
		for index in _barrels.size():
			_update_barrel_heat(index)

func _update_barrel_heat(index: int) -> void:
	var gain := lerpf(.90, 1.0, _game.daylight.sky_brightness)
	_barrel_heat[index].update(_barrel_states[index].heat * gain, _fire_fx_visible)

func tick(delta: float, enemies: Array, scan: TargetScan = null) -> void:
	# Physics normally runs at 60 Hz. Keep cadence if a simulation step
	# spans several shots, including heat, recoil and barrel selection.
	if tuning.type in [Type.THRESHER, Type.DRAGONFLY] and delta > 1.0 / 48.0:
		var trial: Node = _game.assault.battle_trial if _game != null else null
		if not enemies.is_empty() or trial != null and trial.full_native and trial.pending > 0:
			var count := ceili(delta * tuning.firing_rate())
			for i in count:
				_tick_mount(delta / count, enemies, scan)
			return
	_tick_mount(delta, enemies, scan)

func _tick_mount(delta: float, enemies: Array, scan: TargetScan) -> void:
	if _salvo != null:
		_salvo.set_view(_fire_fx_visible, _game.daylight.sky_brightness)
		_salvo.tick(delta)
	if charge != null:
		charge.set_view(_fire_fx_visible, _game.daylight.sky_brightness)
		charge.tick(delta)
	_shot_timer = maxf(-delta, _shot_timer - delta)
	if _kick > 0.0:
		_kick = maxf(0.0, _kick - delta * 2.6)
		_pose_recoil(_carriage, _kick)
		if _visual_carriage != null:
			_pose_recoil(_visual_carriage, _kick)
	if _kit != null:
		_kit.tick_feed(delta)
	for index in range(_barrels.size()):
		# Cooling continues without targets, ammunition and during reload.
		var state := _barrel_states[index]
		if state.heat > 0.0:
			state.tick(delta)
			_update_barrel_heat(index)
		var travel := _barrels[index].position.z
		if travel > 0.0:
			_set_barrel_travel(index, move_toward(travel, 0.0, delta * 1.12))
	_advance_reload(delta)
	_refresh_visual()
	if tuning.type == Type.BULBA:
		_bulba_aiming = false
		if air_pod:
			air_pod.ground_gap = maxf(0., air_pod.ground_gap - delta)
		if not _game.support.guide(self, delta) and ground_rounds() > 0 and _shot_timer <= 0.:
			_track(delta, enemies, scan)
		if air_pod:
			air_pod.tick(self, delta, enemies, scan)
		if not _bulba_aiming and not rebuilding:
			_slew_bulba(atan2(-facing.x, -facing.z), deg_to_rad(AsterBulbaKit.REST_DEGREES), delta)
		return
	_track(delta, enemies, scan)

func _track(delta: float, enemies: Array, scan: TargetScan) -> void:
	if tuning.type == Type.DRAGONFLY and is_instance_valid(target) and not target.is_airborne():
		target = null
		_search = 0.0
	if not ready_to_fire():
		if _salvo_left > 0:
			_finish_bulba_salvo()
		return
	var pivot := _head.global_position
	var detection := detection_range()
	if _salvo_left > 0:
		if _salvo_started or ground_gap() <= 0.:
			_launch_bulba(detection, delta)
			return
		# Another launcher took the shared slot during final alignment.
		# Reconsider the group with that rocket now in flight.
		_finish_bulba_salvo()
	_search -= delta
	var indirect := tuning.type == Type.BULBA
	var scanned := _search <= 0.0
	var trial: Node = _game.assault.battle_trial if _game != null else null
	var swarm := trial != null and bool(trial.full_native)
	var pair := PackedVector3Array()
	if swarm and _swarm_id and not scanned:
		pair = trial.pool.gun_track(_swarm_id, tuning.type, AsterTerrain.FRONT_APPROACH_Z)
		scanned = scanned or pair.is_empty() or pivot.distance_squared_to(pair[0]) > detection * detection
	if not scanned and is_instance_valid(target):
		scanned = target.hp <= 0.0 or not _can_track(target) or pivot.distance_squared_to(target.hit_point()) > detection * detection
	if scanned:
		_search = 0.15
		if swarm:
			_swarm_id = trial.select_target(self, pivot, detection)
			pair = trial.pool.gun_track(_swarm_id, tuning.type, AsterTerrain.FRONT_APPROACH_Z)
		else:
			target = _find_enemy(enemies, pivot, scan, detection)
	if pair.is_empty() if swarm else not is_instance_valid(target):
		return
	var aim_point := pair[0] if swarm else target.hit_point()
	var speed := pair[1] if swarm else target.velocity
	var side := _launch_side()
	var intercept := _intercept(pivot, aim_point, speed, _muzzle(side).z)
	if indirect:
		# Keep following the target until the pack is raised and the battery is free.
		var launch := AsterBallistics.rocket_velocity(pivot, intercept).normalized()
		if not _slew_bulba(atan2(-launch.x, -launch.z), asin(launch.y), delta) or ground_gap() > 0.:
			return
		if not scanned and swarm:
			var next_id: int = trial.select_target(self, pivot, detection)
			if next_id != _swarm_id:
				_swarm_id = next_id
				return
		elif not scanned:
			var next := _find_enemy(enemies, pivot, scan, detection)
			if next != target:
				target = next
				return
		_salvo_left = mini(roundi(tuning.stat(Bulba.SALVO_SIZE)), ground_rounds())
		_salvo_aim = intercept
		return
	var direction := (intercept - pivot).normalized()
	var yaw := atan2(-direction.x, -direction.z)
	var pitch := asin(direction.y)
	var turn_speed: float = _balance.turret_turn_speed * [1.0, 0.50, 1.47][tuning.type]
	var tolerance := 0.055 if tuning.type == Type.STINGER else 0.16
	_head.rotation.y = rotate_toward(_head.rotation.y, yaw, turn_speed * delta)
	_set_elevation(move_toward(_elevation.rotation.x, pitch, turn_speed * delta))
	if _shot_timer > 0.0 or absf(angle_difference(_head.rotation.y, yaw)) > tolerance or absf(_elevation.rotation.x - pitch) > tolerance:
		return
	# Sample the actual muzzle after aiming, before kicking the carriage.
	# Switching barrels changes the flight time and the cleared arc.
	var tip := _carriage.to_global(_muzzle(side))
	intercept = _intercept(tip, aim_point, speed, 0.0)
	var world := get_world_3d()
	if not _clear_shot_path(world, pivot, tip, intercept):
		if tuning.type == Type.STINGER:
			_search = 0.0
			return
		side = -side
		tip = _carriage.to_global(_muzzle(side))
		intercept = _intercept(tip, aim_point, speed, 0.0)
		if not _clear_shot_path(world, pivot, tip, intercept):
			_search = 0.0
			return
	if not fault.feed(_game.daylight.storm_strength, tuning.type):
		return
	var stinger := tuning.type == Type.STINGER
	var steadiness := 1.0 if stinger else 1.0 - tuning.stat(Path.STABILITY)
	var spread: float = _game.balance.stinger_spread if stinger else [0.008, 0.0, 0.013][tuning.type] * steadiness
	var aim := (intercept - tip).normalized()
	aim = (aim + _head.global_basis.x * randf_range(-spread, spread) + Vector3.UP * randf_range(-spread, spread)).normalized()
	_shot_timer += 1.0 / tuning.firing_rate()
	var recoil := 0.058 if stinger else 0.13
	var barrel: Burst.Barrel
	var exit_point := Vector3.ZERO
	var case_axis := Vector3.ZERO
	var ejection := _carriage.global_basis.x * side
	if _salvo != null:
		# Clearance has selected the actual bore. Sample the moving cheek
		# and the muzzle before _record_shot advances recoil and the row.
		_salvo.fired(side, shots_fired)
		if _dragonfly_kit != null:
			var port := _dragonfly_kit.case_port(side)
			exit_point = port.origin
			case_axis = port.basis.z.normalized()
			ejection = port.basis.x.normalized() * side
	if tuning.type == Type.THRESHER:
		# Clearance may have forced the other bore. Use that same tube for
		# heat, recoil, flash and the corresponding port on the fixed cheek.
		var index := 0 if side < 0.0 else 1
		barrel = _barrel_states[index]
		barrel.fired()
		_update_barrel_heat(index)
		_pose_recoil(_visual_carriage, minf(_kick + recoil * steadiness, 0.21))
		_set_barrel_travel(index, lerpf(.052, .095, steadiness))
		exit_point = _head.to_global(_kit.case_port(side))
	# Air defence can lose its lock in flight. The shell still follows its original arc.
	var travel_range: float = _balance.dragonfly_round_range if tuning.type == Type.DRAGONFLY else detection + 3.0
	_game.fire_round(tip, aim, travel_range, tuning.damage(), true, exit_point,
		ejection, tuning.type, self, tip, barrel, _salvo, case_axis)
	_record_shot(steadiness, recoil)
	if _kit != null:
		_kit.set_loaded(has_box, float(rounds) / capacity())
		_kit.feed(side)

func _set_elevation(pitch: float) -> void:
	_elevation.rotation.x = pitch
	if _visual_elevation != null:
		_visual_elevation.rotation.x = pitch
		if _bulba_kit != null:
			_visual_elevation.position = AsterBulbaKit.pivot(pitch)
		if _dragonfly_kit != null or _bulba_kit != null:
			_pose_recoil(_visual_carriage, _kick)

func _pose_recoil(pivot: Node3D, travel: float) -> void:
	var slide := 0.0
	if _dragonfly_kit != null and pivot == _visual_carriage:
		# Lift the aft shells clear of the foundation along the gondola guides.
		var pitch := _visual_elevation.rotation.x
		var rest := deg_to_rad(REST_ELEVATIONS[Type.DRAGONFLY])
		var rise := clampf(inverse_lerp(rest, deg_to_rad(35.0), pitch), 0.0, 1.0)
		slide = DRAGONFLY_VISUAL_SLIDE * rise * (2.0 - rise)
		travel *= lerpf(1.0, 0.15, smoothstep(deg_to_rad(4.0), rest, pitch))
	elif _bulba_kit != null and pivot == _visual_carriage:
		travel *= BULBA_VISUAL_RECOIL
	pivot.position.z = travel - slide
	pivot.rotation.x = 0. if _bulba_kit else travel * 0.56

func _set_barrel_travel(index: int, offset: float) -> void:
	_barrels[index].position.z = offset

func _launch_side() -> float:
	return 1.0 if not air_pod and shots_fired % 2 == 0 else -1.0

func _bulba_port() -> int:
	return air_pod.ground_port if air_pod else (shots_fired / 2) % AsterBulbaKit.PORTS_PER_POD

func _slew_bulba(yaw: float, pitch: float, delta: float) -> bool:
	_bulba_aiming = true
	var step := _balance.turret_turn_speed * .68 * delta
	var turn := absf(angle_difference(_head.rotation.y, yaw))
	var rise := absf(_elevation.rotation.x - pitch)
	if turn > .000001:
		_head.rotation.y = rotate_toward(_head.rotation.y, yaw, step)
	if rise > .000001:
		_set_elevation(move_toward(_elevation.rotation.x, pitch, step))
	return maxf(turn, rise) <= step

func _launch_bulba(detection: float, delta: float, permitted := true) -> void:
	var side := _launch_side()
	# Keep this round's dispersion stable while the rack slews between tubes.
	if not _salvo_point.is_finite():
		const DISPERSION := 1.4
		_salvo_point = _salvo_aim + Vector3(randf_range(-DISPERSION, DISPERSION), 0, randf_range(0.0, DISPERSION))
		_salvo_point.y = AsterTerrain.surface_height(_salvo_point.x, _salvo_point.z) + 0.20
	var pivot := _head.global_position
	if _game.daylight.storm_strength > 0.0 and pivot.distance_squared_to(_salvo_point) > detection * detection:
		_finish_bulba_salvo()
		return
	var pose := _bulba_kit.launch_pose(pivot, _salvo_point, side, _bulba_port())
	var axis := -pose.basis.z
	if not _slew_bulba(atan2(-axis.x, -axis.z), asin(axis.y), delta) or not permitted or ground_gap() > 0.:
		return
	var marker := _bulba_kit.muzzle(side, _bulba_port())
	var tip := marker.global_position
	if not _clear_arc(get_world_3d(), tip, _salvo_point):
		_finish_bulba_salvo()
		return
	if not fault.feed(_game.daylight.storm_strength, tuning.type):
		_finish_bulba_salvo()
		return
	if not _game.fire_rocket(tip, _salvo_point, tuning.damage(), self, -marker.global_basis.z.normalized()):
		return
	_salvo_point = Vector3.INF
	if air_pod:
		air_pod.ground_gap = tuning.launch_interval()
		air_pod.ground_port = (air_pod.ground_port + 1) % AsterBulbaKit.PORTS_PER_POD
	_salvo_started = true
	_salvo_left -= 1
	_record_shot(1.0, 0.13)
	if _salvo_left == 0:
		_finish_bulba_salvo()

func _finish_bulba_salvo() -> void:
	_salvo_point = Vector3.INF
	_search = 0.
	if _salvo_started:
		_shot_timer = tuning.stat(Bulba.SALVO_PAUSE)
	_salvo_left = 0
	_salvo_started = false

func _record_shot(steadiness: float, recoil: float) -> void:
	rounds -= 1
	shots_fired += 1
	_kick = minf(_kick + recoil * steadiness, 0.21)
	_pose_recoil(_carriage, _kick)
	if _dragonfly_kit != null or _bulba_kit != null:
		_pose_recoil(_visual_carriage, _kick)

func _muzzle(side: float) -> Vector3:
	return _visual_muzzle(side)

func _visual_muzzle(side: float) -> Vector3:
	# Direct-fire mounts use the same markers for clearance, launch and flash.
	match tuning.type:
		Type.THRESHER:
			var barrel := _barrels[0 if side < 0.0 else 1]
			var tip := THRESHER_VISUAL_MUZZLE
			tip.x *= side
			return _carriage.to_local(barrel.to_global(tip))
		Type.STINGER:
			return _stinger_muzzle.position
		Type.DRAGONFLY:
			var upper := (shots_fired / 2) % 2 == 1
			return _carriage.to_local(_dragonfly_kit.muzzle(side, upper).global_position)
		Type.BULBA:
			var cell := _bulba_port()
			return _carriage.to_local(_bulba_kit.muzzle(side, cell).global_position)
	return STINGER_MUZZLE

func _clear_shot_path(world: World3D, pivot: Vector3, tip: Vector3, point: Vector3) -> bool:
	return (_unobstructed(world, _tracking_query, pivot, tip)
		and AsterBallistics.clear_path(world, _muzzle_query, tip, point, _speed()))

func _unobstructed(world: World3D, query: PhysicsRayQueryParameters3D, start: Vector3, end: Vector3) -> bool:
	query.from = start
	query.to = end
	return world.direct_space_state.intersect_ray(query).is_empty()

func detection_range() -> float:
	return _game.daylight.turret_detection_range(tuning.stat(Path.RANGE))

func sees(point: Vector3, range_squared := -1.0) -> bool:
	if hp <= 0.0 or rebuilding:
		return false
	if range_squared < 0.0:
		range_squared = detection_range() ** 2
	var origin := _head.global_position
	return origin.distance_squared_to(point) <= range_squared \
		and _unobstructed(get_world_3d(), _tracking_query, origin, point)

func _refresh_air_targets() -> void:
	_search = 0.0

func _can_track(enemy: AsterBug) -> bool:
	if not enemy.turret_visible():
		return false
	match tuning.type:
		Type.STINGER: return enemy.is_ground_target()
		Type.DRAGONFLY: return enemy.is_airborne()
		Type.BULBA: return enemy.is_rocket_target()
	return enemy.is_ground_target() or enemy.is_airborne()

func _intercept(pivot: Vector3, point: Vector3, velocity: Vector3, muzzle_z: float) -> Vector3:
	if tuning.type == Type.BULBA:
		var aim := point + velocity * AsterBallistics.rocket_duration(pivot, point) * 0.75
		aim.z = maxf(aim.z, AsterTerrain.FRONT_APPROACH_Z)
		aim.y = AsterTerrain.surface_height(aim.x, aim.z) + 0.20
		return aim
	return AsterBallistics.intercept(pivot, point, velocity, _speed(), muzzle_z)

func _speed() -> float:
	match tuning.type:
		Type.STINGER: return AsterBallistics.GAUSS_SPEED
		Type.DRAGONFLY: return AsterBallistics.DRAGONFLY_SPEED
	return AsterBallistics.TURRET_SPEED

func _priority(enemy: AsterBug, airborne: bool) -> float:
	match tuning.type:
		Type.STINGER:
			return enemy.body_armor()
		Type.DRAGONFLY:
			if enemy.kind == Kind.KAMIKAZE:
				return 3.0
			if enemy.kind == Kind.TRANSPORTER:
				return 2.0 if enemy is AsterSpecialFlyer and enemy.has_passenger() else 0.0
			return 1.0
		Type.BULBA:
			if not enemy.can_throw_rock():
				return 0.0
			return 2.0 if enemy.state in [&"catapult_dig", &"catapult_throw"] else 1.0
	if airborne:
		return 0.0
	if enemy.kind == Kind.SHOOTER:
		return 4.0
	if enemy.kind == Kind.GROUND:
		return 3.0
	return 1.0 if enemy.is_heavy() else 2.0

func _clear_bulba(world: World3D, pivot: Vector3, point: Vector3, side: float) -> bool:
	var pose := _bulba_kit.launch_pose(pivot, point, side, _bulba_port())
	return _clear_arc(world, pose.origin, point)

func _clear_arc(world: World3D, origin: Vector3, point: Vector3) -> bool:
	var duration := AsterBallistics.launch_duration(origin, point)
	var launch := AsterBallistics.rocket_velocity(origin, point, duration)
	var previous := origin
	# Chord error below 9 cm under the projectile's actual gravity.
	var steps := ceili(duration * 8.0)
	for step in range(1, steps + 1):
		var time := duration * step / steps
		var next := origin + launch * time - Vector3.UP * (0.5 * AsterBallistics.ROCKET_GRAVITY * time * time)
		if not _unobstructed(world, _muzzle_query, previous, next):
			return false
		previous = next
	return true

func _find_enemy(enemies: Array, pivot: Vector3, scan: TargetScan = null, detection := -1.0) -> AsterBug:
	var chosen := _find_body(enemies, pivot, scan, detection)
	if _game != null and _game.assault.battle_trial != null and not _game.assault.battle_trial.full_native and tuning.type in [Type.THRESHER, Type.STINGER]:
		return _game.assault.battle_trial.direct_target(self, pivot, detection, chosen, scan)
	return chosen

func _find_body(enemies: Array, pivot: Vector3, scan: TargetScan, detection: float) -> AsterBug:
	if scan == null:
		scan = TargetScan.new()
	if not scan.prepared:
		scan.prepare(enemies)
	if detection < 0.0:
		detection = detection_range()
	var limit := detection * detection
	var indirect := tuning.type == Type.BULBA
	var required := TargetScan.DIRECT
	match tuning.type:
		Type.STINGER: required = TargetScan.GROUND
		Type.DRAGONFLY: required = TargetScan.AIR
		Type.BULBA: required = TargetScan.ROCKET
	var points := scan.points
	var masks := scan.masks
	var candidates := scan.candidates
	candidates.clear()
	var clusters: Dictionary[AsterBug, int]
	var impacts := PackedVector3Array()
	var radius_squared := 0.0
	var best := Vector4.INF
	var ordered := PackedInt32Array()
	if not indirect:
		# The roster and visibility snapshot expire at the end of the defence tick.
		var group := int(required)
		if not scan.weights.has(group):
			var ranks := PackedFloat32Array()
			ranks.resize(points.size())
			for i in points.size():
				if masks[i] & required:
					ranks[i] = _priority(enemies[i], (masks[i] & TargetScan.AIR) != 0)
			scan.weights[group] = ranks
		ordered = scan.order.rank_direct(points, masks, scan.weights[group], required, pivot, limit)
		if ordered.is_empty():
			return null
	else:
		for index in range(points.size()):
			if (masks[index] & required) == 0:
				continue
			var point := points[index]
			var distance := pivot.distance_squared_to(point)
			if distance > limit:
				continue
			var enemy: AsterBug = enemies[index]
			var priority := _priority(enemy, (masks[index] & TargetScan.AIR) != 0)
			var density := 0.0
			if indirect:
				if radius_squared == 0.0:
					radius_squared = tuning.rocket_radius() ** 2
					# Neighbours outside detection still count at the perimeter.
					clusters = _game.assault.ground_clusters(enemies, radius_squared)
					impacts = _game.ballistics.rocket_impacts()
				if priority == 0.0:
					density = clusters.get(enemy, 1)
					if density < _balance.bulba_group_minimum:
						continue
				if not impacts.is_empty():
					# Compare the horizontal footprints of both ground impacts.
					var aim := point + enemy.velocity * AsterBallistics.rocket_duration(pivot, point) * 0.75
					aim.z = maxf(aim.z, AsterTerrain.FRONT_APPROACH_Z)
					for impact in impacts:
						if AsterArt.horizontal(aim - impact).length_squared() < radius_squared:
							density -= _balance.bulba_overlap_penalty
			# Lexicographic order tests the best trajectory first. The roster
			# index preserves exact ties even though Array.sort is unstable.
			var rank := Vector4(-priority, -density, distance, index)
			if rank < best:
				best = rank
			candidates.append(rank)
		if candidates.is_empty():
			return null
	var world := get_world_3d()
	var side := _launch_side()
	var muzzle := _muzzle(side)
	var alternate := _muzzle(-side)
	for attempt in range(candidates.size() if indirect else ordered.size()):
		if indirect and attempt == 1:
			candidates.sort()
		var index := int(best.w if attempt == 0 else candidates[attempt].w) if indirect else ordered[attempt]
		var enemy: AsterBug = enemies[index]
		var point := _intercept(pivot, points[index], enemy.velocity, muzzle.z)
		if indirect:
			if _game.daylight.storm_strength > 0.0 and pivot.distance_squared_to(point) > limit:
				continue
			if _clear_bulba(world, pivot, point, side):
				return enemy
			continue
		var direction := pivot.direction_to(point)
		var aim := Basis(Vector3.UP, atan2(-direction.x, -direction.z)) * Basis(Vector3.RIGHT, asin(direction.y))
		var tip := pivot + aim * muzzle
		if _clear_shot_path(world, pivot, tip, _intercept(tip, points[index], enemy.velocity, 0.0)):
			return enemy
		if tuning.type != Type.STINGER:
			tip = pivot + aim * alternate
			if _clear_shot_path(world, pivot, tip, _intercept(tip, points[index], enemy.velocity, 0.0)):
				return enemy
	return null
