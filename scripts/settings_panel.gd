class_name AsterSettingsPanel
extends PanelContainer

signal back_requested

const TABS := ["Графика", "Управление", "Общее"]
const ControlsPanel := preload("res://scripts/controls_panel.gd")

var controls := ControlsPanel.new()
var apply_graphics: Callable
var sensitivity_changed: Callable
var sample: AsterGraphics.BufferSample
var graphics: AsterGraphicsPanel
var sensitivity: HSlider
var horde_size: HSlider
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
	_make_controls(AsterUI.column(_pages[1], 12))
	var options := AsterUI.column(_pages[2], 22)
	general = AsterSettings.barrage_controls(options)
	_make_horde_size(options)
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
	if AsterSettings.capturing_binding():
		controls.cancel()
		return
	AsterSettings.save()
	hide()
	back_requested.emit()

func select_tab(index: int) -> void:
	controls.cancel()
	if index == 1:
		controls.refresh()
	for page in range(_pages.size()):
		_pages[page].visible = page == index
		_tabs[page].set_pressed_no_signal(page == index)
	_pages[index].set_deferred(&"scroll_vertical", 0)

func _make_horde_size(body: VBoxContainer) -> void:
	var column := AsterUI.column(body, 6)
	var row := HBoxContainer.new()
	column.add_child(row)
	var title := AsterUI.label(row, "Размер орды", 20, AsterUI.INK, &"UIHeading")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var amount := AsterUI.label(row, AsterUI.count(AsterSettings.horde_size), 20, AsterUI.INK)
	horde_size = HSlider.new()
	horde_size.accessibility_name = title.text
	horde_size.min_value = AsterSettings.MIN_HORDE_SIZE
	horde_size.max_value = AsterSettings.MAX_HORDE_SIZE
	horde_size.step = AsterSettings.HORDE_STEP
	horde_size.value = AsterSettings.horde_size
	horde_size.custom_minimum_size.y = 31
	horde_size.value_changed.connect(func(value: float) -> void:
		AsterSettings.horde_size = roundi(value)
		amount.text = AsterUI.count(AsterSettings.horde_size)
	)
	column.add_child(horde_size)
	AsterUI.label(column, "Число новых противников в следующей орде. Уже собранная орда сохранит свой состав.", 17, AsterUI.MUTED)

func _make_controls(body: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 18)
	body.add_child(row)
	var caption := AsterUI.label(row, "", 20, AsterUI.INK, &"UIHeading")
	caption.custom_minimum_size.x = 320
	sensitivity = HSlider.new()
	sensitivity.min_value = 0.0006
	sensitivity.max_value = 0.008
	sensitivity.step = 0.00005
	sensitivity.value = AsterSettings.sensitivity
	sensitivity.custom_minimum_size.y = 31
	sensitivity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sensitivity.accessibility_name = "Чувствительность мыши"
	row.add_child(sensitivity)
	var reset := AsterUI.button(row, "По умолчанию", 37)
	reset.add_theme_font_size_override(&"font_size", 18)
	reset.custom_minimum_size.x = 169
	reset.tooltip_text = "Вернуть стандартные назначения кнопок"
	caption.text = _sensitivity_text(sensitivity.value)
	sensitivity.value_changed.connect(func(value: float) -> void:
		AsterSettings.sensitivity = value
		caption.text = _sensitivity_text(value)
		if sensitivity_changed.is_valid():
			sensitivity_changed.call(value)
	)
	body.add_child(controls)
	controls.setup(self, reset)
	var note := AsterUI.label(body, "Мышь · Обзор     Esc · Пауза     F4 · Статистика     F5 · Тестовый баланс     F6 · База на максимум     F11 · Режим экрана", 17, AsterUI.MUTED)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _sensitivity_text(value: float) -> String:
	return "Чувствительность мыши · %d%%" % roundi(value / AsterSettings.DEFAULT_SENSITIVITY * 100.0)
