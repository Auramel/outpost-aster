class_name AsterSupplyPanel
extends VBoxContainer

signal order_placed

const Icons = preload("res://scripts/terminal_icons.gd")
const Glyph = Icons.Glyph
const STOCK_ICONS := [Glyph.AMMO, Glyph.CRATE, Glyph.DELIVERY, Glyph.WALL, Glyph.COINS, Glyph.CLOCK]
const AMMO_MODELS := [
	Icons.TURRETS[0], Icons.TURRETS[1], Icons.TURRETS[2],
	Icons.TURRETS[3], Icons.TURRETS[4], Icons.RIFLE,
]

var _game: Node
var _warehouse: AsterSupply
var _appearance: Control
var _rows: Array[Array] = []
var _type: Icons.Choices
var _quantity: SpinBox
var _lot_buttons: Array[Button] = []
var _max: Button
var _fill: Button
var _buy: Button
var _quote: Label
var _feedback: Label
var _automation_status: Label

func setup(game: Node, appearance: Control) -> void:
	_game = game
	_appearance = appearance
	_warehouse = game.warehouse
	add_theme_constant_override(&"separation", 10)
	var inventory := GridContainer.new()
	inventory.columns = 6
	inventory.add_theme_constant_override(&"h_separation", 26)
	inventory.add_theme_constant_override(&"v_separation", 5)
	add_child(inventory)
	var headings := ["Боеприпасы", "На складе", "В пути", "Свободно", "Цена / ед.", "До поставки"]
	for index in range(headings.size()):
		var column := HBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inventory.add_child(column)
		Icons.image(column, Icons.glyph(STOCK_ICONS[index]), Vector2(23, 23))
		var label: Label = _appearance._label(column, headings[index], 16, _appearance.MUTED)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for kind in range(AsterSupply.TITLES.size()):
		var ammo := HBoxContainer.new()
		inventory.add_child(ammo)
		Icons.image(ammo, AMMO_MODELS[kind], Vector2(43, 28))
		var name_label: Label = _appearance._label(ammo, AsterSupply.TITLES[kind], 17, _appearance.INK)
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var cells: Array[Label] = [name_label]
		for index in range(5):
			cells.append(_appearance._label(inventory, "", 17, _appearance.INK))
		_rows.append(cells)

	_type = Icons.Choices.new()
	add_child(_type)
	for kind in range(AsterSupply.TITLES.size()):
		_type.add_choice(appearance, AsterSupply.TITLES[kind], AMMO_MODELS[kind])
	_type.item_selected.connect(_select_ammo)
	var order := HBoxContainer.new()
	order.add_theme_constant_override(&"separation", 9)
	add_child(order)
	_quantity = _number(order, "Количество", 200000)
	_quantity.value_changed.connect(func(_value: float) -> void: _update_quote())
	for lot in range(4):
		var button: Button = _appearance._button(order, "")
		button.pressed.connect(_select_lot.bind(lot))
		_lot_buttons.append(button)
	_max = _appearance._button(order, "Макс.")
	Icons.button(_max, Icons.glyph(Glyph.PRIORITY), 23)
	_max.pressed.connect(func() -> void: _quantity.value = _warehouse.affordable(_type.selected, _game.command_points))
	_fill = _appearance._button(order, "Заполнить")
	Icons.button(_fill, Icons.glyph(Glyph.CRATE), 23)
	_fill.pressed.connect(func() -> void: _quantity.value = _warehouse.free_space(_type.selected))
	_buy = _appearance._button(order, "Заказать")
	Icons.button(_buy, Icons.glyph(Glyph.CART))
	_buy.pressed.connect(_place_order)
	_quote = _appearance._label(self, "", 17, _appearance.INK)
	_feedback = _appearance._label(self, "", 16, _appearance.AMBER)

	_automation_status = _appearance._label(self, "", 16, _appearance.ACTIVE)
	_select_ammo(0)

func _number(parent: HBoxContainer, title: String, limit: int) -> SpinBox:
	_appearance._label(parent, title, 16, _appearance.MUTED)
	var field := SpinBox.new()
	field.max_value = limit
	field.custom_minimum_size.x = 105
	field.update_on_text_changed = true
	field.get_line_edit().context_menu_enabled = false
	parent.add_child(field)
	return field

func _select_lot(index: int) -> void:
	var lots: Vector4i = _game.balance.ammo_lots[_type.selected]
	_quantity.value = lots[index]

func _select_ammo(kind: int) -> void:
	_quantity.max_value = _warehouse.capacity(kind)
	var lots: Vector4i = _game.balance.ammo_lots[kind]
	for index in range(_lot_buttons.size()):
		_lot_buttons[index].text = str(lots[index])
	_quantity.value = mini(lots.x, _warehouse.free_space(kind))
	_feedback.text = ""
	_update_quote()

func _update_quote() -> void:
	var kind := _type.selected
	var size := int(_quantity.value)
	var free := _warehouse.free_space(kind)
	var cost := _warehouse.price(kind, size)
	_max.disabled = _warehouse.affordable(kind, _game.command_points) == 0
	_fill.disabled = free == 0
	_buy.disabled = size <= 0 or size > free or cost > _game.command_points
	var status := ""
	if size > free:
		status = "  ·  Не хватает места"
	elif cost > _game.command_points:
		status = "  ·  Не хватает КО"
	_quote.text = "%d ед.  ·  %d КО  ·  доставка %.1f с%s" % [size, cost, _warehouse.booking_delay(kind), status]

func _place_order() -> void:
	var kind := _type.selected
	var quantity := int(_quantity.value)
	if _game.purchase_ammo(kind, quantity):
		_feedback.text = "%s  ·  Заказано %d ед." % [AsterSupply.TITLES[kind], quantity]
		order_placed.emit()

func refresh() -> void:
	var selected_capacity := _warehouse.capacity(_type.selected)
	if int(_quantity.max_value) != selected_capacity:
		_quantity.max_value = selected_capacity
	for kind in range(AsterSupply.TITLES.size()):
		var row := _rows[kind]
		var arrival := _warehouse.next_shipment(kind)
		row[1].text = "%d / %d%s" % [_warehouse.stock(kind), _warehouse.capacity(kind), "  ↓" if _warehouse.is_low(kind) else ""]
		if kind == AsterSupply.Ammo.DREADNOUGHT and _warehouse.held_barrage() > 0:
			row[1].text += " · %d в резерве" % _warehouse.held_barrage()
		row[1].add_theme_color_override(&"font_color", _appearance.AMBER if _warehouse.is_low(kind) else _appearance.INK)
		row[2].text = str(_warehouse.reserved(kind))
		row[3].text = str(_warehouse.free_space(kind))
		row[4].text = "%.3f КО" % (float(_warehouse.unit_price(kind)) / AsterSupply.MILLI_PER_POINT)
		row[5].text = "%.1f с · %d ед." % [_warehouse.time_until(arrival), arrival.quantity] if arrival != null else "—"
	_automation_status.visible = _warehouse.upgrade_level(AsterSupply.Path.AUTOMATION) > 0
	if _automation_status.visible:
		_automation_status.text = "Автозакупка активна · приоритет у наименее заполненного запаса · оплата в КО"
	_update_quote()
