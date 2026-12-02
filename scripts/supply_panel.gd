class_name AsterSupplyPanel
extends VBoxContainer

var _game: Node
var _warehouse: AsterSupply
var _inventory: AsterDataTable
var _deliveries: AsterDataTable
var _header: Label
var _type: OptionButton
var _quantity: SpinBox
var _lot_buttons: Array[Button] = []
var _max: Button
var _fill: Button
var _buy: Button
var _quote: Label

func setup(game: Node) -> void:
	_game = game
	_warehouse = game.warehouse
	add_theme_constant_override(&"separation", 13)
	_header = AsterUI.label(self, "", 23, AsterUI.INK, &"UIHeading")
	_inventory = AsterDataTable.new()
	add_child(_inventory)
	_inventory.setup(["Боеприпасы", "Запас / ёмкость", "Заполнено", "В пути", "Свободно", "Цена / ед.", "Следующая доставка"],
		[1.50, 1.15, 0.64, 0.72, 0.72, 0.85, 1.25], [1, 2, 3, 4, 5, 6])
	var panels := HBoxContainer.new()
	panels.add_theme_constant_override(&"separation", 18)
	add_child(panels)
	var order := AsterUI.column(panels, 8)
	order.size_flags_stretch_ratio = 1.45
	AsterUI.label(order, "Закупка боеприпасов", 23, AsterUI.INK, &"UIHeading")
	_type = OptionButton.new()
	_type.custom_minimum_size.y = 42
	order.add_child(_type)
	for title in AsterSupply.TITLES:
		_type.add_item(title)
	_type.item_selected.connect(select_ammo)
	var quantity_line := HBoxContainer.new()
	quantity_line.add_theme_constant_override(&"separation", 8)
	order.add_child(quantity_line)
	_quantity = SpinBox.new()
	_quantity.accessibility_name = "Количество боеприпасов"
	_quantity.custom_minimum_size.x = 155
	_quantity.update_on_text_changed = true
	_quantity.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	quantity_line.add_child(_quantity)
	_quantity.value_changed.connect(func(_value: float) -> void: _update_quote())
	for lot in range(4):
		var button := AsterUI.button(quantity_line, "", 38)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_select_lot.bind(lot))
		_lot_buttons.append(button)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override(&"separation", 8)
	order.add_child(actions)
	_max = AsterUI.button(actions, "На все КО")
	_max.pressed.connect(func() -> void: _quantity.value = _warehouse.affordable(_type.selected, _game.command_points))
	_fill = AsterUI.button(actions, "Заполнить")
	_fill.pressed.connect(func() -> void: _quantity.value = _warehouse.free_space(_type.selected))
	_buy = AsterUI.button(actions, "Заказать")
	_buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buy.pressed.connect(_place_order)
	_quote = AsterUI.label(order, "", 18, AsterUI.MUTED)
	_quote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var deliveries := AsterUI.column(panels, 8)
	AsterUI.label(deliveries, "Текущие поставки", 23, AsterUI.INK, &"UIHeading")
	_deliveries = AsterDataTable.new()
	deliveries.add_child(_deliveries)
	_deliveries.setup(["Калибр", "Груз", "Состояние", "До склада"], [1.32, 0.65, 1.02, 0.72], [1, 3])
	select_ammo(0)

func reset() -> void:
	_type.select(0)
	select_ammo(0)

func select_ammo(kind: int) -> void:
	_type.select(kind)
	_quantity.max_value = _warehouse.capacity(kind)
	var lots: Vector4i = _game.balance.ammo_lots[kind]
	for index in range(_lot_buttons.size()):
		_lot_buttons[index].text = AsterUI.count(lots[index])
	_quantity.value = mini(lots.x, _warehouse.free_space(kind))
	_update_quote()

func _select_lot(index: int) -> void:
	var lots: Vector4i = _game.balance.ammo_lots[_type.selected]
	_quantity.value = lots[index]

func _update_quote() -> void:
	var kind := _type.selected
	var quantity := int(_quantity.value)
	var free := _warehouse.free_space(kind)
	var cost := _warehouse.price(kind, quantity)
	var ready: bool = not _game.daylight.storm_active()
	_max.disabled = not ready or _warehouse.affordable(kind, _game.command_points) == 0
	_fill.disabled = not ready or free == 0
	_buy.disabled = not ready or quantity <= 0 or quantity > free or cost > _game.command_points
	var timing := "Поставка недоступна · буря" if not ready else "Недостаточно места" if quantity > free else "Недостаточно КО" if cost > _game.command_points else "Последняя партия через %s" % AsterUI.timer(_warehouse.booking_delay(kind, quantity)) if quantity > 0 else "Выберите количество"
	_quote.text = "%s ед.  ·  %s КО  ·  %s" % [AsterUI.count(quantity), AsterUI.count(cost), timing]
	_quote.add_theme_color_override(&"font_color", AsterUI.DANGER if not ready else AsterUI.MUTED)

func _place_order() -> void:
	if _game.purchase_ammo(_type.selected, int(_quantity.value)):
		_quantity.value = 0
	refresh()

func refresh() -> void:
	_header.text = "Заполнено %d%%  ·  %s  ·  Автозакупка %s" % [roundi(_warehouse.fill_fraction() * 100.0),
		"Флотилия на связи" if _warehouse.fleet_ready else "Флотилия недоступна · буря",
		"активна" if _warehouse.upgrade_level(AsterSupply.Path.AUTOMATION) > 0 else "не приобретена"]
	_header.add_theme_color_override(&"font_color", AsterUI.INK if _warehouse.fleet_ready else AsterUI.DANGER)
	var selected_capacity := _warehouse.capacity(_type.selected)
	if int(_quantity.max_value) != selected_capacity:
		_quantity.max_value = selected_capacity
	var rows: Array = []
	for kind in range(AsterSupply.TITLES.size()):
		var arrival := _warehouse.next_shipment(kind)
		var stock := _warehouse.physical_stock(kind)
		var capacity := _warehouse.capacity(kind)
		var reserve := _warehouse.held_barrage() if kind == AsterSupply.Ammo.DREADNOUGHT else 0
		var amount := "%s / %s" % [AsterUI.count(stock), AsterUI.count(capacity)]
		var order := _warehouse.reserved(kind)
		var shipment := "—"
		if arrival != null:
			shipment = ("" if _warehouse.fleet_ready else "Пауза · ") + AsterUI.timer(_warehouse.time_until(arrival))
		rows.append([AsterSupply.TITLES[kind], amount,
			["%d%%%s" % [roundi(float(stock) / capacity * 100.0), " · мало" if _warehouse.is_low(kind) else ""],
			AsterUI.WARNING if _warehouse.is_low(kind) else AsterUI.INK],
			AsterUI.count(order), AsterUI.count(_warehouse.free_space(kind)),
			"%s КО" % AsterUI.amount(float(_warehouse.unit_price(kind)) / AsterSupply.MILLI_PER_POINT, 3),
			shipment if reserve == 0 else "%s · резерв Т-5 %d" % [shipment, reserve]])
	_inventory.update_rows(rows)
	_deliveries.update_rows(delivery_rows(_warehouse))
	_update_quote()

static func delivery_rows(warehouse: AsterSupply) -> Array:
	var rows: Array = []
	for order in warehouse.shipments():
		var phase := warehouse.flight_phase() if order == warehouse.next_delivery() and warehouse.shipment_in_progress(order) else "В очереди"
		if not warehouse.fleet_ready:
			phase = "Приостановлен"
		rows.append([AsterSupply.TITLES[order.kind], AsterUI.count(order.quantity), phase, AsterUI.timer(warehouse.time_until(order))])
	if rows.is_empty():
		rows.append(["Нет заказов", "—", "—", "—"])
	return rows
