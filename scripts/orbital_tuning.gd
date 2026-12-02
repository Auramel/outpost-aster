class_name AsterOrbitalTuning
extends AsterTuning

enum Path { CAPACITY, FLIGHT, UNLOAD }

func _init(balance: AsterBalance) -> void:
	configure(balance, Path.size())

func upgrade_currency(_path: int) -> Currency:
	return Currency.COMMAND

func upgrade_price(path: int) -> int:
	var level := upgrade_level(path)
	return _balance.supply_tuning_prices[level] if level >= 0 and level < MAX_LEVEL else 0

func stat(path: int, preview_level := -1) -> float:
	var level := upgrade_level(path) if preview_level < 0 else preview_level
	var gain := _balance.tuning_gain(level)
	match path:
		Path.CAPACITY:
			return _balance.orbital_load_units + roundi(gain * _balance.orbital_load_gain)
		Path.FLIGHT:
			return lerpf(_balance.supply_delivery_time, _balance.supply_delivery_min, gain) - _balance.orbital_unload_time
		Path.UNLOAD:
			return lerpf(_balance.orbital_unload_time, _balance.orbital_unload_min, gain)
	return 0.0

func load_limit(kind: int) -> int:
	return maxi(1, roundi(stat(Path.CAPACITY)) * _balance.orbital_rounds_per_unit[kind])

func cargo_units(kind: int, rounds: int) -> float:
	return float(rounds) / _balance.orbital_rounds_per_unit[kind]
