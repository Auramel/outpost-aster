class_name AsterSupply
extends AsterTuning

signal shipment_arrived(kind: int, quantity: int)

# Turret types use the same indices as their ammunition.
enum Ammo { THRESHER, STINGER, DRAGONFLY, BULBA, DREADNOUGHT, RIFLE, SNIPER, LAUNCHER, LMG, SHOTGUN }
enum Path { CAPACITY, PRICE, AUTOMATION }
const Products := preload("res://scripts/products.gd")
static var TITLES := (Products.TURRETS + Products.WEAPONS.slice(0, Ammo.size() - Ammo.RIFLE)).map(Products.title)
const MILLI_PER_POINT := 1000

class Shipment:
	var kind: int
	var quantity: int
	var ordered_at: float
	var departure: float
	var arrival: float
	var unload_time: float
	var limit: int

var transport: AsterOrbitalTuning
var fleet_ready := true
var interdicted := false

func link_status() -> String:
	if fleet_ready:
		return "Флотилия на связи"
	return "Снабжение прервано · Звездобой" if interdicted else "Флотилия недоступна · буря"

var _stock: PackedInt32Array
# The warehouse is the only owner of the ten stocks. A row is a
# cumulative journal, never a second spendable balance.
enum Flow { OPENING, ARRIVED, RETURNED, PLAYER, CREW, MOUNTS }
var flows: Array[PackedInt64Array] = []
var stock_revision := 0
var _reserved := PackedInt32Array()
var _orders: Array[Shipment] = []
var _clock := 0.0
var _next_takeoff := 0.0
var _returned_at := 0.0

func _init(balance: AsterBalance) -> void:
	configure(balance, Path.size())
	assert(TITLES.size() == Ammo.size() and balance.supply_capacity.size() == Ammo.size()
		and balance.ammo_unit_milli.size() == Ammo.size() and balance.ammo_lots.size() == Ammo.size()
		and balance.orbital_rounds_per_unit.size() == Ammo.size(), "Incomplete ammunition catalog")
	_stock = balance.supply_capacity.duplicate()
	_reset_flows()
	_reserved.resize(Ammo.size())
	_reserved.fill(0)
	transport = AsterOrbitalTuning.new(balance)

func level_cap(path: int) -> int:
	return 1 if path == Path.AUTOMATION else MAX_LEVEL

func upgrade_price(path: int) -> int:
	var level := upgrade_level(path)
	if level < 0 or level >= level_cap(path):
		return 0
	return _balance.auto_supply_price if path == Path.AUTOMATION else _balance.supply_tuning_prices[level]

func upgrade_time(path: int) -> float:
	if path == Path.AUTOMATION and upgrade_level(path) == 0:
		return maxf(0.01, _balance.auto_supply_upgrade_time)
	return super.upgrade_time(path)

func stat(path: int, preview_level := -1) -> float:
	var level := upgrade_level(path) if preview_level < 0 else preview_level
	var gain := _balance.tuning_gain(level)
	match path:
		Path.CAPACITY: return gain * _balance.supply_capacity_gain
		Path.PRICE: return gain * _balance.ammo_discount
	return 0.0

func fill_for_test() -> void:
	_orders.clear()
	_reserved.fill(0)
	_next_takeoff = _clock
	_returned_at = _clock
	for kind in Ammo.size():
		_stock[kind] = capacity(kind)
	_reset_flows()

func _reset_flows() -> void:
	stock_revision += 1
	flows.clear()
	for i in Flow.size():
		var entries := PackedInt64Array()
		entries.resize(Ammo.size())
		flows.append(entries)
	for kind in Ammo.size():
		flows[Flow.OPENING][kind] = _stock[kind]

func accounted(kind: int) -> int:
	return flows[Flow.OPENING][kind] + flows[Flow.ARRIVED][kind] + flows[Flow.RETURNED][kind] \
		- flows[Flow.PLAYER][kind] - flows[Flow.CREW][kind] - flows[Flow.MOUNTS][kind]

func physical_stock(kind: int) -> int:
	return _stock[kind]

func stock(kind: int) -> int:
	return physical_stock(kind)

func fill_fraction() -> float:
	var total := 0.0
	for kind in range(Ammo.size()):
		total += float(physical_stock(kind)) / capacity(kind)
	return clampf(total / Ammo.size(), 0.0, 1.0)

func reserved(kind: int) -> int:
	return _reserved[kind]

func capacity(kind: int) -> int:
	return roundi(_balance.supply_capacity[kind] * (1.0 + stat(Path.CAPACITY)))

func free_space(kind: int) -> int:
	return maxi(0, capacity(kind) - _stock[kind] - _reserved[kind])

func is_low(kind: int) -> bool:
	return stock(kind) <= capacity(kind) * _balance.low_supply_fraction

func take(kind: int, requested: int, crew := false) -> int:
	if kind < 0 or kind >= Ammo.size() or requested <= 0:
		return 0
	var quantity := mini(requested, stock(kind))
	var owner := Flow.MOUNTS if kind < Ammo.RIFLE else (Flow.CREW if crew else Flow.PLAYER)
	if quantity:
		stock_revision += 1
	flows[owner][kind] += quantity
	_stock[kind] -= quantity
	return quantity

func return_rounds(kind: int, quantity: int) -> void:
	var accepted := clampi(quantity, 0, free_space(kind))
	if accepted:
		stock_revision += 1
	flows[Flow.RETURNED][kind] += accepted
	_stock[kind] += accepted

func unit_price(kind: int) -> int:
	return maxi(1, roundi(_balance.ammo_unit_milli[kind] * (1.0 - stat(Path.PRICE))))

func price(kind: int, quantity: int) -> int:
	return mini(AsterBalance.COMMAND_PRICE_CAP, ceili(float(quantity * unit_price(kind)) / MILLI_PER_POINT))

func affordable(kind: int, funds: int) -> int:
	if funds >= AsterBalance.COMMAND_PRICE_CAP:
		return free_space(kind)
	var units := floori(float(maxi(funds, 0) * MILLI_PER_POINT) / unit_price(kind))
	return mini(free_space(kind), units)

func order(kind: int, quantity: int, funds: int) -> int:
	if not fleet_ready or kind < 0 or kind >= Ammo.size() or quantity <= 0 or quantity > affordable(kind, funds):
		return 0
	_reserved[kind] += quantity
	var remaining := quantity
	var bundle := _same_order(kind)
	if bundle != null:
		var carried := mini(remaining, bundle.limit - bundle.quantity)
		bundle.quantity += carried
		remaining -= carried
	while remaining > 0:
		var shipment := Shipment.new()
		shipment.kind = kind
		shipment.limit = transport.load_limit(kind)
		shipment.quantity = mini(remaining, shipment.limit)
		shipment.ordered_at = _clock
		shipment.departure = maxf(_clock, _next_takeoff)
		shipment.unload_time = transport.stat(AsterOrbitalTuning.Path.UNLOAD)
		shipment.arrival = shipment.departure + transport.stat(AsterOrbitalTuning.Path.FLIGHT) + shipment.unload_time
		_next_takeoff = shipment.arrival + _balance.orbital_return_time
		_orders.append(shipment)
		remaining -= shipment.quantity
	return price(kind, quantity)

func _same_order(kind: int) -> Shipment:
	if not _orders.is_empty():
		var final: Shipment = _orders.back()
		if final.kind == kind and is_equal_approx(final.ordered_at, _clock):
			return final
	return null

func shipments() -> Array[Shipment]:
	return _orders

func next_delivery() -> Shipment:
	return _orders.front() if not _orders.is_empty() else null

func booking_delay(kind: int, quantity := 1) -> float:
	var bundle := _same_order(kind)
	var remaining := quantity - (bundle.limit - bundle.quantity if bundle != null else 0)
	if remaining <= 0 and bundle != null:
		return time_until(bundle)
	var flights := maxi(1, ceili(float(remaining) / transport.load_limit(kind)))
	var trip := transport.stat(AsterOrbitalTuning.Path.FLIGHT) + transport.stat(AsterOrbitalTuning.Path.UNLOAD)
	return maxf(0.0, _next_takeoff - _clock) + trip * flights + _balance.orbital_return_time * (flights - 1)

func next_shipment(kind: int) -> Shipment:
	for shipment in _orders:
		if shipment.kind == kind:
			return shipment
	return null

func shipment_in_progress(shipment: Shipment) -> bool:
	return _clock >= shipment.departure and return_left() <= 0.00001

func time_until(shipment: Shipment) -> float:
	return maxf(0.0, shipment.arrival - _clock)

func return_left() -> float:
	return maxf(0.0, _returned_at - _clock)

func flight_phase() -> String:
	if not fleet_ready:
		return "Приостановлен" if next_delivery() != null or return_left() > 0.0 else "Недоступен"
	if return_left() > 0.00001:
		return "Возврат"
	var shipment := next_delivery()
	if shipment == null or _clock < shipment.departure:
		return "Ожидание"
	return "Разгрузка" if time_until(shipment) <= shipment.unload_time else "Доставка"

func advance_orders(delta: float) -> void:
	if not fleet_ready:
		return
	_clock += delta
	while not _orders.is_empty() and _orders[0].arrival <= _clock + 0.00001:
		var shipment: Shipment = _orders.pop_front()
		_reserved[shipment.kind] -= shipment.quantity
		_stock[shipment.kind] += shipment.quantity
		stock_revision += 1
		flows[Flow.ARRIVED][shipment.kind] += shipment.quantity
		_returned_at = shipment.arrival + _balance.orbital_return_time
		shipment_arrived.emit(shipment.kind, shipment.quantity)

func automatic_order(funds: int) -> Vector2i:
	if not fleet_ready or upgrade_level(Path.AUTOMATION) == 0 or funds <= 0 or not _orders.is_empty():
		return Vector2i(-1, 0)
	var choice := Vector2i(-1, 0)
	var lowest_fill := 1.0
	for kind in range(Ammo.size()):
		var quantity := affordable(kind, funds)
		if quantity <= 0:
			continue
		var fill := 1.0 - float(free_space(kind)) / capacity(kind)
		if fill < lowest_fill:
			lowest_fill = fill
			choice = Vector2i(kind, quantity)
	return choice
