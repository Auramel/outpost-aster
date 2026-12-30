class_name AsterTurretTuning
extends AsterTuning

enum Type { THRESHER, STINGER, DRAGONFLY, BULBA, DREADNOUGHT }
enum Path { RATE, RANGE, CAPACITY, STABILITY, SPECIAL_AMMO }
enum StingerPath { PENETRATION, RANGE, CAPACITY }
enum BulbaPath { SALVO_PAUSE, RANGE, CAPACITY, BLAST_RADIUS, SPECIAL_AMMO, SALVO_SIZE, AIR_MISSILES }
enum SupportPath { RELOAD, RANGE, BLAST_RADIUS, CAPACITY, SPECIAL_AMMO }
enum Payload { STANDARD, INCENDIARY, PIERCING, FRAGMENTATION, CLUSTER, HIGH_EXPLOSIVE }

const Products := preload("res://scripts/products.gd")
static var TITLES := Products.TURRETS.map(Products.title)
const PAYLOAD_COLORS := [Color.WHITE, Color("#ff973d"), Color("#67d7ff"), Color("#e5ff96"), Color("#ffb78e"), Color("#ff6439")]
const SPECIAL_PAYLOADS := [Payload.INCENDIARY, Payload.PIERCING, Payload.FRAGMENTATION, Payload.CLUSTER, Payload.HIGH_EXPLOSIVE]

var type: Type

func _init(balance: AsterBalance, model := Type.THRESHER) -> void:
	type = model
	var count := Path.size()
	if type == Type.DREADNOUGHT:
		count = SupportPath.size()
	elif type == Type.BULBA:
		count = BulbaPath.size()
	configure(balance, count)

func is_ammo(path: int) -> bool:
	return path == Path.SPECIAL_AMMO or type == Type.BULBA and path == BulbaPath.AIR_MISSILES

func dual_launch() -> bool:
	return type == Type.BULBA and upgrade_level(BulbaPath.AIR_MISSILES) == 1

func launch_interval(level := -1) -> float:
	var rank := upgrade_level(BulbaPath.SALVO_SIZE) if level < 0 else level
	return _balance.bulba_dual_intervals[rank]

func upgrade_price(path: int) -> int:
	if is_ammo(path):
		return _balance.special_ammo_price if upgrade_level(path) == 0 else 0
	if type == Type.BULBA and path == BulbaPath.SALVO_SIZE:
		var rank := upgrade_level(path)
		return _balance.bulba_salvo_prices[rank] if rank < level_cap(path) else 0
	return roundi(super.upgrade_price(path) * _balance.turret_price_factors[type])

func level_cap(path: int) -> int:
	if type == Type.STINGER and path == Path.STABILITY:
		return 0
	if type == Type.BULBA and path == BulbaPath.SALVO_SIZE:
		return _balance.bulba_salvo_prices.size()
	return 1 if is_ammo(path) else super.level_cap(path)

func upgrade_time(path: int) -> float:
	if is_ammo(path):
		return maxf(0.01, _balance.special_ammo_time) if upgrade_level(path) == 0 else 0.0
	return super.upgrade_time(path)

func payload() -> Payload:
	return SPECIAL_PAYLOADS[type] if upgrade_level(Path.SPECIAL_AMMO) == 1 else Payload.STANDARD

func damage(preview_level := -1) -> float:
	match type:
		Type.STINGER:
			var rank := upgrade_level(StingerPath.PENETRATION) if preview_level < 0 else preview_level
			return _balance.stinger_damage + _balance.stinger_damage_gain * _balance.tuning_gain(rank)
		Type.DRAGONFLY: return _balance.dragonfly_damage
		Type.BULBA: return _balance.bulba_damage
		Type.DREADNOUGHT:
			return _balance.dreadnought_damage * (_balance.high_explosive_damage_factor if payload() == Payload.HIGH_EXPLOSIVE else 1.0)
	return _balance.turret_damage

func firing_rate() -> float:
	return _balance.stinger_rate if type == Type.STINGER else stat(Path.RATE)

func penetration() -> float:
	var base := stat(StingerPath.PENETRATION) if type == Type.STINGER else _balance.turret_penetration[type]
	match payload():
		Payload.INCENDIARY: return base + _balance.incendiary_penetration_bonus
		Payload.PIERCING: return base + _balance.piercing_penetration_bonus
		Payload.FRAGMENTATION: return base + _balance.fragmentation_penetration_bonus
	return base

func rocket_radius(preview_level: int = -1) -> float:
	return stat(BulbaPath.BLAST_RADIUS, preview_level) * (_balance.cluster_radius_factor if payload() == Payload.CLUSTER else 1.0)

func stat(path: int, preview_level: int = -1) -> float:
	if path < 0 or path >= path_count() or is_ammo(path) or level_cap(path) == 0:
		return 0.0
	var level := upgrade_level(path) if preview_level < 0 else preview_level
	var gain := _balance.tuning_gain(level)
	if type == Type.DREADNOUGHT:
		if path == SupportPath.RELOAD:
			return _balance.dreadnought_reload[level]
		if path == SupportPath.CAPACITY:
			return roundi(_balance.dreadnought_capacity.x + gain * _balance.dreadnought_capacity.y)
		var profile := _balance.dreadnought_range if path == SupportPath.RANGE else _balance.dreadnought_radius
		var value := profile.x + gain * profile.y
		if path == SupportPath.BLAST_RADIUS and payload() == Payload.HIGH_EXPLOSIVE:
			value *= _balance.high_explosive_radius_factor
		return value
	if type == Type.STINGER:
		var profile := _balance.stinger_stats[path]
		var base := _balance.turret_penetration[type] if path == StingerPath.PENETRATION else profile.x
		return base + gain * profile.y
	if type == Type.BULBA:
		if path == BulbaPath.SALVO_SIZE:
			return AsterBulbaKit.PORTS_PER_POD if dual_launch() else _balance.bulba_stock_salvo + mini(level, level_cap(path))
		var profile := _balance.bulba_stats[path]
		return profile.x + gain * profile.y
	if path == Path.STABILITY:
		return (_balance.thresher_stability_gain if type == Type.THRESHER else _balance.stability_gain) * gain
	if type == Type.DRAGONFLY:
		return _balance.dragonfly_stats[path].x + gain * _balance.dragonfly_stats[path].y
	match path:
		Path.RATE:
			return _balance.turret_rate + gain * _balance.rate_gain
		Path.RANGE:
			return _balance.turret_range + gain * _balance.range_gain
		Path.CAPACITY:
			return _balance.turret_capacity + gain * _balance.capacity_gain
	return 0.0
