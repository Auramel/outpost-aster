class_name AsterFleetTuning
extends AsterTuning

func _init(balance: AsterBalance) -> void:
	configure(balance, 1)

func upgrade_currency(_path: int) -> Currency:
	return Currency.COMMAND

func level_cap(_path: int) -> int:
	return 1

func upgrade_price(path: int) -> int:
	return _balance.fleet_auto_price if upgrade_level(path) == 0 else 0

func upgrade_time(path: int) -> float:
	return _balance.fleet_auto_time if upgrade_level(path) == 0 else 0.0
