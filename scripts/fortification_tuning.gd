class_name AsterFortificationTuning
extends AsterTuning

enum Kind { WALL, GATE, CORE }
enum Path { HP, ARMOR }

func _init(balance: AsterBalance) -> void:
	configure(balance, Path.size())

func upgrade_currency(_path: int) -> Currency:
	return Currency.COMMAND

func stat_for(kind: Kind, path: int, preview_level := -1) -> float:
	var level := upgrade_level(path) if preview_level < 0 else preview_level
	var gain := _balance.tuning_gain(level)
	if path == Path.HP:
		var base := _balance.core_hp if kind == Kind.CORE else _balance.wall_hp
		return base * (1.0 + gain * _balance.fortification_hp_gain[kind])
	var armor := [_balance.wall_armor, _balance.gate_armor, _balance.core_armor]
	return armor[kind] + gain * _balance.fortification_armor_gain[kind]
