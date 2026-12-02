class_name AsterTuning
extends RefCounted

signal upgraded(path: int, level: int)
signal visual_rank_changed(path: int, rank: float)

enum Currency { COMBAT, COMMAND }
const MAX_LEVEL := 5

var _balance: AsterBalance
var _levels: Array[int] = []
var _remaining: Array[float] = []
var _pending: Array[int] = []

func configure(balance: AsterBalance, count: int) -> void:
	_balance = balance
	_levels.resize(count)
	_levels.fill(0)
	_remaining.resize(count)
	_remaining.fill(0.0)
	_pending.clear()

func path_count() -> int:
	return _levels.size()

func upgrade_level(path: int) -> int:
	return _levels[path] if path >= 0 and path < path_count() else -1

func upgrade_currency(_path: int) -> Currency:
	return Currency.COMBAT

func stat(_path: int, _preview_level := -1) -> float:
	return 0.0

func level_cap(_path: int) -> int:
	return MAX_LEVEL

func upgrade_price(path: int) -> int:
	var rank := upgrade_level(path)
	return _balance.tuning_prices[rank] if rank >= 0 and rank < level_cap(path) else 0

func upgrade_time(path: int) -> float:
	var rank := upgrade_level(path)
	return maxf(0.01, _balance.tuning_times[rank]) if rank >= 0 and rank < level_cap(path) else 0.0

func remaining(path: int) -> float:
	return _remaining[path] if path >= 0 and path < path_count() else 0.0

func visual_rank(path: int) -> float:
	var level := float(upgrade_level(path))
	if remaining(path) > 0.0:
		level += clampf(1.0 - remaining(path) / upgrade_time(path), 0.0, 1.0)
	return level

static func reveal_piece(piece: Node3D, progress: float) -> void:
	if progress <= 0.0:
		piece.hide()
		return
	piece.show()
	var size := Vector3.ONE * lerpf(0.15, 1.0, smoothstep(0.0, 1.0, progress))
	if piece.scale != size:
		piece.scale = size

func queue_upgrade(path: int) -> bool:
	if upgrade_price(path) <= 0 or remaining(path) > 0.0:
		return false
	_remaining[path] = upgrade_time(path)
	_pending.append(path)
	return true

func advance_upgrades(delta: float) -> void:
	for index in range(_pending.size() - 1, -1, -1):
		var path := _pending[index]
		_remaining[path] = maxf(0.0, _remaining[path] - delta)
		if _remaining[path] <= 0.00001:
			_remaining[path] = 0.0
			_pending.remove_at(index)
			apply_upgrade(path)
		else:
			visual_rank_changed.emit(path, visual_rank(path))

# Used for scenario setup as well as completing paid upgrades.
func apply_upgrade(path: int) -> bool:
	if upgrade_price(path) <= 0 or remaining(path) > 0.0:
		return false
	_levels[path] += 1
	visual_rank_changed.emit(path, float(_levels[path]))
	upgraded.emit(path, _levels[path])
	return true
