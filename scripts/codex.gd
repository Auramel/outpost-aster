extends ColorRect

signal back_requested

const Catalog := preload("res://scripts/codex_catalog.gd")
const Viewer := preload("res://scripts/codex_viewer.gd")
const Group := Catalog.Group
const Products := Catalog.Products
const GOLD := AsterUI.WARNING
const STEEL := Color("#aab5bf")
const DECK := Color("#171c21")
const LINE := Color("#384149")
const NAMES := ["Жуки", "Оружие", "Турели", "Оснащение"]
const MOUSE_HINT := "ЛКМ  Вращение      ПКМ  Сдвиг      Колесо  Масштаб"
const TARGET_HINT := "Наведите на жука, чтобы увидеть броню и урон"

var _game: Node
var _covered_view: Viewport
var _covered_film: ColorRect
var _catalog: Catalog
var _station := false
var _group := 0
var _index := 0
var _selection := [0, 0, 0, 0]
var _entry: Dictionary
var _tuning: AsterTuning
var _samples := {}
var _maximum: AsterTuning
var _last_levels := []
var _refresh_left := 0.0

var _frame: VBoxContainer
var _categories: Array[Button]
var _wallet: Label
var _back: Button
var _list: VBoxContainer
var _list_scroll: ScrollContainer
var _items: Array[Button] = []
var _background: Control
var _viewer: Viewer
var _code: Label
var _title: Label
var _product_index: Label
var _category: Label
var _description: Label
var _contact: Label
var _spin: Button
var _ballistics: VBoxContainer
var _sources := []
var _projectile: OptionButton
var _max_shot: Button
var _shot: AsterTuning
var _impact: Label
var _armor: Label
var _aimed := false
var _info: ScrollContainer
var _stats_body: VBoxContainer
var _sheets: Array[Button]
var _fixed: HBoxContainer
var _max_button: Button
var _reset: Button
var _workshop: VBoxContainer
var _paths: VBoxContainer
var _branches: Dictionary
var _path := 0
var _branch_title: Label
var _branch_note: Label
var _price: Label
var _action: Button
var _quoted := 0
var _purchase := false

func open(game: Node = null, station := false) -> void:
	_game = game
	_station = station
	_catalog = Catalog.new(game)
	if _station:
		_game.fortification_tuning.upgraded.connect(_fortified)
	process_mode = Node.PROCESS_MODE_ALWAYS
	color = Color("#0b0e11")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame = AsterUI.column(self, 22)
	_frame.name = "Encyclopedia"
	resized.connect(_fit)
	_fit()
	_make_header()
	var main := _row(_frame, 24)
	main.size_flags_vertical = SIZE_EXPAND_FILL
	_list_scroll = AsterUI.scroll(main)
	_list_scroll.custom_minimum_size.x = 374
	_list_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_list = AsterUI.column(_list_scroll, 6)
	_list.size_flags_vertical = SIZE_SHRINK_BEGIN
	_make_stage(main)
	_make_inspector(main)
	_make_footer()
	var initial: int = Group.BUGS
	if _station:
		var tab: int = _game.hud._tuning.armory_tab
		if tab == AsterTuningPanel.AMMO_TAB and _game.hud._tuning.ammo_tab == AsterTuningPanel.AmmoTab.TURRETS:
			tab = AsterTurretTuning.Type.THRESHER
		initial = Group.TURRETS if tab < Catalog.FAMILIES.size() else Group.WEAPONS
		for i in _catalog.groups[initial].size():
			if _matches_tab(_catalog.groups[initial][i], tab):
				_selection[initial] = i
				break
	select_group(initial)
	_back.grab_focus()
	set_process(_station)
	visibility_changed.connect(_sync_background)
	_sync_background()

# The opaque book covers the entire viewport. Its rotating exhibit renders
# into its own SubViewport, independent of the menu or outpost camera.
func _sync_background() -> void:
	if not is_visible_in_tree():
		_restore_background()
		return
	var view := get_viewport()
	if not view.disable_3d:
		_covered_view = view
		view.disable_3d = true
	if is_instance_valid(_game) and is_instance_valid(_game.film) and _game.film.visible:
		_covered_film = _game.film
		_covered_film.hide()

func _restore_background() -> void:
	if is_instance_valid(_covered_view):
		_covered_view.disable_3d = false
	_covered_view = null
	if is_instance_valid(_covered_film):
		_covered_film.show()
	_covered_film = null

func _exit_tree() -> void:
	_restore_background()

func _matches_tab(record: Dictionary, tab: int) -> bool:
	if tab == AsterTuningPanel.AMMO_TAB:
		return record.kind == _game.player.weapons.primary
	return record.tab == tab

func _fit() -> void:
	# The normal game uses a 1080-unit canvas. Keep the three columns together
	# on wider monitors, and in the native-resolution test viewport.
	var bounds := Vector2(minf(size.x - 96, 2380), minf(size.y - 64, 1170))
	_frame.position = ((size - bounds) * .5).round()
	_frame.size = bounds

func _make_header() -> void:
	var bar := _row(_frame, 18)
	var tag := _row(bar, 16)
	tag.custom_minimum_size.x = 356
	_accent(tag, 40)
	_text(tag, "ЭНЦИКЛОПЕДИЯ", 37, AsterUI.INK, &"UIHeading")
	var titles := []
	for i in NAMES.size():
		titles.append("%s    %02d" % [NAMES[i], _catalog.groups[i].size()])
	var tabs := _row(bar)
	tabs.custom_minimum_size.x = 660
	_categories = AsterUI.tabs(tabs, titles, select_group)
	_categories[0].get_parent().size_flags_horizontal = SIZE_EXPAND_FILL
	for button in _categories:
		button.custom_minimum_size.y = 56
		button.add_theme_font_size_override(&"font_size", 23)
	_wallet = _text(bar, "", 21, GOLD, &"UIHeading")
	_wallet.size_flags_horizontal = SIZE_EXPAND_FILL
	_wallet.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_wallet.text = "Осада на паузе" if _game else ""
	_back = AsterUI.button(bar, "Назад    Esc", 50)
	_back.custom_minimum_size.x = 166
	_back.pressed.connect(close)

func _make_stage(parent: Control) -> void:
	var stage := PanelContainer.new()
	stage.add_theme_stylebox_override(&"panel", AsterUI.box(DECK, LINE, 0))
	stage.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(stage)
	_background = Control.new()
	_background.mouse_filter = MOUSE_FILTER_IGNORE
	stage.add_child(_background)
	var paint := GradientTexture2D.new()
	paint.gradient = Gradient.new()
	paint.gradient.colors = PackedColorArray([Color("#394955"), Color("#151b21")])
	paint.fill = GradientTexture2D.FILL_RADIAL
	paint.fill_from = Vector2(.5, .42)
	paint.fill_to = Vector2(.5, 1.0)
	paint.width = 512
	paint.height = 512
	_background.draw.connect(_draw_stage.bind(_background, paint))
	_background.resized.connect(_background.queue_redraw)
	var content := AsterUI.column(stage, 0)
	var heading := _pad(content, 26, 12)
	_code = _text(heading, "", 18, GOLD, &"UIHeading")
	_title = _text(heading, "", 48, AsterUI.INK, &"UIHeading")
	var identity := _row(heading, 20)
	identity.custom_minimum_size.y = 31
	_product_index = _text(identity, "", 19, GOLD, &"UIHeading")
	_category = _text(identity, "", 20, AsterUI.INK)
	_category.size_flags_horizontal = SIZE_EXPAND_FILL
	_category.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_viewer = Viewer.new()
	_viewer.balance = _catalog.balance
	_viewer.size_flags_vertical = SIZE_EXPAND_FILL
	content.add_child(_viewer)
	_viewer.contact_changed.connect(_on_contact)
	_contact = _text(content, "", 20, STEEL, &"UIHeading")
	_contact.custom_minimum_size.y = 46
	_contact.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_make_ballistics(content)
	_rule(content)
	var support := _pad(content, 26, 20, 7)
	support.custom_minimum_size.y = 118
	_text(support, "ТАКТИКА", 17, GOLD, &"UIHeading")
	_description = _text(support, "", 22)
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _draw_stage(surface: Control, paint: Texture2D) -> void:
	var box := surface.size
	surface.draw_texture_rect(paint, Rect2(Vector2.ZERO, box), false)
	var lower := box.y - (269.0 if _group == Group.BUGS else 215.0)
	var top := 139.0
	var mid := Vector2(box.x * .5, (top + lower) * .5).round()
	var grid := Color("#adc8e20b")
	for i in range(-floori(mid.x/48), floori(mid.x/48)+1):
		var x := mid.x + 48*i
		surface.draw_line(Vector2(x, 0), Vector2(x, box.y-158), grid)
	for i in range(-floori(mid.y/48), floori((box.y-158-mid.y)/48)+1):
		var y := mid.y + 48*i
		surface.draw_line(Vector2(0, y), Vector2(box.x, y), grid)
	var radius := minf(box.x, lower - top) * .435
	if radius <= 0:
		return
	surface.draw_arc(mid, radius, 0, TAU, 144, Color("#cadbe31e"), 1, true)
	for i in 72:
		var v := Vector2.from_angle(i * TAU / 72.0)
		surface.draw_line(mid + v * (radius + 4), mid + v * (radius + (16 if i % 9 == 0 else 8)), Color("#b2c9dc55"), 1.0, true)
	for at: Vector2 in [Vector2(24, top), Vector2(box.x - 24, top), Vector2(24, lower), Vector2(box.x - 24, lower)]:
		var dir := (mid - at).sign()
		surface.draw_line(at, at + Vector2(dir.x * 22, 0), Color("#adbdcb87"), 2)
		surface.draw_line(at, at + Vector2(0, dir.y * 22), Color("#adbdcb87"), 2)

# Direct damage only. Explosive rounds use area falloff and body armor, so
# they do not belong in this probe of the exact surface under the cursor.
func _make_ballistics(parent: Control) -> void:
	_ballistics = _pad(parent, 26, 7)
	var row := _row(_ballistics, 10)
	_projectile = OptionButton.new()
	_projectile.custom_minimum_size = Vector2(192, 40)
	_projectile.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_projectile.add_theme_font_size_override(&"font_size", 19)
	_projectile.tooltip_text = "Урон одного прямого попадания с учётом выбранной сборки. Горение и осколки не учитываются."
	row.add_child(_projectile)
	for record: Dictionary in _catalog.groups[Group.WEAPONS] + _catalog.groups[Group.TURRETS]:
		if record.key in [&"rifle", &"sniper", &"lmg", &"shotgun", &"knife", &"thresher", &"stinger", &"dragonfly"]:
			_sources.append(record)
			_projectile.add_item(record.title + (" · дробина" if record.key == &"shotgun" else ""))
	_projectile.item_selected.connect(_select_shot)
	_max_shot = AsterUI.button(row, "Макс.", 40)
	_max_shot.toggle_mode = true
	_max_shot.tooltip_text = "Рассчитать попадание со всеми улучшениями"
	_max_shot.pressed.connect(func() -> void: _select_shot(_projectile.selected))
	_armor = _text(row, "", 18, STEEL)
	_armor.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_armor.size_flags_horizontal = SIZE_EXPAND_FILL
	_impact = _text(row, "", 20, AsterUI.INK, &"UIHeading")
	_impact.custom_minimum_size.x = 205
	_impact.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

func _select_shot(id: int) -> void:
	var record: Dictionary = _sources[id]
	_max_shot.disabled = record.tab < 0
	if _max_shot.disabled:
		_max_shot.set_pressed_no_signal(false)
	_shot = _catalog.build(record, true) if _max_shot.button_pressed else _samples.get(record.key, record.tuning)
	_update_shot()

func _update_shot() -> void:
	if not _shot:
		return
	var damage: float = _shot.damage() if _shot is AsterTurretTuning else _shot.stat(AsterRifleTuning.Path.DAMAGE)
	var pierce: float = _shot.penetration() if _shot is AsterTurretTuning else _shot.stat(AsterRifleTuning.Path.PENETRATION)
	_armor.text = "Пробитие   %s" % AsterUI.amount(pierce)
	if _aimed:
		var net := AsterDamage.after_armor(damage, _viewer.contact_armor, pierce)
		var glanced := net <= damage * AsterDamage.MIN_FRACTION
		_impact.text = "%s   %s ед." % ["Рикошет" if glanced else "Урон", AsterUI.amount(net, 3)]
		_impact.add_theme_color_override(&"font_color", AsterUI.DANGER if glanced else AsterUI.READY)
	else:
		_impact.text = "До брони   %s ед." % AsterUI.amount(damage)
		_impact.add_theme_color_override(&"font_color", AsterUI.INK)

func _make_footer() -> void:
	var footer := _row(_frame, 14)
	var hint := _text(footer, "PgUp  /  PgDn     Смена записи", 18, STEEL)
	hint.custom_minimum_size.x = 384
	_text(footer, MOUSE_HINT, 18, STEEL).size_flags_horizontal = SIZE_EXPAND_FILL
	_spin = AsterUI.button(footer, "Автовращение", 45)
	_spin.toggle_mode = true
	_spin.custom_minimum_size.x = 205
	_spin.toggled.connect(_viewer.set_spinning)
	var reset := AsterUI.button(footer, "Сбросить вид", 45)
	reset.custom_minimum_size.x = 184
	reset.pressed.connect(_viewer.reset_view)

func _make_inspector(parent: Control) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 588
	panel.add_theme_stylebox_override(&"panel", AsterUI.box(DECK, LINE, 20))
	parent.add_child(panel)
	var readings := AsterUI.column(panel, 15)
	_sheets = AsterUI.tabs(readings, ["ТТХ", "Улучшения"], _select_sheet)
	for sheet in _sheets:
		sheet.custom_minimum_size.y = 48
	# The table starts at the same height on all products, even without upgrade tabs.
	_fixed = _row(readings, 16)
	_fixed.custom_minimum_size.y = _sheets[0].custom_minimum_size.y
	for edge in 2:
		if edge == 1:
			_text(_fixed, "Паспорт изделия", 20, STEEL, &"UIHeading")
		var line := _rule(_fixed)
		line.size_flags_horizontal = SIZE_EXPAND_FILL
		line.size_flags_vertical = SIZE_SHRINK_CENTER
	_info = AsterUI.scroll(readings)
	_info.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_stats_body = AsterUI.column(_info, 0)
	_stats_body.size_flags_vertical = SIZE_SHRINK_BEGIN
	_make_workshop(readings)
	var actions := _row(readings, 10)
	_reset = AsterUI.button(actions, "Сбросить примерку", 46)
	_reset.size_flags_horizontal = SIZE_EXPAND_FILL
	_reset.pressed.connect(_reset_sample)
	_max_button = AsterUI.button(actions, "Показать максимум", 46)
	_max_button.size_flags_horizontal = SIZE_EXPAND_FILL
	_max_button.toggle_mode = true
	_max_button.pressed.connect(_toggle_maximum)

func _make_workshop(readings: VBoxContainer) -> void:
	_workshop = AsterUI.column(readings, 9)
	var grid := AsterUI.scroll(_workshop)
	grid.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_paths = AsterUI.column(grid, 4)
	_paths.size_flags_vertical = SIZE_SHRINK_BEGIN
	_rule(_workshop)
	_branch_title = _text(_workshop, "", 24, AsterUI.INK, &"UIHeading")
	_branch_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_branch_note = _text(_workshop, "", 18, STEEL)
	_branch_note.custom_minimum_size.y = 68
	_branch_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_price = _text(_workshop, "", 19, GOLD)
	_price.custom_minimum_size.y = 31
	_action = AsterUI.button(_workshop, "", 54)
	_action.add_theme_stylebox_override(&"normal", AsterUI.box(Color("#4b3924"), GOLD))
	_action.add_theme_stylebox_override(&"hover", AsterUI.box(Color("#694b29"), GOLD))
	_action.add_theme_color_override(&"font_color", Color("#ffe4c1"))
	_action.pressed.connect(_upgrade)

func select_group(group: int) -> void:
	_group = group
	for i in _categories.size():
		_categories[i].set_pressed_no_signal(i == group)
	_ballistics.visible = group == Group.BUGS
	_background.queue_redraw()
	_clear(_list)
	_items.clear()
	for i in _catalog.groups[group].size():
		var entry: Dictionary = _catalog.groups[group][i]
		var item := AsterUI.button(_list, "", 88)
		item.toggle_mode = true
		item.add_theme_stylebox_override(&"normal", AsterUI.box(Color("#171c21"), LINE))
		var content := _row(item, 10)
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.offset_left = 7
		content.offset_right = -6
		var path := "res://assets/ui/codex/%s.png" % entry.key
		if group == Group.WEAPONS and entry.key != &"repair":
			path = "res://assets/ui/armory/%s.png" % entry.key
		var pic := AsterUI.picture(content, Vector2(107, 73), load(path) if ResourceLoader.exists(path) else null)
		pic.size_flags_vertical = SIZE_SHRINK_CENTER
		var captions := AsterUI.column(content, 2)
		captions.size_flags_vertical = SIZE_SHRINK_CENTER
		captions.mouse_filter = MOUSE_FILTER_IGNORE
		_text(captions, entry.title, 22, AsterUI.INK, &"UIHeading")
		var subtitle := _text(captions, entry.role, 17, STEEL)
		subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		item.pressed.connect(select_entry.bind(i))
		_items.append(item)
	select_entry(_selection[group])

func select_entry(index: int) -> void:
	_index = index
	_selection[_group] = index
	for i in _items.size():
		_items[i].set_pressed_no_signal(i == index)
	_list_scroll.ensure_control_visible(_items[index])
	_entry = _catalog.groups[_group][index]
	_show_identity()
	_description.text = _entry.summary
	var source: AsterTuning = _entry.get("tuning")
	var tunable: bool = source != null and _entry.tab >= 0
	_purchase = _station and tunable and _group != Group.EQUIPMENT
	if _purchase and not _turret_ammo_open():
		_sync_terminal()
	_tuning = source
	if tunable and not _purchase:
		if not _samples.has(_entry.key):
			_samples[_entry.key] = _catalog.build(_entry, false)
		_tuning = _samples[_entry.key]
	_max_button.set_pressed_no_signal(false)
	_maximum = null
	_max_button.get_parent().visible = tunable
	_reset.visible = not _purchase
	_sheets[0].get_parent().visible = tunable
	_fixed.visible = not tunable and _group != Group.BUGS
	_select_sheet(0)
	if not source and _group == Group.BUGS:
		_aimed = false
		_select_shot(_projectile.selected)
	_refresh_stats()
	_refresh_wallet()

func _show_identity() -> void:
	var role: String = _entry.role
	_product_index.text = ""
	_category.text = ""
	if _group == Group.BUGS:
		_title.text = _entry.title
	else:
		var product: Dictionary = _entry.product
		_title.text = Products.title(_entry.key)
		_category.text = product.category
		if not product.index.is_empty():
			_product_index.text = "ИЗДЕЛИЕ " + product.index
		if _group == Group.WEAPONS:
			role = product.role
		elif _group == Group.EQUIPMENT:
			role = "%s · %s" % [product.role, role]
	_code.text = "%02d  /  %02d     %s" % [_index + 1, _items.size(), role.to_upper()]
	_product_index.visible = not _product_index.text.is_empty()
	_category.visible = not _category.text.is_empty()

func _turret_ammo_open() -> bool:
	if not _station or _group != Group.TURRETS:
		return false
	var panel: AsterTuningPanel = _game.hud._tuning
	return panel.armory_tab == AsterTuningPanel.AMMO_TAB and panel.ammo_tab == AsterTuningPanel.AmmoTab.TURRETS

func _sync_terminal() -> void:
	var panel: AsterTuningPanel = _game.hud._tuning
	if panel.armory_tab != _entry.tab:
		panel.select_armory(_entry.tab)

func _select_sheet(index: int) -> void:
	if index == 1 and not _sheets[0].get_parent().visible:
		return
	for i in _sheets.size():
		_sheets[i].set_pressed_no_signal(i == index)
	_workshop.visible = index == 1
	_info.visible = index == 0
	_info.scroll_vertical = 0
	if index == 1:
		if _max_button.button_pressed:
			_max_button.set_pressed_no_signal(false)
			_refresh_stats()
		_build_branches()

func _toggle_maximum() -> void:
	if _max_button.button_pressed:
		_select_sheet(0)
		if _maximum == null:
			_maximum = _catalog.build(_entry, true)
	_refresh_stats()

func _reset_sample() -> void:
	if _purchase:
		return
	_samples.erase(_entry.key)
	var in_workshop := _workshop.visible
	select_entry(_index)
	if in_workshop:
		_select_sheet(1)

func _on_contact(words: String) -> void:
	if not _tuning and _group == Group.EQUIPMENT:
		_contact.text = "Штатная комплектация"
		_contact.add_theme_color_override(&"font_color", STEEL)
		return
	if not _tuning:
		_aimed = not words.is_empty()
		_update_shot()
		_contact.text = TARGET_HINT if words.is_empty() else words
		_contact.add_theme_color_override(&"font_color", STEEL if words.is_empty() else GOLD)
		return
	var current := Catalog.levels(_tuning)
	var installed := 0
	var total := 0
	for p in current.size():
		installed += current[p]
		total += _tuning.level_cap(p)
	if _group == Group.WEAPONS and _entry.kind >= 0 and _entry.kind < Catalog.Weapons.Kind.KNIFE:
		_contact.text = Catalog.Weapons.Ammo.NAMES[_entry.kind] if _tuning.enhanced else "Штатные боеприпасы"
	elif total == 0:
		_contact.text = "Штатное снаряжение"
	elif _max_button.button_pressed:
		_contact.text = "Максимальная комплектация   ·   Предпросмотр"
	elif _purchase:
		_contact.text = "Установлено улучшений   ·   %d / %d" % [installed, total]
	else:
		_contact.text = "Примерка   ·   Установлено %d / %d   ·   Без списания" % [installed, total]
	_contact.add_theme_color_override(&"font_color", GOLD if _max_button.button_pressed else STEEL)

func _refresh_stats() -> void:
	var maximum := _max_button.button_pressed
	var selected := _maximum if maximum else _tuning
	_last_levels = Catalog.levels(_tuning)
	_max_button.text = "Текущая сборка" if maximum else "Показать максимум"
	_reset.disabled = not maximum and _last_levels == Catalog.levels(_entry.get("tuning"))
	_on_contact("")
	_viewer.exhibit(_group, _entry.key, Catalog.levels(selected))
	_clear(_stats_body)
	var before := []
	if _tuning and (maximum or _last_levels != Catalog.levels(_entry.tuning)):
		before = _catalog.stats(_entry, _tuning if maximum else _entry.tuning)
	_heading("Характеристики" if before.is_empty() else ("Сейчас  →  Максимум" if maximum else "Исходные  →  Примерка"))
	var stats := _catalog.stats(_entry, selected)
	for i in stats.size():
		var pair: Array = stats[i]
		var prior: String = before[i][1] if not before.is_empty() and before[i][1] != pair[1] else ""
		_stat(pair[0], pair[1], prior)
	_heading(["Броня и уязвимости", "Снаряжение", "Оснащение", "Эксплуатация"][_group])
	for pair: Array in _entry.details:
		_stat(pair[0], pair[1], "", true)

func _heading(words: String) -> void:
	var row := _row(_stats_body, 12)
	row.custom_minimum_size.y = 49
	_accent(row, 21)
	_text(row, words.to_upper(), 21, AsterUI.INK, &"UIHeading")
	_rule(_stats_body)

func _stat(field: String, value: String, prior := "", detail := false) -> void:
	var row := _row(_stats_body, 10)
	row.custom_minimum_size.y = 36 if _group != Group.BUGS else 38
	var label := _text(row, field, 19 if detail else 20, STEEL)
	label.custom_minimum_size.x = 170 if detail else 0
	if detail:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		label.size_flags_horizontal = SIZE_EXPAND_FILL
	if not prior.is_empty():
		_text(row, prior + "   →", 18, STEEL)
	var color := AsterUI.READY if not prior.is_empty() else GOLD if field == "Базовая награда" else AsterUI.INK
	var number := _text(row, value, 19 if detail else 21, color, &"UIHeading" if detail else &"UIValue")
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if detail:
		number.size_flags_horizontal = SIZE_EXPAND_FILL
		number.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if value.length() > 32:
			row.custom_minimum_size.y = 58
	_rule(_stats_body)

func _build_branches() -> void:
	_clear(_paths)
	_paths.get_parent().scroll_vertical = 0
	_branches.clear()
	var row := _row(_paths, 4)
	row.custom_minimum_size.y = 34
	_text(row, "    Ветка", 18, STEEL).size_flags_horizontal = SIZE_EXPAND_FILL
	for word: String in ["Сейчас", "След.", "Макс."]:
		_figure_cell(row, word, true)
	for path in _tuning.path_count():
		if _tuning.level_cap(path) <= 0:
			continue
		var button := AsterUI.button(_paths, "", 50)
		button.toggle_mode = true
		var line := _row(button, 4)
		line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		line.offset_left = 6
		var ring := AsterStatusRing.new()
		ring.custom_minimum_size = Vector2(44, 44)
		ring.size_flags_vertical = SIZE_SHRINK_CENTER
		ring.text_size = 16
		line.add_child(ring)
		var heading := _text(line, _entry.fields[path][0], 18, AsterUI.INK, &"UIHeading")
		heading.size_flags_horizontal = SIZE_EXPAND_FILL
		heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var figures := []
		for i in 3:
			figures.append(_figure_cell(line, "", false))
		_branches[path] = {"button": button, "ring": ring, "figures": figures, "heading": heading}
		button.pressed.connect(_choose_path.bind(path))
	_choose_path(AsterTurretTuning.Path.SPECIAL_AMMO if _turret_ammo_open() else _branches.keys()[0])

func _figure_cell(parent: Control, words: String, header: bool) -> Label:
	var cell := _text(parent, words, 17 if header else 19, STEEL, &"UIHeading")
	cell.custom_minimum_size.x = 84
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return cell

func _choose_path(path: int) -> void:
	_path = path
	if _purchase and _group == Group.TURRETS:
		if _tuning.is_ammo(path):
			if not _turret_ammo_open():
				var panel: AsterTuningPanel = _game.hud._tuning
				panel.select_armory(AsterTuningPanel.AMMO_TAB, AsterTuningPanel.AmmoTab.TURRETS)
		else:
			_sync_terminal()
	for p: int in _branches:
		_branches[p].button.set_pressed_no_signal(path == p)
	_refresh_order()

func _refresh_order() -> void:
	for path: int in _branches:
		var row: Dictionary = _branches[path]
		if _tuning is AsterTurretTuning and _tuning.dual_launch() and path == AsterTurretTuning.BulbaPath.SALVO_SIZE:
			row.heading.text = "Интервал пуска, с"
		var rank := _tuning.upgrade_level(path)
		var cap := _tuning.level_cap(path)
		var next := mini(rank + 1, cap)
		row.ring.update_value(float(rank) / cap, "%d/%d" % [rank, cap], AsterUI.READY if rank == cap else AsterUI.INK)
		var left := _tuning.remaining(path)
		for i in 3:
			var figure: Label = row.figures[i]
			var level: int = [rank, next, cap][i]
			figure.text = Catalog.figure(_tuning, path, level, _entry.fields[path][1])
			if i == 1 and (rank == cap or left > 0):
				figure.text = "—" if rank == cap else AsterUI.timer(left)
			var color := AsterUI.INK if i == 0 else STEEL
			if i == 1 and rank < cap:
				color = GOLD if left > 0 else AsterUI.READY
			figure.add_theme_color_override(&"font_color", color)
	_branch_title.text = _branches[_path].heading.text
	_branch_note.text = "Выберите ветку, чтобы примерить следующий ранг. Покупки доступны в боевом терминале."
	if _group == Group.EQUIPMENT:
		_branch_note.text = "Здесь можно примерить улучшения. Для установки откройте терминал базы."
	if _purchase:
		_branch_note.text = "После установки улучшение действует на все турели этого семейства." if _group == Group.TURRETS else "Улучшение вступит в силу после установки. Другие ветки можно улучшать одновременно."
	if _group == Group.TURRETS and _path == AsterTurretTuning.Path.SPECIAL_AMMO:
		_branch_title.text = AsterTuningPanel.AMMO_TITLES[_entry.tab]
		_branch_note.text = AsterTuningPanel.payload_effect(_entry.tab, _catalog.balance)
	elif _group == Group.TURRETS and _path == AsterTurretTuning.BulbaPath.AIR_MISSILES:
		_branch_title.text = AsterTuningPanel.AIR_AMMO
		_branch_note.text = AsterTuningPanel.AIR_EFFECT
	var remaining := _tuning.remaining(_path)
	_quoted = _tuning.upgrade_price(_path)
	var cost := AsterUI.count(_quoted)
	var shortfall: bool = _purchase and _quoted > int(_game.combat_points)
	_action.disabled = remaining > 0 or _quoted == 0 or shortfall
	_price.text = ""
	if remaining > 0:
		_action.text = "Установка   ·   %s" % AsterUI.timer(remaining)
	elif _quoted == 0:
		_action.text = "Максимальный ранг"
	else:
		_price.text = "Стоимость   %s     ·     Монтаж   %s с" % [cost, AsterUI.amount(_tuning.upgrade_time(_path))]
		if shortfall:
			_action.text = "Не хватает %s" % AsterUI.count(_quoted - _game.combat_points)
		else:
			_action.text = "Улучшить   ·   %s" % cost if _purchase else "Примерить следующий ранг"

func _upgrade() -> void:
	if not is_visible_in_tree() or not _workshop.visible or _action.disabled:
		return
	if _quoted == _tuning.upgrade_price(_path):
		if _purchase:
			_game.purchase_tuning(_tuning, _path)
		else:
			_tuning.apply_upgrade(_path)
	_refresh_order()
	_refresh_wallet()
	if _last_levels != Catalog.levels(_tuning):
		_refresh_stats()

func _refresh_wallet() -> void:
	if _station:
		_wallet.text = "Осада идёт     ·     %s" % AsterUI.count(_game.combat_points)

func _fortified(_branch: int, _level: int) -> void:
	if _group == Group.TURRETS:
		_refresh_stats()

func _process(delta: float) -> void:
	_refresh_left -= delta
	if _refresh_left > 0:
		return
	_refresh_left = .15
	_refresh_wallet()
	if _group == Group.BUGS:
		_update_shot()
	if _tuning and _last_levels != Catalog.levels(_tuning):
		_refresh_stats()
	if _workshop.visible:
		_refresh_order()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo or AsterSettings.display_pending(get_window()):
		return
	match event.keycode:
		KEY_ESCAPE:
			close()
		KEY_PAGEUP, KEY_PAGEDOWN:
			var step := 1 if event.keycode == KEY_PAGEDOWN else -1
			select_entry(posmod(_index + step, _items.size()))
			_items[_index].grab_focus()
		_:
			return
	get_viewport().set_input_as_handled()

func close() -> void:
	hide()
	back_requested.emit()
	queue_free()

static func _text(parent: Control, words: String, points: int, color := AsterUI.INK, weight := &"Label") -> Label:
	var label := AsterUI.label(parent, words, points, color, weight)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label

static func _row(parent: Control, gap := 0) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", gap)
	row.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(row)
	return row

static func _pad(parent: Control, x: int, y: int, gap := 0) -> VBoxContainer:
	var pad := MarginContainer.new()
	pad.add_theme_constant_override(&"margin_left", x)
	pad.add_theme_constant_override(&"margin_right", x)
	pad.add_theme_constant_override(&"margin_top", y)
	pad.add_theme_constant_override(&"margin_bottom", y)
	parent.add_child(pad)
	return AsterUI.column(pad, gap)

static func _accent(parent: Control, height: int) -> void:
	var stripe := ColorRect.new()
	stripe.color = GOLD
	stripe.custom_minimum_size = Vector2(4, height)
	stripe.size_flags_vertical = SIZE_SHRINK_CENTER
	stripe.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(stripe)

static func _rule(parent: Control) -> ColorRect:
	var line := ColorRect.new()
	line.color = LINE
	line.custom_minimum_size.y = 1
	line.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(line)
	return line

static func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
