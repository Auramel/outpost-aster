class_name AsterDroneTuning
extends AsterTuning

enum Path { PAYLOAD, SPEED, RELOAD, HP, ARMOR }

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
		Path.PAYLOAD:
			return payload_for(AsterTurretTuning.Type.THRESHER, level)
		Path.SPEED:
			return _balance.drone_base_speed + gain * _balance.drone_speed_gain
		Path.RELOAD:
			return gain * _balance.turret_reload_reduction
		Path.HP:
			return _balance.drone_hp + gain * _balance.drone_hp_gain
		Path.ARMOR:
			return _balance.drone_armor + gain * _balance.drone_armor_gain
	return 0.0

func payload_for(type: AsterTurretTuning.Type, preview_level := -1) -> int:
	var profile := _balance.drone_payloads[type]
	var level := upgrade_level(Path.PAYLOAD) if preview_level < 0 else preview_level
	# One more T-5 shell per rank, without rounding adjacent ranks to the same load.
	var gain := float(level) / MAX_LEVEL if type == AsterTurretTuning.Type.DREADNOUGHT else _balance.tuning_gain(level)
	return roundi(profile.x + gain * profile.y)

func reload_time(fraction: float) -> float:
	return lerpf(_balance.turret_reload_min, _balance.turret_reload_max, fraction * (1.0 - stat(Path.RELOAD)))
