class_name AsterSettingsPanel
extends PanelContainer

signal back_requested

const TABS := ["Графика", "Звук", "Управление", "Общее"]
const CONTROLS := [
	["WASD", "Движение"], ["Пробел", "Прыжок"], ["Ctrl", "Присесть"], ["Shift", "Спринт вперёд"],
	["Мышь", "Обзор"], ["ПКМ", "Прицеливание"], ["ЛКМ", "Огонь, ремонт или зум бинокля"],
	["E / удерж. E", "Взаимодействие / обслуживание"], ["1 / 2 / 5", "Автомат / ремкомплект / бинокль"],
	["R", "Перезарядка"], ["L", "Фонарик"], ["Esc", "Пауза / закрыть окно"],
	["F3", "Статистика рендера"], ["F11", "Режим экрана"],
]

var apply_graphics: Callable
var sensitivity_changed: Callable
var sample: AsterGraphics.BufferSample
var graphics: AsterGraphicsPanel
var sound: VBoxContainer
var sensitivity: HSlider
var general: HBoxContainer
var _tabs: Array[Button]
var _pages: Array[ScrollContainer] = []
var _back: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	offset_left = -522
	offset_right = 522
	offset_top = -383
	offset_bottom = 383
	add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.BACKGROUND, AsterUI.FRAME, 22.0))
	var body := AsterUI.column(self, 14)
	AsterUI.label(body, "Настройки", 38, AsterUI.INK, &"UIHeading")
	_tabs = AsterUI.tabs(body, TABS, select_tab)
	var pages := Control.new()
	pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(pages)
	for _index in range(TABS.size()):
		var scroller := ScrollContainer.new()
		scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroller.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
		scroller.follow_focus = true
		pages.add_child(scroller)
		scroller.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_pages.append(scroller)
	graphics = AsterSettings.graphics_controls(AsterUI.column(_pages[0]), apply_graphics, sample)
	sound = AsterSettings.sound_controls(AsterUI.column(_pages[1]), 2)
	_make_controls(AsterUI.column(_pages[2], 12))
	general = AsterSettings.barrage_controls(AsterUI.column(_pages[3]))
	var footer := HBoxContainer.new()
	body.add_child(footer)
	var hint := AsterUI.label(footer, "Esc · Назад", 17, AsterUI.MUTED)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_back = AsterUI.button(footer, "Назад")
	_back.custom_minimum_size.x = 150
	_back.pressed.connect(close)
	select_tab(0)

func open() -> void:
	show()
	select_tab(0)
	_tabs[0].grab_focus()

func close() -> void:
	AsterSettings.save()
	hide()
	back_requested.emit()

func select_tab(index: int) -> void:
	for page in range(_pages.size()):
		_pages[page].visible = page == index
		_tabs[page].set_pressed_no_signal(page == index)
	_pages[index].set_deferred(&"scroll_vertical", 0)

func _make_controls(body: VBoxContainer) -> void:
	var caption := AsterUI.label(body, "", 22, AsterUI.INK, &"UIHeading")
	sensitivity = HSlider.new()
	sensitivity.min_value = 0.0006
	sensitivity.max_value = 0.008
	sensitivity.step = 0.00005
	sensitivity.value = AsterSettings.sensitivity
	sensitivity.custom_minimum_size.y = 31
	body.add_child(sensitivity)
	caption.text = _sensitivity_text(sensitivity.value)
	sensitivity.value_changed.connect(func(value: float) -> void:
		AsterSettings.sensitivity = value
		caption.text = _sensitivity_text(value)
		if sensitivity_changed.is_valid():
			sensitivity_changed.call(value)
	)
	var keys := GridContainer.new()
	keys.columns = 4
	keys.add_theme_constant_override(&"h_separation", 20)
	keys.add_theme_constant_override(&"v_separation", 9)
	body.add_child(keys)
	for item: Array in CONTROLS:
		var key := AsterUI.label(keys, item[0], 19, AsterUI.INK, &"UIValue")
		key.custom_minimum_size.x = 111
		var description := AsterUI.label(keys, item[1], 19, AsterUI.MUTED)
		description.size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _sensitivity_text(value: float) -> String:
	return "Чувствительность мыши · %d%%" % roundi(value / AsterSettings.DEFAULT_SENSITIVITY * 100.0)
