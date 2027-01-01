extends RefCounted

# The physical seats face the command, base and armory panels respectively.
const SUPPLY := 12
const BASE := 13
const ARMORY := 14
const Station := AsterEngineeringTuning.Station
const Products := preload("res://scripts/products.gd")

const TURRET_RANK := [
	["Темп огня","Дальность","Боезапас","Стабилизация","Спецбоеприпасы"],
	["Пробитие","Дальность","Боезапас","","Спецбоеприпасы"],
	["Темп огня","Дальность","Боезапас","Стабилизация","Спецбоеприпасы"],
	["Темп залпов","Дальность","Боезапас","Радиус взрыва","Спецбоеприпасы","Размер залпа","Зенитные ракеты"],
	["Перезарядка","Дальность","Радиус взрыва","Боезапас","Спецбоеприпасы"],
]
const SERVICE_AMMO := [0,1,2,3,4,AsterSupply.Ammo.RIFLE,AsterSupply.Ammo.SNIPER,AsterSupply.Ammo.LMG]

# No node references survive a decision. A limit is never a second balance.
var _rows := PackedInt32Array()
var _targets := []
var _paths := PackedInt32Array()
var _previous := 0
var _allowance := 0
var _left := 0.
var spent := 0
var decisions := 0


func tick(game: Node, brain: AsterGarrison, dt: float) -> void:
	var b: AsterBalance = game.balance
	if game.lost or game.paused or b.command_income_percent == 0:
		return
	var balance: int = game.combat_points
	# Keep the fractional hundredths on small rewards and bound the authority
	# by the real balance after purchases by the player and existing programs.
	var gain := maxi(0,balance - _previous)
	_previous = balance
	_allowance = mini(balance*100,_allowance + gain*b.command_income_percent)
	if game.tuning_open or game.recon.active:
		_left = b.command_interval
		return
	_left -= dt
	if _left > 0.:
		return
	_left = b.command_interval
	# Accumulated points above the player's large-purchase reserve are
	# available even after the ordinary income share has been spent.
	var funds := maxi(floori(_allowance * .01),balance-b.command_surplus_reserve)
	funds = mini(balance-b.command_reserve,funds)
	if funds <= 0:
		return
	var slots := 1
	if funds >= b.command_rapid_funds:
		slots = 3
		_left *= .25
	elif funds >= b.command_parallel_funds:
		slots = 2
		_left *= .5
	_gather(game,funds)
	var air: int = game.assault.flyer_count
	var total: int = game.assault.enemies.size()
	if game.assault.native_match:
		total += game.assault.native_match.pending
	for index in brain.command_batch(_rows,funds,maxi(0,total-air),air,slots):
		if game.tuning_open or game.recon.active or game.paused or game.lost:
			break
		if _purchase(game,_targets[index],_paths[index]):
			var cost: int = _previous-game.combat_points
			spent += cost
			decisions += 1
			_allowance = maxi(0,_allowance-cost*100)
			_previous = game.combat_points
	_targets.clear()
	_paths.clear()
	_rows.clear()


func _offer(post: int, target: Variant, path: int, price: int, level: int, value: int, kind := 0, percent := 100) -> void:
	_targets.append(target)
	_paths.append(path)
	_rows.append_array(PackedInt32Array([post,price,level,value,kind,percent]))


func _tuning(post: int, target: AsterTuning, weights: Array, kind := 0, health: Array = []) -> void:
	for path in mini(weights.size(),target.path_count()):
		if not weights[path] or target.remaining(path)>0.:
			continue
		var price := target.upgrade_price(path)
		if price>0:
			_offer(post,target,path,price,target.upgrade_level(path),weights[path],kind,
				100 if health.is_empty() else health[path >> 1])


func _fleet(game: Node, service: Node, limit: int) -> void:
	var count: int = service.population()
	# Leave replenishment to the paid production program once enabled.
	if count<limit and service.orders.is_empty() and not game.fleet_tuning.upgrade_level(0):
		_offer(BASE,service,0,roundi(service.station_tuning.stat(Station.PRICE)),0,
			AsterBalance.COMMAND_PRODUCE,AsterGarrison.COMMAND_FLEET,roundi(100.*count/limit))
	_tuning(BASE,service.station_tuning,AsterBalance.COMMAND_FACTORY)


func _gather(game: Node, funds: int) -> void:
	var b: AsterBalance = game.balance
	var health := [100,100,roundi(100.*game.core.hp/game.core.max_hp),100]
	for wall: AsterStructure in game.walls:
		var group := AsterFortificationTuning.Kind.GATE if wall.is_gate else AsterFortificationTuning.Kind.WALL
		health[group] = mini(health[group],roundi(100.*wall.hp/wall.max_hp))
	for turret: AsterTurret in game.turrets:
		health[AsterFortificationTuning.Kind.TURRET] = mini(health[AsterFortificationTuning.Kind.TURRET],roundi(100.*turret.hp/turret.max_hp))
	_tuning(BASE,game.fortification_tuning,AsterBalance.COMMAND_DURABILITY,AsterGarrison.COMMAND_WEAR,health)
	_tuning(BASE,game.economy_tuning,AsterBalance.COMMAND_ECONOMY)
	for gun: AsterTurretTuning in game.turret_tunings:
		var demand := AsterGarrison.COMMAND_AIR if gun.type == AsterTurretTuning.Type.DRAGONFLY else AsterGarrison.COMMAND_GROUND
		_tuning(ARMORY,gun,AsterBalance.COMMAND_DEFENSE[gun.type],demand)
	_fleet(game,game.engineering,b.engineer_limit)
	_fleet(game,game.ammo_fleet,b.drone_limit)
	_tuning(BASE,game.drone_tuning,AsterBalance.COMMAND_DRONE)
	_tuning(BASE,game.engineering.robot_tuning,AsterBalance.COMMAND_ENGINEER)
	var store: AsterSupply = game.warehouse
	_tuning(SUPPLY,store.transport,AsterBalance.COMMAND_DELIVERY)
	_tuning(SUPPLY,store,AsterBalance.COMMAND_DEPOT)
	# Officers only dispatch one critical load at a time. They never turn
	# on a recurring spending program or duplicate a flight already booked.
	if not store.fleet_ready or store.next_delivery() or store.upgrade_level(AsterSupply.Path.AUTOMATION):
		return
	for kind in SERVICE_AMMO:
		var fraction := float(store.stock(kind))/store.capacity(kind)
		if fraction > b.command_stock_trigger:
			continue
		var rounds := mini(store.affordable(kind,funds),store.transport.load_limit(kind))
		if rounds>=b.ammo_lots[kind].x:
			_offer(SUPPLY,kind,rounds,store.price(kind,rounds),0,AsterBalance.COMMAND_REPLENISH,AsterGarrison.COMMAND_STOCK,roundi(fraction*100.))


func _purchase(game: Node, target: Variant, path: int) -> bool:
	var before: int = game.combat_points
	var label: String
	if target is AsterTuning:
		var armory := target is AsterTurretTuning
		if not game._pay_upgrade(target,armory,path):
			return false
		if armory:
			label = "%s · %s" % [Products.code(Products.TURRETS[target.type]),TURRET_RANK[target.type][path]]
		elif target is AsterFortificationTuning:
			label = "%s · %s" % [["Стены","Ворота","Бункер","Турели"][path >> 1],AsterFortificationTuning.FIELDS[path%2]]
		elif target is AsterEconomyTuning:
			label = ["Боевая экономика","Премия за уничтожение"][path]
		elif target is AsterSupply:
			label = ["Вместимость склада","Цена боеприпасов"][path]
		elif target is AsterOrbitalTuning:
			label = ["Грузоподъёмность","Срок доставки","Выгрузка"][path]
		else:
			label = "КСМ" if target in [game.engineering.robot_tuning,game.engineering.station_tuning] else "Дроны"
		label += " · ур. %d" % (target.upgrade_level(path)+1)
	elif target is int:
		return game._order_ammo(target,path,false,true)
	else:
		if not game._queue_robot(target):
			return false
		label = "Сборка КСМ" if target==game.engineering else "Сборка дрона"
	game.notify("КП · %s · −%d" % [label,before-game.combat_points])
	return true
