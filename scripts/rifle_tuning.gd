class_name AsterRifleTuning
extends AsterTuning

# RATE and DAMAGE keep stable IDs for stat readouts only.
enum Path { RATE, DAMAGE, ACCURACY, RECOIL, PENETRATION, MAGAZINE, RESERVE, RANGE }

var _magazine_draw_extension := 0.0

func setup(balance: AsterBalance) -> void:
	configure(balance, Path.size())
	visual_rank_changed.connect(_update_extension)

func level_cap(path: int) -> int:
	return 0 if path in [Path.RATE, Path.DAMAGE] else super.level_cap(path)

func upgrade_price(path: int) -> int:
	var base := super.upgrade_price(path)
	return roundi(base * _balance.rifle_price_factors[path]) if base > 0 else 0

func _update_extension(path: int, level: float) -> void:
	if path == Path.MAGAZINE:
		var installed := floori(level)
		var gain := lerpf(_balance.tuning_gain(installed), _balance.tuning_gain(installed + 1), level - installed)
		_magazine_draw_extension = gain * 0.36 * 0.06

func magazine_draw_extension() -> float:
	return _magazine_draw_extension

func stat(path: int, preview_level: int = -1) -> float:
	var level := upgrade_level(path) if preview_level < 0 else preview_level
	var factor := _balance.tuning_gain(level)
	match path:
		Path.RATE: return _balance.rifle_rate
		Path.DAMAGE: return _balance.rifle_damage
		Path.ACCURACY: return factor * _balance.rifle_accuracy_gain
		Path.RECOIL: return factor * _balance.rifle_recoil_reduction
		Path.PENETRATION: return _balance.rifle_penetration * (1.0 + factor * _balance.rifle_penetration_gain)
		Path.MAGAZINE: return roundf(_balance.rifle_magazine * (1.0 + factor * _balance.rifle_magazine_gain))
		Path.RESERVE: return _balance.rifle_reserve + roundi(factor * _balance.rifle_reserve_gain)
		Path.RANGE: return _balance.rifle_range + factor * _balance.rifle_range_gain
	return 0.0
