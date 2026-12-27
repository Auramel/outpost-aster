extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")
const Page = AsterTuningPanel.Page
const Kind = AsterBug.Kind

var game: Node
var player: AsterPlayer
var captures := ""
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, label: String) -> void:
	checks += 1
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _frames(count: int) -> void:
	for frame in count:
		await physics_frame

func _capture(label: String) -> void:
	if captures.is_empty():
		return
	for frame in 5:
		await RenderingServer.frame_post_draw
	var result := root.get_texture().get_image().save_png(captures.path_join(label + ".png"))
	_check(result == OK, "saved " + label)

func _press(action: StringName) -> void:
	Input.action_press(action)
	await _frames(6)
	Input.action_release(action)
	await _frames(4)

func _look(at: Vector3, target: Vector3) -> void:
	player.global_position = at
	player.velocity = Vector3.ZERO
	var direction := player.eye.global_position.direction_to(target)
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(direction.y)
	await _frames(10)

func _spawn(at: Vector3, kind: AsterBug.Kind) -> AsterBug:
	var enemy: AsterBug = game.assault.spawn_enemy(at, kind)
	enemy.set_physics_process(false)
	return enemy

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var output := args.find("--capture-dir")
	if output >= 0 and DisplayServer.get_name() != "headless":
		captures = args[output + 1]
		DirAccess.make_dir_recursive_absolute(captures)
		AsterSettings.config_path = captures.path_join("settings.cfg")
		var wide := "--ultrawide" in args
		var resolution := Vector2i(3440, 1440) if wide else Vector2i(1920, 1080)
		await create_timer(.65).timeout
		await AsterDisplay.apply(root, AsterDisplay.Mode.BORDERLESS if wide else AsterDisplay.Mode.WINDOWED, resolution)
		await create_timer(.35).timeout
		_check(root.size == resolution, "live viewport %s" % root.size)
	game = GAME.instantiate()
	var stress := "--stress" in args
	if stress:
		game.balance = game.balance.duplicate()
		game.balance.active_limit = AsterBalance.MAX_GROUND_CAP
		game.balance.initial_turrets = PackedInt32Array([10, 4, 4, 4])
	root.add_child(game)
	current_scene = game
	player = game.player
	game.assault.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	for turret: AsterTurret in game.turrets:
		turret.rounds = 0
	game.daylight.set_clock(72.0)
	await _frames(10)
	if stress:
		await _full_roster()
	else:
		await _equipment()
		await _table()
		await _night()
	print("ASTER FIELD checks=%d failures=%d" % [checks, failures])
	current_scene = null
	game.free()
	# Give the mixer time to release the death and last-hit voices at fixed FPS.
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	quit(int(failures != 0))

func _full_roster() -> void:
	var director: AsterAssault = game.assault
	for site: AsterTurretSite in game.turret_sites:
		if site.type == AsterTurretTuning.Type.DREADNOUGHT:
			site.begin()
			site.repair(game.balance.construction_work[site.type])
			site.dreadnought.cooldown = 500.0
	var ground := [Kind.GROUND, Kind.TANK, Kind.SHOOTER, Kind.RAM, Kind.CATAPULT, Kind.SUPER_TANK]
	var air := [Kind.FLYER, Kind.KAMIKAZE, Kind.TRANSPORTER]
	for index in director.ground_cap():
		_spawn(Vector3((index % 20 - 10) * 2.4, .02, 30 + floori(index / 20.0) * 4.0), ground[index % ground.size()])
	for index in director.flyer_cap():
		_spawn(Vector3((index % 10 - 5) * 4.0, 15, 25 + floori(index / 10.0) * 4), air[index % air.size()])
	_check(director.enemies.size() == 180 and game.turrets.size() == 22 and game.dreadnoughts.size() == 2, "full roster and every turret installed")
	var room: AsterCommandRoom = game.command_lift.room
	await _look(Vector3(16.64, 16.20, 2.4), room.table.global_position)
	var count := room.plotter.contacts.size()
	_check(count > 0 and count == room._signals.visible_instance_count and count == game.command_contacts().size(), "all detected contacts have table markers")
	await _capture("full-table")
	await _press(&"interact")
	_check(game.map_open() and game.hud._command_panel._map.contacts == room.plotter.contacts, "the table and expanded map share the full roster")
	game.set_tuning(false)
	await _press(&"thermal")
	_check(director.enemies.all(func(bug: AsterBug) -> bool: return bug._thermal), "all nine species receive thermal signatures")
	await _press(&"thermal")
	_check(director.enemies.all(func(bug: AsterBug) -> bool: return not bug._thermal), "thermal reset covers the full roster")
	for bug in director.enemies:
		bug.global_position.z += 300.0
	await _frames(10)
	_check(room.plotter.contacts.is_empty() and room._signals.visible_instance_count == 0, "no stale markers after the swarm leaves detection")

func _equipment() -> void:
	var input: InputEventKey = InputMap.action_get_events(&"thermal")[0]
	await _press(&"thermal")
	_check(input.physical_keycode == KEY_N and player.thermal_enabled and game.combat_points == 0, "N works from spawn without spending points")
	await _press(&"thermal")
	await _press(&"flashlight")
	_check(not player.thermal_enabled and player.flashlight.visible, "helmet light works independently at spawn")
	await _press(&"flashlight")
	var armory: Node3D = game.terminals[Page.ARMORY]
	var at := armory.global_position + armory.global_basis.z * 1.85
	at.y = AsterCommandLift.FLOOR_Y + .06
	await _look(at, player.interaction.anchor(armory))
	await _press(&"interact")
	var panel: AsterTuningPanel = game.hud._tuning
	panel.select_armory(AsterTuningPanel.REPAIR_TAB)
	var tuning := player.repair_tuning
	var path := AsterRepairTuning.Path.AREA
	var card := panel.card_for(tuning, path)
	var price := tuning.upgrade_price(path)
	var installation := tuning.upgrade_time(path)
	game.combat_points = price - 1
	_check(card != null and not game.purchase_tuning(tuning, path), "the repair module checks funds")
	game.combat_points += 1
	panel.refresh()
	await _frames(8)
	_check(panel._cards.size() == 3 and panel._page_body.size.y <= panel._scroll.size.y
		and panel._cards.all(func(item: AsterUpgradeCard) -> bool: return item.tuning == tuning), "only repair cards on the final tab")
	await _capture("equipment")
	card.button.pressed.emit()
	_check(tuning.remaining(path) > 0.0 and game.combat_points == 1, "repair module purchase starts installation")
	game.set_tuning(false)
	await _press(&"thermal")
	_check(player.thermal_enabled and player.max_hp == 100, "repair upgrades do not affect thermal or operator health")
	await _press(&"thermal")
	tuning.advance_upgrades(installation)
	game.combat_points = price
	game.set_tuning(true)
	panel.select_armory(AsterTuningPanel.REPAIR_TAB)
	_check(tuning.upgrade_level(path) == 1 and not game.purchase_tuning(tuning, path), "one module cannot be bought twice")
	game.set_tuning(false)
	game.hud._update_feed(AsterHUD.NOTICE_TIME + 1.0)

func _table() -> void:
	var room: AsterCommandRoom = game.command_lift.room
	_check(not player.interaction.can_reach(room.table) or player.interaction.usable != room.table, "armory retains its own interaction")
	var first := _spawn(Vector3(-15.86, .06, 43), Kind.GROUND)
	var hidden := _spawn(Vector3(90, .06, 190), Kind.GROUND)
	_spawn(Vector3(2, 14, 40), Kind.FLYER)
	_spawn(Vector3(-20, .06, 36), Kind.TANK)
	_spawn(Vector3(13, .06, 34), Kind.RAM)
	for index in 5:
		_spawn(Vector3(4 + index * 2.8, .06, 39 + index), Kind.GROUND)
	await _look(Vector3(16.64, 16.20, 2.4), room.table.global_position)
	_check(not game.tuning_open and first in room.plotter.contacts and hidden not in room.plotter.contacts, "detection on the table before any opening")
	_check(player.interaction.usable == room.table and player.interaction.action_hint().contains("карта"), "table has its own E hint")
	await _capture("table")
	var before := first.global_position
	first.global_position = hidden.global_position
	hidden.global_position = before + Vector3.RIGHT * 7.0
	await _frames(10)
	_check(not game.tuning_open and first not in room.plotter.contacts and hidden in room.plotter.contacts, "contacts change with the map closed")
	await _capture("table-moved")
	await _press(&"interact")
	var panel: AsterCommandPanel = game.hud._command_panel
	_check(game.map_open() and hidden in panel._map.contacts and not panel._tabs[0].is_visible_in_tree(), "E expands the same picture without terminal tabs")
	await _capture("expanded")
	game.set_tuning(false)
	await _look(Vector3(18.9, 16.20, 4.616), room.table.global_position)
	await _press(&"interact")
	_check(game.map_open(), "table opens from the side")
	game.set_tuning(false)
	await _look(Vector3(16.64, 16.20, 6.85), room.table.global_position)
	await _press(&"interact")
	_check(game.map_open(), "facing the table from the consoles selects the table")
	game.set_tuning(false)
	var commander: Node3D = game.terminals[Page.COMMANDER]
	await _look(Vector3(16.64, 16.20, 6.85), player.interaction.anchor(commander))
	await _capture("commander")
	await _press(&"interact")
	_check(game.commander_open() and panel._status_page.visible and not panel._map_page.visible, "turning around opens status instead")
	await _capture("status")
	game.set_tuning(false)

func _night() -> void:
	game.daylight.set_clock(300.0)
	var sand := AsterTerrain.surface_height(-15, 54)
	await _look(Vector3(-15, sand + .08, 54), Vector3(-15, sand + 1.1, 46))
	var bug := _spawn(Vector3(-15, sand + .06, 47), Kind.GROUND)
	_spawn(Vector3(-18, sand + .06, 44), Kind.SHOOTER)
	_spawn(Vector3(-10, sand + .06, 44), Kind.TANK)
	await _frames(15)
	await _capture("night")
	await _press(&"thermal")
	_check(game.hud._thermal_view.visible and not game.film.visible and bug._thermal, "N switches on heat signatures")
	var flyer := _spawn(Vector3(-12, sand + 3.2, 48), Kind.FLYER)
	_check(flyer._thermal, "new airborne units enter thermal view")
	await _capture("thermal")
	player.set_tool(AsterPlayer.BINOCULAR_SLOT)
	await _press(&"fire")
	_check(player.binoculars_raised() and game.hud._thermal_view.visible, "thermal view works through binoculars")
	await _capture("zoom")
	await _press(&"thermal")
	_check(not bug._thermal and not flyer._thermal and not game.hud._thermal_view.visible and game.film.visible, "N restores normal materials and view")
	await _press(&"thermal")
	bug.damage(10000.0, Vector3.INF, Vector3.UP, INF)
	_check(not bug._thermal and flyer._thermal, "dead bugs stop glowing")
	player.damage(10000.0, INF)
	await _frames(4)
	_check(not player.thermal_enabled and not flyer._thermal, "death clears thermal vision")
