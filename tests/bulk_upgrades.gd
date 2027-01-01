extends SceneTree

const OUTPOST := preload("res://scenes/outpost.tscn")
const Page = AsterTuningPanel.Page
const Base = AsterTuningPanel.BaseTab
const Drone = AsterTuningPanel.DroneTab
const Type = AsterTurretTuning.Type
const Path = AsterTurretTuning.Path

var game: Node
var panel: AsterTuningPanel
var directory := ""
var resolution := Vector2i(1920, 1080)
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file") + 1]
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		directory = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(directory)
		var wide := "--wide" in args
		resolution = Vector2i(3440, 1440) if wide else Vector2i(1920, 1080)
		await create_timer(.8).timeout
		await AsterDisplay.apply(root, AsterDisplay.Mode.BORDERLESS if wide else AsterDisplay.Mode.WINDOWED, resolution)
		await create_timer(.4).timeout
		root.content_scale_size = resolution
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		await process_frame
		RenderingServer.render_loop_enabled = false
	game = OUTPOST.instantiate()
	root.add_child(game)
	current_scene = game
	game.player.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.set_physics_process(false)
	panel = game.hud._tuning
	game.set_test_funds()
	await physics_frame
	_open(Page.ARMORY)
	await _armory()
	_open(Page.BASE)
	await _base()
	game.free()
	# Allow the audio server to release streams after the scene has gone away.
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER BULK UPGRADES checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

func _open(page: int) -> void:
	game.set_tuning(false)
	var station: Node3D = game.terminals[page]
	var player: AsterPlayer = game.player
	player.global_position = Vector3(station.global_position.x, AsterCommandLift.FLOOR_Y + .06, station.global_position.z) + station.global_basis.z * 1.85
	var direction := player.eye.global_position.direction_to(station.to_global(Vector3(0, 1.05, .32)))
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(direction.y)
	game.set_tuning(true, page)
	_check(game.tuning_open and game.terminal_page == page, "open terminal %d" % page)

func _armory() -> void:
	var t1: AsterTurretTuning = game.turret_tunings[Type.THRESHER]
	var group := panel._groups[0]
	_check(group.price == 400 and group.available.size() == 4, "T1 single group excludes special ammo")
	game.combat_points = group.price - 1
	group.button.pressed.emit()
	_check(group.button.disabled and t1._pending.is_empty() and game.combat_points == 399
		and group.button.tooltip_text.ends_with("Не хватает 1."), "funds rechecked without a partial order")
	game.set_test_funds()
	panel.refresh()
	await _layout(1)
	await _capture("01-t1")
	var funds: int = game.combat_points
	_click(group.button)
	group.button.pressed.emit()
	_check(game.combat_points == funds - 400 + 4
		and t1._pending.size() == 4 and t1.remaining(Path.SPECIAL_AMMO) == 0.0 and t1.remaining(Path.RATE) == 2.0
		and group.button.disabled and "00:02" in group.button.text, "one charge and ordinary concurrent timers after double click")
	_check(game.turret_tunings[Type.STINGER]._pending.is_empty(), "other families untouched")
	t1.advance_upgrades(2.0)
	panel.refresh()
	_check(group.price == 4 * 200 and group.available.size() == 4, "four next ranks")
	var prior: int = game.combat_points
	panel.card_for(t1, Path.RATE).button.pressed.emit()
	_check(group.price == 3 * 200 and game.combat_points == prior - 200 + 1,
		"single purchase immediately updates group quote and returns one combat point")
	_check(not game.purchase_tuning(t1, Path.RATE) and game.combat_points == prior - 200 + 1,
		"an active branch cannot collect a second rebate")
	t1.advance_upgrades(3.0)
	var before: int = game.combat_points
	group.button.pressed.emit()
	_check(game.combat_points == before and group.price == 3 * 200 + 425, "expired quote cannot silently add another rank")
	for family in range(1, Type.size()):
		panel.select_armory(family)
		await _layout(1)
		var tuning: AsterTurretTuning = game.turret_tunings[family]
		_click(panel._groups[0].button)
		_check(tuning._pending.size() == panel._cards.size() and tuning.remaining(Path.SPECIAL_AMMO) == 0.0,
			"all supported upgrades excluding technology for T%d" % (family + 1))
	panel.select_armory(5)
	await _layout(0)
	var rifle: AsterRifleTuning = game.player.rifle_tuning
	_check(panel._ammo_panel.buttons.size() == 5 and panel._groups.is_empty() and panel._cards.is_empty(),
		"ammunition has no bulk tuning")
	await _capture("02-ammunition")
	prior = game.combat_points
	_click(panel._ammo_panel.buttons[0])
	_check(game.combat_points == prior - 2000, "direct ammunition orders receive no tuning rebate")
	_check(rifle._pending.is_empty() and rifle.enhanced, "ammunition installs immediately")
	_click(panel._ammo_tabs[AsterTuningPanel.AmmoTab.TURRETS])
	await _layout(0)
	_check(panel._cards.size() == Type.size() + 1 and not game.purchase_personal_ammo(1), "only turret modules on the turret subtab")
	for card in panel._cards:
		_check(card.tuning.is_ammo(card.index) and panel._scroll.get_global_rect().encloses(card.get_global_rect()), "visible family module")
	await _capture("02-turret-ammo")
	prior = game.combat_points
	_click(panel.card_for(t1, Path.SPECIAL_AMMO).button)
	await _layout(0)
	_check(game.combat_points == prior - game.balance.special_ammo_price + 1 and t1.remaining(Path.SPECIAL_AMMO) > 0, "single paid installation")
	await _capture("02-turret-install")
	var t4: AsterTurretTuning = game.turret_tunings[Type.BULBA]
	var air_path := AsterTurretTuning.BulbaPath.AIR_MISSILES
	prior = game.combat_points
	_click(panel.card_for(t4, air_path).button)
	_check(not t4.dual_launch() and t4.remaining(air_path) == 15. and game.combat_points == prior - 9999
		and not game.purchase_tuning(t4, air_path) and not t4.remaining(Path.SPECIAL_AMMO), "separate T4 air installation")
	t4.advance_upgrades(15.)
	panel.refresh()
	_check(t4.dual_launch() and not game.purchase_tuning(t4, air_path) and t4.payload() == AsterTurretTuning.Payload.STANDARD, "one air module, no cassette")
	panel.select_armory(Type.BULBA)
	await _layout(1)
	var cadence := panel.card_for(t4, AsterTurretTuning.BulbaPath.SALVO_SIZE)
	_check(cadence.readout[0].text == "0,21" and cadence.readout[1].text == "0,15" and not panel.accepts(t4, air_path), "paid rank now improves cadence")
	await _capture("02-dual-launch")
	panel.select_armory(AsterTuningPanel.AMMO_TAB, AsterTuningPanel.AmmoTab.TURRETS)
	await _layout(0)
	_click(panel._ammo_tabs[AsterTuningPanel.AmmoTab.WEAPONS])
	await _layout(0)
	_check(panel._ammo_panel.buttons[0].disabled and not panel.accepts(t1, Path.SPECIAL_AMMO), "personal upgrade retained")
	panel.select_armory(AsterTuningPanel.REPAIR_TAB)
	await _layout(1)
	await _capture("02-equipment")
	var repair: AsterRepairTuning = game.player.repair_tuning
	var repair_cost := 0
	for path in AsterRepairTuning.Path.values():
		repair_cost += repair.upgrade_price(path)
	prior = game.combat_points
	_check(panel._groups[0].price == repair_cost and panel._groups[0].available.size() == 3, "repair-only bulk order quote")
	_click(panel._groups[0].button)
	_check(repair._pending.size() == 3 and game.combat_points == prior - repair_cost + 3 and game.player.max_hp == 100,
		"bulk order charges only for the repair tool and leaves operator health fixed")

func _base() -> void:
	_check(panel.base_tab == Base.ECONOMY and panel._groups.size() == 1, "economy upgrades on opening")
	panel.select_base(Base.DRONES)
	for tab in [Drone.RELOAD, Drone.TECHNICAL]:
		panel.select_drone(tab)
		await _layout(2)
		var drones: AsterTuning = game.drone_tuning if tab == Drone.RELOAD else game.engineering.robot_tuning
		var station: AsterTuning = game.ammo_fleet.station_tuning if tab == Drone.RELOAD else game.engineering.station_tuning
		var funds: int = game.combat_points
		var cost := panel._groups[0].price
		await _capture("03-drones-%d" % tab)
		_click(panel._groups[0].button)
		_check(game.combat_points == funds - cost and drones._pending.size() == drones.path_count()
			and station._pending.is_empty() and game.fleet_tuning._pending.is_empty(), "independent machines %d" % tab)
		panel._scroll.scroll_vertical = 10000
		await _capture("04-station-%d" % tab)
		cost += panel._groups[1].price
		_click(panel._groups[1].button)
		_check(game.combat_points == funds - cost and station._pending.size() == station.path_count()
			and game.fleet_tuning._pending.is_empty(), "independent station %d" % tab)
	panel.select_drone(Drone.ORBITAL)
	await _layout(1)
	_click(panel._groups[0].button)
	_check(game.warehouse.transport._pending.size() == 3 and game.fleet_tuning._pending.is_empty(), "transport only")
	panel.select_base(Base.FORTIFICATIONS)
	await _layout(4)
	await _capture("05-fortifications")
	_click(panel._groups[0].button)
	_check(game.fortification_tuning._pending.size() == 2 and game.fortification_tuning.remaining(0) > 0.0
		and game.fortification_tuning.remaining(1) > 0.0, "only walls receive the two upgrades")
	panel.select_base(Base.ECONOMY)
	await _layout(1)
	for level in range(AsterTuning.MAX_LEVEL):
		_click(panel._groups[0].button)
		game.economy_tuning.advance_upgrades(100.0)
		panel.refresh()
	_check(panel._groups[0].button.disabled and panel._groups[0].price == 0
		and game.economy_tuning.upgrade_level(0) == 5 and game.economy_tuning.upgrade_level(1) == 5, "stop at maximum")
	panel.select_base(Base.STOCK)
	await _layout(1)
	var stock := panel._groups[0]
	game.set_tuning(false)
	stock.button.pressed.emit()
	_check(game.warehouse._pending.is_empty(), "closed panel ignores the action")
	_open(Page.BASE)
	panel.select_base(Base.STOCK)
	await _layout(1)
	_click(panel._groups[0].button)
	_check(game.warehouse._pending.size() == 3, "warehouse includes its automation")

func _layout(expected: int) -> void:
	for frame in range(4):
		await process_frame
	_check(panel._groups.size() == expected, "%d visible upgrade groups" % expected)
	for group in panel._groups:
		var button := group.button
		var line := button.get_parent().get_child(0) as Label
		var width := line.get_theme_font(&"font").get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, line.get_theme_font_size(&"font_size")).x
		_check(button.is_visible_in_tree() and button.get_minimum_size().x <= button.size.x
			and width <= line.size.x and line.get_global_rect().end.x <= button.global_position.x, "title and full price fit side by side")

func _click(button: Button) -> void:
	if directory.is_empty():
		button.pressed.emit()
		return
	var point := root.get_final_transform() * button.get_global_rect().get_center()
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()

func _capture(label: String) -> void:
	if directory.is_empty():
		return
	await process_frame
	RenderingServer.force_draw()
	var frame := root.get_texture().get_image()
	_check(frame.get_size() == resolution and frame.save_jpg(directory.path_join(label + ".jpg"), .96) == OK, "capture " + label)

func _check(condition: bool, label: String) -> void:
	checks += 1
	failures += int(not condition)
	print(("PASS " if condition else "FAIL ") + label)
