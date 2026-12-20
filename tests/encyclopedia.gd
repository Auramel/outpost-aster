extends SceneTree
# --fixed-fps 60 --script tests/encyclopedia.gd -- --automated [--capture-dir DIR] [--wide]

const Menu = preload("res://scenes/main_menu.tscn")
const Match = preload("res://scenes/outpost.tscn")
const Book = preload("res://scripts/codex.gd")
const Group = Book.Group
const Page = AsterTuningPanel.Page

var book: Book
var failures := 0
var checks := 0
var output := ""
var resolution := Vector2i(1920, 1080)

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ", what)
		failures += 1

func _settle() -> void:
	for i in 4:
		await process_frame

func _click(button: Button) -> void:
	_check(button.is_visible_in_tree() and not button.disabled, "action visible " + button.text)
	var point := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = point
		click.global_position = point
		click.pressed = down
		root.push_input(click, true)

func _key(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = down
		root.push_input(key, true)

func _capture(label: String) -> void:
	if output.is_empty():
		return
	await _settle()
	for i in 3:
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	_check(image.get_size() == resolution and image.save_jpg(output.path_join(label + ".jpg"), .96) == OK, "capture " + label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args:
		printerr("Pass --automated to isolate player input.")
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-codex-%d.cfg" % OS.get_process_id())
	if "--wide" in args:
		resolution = Vector2i(3440, 1440)
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
		RenderingServer.render_loop_enabled = false
	root.content_scale_size = resolution
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	var menu := Menu.instantiate()
	root.add_child(menu)
	current_scene = menu
	await _settle()
	await _capture("menu")
	_click(menu._codex_button)
	await _settle()
	book = menu.get_child(-1) as Book
	if not book:
		printerr("FAIL menu did not open")
		quit(1)
		return
	_check(not menu._home.visible, "main menu covered")
	await _browse()
	_key(KEY_ESCAPE)
	await _settle()
	_check(menu._home.visible and menu._codex_button.has_focus(), "Esc returns to main menu")
	current_scene = null
	menu.free()
	await _match()
	for i in 8:
		await process_frame
		OS.delay_msec(15)
	_check(checks >= 1200, "all test phases ran")
	print("ASTER CODEX %s checks=%d failures=%d" % [resolution, checks, failures])
	quit(int(failures > 0))

func _browse() -> void:
	_check(book._catalog.groups.size() == 4, "four categories")
	var counts := [AsterBug.Kind.size(), Book.Catalog.Weapons.Kind.size() + 1, AsterTurretTuning.Type.size(), 7]
	var unique := {}
	for group in counts.size():
		_click(book._categories[group])
		await _settle()
		_check(book._items.size() == counts[group] and book._group == group, "complete category %d" % group)
		for index in counts[group]:
			_click(book._items[index])
			await _settle()
			var entry := book._entry
			_check(book._index == index and not unique.has(entry.key), "unique entry " + entry.title)
			unique[entry.key] = true
			_check(book._viewer._key == entry.key and book._viewer._specimen.get_child_count() > 0, "model " + entry.title)
			_check(book._frame.get_global_rect().end.x <= book.size.x and book._frame.get_global_rect().end.y <= book.size.y, "layout " + entry.title)
			_check(book._viewer.size.x > 700 and book._viewer.size.y > 420 and book._stats_body.size.x <= book._info.size.x, "inspection area " + entry.title)
			_check(book._stats_body.size.y <= book._info.size.y, "all figures fit " + entry.title)
			if group == Group.BUGS:
				_inspect_bug()
				if index in [0, 7]:
					await _capture(entry.key)
				continue
			if group == Group.EQUIPMENT and not entry.has("tuning"):
				_check(not book._sheets[1].is_visible_in_tree(), "fixed equipment " + entry.title)
				await _capture(entry.key)
				continue
			if entry.key in [&"knife", &"frag", &"pulse"]:
				_check(not book._sheets[1].is_visible_in_tree() and not book._max_button.is_visible_in_tree(), "fixed stats " + entry.title)
				var fixed := {&"knife": 72., &"frag": 165., &"pulse": 145.}
				_check(entry.tuning.stat(AsterRifleTuning.Path.DAMAGE) == fixed[entry.key] and entry.tab == -1, "fixed damage " + entry.title)
				if entry.key != &"knife":
					var stats := str(entry.stats)
					_check(("10 ед." in stats and "6,75 м" in stats) if entry.key == &"frag" else ("72,5 ед." in stats and "5 м" in stats), "grenade values " + entry.title)
				await _capture(entry.key)
				continue
			var start := Book.Catalog.levels(entry.tuning)
			_click(book._max_button)
			await _settle()
			_check(book._max_button.button_pressed and book._maximum != entry.tuning, "detached maximum " + entry.title)
			for path in book._maximum.path_count():
				_check(book._maximum.upgrade_level(path) == book._maximum.level_cap(path), "rank cap " + entry.title)
			if group in [Group.WEAPONS, Group.EQUIPMENT] or entry.key in [&"bulba", &"dreadnought"]:
				await _capture(entry.key)
			_click(book._sheets[1])
			await _settle()
			_check(book._workshop.visible and not book._max_button.button_pressed, "return to sample " + entry.title)
			_check(book._paths.size.y <= book._paths.get_parent().size.y, "all branches fit " + entry.title)
			var sample := book._tuning
			for path: int in book._branches:
				_click(book._branches[path].button)
				_check(book._path == path and book._quoted == sample.upgrade_price(path), "branch quote " + entry.title)
				_click(book._action)
				_check(sample.upgrade_level(path) == 1 and Book.Catalog.levels(entry.tuning) == start, "preview only " + entry.title)
			if entry.key == &"rifle":
				await _capture("workshop")
			_click(book._reset)
			_check(Book.Catalog.levels(book._tuning) == start, "reset " + entry.title)
			await _settle()
	_check(unique.size() == 30, "all exhibits")
	_click(book._spin)
	var yaw := book._viewer._orbit.x
	await _settle()
	_check(book._viewer._orbit.x != yaw, "spinning")
	_click(book._spin)
	_key(KEY_PAGEDOWN)
	_check(book._index == 0, "next wraps")
	_key(KEY_PAGEUP)
	_check(book._index == 6, "previous wraps")

func _inspect_bug() -> void:
	var viewer := book._viewer
	var hit := false
	var cursor := Vector2.ZERO
	for i in range(1, 15):
		for j in range(1, 15):
			cursor = viewer.size * Vector2(i, j) / 15.
			viewer._probe(cursor)
			if viewer._organ:
				hit = true
				break
		if hit:
			break
	_check(hit and book._aimed and "HP" in book._contact.text, "pick an organ " + book._title.text)
	var current := book._shot
	var dmg := current.stat(AsterRifleTuning.Path.DAMAGE)
	var pierce := current.stat(AsterRifleTuning.Path.PENETRATION)
	var expected := AsterDamage.after_armor(dmg, viewer.contact_armor, pierce)
	_check(AsterUI.amount(expected, 3) in book._impact.text, "hit armor " + book._title.text)
	_click(book._max_shot)
	_check(book._shot != current and book._shot.upgrade_level(AsterRifleTuning.Path.PENETRATION) == AsterTuning.MAX_LEVEL, "probe max")
	_click(book._max_shot)
	for i in book._sources.size():
		var entry: Dictionary = book._sources[i]
		book._projectile.select(i)
		book._projectile.item_selected.emit(i)
		_check(book._shot == entry.tuning, "direct hit " + entry.title)
		_check(book._max_shot.disabled == (entry.key == &"knife"), "direct hit upgrade availability " + entry.title)
	book._projectile.select(0)
	book._projectile.item_selected.emit(0)

	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.position = viewer.get_global_rect().get_center()
	wheel.pressed = true
	root.push_input(wheel, true)
	wheel.pressed = false
	root.push_input(wheel, true)
	_check(viewer._zoom > 1, "wheel zoom")
	viewer.reset_view()
	_check(viewer._zoom == 1, "zoom reset")
	var motion := InputEventMouseMotion.new()
	motion.position = viewer.global_position + cursor
	root.push_input(motion, true)
	_check(viewer._organ != null and book._aimed, "mouse hover " + book._title.text)

func _match() -> void:
	var game: Node = Match.instantiate()
	root.add_child(game)
	current_scene = game
	game.player.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.set_physics_process(false)
	await physics_frame
	var hud: AsterHUD = game.hud
	game.set_paused(true)
	await _settle()
	await _capture("pause")
	_click(hud._codex_button)
	await _settle()
	book = hud._codex as Book
	_check(book != null and paused, "browser during pause")
	if book == null:
		quit(1)
		return
	_click(book._categories[Group.WEAPONS])
	await _settle()
	_click(book._sheets[1])
	await _settle()
	_click(book._action)
	_check(game.combat_points == 0 and book._tuning.upgrade_level(AsterRifleTuning.Path.ACCURACY) == 1 and game.player.rifle_tuning.upgrade_level(AsterRifleTuning.Path.ACCURACY) == 0, "pause sample independent")
	_key(KEY_ESCAPE)
	await _settle()
	_check(paused and hud._pause_card.visible and hud._codex == null, "Esc stays paused")
	game.set_paused(false)
	var station: Node3D = game.terminals[Page.ARMORY]
	var player: AsterPlayer = game.player
	player.global_position = Vector3(station.global_position.x, AsterCommandLift.FLOOR_Y + .06, station.global_position.z) + station.global_basis.z * 1.85
	var direction := player.eye.global_position.direction_to(station.to_global(Vector3(0, 1.05, .32)))
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(direction.y)
	game.set_tuning(true, Page.ARMORY)
	var terminal := hud._tuning
	await _settle()
	await _capture("terminal")
	_click(terminal.codex_button)
	await _settle()
	book = hud._codex as Book
	_check(book != null and game.tuning_open and not paused, "terminal open")
	if book == null:
		quit(1)
		return
	_click(book._sheets[1])
	await _settle()
	_check(book._action.disabled and "Не хватает" in book._action.text, "insufficient funds")
	game.set_test_funds()
	var cost := 0
	for group in [Group.TURRETS, Group.WEAPONS]:
		book.select_group(group)
		for index in book._items.size():
			book.select_entry(index)
			book._select_sheet(1)
			await _settle()
			if book._entry.key in [&"knife", &"frag", &"pulse"]:
				_check(not book._workshop.visible and not book._purchase, "no purchase path " + book._entry.title)
				continue
			var live := book._tuning
			_check(live in game._tunings and live == book._entry.tuning and book._purchase, "live binding " + book._entry.title)
			for path: int in book._branches:
				_click(book._branches[path].button)
				var price := live.upgrade_price(path)
				_check(terminal.accepts(live, path) and price == book._quoted, "terminal accepts " + book._entry.title)
				var bo: int = game.combat_points
				var ko: int = game.command_points
				_click(book._action)
				book._action.pressed.emit()
				_check(live.remaining(path) > 0 and not live.upgrade_level(path) and book._action.disabled, "one pending " + book._entry.title)
				_check(bo - game.combat_points == price and game.command_points - ko == game.balance.command_points_per_combat_upgrade, "only one charge " + book._entry.title)
				cost += price
			if book._entry.key == &"dreadnought":
				await _capture("install")
			live.advance_upgrades(60)
			book._process(1)
			for path: int in book._branches:
				_check(live.upgrade_level(path) == 1 and book._last_levels[path] == 1, "completed " + book._entry.title)
			if book._entry.key == &"rifle":
				await _capture("paid")
	_check(game.combat_points == 500000 - cost, "balanced receipt")
	_click(book._back)
	await _settle()
	_check(game.tuning_open and hud._codex == null and terminal.codex_button.has_focus(), "back to terminal")
	terminal.select_armory(5)
	terminal.select_weapon(3)
	_click(terminal.codex_button)
	await _settle()
	book = hud._codex as Book
	_check(book._entry.key == &"lmg", "same weapon on return")
	game.player_died()
	await _settle()
	_check(not game.tuning_open and hud._codex == null and not is_instance_valid(book), "forced close on death")
	current_scene = null
	game.free()
