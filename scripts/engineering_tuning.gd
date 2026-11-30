class_name AsterEngineeringTuning
extends AsterTuning

enum Robot { SPEED, REPAIR, WORK, HP, ARMOR }
enum Station { HEAL, PRODUCTION, PRICE, AUTOMATION }

var station: bool

func _init(balance: AsterBalance, is_station := false) -> void:
	station = is_station
	configure(balance, Station.size() if station else Robot.size())

func upgrade_currency(_path: int) -> Currency:
	return Currency.COMMAND

func level_cap(path: int) -> int:
	return 1 if station and path == Station.AUTOMATION else MAX_LEVEL

func upgrade_price(path: int) -> int:
	if station and path == Station.AUTOMATION:
		return _balance.engineer_auto_price if upgrade_level(path) == 0 else 0
	return super.upgrade_price(path)

func upgrade_time(path: int) -> float:
	if station and path == Station.AUTOMATION and upgrade_level(path) == 0:
		return maxf(0.01, _balance.engineer_auto_time)
	return super.upgrade_time(path)

func stat(path: int, preview_level := -1) -> float:
	var level := upgrade_level(path) if preview_level < 0 else preview_level
	var gain := _balance.tuning_gain(level)
	if station:
		match path:
			Station.HEAL: return _balance.service_healing + _balance.service_healing_gain * gain
			Station.PRODUCTION: return _balance.service_production_times[clampi(level, 0, MAX_LEVEL)]
			Station.PRICE: return roundi(_balance.engineer_price * (1.0 - _balance.service_cost_reduction * gain))
		return 0.0
	var initial := _balance.engineer_armor
	match path:
		Robot.SPEED: initial = _balance.engineer_speed
		Robot.REPAIR: initial = _balance.engineer_repair
		Robot.WORK: initial = _balance.engineer_work
		Robot.HP: initial = _balance.engineer_hp
	return initial + gain * _balance.engineer_gains[path]
