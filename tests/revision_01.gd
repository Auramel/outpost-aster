extends SceneTree

const OUTPOST := preload("res://scenes/outpost.tscn")
const Page = AsterTuningPanel.Page
const Base = AsterTuningPanel.BaseTab
const Drone = AsterTuningPanel.DroneTab
const CMD = AsterCommandPanel.Tab
const Rifle = AsterRifleTuning.Path
const Ammo = AsterSupply.Ammo
const KIND = AsterBug.Kind

var game: Node
var hud: AsterHUD
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred(&"_run")

func _check(condition: bool, label: String) -> void:
	checks += 1
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var profile := args.find("--settings-file")
	if profile < 0 or profile + 1 >= args.size():
		printerr("Pass --settings-file for an isolated profile.")
		quit(2)
		return
	AsterSettings.config_path = args[profile + 1]
	game = OUTPOST.instantiate()
	root.add_child(game)
	current_scene = game
	hud = game.hud
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	await physics_frame
	await _settings()
	game.set_physics_process(false)
	await _terminal_layout()
	_shipment_timeline()
	_orbital_impact()
	_fleet_priorities()
	_rifle()
	_threat()
	await _screens_and_deck()
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("ASTER REVISION checks=%d failures=%d" % [checks, failures])
	quit(failures)

func _settings() -> void:
	game.set_paused(true)
	hud._options.pressed.emit()
	var settings := hud._settings
	_check(hud._pause_card.get_child(0).find_children("*", "Button", true, false).size() == 5 and hud._codex_button.text == "Энциклопедия",
		"pause includes the encyclopedia alongside the four session actions")
	_check(settings.is_visible_in_tree() and settings._pages[0].visible and settings._tabs[0].button_pressed, "pause opens shared graphics tab")
	await process_frame
	var bounds := settings.get_global_rect()
	for index in range(AsterSettingsPanel.TABS.size()):
		settings._tabs[index].pressed.emit()
		await process_frame
		_check(settings.get_global_rect() == bounds and settings._pages[index].visible
			and settings._tabs.filter(func(button: Button) -> bool: return button.button_pressed).size() == 1,
			"settings maintain fixed bounds on tab %d" % index)
	var paused_at: float = game.daylight.elapsed
	await process_frame
	await process_frame
	settings._back.pressed.emit()
	_check(paused and hud._pause_card.visible and game.daylight.elapsed == paused_at, "settings return to the still-paused game")
	hud._restart.pressed.emit()
	_check(hud._confirm.visible and paused, "restart asks for confirmation before replacing the game")
	hud._confirm.hide()
	hud._main_menu.pressed.emit()
	_check(hud._confirm.visible and paused, "main menu asks for confirmation before leaving the game")
	hud._confirm.hide()
	game.set_paused(false)

func _open(page: int) -> void:
	game.set_tuning(false)
	if page == Page.MAP:
		var player: AsterPlayer = game.player
		player.global_position = Vector3(16.64, 16.19, 2.4)
		var direction := player.eye.global_position.direction_to(game.command_lift.room.table.global_position)
		player.rotation.y = atan2(-direction.x, -direction.z)
		player.eye.rotation.x = asin(direction.y)
	else:
		var station: Node3D = game.terminals[page]
		game.player.global_position = Vector3(station.global_position.x, AsterCommandLift.FLOOR_Y + .06, station.global_position.z) + station.global_basis.z * 1.85
	game.set_tuning(true, page)

func _terminal_layout() -> void:
	game.set_test_funds()
	_open(Page.BASE)
	var panel := hud._tuning
	await process_frame
	var bounds: Rect2 = panel.get_child(0).get_global_rect()
	_check(game.tuning_open and panel.base_tab == Base.ECONOMY, "base defaults to economy")
	for tab in AsterTuningPanel.BaseTab.values():
		panel.select_base(tab)
		await process_frame
		_check(panel.get_child(0).get_global_rect() == bounds and panel._base_tabs[tab].button_pressed,
			"base terminal keeps fixed bounds on tab %d" % tab)
	panel.select_base(Base.DRONES)
	panel.select_drone(Drone.ORBITAL)
	_check(panel._cards.filter(func(card: AsterUpgradeCard) -> bool: return card.tuning == game.warehouse.transport).size() == 3
		and panel._fleet_buy == null, "orbital has exactly three upgrades and no machine purchase")
	panel.select_base(Base.ECONOMY)
	panel.select_base(Base.DRONES)
	_check(panel.drone_tab == Drone.RELOAD, "selecting Drones resets its first subtab")
	_open(Page.ARMORY)
	await process_frame
	_check(panel.armory_tab == 0 and panel.get_child(0).get_global_rect() == bounds, "combat and base windows use the same fixed bounds")
	_open(Page.COMMANDER)
	var commander := hud._command_panel
	commander.select_tab(CMD.STATUS)
	commander.select_status(AsterCommandPanel.Status.ORBITAL)
	commander.select_tab(CMD.STOCK)
	commander.select_tab(CMD.STATUS)
	_check(commander.status_tab == AsterCommandPanel.Status.FORTIFICATIONS and not game.purchase_engineer() and not game.purchase_drone(),
		"commander defaults its status subtab and cannot order internal fleets")
	_open(Page.COMMANDER)
	_check(game.commander_open() and commander.current_tab == CMD.STATUS and commander._tabs.size() == 2
		and not commander._map.is_visible_in_tree(), "commander reopens on status with only status and stock tabs")
	_open(Page.MAP)
	_check(game.map_open() and not game.commander_open() and commander._map.is_visible_in_tree()
		and not commander._tabs[CMD.STATUS].is_visible_in_tree(), "the map table opens independently of the commander terminal")
	game.set_tuning(false)

func _shipment_timeline() -> void:
	var warehouse: AsterSupply = game.warehouse
	var start := warehouse.physical_stock(Ammo.THRESHER)
	warehouse.take(Ammo.THRESHER, start)
	var ordered := 95000
	var quote := warehouse.booking_delay(Ammo.THRESHER, ordered)
	game.combat_points = 3500
	var cost := warehouse.price(Ammo.THRESHER, ordered)
	_check(game._order_ammo(Ammo.THRESHER, ordered) and game.combat_points == 3500 - cost, "large order pays for its whole quantity once")
	var flights := warehouse.shipments()
	_check(flights.size() == 2 and flights[0].quantity == 50000 and flights[1].quantity == 45000
		and warehouse.reserved(Ammo.THRESHER) == ordered and is_equal_approx(quote, warehouse.time_until(flights[1])),
		"large order creates bounded flights and quotes the actual last arrival")
	game._tick_supply(.2)
	_hold_ship("inbound")
	game._tick_supply(9.0)
	_check(warehouse.flight_phase() == "Разгрузка", "arrival clocks distinguish unloading")
	_hold_ship("unloading")
	game._tick_supply(.9)
	_check(warehouse.physical_stock(Ammo.THRESHER) == 50000 and warehouse.reserved(Ammo.THRESHER) == 45000
		and warehouse.flight_phase() == "Возврат", "the first flight credits only its delivered part")
	_hold_ship("return and queued shipment")
	game._tick_supply(24.0)
	_check(warehouse.reserved(Ammo.THRESHER) == 0 and warehouse.physical_stock(Ammo.THRESHER) == ordered
		and game.combat_points == 3500 - cost, "the second flight resumes without repricing or losing any stock")
	var load_tuning := warehouse.transport
	var capacity := load_tuning.load_limit(Ammo.THRESHER)
	var transit := load_tuning.stat(AsterOrbitalTuning.Path.FLIGHT)
	_check(load_tuning.apply_upgrade(AsterOrbitalTuning.Path.CAPACITY)
		and load_tuning.load_limit(Ammo.THRESHER) > capacity and load_tuning.stat(AsterOrbitalTuning.Path.FLIGHT) == transit,
		"orbital capacity increases independently of transit and unloading")

func _hold_ship(phase: String) -> void:
	var warehouse: AsterSupply = game.warehouse
	var clock := warehouse._clock
	var funds: int = game.combat_points
	var stock := warehouse.physical_stock(Ammo.THRESHER)
	game.daylight._storm_left = 4.0
	game._tick_supply(18.0)
	_check(not warehouse.fleet_ready and warehouse._clock == clock and warehouse.physical_stock(Ammo.THRESHER) == stock
		and not game._order_ammo(Ammo.THRESHER, 1) and game.combat_points == funds, "storm freezes %s without duplicate debits" % phase)
	game.daylight._storm_left = 0.0

func _orbital_impact() -> void:
	var target: AsterBug = game.assault.spawn_enemy(Vector3(0, .08, 26.0), KIND.GROUND)
	target.set_physics_process(false)
	game.combat_points = game.balance.orbital_price
	_open(Page.COMMANDER)
	_check(not game.purchase_orbital(Vector2(0, 26)) and game.combat_points == game.balance.orbital_price,
		"the commander terminal cannot authorize orbital strikes")
	_open(Page.MAP)
	game.daylight._storm_left = 2.0
	_check(not game.purchase_orbital(Vector2(0, 26)) and game.combat_points == game.balance.orbital_price, "storm blocks starting a new orbital strike")
	game.daylight._storm_left = 0.0
	_check(game.purchase_orbital(Vector2(0, 26)) and game.combat_points == 0, "clear weather accepts the call once")
	game.orbital.tick(.8)
	var left: float = game.orbital.cooldown
	game.daylight._storm_left = 4.0
	game.orbital.tick(8.0)
	_check(target.hp > 0.0 and game.orbital.cooldown == left and game.orbital.point.is_finite(), "paid orbital strike freezes before impact")
	game.daylight._storm_left = 0.0
	game.orbital.tick(4.0)
	_check(target.hp <= 0.0 and not game.orbital.point.is_finite(), "only pre-booked remaining impacts execute after the storm")
	game._tick_supply(0.0)

func _fleet_priorities() -> void:
	var warehouse: AsterSupply = game.warehouse
	warehouse.apply_upgrade(AsterSupply.Path.AUTOMATION)
	game.fleet_tuning.apply_upgrade(0)
	warehouse.take(Ammo.DREADNOUGHT, 90)
	game.combat_points = warehouse.price(Ammo.DREADNOUGHT, 90)
	game._tick_supply(1.0)
	game._tick_fleet(1.0)
	_check(game.combat_points == 0 and warehouse.reserved(Ammo.DREADNOUGHT) == 90
		and game.ammo_fleet.orders.is_empty() and game.engineering.orders.is_empty(),
		"automatic munitions use available points before new machines")
	game.daylight._storm_left = 2.0
	game.combat_points = game.balance.engineer_price + game.balance.drone_price
	game._tick_supply(1.0)
	game._tick_fleet(1.0)
	_check(game.combat_points == 0 and game.ammo_fleet.orders.size() == 1 and game.engineering.orders.size() == 1,
		"ordinary paid fleet production works during the storm")
	var reloader: AsterAmmoDrone = game.ammo_fleet.drones[0]
	reloader.damage(25.0, INF)
	var hp := reloader.hp
	game.ammo_fleet.tick(.2)
	_check(reloader.servicing() and reloader.hp > hp, "the reload drone station repairs parked drones at the configured rate")
	game.ammo_fleet.tick(15.0)
	game.engineering.tick(15.0)
	_check(game.ammo_fleet.drones.size() == 3 and game.engineering.robots.size() == 2 and game.combat_points == 0,
		"both internal factories deliver their reserved machine without charging again")
	game.daylight._storm_left = 0.0
	game._tick_supply(0.0)

func _rifle() -> void:
	var player: AsterPlayer = game.player
	_check(player.reserve_capacity() == 750 and not player.rifle_tuning.apply_upgrade(Rifle.RESERVE), "fixed rifle reserve")
	var stock: int = game.warehouse.stock(Ammo.RIFLE)
	player.respawn(Vector3(0, .09, 7.9))
	_check(player.reserve == 750 and game.warehouse.stock(Ammo.RIFLE) == stock - 750 - player.magazine,
		"respawn fills the fixed reserve from physical rifle stock")

func _threat() -> void:
	var threat: AsterThreat = game.threat
	_check(is_zero_approx(threat.estimate(game)), "threat is 0 without active enemies")
	var at := Vector3(0, .1, 23)
	var ground: Array[AsterBug] = []
	for index in range(10):
		var bug: AsterBug = game.assault.spawn_enemy(at + Vector3.RIGHT * index)
		bug.set_physics_process(false)
		ground.append(bug)
	# A full garrison saturates coverage against ten attackers. Isolate
	# one loaded T-1 and one T-3 to measure the loss of each gun.
	var stock := PackedInt32Array()
	for gun: AsterTurret in game.turrets:
		stock.append(gun.rounds)
		if gun != game.turrets[0] and gun != game.get_node("DRAGONFLY_03").turret:
			gun.rounds = 0
	var weak := threat.estimate(game)
	var turret: AsterTurret = game.turrets[0]
	var rounds := turret.rounds
	turret.rounds = 0
	var empty := threat.estimate(game)
	var wall: AsterStructure = game.walls[2]
	wall.damage(wall.hp, INF)
	var breach := threat.estimate(game)
	_check(weak > 0.0 and empty > weak and breach > empty and breach <= 1.0, "lack of ammo and a breach increase the current ground threat")
	turret.rounds = rounds
	wall.repair(wall.max_hp)
	wall.tick(0.)
	var repaired := threat.estimate(game)
	_check(repaired < breach, "restoring barriers and ammunition reduces the threat")
	var heavy: AsterBug = game.assault.spawn_enemy(at, KIND.SUPER_TANK)
	heavy.set_physics_process(false)
	_check(threat.estimate(game) > repaired, "a live heavily armored Super Tank raises threat")
	for bug in ground + [heavy]:
		bug.damage(bug.hp, Vector3.INF, Vector3.UP, INF)
	for index in range(10):
		var flyer: AsterBug = game.assault.spawn_enemy(at + Vector3.UP * 5 + Vector3.RIGHT * index, KIND.FLYER)
		flyer.set_physics_process(false)
	var before := threat.estimate(game)
	var aa: AsterTurret = game.get_node("DRAGONFLY_03").turret
	aa.rounds = 0
	_check(threat.estimate(game) > before, "flight-aware threat responds to unavailable air defense")
	game.combat_points = game.balance.orbital_price
	game.orbital.cooldown = 0
	var clear := threat.estimate(game)
	game.daylight._storm_left = 4
	_check(threat.estimate(game) > clear, "the storm removes available orbital help from threat calculation")
	game.daylight._storm_left = 0
	for i in stock.size():
		game.turrets[i].rounds = stock[i]
	print("ASTER THREAT ground=%s empty=%s breach=%s restored=%s air=%s" % [weak, empty, breach, repaired, before])

func _screens_and_deck() -> void:
	_open(Page.COMMANDER)
	game.daylight.set_clock(AsterDaylight.LIGHT_NIGHT_LENGTH + 10.0)
	game.daylight._storm_duration = 36.0
	game.daylight._storm_left = 18.0
	game._tick_command_screens(1.0)
	var screens: Array[AsterCommandDisplay] = game._command_screens
	_check(screens.size() == 7 and screens[0]._title.text == "СКЛАД" and screens[4]._ring.value == "НЕДОСТУПНА"
		and screens[4]._ring.fraction == 1.0 and screens[5]._ring.value == "00:18"
		and screens[3]._title.text == "ВРЕМЯ ОБОРОНЫ" and screens[3]._clock.text == AsterUI.defense_time(game.assault.elapsed)
		and screens[6]._title.text == "ДЕНЬ" and screens[6]._ring.value == "01:32"
		and is_equal_approx(screens[6]._ring.fraction, 92.0 / 204.0),
		"seven physical displays use actual stocks, fleet counts and scheduled timers")
	game.set_tuning(false)
	await physics_frame
	# R5 moved the bridge east of the lift. Probe both clear aisles at
	# the same five offsets and tolerance, including the terminal approach.
	for z: float in [.92, 7.36]:
		for x: float in [-3.04, -1.6, 0.0, 1.6, 3.04]:
			var surface := Vector3(AsterCommandLift.CENTER.x + x, AsterCommandLift.FLOOR_Y, z)
			var floor := AsterArt.ray(game.get_world_3d(), surface + Vector3.UP * .45, surface + Vector3.DOWN * .12, AsterArt.SOLID)
			_check(not floor.is_empty() and absf(floor.position.y - surface.y) < .02,
				"the bridge floor matches the lift at %s" % surface)
	var room := game.get_node_or_null("RedCanyonFortress/R5/R5Depot_Room") as MeshInstance3D
	_check(room != null and room.mesh != null and room.is_visible_in_tree() and game.depot._visuals.get("R5Depot_Room") == room,
		"the installed warehouse uses the authored R5 room")
	for key in AsterOutpost.DEPOT_COLLISIONS:
		var shape := game.depot._collisions.get(key) as CollisionShape3D
		_check(shape != null and shape.shape != null and game.supply.is_ancestor_of(shape),
			"the warehouse binds its authored collision %s" % key)
