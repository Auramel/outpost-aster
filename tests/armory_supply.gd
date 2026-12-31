extends SceneTree

const OUTPOST := preload("res://scenes/outpost.tscn")
const Catalog = preload("res://scripts/weapon_tuning.gd")
const Ammo = AsterSupply.Ammo
const Path = AsterSupply.Path
const NEW := [Ammo.SNIPER, Ammo.LAUNCHER, Ammo.LMG, Ammo.SHOTGUN]

var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-stock-%d.cfg" % OS.get_process_id())
	var game: Node = OUTPOST.instantiate()
	_catalog(game.balance)
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.player.set_physics_process(false)
	game.assault.set_physics_process(false)
	await physics_frame
	await _orders(game)
	await _issue(game)
	current_scene = null
	game.free()
	# Allow the audio server to release the last sounds from the delivery.
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER ARMORY SUPPLY checks=", checks, " failures=", failures)
	quit(int(failures > 0))

func _catalog(balance: AsterBalance) -> void:
	_check(Ammo.size() == 10 and Ammo.RIFLE == 5 and AsterSupply.TITLES.size() == Ammo.size(),
		"five turret and five personal calibers")
	var lots := [Vector4i(4, 18, 36, 180), Vector4i(12, 24, 48, 240),
		Vector4i(7, 35, 70, 350), Vector4i(4, 18, 36, 180)]
	for i in NEW.size():
		var kind: int = NEW[i]
		var warehouse := AsterSupply.new(balance)
		var total := warehouse.capacity(kind)
		var carrier := warehouse.transport
		var limit := carrier.load_limit(kind)
		var price := warehouse.unit_price(kind)
		for j in 4:
			_check(warehouse.price(kind, balance.ammo_lots[kind][j]) == lots[i][j], "lot %d/%d" % [kind, j])
		_check(warehouse.take(kind, total + 1) == total and warehouse.is_low(kind)
			and is_equal_approx(warehouse.fill_fraction(), 0.9), "independent stock %d" % kind)
		warehouse.apply_upgrade(Path.AUTOMATION)
		_check(warehouse.automatic_order(5000) == Vector2i(kind, total), "lowest fill %d" % kind)
		var cost := warehouse.price(kind, total)
		_check(warehouse.order(kind, total, cost - 1) == 0 and warehouse.reserved(kind) == 0,
			"insufficient funds %d" % kind)
		var eta := warehouse.booking_delay(kind, total)
		_check(warehouse.order(kind, total, cost) == cost and warehouse.reserved(kind) == total
			and warehouse.stock(kind) == 0 and warehouse.automatic_order(5000).y == 0,
			"reservations block duplicate purchases %d" % kind)
		var count := ceili(float(total) / limit)
		_check(warehouse.shipments().size() == count and warehouse.next_delivery().quantity == mini(limit, total)
			and carrier.cargo_units(kind, limit) == carrier.stat(AsterOrbitalTuning.Path.CAPACITY),
			"split into correct orbital loads %d" % kind)
		warehouse.fleet_ready = false
		warehouse.advance_orders(eta)
		_check(warehouse.stock(kind) == 0 and warehouse.reserved(kind) == total, "storm pause %d" % kind)
		warehouse.fleet_ready = true
		warehouse.advance_orders(eta)
		_check(warehouse.shipments().is_empty() and warehouse.reserved(kind) == 0
			and warehouse.stock(kind) == total, "unload exact quantity %d" % kind)
		for rank in AsterTuning.MAX_LEVEL:
			warehouse.apply_upgrade(Path.CAPACITY)
			warehouse.apply_upgrade(Path.PRICE)
			carrier.apply_upgrade(AsterOrbitalTuning.Path.CAPACITY)
		_check(warehouse.capacity(kind) == total * 2 and warehouse.stock(kind) == total
			and warehouse.unit_price(kind) == roundi(price * 0.6) and carrier.load_limit(kind) == 2 * limit,
			"warehouse and courier upgrades %d" % kind)

func _orders(game: Node) -> void:
	var warehouse: AsterSupply = game.warehouse
	var commander: AsterCommandPanel = game.hud._command_panel
	var panel := commander._stock
	const PAGE := AsterTuningPanel.Page.COMMANDER
	var station: Node3D = game.terminals[PAGE]
	game.player.global_position = Vector3(station.global_position.x, AsterCommandLift.FLOOR_Y + .06,
		station.global_position.z) + station.global_basis.z * 1.85
	game.set_test_funds()
	game.set_tuning(true, PAGE)
	commander.select_tab(AsterCommandPanel.Tab.STOCK)
	_check(panel._type.item_count == Ammo.size() and panel._inventory._rows.size() == Ammo.size(),
		"stock and order selector list every caliber")
	if panel._inventory._rows.size() != Ammo.size():
		return
	var initial := warehouse._stock.duplicate()
	for kind in Ammo.values():
		var lot: int = game.balance.ammo_lots[kind].x
		warehouse.take(kind, lot)
		panel._type.item_selected.emit(kind)
		_check(panel._type.get_item_text(kind) == AsterSupply.TITLES[kind] and panel._quantity.value == lot
			and not panel._buy.disabled, "order selector %d" % kind)
		var points: int = game.combat_points
		panel._buy.pressed.emit()
		_check(game.combat_points == points - warehouse.price(kind, lot) and warehouse.reserved(kind) == lot
			and warehouse.stock(kind) == initial[kind] - lot, "manual order %d" % kind)
	_check(AsterSupplyPanel.delivery_rows(warehouse).size() == Ammo.size(), "ten separate shipments")
	game.daylight._storm_left = 3.0
	game._tick_supply(1.0)
	panel.refresh()
	for resolution in [Vector2i(1920, 1080), Vector2i(3440, 1440)]:
		root.content_scale_size = resolution
		root.size = resolution
		for frame in 4:
			await process_frame
		_check(commander.size.is_equal_approx(Vector2(resolution)), "actual viewport %s" % resolution)
		_check(commander._stock_page.get_global_rect().encloses(panel._buy.get_global_rect())
			and commander._stock_page.get_global_rect().encloses(panel._inventory.get_global_rect()),
			"all inventory rows and order button fit at %s" % resolution)
		for table in [panel._inventory, panel._deliveries]:
			for row: HBoxContainer in table._rows:
				for cell: Label in row.get_children():
					var width := cell.get_theme_font(&"font").get_string_size(cell.text,
						HORIZONTAL_ALIGNMENT_LEFT, -1, cell.get_theme_font_size(&"font_size")).x
					_check(width <= cell.size.x + 1, "truncated %s at %s" % [cell.text, resolution])
	game.daylight._storm_left = 0.0
	for kind in Ammo.values():
		var shipment := warehouse.next_delivery()
		if shipment == null:
			_check(false, "missing shipment %d" % kind)
			return
		game._tick_supply(warehouse.time_until(shipment) - shipment.unload_time * 0.5)
		game.cargo_drops.tick(0.0)
		_check(shipment.kind == kind and game.cargo_drops._crate.visible and game.cargo_drops._touchdown
			and warehouse.stock(kind) < initial[kind], "physical cargo %d" % kind)
		game._tick_supply(warehouse.time_until(shipment))
		_check(warehouse.stock(kind) == initial[kind] and not game.cargo_drops._crate.visible,
			"unloading completed %d" % kind)
	_check(warehouse._stock == initial and warehouse.shipments().is_empty(), "all stock restored")

func _issue(game: Node3D) -> void:
	var player: AsterPlayer = game.player
	var warehouse: AsterSupply = game.warehouse
	game.set_tuning(false)
	player.set_physics_process(true)
	for weapon in range(Catalog.Kind.SNIPER, Catalog.Kind.KNIFE):
		var kind: int = NEW[weapon - Catalog.Kind.SNIPER]
		player.weapons.issue(weapon)
		var total := warehouse.capacity(kind)
		var capacity := player.reserve_capacity()
		_check(Catalog.caliber(weapon) == kind and total == game.balance.supply_capacity[kind] and capacity == [50, 20, 2500, 70][weapon - 1]
			and warehouse.stock(kind) == total - player.magazine - capacity,
			"armory issue draws the matching caliber %d" % kind)
		var expected := warehouse._stock.duplicate()
		player.reserve -= 3
		player.magazine -= 1
		var loaded := player.magazine
		player.global_position = game.to_global(Vector3(1.56, 7.11, -5.0))
		await physics_frame
		await physics_frame
		_check(player.reserve == capacity - 3 and warehouse._stock == expected,
			"no refill outside the depot %d" % kind)
		player.global_position = game.to_global(Vector3(1.56, 7.11, -8.0))
		await physics_frame
		await physics_frame
		expected[kind] -= 3
		_check(player.reserve == capacity and player.magazine == loaded and warehouse._stock == expected,
			"depot tops up only the selected reserve %d" % kind)
		warehouse.take(kind, warehouse.stock(kind) - 1)
		player.reserve -= 3
		await physics_frame
		await physics_frame
		expected[kind] = 0
		_check(player.reserve == capacity - 2 and player.magazine == loaded and warehouse._stock == expected,
			"partial issue cannot overdraw %d" % kind)
