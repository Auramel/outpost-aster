class_name AsterTuningPanel
extends ColorRect

enum Page { ARMORY, BASE, COMMANDER, MAP, RACK }
const Catalog = preload("res://scripts/weapon_tuning.gd")
const Kind = Catalog.Kind
const Products := Catalog.Products
enum BaseTab { BUILD, ECONOMY, DRONES, FORTIFICATIONS, STOCK }
enum DroneTab { RELOAD, TECHNICAL, ORBITAL }

const Station = AsterEngineeringTuning.Station
static var ARMORY_TABS := Products.TURRETS.map(Products.title) + ["Оружие", "Экипировка"]
const BASE_TABS := ["Строительство", "Экономика", "Дроны", "Укрепления", "Склад"]
const DRONE_TABS := ["Курьеры", "Технические", "Доставщик"]
const ROLES := ["Сначала стрелки и наземные цели", "Приоритет · броня на земле", "ПВО · камикадзе и десант",
	"Катапульты и скопления", "Сверхтанки, группы и тяжёлые цели"]
const AMMO_TITLES := ["Зажигательные патроны", "Бронебойные снаряды", "Осколочные патроны", "Кассетные ракеты", "Осколочно-фугасные снаряды"]
const AMMO_EFFECTS := ["Поджигают жука после пробития", "Пробивают более толстую броню",
	"Задевают соседние воздушные цели", "Увеличивают радиус поражения ракеты", "Увеличивают урон и радиус взрыва"]
const TURRET_FIELDS := ["Скорострельность", "Дальность обнаружения", "Боезапас", "Стабилизация"]
const TURRET_UNITS := ["выстр./с", "м", "шт.", "%"]
const RIFLE_FIELDS := ["", "", "Точность", "Компенсация отдачи", "Бронепробитие", "Ёмкость магазина", "Переносимый боезапас", "Дальность стрельбы"]
const RIFLE_UNITS := ["выстр./с", "ед.", "%", "%", "ед.", "патр.", "патр.", "м"]

# The grid defines the scope, including groups that span more than one tuning
# resource (equipment) or use only part of one resource (fortifications).
class UpgradeGroup:
	var grid: GridContainer
	var button: Button
	var available: Array[AsterUpgradeCard] = []
	var price := 0

	func refresh(game: Node) -> void:
		var currency: AsterTuning.Currency = game.terminal_currency()
		var unit := "КО" if currency == AsterTuning.Currency.COMMAND else "БО"
		var soonest := INF
		price = 0
		available.clear()
		for card: AsterUpgradeCard in grid.get_children():
			var left := card.tuning.remaining(card.index)
			if left > 0.0:
				soonest = minf(soonest, left)
				continue
			var cost := card.tuning.upgrade_price(card.index)
			if cost > 0 and card.tuning.upgrade_currency(card.index) == currency:
				price += cost
				available.append(card)
		var funds: int = game.funds(currency)
		button.disabled = available.is_empty() or price > funds
		if available.is_empty():
			button.text = "Установка · %s" % AsterUI.timer(soonest) if is_finite(soonest) else "Все улучшения установлены"
			button.tooltip_text = ""
			return
		button.text = "Улучшить все · %s %s" % [AsterUI.count(price), unit]
		button.tooltip_text = "По одному уровню каждой свободной ветки группы. Улучшений в заказе — %d." % available.size()
		if price > funds:
			button.tooltip_text += "\nНе хватает %s %s." % [AsterUI.count(price - funds), unit]

var base_tab := BaseTab.BUILD
var drone_tab := DroneTab.RELOAD
var armory_tab := 0
var weapon_tab := 0
var _weapon_tabs: Array[Button]
var _game: Node
var _title: Label
var _funds: Label
var _status_row: HBoxContainer
var _status: Label
var codex_button: Button
var _close: Button
var _armory_tabs: Array[Button]
var _base_tabs: Array[Button]
var _drone_tabs: Array[Button]
var _scroll: ScrollContainer
var _page_body: VBoxContainer
var _grid: GridContainer
var _fleet_footer: VBoxContainer
var _cards: Array[AsterUpgradeCard] = []
var _groups: Array[UpgradeGroup] = []
var _engineering_panel: AsterEngineeringPanel
var _fleet_summary: Label
var _fleet_buy: Button
var _refresh_left := 0.0

func setup(game: Node) -> void:
	_game = game
	color = AsterUI.WASH
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -730
	panel.offset_right = 730
	panel.offset_top = -453
	panel.offset_bottom = 453
	panel.add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.BACKGROUND, AsterUI.FRAME, 22))
	var body := AsterUI.column(panel, 9)
	var header := HBoxContainer.new()
	body.add_child(header)
	_title = AsterUI.label(header, "", 36, AsterUI.INK, &"UIHeading")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_funds = AsterUI.label(header, "", 26, AsterUI.INK, &"UIValue")
	_funds.custom_minimum_size.x = 204
	_funds.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_armory_tabs = AsterUI.tabs(body, ARMORY_TABS, select_armory)
	_weapon_tabs = AsterUI.tabs(body, Catalog.NAMES.slice(0, Kind.KNIFE), select_weapon)
	_base_tabs = AsterUI.tabs(body, BASE_TABS, select_base)
	_drone_tabs = AsterUI.tabs(body, DRONE_TABS, select_drone)
	_status_row = HBoxContainer.new()
	body.add_child(_status_row)
	_status = AsterUI.label(_status_row, "", 19, AsterUI.MUTED)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status.custom_minimum_size.y = 31
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_scroll = AsterUI.scroll(body)
	_fleet_footer = VBoxContainer.new()
	body.add_child(_fleet_footer)
	var footer := HBoxContainer.new()
	body.add_child(footer)
	var hint := AsterUI.label(footer, "Esc · Закрыть терминал", 17, AsterUI.MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	codex_button = AsterUI.button(footer, "Энциклопедия")
	codex_button.custom_minimum_size.x = 202
	_close = AsterUI.button(footer, "Закрыть")
	_close.custom_minimum_size.x = 151
	_close.pressed.connect(func() -> void: _game.set_tuning(false))
	hide()

func show_menu() -> void:
	show()
	var armory: bool = _game.terminal_page == Page.ARMORY
	_title.text = AsterOutpost.TERMINAL_TITLES[_game.terminal_page]
	codex_button.visible = armory
	_armory_tabs[0].get_parent().visible = armory
	_base_tabs[0].get_parent().visible = not armory
	if armory:
		select_armory(0)
		_armory_tabs[0].grab_focus()
	else:
		select_base(BaseTab.BUILD)
		_base_tabs[0].grab_focus()

func select_armory(tab: int) -> void:
	armory_tab = tab
	for index in range(_armory_tabs.size()):
		_armory_tabs[index].set_pressed_no_signal(index == tab)
	if tab == 5:
		select_weapon(_game.player.weapons.primary)
		return
	_start_page(false)
	match tab:
		0, 1, 2, 3, 4: _add_turret(_game.turret_tunings[tab])
		6: _add_equipment()
	refresh()

func select_weapon(id: int) -> void:
	if id < 0 or id >= _weapon_tabs.size():
		return
	weapon_tab = id
	_start_page(false)
	_weapon_tabs[0].get_parent().show()
	for index in _weapon_tabs.size():
		_weapon_tabs[index].set_pressed_no_signal(index == id)
	if id == Kind.RIFLE:
		_add_rifle()
	else:
		var tuning: AsterTuning = _game.player.weapons.tunings[id]
		for path: int in Catalog.STATS[id]:
			if tuning.level_cap(path) <= 0:
				continue
			if path == Catalog.RADIUS:
				_add_stat(tuning, path, "Радиус взрыва", "м")
				continue
			var title: String = RIFLE_FIELDS[path]
			var unit: String = RIFLE_UNITS[path]
			if id == Kind.LAUNCHER and path == Catalog.P.RESERVE:
				unit = "ракет"
			_add_stat(tuning, path, title, unit, 100.0 if unit == "%" else 1.0, 0.0, "Снижение разброса" if path == Catalog.P.ACCURACY else "")
	refresh()

func select_base(tab: int) -> void:
	base_tab = tab as BaseTab
	drone_tab = DroneTab.RELOAD
	for index in range(_base_tabs.size()):
		_base_tabs[index].set_pressed_no_signal(index == tab)
	if base_tab == BaseTab.DRONES:
		select_drone(DroneTab.RELOAD)
		return
	_start_page(false)
	match base_tab:
		BaseTab.BUILD:
			_engineering_panel = AsterEngineeringPanel.new()
			_page_body.add_child(_engineering_panel)
			_engineering_panel.setup(_game)
			_engineering_panel.order_placed.connect(refresh)
		BaseTab.ECONOMY:
			for path in range(2):
				_add(_game.economy_tuning, path, ["Боевая экономика", "Командная экономика"][path], "Бонус к награде за уничтожение жуков",
					_economy_value.bind(path), null, "%")
		BaseTab.FORTIFICATIONS:
			for kind in AsterFortificationTuning.Kind.values():
				_new_grid(AsterFortificationTuning.GROUPS[kind])
				for field in AsterFortificationTuning.Path.values():
					var health: bool = field == AsterFortificationTuning.Path.HP
					var shared_health: bool = kind == AsterFortificationTuning.Kind.TURRET and health
					_add(_game.fortification_tuning, AsterFortificationTuning.branch(kind, field), AsterFortificationTuning.FIELDS[field],
						"Множитель к базовой прочности" if shared_health else "", _fortification_value.bind(kind, field),
						null, "%" if shared_health else "HP" if health else "ед.")
		BaseTab.STOCK:
			var warehouse: AsterSupply = _game.warehouse
			_add_stat(warehouse, AsterSupply.Path.CAPACITY, "Вместимость", "%", 100.0, 100.0)
			_add_stat(warehouse, AsterSupply.Path.PRICE, "Скидка на боеприпасы", "%", 100.0)
			_add(warehouse, AsterSupply.Path.AUTOMATION, "Автозакупка", "Пополняет наименее заполненный калибр за КО при доступной флотилии.")
	refresh()

func select_drone(tab: int) -> void:
	drone_tab = tab as DroneTab
	for index in range(_drone_tabs.size()):
		_drone_tabs[index].set_pressed_no_signal(index == tab)
	_start_page(true)
	if drone_tab == DroneTab.ORBITAL:
		var tuning: AsterOrbitalTuning = _game.warehouse.transport
		_add_stat(tuning, AsterOrbitalTuning.Path.CAPACITY, "Грузоподъёмность", "груз. ед.")
		_add_stat(tuning, AsterOrbitalTuning.Path.FLIGHT, "Скорость доставки", "с")
		_add_stat(tuning, AsterOrbitalTuning.Path.UNLOAD, "Время разгрузки", "с")
	else:
		_add_fleet(drone_tab == DroneTab.RELOAD)
	_add(_game.fleet_tuning, 0, "Автопополнение парка", "Заказывает курьеров и КСМ за КО до полного состава парка.", Callable(), _fleet_footer)
	refresh()

func _start_page(drones: bool) -> void:
	_weapon_tabs[0].get_parent().hide()
	_drone_tabs[0].get_parent().visible = drones
	_status_row.visible = not drones or drone_tab == DroneTab.ORBITAL
	for group in _groups:
		if group.button.get_parent() == _status_row:
			_status_row.remove_child(group.button)
			group.button.queue_free()
	_groups.clear()
	if is_instance_valid(_page_body):
		_scroll.remove_child(_page_body)
		_page_body.queue_free()
	for child in _fleet_footer.get_children():
		_fleet_footer.remove_child(child)
		child.queue_free()
	_cards.clear()
	_engineering_panel = null
	_fleet_summary = null
	_fleet_buy = null
	_grid = null
	_page_body = AsterUI.column(_scroll, 10)
	_scroll.set_deferred(&"scroll_vertical", 0)

func _new_grid(title := "") -> void:
	var heading := _status_row
	if not title.is_empty():
		heading = HBoxContainer.new()
		_page_body.add_child(heading)
		var label := AsterUI.label(heading, title, 23, AsterUI.INK, &"UIHeading")
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override(&"h_separation", 12)
	_grid.add_theme_constant_override(&"v_separation", 12)
	_page_body.add_child(_grid)
	_grid.sort_children.connect(_match_card_sizes.bind(_grid), CONNECT_DEFERRED)
	var group := UpgradeGroup.new()
	group.grid = _grid
	group.button = AsterUI.button(heading, "", 31)
	group.button.add_theme_font_size_override(&"font_size", 19)
	group.button.custom_minimum_size.x = 308
	group.button.pressed.connect(_purchase_group.bind(group))
	_groups.append(group)

func _purchase_group(group: UpgradeGroup) -> void:
	if not is_visible_in_tree() or not _groups.has(group) or group.button.disabled:
		return
	# A timer may have finished, or another system spent funds since the last
	# refresh. Never charge for a newly available rank at an unadvertised price.
	var shown_price := group.price
	group.refresh(_game)
	if not group.button.disabled and shown_price == group.price:
		for card in group.available:
			_game.purchase_tuning(card.tuning, card.index)
	refresh()

func _match_card_sizes(grid: GridContainer) -> void:
	if not is_instance_valid(grid) or not grid.is_inside_tree():
		return
	var cards := grid.get_children()
	var header_height := 0.0
	for card: AsterUpgradeCard in cards:
		header_height = maxf(header_height, card._header.get_minimum_size().y)
	var minimum := Vector2.ZERO
	for card: AsterUpgradeCard in cards:
		if not is_equal_approx(card._header.custom_minimum_size.y, header_height):
			card._header.custom_minimum_size.y = header_height
		minimum = minimum.max(card.content_minimum())
	minimum = minimum.ceil()
	for card: AsterUpgradeCard in cards:
		if card.custom_minimum_size != minimum:
			card.custom_minimum_size = minimum

func _add(target: AsterTuning, path: int, title: String, description := "", values := Callable(),
		parent: Control = null, unit := "", parameter_title := "Параметр") -> AsterUpgradeCard:
	if parent == null:
		if _grid == null:
			_new_grid()
		parent = _grid
	var card := AsterUpgradeCard.new()
	parent.add_child(card)
	var heading := title if unit.is_empty() else "%s (%s)" % [title, unit]
	card.setup(_game, target, path, heading, description, values, parameter_title)
	card.button.pressed.connect(refresh)
	_cards.append(card)
	return card

func _add_stat(target: AsterTuning, path: int, title: String, unit: String, scale := 1.0, offset := 0.0, caption := "") -> void:
	_add(target, path, title, caption, _number.bind(target, path, scale, offset), null, unit)

func _number(level: int, target: AsterTuning, path: int, scale: float, offset: float) -> Array:
	return [["", AsterUI.amount(target.stat(path, level) * scale + offset)]]

func _economy_value(level: int, path: int) -> Array:
	return [["", "+%s" % AsterUI.count(_game.economy_tuning.income_bonus(path, level))]]

func _fortification_value(level: int, kind: int, field: int) -> Array:
	var value: float = _game.fortification_tuning.stat_for(kind, field, level)
	var shared := kind == AsterFortificationTuning.Kind.TURRET and field == AsterFortificationTuning.Path.HP
	return [["", AsterUI.amount(value * 100.0 if shared else value)]]

func _stinger_value(level: int, tuning: AsterTurretTuning) -> Array:
	var path := AsterTurretTuning.StingerPath.PENETRATION
	var bonus := tuning.penetration() - tuning.stat(path)
	return [["Пробитие", AsterUI.amount(tuning.stat(path, level) + bonus)], ["Урон", AsterUI.amount(tuning.damage(level))]]

func _add_turret(tuning: AsterTurretTuning) -> void:
	var titles: Array = TURRET_FIELDS.duplicate()
	var units: Array = TURRET_UNITS.duplicate()
	match tuning.type:
		AsterTurretTuning.Type.STINGER:
			titles[0] = "Бронепробитие"
			units[0] = "ед."
		AsterTurretTuning.Type.BULBA:
			titles = ["Пауза между залпами", "Дальность обнаружения", "Боезапас", "Радиус взрыва", "", "Ракет в залпе"]
			units = ["с", "м", "ракет", "м", "", "шт."]
		AsterTurretTuning.Type.DREADNOUGHT:
			titles = ["Перезарядка", "Дальность", "Радиус взрыва", "Боезапас"]
			units = ["с", "м", "м", "снарядов"]
		AsterTurretTuning.Type.THRESHER, AsterTurretTuning.Type.DRAGONFLY:
			pass
	for path in range(tuning.path_count()):
		if tuning.level_cap(path) == 0 or path == AsterTurretTuning.Path.SPECIAL_AMMO:
			continue
		if tuning.type == AsterTurretTuning.Type.STINGER and path == AsterTurretTuning.StingerPath.PENETRATION:
			_add(tuning, path, titles[path], "", _stinger_value.bind(tuning))
			continue
		var percent: bool = units[path] == "%"
		_add_stat(tuning, path, titles[path], units[path], 100.0 if percent else 1.0, 0.0, "Меньше разброс и отдача" if percent else "")
	_add(tuning, AsterTurretTuning.Path.SPECIAL_AMMO, AMMO_TITLES[tuning.type], AMMO_EFFECTS[tuning.type])

func _add_rifle() -> void:
	var rifle: AsterRifleTuning = _game.player.rifle_tuning
	for path in range(rifle.path_count()):
		if rifle.level_cap(path) <= 0:
			continue
		var percent: bool = RIFLE_UNITS[path] == "%"
		var caption: String = {AsterRifleTuning.Path.ACCURACY: "Снижение разброса", AsterRifleTuning.Path.RECOIL: "Снижение отдачи"}.get(path, "")
		_add_stat(rifle, path, RIFLE_FIELDS[path], RIFLE_UNITS[path], 100.0 if percent else 1.0, 0.0, caption)

func _add_equipment() -> void:
	_new_grid("Снаряжение оператора")
	_grid.columns = 3
	_add_stat(_game.player.operator_tuning, AsterPlayerTuning.Path.HEALTH, "Максимальное здоровье", "HP")
	_add_stat(_game.player.operator_tuning, AsterPlayerTuning.Path.ARMOR, "Броня", "ед.")
	_add_stat(_game.player.repair_tuning, AsterRepairTuning.Path.RATE, "Скорость ремонта", "HP/с")
	_add_stat(_game.player.repair_tuning, AsterRepairTuning.Path.RANGE, "Дальность ремонта", "м")
	_add(_game.player.repair_tuning, AsterRepairTuning.Path.AREA, "Площадной ремонт", "Удерживайте %s для ремонта выбранного объекта и соседних видимых сооружений." % AsterSettings.binding_name(&"fire"))
	_add(_game.player.operator_tuning, AsterPlayerTuning.Path.THERMAL, "Тепловизор", "Выделяет живых жуков в темноте. Переключение — %s." % AsterSettings.binding_name(&"thermal"))

	_add(_game.player.operator_tuning, AsterPlayerTuning.Path.STORM, "Герметизация", "Герметичный шлем и фильтр защищают от песчаной бури.")

func _add_fleet(reloading: bool) -> void:
	var heading := HBoxContainer.new()
	_page_body.add_child(heading)
	_fleet_summary = AsterUI.label(heading, "", 21, AsterUI.INK, &"UIValue")
	_fleet_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fleet_buy = AsterUI.button(heading, "")
	_fleet_buy.custom_minimum_size.x = 243
	_fleet_buy.pressed.connect(func() -> void:
		if reloading:
			_game.purchase_drone()
		else:
			_game.purchase_engineer()
		refresh())
	_new_grid(Products.service(&"loader" if reloading else &"ksm"))
	if reloading:
		var tuning: AsterDroneTuning = _game.drone_tuning
		_add(tuning, AsterDroneTuning.Path.PAYLOAD, "Грузоподъёмность", "", _payload.bind(tuning), null, "шт.", "Калибр")
		_add_stat(tuning, AsterDroneTuning.Path.SPEED, "Скорость полёта", "м/с")
		_add_stat(tuning, AsterDroneTuning.Path.RELOAD, "Скорость перезарядки турели", "%", 100.0, 0.0, "Сокращение времени замены кассеты")
		_add_stat(tuning, AsterDroneTuning.Path.HP, "Прочность", "HP")
		_add_stat(tuning, AsterDroneTuning.Path.ARMOR, "Броня", "ед.")
	else:
		for path in range(_game.engineering.robot_tuning.path_count()):
			_add_stat(_game.engineering.robot_tuning, path, ["Скорость полёта", "Скорость ремонта", "Прочность", "Броня"][path],
				["м/с", "HP/с", "HP", "ед."][path])
	_new_grid("Станция обслуживания")
	var station: AsterEngineeringTuning = _game.ammo_fleet.station_tuning if reloading else _game.engineering.station_tuning
	_add_stat(station, Station.HEAL, "Восстановление на станции", "HP/с")
	_add_stat(station, Station.PRODUCTION, "Время производства", "с")
	_add_stat(station, Station.PRICE, "Стоимость машины", "КО")
	if reloading:
		_add_stat(station, Station.LOADING, "Время загрузки", "с")

func _payload(level: int, tuning: AsterDroneTuning) -> Array:
	var rows: Array = []
	for kind in AsterTurretTuning.Type.values():
		rows.append([Products.code(Products.TURRETS[kind]), AsterUI.count(tuning.payload_for(kind, level))])
	return rows

func accepts(target: AsterTuning, path: int) -> bool:
	return is_visible_in_tree() and card_for(target, path) != null

func card_for(target: AsterTuning, path: int) -> AsterUpgradeCard:
	for card in _cards:
		if card.tuning == target and card.index == path:
			return card
	return null

func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = 0.22
		refresh()

func refresh() -> void:
	var currency: AsterTuning.Currency = _game.terminal_currency()
	_funds.text = "%s %s" % [AsterUI.count(_game.funds(currency)), "БО" if currency == AsterTuning.Currency.COMBAT else "КО"]
	if _game.terminal_page == Page.ARMORY:
		if armory_tab < AsterTurretTuning.Type.size():
			var tuning: AsterTurretTuning = _game.turret_tunings[armory_tab]
			var levels := Vector2i.ZERO
			for path in range(tuning.path_count()):
				levels += Vector2i(tuning.upgrade_level(path), tuning.level_cap(path))
			_status.text = "%s  ·  Модернизация семейства %d/%d  ·  Действует на все установки, включая будущие" % [ROLES[armory_tab], levels.x, levels.y]
		elif armory_tab == 5:
			var player: AsterPlayer = _game.player
			_status.text = "%s   ·   %s" % [Catalog.NAMES[weapon_tab], Catalog.TITLES[weapon_tab]]
			if weapon_tab == player.weapons.primary:
				_status.text += "   ·   Магазин %d/%d   ·   Резерв %d/%d" % [
					player.magazine, player.magazine_capacity(), player.reserve, player.reserve_capacity()]
			else:
				_status.text += "   ·   Смена оружия на складе"
		else:
			_status.text = "%s   ·   Ремкомплект %s" % [Products.service(&"operator"), Products.title(&"repair")]
	else:
		_status.text = ["Оборонительные установки", "Доходы крепости", "Парки и станции", "Независимые ветки укреплений", "Модернизация склада"][base_tab]
		if base_tab == BaseTab.DRONES and drone_tab == DroneTab.ORBITAL:
			_status.text = "%s · %s · %s" % [Products.service(&"orbital_courier"), "Флотилия на связи" if _game.warehouse.fleet_ready else "Флотилия недоступна", _game.warehouse.flight_phase()]
	if _engineering_panel != null:
		_engineering_panel.refresh()
	if _fleet_buy != null:
		_refresh_fleet()
	for card in _cards:
		card.refresh()
	for group in _groups:
		group.refresh(_game)

func _refresh_fleet() -> void:
	var reloading := drone_tab == DroneTab.RELOAD
	var fleet: Node3D = _game.ammo_fleet if reloading else _game.engineering
	var alive: int = _game.ammo_fleet.drones.size() if reloading else _game.engineering.robots.size()
	var limit: int = _game.balance.drone_limit if reloading else _game.balance.engineer_limit
	var reserved: int = fleet.orders.size()
	var price := roundi(fleet.station_tuning.stat(Station.PRICE))
	_fleet_summary.text = "Парк %d/%d  ·  В производстве %d  ·  В очереди %d  ·  Готовность %s" % [
		alive, limit, int(reserved > 0), maxi(0, reserved - 1), AsterUI.timer(fleet.production_left) if reserved > 0 else "—"]
	_fleet_buy.text = "Парк укомплектован" if alive >= limit else "Парк в производстве" if alive + reserved >= limit else "Заказать · %s КО" % AsterUI.count(price)
	_fleet_buy.disabled = alive + reserved >= limit or _game.command_points < price
	if _game.command_points < price and alive + reserved < limit:
		_fleet_summary.text += "  ·  Недостаточно КО"
