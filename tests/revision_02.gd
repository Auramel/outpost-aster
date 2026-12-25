extends SceneTree

const OUTPOST := preload("res://scenes/outpost.tscn")
const Page = AsterTuningPanel.Page
const Base = AsterTuningPanel.BaseTab
const Drone = AsterTuningPanel.DroneTab
const Type = AsterTurretTuning.Type
const Path = AsterTurretTuning.Path
const Commander = AsterCommandPanel.Tab

var game: Node
var panel: AsterTuningPanel
var directory := ""
var resolution := Vector2i.ZERO
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var profile := args.find("--settings-file")
	if profile < 0 or profile + 1 >= args.size():
		printerr("Pass --settings-file for an isolated profile.")
		quit(2)
		return
	AsterSettings.config_path = args[profile + 1]
	var output := args.find("--capture-dir")
	if output >= 0 and output + 1 < args.size() and DisplayServer.get_name() != "headless":
		directory = args[output + 1]
		DirAccess.make_dir_recursive_absolute(directory)
		var ultrawide := "--ultrawide" in args
		resolution = Vector2i(3440, 1440) if ultrawide else Vector2i(1920, 1080)
		# Let Cocoa create the initial drawable before checking the test window dimensions.
		await create_timer(.65).timeout
		await AsterDisplay.apply(root, AsterDisplay.Mode.BORDERLESS if ultrawide else AsterDisplay.Mode.WINDOWED, resolution)
		await create_timer(.35).timeout
		_check(root.size == resolution, "live window uses %s (actual %s)" % [resolution, root.size])
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = OUTPOST.instantiate()
	root.add_child(game)
	current_scene = game
	panel = game.hud._tuning
	game.player.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.set_physics_process(false)
	game.daylight.set_clock(AsterDaylight.LIGHT_NIGHT_LENGTH * 0.5)
	game.set_test_funds()
	await physics_frame
	await _card_layout()
	await _construction()
	await _tables()
	print("ASTER REVISION 02 checks=%d failures=%d" % [checks, failures])
	quit(int(failures != 0))

func _card_layout() -> void:
	_open(Page.ARMORY)
	await _settle()
	var bounds: Rect2 = panel.get_child(0).get_global_rect()
	var t1: AsterTurretTuning = game.turret_tunings[Type.THRESHER]
	var rate := panel.card_for(t1, Path.RATE)
	var size := rate.size
	var button_size := rate.button.size
	var button_position := rate.button.position
	_check(panel._cards.size() == 4 and panel._grid.columns == 2 and panel._page_body.size.y <= panel._scroll.size.y,
		"all four T-1 cards fit in two columns and two rows without scrolling")
	_check(rate.figures == null and rate.caption.text.ends_with("(выстр./с)") and rate.readout.size() == 3,
		"single-stat card has three numbers and the unit appears in its heading")
	_check(_readout_geometry(rate) and AsterUI.amount(-1234567.25) == "−1 234 567,25",
		"the outside groups align to edges, the middle stays centered and the arrow clears both numbers")
	_check(rate._rank.fraction == 0.0 and rate._rank.value == "0/5", "zero levels show only the track")
	await _capture("01-t1")

	var original_prices: Array[int] = game.balance.tuning_prices
	var prices := original_prices.duplicate()
	prices[0] = 499000
	game.balance.tuning_prices = prices
	panel.refresh()
	await _settle()
	_check("499 000 БО" in rate.button.text and rate.button.size == button_size, "a large price fits the reserved button slot")
	game.balance.tuning_prices = original_prices
	panel.refresh()
	_click(rate.button)
	_check(t1.upgrade_level(Path.RATE) == 0 and rate._rank.fraction == 0.0 and t1.remaining(Path.RATE) > 0.0
		and rate.button.disabled and "00:" in rate.button.text, "paying starts the timer without filling the next rank")
	await _capture("02-t1-ustanovka")
	t1.advance_upgrades(100.0)
	panel.refresh()
	if rate._rank._fill_tween != null:
		rate._rank._fill_tween.custom_step(.06)
	_check(rate._rank.value == "1/5" and rate._rank.fraction > 0.0 and rate._rank.fraction < .20,
		"the first completed level fills smoothly")
	for rank in range(2, 6):
		t1.apply_upgrade(Path.RATE)
		panel.refresh()
		await _rank_frame()
		_check(rate._rank.value == "%d/5" % rank and is_equal_approx(rate._rank.fraction, rank / 5.0),
			"the ring shows completed T-1 level %d of 5" % rank)
	_check(rate.size == size and rate.button.size == button_size and rate.button.position == button_position and rate.button.disabled
		and rate._rank.ink == AsterUI.READY and rate.readout[1].text == "—" and not rate._arrow.visible
		and rate.readout[0].text == rate.readout[2].text, "maximum rank preserves geometry and replaces the next value with a dash")
	panel.select_armory(AsterTuningPanel.AMMO_TAB, AsterTuningPanel.AmmoTab.TURRETS)
	await _settle()
	var technology := panel.card_for(t1, Path.SPECIAL_AMMO)
	var fixed := technology.button.get_global_rect()
	_check(_consistent_grids(bounds) and panel._page_body.size.y <= panel._scroll.size.y, "five special modules fit")
	_check(technology.readout.is_empty() and technology.figures == null and technology._rank.value == "0/1",
		"one-level technology has an explanation and a rank ring")
	_click(technology.button)
	await _settle()
	_check(technology.button.get_global_rect() == fixed and _consistent_grids(bounds), "stable timer geometry")
	t1.advance_upgrades(100.0)
	panel.refresh()
	await _rank_frame()
	_check(technology._rank.value == "1/1" and technology._rank.fraction == 1.0 and technology.button.disabled
		and technology.button.get_global_rect() == fixed and _consistent_grids(bounds),
		"completed technology shows the full ring and its purchased state")
	await _capture("03-turret-ammo-installed")

	for tab in range(AsterTuningPanel.ARMORY_TABS.size()):
		panel.select_armory(tab)
		await _settle()
		_check(_consistent_grids(bounds), "armory tab %d fits the shared window and uses equal cards" % tab)
		if tab < Type.size():
			_check(not panel._cards.any(func(card: AsterUpgradeCard) -> bool: return card.caption.text.begins_with("Урон")),
				"turret family %d has no damage upgrade card" % tab)
		if tab == Type.DRAGONFLY:
			var reach := panel.card_for(game.turret_tunings[tab], Path.RANGE)
			_check(reach.readout[0].text == "64" and reach.readout[1].text == "74,7" and reach.readout[2].text == "171",
				"T-3 shows stock, first upgrade and maximum range in meters")
			await _capture("03b-dalnost-t3")
	var operator_cards := panel._cards.filter(func(card: AsterUpgradeCard) -> bool: return card.tuning == game.player.operator_tuning)
	_check(panel._cards.size() == 7 and operator_cards.size() == 4
		and panel.card_for(game.player.operator_tuning, AsterPlayerTuning.Path.THERMAL) != null
		and panel.card_for(game.player.operator_tuning, AsterPlayerTuning.Path.STORM) != null,
		"equipment includes thermal imaging, storm sealing, two other operator upgrades and three repair upgrades")
	panel.select_armory(Type.BULBA)
	var bulba: AsterTurretTuning = game.turret_tunings[Type.BULBA]
	var salvo := panel.card_for(bulba, AsterTurretTuning.BulbaPath.SALVO_SIZE)
	_check(salvo._rank.value == "0/2", "Bulba starts with a two-level cap")
	for rank in [1, 2]:
		bulba.apply_upgrade(salvo.index)
		panel.refresh()
		await _rank_frame()
		_check(salvo._rank.value == "%d/2" % rank and is_equal_approx(salvo._rank.fraction, rank * .50),
			"Bulba shows completed level %d of 2" % rank)
	await _capture("04-t4-dva-urovnya")
	panel.select_armory(5)
	await _capture("05-avtomat")

	_open(Page.BASE)
	for tab in [Base.ECONOMY, Base.FORTIFICATIONS, Base.STOCK]:
		panel.select_base(tab)
		await _settle()
		_check(_consistent_grids(bounds), "base tab %d has a stable window and readable grids" % tab)
	_check_automation(game.warehouse, AsterSupply.Path.AUTOMATION)
	panel.select_base(Base.DRONES)
	for tab in Drone.values():
		panel.select_drone(tab)
		await _settle()
		_check_automation(game.fleet_tuning, 0)
		_check(_consistent_grids(bounds), "drone subtab %d has a stable window and readable grids" % tab)
	panel.select_drone(Drone.RELOAD)
	await _settle()
	var payload := panel.card_for(game.drone_tuning, AsterDroneTuning.Path.PAYLOAD)
	var speed := panel.card_for(game.drone_tuning, AsterDroneTuning.Path.SPEED)
	_check(payload.figures._rows.size() == Type.size() and payload.size == speed.size and speed.size.y > size.y,
		"the five-caliber table drives the size of its own grid")
	for kind in Type.values():
		var row := payload.figures._rows[kind]
		_check(row.get_child(0).text == "Т-%d" % (kind + 1)
			and row.get_child(1).text == AsterUI.count(game.drone_tuning.payload_for(kind, 0))
			and row.get_child(3).text == AsterUI.count(game.drone_tuning.payload_for(kind, 1))
			and row.get_child(4).text == AsterUI.count(game.drone_tuning.payload_for(kind, 5)), "caliber %d and all payload values" % (kind + 1))
	await _capture("06-gruzopodyomnost")
	var initial := payload.get_global_rect()
	var last := payload.figures._rows[Type.DREADNOUGHT]
	_check(panel._scroll.get_global_rect().grow(1.0).encloses(initial) and initial.encloses(last.get_global_rect())
		and last.get_global_rect().end.y <= payload.button.get_global_rect().position.y, "T-5 row clears the purchase button and stays in view")
	for rank in range(1, 6):
		var funds: int = game.combat_points
		var price: int = game.drone_tuning.upgrade_price(payload.index)
		_click(payload.button)
		_check(game.combat_points == funds - price and payload.button.disabled and last.get_child(1).text == str(rank),
			"payload purchase %d keeps the old T-5 load until installation" % rank)
		game.drone_tuning.advance_upgrades(100.0)
		panel.refresh()
		await _rank_frame()
		var next := str(rank + 2) if rank < 5 else "—"
		_check(payload.get_global_rect().is_equal_approx(initial) and last.get_child(1).text == str(rank + 1)
			and last.get_child(3).text == next and last.get_child(4).text == "6", "T-5 load at rank %d" % rank)
	_check(payload.button.disabled, "maximum payload blocks a sixth purchase")
	await _capture("06b-gruzopodyomnost-maksimum")

func _check_automation(tuning: AsterTuning, path: int) -> void:
	var funds: int = game.combat_points
	var card := panel.card_for(tuning, path)
	game.combat_points = 1999
	panel.refresh()
	_check(card.button.disabled and not game.purchase_tuning(tuning, path) and game.combat_points == 1999,
		"automation refuses 1999 combat points")
	game.combat_points = 2000
	panel.refresh()
	_check(not card.button.disabled and "2 000 БО" in card.button.text and tuning.upgrade_time(path) == 15.0,
		"automation costs 2000 combat points with a 15 second install")
	game.combat_points = funds
	panel.refresh()

func _construction() -> void:
	_open(Page.BASE)
	var builder := panel._engineering_panel
	var t1_sites: Array = builder._sites_by_family[Type.THRESHER]
	var order := builder._site_orders[Type.THRESHER]
	var eighth: AsterTurretSite = t1_sites[7]
	await _settle()
	_click(builder._site_buttons[eighth.slot])
	game.combat_points = 0
	panel.refresh()
	order.pressed.emit()
	_check(builder._selected[Type.THRESHER] == eighth and not eighth.building and order.disabled
		and order.tooltip_text == "Недостаточно БО", "an unaffordable order keeps the selected site and costs nothing")
	var price: int = game.balance.construction_prices[Type.THRESHER]
	game.combat_points = price * 4
	panel.refresh()
	await _capture("07-stroitelstvo-do")
	_click(order)
	_check(eighth.building and builder._selected[Type.THRESHER] == t1_sites[8] and game.active_sites.size() == 1
		and game.combat_points == price * 3 and "%s БО" % AsterUI.count(price * 3) == panel._funds.text,
		"ordering T-1 number 8 charges once and immediately selects number 9")
	await _capture("08-stroitelstvo-posle")
	_click(order)
	_check(t1_sites[8].building and builder._selected[Type.THRESHER] == t1_sites[9] and game.combat_points == price * 2,
		"another click on the same button orders number 9 and selects number 10")
	_check(builder._next_open_site(Type.THRESHER, eighth) == t1_sites[9], "searching from number 8 skips the reserved number 9")
	await _capture("09-stroitelstvo-vtoroy-zakaz")
	var recovering: AsterTurret = t1_sites[0].turret
	recovering.destroy()
	recovering.repair(1.0)
	_check(recovering.rebuilding and not t1_sites[0].can_order(), "a recovering turret keeps its site unavailable for new construction")
	_click(order)
	_check(t1_sites[9].building and builder._selected[Type.THRESHER] == t1_sites[6], "the list wraps and skips built and ordered positions")
	_click(order)
	var queued: int = game.active_sites.size()
	order.pressed.emit()
	_check(order.disabled and "Нет свободных" in order.text and builder._selected[Type.THRESHER] == null
		and queued == 4 and queued == game.active_sites.size() and game.combat_points == 0,
		"a full family has no selected site and an extra click creates no order")

	game.set_test_funds()
	var t2_sites: Array = builder._sites_by_family[Type.STINGER]
	var blocked: AsterTurretSite = t2_sites[1]
	blocked.wall.damage(blocked.wall.max_hp * .75, INF)
	await _settle()
	_click(builder._site_buttons[blocked.slot])
	var remaining: int = game.combat_points
	builder._site_orders[Type.STINGER].pressed.emit()
	_check(builder._selected[Type.STINGER] == blocked and builder._site_orders[Type.STINGER].disabled
		and "Заблокирована опора" in builder._states[Type.STINGER].text and game.combat_points == remaining,
		"silently stale input cannot order a blocked foundation or change selection")
	var first: AsterTurretSite = t2_sites[0]
	_click(builder._site_buttons[first.slot])
	_click(builder._site_orders[Type.STINGER])
	_check(first.building and builder._selected[Type.STINGER] == t2_sites[2] and not blocked.building,
		"T-2 skips a blocked site within its own family")
	for kind in [Type.DRAGONFLY, Type.BULBA]:
		var selected: AsterTurretSite = builder._selected[kind]
		remaining = game.combat_points
		_click(builder._site_orders[kind])
		_check(selected.building and builder._selected[kind].ordinal == selected.ordinal + 1
			and game.combat_points == remaining - game.balance.construction_prices[kind], "T-%d selects its next site and charges once" % (kind + 1))
	panel.select_base(Base.STOCK)
	await _settle()
	_click(panel._close)
	_check(not game.tuning_open and not paused, "the close button returns to the running game")
	_open(Page.BASE)
	_check(panel.base_tab == Base.BUILD and panel._engineering_panel._selected[Type.STINGER] == t2_sites[2],
		"reopening resets navigation and selects the first currently free site")

func _tables() -> void:
	_open(Page.COMMANDER)
	var commander: AsterCommandPanel = game.hud._command_panel
	_check(commander.current_tab == Commander.STATUS and not commander._map.is_visible_in_tree(),
		"commander opens on status without the tactical map")
	for tab in AsterCommandPanel.Status.values():
		commander.select_status(tab)
		await _settle()
		_check(commander._status_pages[tab].visible and commander._status_pages[tab].is_visible_in_tree(),
			"commander status group %d remains accessible" % tab)
	commander.select_status(AsterCommandPanel.Status.FORTIFICATIONS)
	await _capture("10-sostoyanie-bazy")
	game.warehouse.take(AsterSupply.Ammo.THRESHER, 42_500)
	_check(game._order_ammo(AsterSupply.Ammo.THRESHER, 18_000), "the warehouse accepts an ordinary resupply order")
	commander.select_tab(Commander.STOCK)
	var table: AsterDataTable = commander._stock._inventory
	_check(table._rows.size() == AsterSupply.TITLES.size() and not table._row_rule.draw_center
		and table._row_rule.border_width_bottom == 1 and table._rows[0].get_child(1).horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT,
		"the warehouse still lists all calibers with aligned numbers and thin rules")
	await _capture("11-sklad")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	Input.parse_input_event(escape)
	Input.flush_buffered_events()
	_check(not game.tuning_open and not paused, "Escape closes the commander terminal without pausing")

func _consistent_grids(bounds: Rect2) -> bool:
	if panel.get_child(0).get_global_rect() != bounds:
		return false
	var groups := {}
	for card in panel._cards:
		var grid := card.get_parent() as GridContainer
		if grid != null:
			var other: AsterUpgradeCard = groups.get(grid, card)
			groups[grid] = other
			if absf(card.size.x - other.size.x) > 1.0 or not is_equal_approx(card.size.y, other.size.y) \
				or not is_equal_approx(card._header.size.y, other._header.size.y):
				return false
		if _text_width(card.caption) > card.caption.size.x or card.button.get_minimum_size().x > card.button.size.x:
			return false
	return true

func _readout_geometry(card: AsterUpgradeCard) -> bool:
	var left := card.readout[0].get_global_rect()
	var middle := card.readout[1].get_global_rect()
	var right := card.readout[2].get_global_rect()
	var arrow := card._arrow.get_global_rect()
	return absf(middle.get_center().x - (left.position.x + right.end.x) * .5) <= 1.0 \
		and arrow.position.x > left.position.x + _text_width(card.readout[0]) \
		and arrow.end.x < middle.get_center().x - _text_width(card.readout[1]) * .5

func _text_width(label: Label) -> float:
	return label.get_theme_font(&"font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size(&"font_size")).x

func _open(page: int) -> void:
	game.set_tuning(false)
	var station: Node3D = game.terminals[page]
	var player: AsterPlayer = game.player
	player.global_position = Vector3(station.global_position.x, AsterCommandLift.FLOOR_Y + .06, station.global_position.z) + station.global_basis.z * 1.85
	var direction := player.eye.global_position.direction_to(station.to_global(Vector3(0, 1.05, .32)))
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(direction.y)
	game.set_tuning(true, page)
	_check(game.tuning_open and game.terminal_page == page, "opens terminal %d in the live scene" % page)

func _click(button: Button) -> void:
	if directory.is_empty():
		button.pressed.emit()
		return
	var physical_point := root.get_final_transform() * button.get_global_rect().get_center()
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = physical_point
		event.global_position = physical_point
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()

# SceneTree timers run before the last tween step of this frame.
# Check the actual drawn value, without allowing an extra animation frame.
func _rank_frame() -> void:
	await create_timer(.30).timeout
	if DisplayServer.get_name() == "headless":
		return
	var frame := Engine.get_process_frames()
	await RenderingServer.frame_post_draw
	_check(Engine.get_process_frames() == frame, "rank sampled in the timer frame")

func _settle() -> void:
	for frame in range(4):
		await process_frame

func _capture(name: String) -> void:
	if directory.is_empty():
		return
	for frame in range(4):
		await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.get_size() == resolution and image.save_png(directory.path_join(name + ".png")) == OK, "native screenshot " + name)

func _check(condition: bool, label: String) -> void:
	checks += 1
	failures += int(not condition)
	print(("PASS " if condition else "FAIL ") + label)
