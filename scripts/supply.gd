class_name AsterSupply
extends AsterTuning

signal shipment_arrived(kind: int, quantity: int)

# Turret types use the same indices as their ammunition.
enum Ammo { THRESHER, STINGER, DRAGONFLY, BULBA, DREADNOUGHT, RIFLE }
enum Path { CAPACITY, PRICE, DELIVERY, LOADING, AUTOMATION }
const TITLES := ["Т-1 Молотилка", "Т-2 Жало", "Т-3 Стрекоза", "Т-4 Бульба", "Т-5 Дредноут", "Автомат Астер"]
const MILLI_PER_POINT := 1000
const LANDING_UNLOAD_TIME := 1.15
const RETURN_TIME := 4.25

class Shipment:
	var kind: int
	var quantity: int
	var ordered_at: float
	var departure: float
	var arrival: float

var _stock: PackedInt32Array
var _barrage_hold := 0
var _reserved := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _orders: Array[Shipment] = []
var _clock := 0.0
var _next_takeoff := 0.0

func _init(balance: AsterBalance) -> void:
	configure(balance, Path.size())
	_stock = balance.supply_capacity.duplicate()

func upgrade_currency(_path: int) -> Currency:
	return Currency.COMMAND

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
		Path.DELIVERY: return lerpf(_balance.supply_delivery_time, _balance.supply_delivery_min, gain)
		Path.LOADING: return lerpf(_balance.drone_loading_time, _balance.drone_loading_min, gain)
	return 0.0

func stock(kind: int) -> int:
	return _stock[kind] - (_barrage_hold if kind == Ammo.DREADNOUGHT else 0)

func held_barrage() -> int:
	return _barrage_hold

func hold_barrage(quantity: int) -> bool:
	if _barrage_hold > 0 or quantity <= 0 or quantity > stock(Ammo.DREADNOUGHT):
		return false
	_barrage_hold = quantity
	return true

func fire_reserved_shells(quantity: int) -> void:
	var spent := clampi(quantity, 0, _barrage_hold)
	_barrage_hold -= spent
	_stock[Ammo.DREADNOUGHT] -= spent

func release_barrage() -> void:
	_barrage_hold = 0

func reserved(kind: int) -> int:
	return _reserved[kind]

func capacity(kind: int) -> int:
	return roundi(_balance.supply_capacity[kind] * (1.0 + stat(Path.CAPACITY)))

func free_space(kind: int) -> int:
	return maxi(0, capacity(kind) - _stock[kind] - _reserved[kind])

func is_low(kind: int) -> bool:
	return stock(kind) <= capacity(kind) * _balance.low_supply_fraction

func take(kind: int, requested: int) -> int:
	var quantity := clampi(requested, 0, stock(kind))
	_stock[kind] -= quantity
	return quantity

func return_rounds(kind: int, quantity: int) -> void:
	_stock[kind] += clampi(quantity, 0, free_space(kind))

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
	if kind < 0 or kind >= Ammo.size() or quantity <= 0 or quantity > affordable(kind, funds):
		return 0
	_reserved[kind] += quantity
	var bundle := _same_order(kind)
	if bundle != null:
		bundle.quantity += quantity
		return price(kind, quantity)
	var shipment := Shipment.new()
	shipment.kind = kind
	shipment.quantity = quantity
	shipment.ordered_at = _clock
	shipment.departure = maxf(_clock, _next_takeoff)
	shipment.arrival = shipment.departure + stat(Path.DELIVERY)
	_next_takeoff = shipment.arrival + RETURN_TIME
	_orders.append(shipment)
	return price(kind, quantity)

func _same_order(kind: int) -> Shipment:
	for shipment in _orders:
		if shipment.kind == kind and is_equal_approx(shipment.ordered_at, _clock):
			return shipment
	return null

func next_delivery() -> Shipment:
	return _orders.front() if not _orders.is_empty() else null

func booking_delay(kind: int) -> float:
	var bundle := _same_order(kind)
	return time_until(bundle) if bundle != null else maxf(0.0, _next_takeoff - _clock) + stat(Path.DELIVERY)

func next_shipment(kind: int) -> Shipment:
	var first: Shipment
	for shipment in _orders:
		if shipment.kind == kind and (first == null or shipment.arrival < first.arrival):
			first = shipment
	return first

func time_until(shipment: Shipment) -> float:
	return shipment.arrival - _clock

func advance_orders(delta: float) -> void:
	_clock += delta
	while not _orders.is_empty() and time_until(_orders[0]) <= 0.00001:
		var shipment: Shipment = _orders.pop_front()
		_reserved[shipment.kind] -= shipment.quantity
		_stock[shipment.kind] += shipment.quantity
		shipment_arrived.emit(shipment.kind, shipment.quantity)

func automatic_order(funds: int) -> Vector2i:
	if upgrade_level(Path.AUTOMATION) == 0 or funds <= 0 or not _orders.is_empty():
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
