extends SceneTree
# --fixed-fps 60 --script tests/encyclopedia.gd -- --automated [--capture-dir DIR] [--wide]

const Menu = preload("res://scenes/main_menu.tscn")
const Match = preload("res://scenes/outpost.tscn")
const Book = preload("res://scripts/codex.gd")
const Group = Book.Group
const Page = AsterTuningPanel.Page

# Acceptance data is intentionally independent of the runtime catalog and the baked atlas.
const EXPECTED := {
	"rifle": ["А-02", "Кречет", "6П34.02"],
	"sniper": ["СВ-12", "Копьё", "6В7.12"],
	"launcher": ["РГ-4", "Квартет", "6Г30.04"],
	"lmg": ["М-75", "Косарь", "6П6М.75"],
	"shotgun": ["ДК-12", "Отбойник", "КС-23.12"],
	"knife": ["К-9", "Секач", "6Х9.09"],
	"frag": ["Ф-3", "Ёж", "7Г22.03"],
	"pulse": ["ИГ-8", "Разряд", "57-Г-732.08"],
	"repair": ["РМ-4", "Лекарь", ""],
	"thresher": ["Т-1", "Молотилка", "6П50.01"],
	"stinger": ["Т-2", "Жало", "2А45М.02"],
	"dragonfly": ["Т-3", "Стрекоза", "2А6.03"],
	"bulba": ["Т-4", "Бульба", "9К51.04"],
	"dreadnought": ["Т-5", "Дредноут", "А-218.05"],
	"operator": ["КЗ-05", "Бархан", "6Б52.05"],
	"hmg": ["КП-12", "Заслон", "6П58.12"],
	"mine": ["МП-10", "Капкан", "ТМ-62М.10"],
	"ksm": ["ИР-01", "Кузнец", "608.01"],
	"loader": ["ТЗ-02", "Шмель", "9Т452.02"],
	"scout": ["БР-03", "Сыч", "1К133.03"],
	"orbital_courier": ["ОТ-04", "Бурлак", "7К-ТГ.04"]
}
const RELOAD_SECONDS := {&"rifle": 2.10, &"sniper": 2.45, &"launcher": 2.90, &"lmg": 11.03, &"shotgun": 2.20}
const ROLES := ["Оператор", "Пулемёт", "Мина", "КСМ", "Курьер", "Разведчик", "Доставщик"]
const STAMPS = preload("res://scripts/stamp_layout.gd").STAMPS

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
	var old_state := root.disable_3d
	_click(menu._codex_button)
	await _settle()
	book = menu.get_child(-1) as Book
	if not book:
		printerr("FAIL menu did not open")
		quit(1)
		return
	_check(root.disable_3d, "opaque menu book covers the main viewport")
	_check(not menu._home.visible, "main menu covered")
	await _browse()
	_key(KEY_ESCAPE)
	await _settle()
	_check(root.disable_3d == old_state, "menu restores viewport state")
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

func _check_catalog() -> void:
	var fauna: Array = book._catalog.groups[Group.BUGS]
	_check(fauna.size() == AsterBug.Kind.size(), "all fauna entries")
	var fauna_keys := {}
	for entry: Dictionary in fauna:
		_check(not fauna_keys.has(entry.key) and not entry.stats.is_empty() and not entry.details.is_empty(), "unique fauna with stats " + entry.title)
		fauna_keys[entry.key] = true
	var products: Dictionary = Book.Products.ROWS
	var used := {}
	_check(products.size() == 21 and STAMPS.size() == 17, "21 records and 17 physical markings")
	for key: String in EXPECTED:
		var row: Dictionary = products[key]
		_check([row.code, row.name, row.index] == EXPECTED[key], "code, name, index " + key)
		if key != "repair":
			_check(not used.has(row.index), "unique index " + key)
			used[row.index] = true
		if key in ["ksm", "loader", "scout", "orbital_courier"]:
			_check(not STAMPS.has(key), "unmarked drone " + key)
		else:
			_check(STAMPS.get(key) == EXPECTED[key], "atlas text " + key)
	_check(used.size() == 20 and not used.has(""), "20 model indices")
	_check(book._sources.size() == 8, "direct hit sources")
	for i in book._sources.size():
		var entry: Dictionary = book._sources[i]
		var suffix := " · дробина" if entry.key == &"shotgun" else ""
		_check(book._projectile.get_item_text(i) == entry.title + suffix, "hit source " + entry.title)

func _check_heading() -> void:
	var key: String = book._entry.key
	var target := book._items[book._index]
	var icons := target.find_children("*", "TextureRect", true, false)
	var directory := "armory" if book._group == Group.WEAPONS and key != "repair" else "codex"
	_check(icons.size() == 1 and icons[0].texture == load("res://assets/ui/%s/%s.png" % [directory, key]), "thumbnail " + key)
	for caption: Label in target.find_children("*", "Label", true, false):
		_check(target.get_global_rect().grow(1).encloses(caption.get_global_rect()), "list caption " + key)
	_check(book._viewer._key == book._entry.key and not book._viewer.is_processing(), "idle model " + key)
	_check(book._code.text.begins_with("%02d  /  %02d" % [book._index + 1, book._items.size()]), "record position " + key)
	_check(book._product_index.visible == (book._group != Group.BUGS and key != "repair"), "index visibility " + key)
	if book._group == Group.BUGS:
		_check(book._title.text == book._entry.title and book._product_index.text.is_empty() and not book._category.visible, "no product " + key)
		return
	var expected: Array = EXPECTED[key]
	_check(book._title.text == "%s «%s»" % [expected[0], expected[1]], "full name " + key)
	_check(book._product_index.text == ("" if key == "repair" else "ИЗДЕЛИЕ " + expected[2]), "full index " + key)
	_check(book._category.text == book._entry.product.category and book._category.visible, "class " + key)
	if book._group == Group.EQUIPMENT:
		var role: String = ROLES[book._index]
		_check(book._entry.title == role and role.to_upper() in book._code.text, "equipment role " + key)
	if key in ["ksm", "loader", "scout", "orbital_courier"]:
		var specimen := book._viewer._specimen
		_check(not specimen.find_child("FactoryMark", true, false) and specimen.find_children("*", "Label3D", true, false).is_empty(), "clean body " + key)

func _transitions() -> void:
	for step: Array in [[Group.EQUIPMENT, 1, "hmg"], [Group.EQUIPMENT, 2, "mine"], [Group.EQUIPMENT, 0, "operator"],
			[Group.EQUIPMENT, 4, "loader"], [Group.WEAPONS, 8, "repair"], [Group.BUGS, 0, "ground"], [Group.WEAPONS, 0, "rifle"]]:
		book.select_group(step[0])
		book.select_entry(step[1])
		await _settle()
		_check(book._entry.key == step[2], "expected model " + step[2])
		_check_heading()
		_check(book._purchase == (step[2] == "repair"), "purchase rights " + step[2])
		var first: Array = book._catalog.stats(book._entry, book._tuning)[0]
		var labels := book._stats_body.find_children("*", "Label", true, false).map(func(l: Label): return l.text)
		_check(first[0] in labels and first[1] in labels, "current specs " + step[2])

func _browse() -> void:
	_check_catalog()
	_check(book._catalog.groups.size() == 4, "four categories")
	var counts := [AsterBug.Kind.size(), Book.Catalog.Weapons.Kind.size() + 1, AsterTurretTuning.Type.size(), 7]
	var unique := {}
	var product_view := Rect2()
	var table_origin := Vector2.ZERO
	for group in counts.size():
		_click(book._categories[group])
		await _settle()
		_check(book._items.size() == counts[group] and book._group == group, "complete category %d" % group)
		for index in counts[group]:
			book._list_scroll.ensure_control_visible(book._items[index])
			await _settle()
			_click(book._items[index])
			await _settle()
			var entry := book._entry
			_check(book._index == index and not unique.has(entry.key), "unique entry " + entry.title)
			unique[entry.key] = true
			_check_heading()
			_check(book._viewer._key == entry.key and book._viewer._specimen.get_child_count() > 0, "model " + entry.title)
			_check(book._frame.get_global_rect().end.x <= book.size.x and book._frame.get_global_rect().end.y <= book.size.y, "layout " + entry.title)
			_check(book._viewer.size.x > 700 and book._viewer.size.y > 420 and book._stats_body.size.x <= book._info.size.x, "inspection area " + entry.title)
			_check(book._stats_body.size.y <= book._info.size.y, "all figures fit " + entry.title)
			if group == Group.BUGS:
				_inspect_bug()
				if AsterBug.Kind.values()[index] in [AsterBug.Kind.GROUND, AsterBug.Kind.RAM, AsterBug.Kind.SHOOTER, AsterBug.Kind.REAPER, AsterBug.Kind.THUNDERWING]:
					await _capture(entry.key)
				continue
			if not product_view.has_area():
				product_view = book._viewer.get_global_rect()
				table_origin = book._info.global_position
			_check(book._viewer.get_global_rect() == product_view and book._info.global_position == table_origin,
				"fixed model and table position " + entry.title)
			if group == Group.TURRETS:
				var count: int = [13, 4, 7, 4, 2][entry.tab]
				_check(entry.details.has(["В строю с начала боя", "%d шт." % count])
					and not str(entry.details).contains("ед. работы"), "starting mounts " + entry.title)
				await _capture("base-" + String(entry.key))
			if entry.key == &"repair":
				_check("Сборка" not in str(entry.stats), "repair kit has no assembly speed")
			if entry.key in [&"repair", &"ksm"]:
				_check("площадк" not in str(entry.details) and "строительств" not in entry.role.to_lower()
					and "собирает орудия" not in entry.summary, "repair role " + entry.title)
			if entry.key == &"operator":
				_check(entry.tab < 0 and not entry.has("tuning") and book._tuning == null
					and not book._max_button.is_visible_in_tree() and not book._workshop.visible, "KZ-05 has no workshop")
				_check(entry.stats.has(["Здоровье", "100 HP"]) and entry.stats.has(["Броня", "6"]), "KZ-05 fixed protection")
				_check(entry.stats.has(["Урон бури в минуту", "25 HP"]) and "крышей" in entry.summary, "KZ-05 storm exposure")
				_check(entry.details.has(["Тепловизор", AsterSettings.binding_name(&"thermal")])
					and entry.details.has(["Фонарь на шлеме", AsterSettings.binding_name(&"flashlight")]), "KZ-05 standard controls")
				_check("встроен в визор" in entry.summary and book._contact.text == "Штатная комплектация", "KZ-05 integrated thermal")
				for part in ["Helmet", "Cuirass", "Lowerbody", "Arms", "LeftSleeve"]:
					var node := book._viewer._specimen.find_child(part, true, false) as MeshInstance3D
					_check(node != null and node.is_visible_in_tree(), "KZ-05 standard kit " + part)
			if entry.key == &"scout":
				_check("Радиус 96 м · 6 м/с" in str(entry.details), "scout patrol")
			if entry.key == &"hmg":
				_check("250 м" in str(entry.stats) and ("1000 / " + AsterUI.count(10000)) in str(entry.details), "loaded belt, reserve and range")
				_check("Тепловизор" in str(entry.details) and "Крест" in str(entry.details), "mounted sight feedback")
				_check("гарнизон" in entry.summary and "КСМ" in entry.summary and
					entry.details.has(["На посту гарнизона", "185 HP · броня 3"]), "crew service and stock protection")
			if group == Group.EQUIPMENT and not entry.has("tuning"):
				_check(not book._sheets[1].is_visible_in_tree(), "fixed equipment " + entry.title)
				await _capture(entry.key)
				continue
			if group == Group.WEAPONS and index < Book.Catalog.Weapons.Kind.KNIFE:
				var stats := str(entry.stats)
				_check(entry.tab == -1 and not book._sheets[1].is_visible_in_tree() and not book._max_button.is_visible_in_tree(), "fixed primary " + entry.title)
				_check("Штатные" in stats and Book.Catalog.Weapons.Ammo.NAMES[index] in str(entry.details), "personal ammo " + entry.title)
				var duration: float = RELOAD_SECONDS[entry.key]
				if entry.key == &"lmg":
					_check(entry.stats.has(["Смена непустого короба", "9 с"]) and entry.stats.has(["Смена пустого короба", "%s с" % AsterUI.amount(duration)]), "M75 reload variants")
				else:
					_check(entry.stats.has(["Перезарядка", "%s с" % AsterUI.amount(duration)]), "reload duration " + entry.title)
				if entry.key == &"lmg":
					_check("можно отпустить пкм" in entry.summary.to_lower() and "Шаг" in entry.summary, "M-75 keeps both supports off sights")
				if entry.key == &"launcher":
					_check("ракету в ту же трубу" in entry.summary, "RG-4 reloads a rocket in the same tube")
					_check(entry.stats.has(["Заряжено / резерв", "1 / 20"]), "RG-4 load and reserve")
					_check(entry.stats.has(["Урон/с с перезарядкой", "%s ед." % AsterUI.amount(145. / duration)])
						and "после каждой перезарядки" in str(entry.details), "RG-4 damage accounts for reload")
				for path in entry.tuning.path_count():
					_check(entry.tuning.level_cap(path) == 0 and entry.tuning.upgrade_price(path) == 0, "no personal rank " + entry.title)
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
			if entry.key == &"stinger":
				await _capture("workshop")
			_click(book._reset)
			_check(Book.Catalog.levels(book._tuning) == start, "reset " + entry.title)
			await _settle()
	_check(unique.size() == 33, "all exhibits")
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
	# Probe and replay the cursor at the same angle, even with auto-rotation.
	viewer.reset_view()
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
	if book._index == AsterBug.Kind.REAPER:
		var b := viewer.balance
		var strength := b.anubis_stats[0].x * b.anubis_organ_fraction
		var reaper := viewer._specimen as AsterBug
		var sickles := 0
		for organ in reaper._organs:
			if organ.zone == AsterDamage.Zone.GRIP:
				sickles += 1
				_check(is_equal_approx(organ.max_hp, strength), "sickle matches combat health")
		_check(sickles == 2, "both sickles in viewer")
	var current := book._shot
	var dmg := current.stat(AsterRifleTuning.Path.DAMAGE)
	var pierce := current.stat(AsterRifleTuning.Path.PENETRATION)
	var expected := AsterDamage.after_armor(dmg, viewer.contact_armor, pierce)
	_check(AsterUI.amount(expected, 3) in book._impact.text, "hit armor " + book._title.text)
	_check(book._max_shot.disabled, "rifle has no ranks")
	book._projectile.select(6)
	book._projectile.item_selected.emit(6)
	var standard: AsterTurretTuning = book._shot
	_click(book._max_shot)
	_check(book._shot != standard and book._shot.upgrade_level(AsterTurretTuning.StingerPath.PENETRATION) == AsterTuning.MAX_LEVEL, "probe max")
	_click(book._max_shot)
	for i in book._sources.size():
		var entry: Dictionary = book._sources[i]
		book._projectile.select(i)
		book._projectile.item_selected.emit(i)
		_check(book._shot == entry.tuning, "direct hit " + entry.title)
		_check(book._max_shot.disabled == (entry.tab < 0), "direct hit upgrade availability " + entry.title)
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
	var old_state := root.disable_3d
	var film_visible := is_instance_valid(game.film) and bool(game.film.visible)
	_click(hud._codex_button)
	await _settle()
	book = hud._codex as Book
	_check(root.disable_3d and (not film_visible or not game.film.visible), "pause hides covered scene")
	_check(book != null and paused, "browser during pause")
	if book == null:
		quit(1)
		return
	_click(book._categories[Group.TURRETS])
	await _settle()
	_click(book._sheets[1])
	await _settle()
	_click(book._action)
	_check(game.combat_points == 0 and book._tuning.upgrade_level(book._path) == 1 and book._entry.tuning.upgrade_level(book._path) == 0, "pause sample independent")
	_key(KEY_ESCAPE)
	await _settle()
	_check(root.disable_3d == old_state and (not film_visible or game.film.visible), "pause restores covered scene")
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
	_check(book._action.disabled and book._action.text == "Не хватает %s" % AsterUI.count(book._quoted - game.combat_points), "insufficient funds")
	game.set_test_funds()
	var cost := 0
	for group in [Group.TURRETS, Group.WEAPONS]:
		book.select_group(group)
		for index in book._items.size():
			book.select_entry(index)
			book._select_sheet(1)
			await _settle()
			if book._entry.tab < 0:
				_check(not book._workshop.visible and not book._purchase, "no purchase path " + book._entry.title)
				continue
			var live := book._tuning
			_check(live in game._tunings and live == book._entry.tuning and book._purchase, "live binding " + book._entry.title)
			for path: int in book._branches:
				_click(book._branches[path].button)
				if group == Group.TURRETS and live.is_ammo(path):
					_check(terminal.armory_tab == AsterTuningPanel.AMMO_TAB and terminal.ammo_tab == AsterTuningPanel.AmmoTab.TURRETS
						and book._branch_title.text in terminal.card_for(live, path).caption.text, "shared turret ammunition")
				if group == Group.TURRETS and path == AsterTurretTuning.BulbaPath.AIR_MISSILES:
					await _capture("bulba-air-order")
				var price := live.upgrade_price(path)
				_check(terminal.accepts(live, path) and price == book._quoted, "terminal accepts " + book._entry.title)
				_check(book._action.text == "Улучшить   ·   %s" % AsterUI.count(price), "numeric order " + book._entry.title)
				var bo: int = game.combat_points
				_click(book._action)
				book._action.pressed.emit()
				_check(live.remaining(path) > 0 and not live.upgrade_level(path) and book._action.disabled, "one pending " + book._entry.title)
				_check(bo - game.combat_points == price - 1, "only one charge " + book._entry.title)
				cost += price - 1
			if book._entry.key == &"dreadnought":
				await _capture("install")
			live.advance_upgrades(60)
			book._process(1)
			for path: int in book._branches:
				_check(live.upgrade_level(path) == 1 and book._last_levels[path] == 1, "completed " + book._entry.title)
			if book._entry.key == &"stinger":
				await _capture("paid")
	await _transitions()
	_check(game.combat_points == 500000 - cost, "balanced receipt")
	_click(book._back)
	await _settle()
	_check(game.tuning_open and hud._codex == null and terminal.codex_button.has_focus(), "back to terminal")
	terminal.select_armory(AsterTuningPanel.REPAIR_TAB)
	await _settle()
	_click(terminal.codex_button)
	await _settle()
	book = hud._codex as Book
	_check(book._entry.key == &"repair" and book._purchase and book._tuning == player.repair_tuning, "repair tab opens live repair tool")
	book.select_group(Group.EQUIPMENT)
	book._select_sheet(1)
	await _settle()
	_check(book._entry.key == &"operator" and not book._purchase and not book._workshop.visible
		and terminal.armory_tab == AsterTuningPanel.REPAIR_TAB and game.combat_points == 500000 - cost, "KZ-05 read-only at terminal")
	_click(book._back)
	await _settle()
	terminal.select_armory(AsterTuningPanel.AMMO_TAB)
	terminal._ammo_panel.buttons[0].pressed.emit()
	_click(terminal.codex_button)
	await _settle()
	book = hud._codex as Book
	_check(book._contact.text == "Бронебойные патроны", "live ammunition caption under model")
	await _capture("enhanced")
	_check(book._entry.key == &"rifle" and book._tuning.stat(AsterRifleTuning.Path.DAMAGE) == 28 and "Бронебойные патроны" in str(book._entry.stats), "active weapon and live ammo from terminal")
	game.player_died()
	await _settle()
	_check(root.disable_3d == old_state and (not film_visible or game.film.visible), "forced close restores covered scene")
	_check(not game.tuning_open and hud._codex == null and not is_instance_valid(book), "forced close on death")
	current_scene = null
	game.free()
