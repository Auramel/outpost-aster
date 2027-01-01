class_name AsterDreadnought
extends Node3D

const Charge = preload("res://assets/fx03/kit/charge.gd")
const Heat = preload("res://assets/fx01/kit/heat.gd")
const MUZZLE := Vector3(0.73, 0.0, -4.70)
const BARRELS := 2
const SPEED := AsterBallistics.ARTILLERY_SPEED
const Support = AsterTurretTuning.SupportPath
const KIND := AsterTurretTuning.Type.DREADNOUGHT

var tuning: AsterTurretTuning
var title: String
var delivery_drone: AsterAmmoDrone
var rounds := 0
var reload_left := 0.0
var cooldown := 0.0
var fault := preload("res://scripts/sand_fault.gd").new()
var shots_fired := 0
var _reload_rounds := 0
var aim_point := Vector3.INF
var _path_query := PhysicsRayQueryParameters3D.new()
var _game: Node
var _head := Node3D.new()
var _elevation := Node3D.new()
var _barrels := Node3D.new()
var _kit := AsterDreadnoughtKit.new()
var _red_glow: OmniLight3D
var _kick := 0.0
var charge := Charge.new(false)
var _fire_fx_visible := true

var ordinal: int

func setup(game: Node, upgrades: AsterTurretTuning, initial := false) -> void:
	_game = game
	fault.attach(self, 2.65)
	_path_query.collision_mask = AsterArt.SOLID
	tuning = upgrades
	title = "%s №%02d" % [AsterTurretTuning.TITLES[KIND], ordinal]
	rounds = capacity() if initial else _game.warehouse.take(KIND, capacity())
	add_child(_head)
	_head.position.y = 0.72
	_head.rotation.y = PI
	_head.add_child(_elevation)
	_elevation.position = Vector3(0, 0.56, -0.47)
	_elevation.add_child(_barrels)
	_kit.setup(self, _head, _elevation, _barrels)
	preload("res://scripts/battery_marks.gd").mount(_head, "dreadnought", ordinal)
	AsterOperatorSurface.turret_base(self, KIND)
	AsterOperatorSurface.turret_head(_head, KIND)
	AsterOperatorSurface.equipment(_elevation.get_node("FixedElevation"), true)
	AsterOperatorSurface.turret_guns(_barrels, KIND)
	charge.mount(Heat, _kit.fixed_recoil)
	AsterTerrain.headlight(_elevation, Vector3(0, 0.19, -1.34), Vector3(0, -0.2, -10), 2.7, 12.5, 24.0, 0.44, false)
	_red_glow = OmniLight3D.new()
	_red_glow.light_color = Color("#ff3a21")
	_red_glow.omni_range = 4.9
	_red_glow.position = Vector3(0, 2.35, 0.30)
	_head.add_child(_red_glow)
	_red_glow.hide()
	for path in range(Support.size()):
		_update_module(path, tuning.visual_rank(path))
	tuning.visual_rank_changed.connect(_update_module)


func _update_module(path: int, level: float) -> void:
	if path in AsterDreadnoughtKit.BRANCHES.values():
		_kit.update_rank(path, floori(level))

func capacity() -> int:
	return roundi(tuning.stat(Support.CAPACITY))

func ammo_point() -> Vector3:
	return to_global(Vector3(0, 3.2, -1.4))

func drone_stock() -> Vector2i:
	return Vector2i(rounds, capacity())

func needs_drone_ammo(payload: int) -> bool:
	return reload_left <= 0.0 and payload > 0 and capacity() - rounds >= mini(payload, ceili(capacity() * .5))

func fill_for_test() -> void:
	reload_left = 0.0
	_reload_rounds = 0
	rounds = capacity()

func start_drone_reload(amount: int) -> int:
	if amount <= 0 or reload_left > 0.0:
		return 0
	_reload_rounds = mini(capacity() - rounds, amount)
	if _reload_rounds > 0:
		reload_left = _game.drone_tuning.reload_time(float(_reload_rounds) / capacity())
		aim_point = Vector3.INF
	return _reload_rounds

func can_track() -> bool:
	return fault.severity == 0 and rounds > 0 and reload_left <= 0.0 and cooldown <= _game.balance.dreadnought_aim_ahead

func ready_to_fire() -> bool:
	return fault.severity == 0 and cooldown <= 0.0 and reload_left <= 0.0 and rounds > 0

func set_fire_fx_visible(active: bool) -> void:
	_fire_fx_visible = active
	charge.set_view(active, _game.daylight.sky_brightness)

func tick(delta: float, alert: float) -> void:
	charge.set_view(_fire_fx_visible, _game.daylight.sky_brightness)
	charge.tick(delta)
	cooldown = maxf(0.0, cooldown - delta)
	if reload_left > 0.0:
		reload_left = maxf(0.0, reload_left - delta)
		if reload_left <= 0.00001:
			reload_left = 0.0
			rounds = mini(capacity(), rounds + _reload_rounds)
			_reload_rounds = 0
	if _kick > 0.0:
		_kick = move_toward(_kick, 0.0, delta * 1.6)
		_barrels.position.z = _kick
	var warning := alert > 0.12
	if _red_glow.visible != warning:
		_kit.set_warning(warning)
		_red_glow.visible = warning
	if alert > 0.0 or _red_glow.light_energy != 0.0:
		_red_glow.light_energy = alert * 1.55
	if not aim_point.is_finite():
		# Compare at Node3D's precision so a parked gun stays still.
		var head := _head.rotation
		var elevation := _elevation.rotation
		head.y = rotate_toward(head.y, PI, delta * 0.39)
		elevation.x = move_toward(elevation.x, 0.04, delta * 0.39)
		if head != _head.rotation:
			_head.rotation = head
		if elevation != _elevation.rotation:
			_elevation.rotation = elevation
	else:
		var direction := _aim_direction(_elevation.global_position, aim_point)
		_head.rotation.y = rotate_toward(_head.rotation.y, atan2(-direction.x, -direction.z), delta * 0.72)
		_elevation.rotation.x = move_toward(_elevation.rotation.x, asin(direction.y), delta * 0.56)

func aligned() -> bool:
	if not aim_point.is_finite():
		return false
	var direction := _aim_direction(_elevation.global_position, aim_point)
	return absf(angle_difference(_head.rotation.y, atan2(-direction.x, -direction.z))) < 0.031 \
		and absf(_elevation.rotation.x - asin(direction.y)) < 0.027

func detection_range() -> float:
	return _game.daylight.turret_detection_range(tuning.stat(Support.RANGE))

func in_detection_range(point: Vector3) -> bool:
	var reach := detection_range()
	return global_position.distance_squared_to(point) <= reach * reach

func _muzzle() -> Vector3:
	var muzzle := MUZZLE
	if shots_fired % BARRELS == 0:
		muzzle.x = -muzzle.x
	return muzzle

func _aim_direction(pivot: Vector3, point: Vector3) -> Vector3:
	return pivot.direction_to(AsterBallistics.intercept(pivot, point, Vector3.ZERO, SPEED, MUZZLE.z))

func _pivot(point: Vector3) -> Vector3:
	# The pitch joint sits ahead of the yaw axis. Project it into the
	# intended orientation to keep the roof parapet stable during slewing.
	var forward := AsterArt.horizontal(point - _head.global_position).normalized()
	return _head.global_position + Vector3.UP * _elevation.position.y - forward * _elevation.position.z

func _tip(pivot: Vector3, point: Vector3) -> Vector3:
	var direction := _aim_direction(pivot, point)
	return pivot + Basis.looking_at(direction) * (_muzzle() + _barrels.position)

func predict(point: Vector3, velocity: Vector3) -> Vector3:
	var ground := AsterTerrain.surface_height(point.x, point.z)
	var height := clampf(point.y - ground, .40, 1.8)
	# At exactly zero velocity the lead vanishes, but the height clamp
	# still applies. A vertical velocity alone needs the full flight time.
	if velocity == Vector3.ZERO:
		point.y = ground + height
		return point
	var tip := _tip(_pivot(point), point)
	var aim := AsterBallistics.intercept(tip, point, AsterArt.horizontal(velocity), SPEED)
	var predicted := point + velocity * (tip.distance_to(aim) / SPEED)
	var surface := ground if predicted.x == point.x and predicted.z == point.z else AsterTerrain.surface_height(predicted.x, predicted.z)
	predicted.y = surface + height
	return predicted

func _clear_path(pivot: Vector3, tip: Vector3, aim: Vector3) -> bool:
	var world := get_world_3d()
	return AsterArt.ray(world, pivot, tip, AsterArt.SOLID).is_empty() \
		and AsterBallistics.clear_path(world, _path_query, tip, aim, SPEED)

func can_hit(point: Vector3, range_squared := -1.0) -> bool:
	if point.z <= AsterTerrain.FRONT_APPROACH_Z + 7.0:
		return false
	if range_squared < 0.0:
		if not in_detection_range(point):
			return false
	elif not (global_position.distance_squared_to(point) <= range_squared):
		return false
	var pivot := _pivot(point)
	var tip := _tip(pivot, point)
	var aim := AsterBallistics.intercept(tip, point, Vector3.ZERO, SPEED)
	return _clear_path(pivot, tip, aim)

func fire() -> void:
	if not ready_to_fire() or not aligned():
		return
	var tip := _barrels.to_global(_muzzle())
	var aim := AsterBallistics.intercept(tip, aim_point, Vector3.ZERO, SPEED)
	if not _clear_path(_elevation.global_position, tip, aim):
		return
	if not fault.feed(_game.daylight.storm_strength, KIND):
		return
	var radius := tuning.stat(Support.BLAST_RADIUS)
	_game.fire_artillery(tip, tip.direction_to(aim), tuning.damage(), radius, tip.distance_to(aim), self, tip)
	_game.turret_audio.play_shot(KIND, self, tip)
	_game.player.barrage_jolt(effect_strength(_game.player.global_position))
	_kick = 1.05
	shots_fired += 1
	rounds -= 1
	cooldown = tuning.stat(Support.RELOAD)
	aim_point = Vector3.INF

func effect_strength(point: Vector3) -> float:
	return 1.0 - smoothstep(5.0, 105.0, point.distance_to(global_position))
