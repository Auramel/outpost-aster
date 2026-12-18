class_name AsterPlayerTuning
extends AsterTuning

enum Path { HEALTH, ARMOR, THERMAL }

const MODULES := [&"operator_medical", &"operator_armor"]
const RIFLE_POSITIONS := [Vector3(-0.014, -0.004, 0.154), Vector3(-0.088, -0.024, 0.255)]
const REPAIR_POSITIONS := [Vector3(0.114, -0.141, 0.21), Vector3(0.068, -0.157, 0.305)]

var _rifle_modules: Array[MeshInstance3D] = []
var _repair_modules: Array[MeshInstance3D] = []

func setup(balance: AsterBalance, support_hand: Node3D, repair_tool: Node3D) -> void:
	configure(balance, Path.size())
	for path in range(MODULES.size()):
		_rifle_modules.append(_fit(support_hand, MODULES[path], RIFLE_POSITIONS[path]))
		_repair_modules.append(_fit(repair_tool, MODULES[path], REPAIR_POSITIONS[path]))
	upgraded.connect(_show_upgrade)

func level_cap(path: int) -> int:
	return 1 if path == Path.THERMAL else super.level_cap(path)

func upgrade_price(path: int) -> int:
	if path == Path.THERMAL:
		return _balance.thermal_price if upgrade_level(path) == 0 else 0
	return super.upgrade_price(path)

func upgrade_time(path: int) -> float:
	if path == Path.THERMAL:
		return _balance.thermal_time if upgrade_level(path) == 0 else 0.0
	return super.upgrade_time(path)

func stat(path: int, preview_level: int = -1) -> float:
	var level := upgrade_level(path) if preview_level < 0 else preview_level
	var gain := _balance.tuning_gain(level)
	match path:
		Path.THERMAL: return float(level)
		Path.HEALTH: return roundf(_balance.player_hp * (1.0 + gain * _balance.operator_hp_gain))
		Path.ARMOR: return _balance.player_armor + gain * _balance.operator_armor_gain
	return 0.0

func _fit(parent: Node3D, part: StringName, at: Vector3) -> MeshInstance3D:
	var module := AsterModels.attach(parent, part, at, Vector3.ONE, false)
	module.layers = AsterModels.VIEWMODEL_LAYER
	module.rotation.x = -0.18
	module.hide()
	return module

func _show_upgrade(path: int, level: int) -> void:
	if path == Path.THERMAL:
		return
	var size := Vector3(0.73, 0.68 + 0.12 * level, 0.72 + 0.035 * level)
	_rifle_modules[path].scale = size
	_repair_modules[path].scale = size
	_rifle_modules[path].show()
	_repair_modules[path].show()
