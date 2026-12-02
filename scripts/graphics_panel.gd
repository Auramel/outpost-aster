class_name AsterGraphicsPanel
extends VBoxContainer

const CAPTION := AsterUI.MUTED
const QUALITY_FIELDS := {
	&"texture": "Текстуры", &"shadows": "Тени", &"lighting": "Освещение и свечение",
	&"effects": "Визуальные эффекты", &"particles": "Частицы", &"models": "Детализация моделей"
}
const LEVELS_WITH_OFF := ["Выкл.", "Низкое", "Среднее", "Высокое", "Ультра"]

var apply := Callable()
var sample: AsterGraphics.BufferSample
var view_distance_slider: HSlider
var _caption: Label
var _presets: Array[Button] = []
var _mode: OptionButton
var _resolution: OptionButton
var _screen_note: Label
var _scale: HSlider
var _scale_caption: Label
var _upscale: OptionButton
var _aa: OptionButton
var _levels := {}
var _sync: CheckButton
var _limit: OptionButton
var _view_caption: Label
var _display_signature := []
var _refresh_left := 0.0

func _ready() -> void:
	add_theme_constant_override(&"separation", 8)
	_caption = _label(self, "Графика", 23)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	add_child(row)
	var group := ButtonGroup.new()
	for index in range(AsterGraphics.AUTO, AsterGraphics.Quality.ULTRA + 1):
		var button := Button.new()
		button.text = "Авто" if index == AsterGraphics.AUTO else AsterGraphics.TITLES[index]
		button.toggle_mode = true
		button.button_group = group
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 35
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		row.add_child(button)
		button.pressed.connect(_select_preset.bind(index))
		_presets.append(button)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 23)
	add_child(columns)
	var display := _column(columns)
	var detail := _column(columns)
	_mode = _option(display, "Режим экрана")
	_items(_mode, AsterDisplay.TITLES, range(AsterDisplay.TITLES.size()), AsterSettings.display_mode)
	_mode.item_selected.connect(_change_mode)
	_resolution = _option(display, "Разрешение")
	_resolution.item_selected.connect(_change_resolution)
	_screen_note = _label(display, "", 17)
	_screen_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scale_caption = _label(display, "", 19)
	_scale = _slider(display, 50, 100, 5)
	_scale.value_changed.connect(func(value: float) -> void: _set_override(roundi(value), &"scale"))
	_upscale = _option(display, "Апскейлинг")
	_upscale.item_selected.connect(func(index: int) -> void: _set_override(_upscale.get_item_id(index), &"upscale"))
	_aa = _option(display, "Сглаживание")
	_aa.item_selected.connect(func(index: int) -> void: _set_override(_aa.get_item_id(index), &"aa"))
	_sync = CheckButton.new()
	_sync.text = "Вертикальная синхронизация"
	display.add_child(_sync)
	_sync.toggled.connect(func(enabled: bool) -> void:
		AsterSettings.vsync = enabled
		_change_sync()
	)
	_limit = _option(display, "Ограничение FPS")
	for limit: int in AsterSettings.FRAME_LIMITS:
		_limit.add_item("Без лимита" if limit == 0 else str(limit), limit)
	_limit.item_selected.connect(func(index: int) -> void:
		AsterSettings.frame_limit = _limit.get_item_id(index)
		_change_sync()
	)

	for key: StringName in QUALITY_FIELDS:
		_add_level(detail, key, QUALITY_FIELDS[key], AsterGraphics.TITLES)
	if AsterGraphics.forward_plus():
		_add_level(detail, &"ao", "Контактное затенение (SSAO)", LEVELS_WITH_OFF)
		_add_level(detail, &"reflections", "Экранные отражения (SSR)", LEVELS_WITH_OFF.slice(0, 4))
	_view_caption = _label(detail, "", 19)
	view_distance_slider = _slider(detail, AsterSettings.MIN_VIEW_DISTANCE, AsterSettings.MAX_VIEW_DISTANCE, AsterSettings.VIEW_DISTANCE_STEP)
	view_distance_slider.value_changed.connect(_change_distance)
	var reset := Button.new()
	reset.text = "Сбросить настройки графики"
	reset.custom_minimum_size.y = 34
	add_child(reset)
	reset.pressed.connect(_reset)
	_sync_controls()
	_display_status()

func _column(parent: Control) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.custom_minimum_size.x = 302
	column.add_theme_constant_override(&"separation", 6)
	parent.add_child(column)
	return column

func _label(parent: Control, description: String, points: int) -> Label:
	var label := Label.new()
	label.text = description
	label.add_theme_color_override(&"font_color", CAPTION)
	label.add_theme_font_size_override(&"font_size", points)
	parent.add_child(label)
	return label

func _option(parent: Control, description: String) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 9)
	parent.add_child(row)
	var title := _label(row, description, 18)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.tooltip_text = description
	var option := OptionButton.new()
	option.custom_minimum_size = Vector2(220, 37)
	option.fit_to_longest_item = false
	option.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	option.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	option.add_theme_font_size_override(&"font_size", 18)
	option.get_popup().add_theme_font_size_override(&"font_size", 19)
	row.add_child(option)
	return option

func _slider(parent: Control, low: int, high: int, step: int) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.custom_minimum_size.y = 24
	parent.add_child(slider)
	return slider

func _add_level(parent: Control, key: StringName, description: String, labels: Array) -> void:
	var control := _option(parent, description)
	_items(control, labels, range(labels.size()), 0)
	control.item_selected.connect(func(index: int) -> void: _set_override(control.get_item_id(index), key))
	_levels[key] = control

func _items(control: OptionButton, labels: Array, ids: Array, current: int) -> void:
	control.clear()
	for id: int in ids:
		control.add_item(labels[id], id)
	control.select(control.get_item_index(current))

func _select_preset(index: int) -> void:
	AsterSettings.graphics_quality = index
	AsterSettings.graphics_overrides.clear()
	_apply_and_save()

func _set_override(value: int, key: StringName) -> void:
	AsterSettings.graphics_overrides[key] = value
	_apply_and_save()

func _change_distance(value: float) -> void:
	AsterSettings.view_distance = roundi(value)
	_view_caption.text = "Дальность прорисовки · %d м" % AsterSettings.view_distance
	apply.call()
	AsterSettings.save()

func _change_sync() -> void:
	AsterSettings.apply_sync(get_window())
	AsterSettings.save()

func _apply_and_save() -> void:
	apply.call()
	_sync_controls()
	AsterSettings.save()

func _reset() -> void:
	AsterSettings.graphics_quality = AsterGraphics.AUTO
	AsterSettings.graphics_overrides.clear()
	AsterSettings.view_distance = AsterSettings.DEFAULT_VIEW_DISTANCE
	AsterSettings.vsync = true
	AsterSettings.frame_limit = 0
	if AsterDisplay.active_mode(get_window()) == AsterDisplay.Mode.FULLSCREEN:
		AsterSettings.display_mode = AsterDisplay.Mode.FULLSCREEN
		AsterSettings.window_resolution = AsterDisplay.DEFAULT_WINDOW
	else:
		AsterSettings.request_display(get_window(), AsterDisplay.Mode.FULLSCREEN, AsterDisplay.DEFAULT_WINDOW)
	AsterSettings.apply_sync(get_window())
	_apply_and_save()

func _sync_controls() -> void:
	var values := AsterSettings.profile()
	_caption.text = "Графика · %s" % AsterSettings.preset_title()
	for index in range(_presets.size()):
		_presets[index].set_pressed_no_signal(AsterSettings.graphics_overrides.is_empty() and index == AsterSettings.graphics_quality - AsterGraphics.AUTO)
	_scale.set_value_no_signal(values.scale)
	_items(_upscale, AsterGraphics.UPSCALE_TITLES, AsterGraphics.upscalers(values.scale), values.upscale)
	var aa_modes := AsterGraphics.antialiasing(values.upscale)
	_items(_aa, AsterGraphics.AA_TITLES, aa_modes, values.aa)
	_aa.disabled = aa_modes.size() == 1
	for key: StringName in _levels:
		var control: OptionButton = _levels[key]
		control.select(control.get_item_index(values[key]))
	_sync.set_pressed_no_signal(AsterSettings.vsync)
	_limit.select(_limit.get_item_index(AsterSettings.frame_limit))
	view_distance_slider.set_value_no_signal(AsterSettings.view_distance)
	_view_caption.text = "Дальность прорисовки · %d м" % AsterSettings.view_distance
	_scale_caption.text = "Масштаб 3D · %d%%  /  %s" % [values.scale, AsterGraphics.size_text(AsterSettings.frame_info(get_window(), sample).internal)]

func _change_mode(index: int) -> void:
	AsterSettings.request_display(get_window(), _mode.get_item_id(index) as AsterDisplay.Mode, AsterSettings.window_resolution)

func _change_resolution(index: int) -> void:
	var size: Vector2i = _resolution.get_item_metadata(index)
	AsterSettings.request_display(get_window(), AsterDisplay.Mode.WINDOWED, size)

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = .20
		_display_status()

func _display_status() -> void:
	var window := get_window()
	var screen := AsterDisplay.screen_id(window)
	var desktop := DisplayServer.screen_get_size(screen)
	var mode := AsterDisplay.active_mode(window)
	var pending := AsterSettings.display_pending(window)
	var measured := AsterSettings.frame_info(window, sample)
	_scale_caption.text = "Масштаб 3D · %d%%  /  %s" % [roundi(_scale.value), AsterGraphics.size_text(measured.internal)]
	var fullscreen := mode != AsterDisplay.Mode.WINDOWED
	var limit := AsterDisplay.window_limit(window) if not fullscreen else Vector2i.ZERO
	var signature := [screen, desktop, window.size, limit, mode, pending, AsterSettings.display_mode]
	if _display_signature == signature or _resolution.get_popup().visible or _mode.get_popup().visible:
		return
	_display_signature = signature
	_mode.select(_mode.get_item_index(AsterSettings.display_mode if DisplayServer.get_name() == "headless" else mode))
	_mode.disabled = pending
	_resolution.clear()
	_resolution.disabled = fullscreen or pending
	if fullscreen:
		_resolution.add_item(AsterGraphics.size_text(window.size))
		_resolution.select(0)
		_screen_note.text = "Разрешение рабочего стола · смена в настройках ОС."
		if window.has_meta(AsterDisplay.DESKTOP_FILL) and AsterSettings.display_mode == AsterDisplay.Mode.FULLSCREEN:
			_screen_note.text = "macOS использует безрамочный режим на весь экран."
	else:
		var sizes := AsterDisplay.window_sizes(limit, window.size, desktop)
		if window.size not in sizes:
			_resolution.add_item(AsterGraphics.size_text(window.size) + " · текущее")
			_resolution.set_item_disabled(0, true)
			_resolution.select(0)
		for size in sizes:
			var index := _resolution.item_count
			_resolution.add_item(AsterGraphics.size_text(size))
			_resolution.set_item_metadata(index, size)
			if size == window.size:
				_resolution.select(index)
		_screen_note.text = "Монитор %s · размеры в пределах рабочей области." % AsterGraphics.size_text(AsterDisplay.screen_pixels(screen))
