class_name AsterDroneTuning
extends AsterTuning

enum Path { PAYLOAD, SPEED, RELOAD }

var type: AsterTurretTuning.Type

func _init(balance: AsterBalance, model: AsterTurretTuning.Type) -> void:
	type = model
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
		Path.PAYLOAD:
			var profile := _balance.drone_payloads[type]
			return profile.x + gain * profile.y
		Path.SPEED:
			return _balance.drone_base_speed + gain * _balance.drone_speed_gain
		Path.RELOAD:
			return gain * _balance.turret_reload_reduction
	return 0.0

func reload_time(fraction: float) -> float:
	return lerpf(_balance.turret_reload_min, _balance.turret_reload_max, fraction * (1.0 - stat(Path.RELOAD)))
