class_name AsterEngineeringPanel
extends GridContainer

const TYPE_COUNT := AsterTurretTuning.Type.DREADNOUGHT

var _game: Node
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
		var slots := HBoxContainer.new()
		slots.add_theme_constant_override(&"separation", 7)
		body.add_child(slots)
		var group := ButtonGroup.new()
		var first: AsterTurretSite
		for site: AsterTurretSite in game.turret_sites:
			if site.type != kind:
				continue
			if first == null or (site_status(first) != "Свободна" and site_status(site) == "Свободна"):
				first = site
			var button := AsterUI.button(slots, str(site.ordinal), 39)
			button.custom_minimum_size.x = 59
			button.toggle_mode = true
			button.button_group = group
			button.pressed.connect(_select_site.bind(site))
			_site_buttons[site.slot] = button
		_selected.append(first)
		_states.append(AsterUI.label(body, "", 19, AsterUI.MUTED))
		var spacer := Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(spacer)
		var order := AsterUI.button(body, "", 42)
		order.pressed.connect(func() -> void:
			_game.purchase_site(_selected[kind].slot)
			refresh())
		_site_orders.append(order)
	refresh()

func _select_site(site: AsterTurretSite) -> void:
	_selected[site.type] = site
	refresh()

static func site_status(site: AsterTurretSite) -> String:
	if is_instance_valid(site.turret):
		if site.turret.rebuilding:
			return "Восстанавливается" if site.turret.hp > 0.0 else "Разрушена"
		return "Построена"
	if site.building:
		return "Строится · %d%%" % roundi(site.progress * 100.0)
	return "Свободна" if site.can_build() else "Заблокирована опора"

func refresh() -> void:
	var counts: Array[Vector4i] = []
	counts.resize(TYPE_COUNT)
	counts.fill(Vector4i.ZERO)
	for site: AsterTurretSite in _game.turret_sites:
		var button := _site_buttons[site.slot]
		var status := site_status(site)
		button.tooltip_text = "%s · %s" % [site.title, status]
		button.accessibility_name = button.tooltip_text
		button.set_pressed_no_signal(site == _selected[site.type])
		button.text = "%d%s" % [site.ordinal, " ·" if site.building else " ×" if not site.can_build() else " ✓" if status == "Построена" else " −" if is_instance_valid(site.turret) else ""]
		var count := counts[site.type]
		count.x += 1
		count.y += int(status == "Построена")
		count.z += int(site.building)
		count.w += int(status == "Свободна")
		counts[site.type] = count
	for kind in range(TYPE_COUNT):
		var selected := _selected[kind]
		var status := site_status(selected)
		var count := counts[kind]
		_summaries[kind].text = "Построено %d/%d  ·  Строится %d  ·  Свободно %d" % [count.y, count.x, count.z, count.w]
		_states[kind].text = "Площадка %d · %s" % [selected.ordinal, status]
		var price: int = _game.balance.construction_prices[kind]
		_site_orders[kind].disabled = status != "Свободна" or _game.command_points < price
		_site_orders[kind].text = "Построить · %s КО" % AsterUI.count(price)
		_site_orders[kind].tooltip_text = status if status != "Свободна" else "Недостаточно КО" if _game.command_points < price else ""
