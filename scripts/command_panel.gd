class_name AsterCommandPanel
extends ColorRect

enum Tab { MAP, STATUS, STOCK }
enum Status { FORTIFICATIONS, TURRETS, RELOAD, TECHNICAL, ORBITAL }

const TABS := ["Карта", "Состояние базы", "Склад"]
const STATUS_TABS := ["Укрепления", "Турели", "Заряжающие", "Технические", "Орбитальный"]

class SupportCard:
	var ring: AsterStatusRing
	var details: Label
	var action: Button
	var actions: HBoxContainer

var game: Node
var current_tab := Tab.MAP
var status_tab := Status.FORTIFICATIONS
var _tabs: Array[Button]
var _status_tabs: Array[Button]
var _map_page: HBoxContainer
var _status_page: VBoxContainer
var _stock_page: ScrollContainer
var _stock: AsterSupplyPanel
var _map: AsterTacticalMap
var _funds: Label
var _contact_count: Label
var _scale: Label
var _barrage: SupportCard
var _strike: SupportCard
var _recovery: SupportCard
var _cancel_strike: Button
var _selection := Vector2.INF
var _refresh_delay := 0.0
var _status_pages: Array[ScrollContainer] = []
var _walls: Array[AsterDataTable] = []
var _turrets: Array[AsterDataTable] = []
var _turret_totals: Label
var _park_totals: Array[Label] = []
var _parks: Array[AsterDataTable] = []
var _orbital_summary: Label
var _orbital_queue: AsterDataTable

func setup(owner_game: Node) -> void:
	game = owner_game
	color = AsterUI.WASH
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var border := MarginContainer.new()
	add_child(border)
	border.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		border.add_theme_constant_override("margin_" + side, 32)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.BACKGROUND, AsterUI.FRAME, 20))
	border.add_child(panel)
	var body := AsterUI.column(panel, 12)
	var header := HBoxContainer.new()
	body.add_child(header)
	var title := AsterUI.label(header, AsterOutpost.TERMINAL_TITLES[AsterTuningPanel.Page.COMMANDER], 36, AsterUI.INK, &"UIHeading")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_funds = AsterUI.label(header, "", 26, AsterUI.INK, &"UIValue")
	_funds.custom_minimum_size.x = 400
	_funds.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_tabs = AsterUI.tabs(body, TABS, select_tab)
	_build_map_page(body)
	_status_page = AsterUI.column(body, 9)
	_build_status_pages()
	_stock_page = AsterUI.scroll(body)
	_stock = AsterSupplyPanel.new()
	_stock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stock_page.add_child(_stock)
	_stock.setup(game)
	var footer := HBoxContainer.new()
	body.add_child(footer)
	var hint := AsterUI.label(footer, "Esc · Закрыть терминал", 17, AsterUI.MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := AsterUI.button(footer, "Закрыть")
	close.custom_minimum_size.x = 150
	close.pressed.connect(func() -> void: game.set_tuning(false))
	hide()

func _build_map_page(body: VBoxContainer) -> void:
	_map_page = HBoxContainer.new()
	_map_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_page.add_theme_constant_override(&"separation", 20)
	body.add_child(_map_page)
	var plot := AsterUI.column(_map_page, 7)
	var header := HBoxContainer.new()
	plot.add_child(header)
	_contact_count = AsterUI.label(header, "", 20, AsterUI.INK, &"UIHeading")
	_contact_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scale = AsterUI.label(header, "", 18, AsterUI.MUTED)
	_scale.custom_minimum_size.x = 166
	_scale.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var zoom_in := AsterUI.button(header, "+", 34)
	var zoom_out := AsterUI.button(header, "−", 34)
	var reset := AsterUI.button(header, "Сброс", 34)
	_map = AsterTacticalMap.new()
	_map.game = game
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	plot.add_child(_map)
	_map.selected.connect(_set_point)
	_map.scale_changed.connect(_refresh_scale)
	_map.resized.connect(_refresh_scale)
	zoom_in.pressed.connect(_map.step_zoom.bind(true))
	zoom_out.pressed.connect(_map.step_zoom.bind(false))
	reset.pressed.connect(_map.reset_view)
	AsterUI.label(plot, "● Наземный   △ Воздушный   ◆ Тяжёлый   ⬡ Сверхтанк   □ Установка   ○ Игрок", 19, AsterUI.MUTED)
	AsterUI.label(plot, "Колесо · Масштаб     ЛКМ + движение · Перемещение карты", 17, AsterUI.MUTED)
	var support := VBoxContainer.new()
	support.custom_minimum_size.x = 415
	support.add_theme_constant_override(&"separation", 12)
	_map_page.add_child(support)
	AsterUI.label(support, "Поддержка", 25, AsterUI.INK, &"UIHeading")
	_barrage = _support_card(support, "Батарея «Дредноут»", "Вызвать залп", func() -> void: game.purchase_support())
	_strike = _support_card(support, "Орбитальный удар", "Выбрать точку", _strike_action)
	_cancel_strike = AsterUI.button(_strike.actions, "Отмена", 38)
	_cancel_strike.pressed.connect(_cancel_targeting)
	_recovery = _support_card(support, "Аварийный ремонт", "Активировать", func() -> void:
		game.purchase_recovery()
		_refresh_support())

func _support_card(parent: Control, heading: String, action: String, callback: Callable) -> SupportCard:
	var card := SupportCard.new()
	var background := PanelContainer.new()
	background.custom_minimum_size.y = 185
	background.add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.CARD, AsterUI.FRAME, 11))
	parent.add_child(background)
	var body := AsterUI.column(background, 6)
	AsterUI.label(body, heading, 23, AsterUI.INK, &"UIHeading")
	var content := HBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override(&"separation", 8)
	body.add_child(content)
	card.ring = AsterStatusRing.new()
	card.ring.custom_minimum_size = Vector2(70, 70)
	card.ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	card.ring.text_size = 18
	content.add_child(card.ring)
	card.details = AsterUI.label(content, "", 17, AsterUI.MUTED)
	card.details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.details.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	card.details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.actions = HBoxContainer.new()
	body.add_child(card.actions)
	card.action = AsterUI.button(card.actions, action, 38)
	card.action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.action.pressed.connect(callback)
	return card

func _build_status_pages() -> void:
	_status_tabs = AsterUI.tabs(_status_page, STATUS_TABS, select_status)
	for _index in range(Status.size()):
		_status_pages.append(AsterUI.scroll(_status_page))
	var perimeter := AsterUI.column(_status_pages[Status.FORTIFICATIONS], 12)
	var lines := HBoxContainer.new()
	lines.add_theme_constant_override(&"separation", 14)
	perimeter.add_child(lines)
	var headings := ["Главная линия обороны", "Внешняя линия обороны", "Ворота"]
	for index in range(headings.size()):
		var container := AsterUI.column(perimeter if index == 2 else lines, 6)
		_walls.append(_table(container, headings[index], ["Объект", "HP / макс.", "Броня", "Состояние"], [1.25, 0.78, 0.55, 1.65], [1, 2]))
	var turret_body := AsterUI.column(_status_pages[Status.TURRETS], 12)
	_turret_totals = AsterUI.label(turret_body, "", 23, AsterUI.INK, &"UIHeading")
	for title in AsterTurretTuning.TITLES:
		_turrets.append(_table(turret_body, title, ["Позиция", "HP / макс.", "Броня", "БК / макс.", "Состояние"],
			[0.84, 0.82, 0.55, 0.98, 1.35], [1, 2, 3]))
	for page in [Status.RELOAD, Status.TECHNICAL]:
		var fleet := AsterUI.column(_status_pages[page], 12)
		_park_totals.append(AsterUI.label(fleet, "", 23, AsterUI.INK, &"UIHeading"))
		_parks.append(_table(fleet, STATUS_TABS[page], ["Машина", "HP / макс.", "Броня", "Задача", "Груз / этап", "Состояние"],
			[0.75, 0.8, 0.55, 1.65, 1.15, 1.12], [1, 2]))
	var orbit := AsterUI.column(_status_pages[Status.ORBITAL], 12)
	_orbital_summary = AsterUI.label(orbit, "", 22, AsterUI.INK, &"UIHeading")
	_orbital_queue = _table(orbit, "Груз в рейсе и очередь", ["Калибр", "Груз", "Состояние", "До склада"], [1.33, 0.7, 1.12, 0.77], [1, 3])

func _table(parent: Control, title: String, headers: Array, widths: Array, right: Array) -> AsterDataTable:
	AsterUI.label(parent, title, 22, AsterUI.INK, &"UIHeading")
	var table := AsterDataTable.new()
	parent.add_child(table)
	table.setup(headers, widths, right)
	return table

func show_menu() -> void:
	show()
	_cancel_targeting()
	_map.reset_view()
	_stock.reset()
	select_tab(Tab.MAP)
	_tabs[Tab.MAP].grab_focus()

func select_tab(index: int) -> void:
	current_tab = index as Tab
	_map_page.visible = index == Tab.MAP
	_status_page.visible = index == Tab.STATUS
	_stock_page.visible = index == Tab.STOCK
	for tab in range(_tabs.size()):
		_tabs[tab].set_pressed_no_signal(tab == index)
	if index == Tab.STATUS:
		select_status(Status.FORTIFICATIONS)
	elif index == Tab.STOCK:
		_stock_page.set_deferred(&"scroll_vertical", 0)
	_cancel_targeting()
	_refresh()

func select_status(index: int) -> void:
	status_tab = index as Status
	for tab in range(_status_tabs.size()):
		_status_tabs[tab].set_pressed_no_signal(tab == index)
		_status_pages[tab].visible = tab == index
	_status_pages[index].set_deferred(&"scroll_vertical", 0)
	_refresh_status()

func _refresh_scale() -> void:
	_scale.text = "%d%% · %s пикс./м" % [roundi(_map.zoom * 100), AsterUI.amount(_map.pixels_per_metre(), 1)]

func _set_point(at: Vector2) -> void:
	_selection = at
	_map.designation = at
	_map.queue_redraw()
	_refresh_support()

func _strike_action() -> void:
	if _map.targeting and _selection.is_finite():
		game.purchase_orbital(_selection)
	elif not _map.targeting:
		_map.targeting = true
		_map.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_refresh_support()

func _cancel_targeting() -> void:
	_map.targeting = false
	_map.mouse_default_cursor_shape = Control.CURSOR_ARROW
	_selection = Vector2.INF

func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_delay -= delta
	if _refresh_delay <= 0.0:
		_refresh_delay = 0.30
		_refresh()

func _refresh() -> void:
	_funds.text = "%s БО   ·   %s КО" % [AsterUI.count(game.combat_points), AsterUI.count(game.command_points)]
	match current_tab:
		Tab.MAP:
			_map.contacts = game.command_contacts()
			_contact_count.text = "Тактическая карта · Обнаружено %d" % _map.contacts.size()
			_map.designation = game.orbital.point if game.orbital.point.is_finite() else _selection
			_map.queue_redraw()
			_refresh_support()
		Tab.STATUS: _refresh_status()
		Tab.STOCK: _stock.refresh()

func _refresh_support() -> void:
	var battery: AsterDreadnoughtBattery = game.barrage
	var balance: AsterBalance = game.balance
	var shells: int = game.warehouse.stock(AsterSupply.Ammo.DREADNOUGHT)
	var battery_state := "Залп в процессе" if battery.active else "Недостаточно снарядов" if shells < battery.shells() else "Недостаточно БО" if game.combat_points < balance.barrage_price else ""
	_support_state(_barrage, battery.cooldown, balance.barrage_cooldown, battery_state,
		"Снаряды %d / %d · %d залпа" % [shells, battery.shells(), battery.salvos()], balance.barrage_price, "БО",
		"Вызвать залп", not battery.can_start(game.combat_points))
	var storm: bool = game.daylight.storm_active()
	var pending: bool = game.orbital.point.is_finite()
	var strike_state := "Приостановлен · буря" if storm and pending else "Недоступен · буря" if storm else "Удар в пути" if pending else "Недостаточно БО" if game.combat_points < balance.orbital_price else ""
	var aiming := _map.targeting
	var point := "X %d · Z %d м" % [roundi(_selection.x), roundi(_selection.y)] if _selection.is_finite() else "Укажите точку" if aiming else "Радиус %d м" % roundi(balance.orbital_radius)
	_support_state(_strike, game.orbital.cooldown, balance.orbital_cooldown, strike_state, point, balance.orbital_price, "БО",
		"Подтвердить удар" if aiming else "Выбрать точку", storm or pending or game.orbital.cooldown > 0.0
		or game.combat_points < balance.orbital_price or (aiming and not _selection.is_finite()))
	_cancel_strike.disabled = not aiming
	var targets: int = game.recovery_targets().size()
	var repair_state := "Нет повреждённых целей" if targets == 0 else "Недостаточно КО" if game.command_points < balance.recovery_price else ""
	_support_state(_recovery, game.recovery_left, balance.recovery_cooldown, repair_state,
		"До %d%% HP · объектов %d" % [roundi(balance.recovery_fraction * 100), targets], balance.recovery_price, "КО",
		"Активировать", game.recovery_left > 0.0 or not repair_state.is_empty())

func _support_state(card: SupportCard, left: float, period: float, reason: String, detail: String,
		price: int, currency: String, action: String, blocked: bool) -> void:
	var timing := AsterUI.timer(left) if left > 0.00001 else "Готово"
	var status := reason if not reason.is_empty() else "Перезарядка · %s" % timing if left > 0.00001 else "Готово"
	card.details.text = "%s\n%s · %s %s" % [status, detail, AsterUI.count(price), currency]
	var unavailable := "буря" in reason
	var label := timing if left > 0.00001 and not unavailable else "—" if blocked else "Готово"
	card.ring.update_value(left / period if left > 0.00001 and not unavailable else 1.0, label,
		AsterUI.DANGER if unavailable else AsterUI.MUTED if blocked else AsterUI.READY)
	card.action.text = action
	card.action.disabled = blocked

func _refresh_status() -> void:
	match status_tab:
		Status.FORTIFICATIONS: _refresh_walls()
		Status.TURRETS: _refresh_turrets()
		Status.RELOAD, Status.TECHNICAL: _refresh_park(status_tab == Status.RELOAD)
		Status.ORBITAL: _refresh_orbital()

func _refresh_walls() -> void:
	var rows := [[], [], []]
	for wall: AsterStructure in game.walls + [game.core]:
		var group := 2 if wall.is_core or wall.is_gate else 1 if wall.is_outwork else 0
		var state := "Восстанавливается" if wall.restoring and wall.hp > 0.0 else "Разрушен" if wall.hp <= 0.0 else "Повреждён" if wall.hp < wall.max_hp else "Исправен"
		if wall.is_gate or wall.is_core:
			state += " · открыто" if wall.gate_open else " · закрыто"
		rows[group].append([wall.title, _health(wall.hp, wall.max_hp), AsterUI.amount(wall.armor_rating()),
			[state, AsterUI.DANGER if wall.hp <= 0.0 else AsterUI.WARNING if wall.hp < wall.max_hp else AsterUI.INK]])
	for group in range(_walls.size()):
		_walls[group].update_rows(rows[group])

func _refresh_turrets() -> void:
	var rows := [[], [], [], [], []]
	var built := 0
	for site: AsterTurretSite in game.turret_sites:
		var mount := site.turret
		var installed := is_instance_valid(mount)
		var hp := _health(mount.hp, mount.max_hp) if installed else _health(site.hp, site.max_hp) if site.building else "—"
		var shells := _health(mount.rounds, mount.capacity()) if installed else "—"
		var state := AsterEngineeringPanel.site_status(site)
		if installed and not mount.rebuilding:
			built += 1
			state = "Опора заблокирована" if not site.can_build() else "Перезаряжается" if mount.reload_left > 0.0 else "Нет БК" if not mount.ready_to_fire() else "Ведёт огонь" if is_instance_valid(mount.target) and mount._shot_timer > 0.0 else "Готова"
		rows[site.type].append([str(site.ordinal), hp, AsterUI.amount(game.fortification_tuning.turret_armor()) if installed or site.building else "—", shells,
			[state, AsterUI.DANGER if installed and (mount.hp <= 0.0 or state == "Нет БК") else AsterUI.INK]])
	var battery: AsterDreadnoughtBattery = game.barrage
	var stock: int = game.warehouse.stock(AsterSupply.Ammo.DREADNOUGHT)
	var state := "Залп в процессе" if battery.active else AsterUI.timer(battery.cooldown) if battery.cooldown > 0.0 else "БК недостаточно" if stock < battery.shells() else "Готова"
	rows[4].append(["Батарея · %d/%d" % [game.dreadnoughts.size(), game.dreadnoughts.size()], "—", "—", "%d / %d" % [stock, battery.shells()], state])
	_turret_totals.text = "Огневые установки   %d/%d  ·  Дредноуты %d" % [built, game.turret_sites.size(), game.dreadnoughts.size()]
	for kind in range(_turrets.size()):
		_turrets[kind].update_rows(rows[kind])

func _refresh_park(reloading: bool) -> void:
	var rows: Array = []
	var fleet: Node3D = game.ammo_fleet if reloading else game.engineering
	var index := 0 if reloading else 1
	if reloading:
		for drone: AsterAmmoDrone in fleet.drones:
			var state: String = ["Резерв", "К складу", "Загрузка", "К турели", "Возврат"][drone.flight]
			var task: String = drone.turret.title if is_instance_valid(drone.turret) else "Док" if drone.flight == AsterAmmoDrone.Flight.RETURNING else "—"
			if drone.servicing():
				state = "Обслуживается"
				task = "Станция"
			rows.append([drone.title, _health(drone.hp, drone.max_hp), AsterUI.amount(drone.upgrades.stat(AsterDroneTuning.Path.ARMOR)),
				task, "%s ед." % AsterUI.count(drone.payload) if drone.payload > 0 else "—", state])
	else:
		for robot: AsterEngineer in fleet.robots:
			var assignment := robot.assignment
			var state := "В пути" if robot.is_traveling() else "В работе" if robot.working else "Обслуживается" if robot.servicing else "Резерв"
			var task: String = "Станция" if robot.servicing else ("Стройка · " if assignment is AsterTurretSite else "Ремонт · ") + assignment.title if is_instance_valid(assignment) else "—"
			rows.append([robot.title, _health(robot.hp, robot.max_hp),
				AsterUI.amount(fleet.robot_tuning.stat(AsterEngineeringTuning.Robot.ARMOR)), task, "—", state])
	var limit: int = game.balance.drone_limit if reloading else game.balance.engineer_limit
	var pending: int = fleet.orders.size()
	_park_totals[index].text = "Парк %d/%d  ·  В производстве %d  ·  В очереди %d  ·  Готовность %s" % [
		rows.size(), limit, int(pending > 0), maxi(0, pending - 1), AsterUI.timer(fleet.production_left) if pending > 0 else "—"]
	if rows.is_empty():
		rows.append(["Нет машин", "—", "—", "—", "—", "—"])
	_parks[index].update_rows(rows)

func _refresh_orbital() -> void:
	var warehouse: AsterSupply = game.warehouse
	var shipment := warehouse.next_delivery()
	var phase := warehouse.flight_phase()
	var current := "—"
	if shipment != null and warehouse.shipment_in_progress(shipment):
		current = "%s · %s/%s груз. ед. · до склада %s" % [
			AsterSupply.TITLES[shipment.kind], AsterUI.amount(warehouse.transport.cargo_units(shipment.kind, shipment.quantity)),
			AsterUI.amount(warehouse.transport.cargo_units(shipment.kind, shipment.limit)), AsterUI.timer(warehouse.time_until(shipment))]
	elif warehouse.return_left() > 0.00001:
		current = "До флотилии %s" % AsterUI.timer(warehouse.return_left())
	_orbital_summary.text = "%s  ·  %s  ·  %s" % ["Флотилия на связи" if warehouse.fleet_ready else "Флотилия недоступна · буря", phase, current]
	_orbital_summary.add_theme_color_override(&"font_color", AsterUI.INK if warehouse.fleet_ready else AsterUI.DANGER)
	_orbital_queue.update_rows(AsterSupplyPanel.delivery_rows(warehouse))

func _health(current: float, maximum: float) -> String:
	return "%s / %s" % [AsterUI.count(ceili(current)), AsterUI.count(ceili(maximum))]
