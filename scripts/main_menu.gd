extends Control

const OUTPOST := "res://scenes/outpost.tscn"
const MAP_REVIEW := "res://scenes/map_review.tscn"
const LOADING := "res://scenes/loading.tscn"
const AUDIO_TESTER := "res://scenes/audio_tester.tscn"
const BACKDROP := preload("res://assets/art/menu_outpost.jpg")
var _home: VBoxContainer
var _settings := AsterSettingsPanel.new()
var _start: Button
var _map_review: Button
var _audio_tester: Button
var _options: Button
var _exit: Button
var _interface_sound := AudioStreamPlayer.new()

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
	_make_home()
	_settings.apply_graphics = _apply_graphics
	_settings.back_requested.connect(_show_settings.bind(false))
	add_child(_settings)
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
	var shade := ColorRect.new()
	shade.color = Color("#10101077")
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
	AsterUI.label(_home, "ФОРПОСТ", 27, AsterUI.MUTED, &"UIHeading")
	AsterUI.label(_home, "АСТЕР", 90, AsterUI.INK, &"UIValue")
	_start = _button("Начать игру")
	_start.pressed.connect(_start_game)
	_map_review = _button("Разметка карты")
	_map_review.pressed.connect(_open_map_review)
	if AsterAudioReviewCatalog.tester_enabled():
		_audio_tester = _button("Аудиотестер")
		_audio_tester.pressed.connect(_open_audio_tester)
	_options = _button("Настройки")
	_options.pressed.connect(_show_settings.bind(true))
	_exit = _button("Выход")
	_exit.pressed.connect(_quit_game)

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

func _show_settings(show_options: bool) -> void:
	_home.visible = not show_options
	if show_options:
		_settings.open()
	else:
		_settings.hide()
		_start.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if AsterSettings.display_pending(get_window()):
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		AsterSettings.toggle_display(get_window())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_cancel") and _settings.visible:
		_settings.close()
		get_viewport().set_input_as_handled()

func _button(words: String) -> Button:
	var button := AsterUI.button(_home, words, 62)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override(&"font_size", 25)
	button.pressed.connect(func() -> void:
		if _interface_sound.stream != null:
			_interface_sound.play())
	return button
