class_name AsterTuningPanel
extends ColorRect

enum LogisticsTab { NONE, DRONES, SUPPLY, ENGINEERING, EQUIPMENT, BUILD }
enum EquipmentTab { OPERATOR, REPAIR }
enum Page { ARMORY, BASE, COMMANDER }

const Icons = preload("res://scripts/terminal_icons.gd")
const Glyph = Icons.Glyph
const TITLES := ["Скорострельность", "Урон", "Обнаружение", "Ёмкость", "Стабилизация"]
const PATH_NOTES := [
	"Темп огня · боковые блоки привода",
	"Урон попадания · кольца на стволах",
	"Радиус поиска · блок оптики",
	"Боезапас · новые ящики, два с третьего уровня",
	"Меньше подброс и разброс · амортизаторы",
]

const SPECIAL_NOTES := [
	"Темп огня",
	"Урон попадания",
	"Радиус поиска целей",
	"Максимальный боезапас",
	"Меньше отдача и разброс",
]
const STINGER_TITLES := ["Бронепробитие", "Урон", "Обнаружение", "Ёмкость", "Точность"]
const STINGER_NOTES := [
	"Пробивает более толстую броню",
	"Урон одного снаряда",
	"Радиус поиска бронецелей",
	"Максимальный боезапас",
	"Меньше разброс выстрела",
]
const BULBA_TITLES := ["Пауза между залпами", "Урон", "Обнаружение", "Ёмкость", "Радиус взрыва", "", "Ракет в залпе"]
const BULBA_NOTES := [
	"Пауза после последней ракеты",
	"Урон ракеты в центре взрыва",
	"Радиус поиска скоплений",
	"Максимальный боезапас",
	"Площадь поражения каждой ракеты",
	"",
	"Больше пусков за один залп",
]
const SUPPORT_TITLES := ["Количество залпов", "Урон", "Дальность", "Радиус взрыва"]
const SUPPORT_NOTES := ["Больше залпов и снарядов за активацию", "Урон в центре взрыва", "Дальность огневой поддержки", "Больше площадь удара"]
const AMMO_TITLES := ["Зажигательные патроны", "Бронебойные снаряды", "Осколочные патроны", "Кассетные ракеты"]
const AMMO_NOTES := ["Поджигают жука после пробития", "Глубже пробивают броню", "Задевают соседние воздушные цели", "Накрывают бо́льшую площадь"]
const ROLES := [
	"Универсальная оборона",
	"Максимальный запас здоровья цели, затем дистанция",
	"Противовоздушная оборона",
	"Навесный огонь по скоплениям наземных целей",
	"Вызываемая огневая поддержка",
]

const TURRET_ICONS := [Glyph.BOLT, Glyph.DAMAGE, Glyph.SIGNAL, Glyph.AMMO, Glyph.RECOIL]
const STINGER_ICONS := [Glyph.PIERCE, Glyph.DAMAGE, Glyph.SIGNAL, Glyph.AMMO, Glyph.AIM]
const BULBA_ICONS := [Glyph.CLOCK, Glyph.DAMAGE, Glyph.SIGNAL, Glyph.AMMO, Glyph.FRAGMENT, Glyph.CLUSTER, Glyph.BARRAGE]
const SUPPORT_ICONS := [Glyph.BARRAGE, Glyph.DAMAGE, Glyph.TARGET, Glyph.FRAGMENT]
const AMMO_ICONS := [Glyph.FLAME, Glyph.PIERCE, Glyph.FRAGMENT, Glyph.CLUSTER]
const DRONE_ICONS := [Glyph.CRATE, Glyph.SPEED, Glyph.RELOAD, Glyph.HEALTH, Glyph.SHIELD]
const SUPPLY_ICONS := [Glyph.CRATE, Glyph.COINS, Glyph.DELIVERY, Glyph.RELOAD, Glyph.AUTOMATION]
const ROBOT_ICONS := [Glyph.SPEED, Glyph.REPAIR, Glyph.HEALTH, Glyph.SHIELD]
const STATION_ICONS := [Glyph.REPAIR, Glyph.CLOCK, Glyph.COINS, Glyph.AUTOMATION]
const RIFLE_ICONS := [Glyph.BOLT, Glyph.DAMAGE, Glyph.AIM, Glyph.RECOIL, Glyph.PIERCE, Glyph.MAGAZINE, Glyph.RELOAD]
const OPERATOR_ICONS := [Glyph.SPEED, Glyph.HEALTH, Glyph.SHIELD, Glyph.INTERACTION]
const REPAIR_ICONS := [Glyph.REPAIR, Glyph.TARGET, Glyph.FRAGMENT]
const FORTIFICATION_ICONS := [Glyph.HEALTH, Glyph.SHIELD]
const ECONOMY_ICONS := [Glyph.TARGET, Glyph.COINS]

const DRONE_TITLES := ["Грузоподъёмность", "Скорость полёта", "Скорость перезарядки", "Прочность", "Броня"]
const DRONE_NOTES := ["Боеприпасы за рейс по калибрам", "Скорость на маршруте", "Сокращает перезарядку турели", "Запас прочности дрона", "Поглощение урона"]
const SUPPLY_TITLES := ["Вместимость склада", "Закупочные цены", "Орбитальная доставка", "Загрузка дронов", "Автоматическая закупка"]
const SUPPLY_NOTES := ["Расширяет запасы всех калибров", "Уменьшает цену за единицу", "Сокращает время до посадки контейнера", "Сокращает остановку на складе", "Сам пополняет наименее заполненные запасы за КО"]

const ROBOT_TITLES := ["Скорость полёта", "Ремонт", "Прочность", "Броня"]
const ROBOT_NOTES := ["Скорость полёта КСМ", "Восстановление прочности за секунду", "Запас прочности КСМ", "Поглощение урона"]
const STATION_TITLES := ["Ремонт на станции", "Время сборки", "Цена КСМ", "Автовосполнение"]
const STATION_NOTES := ["Скорость восстановления на станции", "Время производства одного КСМ", "Стоимость следующего КСМ", "Поддерживает заданное число КСМ"]

const RIFLE_TITLES := ["Скорострельность", "Урон", "Точность", "Компенсация отдачи", "Бронепробитие", "Ёмкость магазина", "Скорость перезарядки"]
const RIFLE_NOTES := [
	"Темп огня · усиленный привод",
	"Урон попадания · новый дульный блок",
	"Меньше разброс · боковой блок юстировки",
	"Меньше подброс · амортизатор приклада",
	"Пробитие зональной брони · усиленный патронник",
	"Больше патронов · удлинённый магазин",
	"Быстрее замена магазина · новая направляющая",
]
const OPERATOR_TITLES := ["Скорость движения", "Максимальное здоровье", "Броня", "Скорость взаимодействия"]
const OPERATOR_NOTES := ["Темп ходьбы и бега", "Запас прочности оператора", "Поглощение входящего урона", "Быстрее доступ к воротам и терминалу"]
const REPAIR_TITLES := ["Скорость ремонта", "Дальность ремонта", "Площадной ремонт"]
const REPAIR_NOTES := ["Ремонт, восстановление и сборка", "Дальше достаёт рабочий луч", "Ремонтирует соседние видимые сооружения"]

const ECONOMY_TITLES := ["Боевая экономика", "Командная экономика"]
const ECONOMY_NOTES := ["Больше БО за уничтожение жуков", "Больше КО за уничтожение жуков"]

var _game: Node
var _appearance
var _funds: Label
var _operator_health: Label
var _status: Label
var _status_icon: TextureRect
var _armory_page: Button
var _base_page: Button
var _refresh_left := 0.0
var _cards: Array[PanelContainer] = []
var _card_icons: Array[TextureRect] = []
var _card_titles: Array[Label] = []
var _card_notes: Array[Label] = []
var _ranks: Array[Label] = []
var _values: Array[Label] = []
var _buy: Array[Button] = []
var _progress: Array[ProgressBar] = []
var _close: Button
var _armory_tabs: HBoxContainer
var _base_tabs: HBoxContainer
var _turret_tabs: Array[Button] = []
var _build_tab: Button
var _rifle_tab: Button
var _equipment_tab: Button
var _equipment_tabs: HBoxContainer
var _equipment_buttons: Array[Button] = []
var _economy_tab: Button
var _drones_tab: Button
var _warehouse_tab: Button
var _engineering_tab: Button
var _engineering_tabs: HBoxContainer
var _engineering_buttons: Array[Button] = []
var _engineering_panel: AsterEngineeringPanel
var _buy_drone: Button
var _supply_tabs: HBoxContainer
var _supply_orders: Button
var _supply_upgrades: Button
var _supply_panel: AsterSupplyPanel
var _supply_upgrades_open := false
var _grid: GridContainer
var _support_panel: VBoxContainer
var _support_stock: Label
var _recovery_panel: HBoxContainer
var _recovery_status: Label
var _recovery: Button

func setup(game: Node, appearance: Control) -> void:
	_game = game
	_appearance = appearance
	color = Color("#090f1bb5")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame := VBoxContainer.new()
	frame.custom_minimum_size = Vector2(1360, 840)
	center.add_child(frame)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", _appearance._style(Color("#152335"), Color("#61788d"), 1, 0, 27))
	frame.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override(&"separation", 13)
	panel.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	_armory_page = _appearance._button(header, "Боевой терминал")
	_base_page = _appearance._button(header, "Командный терминал")
	_armory_page.toggle_mode = true
	_base_page.toggle_mode = true
	Icons.button(_armory_page, Icons.glyph(Glyph.AMMO))
	Icons.button(_base_page, Icons.glyph(Glyph.FORTIFY))
	_armory_page.focus_mode = Control.FOCUS_NONE
	_base_page.focus_mode = Control.FOCUS_NONE
	_armory_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_base_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	_operator_health = _appearance._label(header, "", 20, _appearance.MUTED)
	_operator_health.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_funds = _appearance._label(header, "", 25, _appearance.AMBER)
	_funds.custom_minimum_size.x = 130
	_funds.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_funds.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var summary := HBoxContainer.new()
	content.add_child(summary)
	_status_icon = Icons.image(summary, null, Vector2(75, 50))
	_status = _appearance._label(summary, "", 17, _appearance.MUTED)
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_armory_tabs = HBoxContainer.new()
	var tabs := _armory_tabs
	content.add_child(tabs)
	for type in range(AsterTurretTuning.TITLES.size()):
		var button: Button = _appearance._button(tabs, AsterTurretTuning.TITLES[type])
		button.toggle_mode = true
		button.custom_minimum_size.y = 48
		Icons.button(button, Icons.TURRETS[type], 42)
		button.add_theme_font_size_override(&"font_size", 19)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_select_turret.bind(type))
		_turret_tabs.append(button)
	_rifle_tab = _appearance._button(tabs, "Автомат")
	_rifle_tab.toggle_mode = true
	Icons.button(_rifle_tab, Icons.RIFLE, 40)
	_rifle_tab.custom_minimum_size = Vector2(113, 48)
	_rifle_tab.add_theme_font_size_override(&"font_size", 19)
	_rifle_tab.pressed.connect(_select_tab.bind(true))
	_equipment_tab = _appearance._button(tabs, "Экипировка")
	_equipment_tab.toggle_mode = true
	Icons.button(_equipment_tab, Icons.OPERATOR, 35)
	_equipment_tab.add_theme_font_size_override(&"font_size", 19)
	_equipment_tab.pressed.connect(_select_tab.bind(false, false, LogisticsTab.EQUIPMENT))
	_base_tabs = HBoxContainer.new()
	content.add_child(_base_tabs)
	tabs = _base_tabs
	_build_tab = _appearance._button(tabs, "Строительство")
	_build_tab.toggle_mode = true
	Icons.button(_build_tab, Icons.glyph(Glyph.BUILD))
	_build_tab.add_theme_font_size_override(&"font_size", 19)
	_build_tab.pressed.connect(_select_tab.bind(false, false, LogisticsTab.BUILD))
	_economy_tab = _appearance._button(tabs, "Экономика")
	_economy_tab.toggle_mode = true
	Icons.button(_economy_tab, Icons.glyph(Glyph.COINS))
	_economy_tab.custom_minimum_size = Vector2(124, 48)
	_economy_tab.add_theme_font_size_override(&"font_size", 19)
	_economy_tab.pressed.connect(_select_tab.bind(false, true))
	_drones_tab = _appearance._button(tabs, "Дроны")
	_drones_tab.toggle_mode = true
	Icons.button(_drones_tab, Icons.DRONE, 40)
	_drones_tab.pressed.connect(_select_tab.bind(false, false, LogisticsTab.DRONES))
	_warehouse_tab = _appearance._button(tabs, "Склад")
	_warehouse_tab.toggle_mode = true
	Icons.button(_warehouse_tab, Icons.WAREHOUSE, 40)
	_warehouse_tab.pressed.connect(_select_tab.bind(false, false, LogisticsTab.SUPPLY))
	_engineering_tab = _appearance._button(tabs, "Инженерия")
	_engineering_tab.toggle_mode = true
	Icons.button(_engineering_tab, Icons.glyph(Glyph.REPAIR))
	_engineering_tab.add_theme_font_size_override(&"font_size", 19)
	_engineering_tab.pressed.connect(_select_tab.bind(false, false, LogisticsTab.ENGINEERING))
	_equipment_tabs = HBoxContainer.new()
	content.add_child(_equipment_tabs)
	var equipment_sections := ["Оператор", "Ремкомплект"]
	var equipment_models := [Icons.OPERATOR, Icons.REPAIR_TOOL]
	for index in range(equipment_sections.size()):
		var button: Button = _appearance._button(_equipment_tabs, equipment_sections[index])
		button.toggle_mode = true
		Icons.button(button, equipment_models[index], 40)
		button.pressed.connect(_select_equipment.bind(index))
		_equipment_buttons.append(button)
	_engineering_tabs = HBoxContainer.new()
	content.add_child(_engineering_tabs)
	var engineering_sections := ["Укрепления", "КСМ", "Станция КСМ"]
	var engineering_models := [Icons.FORTIFICATIONS[0], Icons.ROBOT, Icons.DEPOT]
	for index in range(engineering_sections.size()):
		var button: Button = _appearance._button(_engineering_tabs, engineering_sections[index])
		button.toggle_mode = true
		Icons.button(button, engineering_models[index], 40)
		button.pressed.connect(_select_engineering.bind(index))
		_engineering_buttons.append(button)
	_engineering_panel = AsterEngineeringPanel.new()
	content.add_child(_engineering_panel)
	_engineering_panel.setup(game, appearance)
	_engineering_panel.changed.connect(refresh)
	_buy_drone = _appearance._button(content, "")
	_buy_drone.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	Icons.button(_buy_drone, Icons.DRONE, 30)
	_buy_drone.pressed.connect(func() -> void:
		_game.purchase_drone()
		refresh()
	)
	_supply_tabs = HBoxContainer.new()
	content.add_child(_supply_tabs)
	_supply_orders = _appearance._button(_supply_tabs, "Запасы и закупка")
	_supply_orders.toggle_mode = true
	Icons.button(_supply_orders, Icons.CRATE, 40)
	_supply_orders.pressed.connect(_show_supply_upgrades.bind(false))
	_supply_upgrades = _appearance._button(_supply_tabs, "Модернизация")
	_supply_upgrades.toggle_mode = true
	Icons.button(_supply_upgrades, Icons.glyph(Glyph.UPGRADE))
	_supply_upgrades.pressed.connect(_show_supply_upgrades.bind(true))
	_supply_panel = AsterSupplyPanel.new()
	content.add_child(_supply_panel)
	_supply_panel.setup(game, appearance)
	_supply_panel.order_placed.connect(refresh)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override(&"h_separation", 12)
	_grid.add_theme_constant_override(&"v_separation", 10)
	content.add_child(_grid)
	for path in range(AsterRifleTuning.Path.size()):
		_add_card(_grid, path)
	_support_panel = VBoxContainer.new()
	content.add_child(_support_panel)
	_support_stock = _appearance._label(_support_panel, "", 18, _appearance.INK)
	_recovery_panel = HBoxContainer.new()
	content.add_child(_recovery_panel)
	_recovery_status = _appearance._label(_recovery_panel, "", 17, _appearance.AMBER)
	_recovery_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recovery = _appearance._button(_recovery_panel, "")
	Icons.button(_recovery, Icons.glyph(Glyph.REPAIR))
	_recovery.pressed.connect(func() -> void:
		_game.purchase_recovery()
		refresh())
	var footer := HBoxContainer.new()
	content.add_child(footer)
	var hint: Label = _appearance._label(footer, "Esc · Вернуться к обороне", 16, _appearance.MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_close = _appearance._button(footer, "Закрыть")
	Icons.button(_close, Icons.glyph(Glyph.CLOSE))
	_close.custom_minimum_size = Vector2(175, 44)
	_close.pressed.connect(func() -> void: _game.set_tuning(false))
	hide()

func _add_card(grid: GridContainer, path: int) -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 509
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override(&"panel", _appearance._style(Color("#1b2d42"), Color("#415b73"), 1, 0, 12))
	grid.add_child(card)
	_cards.append(card)
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override(&"separation", 5)
	card.add_child(contents)
	var top := HBoxContainer.new()
	contents.add_child(top)
	_card_icons.append(Icons.image(top, null, Vector2(28, 28)))
	var title: Label = _appearance._label(top, "", 21, _appearance.INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_titles.append(title)
	_ranks.append(_appearance._label(top, "", 16, _appearance.ACTIVE))
	_card_notes.append(_appearance._label(contents, "", 14, _appearance.MUTED))
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override(&"separation", 8)
	contents.add_child(bottom)
	var info: Label = _appearance._label(bottom, "", 17, _appearance.INK)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_values.append(info)
	var button: Button = _appearance._button(bottom, "")
	button.custom_minimum_size = Vector2(134, 41)
	Icons.button(button, Icons.glyph(Glyph.UPGRADE), 21)
	button.add_theme_font_size_override(&"font_size", 17)
	button.pressed.connect(_buy_upgrade.bind(path))
	_buy.append(button)
	var progress := ProgressBar.new()
	progress.max_value = 1.0
	progress.step = 0.0
	progress.show_percentage = false
	progress.custom_minimum_size.y = 6
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	contents.add_child(progress)
	_progress.append(progress)

func show_menu() -> void:
	show()
	_select_page(_game.terminal_page)
	_close.grab_focus()

func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = 0.14
		refresh()

func _select_page(page: Page) -> void:
	_armory_page.visible = page == Page.ARMORY
	_base_page.visible = page == Page.BASE
	_select_tab(false, false, LogisticsTab.NONE if page == Page.ARMORY else LogisticsTab.ENGINEERING)

func _select_turret(type: int) -> void:
	_game.turret_tuning_tab = type
	_select_tab(false)

func _show_supply_upgrades(value: bool) -> void:
	_supply_upgrades_open = value
	_select_tab(false, false, LogisticsTab.SUPPLY)

func _select_engineering(section: int) -> void:
	_game.engineering_tab = section
	_select_tab(false, false, LogisticsTab.ENGINEERING)

func _select_equipment(section: int) -> void:
	_game.equipment_tab = section
	_select_tab(false, false, LogisticsTab.EQUIPMENT)

func _select_tab(rifle: bool, economy := false, logistics := LogisticsTab.NONE) -> void:
	if not _game.terminal_allows(rifle, economy, logistics):
		return
	_game.rifle_tuning_open = rifle
	_game.economy_tuning_open = economy
	_game.logistics_tab = logistics
	var type: int = _game.turret_tuning_tab
	var drones := logistics == LogisticsTab.DRONES
	var warehouse := logistics == LogisticsTab.SUPPLY
	var engineering := logistics == LogisticsTab.ENGINEERING
	var construction := logistics == LogisticsTab.BUILD
	var equipment := logistics == LogisticsTab.EQUIPMENT
	var armory: bool = _game.terminal_page == Page.ARMORY
	var section: int = _game.engineering_tab
	var turret := not rifle and not economy and logistics == LogisticsTab.NONE
	var support := turret and type == AsterTurretTuning.Type.DREADNOUGHT
	_armory_page.set_pressed_no_signal(armory)
	_base_page.set_pressed_no_signal(not armory)
	_armory_tabs.visible = armory
	_base_tabs.visible = not armory
	for index in range(_turret_tabs.size()):
		_turret_tabs[index].set_pressed_no_signal(turret and type == index)
	_rifle_tab.set_pressed_no_signal(rifle)
	_build_tab.set_pressed_no_signal(construction)
	_equipment_tab.set_pressed_no_signal(equipment)
	_equipment_tabs.visible = equipment
	for index in range(_equipment_buttons.size()):
		_equipment_buttons[index].set_pressed_no_signal(equipment and index == _game.equipment_tab)
	_economy_tab.set_pressed_no_signal(economy)
	_drones_tab.set_pressed_no_signal(drones)
	_warehouse_tab.set_pressed_no_signal(warehouse)
	_engineering_tab.set_pressed_no_signal(engineering)
	_engineering_tabs.visible = engineering
	for index in range(_engineering_buttons.size()):
		_engineering_buttons[index].set_pressed_no_signal(index == section)
	var fortifications := engineering and section == AsterEngineeringPanel.Section.FORTIFICATIONS
	_engineering_panel.visible = construction or (engineering and not fortifications)
	_engineering_panel.set_construction_mode(construction)
	_buy_drone.visible = drones
	_supply_tabs.visible = warehouse
	_supply_orders.set_pressed_no_signal(not _supply_upgrades_open)
	_supply_upgrades.set_pressed_no_signal(_supply_upgrades_open)
	_supply_panel.visible = warehouse and not _supply_upgrades_open
	_grid.visible = not _supply_panel.visible and not construction
	_support_panel.visible = support
	_recovery_panel.visible = fortifications
	var titles: Array = RIFLE_TITLES if rifle else SUPPORT_TITLES if support else TITLES
	var notes: Array = RIFLE_NOTES if rifle else SUPPORT_NOTES if support else PATH_NOTES if type == AsterTurretTuning.Type.THRESHER else SPECIAL_NOTES
	var glyphs: Array = RIFLE_ICONS if rifle else SUPPORT_ICONS if support else TURRET_ICONS
	if turret and type == AsterTurretTuning.Type.STINGER:
		titles = STINGER_TITLES
		notes = STINGER_NOTES
		glyphs = STINGER_ICONS
	elif turret and type == AsterTurretTuning.Type.BULBA:
		titles = BULBA_TITLES
		notes = BULBA_NOTES
		glyphs = BULBA_ICONS
	if economy:
		titles = ECONOMY_TITLES
		notes = ECONOMY_NOTES
		glyphs = ECONOMY_ICONS
	elif equipment:
		var repairing: bool = _game.equipment_tab == EquipmentTab.REPAIR
		titles = REPAIR_TITLES if repairing else OPERATOR_TITLES
		notes = REPAIR_NOTES if repairing else OPERATOR_NOTES
		glyphs = REPAIR_ICONS if repairing else OPERATOR_ICONS
	elif drones:
		titles = DRONE_TITLES
		notes = DRONE_NOTES
		glyphs = DRONE_ICONS
	elif warehouse:
		titles = SUPPLY_TITLES
		notes = SUPPLY_NOTES
		glyphs = SUPPLY_ICONS
	elif fortifications:
		titles = ["Прочность", "Броня"]
		notes = ["Общий тюнинг запаса прочности", "Общий тюнинг поглощения урона"]
		glyphs = FORTIFICATION_ICONS
	elif engineering:
		var station := section == AsterEngineeringPanel.Section.STATION
		titles = STATION_TITLES if station else ROBOT_TITLES
		notes = STATION_NOTES if station else ROBOT_NOTES
		glyphs = STATION_ICONS if station else ROBOT_ICONS
	var ammo_card := _cards[AsterTurretTuning.Path.SPECIAL_AMMO]
	var ammo_slot: int = AsterTurretTuning.BulbaPath.SALVO_SIZE if turret and type == AsterTurretTuning.Type.BULBA else AsterTurretTuning.Path.SPECIAL_AMMO
	if ammo_card.get_index() != ammo_slot:
		_grid.move_child(ammo_card, ammo_slot)
	for path in range(_cards.size()):
		var special := turret and not support and path == AsterTurretTuning.Path.SPECIAL_AMMO
		_cards[path].visible = path < titles.size() or special
		if special:
			_card_titles[path].text = AMMO_TITLES[type]
			_card_notes[path].text = AMMO_NOTES[type]
			_card_icons[path].texture = Icons.glyph(AMMO_ICONS[type])
		elif path < titles.size():
			_card_titles[path].text = titles[path]
			_card_notes[path].text = notes[path]
			_card_icons[path].texture = Icons.glyph(glyphs[path])
	refresh()

func _buy_upgrade(path: int) -> void:
	_game.purchase_tuning(_game.selected_tuning(), path)
	refresh()

func _buy_support() -> void:
	_game.purchase_support()
	refresh()

func refresh() -> void:
	var target: AsterTuning = _game.selected_tuning()
	var currency: AsterTuning.Currency = _game.terminal_currency()
	_funds.text = "%d %s" % [_game.funds(currency), "БО" if currency == AsterTuning.Currency.COMBAT else "КО"]
	var health := ceili(_game.player.hp)
	_operator_health.text = "ЗДОРОВЬЕ %d / %d" % [health, _game.player.max_hp]
	_operator_health.add_theme_color_override(&"font_color", _appearance.DANGER if health <= _game.player.max_hp * 0.30 else _appearance.MUTED)
	if target == null:
		if _game.logistics_tab == LogisticsTab.BUILD:
			_status.text = "СТРОИТЕЛЬСТВО ТУРЕЛЕЙ"
			_status_icon.texture = Icons.glyph(Glyph.BUILD)
			_engineering_panel.refresh()
		return
	if target is AsterRifleTuning:
		_status_icon.texture = Icons.RIFLE
		_status.text = "АВТОМАТ АСТЕР   ·   Магазин  %d/%d   ·   Резерв  %d" % [_game.player.magazine, _game.player.magazine_capacity(), _game.player.reserve]
	elif target is AsterPlayerTuning:
		_status_icon.texture = Icons.OPERATOR
		_status.text = "ОПЕРАТОР   ·   Здоровье  %d/%d" % [ceili(_game.player.hp), _game.player.max_hp]
	elif target is AsterRepairTuning:
		_status_icon.texture = Icons.REPAIR_TOOL
		_status.text = "ПОЛЕВОЙ РЕМКОМПЛЕКТ"
	elif target is AsterEconomyTuning:
		_status_icon.texture = Icons.glyph(Glyph.COINS)
		_status.text = "ДОХОДЫ КРЕПОСТИ"
	elif target is AsterDroneTuning:
		_status_icon.texture = Icons.DRONE
		var count: int = _game.ammo_fleet.drones.size()
		var limit: int = _game.balance.drone_limit
		var price: int = _game.balance.drone_price
		_status.text = "ПАРК СНАБЖЕНИЯ   ·   Дроны %d/%d" % [count, limit]
		_buy_drone.disabled = count >= limit or _game.command_points < price
		_buy_drone.text = "Купить дрон · %d КО" % price if count < limit else "Парк укомплектован"
	elif target is AsterSupply:
		_status_icon.texture = Icons.WAREHOUSE
		_status.text = "СКЛАД БОЕПРИПАСОВ"
		if _supply_panel.visible:
			_supply_panel.refresh()
	elif target is AsterFortificationTuning:
		_status_icon.texture = Icons.FORTIFICATIONS[0]
		_status.text = "ОБОРОНИТЕЛЬНЫЕ СООРУЖЕНИЯ"
	elif target is AsterEngineeringTuning:
		_status_icon.texture = Icons.DEPOT if target.station else Icons.ROBOT
		_status.text = "ИНЖЕНЕРНАЯ СЛУЖБА"
		if _engineering_panel.visible:
			_engineering_panel.refresh()
	else:
		_status_icon.texture = Icons.TURRETS[target.type]
		_status.text = ROLES[target.type]
		if target.type != AsterTurretTuning.Type.DREADNOUGHT:
			_status.text += "  ·  Тюнинг для всех установок этого типа, включая будущие"
	if _support_panel.visible:
		_refresh_support()
	if _recovery_panel.visible:
		_refresh_recovery()
	for path in range(target.path_count()):
		_refresh_card(target, path)

func _refresh_support() -> void:
	var battery: AsterDreadnoughtBattery = _game.barrage
	var available: int = _game.warehouse.stock(AsterSupply.Ammo.DREADNOUGHT)
	_support_stock.text = "Шесть установок · %d залпов · Снаряды %d / %d · Вызов в командирском терминале" % [battery.salvos(), available, battery.shells()]

func _refresh_recovery() -> void:
	var targets: int = _game.recovery_targets().size()
	var price: int = _game.balance.recovery_price
	_recovery.disabled = _game.recovery_left > 0.0 or targets == 0 or _game.command_points < price
	_recovery.text = "Аварийный ремонт · %d КО" % price
	if _game.recovery_left > 0.0:
		_recovery_status.text = "Готовность через %d с" % ceili(_game.recovery_left)
	else:
		var fraction := roundi(_game.balance.recovery_fraction * 100.0)
		_recovery_status.text = "Восстановление до %d%% макс. HP · объектов %d" % [fraction, targets]

func _refresh_card(target: AsterTuning, path: int) -> void:
	var level := target.upgrade_level(path)
	var price := target.upgrade_price(path)
	var time := target.upgrade_time(path)
	var remaining := target.remaining(path)
	var currency := target.upgrade_currency(path)
	var unit := "КО" if currency == AsterTuning.Currency.COMMAND else "БО"
	_ranks[path].text = "УР. %d/%d" % [level, target.level_cap(path)]
	if target is AsterRifleTuning:
		_values[path].text = _describe_rifle(target, path, level)
	elif target is AsterPlayerTuning:
		_values[path].text = _describe_operator(target, path, level)
	elif target is AsterRepairTuning:
		_values[path].text = _describe_repair(target, path, level)
	elif target is AsterEconomyTuning:
		var current: int = target.income_bonus(path, level)
		var next: int = target.income_bonus(path, level + 1)
		_values[path].text = "+%d%% → +%d%%" % [current, next] if price > 0 else "+%d%%" % current
	elif target is AsterDroneTuning:
		_values[path].text = _describe_drone(target, path, level)
	elif target is AsterSupply:
		_values[path].text = _describe_supply(target, path, level)
	elif target is AsterFortificationTuning:
		_values[path].text = _describe_fortifications(target, path, level, price > 0)
	elif target is AsterEngineeringTuning:
		_values[path].text = _describe_engineering(target, path, level)
	else:
		_values[path].text = _describe(target, path, level)
	var button := _buy[path]
	var payload_installed := target is AsterTurretTuning and path == AsterTurretTuning.Path.SPECIAL_AMMO and level > 0
	button.text = "%d %s · %.0f с" % [price, unit, time] if price > 0 else ("АКТИВНО" if payload_installed else "МАКС.")
	if remaining > 0.0:
		button.text = "ОСТАЛОСЬ %.1f с" % remaining
	button.icon = Icons.glyph(Glyph.CLOCK if remaining > 0.0 else Glyph.UPGRADE) if price > 0 or remaining > 0.0 else null
	button.disabled = price <= 0 or remaining > 0.0 or price > _game.funds(currency)
	_progress[path].visible = remaining > 0.0
	if remaining > 0.0:
		_progress[path].value = 1.0 - remaining / time

func _describe_fortifications(tuning: AsterFortificationTuning, path: int, level: int, can_upgrade: bool) -> String:
	const TITLES_BY_KIND := ["Стены", "Ворота", "Гермошлюз"]
	var lines := PackedStringArray()
	for kind: AsterFortificationTuning.Kind in AsterFortificationTuning.Kind.values():
		var current := roundi(tuning.stat_for(kind, path, level))
		var next := roundi(tuning.stat_for(kind, path, level + 1))
		var value := "%d → %d" % [current, next] if can_upgrade else str(current)
		lines.append("%s  %s" % [TITLES_BY_KIND[kind], value])
	if path == AsterFortificationTuning.Path.HP:
		var current := roundi(tuning.turret_hp_factor(level) * 100.0)
		var next := roundi(tuning.turret_hp_factor(level + 1) * 100.0)
		lines.append("Турели Т-1 — Т-4  %d%% → %d%%" % [current, next] if can_upgrade else "Турели Т-1 — Т-4  %d%%" % current)
	else:
		var current := roundi(tuning.turret_armor(level))
		var next := roundi(tuning.turret_armor(level + 1))
		lines.append("Турели Т-1 — Т-4  %d → %d" % [current, next] if can_upgrade else "Турели Т-1 — Т-4  %d" % current)
	return "\n".join(lines)

func _describe_rifle(rifle: AsterRifleTuning, path: int, level: int) -> String:
	var current := rifle.stat(path, level)
	var next := rifle.stat(path, level + 1)
	var maxed := level == AsterRifleTuning.MAX_LEVEL
	match path:
		AsterRifleTuning.Path.RATE:
			return "%.1f выстр./с" % current if maxed else "%.1f → %.1f выстр./с" % [current, next]
		AsterRifleTuning.Path.DAMAGE:
			return "%.1f за выстрел" % current if maxed else "%.1f → %.1f за выстрел" % [current, next]
		AsterRifleTuning.Path.PENETRATION:
			return "%.1f ед." % current if maxed else "%.1f → %.1f ед." % [current, next]
		AsterRifleTuning.Path.MAGAZINE:
			return "%d патр." % current if maxed else "%d → %d патр." % [current, next]
		AsterRifleTuning.Path.RELOAD:
			return "%.2f с" % current if maxed else "%.2f → %.2f с" % [current, next]
		_:
			return "%d%%" % -roundi(current * 100.0) if maxed else "%d%% → %d%%" % [-roundi(current * 100.0), -roundi(next * 100.0)]

func _describe_operator(tuning: AsterPlayerTuning, path: int, level: int) -> String:
	var current := tuning.stat(path, level)
	var next := tuning.stat(path, level + 1)
	var maxed := level == AsterTuning.MAX_LEVEL
	match path:
		AsterPlayerTuning.Path.SPEED:
			return "%.2f м/с" % current if maxed else "%.2f → %.2f м/с" % [current, next]
		AsterPlayerTuning.Path.HEALTH:
			return "%d HP" % current if maxed else "%d → %d HP" % [current, next]
		AsterPlayerTuning.Path.ARMOR:
			return "%.1f ед." % current if maxed else "%.1f → %.1f ед." % [current, next]
		_:
			return "%d%% ко времени" % roundi((current - 1.0) * 100.0) if maxed else "%d%% → %d%% ко времени" % [roundi((current - 1.0) * 100.0), roundi((next - 1.0) * 100.0)]

func _describe_repair(tuning: AsterRepairTuning, path: int, level: int) -> String:
	var current := tuning.stat(path, level)
	var next := tuning.stat(path, level + 1)
	var maxed := level == tuning.level_cap(path)
	match path:
		AsterRepairTuning.Path.RATE:
			return "%.1f ед./с" % current if maxed else "%.1f → %.1f ед./с" % [current, next]
		AsterRepairTuning.Path.RANGE:
			return "%.1f м" % current if maxed else "%.1f → %.1f м" % [current, next]
		_:
			return "Радиус %.1f м · до %d целей" % [_game.balance.area_repair_radius, 1 + _game.balance.area_repair_secondary_limit]

func _describe(tuning: AsterTurretTuning, path: int, level: int) -> String:
	if path == AsterTurretTuning.Path.SPECIAL_AMMO:
		var balance: AsterBalance = _game.balance
		match tuning.type:
			AsterTurretTuning.Type.THRESHER:
				return "Горение · %.1f с · пробитие +%d" % [balance.incendiary_duration, roundi(balance.incendiary_penetration_bonus)]
			AsterTurretTuning.Type.STINGER:
				return "+%d к бронепробитию" % roundi(balance.piercing_penetration_bonus)
			AsterTurretTuning.Type.DRAGONFLY:
				return "Осколки · %.1f м · пробитие +%d" % [balance.fragmentation_radius, roundi(balance.fragmentation_penetration_bonus)]
			AsterTurretTuning.Type.BULBA:
				return "+%d%% к радиусу взрыва" % roundi((balance.cluster_radius_factor - 1.0) * 100.0)
	var current := tuning.stat(path, level)
	var next := tuning.stat(path, level + 1)
	var maxed := level == tuning.level_cap(path)
	var unit := "патр."
	if tuning.type == AsterTurretTuning.Type.STINGER:
		unit = "снар."
		match path:
			AsterTurretTuning.StingerPath.PENETRATION:
				return "%d ед." % roundi(current) if maxed else "%d → %d ед." % [roundi(current), roundi(next)]
			AsterTurretTuning.StingerPath.ACCURACY:
				var spread := roundi((1.0 - current) * 100.0)
				return "%d%% разброса" % spread if maxed else "%d%% → %d%% разброса" % [spread, roundi((1.0 - next) * 100.0)]
	elif tuning.type == AsterTurretTuning.Type.BULBA:
		unit = "ракет"
		match path:
			AsterTurretTuning.BulbaPath.SALVO_PAUSE:
				return "%.1f с" % current if maxed else "%.1f → %.1f с" % [current, next]
			AsterTurretTuning.BulbaPath.BLAST_RADIUS:
				var radius := tuning.rocket_radius(level)
				return "%.1f м" % radius if maxed else "%.1f → %.1f м" % [radius, tuning.rocket_radius(level + 1)]
			AsterTurretTuning.BulbaPath.SALVO_SIZE:
				return "%d ракет" % roundi(current) if maxed else "%d → %d шт." % [roundi(current), roundi(next)]
	var support := tuning.type == AsterTurretTuning.Type.DREADNOUGHT
	match path:
		AsterTurretTuning.Path.RATE:
			if support:
				return "%d залп." % roundi(current) if maxed else "%d → %d залп." % [roundi(current), roundi(next)]
			return "%.2f выстр./с" % current if maxed else "%.2f → %.2f выстр./с" % [current, next]
		AsterTurretTuning.Path.DAMAGE:
			return "%.1f за попадание" % current if maxed else "%.1f → %.1f за попадание" % [current, next]
		AsterTurretTuning.Path.RANGE:
			return "%.1f м" % current if maxed else "%.1f → %.1f м" % [current, next]
		AsterTurretTuning.Path.CAPACITY:
			if support:
				return "%.1f м" % current if maxed else "%.1f → %.1f м" % [current, next]
			return "%d %s" % [roundi(current), unit] if maxed else "%d → %d %s" % [roundi(current), roundi(next), unit]
		AsterTurretTuning.Path.STABILITY:
			return "%d%% отдачи и разброса" % -roundi(current * 100.0) if maxed else "%d%% → %d%%" % [-roundi(current * 100.0), -roundi(next * 100.0)]
	return ""

func _describe_drone(tuning: AsterDroneTuning, path: int, level: int) -> String:
	var current := tuning.stat(path, level)
	var next := tuning.stat(path, level + 1)
	if path == AsterDroneTuning.Path.PAYLOAD:
		var loads := PackedStringArray()
		for kind: AsterTurretTuning.Type in [AsterTurretTuning.Type.THRESHER, AsterTurretTuning.Type.STINGER, AsterTurretTuning.Type.DRAGONFLY, AsterTurretTuning.Type.BULBA]:
			var from := tuning.payload_for(kind, level)
			var to := tuning.payload_for(kind, level + 1)
			var amount := "%d → %d" % [from, to] if level < AsterTuning.MAX_LEVEL else str(from)
			loads.append("Т-%d  %s ед." % [kind + 1, amount])
		return "\n".join(loads)
	if path in [AsterDroneTuning.Path.HP, AsterDroneTuning.Path.ARMOR]:
		var unit := "HP" if path == AsterDroneTuning.Path.HP else "ед."
		return "%d %s" % [roundi(current), unit] if level == AsterTuning.MAX_LEVEL else "%d → %d %s" % [roundi(current), roundi(next), unit]
	if path == AsterDroneTuning.Path.RELOAD:
		current = lerpf(_game.balance.turret_reload_max, _game.balance.turret_reload_min, current)
		next = lerpf(_game.balance.turret_reload_max, _game.balance.turret_reload_min, next)
		return "%.2f с" % current if level == AsterTuning.MAX_LEVEL else "%.2f → %.2f с" % [current, next]
	return "%.1f м/с" % current if level == AsterTuning.MAX_LEVEL else "%.1f → %.1f м/с" % [current, next]

func _describe_supply(tuning: AsterSupply, path: int, level: int) -> String:
	var current := tuning.stat(path, level)
	var next := tuning.stat(path, level + 1)
	match path:
		AsterSupply.Path.CAPACITY, AsterSupply.Path.PRICE:
			return "%d%%" % roundi(current * 100.0) if level == AsterTuning.MAX_LEVEL else "%d%% → %d%%" % [roundi(current * 100.0), roundi(next * 100.0)]
		AsterSupply.Path.AUTOMATION:
			return "Автозакупка активна" if level > 0 else "Включится после модернизации"
		_:
			return "%.2f с" % current if level == AsterTuning.MAX_LEVEL else "%.2f → %.2f с" % [current, next]

func _describe_engineering(tuning: AsterEngineeringTuning, path: int, level: int) -> String:
	if tuning.station and path == AsterEngineeringTuning.Station.AUTOMATION:
		return "Доступно на станции КСМ" if level > 0 else "Откроется после модернизации"
	var units := [" ед./с", " с", " КО"] if tuning.station else [" м/с", " ед./с", " HP", " ед."]
	var current := snappedf(tuning.stat(path, level), 0.1)
	var next := snappedf(tuning.stat(path, level + 1), 0.1)
	return str(current) + units[path] if level >= tuning.level_cap(path) else "%s → %s%s" % [current, next, units[path]]
