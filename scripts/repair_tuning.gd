class_name AsterRepairTuning
extends AsterTuning

enum Path { RATE, RANGE, AREA }

const MODULES := [&"repair_power", &"repair_focus", &"repair_splitter"]
const POSITIONS := [Vector3(0, 0.174, -0.085), Vector3(0, 0, -0.515), Vector3(0, 0.074, -0.422)]

var _modules: Array[MeshInstance3D] = []

func setup(balance: AsterBalance, tool: Node3D) -> void:
	configure(balance, Path.size())
	for path in range(Path.size()):
		var module := AsterModels.attach(tool, MODULES[path], POSITIONS[path], Vector3.ONE, false)
		module.layers = AsterModels.VIEWMODEL_LAYER
		module.hide()
		_modules.append(module)
	visual_rank_changed.connect(_show_upgrade)

func level_cap(path: int) -> int:
	return 1 if path == Path.AREA else super.level_cap(path)

func upgrade_price(path: int) -> int:
	if path == Path.AREA:
		return _balance.area_repair_price if upgrade_level(path) == 0 else 0
	return super.upgrade_price(path)

func upgrade_time(path: int) -> float:
	if path == Path.AREA:
		return maxf(0.01, _balance.area_repair_time) if upgrade_level(path) == 0 else 0.0
	return super.upgrade_time(path)

func stat(path: int, preview_level: int = -1) -> float:
	var level := upgrade_level(path) if preview_level < 0 else preview_level
	var gain := _balance.tuning_gain(level)
	match path:
		Path.RATE: return _balance.repair_rate * (1.0 + gain * _balance.repair_rate_gain)
		Path.RANGE: return _balance.repair_range * (1.0 + gain * _balance.repair_range_gain)
		Path.AREA: return _balance.area_repair_radius if level > 0 else 0.0
	return 0.0

func _show_upgrade(path: int, level: float) -> void:
	var deploy := lerpf(0.27, 1.0, smoothstep(0.0, 1.0, level))
	var installed := Vector3.ONE if path == Path.AREA else Vector3(1.0, 0.82 + 0.07 * level, 0.91 + 0.04 * level)
	_modules[path].scale = installed * deploy
	_modules[path].show()
