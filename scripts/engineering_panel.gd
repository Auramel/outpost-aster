class_name AsterEngineeringPanel
extends VBoxContainer

signal changed

enum Section { FORTIFICATIONS, ROBOTS, STATION }

const Icons = preload("res://scripts/terminal_icons.gd")
const Glyph = Icons.Glyph

var _game: Node
var _engineering: AsterEngineering
var _appearance: Control
var _factory: HBoxContainer
var _construction_grid: GridContainer
var _construction_mode := false
var _status: Label
var _jobs: Label
var _progress: Label
var _order: Button
var _site_buttons: Dictionary[int, Button] = {}
var _selected_sites := PackedInt32Array()
var _selected_details: Array[Label] = []
var _site_orders: Array[Button] = []
var _counts: Array[Label] = []
var _auto: HBoxContainer

func setup(game: Node, appearance: Control) -> void:
	_game = game
	_engineering = game.engineering
	_appearance = appearance
	add_theme_constant_override(&"separation", 10)
	_factory = HBoxContainer.new()
	add_child(_factory)
	_status = _appearance._label(_factory, "", 19, _appearance.INK)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_order = _appearance._button(_factory, "")
	Icons.button(_order, Icons.ROBOT, 38)
	_order.pressed.connect(_order_robot)
	_jobs = _appearance._label(self, "", 16, _appearance.MUTED)
	_jobs.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_progress = _appearance._label(self, "", 16, _appearance.AMBER)
	_progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_construction_grid = GridContainer.new()
	var grid := _construction_grid
	grid.columns = 4
	grid.add_theme_constant_override(&"h_separation", 14)
	grid.add_theme_constant_override(&"v_separation", 6)
	add_child(grid)
	for kind in range(AsterTurretTuning.Type.DREADNOUGHT):
		var unit := HBoxContainer.new()
		grid.add_child(unit)
		Icons.image(unit, Icons.TURRETS[kind], Vector2(45, 30))
		var name_label: Label = _appearance._label(unit, AsterTurretTuning.TITLES[kind], 18, _appearance.INK)
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_counts.append(_appearance._label(grid, "", 16, _appearance.MUTED))
		var picker := VBoxContainer.new()
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(picker)
		var slots := HBoxContainer.new()
		slots.add_theme_constant_override(&"separation", 5)
		picker.add_child(slots)
		for site: AsterTurretSite in game.turret_sites:
			if site.type != kind:
				continue
			var choice: Button = _appearance._button(slots, str(site.ordinal))
			choice.toggle_mode = true
			choice.custom_minimum_size = Vector2(48, 36)
			choice.add_theme_font_size_override(&"font_size", 16)
			choice.pressed.connect(_select_site.bind(site))
			_site_buttons[site.slot] = choice
		_selected_details.append(_appearance._label(picker, "", 15, _appearance.MUTED))
		_selected_sites.append(-1)
		var button: Button = _appearance._button(grid, "")
		Icons.button(button, Icons.glyph(Glyph.BUILD))
		button.pressed.connect(_order_turret.bind(kind))
		_site_orders.append(button)
		var has_sites := slots.get_child_count() > 0
		unit.visible = has_sites
		_counts[kind].visible = has_sites
		picker.visible = has_sites
		button.visible = has_sites
	_auto = HBoxContainer.new()
	_auto.add_theme_constant_override(&"separation", 12)
	add_child(_auto)
	var toggle := CheckButton.new()
	toggle.text = "Автовосполнение"
	Icons.button(toggle, Icons.glyph(Glyph.AUTOMATION))
	toggle.button_pressed = _engineering.auto_enabled
	toggle.toggled.connect(func(value: bool) -> void: _engineering.auto_enabled = value)
	_auto.add_child(toggle)
	var target := _number("Цель КСМ", int(game.balance.engineer_limit), _engineering.auto_target)
	target.value_changed.connect(func(value: float) -> void: _engineering.auto_target = int(value))
	var reserve := _number("Резерв КО", 999999, _engineering.auto_reserve)
	reserve.value_changed.connect(func(value: float) -> void: _engineering.auto_reserve = int(value))

func set_construction_mode(enabled: bool) -> void:
	_construction_mode = enabled
	_factory.visible = not enabled
	_construction_grid.visible = enabled
	_jobs.hide()
	_progress.hide()
	_auto.hide()

func _number(label: String, limit: int, value: int) -> SpinBox:
	_appearance._label(_auto, label, 16, _appearance.MUTED)
	var field := SpinBox.new()
	field.max_value = limit
	field.value = value
	field.update_on_text_changed = true
	field.get_line_edit().context_menu_enabled = false
	field.custom_minimum_size.x = 106
	_auto.add_child(field)
	return field

func _order_robot() -> void:
	if _game.purchase_engineer():
		changed.emit()

func _order_turret(kind: int) -> void:
	if _game.purchase_site(_selected_sites[kind]):
		changed.emit()

func _select_site(site: AsterTurretSite) -> void:
	if not is_instance_valid(site.turret) and not site.building:
		_selected_sites[site.type] = site.slot
	_refresh_sites()

func _update_buttons() -> void:
	for kind in range(_site_orders.size()):
		var cost: int = _game.balance.construction_prices[kind]
		_site_orders[kind].text = "Построить · %d КО" % cost
		_site_orders[kind].disabled = _selected_sites[kind] < 0 or _game.command_points < cost

func refresh() -> void:
	if _construction_mode:
		_refresh_sites()
	else:
		_refresh_station()

func _refresh_station() -> void:
	var robots := _engineering.robots
	var orders := _engineering.orders
	var station := _engineering.station_tuning
	var cost := roundi(station.stat(AsterEngineeringTuning.Station.PRICE))
	_status.text = "КСМ %d/%d · В производстве %d · В очереди %d" % [robots.size(), _game.balance.engineer_limit, int(not orders.is_empty()), maxi(0, orders.size() - 1)]
	if not orders.is_empty():
		_status.text += " · Готовность через %.1f с" % _engineering.production_left
	_order.text = "Заказать КСМ · %d КО" % cost
	_order.disabled = _engineering.population() >= _game.balance.engineer_limit or _game.command_points < cost
	var jobs := PackedStringArray()
	for robot in robots:
		var duty := "Резерв"
		if is_instance_valid(robot.assignment):
			duty = ("%s %s" % ["Строит" if robot.assignment is AsterTurretSite else "Ремонтирует", robot.assignment.title]) if robot.working else ("В пути · %s" % robot.assignment.title)
		elif robot.servicing:
			duty = "К станции обслуживания"
		jobs.append("%s · %s" % [robot.title, duty])
	_jobs.text = "  /  ".join(jobs)
	_jobs.visible = not jobs.is_empty()
	_auto.visible = station.upgrade_level(AsterEngineeringTuning.Station.AUTOMATION) > 0

func _refresh_sites() -> void:
	var construction := PackedStringArray()
	for site: AsterTurretSite in _game.active_sites:
		var progress := "%d%%" % floori(site.progress * 100.0) if site.can_build() else "Ждёт ремонта стены"
		construction.append("Т-%d/%d · %s" % [site.type + 1, site.ordinal, progress])
	_progress.text = "  /  ".join(construction)
	_progress.visible = not construction.is_empty()
	for kind in range(_site_orders.size()):
		var previous := _selected_sites[kind]
		var selected := -1
		var first_free := -1
		var first_ready := -1
		var free := 0
		var built := 0
		var building := 0
		for site: AsterTurretSite in _game.turret_sites:
			if site.type != kind:
				continue
			var available := not is_instance_valid(site.turret) and not site.building
			var ready := site.can_build()
			var choice := _site_buttons[site.slot]
			var description := "Свободна"
			var state := Glyph.PLUS
			if site.building:
				building += 1
				description = "Строится, %d%%" % floori(site.progress * 100.0) if ready else "Ждёт ремонта стены"
				state = Glyph.CLOCK
			elif is_instance_valid(site.turret):
				built += 1
				description = "Восстановление" if site.turret.rebuilding else "Установлена"
				state = Glyph.REPAIR if site.turret.rebuilding else Glyph.SHIELD
			else:
				free += 1
				if not ready:
					description = "Нужен ремонт стены"
					state = Glyph.REPAIR
			choice.accessibility_name = "Площадка %d · %s" % [site.ordinal, description]
			choice.disabled = not available
			var icon := Icons.glyph(state)
			if choice.icon != icon:
				Icons.button(choice, icon, 18)
			if available:
				if first_free < 0:
					first_free = site.slot
				if first_ready < 0 and ready:
					first_ready = site.slot
				if site.slot == previous:
					selected = site.slot
		if selected < 0:
			selected = first_ready if first_ready >= 0 else first_free
		_selected_sites[kind] = selected
		for site: AsterTurretSite in _game.turret_sites:
			if site.type == kind:
				_site_buttons[site.slot].set_pressed_no_signal(site.slot == selected)
		_selected_details[kind].text = _site_buttons[selected].accessibility_name if selected >= 0 else "Свободных площадок нет"
		_counts[kind].text = "Установок %d · Стройка %d · Свободно %d" % [built, building, free]
	_update_buttons()
