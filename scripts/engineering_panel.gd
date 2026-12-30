class_name AsterEngineeringPanel
extends GridContainer

signal order_placed

const TYPE_COUNT := AsterTurretTuning.Type.DREADNOUGHT + 1

var _game: Node
var _sites_by_family: Array[Array] = []
var _selected: Array[AsterTurretSite] = []
var _site_buttons: Dictionary[int, Button] = {}
var _site_orders: Array[Button] = []
var _summaries: Array[Label] = []
var _states: Array[Label] = []

func setup(game: Node) -> void:
	_game = game
	columns = 2
	add_theme_constant_override(&"h_separation", 12)
	add_theme_constant_override(&"v_separation", 12)
	for kind in range(TYPE_COUNT):
		var panel := PanelContainer.new()
		panel.custom_minimum_size.y = 230
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.CARD, AsterUI.FRAME, 14))
		add_child(panel)
		var body := AsterUI.column(panel, 7)
		AsterUI.label(body, AsterTurretTuning.TITLES[kind], 25, AsterUI.INK, &"UIHeading")
		_summaries.append(AsterUI.label(body, "", 19, AsterUI.MUTED))
		var slots := GridContainer.new()
		slots.columns = 7
		slots.add_theme_constant_override(&"h_separation", 7)
		slots.add_theme_constant_override(&"v_separation", 7)
		body.add_child(slots)
		var group := ButtonGroup.new()
		var sites: Array[AsterTurretSite] = []
		for site: AsterTurretSite in game.turret_sites:
			if site.type == kind:
				sites.append(site)
		sites.sort_custom(func(a: AsterTurretSite, b: AsterTurretSite) -> bool: return a.ordinal < b.ordinal)
		_sites_by_family.append(sites)
		_selected.append(_next_open_site(kind, null))
		for site in sites:
			var button := AsterUI.button(slots, str(site.ordinal), 39)
			button.custom_minimum_size.x = 59
			button.toggle_mode = true
			button.button_group = group
			button.pressed.connect(_select_site.bind(site))
			_site_buttons[site.slot] = button
		_states.append(AsterUI.label(body, "", 19, AsterUI.MUTED))
		var spacer := Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(spacer)
		var order := AsterUI.button(body, "", 42)
		order.pressed.connect(_order_selected.bind(kind))
		_site_orders.append(order)
	refresh()

func _select_site(site: AsterTurretSite) -> void:
	_selected[site.type] = site
	refresh()

func _order_selected(kind: int) -> void:
	var selected := _selected[kind]
	if selected != null and _game.purchase_site(selected.slot):
		_selected[kind] = _next_open_site(kind, selected)
		order_placed.emit()
	else:
		refresh()

func _next_open_site(kind: int, after: AsterTurretSite) -> AsterTurretSite:
	var sites := _sites_by_family[kind]
	var start := sites.find(after)
	for offset in range(1, sites.size() + 1):
		var candidate: AsterTurretSite = sites[(start + offset) % sites.size()]
		if candidate.can_order():
			return candidate
	return null

static func site_status(site: AsterTurretSite) -> String:
	if is_instance_valid(site.dreadnought):
		return "Построена"
	if is_instance_valid(site.turret):
		if site.turret.rebuilding:
			return "Восстанавливается" if site.turret.hp > 0.0 else "Разрушена"
		return "Построена"
	if site.building:
		return "Строится · %d%%" % roundi(site.progress * 100.0)
	return "Свободна" if site.can_order() else "Заблокирована опора"

func refresh() -> void:
	for kind in range(TYPE_COUNT):
		var sites := _sites_by_family[kind]
		var selected := _selected[kind]
		var total := Vector3i.ZERO
		for site: AsterTurretSite in sites:
			var button := _site_buttons[site.slot]
			var status := site_status(site)
			var built := status == "Построена"
			var free := site.can_order()
			button.tooltip_text = "%s · %s" % [site.title, status]
			button.accessibility_name = button.tooltip_text
			button.set_pressed_no_signal(site == selected)
			button.text = "%d%s" % [site.ordinal, " ◷" if site.building else " ✓" if built else " −" if is_instance_valid(site.turret) else " ×" if not free else ""]
			var color := AsterUI.WARNING if site.building else AsterUI.INK
			for property in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color", &"font_hover_pressed_color"]:
				if button.get_theme_color(property) != color:
					button.add_theme_color_override(property, color)
			total += Vector3i(int(built), int(site.building), int(free))
		_summaries[kind].text = "Построено %d/%d  ·  Строится %d  ·  Свободно %d" % [total.x, sites.size(), total.y, total.z]
		var empty := total.z == 0
		var price: int = _game.balance.construction_prices[kind]
		var can_order := selected != null and selected.can_order()
		var available := "Нет свободных площадок" if empty else "Выберите свободную площадку"
		var status := site_status(selected) if selected != null else available
		var order := _site_orders[kind]
		_states[kind].text = "Площадка %d · %s" % [selected.ordinal, status] if selected != null else available
		order.disabled = not can_order or _game.combat_points < price
		order.text = available if empty or selected == null else "Построить · %s БО" % AsterUI.count(price)
		order.tooltip_text = status if not can_order else "Недостаточно БО" if _game.combat_points < price else ""
