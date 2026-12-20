class_name AsterFortificationTuning
extends AsterTuning

enum Kind { WALL, GATE, CORE, TURRET }
enum Path { HP, ARMOR }

const Products := preload("res://scripts/products.gd")
const GROUPS := ["Стены", "Ворота периметра", "Гермозатвор бункера", "Турели " + Products.ROWS.thresher.code + " — " + Products.ROWS.bulba.code]
const FIELDS := ["Прочность", "Броня"]

func _init(balance: AsterBalance) -> void:
	configure(balance, Kind.size() * Path.size())

static func branch(kind: Kind, field: Path) -> int:
	return kind * Path.size() + field

func upgrade_currency(_path: int) -> Currency:
	return Currency.COMMAND

func upgrade_price(path: int) -> int:
	var price := super.upgrade_price(path)
	return maxi(1, roundi(price * _balance.fortification_price_share)) if price > 0 else 0

func turret_hp_factor(preview_level := -1) -> float:
	return stat_for(Kind.TURRET, Path.HP, preview_level)

func turret_armor(preview_level := -1) -> float:
	return stat_for(Kind.TURRET, Path.ARMOR, preview_level)

func stat_for(kind: Kind, field: Path, preview_level := -1) -> float:
	var level := upgrade_level(branch(kind, field)) if preview_level < 0 else preview_level
	var gain := _balance.tuning_gain(level)
	if kind == Kind.TURRET:
		return 1.0 + _balance.turret_fortification_hp_gain * gain if field == Path.HP else _balance.turret_armor + gain * _balance.turret_fortification_armor_gain
	if field == Path.HP:
		var base := _balance.core_hp if kind == Kind.CORE else _balance.wall_hp
		return base * (1.0 + gain * _balance.fortification_hp_gain[kind])
	var armor := [_balance.wall_armor, _balance.gate_armor, _balance.core_armor]
	return armor[kind] + gain * _balance.fortification_armor_gain[kind]
