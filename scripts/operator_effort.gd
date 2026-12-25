extends RefCounted

const Config := preload("res://scripts/operator_config.gd")
var stamina := 100.
var exhausted := false
var breath := 0.
var phase := 0.
var landing := 0.
var _delay := 0.
var _probe := 0.
var _inside := false
var _shade := false
var _lee := false
var _last := Vector3.INF
var _deck: Node3D
var _deck_y := 0.

func reset() -> void:
	stamina = 100.
	exhausted = false
	breath = 0.
	phase = 0.
	landing = 0.
	_delay = 0.
	_probe = 0.
	discontinuity()

func discontinuity() -> void:
	_last = Vector3.INF
	_deck = null

func spend(cost: float) -> void:
	stamina = maxf(0., stamina - cost)
	_delay = Config.REST_DELAY
	if stamina <= .001:
		stamina = 0.
		exhausted = true

func can_jump() -> bool:
	return not exhausted and stamina >= Config.JUMP_COST

static func burden(heat: float, night: bool, storm: float, facing: float, inside: bool, shade: bool, lee: bool) -> float:
	var climate := -.09 if night else heat * (.05 if shade else .32)
	var wind := storm * (.05 if lee else .21 + .34 * facing)
	return clampf(1. + (-.1 if inside else climate + wind), .75, 1.65)

func _weather(player: CharacterBody3D, delta: float, travel: Vector3) -> float:
	var game: Node = player._game
	var sky: AsterDaylight = game.daylight
	_probe -= delta
	if _probe <= 0.:
		_probe = Config.SHELTER_PROBE
		_inside = player.weather.roof(player)
		var eye: Vector3 = player.eye.global_position
		var world := player.get_world_3d()
		var mask := AsterArt.SOLID | AsterArt.ACCESS
		_shade = _inside or (sky.solar_heat > 0. and not AsterArt.ray(world, eye, eye + sky._sun.global_basis.z * 90., mask).is_empty())
		_lee = _inside or (sky.storm_strength > 0. and not AsterArt.ray(world, eye, eye - AsterBattleDust.STORM_WIND, mask).is_empty())
	var facing := -travel.normalized().dot(AsterBattleDust.STORM_WIND.normalized())
	return burden(sky.solar_heat, sky.dark, sky.storm_strength, facing, _inside, _shade, _lee)

func update(player: CharacterBody3D, delta: float, travel: Vector3, running: bool) -> void:
	var game: Node = player._game
	var hospital: bool = game.HOSPITAL_INTERIOR.has_point(game.field_hospital.to_local(player.global_position))
	var moving := travel.length_squared() > .09 * delta * delta
	var factor := _weather(player, delta, travel)
	advance(delta, running and moving, moving, player.prone, hospital, factor)

func advance(delta: float, running: bool, moving: bool, prone: bool, hospital: bool, factor: float) -> void:
	if running and not exhausted:
		spend(delta * Config.RUN_COST * factor)
	else:
		var rest := maxf(0., delta - _delay)
		_delay = maxf(0., _delay - delta)
		var rate := Config.WALK_GAIN if moving else Config.PRONE_GAIN if prone else Config.STILL_GAIN
		stamina = minf(100., stamina + rest * rate * (1.55 if hospital else 1.) / factor)
		if stamina >= Config.RESUME:
			exhausted = false
	var load_amount := clampf((100. - stamina) * .01 + (.22 * factor if running else 0.), 0., 1.)
	breath = move_toward(breath, load_amount, delta * (.68 if running else .28))
	phase = fposmod(phase + delta * lerpf(1.47, 3.2, breath), TAU)
	landing = move_toward(landing, 0., delta * 3.6)

func begin_motion(player: CharacterBody3D) -> void:
	if _last.is_finite() and player.global_position.distance_squared_to(_last) > .25:
		# A warp cannot carry the previous fall into a new room.
		discontinuity()
		player.velocity.y = 0.
		_probe = 0.

static func impact(vertical: float, deck_vertical: float) -> float:
	return maxf(0., deck_vertical - vertical - Config.SAFE_LANDING)

func finish_motion(player: CharacterBody3D, grounded: bool, vertical: float, delta: float) -> float:
	var valid := _last.is_finite()
	_last = player.global_position
	if not player.is_on_floor():
		# Drone decks are parented StaticBody3Ds. Measure their real translation
		# before contact, including vertical movement not exposed by PhysicsServer.
		var top := _last + Vector3.UP * .12
		var hit := AsterArt.ray(player.get_world_3d(), top, top + Vector3.DOWN * 4., player.collision_mask)
		_deck = null if hit.is_empty() else hit.collider as Node3D
		if _deck != null:
			_deck_y = _deck.global_position.y
		return 0.
	var floor_speed := player.get_platform_velocity().y
	if valid and not grounded:
		for i in player.get_slide_collision_count():
			var contact := player.get_slide_collision(i)
			for j in contact.get_collision_count():
				if contact.get_normal(j).y < cos(player.floor_max_angle) - .001:
					continue
				floor_speed = contact.get_collider_velocity(j).y
				if is_instance_valid(_deck) and contact.get_collider(j) == _deck and _deck.has_meta(&"operator_carrier"):
					floor_speed = (_deck.global_position.y - _deck_y) / maxf(.0001, delta)
				break
	_deck = null
	if not valid or grounded:
		return 0.
	var excess := impact(vertical, floor_speed)
	if excess > 0.:
		spend(excess * 8.)
		landing = minf(1., excess / 5.)
		player.damage(excess * excess * Config.FALL_DAMAGE, INF)
	return maxf(0., floor_speed - vertical)
