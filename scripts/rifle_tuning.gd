class_name AsterRifleTuning
extends AsterTuning

# Stable IDs for ballistics, ammunition and the codex. No purchasable branches.
enum Path { RATE, DAMAGE, ACCURACY, RECOIL, PENETRATION, MAGAZINE, RESERVE, RANGE }
const MODEL_RANK := 3

var enhanced := false

func setup(balance: AsterBalance) -> void:
	configure(balance, Path.size())

func level_cap(_path: int) -> int:
	return 0

static func model_rank(path: int) -> int:
	return MODEL_RANK if path >= Path.ACCURACY and path <= Path.RANGE else 0

func visual_rank(path: int) -> float:
	return model_rank(path)

func magazine_draw_extension() -> float:
	# The R3 magazine foot travels with the detachable magazine.
	return .45 * .36 * .06

func stat(path: int, _preview_level: int = -1) -> float:
	var fixed := _fixed_stat(path)
	return preload("res://scripts/personal_ammo.gd").adjust(0, path, fixed) if enhanced else fixed

func _fixed_stat(path: int) -> float:
	match path:
		Path.RATE: return _balance.rifle_rate
		Path.DAMAGE: return _balance.rifle_damage
		Path.ACCURACY: return _balance.rifle_accuracy_gain
		Path.RECOIL: return _balance.rifle_recoil_reduction
		Path.PENETRATION: return _balance.rifle_penetration
		Path.MAGAZINE: return _balance.rifle_magazine
		Path.RESERVE: return _balance.rifle_reserve
		Path.RANGE: return _balance.rifle_range
	return 0.0
