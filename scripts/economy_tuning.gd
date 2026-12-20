class_name AsterEconomyTuning
extends AsterTuning

enum Path { BASE, BOUNTY }

func _init(balance: AsterBalance) -> void:
	configure(balance, Path.size())

func upgrade_price(path: int) -> int:
	var rank := upgrade_level(path)
	return _balance.economy_prices[rank] if rank >= 0 and rank < MAX_LEVEL else 0

func income_bonus(path: int, preview_level := -1) -> int:
	var level := upgrade_level(path) if preview_level < 0 else preview_level
	var bonuses := _balance.bounty_income_percents if path == Path.BOUNTY else _balance.economy_income_percents
	return bonuses[mini(level, MAX_LEVEL) - 1] if level > 0 else 0
