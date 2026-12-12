class_name AsterRifleTuning
extends AsterTuning

enum Path { RATE, DAMAGE, ACCURACY, RECOIL, PENETRATION, MAGAZINE, RESERVE }

const ARMOUR := Color("#536477")
const STEEL := Color("#a3aeb8")
const GRAPHITE := Color("#323c46")

var _modules: Array[Node3D] = []
var _rank_parts: Array = []
var _magazine_draw_extension := 0.0

func setup(balance: AsterBalance, rifle: Node3D, magazine: Node3D) -> void:
	configure(balance, Path.size())
	visual_rank_changed.connect(_show_upgrade)
	var rate := _module(rifle, Vector3(0, 0.041, -0.620))
	for side in [-1.0, 1.0]:
		_box(rate, Vector3(0.015, 0.018, 0.24), Vector3(side * 0.052, 0, 0), ARMOUR)
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.RATE].append(_box(rate, Vector3(0.007, 0.014, 0.019), Vector3(-0.062, 0.003, -0.085 + rank * 0.039), STEEL))

	var damage := _module(rifle, Vector3(0, 0.027, -0.946))
	var crown := AsterArt.primitive(damage, "prism", Vector3(0.065, 0.061, 0.071), Vector3.ZERO, GRAPHITE)
	crown.rotation.x = PI * 0.5
	_viewmodel(crown)
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.DAMAGE].append(_box(damage, Vector3(0.007, 0.010, 0.043), Vector3(-0.023 + rank * 0.012, 0.024, -0.009), STEEL))

	var accuracy := _module(rifle, Vector3(-0.041, 0.098, -0.382))
	_box(accuracy, Vector3(0.022, 0.032, 0.115), Vector3.ZERO, ARMOUR)
	_box(accuracy, Vector3(0.013, 0.012, 0.008), Vector3(0, 0.009, -0.060), AsterArt.CYAN, true)
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.ACCURACY].append(_box(accuracy, Vector3(0.005, 0.007, 0.009), Vector3(-0.012, 0.007, -0.038 + rank * 0.018), AsterArt.CYAN, true))

	var recoil := _module(rifle, Vector3(0, 0.042, 0.386))
	for side in [-1.0, 1.0]:
		_box(recoil, Vector3(0.012, 0.041, 0.125), Vector3(side * 0.038, 0, 0), GRAPHITE)
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.RECOIL].append(_box(recoil, Vector3(0.005, 0.022, 0.009), Vector3(-0.046, 0, -0.044 + rank * 0.021), STEEL))

	var chamber := _module(rifle, Vector3(0, 0.014, -0.465))
	_viewmodel(AsterModels.attach(chamber, &"carbine_chamber", Vector3.ZERO, Vector3.ONE * 0.37, false))
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.PENETRATION].append(_box(chamber, Vector3(0.005, 0.008, 0.009), Vector3(-0.066, 0.005, -0.042 + rank * 0.019), AsterArt.AMBER))

	var extension := _module(magazine, Vector3(0, -0.170, 0))
	_box(extension, Vector3(0.118, 0.028, 0.140), Vector3(0, -0.010, 0), GRAPHITE)
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.MAGAZINE].append(_box(extension, Vector3(0.007, 0.012, 0.016), Vector3(-0.062, -0.007, -0.046 + rank * 0.021), STEEL))


func upgrade_price(path: int) -> int:
	var base := super.upgrade_price(path)
	return roundi(base * _balance.rifle_price_factors[path]) if base > 0 else 0

func _show_upgrade(path: int, level: float) -> void:
	if path == Path.RESERVE:
		return
	_modules[path].visible = level > 0.0
	_modules[path].scale.y = lerpf(0.25, 1.0, smoothstep(0.0, 1.0, level))
	if path == Path.MAGAZINE:
		var installed := floori(level)
		var gain := lerpf(_balance.tuning_gain(installed), _balance.tuning_gain(installed + 1), level - installed)
		_magazine_draw_extension = gain * 0.36 * 0.06
	for rank in range(MAX_LEVEL):
		reveal_piece(_rank_parts[path][rank], clampf(level - rank, 0.0, 1.0))

func magazine_draw_extension() -> float:
	return _magazine_draw_extension

func stat(path: int, preview_level: int = -1) -> float:
	var level := upgrade_level(path) if preview_level < 0 else preview_level
	var factor := _balance.tuning_gain(level)
	match path:
		Path.RATE: return _balance.rifle_rate + factor * _balance.rifle_rate_gain
		Path.DAMAGE: return _balance.rifle_damage + factor * _balance.rifle_damage_gain
		Path.ACCURACY: return factor * _balance.rifle_accuracy_gain
		Path.RECOIL: return factor * _balance.rifle_recoil_reduction
		Path.PENETRATION: return _balance.rifle_penetration * (1.0 + factor * _balance.rifle_penetration_gain)
		Path.MAGAZINE: return roundf(_balance.rifle_magazine * (1.0 + factor * _balance.rifle_magazine_gain))
		Path.RESERVE: return _balance.rifle_reserve + roundi(factor * _balance.rifle_reserve_gain)
	return 0.0

func _module(parent: Node3D, at: Vector3) -> Node3D:
	var model := Node3D.new()
	model.position = at
	model.hide()
	parent.add_child(model)
	_modules.append(model)
	_rank_parts.append([])
	return model

func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color, glow := false) -> MeshInstance3D:
	var box := AsterArt.box(parent, size, at, color, glow)
	_viewmodel(box)
	return box

func _viewmodel(mesh: MeshInstance3D) -> void:
	mesh.layers = AsterModels.VIEWMODEL_LAYER
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
