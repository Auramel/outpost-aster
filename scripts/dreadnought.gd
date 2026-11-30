class_name AsterDreadnought
extends Node3D

const MUZZLE := Vector3(0.73, 0.0, -4.70)
const BARRELS := 2
const Support = AsterTurretTuning.SupportPath

var tuning: AsterTurretTuning
var shots_fired := 0
var aim_point := Vector3.INF
var _game: Node
var _head := Node3D.new()
var _elevation := Node3D.new()
var _barrels := Node3D.new()
var _lights: Array[MeshInstance3D] = []
var _modules: Array[Node3D] = []
var _red_glow: OmniLight3D
var _kick := 0.0

func setup(game: Node, upgrades: AsterTurretTuning) -> void:
	_game = game
	tuning = upgrades
	AsterModels.attach(self, &"dreadnought_ring")
	add_child(_head)
	_head.position.y = 0.72
	_head.rotation.y = PI
	AsterModels.attach(_head, &"dreadnought_housing")
	_head.add_child(_elevation)
	_elevation.position = Vector3(0, 0.56, -0.47)
	_elevation.add_child(_barrels)
	AsterModels.attach(_barrels, &"dreadnought_barrels")
	AsterTerrain.headlight(_elevation, Vector3(0, 0.19, -1.34), Vector3(0, -0.2, -10), 2.7, 12.5, 24.0, 0.44)
	for side: float in [-1, 1]:
		var label := AsterArt.lettering(_head, "Т-5", Vector3(side * 1.85, 0.90, -0.37), 60, AsterArt.PALE)
		label.rotation.y = side * PI * 0.5
		var lens := AsterArt.box(_head, Vector3(0.15, 0.09, 0.28), Vector3(side * 1.82, 1.25, 0.81), AsterArt.RED, true)
		lens.hide()
		_lights.append(lens)
	_red_glow = OmniLight3D.new()
	_red_glow.light_color = Color("#ff3a21")
	_red_glow.omni_range = 4.9
	_red_glow.position = Vector3(0, 2.35, 0.30)
	_head.add_child(_red_glow)
	_red_glow.hide()
	for path in range(Support.size()):
		_modules.append(null)
	tuning.visual_rank_changed.connect(_update_module)

func _update_module(path: int, level: float) -> void:
	if _modules[path] == null:
		var module := Node3D.new()
		_modules[path] = module
		match path:
			Support.SALVOS:
				_head.add_child(module)
				module.position = Vector3(0, 1.15, 1.77)
				for side: float in [-1.0, 1.0]:
					AsterModels.attach(module, &"turret_cartridge", Vector3(side * 0.95, 0.0, 0.0), Vector3(1.40, 1.25, 1.12))
			Support.DAMAGE:
				_barrels.add_child(module)
				module.position.z = -2.55
				for side: float in [-1.0, 1.0]:
					var collar := AsterArt.primitive(module, "prism", Vector3(0.57, 0.51, 0.64), Vector3(side * MUZZLE.x, 0, 0), AsterArt.METAL)
					collar.rotation.x = PI * 0.5
			Support.RANGE:
				_head.add_child(module)
				module.position = Vector3(0, 1.96, -0.22)
				AsterModels.attach(module, &"turret_emitters", Vector3.ZERO, Vector3(1.35, 1.35, 1.35))
				AsterArt.box(module, Vector3(0.22, 0.05, 0.07), Vector3(0, 0.30, -0.27), AsterArt.CYAN, true)
			Support.BLAST_RADIUS:
				_head.add_child(module)
				module.position = Vector3(0, 0.66, 1.32)
				for side: float in [-1.0, 1.0]:
					var shield := AsterArt.box(module, Vector3(0.31, 0.57, 0.48), Vector3(side * 1.70, 0, 0), AsterArt.DARK)
					shield.rotation.z = side * 0.21
					AsterArt.box(module, Vector3(0.19, 0.07, 0.32), Vector3(side * 1.82, 0.26, 0), AsterArt.AMBER)
	var size := lerpf(0.24, 0.91 + level * 0.09, smoothstep(0.0, 1.0, level))
	_modules[path].scale = Vector3(1.0, size, size)

func tick(delta: float, alert: float) -> void:
	_kick = move_toward(_kick, 0.0, delta * 1.6)
	_barrels.position.z = _kick
	for lens in _lights:
		lens.visible = alert > 0.12
	_red_glow.visible = alert > 0.12
	_red_glow.light_energy = alert * 1.55
	if not aim_point.is_finite():
		_head.rotation.y = rotate_toward(_head.rotation.y, PI, delta * 0.39)
		_elevation.rotation.x = move_toward(_elevation.rotation.x, 0.04, delta * 0.39)
		return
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
	return point.z > AsterTerrain.FRONT_APPROACH_Z + 7.0 and in_detection_range(point) \
		and AsterArt.ray(get_world_3d(), _elevation.global_position, point, AsterArt.SOLID).is_empty()

func fire_salvo() -> void:
	var damage := tuning.stat(AsterTurretTuning.SupportPath.DAMAGE)
	var radius := tuning.stat(AsterTurretTuning.SupportPath.BLAST_RADIUS)
	for side: float in [-1, 1]:
		var tip := _barrels.to_global(Vector3(side * MUZZLE.x, MUZZLE.y, MUZZLE.z))
		_game.fire_artillery(tip, tip.direction_to(aim_point), damage, radius, tip.distance_to(aim_point) + 1.1)
	_kick = 1.05
	shots_fired += 1
	_game.sound.artillery(_elevation.global_position, 0.82, true)

func effect_strength(point: Vector3) -> float:
	return 1.0 - smoothstep(5.0, 105.0, point.distance_to(global_position))
