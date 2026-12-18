class_name AsterDreadnought
extends Node3D

const MUZZLE := Vector3(0.73, 0.0, -4.70)
const BARRELS := 2
const Support = AsterTurretTuning.SupportPath
const KIND := AsterTurretTuning.Type.DREADNOUGHT

var tuning: AsterTurretTuning
var shots_fired := 0
var aim_point := Vector3.INF
var _game: Node
var _head := Node3D.new()
var _elevation := Node3D.new()
var _barrels := Node3D.new()
var _kit := AsterDreadnoughtKit.new()
var _red_glow: OmniLight3D
var _kick := 0.0

var ordinal: int

func setup(game: Node, upgrades: AsterTurretTuning) -> void:
	_game = game
	tuning = upgrades
	add_child(_head)
	_head.position.y = 0.72
	_head.rotation.y = PI
	_head.add_child(_elevation)
	_elevation.position = Vector3(0, 0.56, -0.47)
	_elevation.add_child(_barrels)
	_kit.setup(self, _head, _elevation, _barrels)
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
	if path != Support.RELOAD:
		_kit.update_rank(path, floori(level))

func tick(delta: float, alert: float) -> void:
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
		var direction := _elevation.global_position.direction_to(aim_point)
		_head.rotation.y = rotate_toward(_head.rotation.y, atan2(-direction.x, -direction.z), delta * 0.72)
		_elevation.rotation.x = move_toward(_elevation.rotation.x, asin(direction.y), delta * 0.56)

func aligned() -> bool:
	if not aim_point.is_finite():
		return false
	var direction := _elevation.global_position.direction_to(aim_point)
	return absf(angle_difference(_head.rotation.y, atan2(-direction.x, -direction.z))) < 0.031 \
		and absf(_elevation.rotation.x - asin(direction.y)) < 0.027

func detection_range() -> float:
	return _game.daylight.turret_detection_range(tuning.stat(Support.RANGE))

func in_detection_range(point: Vector3) -> bool:
	var reach := detection_range()
	return global_position.distance_squared_to(point) <= reach * reach

func can_hit(point: Vector3) -> bool:
	if point.z <= AsterTerrain.FRONT_APPROACH_Z + 7.0 or not in_detection_range(point):
		return false
	# The pitch joint is forward of the yaw axis. On the command roof, checking
	# its current position during rotation can alternate targets at the parapet.
	var forward := AsterArt.horizontal(point - _head.global_position).normalized()
	var pivot := _head.global_position + Vector3.UP * _elevation.position.y - forward * _elevation.position.z
	return AsterArt.ray(get_world_3d(), pivot, point, AsterArt.SOLID).is_empty()

func fire_salvo() -> void:
	var damage := tuning.damage()
	var radius := tuning.stat(AsterTurretTuning.SupportPath.BLAST_RADIUS)
	for side: float in [-1, 1]:
		var muzzle := Vector3(side * MUZZLE.x, MUZZLE.y, MUZZLE.z)
		var tip := _barrels.to_global(muzzle)
		_game.fire_artillery(tip, tip.direction_to(aim_point), damage, radius, tip.distance_to(aim_point) + 1.1, self, tip)
	_kick = 1.05
	shots_fired += 1

func effect_strength(point: Vector3) -> float:
	return 1.0 - smoothstep(5.0, 105.0, point.distance_to(global_position))
