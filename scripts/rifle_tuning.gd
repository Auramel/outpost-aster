class_name AsterRifleTuning
extends AsterTuning

enum Path { RATE, DAMAGE, ACCURACY, RECOIL, PENETRATION, MAGAZINE, RELOAD }

const ARMOUR := Color("#536477")
const STEEL := Color("#a3aeb8")
const GRAPHITE := Color("#323c46")
const MAGAZINE_WELL := Vector3(0, -0.099, -0.268)

var _modules: Array[Node3D] = []
var _rank_parts: Array = []
var _magazine: MeshInstance3D

func setup(balance: AsterBalance, rifle: Node3D, magazine: MeshInstance3D) -> void:
	configure(balance, Path.size())
	_magazine = magazine
	visual_rank_changed.connect(_show_upgrade)
	var rate := _module(rifle, Vector3(0, 0.065, -0.565))
	for side in [-1.0, 1.0]:
		_box(rate, Vector3(0.032, 0.045, 0.30), Vector3(side * 0.130, 0.006, 0), ARMOUR)
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.RATE].append(_box(rate, Vector3(0.014, 0.032, 0.027), Vector3(-0.149, 0.010, -0.11 + rank * 0.052), STEEL))

	var damage := _module(rifle, Vector3(0, 0.027, -0.945))
	var crown := AsterArt.primitive(damage, "prism", Vector3(0.126, 0.099, 0.126), Vector3.ZERO, GRAPHITE)
	crown.rotation.x = PI * 0.5
	_viewmodel(crown)
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.DAMAGE].append(_box(damage, Vector3(0.017, 0.013, 0.055), Vector3(-0.045 + rank * 0.023, 0.048, -0.021), STEEL))

	var accuracy := _module(rifle, Vector3(-0.119, 0.151, -0.405))
	_box(accuracy, Vector3(0.060, 0.077, 0.171), Vector3.ZERO, ARMOUR)
	_box(accuracy, Vector3(0.040, 0.035, 0.014), Vector3(0, 0.009, -0.093), AsterArt.CYAN, true)
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.ACCURACY].append(_box(accuracy, Vector3(0.012, 0.014, 0.014), Vector3(-0.034, 0.008, -0.058 + rank * 0.029), AsterArt.CYAN, true))

	var recoil := _module(rifle, Vector3(0, 0.021, 0.379))
	for side in [-1.0, 1.0]:
		_box(recoil, Vector3(0.041, 0.080, 0.179), Vector3(side * 0.110, 0, 0), GRAPHITE)
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.RECOIL].append(_box(recoil, Vector3(0.014, 0.049, 0.018), Vector3(-0.133, 0, -0.068 + rank * 0.034), STEEL))

	var chamber := _module(rifle, Vector3(0, 0, -0.752))
	_viewmodel(AsterModels.attach(chamber, &"carbine_chamber", Vector3.ZERO, Vector3.ONE, false))
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.PENETRATION].append(_box(chamber, Vector3(0.007, 0.012, 0.016), Vector3(-0.166, 0.009, -0.065 + rank * 0.027), AsterArt.AMBER))

	var extension := _module(magazine, Vector3.ZERO)
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.MAGAZINE].append(_box(extension, Vector3(0.010, 0.013, 0.028), Vector3(-0.089, -0.184 - rank * 0.011, -0.017), STEEL))

	var magwell := _module(rifle, MAGAZINE_WELL)
	_viewmodel(AsterModels.attach(magwell, &"carbine_magwell", Vector3.ZERO, Vector3.ONE, false))
	for rank in range(MAX_LEVEL):
		_rank_parts[Path.RELOAD].append(_box(magwell, Vector3(0.008, 0.009, 0.016), Vector3(-0.131, -0.011, -0.058 + rank * 0.026), AsterArt.CYAN, true))

func upgrade_price(path: int) -> int:
	var base := super.upgrade_price(path)
	return roundi(base * _balance.rifle_price_factors[path]) if base > 0 else 0

func _show_upgrade(path: int, level: float) -> void:
	_modules[path].visible = level > 0.0
	_modules[path].scale.y = lerpf(0.25, 1.0, smoothstep(0.0, 1.0, level))
	if path == Path.MAGAZINE:
		var installed := floori(level)
		var gain := lerpf(_balance.tuning_gain(installed), _balance.tuning_gain(installed + 1), level - installed)
		_magazine.scale.y = 1.0 + gain * 0.36
	for rank in range(MAX_LEVEL):
		reveal_piece(_rank_parts[path][rank], clampf(level - rank, 0.0, 1.0))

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
		Path.RELOAD: return _balance.rifle_reload * (1.0 - factor * _balance.rifle_reload_reduction)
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
