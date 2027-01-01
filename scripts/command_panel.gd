class_name AsterCommandPanel
extends ColorRect

enum Tab { STATUS, STOCK }
enum Status { FORTIFICATIONS, TURRETS, RELOAD, TECHNICAL, ORBITAL }

const Products := preload("res://scripts/products.gd")
const TABS := ["Состояние базы", "Склад"]
const STATUS_TABS := ["Укрепления", "Турели", "Курьеры", "Технические", "Доставщик"]

class SupportCard:
	var ring: AsterStatusRing
	var details: Label
	var action: Button
	var actions: HBoxContainer

var game: Node
var current_tab := Tab.STATUS
var _title: Label
var _hint: Label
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
var _support_tabs: Array[Button]
var _support_pages: Array[VBoxContainer]
var _support_index := 0
var _pick_mode := -1
var _salvo: SupportCard
var _mine_quote := 0
var _mines: SupportCard
var _cancel_field: Button
var _readiness: Label
var _coordinates: Label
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
	_title = AsterUI.label(header, "", 36, AsterUI.INK, &"UIHeading")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	_hint = AsterUI.label(footer, "", 17, AsterUI.MUTED)
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	AsterUI.label(plot, "● Наземный   △ Воздушный   ◆ Тяжёлый   ⬡ Сверхтанк   □ Установка   ○ Игрок   + КСМ и курьеры", 19, AsterUI.MUTED)
	AsterUI.label(plot, "Колесо · Масштаб     ЛКМ + движение · Перемещение карты", 17, AsterUI.MUTED)
	var support := VBoxContainer.new()
	support.custom_minimum_size.x = 445
	support.add_theme_constant_override(&"separation", 12)
	_map_page.add_child(support)
	_support_tabs = AsterUI.tabs(support, ["Поддержка", "Оборона", "Разведка"], _switch_support)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	support.add_child(scroll)
	var pages := AsterUI.column(scroll, 0)
	for i in 3:
		var page := AsterUI.column(pages, 10)
		page.visible = i == 0
		_support_pages.append(page)
	_support_tabs[0].set_pressed_no_signal(true)
	var defense := _support_pages[1]
	_salvo = _support_card(defense, Products.title(&"bulba") + "  ·  Залп по точке", "Выбрать точку", _field_action.bind(1))
	_readiness = AsterUI.label(defense, "", 17, AsterUI.MUTED)
	_readiness.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mines = _support_card(defense, Products.title(&"mine"), "Заминировать периметр", _order_perimeter)
	_coordinates = AsterUI.label(defense, "", 18, AsterUI.INK)
	_cancel_field = AsterUI.button(defense, "Отменить выбор", 38)
	_cancel_field.pressed.connect(_cancel_targeting)
	var tip := AsterUI.label(defense, "Залп по точке расходует только наземные ракеты. Мины реагируют на наземных жуков. КСМ ставят мины после ремонта. Контур на карте — заказ, зелёная точка — активная мина.", 17, AsterUI.MUTED)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	support = _support_pages[0]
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
		_parks.append(_table(fleet, Products.service(&"loader" if page == Status.RELOAD else &"ksm"), ["Машина", "HP / макс.", "Броня", "Задача", "Груз / этап", "Состояние"],
			[0.75, 0.8, 0.55, 1.65, 1.15, 1.12], [1, 2]))
	var orbit := AsterUI.column(_status_pages[Status.ORBITAL], 12)
	_orbital_summary = AsterUI.label(orbit, "", 22, AsterUI.INK, &"UIHeading")
	_orbital_queue = _table(orbit, Products.service(&"orbital_courier") + "   ·   Груз в рейсе и очередь", ["Калибр", "Груз", "Состояние", "До склада"], [1.33, 0.7, 1.12, 0.77], [1, 3])

func _table(parent: Control, title: String, headers: Array, widths: Array, right: Array) -> AsterDataTable:
	AsterUI.label(parent, title, 22, AsterUI.INK, &"UIHeading")
	var table := AsterDataTable.new()
	parent.add_child(table)
	table.setup(headers, widths, right)
	return table

func show_menu() -> void:
	show()
	_cancel_targeting()
	_map_page.visible = game.map_open()
	_tabs[0].get_parent().visible = not _map_page.visible
	if _map_page.visible:
		_switch_support(0)
		_title.text = "Тактическая карта"
		_hint.text = "Esc · Закрыть карту"
		_status_page.hide()
		_stock_page.hide()
		_map.reset_view()
		refresh_map()
		_refresh()
	else:
		_title.text = AsterOutpost.TERMINAL_TITLES[AsterTuningPanel.Page.COMMANDER]
		_hint.text = "Esc · Закрыть терминал"
		_stock.reset()
		select_tab(Tab.STATUS)
		_tabs[Tab.STATUS].grab_focus()

func select_tab(index: int) -> void:
	if not game.commander_open():
		return
	current_tab = index as Tab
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

func _switch_support(index: int) -> void:
	_cancel_targeting()
	_support_index = index
	for i in _support_pages.size():
		_support_pages[i].visible = i == index
		_support_tabs[i].set_pressed_no_signal(i == index)
	if index == 2 and game.recon != null and _support_pages[2].get_child_count() == 0:
		game.recon.build_panel(_support_pages[2], _pick.bind(3), _cancel_targeting)
	_refresh_support()

func _pick(mode: int) -> void:
	_cancel_targeting()
	_pick_mode = mode
	_map.targeting = true
	_map.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_map.designation_radius = [0., game.balance.bulba_stats[3].x, 0., preload("res://scripts/fleet_config.gd").PATROL_RADIUS][mode]
	_refresh_support()

func _order_perimeter() -> void:
	game.support.order_mines(_mine_quote)
	_refresh_defense()

func _field_action(mode: int) -> void:
	if _pick_mode != mode:
		_pick(mode)
	elif _selection.is_finite():
		game.support.order_salvo(_selection)
		_refresh_support()

func _refresh_defense() -> void:
	var service = game.support
	var b: AsterBalance = game.balance
	var rockets := _pick_mode == 1
	var placed := _selection.is_finite()
	var at := _selection if rockets else Vector2.INF
	var mounts: Array[AsterTurret] = service.candidates(at)
	var ready := mounts.size()
	_readiness.text = service.availability(at, mounts)
	_coordinates.visible = placed
	if placed:
		_coordinates.text = "Цель     X %d м     Z %d м" % [roundi(_selection.x), roundi(_selection.y)]
	var reason := ""
	if service.aim.is_finite():
		reason = "Залп идёт · пусков %d" % service.launched
	elif ready == 0:
		reason = "Вне дальности или нет дуги" if rockets and placed and not service.candidates(Vector2.INF).is_empty() else "Нет готовых %s с %d ракетами" % [Products.code(&"bulba"), service.salvo_size()]
	elif game.combat_points < b.salvo_price:
		reason = "Недостаточно средств"
	elif rockets and not placed:
		reason = "Укажите точку перед стеной"
	_support_state(_salvo, service.salvo_left, b.salvo_cooldown, reason,
		"%s × %d · %d ракет" % [Products.code(&"bulba"), ready, ready * service.salvo_size()], b.salvo_price,
		"Подтвердить залп" if rockets else "Выбрать точку", service.salvo_left > 0. or not reason.is_empty())
	var total: int = service.sites.size()
	var armed: int = service.mine_count()
	var pending: int = service.pending.size()
	var missing := total - armed - pending
	_mine_quote = service.quote()
	var status := "Нет доступных мест" if total == 0 else "Периметр готов"
	if pending > 0:
		status = "Осталось установить %d" % pending if service.pending.values().any(func(id: int) -> bool: return id > 0) else "Ожидают КСМ · %d" % pending
	elif missing > 0:
		status = "Две линии перед стеной"
	if _mine_quote > game.combat_points:
		status += " · Не хватает средств"
	_mines.details.text = "Активно %d/%d · %s" % [armed, total, status]
	if missing > 0:
		_mines.details.text += "\nЗаказать %d × МП-10 · %s" % [missing, AsterUI.count(_mine_quote)]
	else:
		_mines.details.text += "\nМП-10 · всё оплачено" if total else ""
	var fraction := float(armed) / maxi(total, 1)
	_mines.ring.update_value(fraction, "%d%%" % roundi(fraction * 100), AsterUI.READY if armed > 0 else AsterUI.MUTED)
	_mines.action.disabled = missing == 0 or _mine_quote > game.combat_points
	_cancel_field.disabled = not _map.targeting

func _set_point(at: Vector2) -> void:
	_selection = at
	_map.designation = at
	_map.queue_redraw()
	_refresh_support()

func _strike_action() -> void:
	if _map.targeting and _selection.is_finite():
		game.purchase_orbital(_selection)
	elif not _map.targeting:
		_pick(0)
	_refresh_support()

func _cancel_targeting() -> void:
	_pick_mode = -1
	_map.designation_radius = 0.
	_map.designation = game.orbital.point
	_map.queue_redraw()
	_map.targeting = false
	_map.mouse_default_cursor_shape = Control.CURSOR_ARROW
	_selection = Vector2.INF
	if visible and _map_page.visible:
		_refresh_support()

func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_delay -= delta
	if _refresh_delay <= 0.0:
		_refresh_delay = 0.30
		_refresh()

func _refresh() -> void:
	_funds.text = AsterUI.count(game.combat_points)
	if _map_page.visible:
		_refresh_support()
	elif current_tab == Tab.STATUS:
		_refresh_status()
	else:
		_stock.refresh()

func refresh_map() -> void:
	_map.contacts = game.command_lift.room.plotter.contacts
	_contact_count.text = "Обнаружено целей · %d" % _map.contacts.size()
	_map.designation = _selection if _map.targeting else game.orbital.point
	_map.queue_redraw()

func _refresh_support() -> void:
	if _support_index == 1:
		_refresh_defense()
		return
	if _support_index == 2 and game.recon != null:
		game.recon.refresh_panel(_selection, _map.targeting)
		return
	var balance: AsterBalance = game.balance
	var storm: bool = game.daylight.storm_active()
	var pending: bool = game.orbital.point.is_finite()
	var strike_state := "Приостановлен · буря" if storm and pending else "Недоступен · буря" if storm else "Удар в пути" if pending else "Недостаточно средств" if game.combat_points < balance.orbital_price else ""
	var aiming := _map.targeting
	var point := "X %d · Z %d м" % [roundi(_selection.x), roundi(_selection.y)] if _selection.is_finite() else "Укажите точку" if aiming else "Радиус %d м" % roundi(balance.orbital_radius)
	_support_state(_strike, game.orbital.cooldown, balance.orbital_cooldown, strike_state, point, balance.orbital_price,
		"Подтвердить удар" if aiming else "Выбрать точку", storm or pending or game.orbital.cooldown > 0.0
		or game.combat_points < balance.orbital_price or (aiming and not _selection.is_finite()))
	_cancel_strike.disabled = not aiming
	var targets: int = game.recovery_targets().size()
	var repair_state := "Нет повреждённых целей" if targets == 0 else "Недостаточно средств" if game.combat_points < balance.recovery_price else ""
	_support_state(_recovery, game.recovery_left, balance.recovery_cooldown, repair_state,
		"До %d%% HP · объектов %d" % [roundi(balance.recovery_fraction * 100), targets], balance.recovery_price,
		"Активировать", game.recovery_left > 0.0 or not repair_state.is_empty())

func _support_state(card: SupportCard, left: float, period: float, reason: String, detail: String,
		price: int, action: String, blocked: bool) -> void:
	var timing := AsterUI.timer(left) if left > 0.00001 else "Готово"
	var status := reason if not reason.is_empty() else "Перезарядка · %s" % timing if left > 0.00001 else "Готово"
	card.details.text = "%s\n%s · %s" % [status, detail, AsterUI.count(price)]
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
		if site.type == AsterTurretTuning.Type.DREADNOUGHT:
			var gun := site.dreadnought
			var installed := is_instance_valid(gun)
			built += int(installed)
			var ammo := _health(gun.rounds, gun.capacity()) if installed else "—"
			var status := "Готова" if installed else "—"
			if installed:
				if gun.fault.severity:
					status = "Клин · РМ-4 / КСМ"
				elif gun.reload_left > 0.0:
					status = "Загрузка БК"
				elif gun.rounds == 0:
					status = "Нет БК"
				elif gun.cooldown > 0.0:
					status = "Перезаряжается"
				elif gun.aim_point.is_finite():
					status = "Наведение"
			rows[site.type].append([str(site.ordinal), "—", "—", ammo,
				[status, AsterUI.DANGER if status.begins_with("Клин") or status == "Нет БК" else AsterUI.INK]])
			continue
		var mount := site.turret
		var installed := is_instance_valid(mount)
		var hp := _health(mount.hp, mount.max_hp) if installed else "—"
		var shells := _health(mount.rounds, mount.capacity()) if installed else "—"
		var state := "—"
		if installed and mount.rebuilding:
			state = "Восстанавливается" if mount.hp > 0.0 else "Разрушена"
		elif installed:
			built += 1
			state = "Клин · РМ-4 / КСМ" if mount.fault.severity else "Опора заблокирована" if not site.can_build() else "Перезаряжается" if mount.reload_left > 0.0 else "Нет БК" if not mount.ready_to_fire() else "Ведёт огонь" if is_instance_valid(mount.target) and mount._shot_timer > 0.0 else "Готова"
			if mount.air_pod and not mount.fault.severity and site.can_build() and mount.rounds > 0:
				state = "Земля %d   ·   ПВО %d" % [mount.ground_rounds(), mount.air_pod.rounds]
		rows[site.type].append([str(site.ordinal), hp, AsterUI.amount(game.fortification_tuning.turret_armor()) if installed else "—", shells,
			[state, AsterUI.DANGER if installed and (mount.hp <= 0.0 or state.begins_with("Клин") or state == "Нет БК") else AsterUI.INK]])
	_turret_totals.text = "Огневые установки   %d/%d" % [built, game.turret_sites.size()]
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
			if drone.sand.down:
				state = "Отказ" if drone.sand.landed else "Посадка"
				task = "РМ-4 / КСМ"
			elif drone.servicing():
				state = "Обслуживается"
				task = "Станция"
			rows.append([drone.title, _health(drone.hp, drone.max_hp), AsterUI.amount(drone.upgrades.stat(AsterDroneTuning.Path.ARMOR)),
				task, "%s ед." % AsterUI.count(drone.payload) if drone.payload > 0 else "—", state])
	else:
		for robot: AsterEngineer in fleet.robots:
			var assignment := robot.assignment
			var state := "В пути" if robot.is_traveling() else "В работе" if robot.working else "Обслуживается" if robot.servicing else "Резерв"
			var task: String = "Станция" if robot.servicing else "Ремонт · " + assignment.title if is_instance_valid(assignment) else "—"
			if robot.sand.down:
				state = "Отказ" if robot.sand.landed else "Посадка"
				task = "РМ-4 / КСМ"
			elif robot.mine_slot >= 0:
				task = "Периметр · №%d" % (robot.mine_slot + 1)
				state = "К станции" if not robot.mine_cargo and robot.is_traveling() else "Загрузка" if not robot.mine_cargo else "В пути" if robot.is_traveling() else "Установка"
			rows.append([robot.title, _health(robot.hp, robot.max_hp),
				AsterUI.amount(fleet.robot_tuning.stat(AsterEngineeringTuning.Robot.ARMOR)), task, "МП-10" if robot.mine_cargo else "—", state])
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
	_orbital_summary.text = "%s  ·  %s  ·  %s" % [warehouse.link_status(), phase, current]
	_orbital_summary.add_theme_color_override(&"font_color", AsterUI.INK if warehouse.fleet_ready else AsterUI.DANGER)
	_orbital_queue.update_rows(AsterSupplyPanel.delivery_rows(warehouse))

func _health(current: float, maximum: float) -> String:
	return "%s / %s" % [AsterUI.count(ceili(current)), AsterUI.count(ceili(maximum))]
