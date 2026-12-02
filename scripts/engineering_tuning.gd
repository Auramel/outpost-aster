class_name AsterEngineeringTuning
extends AsterTuning

enum Robot { SPEED, REPAIR, HP, ARMOR }
enum Station { HEAL, PRODUCTION, PRICE, LOADING }

var station: bool
var _reloader: bool

func _init(balance: AsterBalance, is_station := false, reloader := false) -> void:
	station = is_station
	_reloader = reloader
	configure(balance, (Station.size() if reloader else Station.LOADING) if station else Robot.size())

func upgrade_currency(_path: int) -> Currency:
	return Currency.COMMAND

func upgrade_price(path: int) -> int:
	if _reloader and path == Station.LOADING:
		var level := upgrade_level(path)
		return _balance.supply_tuning_prices[level] if level >= 0 and level < MAX_LEVEL else 0
	return super.upgrade_price(path)

func stat(path: int, preview_level := -1) -> float:
	var level := upgrade_level(path) if preview_level < 0 else preview_level
	var gain := _balance.tuning_gain(level)
	if station:
		match path:
			Station.HEAL: return _balance.service_healing + _balance.service_healing_gain * gain
			Station.PRODUCTION: return _balance.service_production_times[clampi(level, 0, MAX_LEVEL)]
			Station.PRICE:
				var base := _balance.drone_price if _reloader else _balance.engineer_price
				return roundi(base * (1.0 - _balance.service_cost_reduction * gain))
			Station.LOADING: return lerpf(_balance.drone_loading_time, _balance.drone_loading_min, gain)
		return 0.0
	var initial := _balance.engineer_armor
	match path:
		Robot.SPEED: initial = _balance.engineer_speed
		Robot.REPAIR: initial = _balance.engineer_repair
		Robot.HP: initial = _balance.engineer_hp
	return initial + gain * _balance.engineer_gains[path]
