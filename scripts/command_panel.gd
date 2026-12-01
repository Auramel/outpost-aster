class_name AsterCommandPanel
extends ColorRect

enum Tab { MAP, STATUS, FIRE_SUPPORT }

class TacticalMap extends Control:
	signal selected(point: Vector2)

	const BOUNDS := Rect2(Vector2(-AsterTerrain.ARENA_EDGE, -AsterTerrain.ARENA_EDGE),
		Vector2(AsterTerrain.ARENA_EDGE * 2.0, AsterTerrain.ARENA_EDGE + AsterTerrain.FAR_EDGE))
	const GRID := Color("#78b7cf34")
	const BASE := Color("#85e3ef")
	const CONTACT := Color("#ff665f")
	const DESIGNATION := Color("#ffc77b")
	static var _base_layer: ImageTexture

	var game: Node
	var contacts: PackedVector2Array
	var designation := Vector2.INF
	var targeting := false

	func _ready() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		resized.connect(queue_redraw)

	func _plot() -> Rect2:
		var inside := size - Vector2(38, 36)
		var landscape := Vector2(BOUNDS.size.y, BOUNDS.size.x)
		var zoom := minf(inside.x / landscape.x, inside.y / landscape.y)
		var dimensions := landscape * maxf(0.0, zoom)
		return Rect2((size - dimensions) * 0.5, dimensions)

	func _pixel(at: Vector2, plot: Rect2) -> Vector2:
		var relative := (at - BOUNDS.position) / BOUNDS.size
		return plot.position + Vector2(relative.y, relative.x) * plot.size

	func _world(at: Vector2, plot: Rect2) -> Vector2:
		var relative := (at - plot.position) / plot.size
		return BOUNDS.position + Vector2(relative.y, relative.x) * BOUNDS.size

	func _gui_input(event: InputEvent) -> void:
		if targeting and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var plot := _plot()
			if plot.has_point(event.position):
				selected.emit(_world(event.position, plot))
				accept_event()

	func _draw() -> void:
		if not is_instance_valid(game):
			return
		var plot := _plot()
		if plot.size.x <= 0.0:
			return
		if _base_layer == null:
			_base_layer = _terrain_image()
		draw_rect(Rect2(Vector2.ZERO, size), Color("#101c28"))
		draw_texture_rect(_base_layer, plot, false)
		draw_rect(plot, Color("#6f95a9"), false, 1.0)
		var font := get_theme_default_font()
		for x in range(-75, 76, 25):
			var row := _pixel(Vector2(x, BOUNDS.position.y), plot)
			draw_line(row, Vector2(plot.end.x, row.y), GRID, 1.0)
			draw_string(font, row + Vector2(-18, 4), str(x), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, BASE)
		for z in range(-75, 176, 25):
			var column := _pixel(Vector2(BOUNDS.end.x, z), plot)
			draw_line(column, Vector2(column.x, plot.position.y), GRID, 1.0)
			draw_string(font, column + Vector2(-9, 13), str(z), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, BASE)
		var fort := Rect2(_pixel(Vector2(-14, -19), plot), Vector2.ZERO)
		fort = fort.expand(_pixel(Vector2(14, AsterTerrain.FRONT_Z), plot))
		draw_rect(fort, Color("#163649"))
		draw_rect(fort, BASE, false, 1.4)
		for wall: AsterStructure in game.walls:
			var at := _pixel(Vector2(wall.position.x, wall.position.z), plot)
			draw_line(at - Vector2(0, 3), at + Vector2(0, 3), BASE if wall.hp > 0.0 else Color("#49606c"), 2.0)
		for turret: AsterTurret in game.turrets:
			if not turret.rebuilding:
				draw_circle(_pixel(Vector2(turret.global_position.x, turret.global_position.z), plot), 2.0, BASE, true, -1.0, true)
		draw_string(font, fort.position + Vector2(0.0, -7.0), "ФОРПОСТ АСТЕР", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, BASE)
		for contact in contacts:
			if AsterOrbitalStrike.in_map(contact):
				draw_circle(_pixel(contact, plot), 3.0, CONTACT, true, -1.0, true)
		var operator: Vector3 = game.player.global_position
		if AsterOrbitalStrike.in_map(Vector2(operator.x, operator.z)):
			var own := _pixel(Vector2(operator.x, operator.z), plot)
			draw_circle(own, 4.5, Color("#0b1821"), true, -1.0, true)
			draw_arc(own, 4.0, 0.0, TAU, 16, Color.WHITE, 1.4, true)
		if designation.is_finite():
			_draw_designation(plot)

	func _draw_designation(plot: Rect2) -> void:
		var center := _pixel(designation, plot)
		var radius: float = game.balance.orbital_radius * plot.size.x / BOUNDS.size.y
		var disk := PackedVector2Array()
		for index in range(128):
			disk.append(center + Vector2.from_angle(index * TAU / 128.0) * radius)
		var outline := PackedVector2Array([plot.position, Vector2(plot.end.x, plot.position.y),
			plot.end, Vector2(plot.position.x, plot.end.y)])
		for band in Geometry2D.intersect_polygons(disk, outline):
			draw_colored_polygon(band, Color("#f7b25927"))
		for index in range(disk.size()):
			var next := (index + 1) % disk.size()
			if plot.has_point(disk[index]) and plot.has_point(disk[next]):
				draw_line(disk[index], disk[next], DESIGNATION, 1.6, true)
		draw_arc(center, 9.0, 0.0, TAU, 24, DESIGNATION, 2.0, true)
		draw_line(center - Vector2(16, 0), center + Vector2(16, 0), DESIGNATION, 1.0)
		draw_line(center - Vector2(0, 16), center + Vector2(0, 16), DESIGNATION, 1.0)

	static func _terrain_image() -> ImageTexture:
		var image := Image.create_empty(288, 184, false, Image.FORMAT_RGB8)
		var shade := Color("#162939")
		var ridge := Color("#63776f")
		for y in range(image.get_height()):
			var local_x := BOUNDS.position.x + y * BOUNDS.size.x / (image.get_height() - 1)
			for x in range(image.get_width()):
				var z := BOUNDS.position.y + x * BOUNDS.size.y / (image.get_width() - 1)
				var height := AsterTerrain.surface_height(local_x, z)
				var neighbor := AsterTerrain.surface_height(local_x + 1.0, z + 1.0)
				var color := shade.lerp(ridge, smoothstep(-3.0, 24.0, height) * 0.88)
				if floori(height / 2.25) != floori(neighbor / 2.25):
					color = color.lightened(0.12)
				image.set_pixel(x, y, color)
		return ImageTexture.create_from_image(image)

var game: Node
var _appearance: AsterHUD
var _tabs: Array[Button] = []
var _tab := Tab.MAP
var _map_page: HBoxContainer
var _map: TacticalMap
var _fire_controls: VBoxContainer
var _objects: RichTextLabel
var _guns: RichTextLabel
var _robots: RichTextLabel
var _drones: RichTextLabel
var _status_page: VBoxContainer
var _funds: Label
var _contact_count: Label
var _barrage_details: Label
var _barrage_button: Button
var _strike_details: Label
var _strike_button: Button
var _close: Button
var _selection := Vector2.INF
var _refresh_delay := 0.0

func setup(owner_game: Node, appearance: AsterHUD) -> void:
	game = owner_game
	_appearance = appearance
	color = Color("#08111bf0")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var border := MarginContainer.new()
	add_child(border)
	border.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		border.add_theme_constant_override("margin_" + side, 33)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", _appearance._style(Color("#132433"), Color("#475e72"), 1, 0, 23))
	border.add_child(panel)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override(&"separation", 15)
	panel.add_child(layout)
	var header := HBoxContainer.new()
	header.add_theme_constant_override(&"separation", 12)
	layout.add_child(header)
	var title := _appearance._label(header, "Командирский терминал", 27, AsterHUD.INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_funds = _appearance._label(header, "", 20, AsterHUD.AMBER)
	_funds.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_close = _appearance._button(header, "Закрыть · Esc")
	_close.pressed.connect(func() -> void: game.set_tuning(false))
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override(&"separation", 8)
	layout.add_child(tabs)
	var icons := preload("res://scripts/terminal_icons.gd")
	for index in Tab.size():
		var button := _appearance._button(tabs, ["Карта", "Состояние базы", "Огневая поддержка"][index])
		button.toggle_mode = true
		icons.button(button, icons.glyph([icons.Glyph.TARGET, icons.Glyph.FORTIFY, icons.Glyph.BARRAGE][index]))
		button.pressed.connect(_select_tab.bind(index))
		_tabs.append(button)
	_build_map_page(layout)
	_status_page = VBoxContainer.new()
	_status_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status_page.add_theme_constant_override(&"separation", 12)
	layout.add_child(_status_page)
	var objects := HBoxContainer.new()
	objects.size_flags_vertical = Control.SIZE_EXPAND_FILL
	objects.size_flags_stretch_ratio = 2.25
	objects.add_theme_constant_override(&"separation", 12)
	_status_page.add_child(objects)
	_objects = _status_column(objects, "Укрепления и тыл")
	_guns = _status_column(objects, "Огневые установки")
	_appearance._label(_status_page, "Текущие задачи", 23, AsterHUD.INK)
	var engineering := HBoxContainer.new()
	engineering.size_flags_vertical = Control.SIZE_EXPAND_FILL
	engineering.add_theme_constant_override(&"separation", 12)
	_status_page.add_child(engineering)
	_robots = _status_column(engineering, "КСМ")
	_drones = _status_column(engineering, "Дроны снабжения")
	hide()

func _build_map_page(layout: Container) -> void:
	_map_page = HBoxContainer.new()
	_map_page.add_theme_constant_override(&"separation", 19)
	_map_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(_map_page)
	_map = TacticalMap.new()
	_map.game = game
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.selected.connect(_set_point)
	_map_page.add_child(_map)
	var controls := VBoxContainer.new()
	controls.custom_minimum_size.x = 335.0
	controls.add_theme_constant_override(&"separation", 12)
	_map_page.add_child(controls)
	_appearance._label(controls, "Обстановка на местности", 23, AsterHUD.INK)
	_contact_count = _appearance._label(controls, "", 18, AsterHUD.ACTIVE)
	_appearance._label(controls, "●  Жук в поле зрения турелей", 17, Color("#ff918a"))
	_appearance._label(controls, "○  Оператор", 17, AsterHUD.MUTED)
	_appearance._label(controls, "■  Форпост и огневые точки", 17, AsterHUD.ACTIVE)
	_fire_controls = VBoxContainer.new()
	_fire_controls.add_theme_constant_override(&"separation", 9)
	controls.add_child(_fire_controls)
	_fire_controls.add_child(HSeparator.new())
	_appearance._label(_fire_controls, "Батарея «Дредноут»", 22, AsterHUD.INK)
	_barrage_details = _appearance._label(_fire_controls, "", 16, AsterHUD.MUTED)
	_barrage_button = _appearance._button(_fire_controls, "Вызвать залп")
	_barrage_button.pressed.connect(func() -> void: game.purchase_support())
	_fire_controls.add_child(HSeparator.new())
	_appearance._label(_fire_controls, "Орбитальный удар", 22, AsterHUD.INK)
	_strike_details = _appearance._label(_fire_controls, "", 16, AsterHUD.MUTED)
	_strike_button = _appearance._button(_fire_controls, "Подтвердить удар")
	_strike_button.pressed.connect(func() -> void: game.purchase_orbital(_selection))

func _status_column(parent: HBoxContainer, title: String) -> RichTextLabel:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", _appearance._style(Color("#152b3d"), Color("#31495c"), 1, 0, 12))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 7)
	panel.add_child(column)
	_appearance._label(column, title, 23, AsterHUD.ACTIVE)
	var rows := RichTextLabel.new()
	rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.bbcode_enabled = true
	rows.add_theme_color_override(&"default_color", AsterHUD.INK)
	rows.add_theme_font_size_override(&"normal_font_size", 18)
	rows.add_theme_constant_override(&"line_separation", 5)
	column.add_child(rows)
	return rows

func show_menu() -> void:
	_selection = Vector2.INF
	show()
	_select_tab(Tab.MAP)
	_close.grab_focus()

func _select_tab(index: Tab) -> void:
	_tab = index
	_map_page.visible = index != Tab.STATUS
	_status_page.visible = index == Tab.STATUS
	_fire_controls.visible = index == Tab.FIRE_SUPPORT
	_map.targeting = index == Tab.FIRE_SUPPORT
	_map.mouse_default_cursor_shape = Control.CURSOR_CROSS if _map.targeting else Control.CURSOR_ARROW
	for tab in range(_tabs.size()):
		_tabs[tab].set_pressed_no_signal(tab == index)
	_refresh()

func _set_point(at: Vector2) -> void:
	_selection = at
	_refresh()

func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_delay -= delta
	if _refresh_delay <= 0.0:
		_refresh_delay = 0.28
		_refresh()

func _refresh() -> void:
	_funds.text = "%d БО  ·  %d КО" % [game.combat_points, game.command_points]
	if _tab == Tab.STATUS:
		_refresh_status()
		return
	_map.contacts = game.command_contacts()
	_contact_count.text = "Обнаружено на карте   %d" % _map.contacts.size()
	_map.designation = game.orbital.point if game.orbital.point.is_finite() else (_selection if _map.targeting else Vector2.INF)
	_map.queue_redraw()
	if _tab != Tab.FIRE_SUPPORT:
		return
	var battery: AsterDreadnoughtBattery = game.barrage
	var shells: int = game.warehouse.stock(AsterSupply.Ammo.DREADNOUGHT)
	var battery_state := "Залп в процессе" if battery.active else _readiness(battery.cooldown)
	_barrage_details.text = "%s\nСнаряды на складе   %d / %d" % [battery_state, shells, battery.shells()]
	_barrage_button.text = "Вызвать залп · %d БО" % game.balance.barrage_price
	_barrage_button.disabled = not battery.can_start(game.combat_points)
	var target := "Укажите точку на карте"
	if _selection.is_finite():
		target = "Точка удара   X %d  /  Z %d м" % [roundi(_selection.x), roundi(_selection.y)]
	_strike_details.text = "%s · радиус %d м\n%s" % [_readiness(game.orbital.cooldown), roundi(game.balance.orbital_radius), target]
	_strike_button.text = "Подтвердить удар · %d БО" % game.balance.orbital_price
	_strike_button.disabled = not _selection.is_finite() or game.orbital.cooldown > 0.0 or game.orbital.point.is_finite() or game.combat_points < game.balance.orbital_price

func _readiness(cooldown: float) -> String:
	return "Готовность через %d с" % ceili(cooldown) if cooldown > 0.0 else "Готово"

func _condition(hp: float, maximum: float) -> String:
	var tint := "#ff918a" if hp < maximum * .35 else "#c6d8e6"
	return "[color=%s]%d / %d HP[/color]" % [tint, ceili(hp), ceili(maximum)]

func _heading(title: String) -> String:
	return "\n[color=#8cddff][b]%s[/b][/color]\n" % title.to_upper()

func _refresh_status() -> void:
	var objects := _heading("Периметр")
	for wall: AsterStructure in [game.core] + game.walls:
		var state := "Открыты" if wall.gate_open else "Закрыты" if wall.is_gate else ""
		if wall.restoring or wall.hp <= 0.0:
			state = "Разрушено" if wall.hp <= 0.0 else "Восстановление"
		objects += "%s   %s   %s\n" % [wall.title, _condition(wall.hp, wall.max_hp), state]
	var guns := ""
	for site: AsterTurretSite in game.turret_sites:
		var status := "Свободная площадка"
		var gun := site.turret
		if is_instance_valid(gun):
			status = "%s   %d / %d патр." % [_condition(gun.hp, gun.max_hp), gun.rounds, gun.capacity()]
			if gun.rebuilding:
				status = "%s   Восстановление" % _condition(gun.hp, gun.max_hp)
		elif site.building:
			status = "%s   Строительство %d%%" % [_condition(site.hp, site.max_hp), floori(site.progress * 100.0)]
		guns += "%s   %s\n" % [site.title, status]
	for gun: AsterDreadnought in game.dreadnoughts:
		guns += "Т-5 / %d Дредноут   %s\n" % [gun.ordinal, "В бою" if game.barrage.active else _readiness(game.barrage.cooldown)]
	objects += _heading("Тыл")
	objects += "Командный зал   На связи\nЛифт   Доступен\nПолевой госпиталь   Доступен\nСтанция КСМ   На связи\nГрузовой сектор   Ворота закрыты\n"
	for kind in AsterSupply.Ammo.size():
		objects += "Склад · %s   %d / %d\n" % [AsterSupply.TITLES[kind], game.warehouse.stock(kind), game.warehouse.capacity(kind)]

	var tasks := ""
	if game.engineering.robots.is_empty():
		tasks += "Нет действующих КСМ\n"
	for robot: AsterEngineer in game.engineering.robots:
		var task := "Ожидает поручения"
		if is_instance_valid(robot.assignment):
			var work := "Строительство" if robot.assignment is AsterTurretSite else "Ремонт"
			if robot.servicing:
				work = "Обслуживание"
			task = "%s · %s" % [work if robot.working else "В пути", robot.assignment.title]
		tasks += "[b]%s[/b]   %s\n%s\n\n" % [robot.title, _condition(robot.hp, robot.max_hp), task]
	if not game.engineering.orders.is_empty():
		tasks += "На сборке   %d · ближайший выпуск через %d с\n" % [game.engineering.orders.size(), ceili(game.engineering.production_left)]
	var deliveries := ""
	if game.ammo_fleet.drones.is_empty():
		deliveries += "Нет действующих дронов\n"
	for drone: AsterAmmoDrone in game.ammo_fleet.drones:
		var task: String = ["Ожидает поручения", "Летит на склад", "Забирает боеприпасы", "Доставляет боеприпасы", "Возвращается на площадку"][drone.flight]
		if is_instance_valid(drone.turret):
			task += " · " + drone.turret.title
		if drone.payload > 0:
			task += " · %d ед." % drone.payload
		deliveries += "[b]%s[/b]   %s\n%s\n\n" % [drone.title, _condition(drone.hp, drone.max_hp), task]
	_set_rows(_objects, objects)
	_set_rows(_guns, guns)
	_set_rows(_robots, tasks)
	_set_rows(_drones, deliveries)

func _set_rows(control: RichTextLabel, value: String) -> void:
	if value != control.text:
		var scroll := control.get_v_scroll_bar()
		var position := scroll.value
		control.text = value
		scroll.set_deferred(&"value", position)
