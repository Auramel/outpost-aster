class_name AsterSettings
extends RefCounted

const Controls := preload("res://scripts/controls.gd")
const FILE := "user://settings.cfg"
const DEFAULT_SENSITIVITY := 0.00255
const MIN_HORDE_SIZE := 10
const MAX_HORDE_SIZE := 3000
const HORDE_STEP := 10
const MIN_VIEW_DISTANCE := 120
const MAX_VIEW_DISTANCE := 240
const DEFAULT_VIEW_DISTANCE := 180
const VIEW_DISTANCE_STEP := 10
const FRAME_LIMITS := [0, 30, 45, 60, 75, 90, 100, 120, 144, 165, 180, 240, 360]
const DISPLAY_PREVIEW := NodePath("AsterDisplayPreview")
const AUDIO_BUSES := {
	"master": &"Master", "weapon": &"Weapon", "movement": &"PlayerMovement",
	"turrets": &"Turrets", "bugs": &"Bugs", "machines": &"Machines", "environment": &"Environment",
}

static var config_path := FILE
static var bindings := Controls.DEFAULTS.duplicate()
static var binding_prompt := false
static var sensitivity := DEFAULT_SENSITIVITY
static var horde_size := AsterBalance.MAX_HORDE_CAP
static var barrage_shake := 0.70
static var view_distance := DEFAULT_VIEW_DISTANCE
static var graphics_quality := AsterGraphics.AUTO
static var graphics_overrides := {}
static var display_mode := AsterDisplay.Mode.FULLSCREEN
static var window_resolution := AsterDisplay.DEFAULT_WINDOW
static var vsync := true
static var frame_limit := 0

static func configure_input() -> void:
	Controls.install(bindings)

static func binding_name(action: StringName) -> String:
	return Controls.caption(bindings.get(action, 0))

static func mouse_mask(action: StringName) -> int:
	var code: int = bindings.get(action, 0)
	return 1 << (-code - 1) if code < 0 else 0

static func capturing_binding() -> bool:
	return binding_prompt

static func load_from_disk() -> void:
	var config := ConfigFile.new()
	config.load(config_path)
	bindings = Controls.read(config.get_value("controls", "bindings", {}))
	configure_input()
	sensitivity = clampf(float(config.get_value("controls", "sensitivity", DEFAULT_SENSITIVITY)), 0.0006, 0.008)
	var size: Variant = config.get_value("game", "horde_size", AsterBalance.MAX_HORDE_CAP)
	horde_size = snappedi(clampi(size, MIN_HORDE_SIZE, MAX_HORDE_SIZE), HORDE_STEP) if size is int else AsterBalance.MAX_HORDE_CAP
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
	for key: String in AUDIO_BUSES:
		var bus := AudioServer.get_bus_index(AUDIO_BUSES[key])
		if bus < 0:
			continue
		var setting: Variant = config.get_value("audio", key, 0.0)
		var level := clampf(float(setting), -60.0, 3.0) if setting is int or setting is float else 0.0
		AudioServer.set_bus_volume_db(bus, level)
		AudioServer.set_bus_mute(bus, level <= -60.0)

static func save() -> void:
	var config := ConfigFile.new()
	config.load(config_path)
	config.set_value("controls", "sensitivity", sensitivity)
	config.set_value("controls", "bindings", bindings)
	config.set_value("game", "horde_size", horde_size)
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

static func barrage_controls(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var shake := _barrage_slider(row, "Тряска от артиллерии", barrage_shake)
	shake.value_changed.connect(func(value: float) -> void: barrage_shake = value)
	return row

static func _barrage_slider(row: Container, title: String, initial: float) -> HSlider:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)
	var caption := Label.new()
	caption.add_theme_color_override(&"font_color", AsterUI.MUTED)
	caption.text = "%s · %d%%" % [title, roundi(initial * 100.0)]
	column.add_child(caption)
	var slider := HSlider.new()
	slider.accessibility_name = title
	slider.custom_minimum_size = Vector2(145, 22)
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = initial
	slider.value_changed.connect(func(value: float) -> void: caption.text = "%s · %d%%" % [title, roundi(value * 100.0)])
	column.add_child(slider)
	return slider
