extends SceneTree

const OUTPOST := preload("res://scenes/outpost.tscn")
const Page = AsterTuningPanel.Page
const Kind = AsterPlayer.Kind

var game: Node
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		printerr("Run with -- --automated")
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-full-base-%d.cfg" % OS.get_process_id())
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file") + 1]

	await _start()
	await _check_shortcuts()
	await _prepare_orders()
	await _maximize(12_347, Kind.SNIPER)
	var installed := _units()
	await _maximize(12_347, Kind.SNIPER)
	_check(_units() == installed, "second press preserves the installed guns and both fleets")
	game.defeat("F6")
	game.core.damage(100.0)
	var damaged: float = game.core.hp
	await _press(KEY_F6)
	_check(game.lost and game.core.hp == damaged, "no repairs after defeat")
	current_scene = null
	game.free()

	await _start()
	await _maximize(0, Kind.RIFLE, true)
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER FULL BASE checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

func _start() -> void:
	game = OUTPOST.instantiate()
	root.add_child(game)
	current_scene = game
	# Keep income, waves and routine logistics from changing the measured balances.
	game.player.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.set_physics_process(false)
	await physics_frame
	_check(game.turrets.size() == 28 and game.dreadnoughts.size() == 2, "starting defenses")

func _press(code: Key, echo := false) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		event.echo = down and echo
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	# Foundations, construction targets and depot collisions use deferred updates.
	await process_frame
	await process_frame

func _check_shortcuts() -> void:
	await _press(KEY_F5)
	_check(game.combat_points == 500_000 and game.turret_tuning.upgrade_level(0) == 0, "F5 only supplies funds")
	await _press(KEY_F6, true)
	_check(game.turret_tuning.upgrade_level(0) == 0, "held F6 ignored")
	game.set_paused(true)
	await _press(KEY_F6)
	_check(game.paused and game.turret_tuning.upgrade_level(0) == 0, "F6 ignored in pause menu")
	game.set_paused(false)

	var station: Node3D = game.terminals[Page.BASE]
	var player: AsterPlayer = game.player
	player.global_position = Vector3(station.global_position.x, AsterCommandLift.FLOOR_Y + .06, station.global_position.z) + station.global_basis.z * 1.85
	var direction := player.eye.global_position.direction_to(station.to_global(Vector3(0, 1.05, .32)))
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(direction.y)
	game.set_tuning(true, Page.BASE)
	await _press(KEY_F6)
	_check(game.tuning_open and game.turret_tuning.upgrade_level(0) == 0, "F6 ignored in terminal")
	game.set_tuning(false)
	player.global_position = game.SPAWN
	player.alive = false
	await _press(KEY_F6)
	_check(game.turret_tuning.upgrade_level(0) == 0, "F6 ignored before respawn")
	player.alive = true

func _prepare_orders() -> void:
	game.player.weapons.issue(Kind.SNIPER)
	game.player.magazine = 0
	game.player.emplacements[0].rounds = 10
	game.player.emplacements[0].reserve = 6
	game.player.hp -= 10.0
	game.ammo_fleet.drones[0].damage(5.0, INF)
	game.engineering.robots[0].damage(5.0, INF)
	game.get_node("THRESHER_01").wall.damage(1e8)
	game.core.damage(100.0)
	var site: AsterTurretSite = game.get_node("STINGER_01")
	site.turret.damage(25., INF)
	_check(site.turret.hp < site.turret.max_hp and not site.can_order(), "damaged emplacement")
	_check(game._queue_robot(game.ammo_fleet) and game._queue_robot(game.engineering), "both factories in production")
	game.warehouse.take(0, 100)
	_check(game._order_ammo(0, 50) and game.warehouse.reserved(0) == 50, "inbound order")
	game.warehouse.advance_orders(.5)
	game.cargo_drops.tick(.5)
	_check(game.cargo_drops._courier.visible, "delivery already airborne")
	_check(game.player.weapons.enhance(Kind.RIFLE)
		and game.warehouse.queue_upgrade(AsterSupply.Path.CAPACITY)
		and game.turret_tuning.queue_upgrade(AsterTurretTuning.Path.SPECIAL_AMMO), "partial upgrades")
	for tuning: AsterTuning in game._tunings:
		tuning.advance_upgrades(.1)
	await physics_frame
	_check(game.get_node("THRESHER_01").turret.rebuilding and not game.get_node("THRESHER_01").turret.visible, "destroyed foundation")

func _units() -> Array:
	return game.turrets + game.dreadnoughts + game.ammo_fleet.drones + game.engineering.robots

func _maximize(points: int, primary: int, occupy_breach := false) -> void:
	var wall: AsterStructure = game.get_node("THRESHER_01").wall
	var empty: AsterTurretSite = game.get_node("THRESHER_09")
	var occupant: Node3D
	if occupy_breach:
		empty.wall.damage(empty.wall.max_hp, INF)
		occupant = Node3D.new()
		game.add_child(occupant)
		occupant.add_to_group(&"wall_occupants")
		occupant.global_position = empty.wall.to_global(Vector3(0, .1, AsterStructure.WALL_CENTER))
		wall.damage(wall.max_hp, INF)
		game.player.global_position = wall.to_global(Vector3(0, .1, AsterStructure.WALL_CENTER))
		await physics_frame
		_check(not wall._volume_clear(), "player is inside the breach")
	game.combat_points = points
	await _press(KEY_F6)
	_check(game.combat_points == points, "F6 preserves BO %s" % points)
	if occupy_breach:
		var installed := _units()
		await _press(KEY_F6)
		_check(_units() == installed and not empty.wall.blocking and empty.turret.rebuilding, "second press waits for a clear foundation")
		_check(not wall.blocking and wall._solid.collision_layer == 0, "wall waits until player leaves")
		occupant.free()
		game.player.global_position = game.SPAWN
		game.set_physics_process(true)
		for frame in 4:
			await physics_frame
		game.set_physics_process(false)
		_check(wall.blocking and game.get_node("THRESHER_01").turret.visible and not empty.turret.rebuilding, "breach recovers without another key press")
	_check(game.active_sites.is_empty() and game.turrets.size() == 28 and game.dreadnoughts.size() == 2, "all 30 positions installed")
	_check_upgrades()
	_check_fortress()
	_check_supply()
	var player: AsterPlayer = game.player
	_check(player.hp == player.max_hp and player.max_hp == 100. and game.balance.player_armor == 6., "F6 restores fixed operator health and keeps armour")
	_check(player.weapons.grenades.count(AsterPlayer.Catalog.GRENADE_LIMIT) == 2, "both grenade pouches full")
	for id in Kind.KNIFE:
		if id == primary:
			continue
		var tuning: AsterTuning = player.weapons.tunings[id]
		var rounds := tuning.stat(AsterRifleTuning.Path.MAGAZINE) + tuning.stat(AsterRifleTuning.Path.RESERVE)
		_check(player.weapons._stored[id] == rounds, "stowed ammunition %d" % id)
	_check(player.weapons.primary == primary and player.magazine == player.magazine_capacity()
		and player.reserve == player.reserve_capacity(), "issued weapon preserved and refilled")
	_check(not game.recon.active and not game.orbital.point.is_finite() and game.support.active.is_empty() and game.support.pending.is_empty(), "no tactical abilities triggered")
	game._tick_supply(.6)
	game._tick_fleet(.6)
	_check(game.combat_points == points, "no deferred purchases")

func _check_upgrades() -> void:
	# List the catalogs independently of the game's queue scheduler.
	var tunings: Array = [game.player.repair_tuning, game.economy_tuning,
		game.warehouse, game.warehouse.transport, game.ammo_fleet.station_tuning, game.fleet_tuning,
		game.engineering.robot_tuning, game.engineering.station_tuning, game.fortification_tuning, game.drone_tuning]
	for type in AsterTurretTuning.Type.size():
		tunings.append(game.turret_tunings[type])
	_check(tunings.size() == game._tunings.size() and tunings.all(func(t: AsterTuning) -> bool: return t in game._tunings),
		"only the active upgrade catalogs are scheduled")
	for id in Kind.KNIFE:
		_check(game.player.weapons.has_ammo_upgrade(id) and game.player.weapons.tunings[id] not in game._tunings,
			"free ammunition upgrade %d" % id)
	for tuning: AsterTuning in tunings:
		for path in tuning.path_count():
			var cap := tuning.level_cap(path)
			_check(tuning.upgrade_level(path) == cap and tuning.visual_rank(path) == float(cap)
				and tuning.remaining(path) == 0.0 and tuning._pending.is_empty(),
				"%s path %d at cap %d" % [tuning.get_script().resource_path, path, cap])

func _check_fortress() -> void:
	for structure: AsterStructure in game.walls + [game.core]:
		_check(structure.blocking and not structure.restoring and structure.hp == structure.max_hp
			and structure._body_visual.visible and not structure._rubble.visible, structure.name + " intact")
		for box: CollisionObject3D in (structure._gate_leaves if structure.is_gate else [structure._solid]):
			_check(box.collision_layer == AsterArt.SOLID, structure.name + " solid")
	for site: AsterTurretSite in game.turret_sites:
		_check(not site.building and not site.can_order() and not site._frame and not site._target_box, site.name + " clear of construction")
		if site.type == AsterTurretTuning.Type.DREADNOUGHT:
			_check(site.dreadnought in game.dreadnoughts and site.dreadnought.is_visible_in_tree()
				and site.get_node("ServicePoint").collision_layer == 0, site.name + " mounted")
		else:
			var gun := site.turret
			_check(gun in game.turrets and gun.hp == gun.max_hp and not gun.rebuilding and gun.has_box
				and gun._complete.is_visible_in_tree() and not gun._wreck.visible
				and gun._target_box.collision_layer == AsterArt.TARGET, site.name + " operational")
	for gun in game.turrets:
		if gun.tuning.type == AsterTurretTuning.Type.BULBA:
			_check(gun.air_pod and gun.air_pod.rounds == 18 and gun.ground_rounds() == 18, gun.name + " both pods at maximum")
	for gun in game.turrets + game.dreadnoughts + game.player.emplacements:
		_check(gun.rounds == gun.capacity() and gun.reload_left == 0.0, gun.name + " fully loaded")
	for gun in game.player.emplacements:
		_check(gun.reserve == 10000 and gun.rounds == 1000 and gun.belt.visible, gun.name + " full reserve")

func _check_supply() -> void:
	var warehouse: AsterSupply = game.warehouse
	_check(warehouse.shipments().is_empty() and not game.cargo_drops._courier.visible
		and not game.cargo_drops._crate.visible and not game.cargo_drops.audio_in_flight, "inbound orders completed")
	for kind in AsterSupply.Ammo.size():
		_check(warehouse.stock(kind) == warehouse.capacity(kind) and warehouse.reserved(kind) == 0, "full stock %d" % kind)
	for mesh: Node3D in game.depot._visuals.values():
		_check(mesh.visible, mesh.name + " installed")
	for shape: CollisionShape3D in game.depot._collisions.values():
		_check(not shape.disabled, shape.name + " enabled")
	_check(game.ammo_fleet.drones.size() == game.balance.drone_limit
		and game.engineering.robots.size() == game.balance.engineer_limit, "full fleets")
	for units in [game.engineering.robots, game.ammo_fleet.drones]:
		var spots := {}
		for unit in units:
			_check(not spots.has(unit.parking_slot) and unit.hp == unit.max_hp and unit.is_visible_in_tree(), unit.name + " ready")
			spots[unit.parking_slot] = true
	for fleet in [game.engineering, game.ammo_fleet]:
		_check(fleet.orders.is_empty() and fleet.production_left == 0.0 and not fleet._assembly.visible, "factory idle")

func _check(passed: bool, label: String) -> void:
	checks += 1
	if not passed:
		printerr("FAIL ", label)
		failures += 1
