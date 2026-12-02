extends Control

const OUTPOST := "res://scenes/outpost.tscn"
const MAP_REVIEW := "res://scenes/map_review.tscn"
const LOADING := "res://scenes/loading.tscn"
const AUDIO_TESTER := "res://scenes/audio_tester.tscn"
@onready var _orbit := $Orbit
var _home: VBoxContainer
var _actions: VBoxContainer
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
	_make_home()
	_settings.apply_graphics = _apply_graphics
	_settings.sample = _orbit.render_sample
	_settings.back_requested.connect(_show_settings.bind(false))
	add_child(_settings)
	_show_settings(false)
	if OS.get_cmdline_user_args().has("--capture-map"):
		_open_map_review.call_deferred()
	elif _audio_tester != null and OS.get_cmdline_user_args().has("--open-audio-tester"):
		_open_audio_tester.call_deferred()

func _make_home() -> void:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override(&"margin_left", 66)
	margin.add_theme_constant_override(&"margin_top", 91)
	margin.add_theme_constant_override(&"margin_bottom", 72)
	_home = AsterUI.column(margin, 0)
	_home.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mark := AsterUI.label(_home, "ФОРПОСТ", 37, AsterUI.INK, &"UIHeading")
	var mark_font := FontVariation.new()
	mark_font.base_font = AsterUI.font(&"UIHeading")
	mark_font.spacing_glyph = 10
	mark.add_theme_font_override(&"font", mark_font)
	var title := AsterUI.label(_home, "АСТЕР", 122, AsterUI.INK, &"UIValue")
	var title_font := AsterUI.font(&"UIValue").duplicate() as FontVariation
	title_font.variation_embolden = .99
	title_font.spacing_glyph = 5
	title.add_theme_font_override(&"font", title_font)
	AsterUI.label(_home, "ТАКТИЧЕСКАЯ ОБОРОНА ФОРПОСТА", 28, AsterUI.MUTED, &"UIHeading")
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gap.custom_minimum_size.y = 56
	_home.add_child(gap)

	_actions = AsterUI.column(_home, 13)
	_actions.custom_minimum_size.x = 524
	_actions.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_actions.size_flags_vertical = Control.SIZE_FILL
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

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home.add_child(spacer)
	AsterUI.label(_home, "Outpost Aster", 28, AsterUI.INK)
	var version: String = ProjectSettings.get_setting("application/config/version")
	AsterUI.label(_home, "Build %s • Early Build" % version, 24, AsterUI.MUTED)

func _apply_graphics() -> void:
	var profile := AsterSettings.profile()
	AsterGraphics.apply_profile(get_viewport(), profile)
	_orbit.apply_quality(profile)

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
	var button := AsterUI.button(_actions, words, 80)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override(&"font_size", 35)
	var normal := AsterUI.box(Color("#10151abe"), Color("#b5bac352"), 10)
	normal.content_margin_left = 37
	var active := AsterUI.box(Color("#746e6463"), Color("#e8eaead2"), 10)
	active.content_margin_left = normal.content_margin_left
	button.add_theme_stylebox_override(&"normal", normal)
	button.add_theme_stylebox_override(&"hover", normal)
	button.add_theme_stylebox_override(&"pressed", normal)
	button.add_theme_stylebox_override(&"focus", active)
	var marker := ColorRect.new()
	marker.color = AsterUI.WARNING
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.hide()
	button.add_child(marker)
	marker.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	marker.offset_right = 7
	button.focus_entered.connect(marker.show)
	button.focus_exited.connect(marker.hide)
	button.mouse_entered.connect(button.grab_focus)
	button.pressed.connect(func() -> void:
		if _interface_sound.stream != null:
			_interface_sound.play())
	return button
