extends Control

const OUTPOST := "res://scenes/outpost.tscn"
const MAP_REVIEW := "res://scenes/map_review.tscn"
const LOADING := "res://scenes/loading.tscn"
const AUDIO_TESTER := "res://scenes/audio_tester.tscn"
const BACKDROP := preload("res://assets/art/menu_outpost.jpg")
const LOGO := preload("res://assets/brand/outpost-aster.svg")
const INK := Color("#f4e7d4")
const MUTED := Color("#c1b7a9")
const AMBER := Color("#f2ac68")

var _home: VBoxContainer
var _settings: VBoxContainer
var _start: Button
var _map_review: Button
var _audio_tester: Button
var _options: Button
var _exit: Button
var _back: Button
var _volume: HSlider
var _interface_sound := AudioStreamPlayer.new()
var _mouse: HSlider
var _view_distance: HSlider
var _graphics_options: AsterGraphicsPanel

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	AsterSettings.load_from_disk()
	_interface_sound.bus = AsterAudioMix.INTERFACE
	_interface_sound.volume_db = -17.0
	_interface_sound.stream = AsterAudioCatalog.load_sample("ui_button_01.wav")
	add_child(_interface_sound)
	var soundtrack := AsterAudioScore.new()
	add_child(soundtrack)
	soundtrack.set_state(AsterAudioScore.State.MENU)
	_apply_graphics()
	_make_backdrop()
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override(&"margin_left", 117)
	margin.add_theme_constant_override(&"margin_right", 64)
	_home = _column(margin)
	_settings = _column(margin)
	_make_home()
	_make_settings()
	_show_settings(false)
	if OS.get_cmdline_user_args().has("--capture-map"):
		_open_map_review.call_deferred()
	elif _audio_tester != null and OS.get_cmdline_user_args().has("--open-audio-tester"):
		_open_audio_tester.call_deferred()

func _make_backdrop() -> void:
	var view := TextureRect.new()
	view.texture = BACKDROP
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.22, 0.46, 0.75, 1.0])
	gradient.colors = PackedColorArray([Color("#0b111af7"), Color("#111921ed"), Color("#161c24a6"), Color("#191c2237"), Color("#1b1e2628")])
	var wash := GradientTexture2D.new()
	wash.gradient = gradient
	wash.width = 512
	wash.height = 4
	var shade := TextureRect.new()
	shade.texture = wash
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _column(parent: Container) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 455.0
	column.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.add_theme_constant_override(&"separation", 15)
	parent.add_child(column)
	return column

func _make_home() -> void:
	var logo := TextureRect.new()
	logo.name = "Logo"
	logo.accessibility_name = "Форпост Астер"
	logo.texture = LOGO
	logo.custom_minimum_size = Vector2(492, 118)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home.add_child(logo)
	_spacer(_home, 22.0)
	_start = _button(_home, "Начать игру", true)
	_start.pressed.connect(_start_game)
	_map_review = _button(_home, "Разметка карты")
	_map_review.pressed.connect(_open_map_review)
	if AsterAudioReviewCatalog.tester_enabled():
		_audio_tester = _button(_home, "Аудиотестер")
		_audio_tester.pressed.connect(_open_audio_tester)
	_options = _button(_home, "Настройки")
	_options.pressed.connect(_show_settings.bind(true))
	_exit = _button(_home, "Выход")
	_exit.pressed.connect(_quit_game)

func _make_settings() -> void:
	_rule(_settings)
	_label(_settings, "Настройки", 54, INK)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(700, 630)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_settings.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override(&"separation", 14)
	scroll.add_child(content)
	var sound_options := AsterSettings.sound_controls(content)
	_volume = sound_options.get_meta(&"audio_sliders")[&"volume"]
	var mouse_caption := _label(content, "", 21, MUTED)
	_mouse = _slider(content, 0.0006, 0.008, 0.00005, AsterSettings.sensitivity)
	_mouse.value_changed.connect(func(value: float) -> void:
		AsterSettings.sensitivity = value
		mouse_caption.text = "Чувствительность мыши   %d%%" % _sensitivity_percent(value)
	)
	mouse_caption.text = "Чувствительность мыши   %d%%" % _sensitivity_percent(AsterSettings.sensitivity)
	_graphics_options = AsterSettings.graphics_controls(content, _apply_graphics)
	_view_distance = _graphics_options.view_distance_slider
	AsterSettings.barrage_controls(content)
	_back = _button(_settings, "Назад", true)
	_back.pressed.connect(_back_to_home)

func _apply_graphics() -> void:
	AsterGraphics.apply_profile(get_viewport(), AsterSettings.profile())

func _start_game() -> void:
	AsterSettings.save()
	var loading := (load(LOADING) as PackedScene).instantiate()
	loading.target_scene = OUTPOST
	loading.loading_text = "Загрузка форпоста"
	get_tree().change_scene_to_node(loading)

func _open_map_review() -> void:
	get_tree().change_scene_to_file(MAP_REVIEW)

func _open_audio_tester() -> void:
	get_tree().change_scene_to_file(AUDIO_TESTER)

func _quit_game() -> void:
	AsterSettings.save()
	get_tree().quit()

func _back_to_home() -> void:
	AsterSettings.save()
	_show_settings(false)
	_options.grab_focus()

func _show_settings(show_options: bool) -> void:
	_home.visible = not show_options
	_settings.visible = show_options
	if show_options:
		_volume.grab_focus()
	else:
		_start.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		AsterSettings.toggle_display(get_window())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_cancel") and _settings.visible:
		_back_to_home()
		get_viewport().set_input_as_handled()

func _sensitivity_percent(value: float) -> int:
	return roundi(value / AsterSettings.DEFAULT_SENSITIVITY * 100.0)

func _rule(parent: Control) -> void:
	var mark := ColorRect.new()
	mark.color = AMBER
	mark.custom_minimum_size = Vector2(73, 5)
	mark.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(mark)

func _spacer(parent: Control, height: float) -> void:
	var space := Control.new()
	space.custom_minimum_size.y = height
	parent.add_child(space)

func _label(parent: Control, words: String, points: int, color: Color) -> Label:
	var label := Label.new()
	label.text = words
	label.add_theme_font_size_override(&"font_size", points)
	label.add_theme_color_override(&"font_color", color)
	parent.add_child(label)
	return label

func _slider(parent: Control, low: float, high: float, step: float, value: float) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = value
	slider.custom_minimum_size.y = 34
	slider.drag_ended.connect(func(changed: bool) -> void:
		if changed:
			AsterSettings.save()
	)
	parent.add_child(slider)
	return slider

func _button(parent: Control, words: String, primary := false) -> Button:
	var button := Button.new()
	button.text = words
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(455, 69)
	button.add_theme_font_size_override(&"font_size", 27)
	button.add_theme_color_override(&"font_color", Color("#171a1e") if primary else INK)
	button.add_theme_color_override(&"font_hover_color", Color("#14181e") if primary else INK)
	button.add_theme_color_override(&"font_focus_color", Color("#171a1e") if primary else INK)
	button.add_theme_color_override(&"font_pressed_color", Color("#171a1e") if primary else INK)
	button.add_theme_stylebox_override(&"normal", _button_style(AMBER if primary else Color("#19232bdc"), Color("#846759"), 1))
	button.add_theme_stylebox_override(&"hover", _button_style(Color("#ffd4a2") if primary else Color("#343d43"), AMBER, 2))
	button.add_theme_stylebox_override(&"pressed", _button_style(Color("#c9884e") if primary else Color("#222d33"), AMBER, 1))
	var focus := _button_style(Color.TRANSPARENT, Color("#ffe0b5"), 2)
	focus.draw_center = false
	button.add_theme_stylebox_override(&"focus", focus)
	button.pressed.connect(func() -> void:
		if _interface_sound.stream != null:
			_interface_sound.play())
	parent.add_child(button)
	return button

func _button_style(fill: Color, edge: Color, thickness: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(thickness)
	style.border_width_left = maxi(3, thickness)
	style.content_margin_left = 25
	style.content_margin_right = 18
	return style
