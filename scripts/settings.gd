class_name AsterSettings
extends RefCounted

const FILE := "user://settings.cfg"
const AUDIO = preload("res://scripts/audio_mix.gd")
const DEFAULT_BARRAGE_AUDIO := 0.72
const DEFAULT_SENSITIVITY := 0.00255
const MIN_VIEW_DISTANCE := 120
const MAX_VIEW_DISTANCE := 240
const DEFAULT_VIEW_DISTANCE := 180
const VIEW_DISTANCE_STEP := 10
const FRAME_LIMITS := [0, 30, 45, 60, 75, 90, 100, 120, 144, 165, 180, 240, 360]
const DISPLAY_PREVIEW := NodePath("AsterDisplayPreview")

static var config_path := FILE
static var sensitivity := DEFAULT_SENSITIVITY
static var volume := 1.0
static var barrage_audio := DEFAULT_BARRAGE_AUDIO
static var audio_levels: Array = AUDIO.DEFAULTS.duplicate()
static var barrage_shake := 0.70
static var view_distance := DEFAULT_VIEW_DISTANCE
static var graphics_quality := AsterGraphics.AUTO
static var graphics_overrides := {}
static var display_mode := AsterDisplay.Mode.FULLSCREEN
static var window_resolution := AsterDisplay.DEFAULT_WINDOW
static var vsync := true
static var frame_limit := 0

static func load_from_disk() -> void:
	var config := ConfigFile.new()
	config.load(config_path)
	sensitivity = clampf(float(config.get_value("controls", "sensitivity", DEFAULT_SENSITIVITY)), 0.0006, 0.008)
	volume = _audio_value(config.get_value("audio", "volume", 1.0), 1.0)
	barrage_audio = _audio_value(config.get_value("audio", "barrage", DEFAULT_BARRAGE_AUDIO), DEFAULT_BARRAGE_AUDIO)
	for index in AUDIO.KEYS.size():
		audio_levels[index] = _audio_value(config.get_value("audio", AUDIO.KEYS[index], AUDIO.DEFAULTS[index]), AUDIO.DEFAULTS[index])
	barrage_shake = clampf(float(config.get_value("display", "barrage_shake", 0.70)), 0.0, 1.0)
	var legacy := AsterDisplay.Mode.FULLSCREEN if bool(config.get_value("display", "fullscreen", true)) else AsterDisplay.Mode.WINDOWED
	var saved_mode: Variant = config.get_value("display", "mode", legacy)
	display_mode = saved_mode as AsterDisplay.Mode if saved_mode is int and saved_mode in AsterDisplay.Mode.values() else legacy
	var resolution: Variant = config.get_value("display", "window_resolution", AsterDisplay.DEFAULT_WINDOW)
	window_resolution = resolution if resolution is Vector2i and resolution.x > 0 and resolution.y > 0 else AsterDisplay.DEFAULT_WINDOW
	view_distance = clampi(snappedi(int(config.get_value("display", "view_distance", DEFAULT_VIEW_DISTANCE)), VIEW_DISTANCE_STEP), MIN_VIEW_DISTANCE, MAX_VIEW_DISTANCE)
	var quality: Variant = config.get_value("display", "graphics_quality", AsterGraphics.AUTO)
	graphics_quality = quality if quality is int and quality >= AsterGraphics.AUTO and quality <= AsterGraphics.Quality.ULTRA else AsterGraphics.AUTO
	graphics_overrides = AsterGraphics.valid_overrides(config.get_value("graphics", "overrides", {}))
	vsync = bool(config.get_value("graphics", "vsync", true))
	frame_limit = int(config.get_value("graphics", "frame_limit", 0))
	if frame_limit not in FRAME_LIMITS:
		frame_limit = 0
	apply_volume()

static func save() -> void:
	var config := ConfigFile.new()
	config.load(config_path)
	config.set_value("controls", "sensitivity", sensitivity)
	config.set_value("audio", "volume", volume)
	config.set_value("audio", "barrage", barrage_audio)
	for index in AUDIO.KEYS.size():
		config.set_value("audio", AUDIO.KEYS[index], audio_levels[index])
	config.set_value("display", "barrage_shake", barrage_shake)
	config.set_value("display", "fullscreen", display_mode != AsterDisplay.Mode.WINDOWED)
	config.set_value("display", "mode", display_mode)
	config.set_value("display", "window_resolution", window_resolution)
	config.set_value("display", "view_distance", view_distance)
	config.set_value("display", "graphics_quality", graphics_quality)
	config.set_value("graphics", "overrides", graphics_overrides)
	config.set_value("graphics", "vsync", vsync)
	config.set_value("graphics", "frame_limit", frame_limit)
	var temporary := config_path + ".tmp"
	var error := config.save(temporary)
	if error == OK:
		error = DirAccess.rename_absolute(temporary, config_path)
	if error != OK:
		push_warning("Не удалось сохранить настройки (%s)" % error_string(error))

static func _audio_value(value: Variant, fallback: float) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return clampf(float(value), 0.0, 1.0)
	return fallback

static func apply_volume() -> void:
	AUDIO.ensure()
	AUDIO.set_level(AUDIO.MASTER, volume)
	for index in AUDIO.CATEGORIES.size():
		AUDIO.set_level(AUDIO.CATEGORIES[index], audio_levels[index])
	AUDIO.set_level(AUDIO.BARRAGE, barrage_audio)

static func reset_audio() -> void:
	volume = 1.0
	barrage_audio = DEFAULT_BARRAGE_AUDIO
	audio_levels = AUDIO.DEFAULTS.duplicate()
	apply_volume()
	save()

static func profile() -> Dictionary:
	return AsterGraphics.profile(graphics_quality, graphics_overrides)

static func preset_title() -> String:
	return AsterGraphics.preset_caption(graphics_quality, not graphics_overrides.is_empty())

static func apply_sync(window: Window) -> void:
	Engine.max_fps = frame_limit
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED, window.get_window_id())

static func apply_display(window: Window) -> void:
	apply_sync(window)
	await AsterDisplay.apply(window, display_mode, window_resolution)

static func toggle_display(window: Window) -> void:
	var mode := AsterDisplay.Mode.FULLSCREEN if AsterDisplay.active_mode(window) == AsterDisplay.Mode.WINDOWED else AsterDisplay.Mode.WINDOWED
	request_display(window, mode, window_resolution)

static func display_pending(window: Window) -> bool:
	return window.has_node(DISPLAY_PREVIEW)

static func request_display(window: Window, mode: AsterDisplay.Mode, resolution: Vector2i) -> void:
	if DisplayServer.get_name() == "headless" or display_pending(window):
		return
	if mode == AsterDisplay.active_mode(window) and (mode != AsterDisplay.Mode.WINDOWED or resolution == window.size):
		return
	var preview := DisplayPreview.new()
	preview.name = DISPLAY_PREVIEW.get_concatenated_names()
	preview.before_mode = AsterDisplay.active_mode(window)
	preview.before_size = window.size
	preview.before_position = window.position
	preview.requested_mode = mode
	preview.requested_size = resolution
	preview.owner_window = window
	window.add_child(preview)
	preview.begin()

static func frame_info(window: Window, sample: AsterGraphics.BufferSample = null) -> Dictionary:
	var values := AsterGraphics.frame_info(window)
	if sample != null and sample.last.get("viewport") == values.viewport:
		values.merge(sample.last, true)
	return values

static func graphics_controls(parent: Control, apply: Callable, sample: AsterGraphics.BufferSample = null) -> AsterGraphicsPanel:
	var panel := AsterGraphicsPanel.new()
	panel.apply = apply
	panel.sample = sample
	parent.add_child(panel)
	return panel

class DisplayPreview extends ConfirmationDialog:
	const CONFIRM_SECONDS := 15.0
	var owner_window: Window
	var requested_mode: AsterDisplay.Mode
	var requested_size: Vector2i
	var before_mode: AsterDisplay.Mode
	var before_size: Vector2i
	var before_position: Vector2i
	var _until := 0
	var _remaining := -1
	var _finished := false
	var _mouse := Input.MOUSE_MODE_VISIBLE

	func begin() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		transient = true
		exclusive = true
		unresizable = true
		ok_button_text = "Сохранить"
		cancel_button_text = "Вернуть"
		title = "Параметры экрана"
		confirmed.connect(_finish.bind(true))
		canceled.connect(_finish.bind(false))
		set_process(false)
		_mouse = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		await AsterDisplay.apply(owner_window, requested_mode, requested_size)
		_until = Time.get_ticks_msec() + int(CONFIRM_SECONDS * 1000.0)
		_process(0.0)
		popup_centered(Vector2i(465, 150))
		set_process(true)

	func _process(_delta: float) -> void:
		var seconds := ceili((_until - Time.get_ticks_msec()) / 1000.0)
		if seconds <= 0:
			_finish(false)
		elif seconds != _remaining:
			_remaining = seconds
			dialog_text = "%s · %s\nВозврат предыдущих параметров через %d с." % [
				AsterDisplay.TITLES[AsterDisplay.active_mode(owner_window)], AsterGraphics.size_text(owner_window.size), seconds]

	func _finish(keep: bool) -> void:
		if _finished:
			return
		_finished = true
		set_process(false)
		hide()
		if keep:
			# Closing the confirmation can restore Cocoa's previous window frame.
			await AsterDisplay.stabilize_fullscreen(owner_window)
			AsterSettings.display_mode = AsterDisplay.active_mode(owner_window)
			if AsterSettings.display_mode == AsterDisplay.Mode.WINDOWED:
				AsterSettings.window_resolution = owner_window.size
			else:
				AsterSettings.window_resolution = requested_size
			AsterSettings.save()
		else:
			await AsterDisplay.apply(owner_window, before_mode, before_size, before_position)
		if not get_tree().paused:
			Input.mouse_mode = _mouse
		queue_free()

static func sound_controls(parent: Control, columns := 3) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 7)
	parent.add_child(box)
	var title := Label.new()
	title.text = "Звук"
	title.add_theme_font_size_override(&"font_size", 22)
	box.add_child(title)
	var rows := GridContainer.new()
	rows.columns = columns
	rows.add_theme_constant_override(&"h_separation", 16)
	rows.add_theme_constant_override(&"v_separation", 5)
	box.add_child(rows)
	var save_delay := Timer.new()
	save_delay.one_shot = true
	save_delay.wait_time = 0.24
	save_delay.timeout.connect(save)
	box.add_child(save_delay)
	var sliders: Dictionary = {}
	sliders[&"volume"] = _barrage_slider(rows, "Общая громкость", volume)
	sliders[&"volume"].value_changed.connect(func(value: float) -> void:
		volume = value
		apply_volume()
		save_delay.start())
	for index in AUDIO.KEYS.size():
		var slider := _barrage_slider(rows, AUDIO.TITLES[index], audio_levels[index])
		sliders[AUDIO.KEYS[index]] = slider
		slider.value_changed.connect(func(value: float) -> void:
			audio_levels[index] = value
			AUDIO.set_level(AUDIO.CATEGORIES[index], value)
			save_delay.start())
	sliders[&"barrage"] = _barrage_slider(rows, "Звук залпа", barrage_audio)
	sliders[&"barrage"].value_changed.connect(func(value: float) -> void:
		barrage_audio = value
		AUDIO.set_level(AUDIO.BARRAGE, value)
		save_delay.start())
	box.set_meta(&"audio_sliders", sliders)
	var actions := HBoxContainer.new()
	box.add_child(actions)
	var reset := Button.new()
	reset.text = "Сбросить звук"
	reset.pressed.connect(func() -> void:
		reset_audio()
		_set_slider_display(sliders[&"volume"], volume)
		_set_slider_display(sliders[&"barrage"], barrage_audio)
		for index in AUDIO.KEYS.size():
			_set_slider_display(sliders[AUDIO.KEYS[index]], audio_levels[index]))
	actions.add_child(reset)
	var credits := Button.new()
	credits.text = "Авторы звука и музыки"
	actions.add_child(credits)
	var details := AcceptDialog.new()
	details.title = credits.text
	details.min_size = Vector2i(610, 285)
	details.dialog_text = FileAccess.get_file_as_string("res://assets/audio/CREDITS.txt")
	box.add_child(details)
	credits.pressed.connect(details.popup_centered)
	return box

static func _set_slider_display(slider: HSlider, value: float) -> void:
	slider.set_value_no_signal(value)
	var caption: Label = slider.get_meta(&"caption")
	caption.text = "%s · %d%%" % [slider.accessibility_name, roundi(value * 100.0)]

static func barrage_controls(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var shake := _barrage_slider(row, "Тряска от залпа", barrage_shake)
	shake.value_changed.connect(func(value: float) -> void: barrage_shake = value)
	return row

static func _barrage_slider(row: Container, title: String, initial: float) -> HSlider:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)
	var caption := Label.new()
	caption.add_theme_color_override(&"font_color", Color("#aebdc9"))
	caption.text = "%s · %d%%" % [title, roundi(initial * 100.0)]
	column.add_child(caption)
	var slider := HSlider.new()
	slider.accessibility_name = title
	slider.set_meta(&"caption", caption)
	slider.custom_minimum_size = Vector2(145, 22)
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = initial
	slider.value_changed.connect(func(value: float) -> void: caption.text = "%s · %d%%" % [title, roundi(value * 100.0)])
	column.add_child(slider)
	return slider
