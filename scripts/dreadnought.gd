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
var _lights: Array[MeshInstance3D] = []
var _modules: Array[MeshInstance3D] = []
var _base_model: MeshInstance3D
var _red_glow: OmniLight3D
var _kick := 0.0
var _drive_motion := false
var _drive_left := 0.0

var ordinal: int

func setup(game: Node, upgrades: AsterTurretTuning) -> void:
	_game = game
	tuning = upgrades
	_base_model = AsterTurretMeshes.attach(self, KIND, &"dreadnought_ring")
	add_child(_head)
	_head.position.y = 0.72
	_head.rotation.y = PI
	var housing := AsterTurretMeshes.attach(_head, KIND, &"dreadnought_housing")
	_head.add_child(_elevation)
	_elevation.position = Vector3(0, 0.56, -0.47)
	_elevation.add_child(_barrels)
	var guns := AsterTurretMeshes.attach(_barrels, KIND, &"dreadnought_barrels")
	var optic := AsterTurretMeshes.attach(_head, KIND, &"dreadnought_optic")
	var supply := AsterTurretMeshes.attach(_head, KIND, &"dreadnought_supply", Vector3(0, 0.51, 1.77))
	AsterTerrain.headlight(_elevation, Vector3(0, 0.19, -1.34), Vector3(0, -0.2, -10), 2.7, 12.5, 24.0, 0.44)
	for side: float in [-1, 1]:
		var lens := AsterArt.box(_head, Vector3(0.15, 0.09, 0.28), Vector3(side * 1.82, 1.25, 0.81), AsterArt.RED, true)
		lens.hide()
		_lights.append(lens)
	_red_glow = OmniLight3D.new()
	_red_glow.light_color = Color("#ff3a21")
	_red_glow.omni_range = 4.9
	_red_glow.position = Vector3(0, 2.35, 0.30)
	_head.add_child(_red_glow)
	_red_glow.hide()
	_modules.assign([supply, guns, optic, housing])
	for path in range(Support.size()):
		_update_module(path, tuning.visual_rank(path))
	tuning.visual_rank_changed.connect(_update_module)


func _update_module(path: int, level: float) -> void:
	var rank := floori(level)
	AsterTurretMeshes.set_rank(_modules[path], KIND, rank)
	if path == Support.SALVOS:
		AsterTurretMeshes.set_rank(_base_model, KIND, rank)

func tick(delta: float, alert: float) -> void:
	_kick = move_toward(_kick, 0.0, delta * 1.6)
	_barrels.position.z = _kick
	for lens in _lights:
		lens.visible = alert > 0.12
	_red_glow.visible = alert > 0.12
	_red_glow.light_energy = alert * 1.55
	var old_yaw := _head.rotation.y
	var old_pitch := _elevation.rotation.x
	if not aim_point.is_finite():
		_head.rotation.y = rotate_toward(_head.rotation.y, PI, delta * 0.39)
		_elevation.rotation.x = move_toward(_elevation.rotation.x, 0.04, delta * 0.39)
	else:
		var direction := _elevation.global_position.direction_to(aim_point)
		_head.rotation.y = rotate_toward(_head.rotation.y, atan2(-direction.x, -direction.z), delta * 0.72)
		_elevation.rotation.x = move_toward(_elevation.rotation.x, asin(direction.y), delta * 0.56)
	var moving := absf(angle_difference(old_yaw, _head.rotation.y)) + absf(old_pitch - _elevation.rotation.x) > 0.0012
	_drive_left = 0.14 if moving else maxf(0.0, _drive_left - delta)
	if moving:
		if not _drive_motion:
			_game.sound.emit_event(&"servo_start", _elevation.global_position, 1.16, 0.75, Vector3.ZERO, self)
		_drive_motion = true
		_game.sound.mechanism(&"servo_battery", self, 0, _elevation.global_position, 1.0)
	elif _drive_motion and _drive_left <= 0.0:
		_drive_motion = false
		_game.sound.end_motion(AsterSound.emitter_key(self))
		_game.sound.emit_event(&"servo_stop", _elevation.global_position, 1.16, 0.74, Vector3.ZERO, self)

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
	return point.z > AsterTerrain.FRONT_APPROACH_Z + 7.0 and in_detection_range(point) \
		and AsterArt.ray(get_world_3d(), _elevation.global_position, point, AsterArt.SOLID).is_empty()

func fire_salvo() -> void:
	var damage := tuning.stat(AsterTurretTuning.SupportPath.DAMAGE)
	var radius := tuning.stat(AsterTurretTuning.SupportPath.BLAST_RADIUS)
	for side: float in [-1, 1]:
		var tip := _barrels.to_global(Vector3(side * MUZZLE.x, MUZZLE.y, MUZZLE.z))
		_game.fire_artillery(tip, tip.direction_to(aim_point), damage, radius, tip.distance_to(aim_point) + 1.1, self)
	_kick = 1.05
	shots_fired += 1
	var muzzle := _barrels.to_global(Vector3(0.0, MUZZLE.y, MUZZLE.z))
	_game.sound.emit_event(&"t5_fire", muzzle, 1.0, 1.0, muzzle.direction_to(aim_point), self)

func effect_strength(point: Vector3) -> float:
	return 1.0 - smoothstep(5.0, 105.0, point.distance_to(global_position))
