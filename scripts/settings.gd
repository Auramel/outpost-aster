class_name AsterSettings
extends RefCounted

const FILE := "user://settings.cfg"
const DEFAULT_SENSITIVITY := 0.00255
const MIN_VIEW_DISTANCE := 120
const MAX_VIEW_DISTANCE := 240
const DEFAULT_VIEW_DISTANCE := 180
const VIEW_DISTANCE_STEP := 10

static var sensitivity := DEFAULT_SENSITIVITY
static var volume := 1.0
static var fullscreen := true
static var barrage_audio := 0.72
static var barrage_shake := 0.70
static var view_distance := DEFAULT_VIEW_DISTANCE
static var graphics_quality := AsterGraphics.AUTO

static func load_from_disk() -> void:
	graphics_quality = AsterGraphics.AUTO
	var config := ConfigFile.new()
	if config.load(FILE) == OK:
		sensitivity = clampf(float(config.get_value("controls", "sensitivity", DEFAULT_SENSITIVITY)), 0.0006, 0.008)
		volume = clampf(float(config.get_value("audio", "volume", 1.0)), 0.0, 1.0)
		barrage_audio = clampf(float(config.get_value("audio", "barrage", 0.72)), 0.0, 1.0)
		barrage_shake = clampf(float(config.get_value("display", "barrage_shake", 0.70)), 0.0, 1.0)
		fullscreen = bool(config.get_value("display", "fullscreen", true))
		view_distance = clampi(snappedi(int(config.get_value("display", "view_distance", DEFAULT_VIEW_DISTANCE)), VIEW_DISTANCE_STEP), MIN_VIEW_DISTANCE, MAX_VIEW_DISTANCE)
		var quality: Variant = config.get_value("display", "graphics_quality", AsterGraphics.AUTO)
		if quality is int and quality >= AsterGraphics.AUTO and quality <= AsterGraphics.Quality.ULTRA:
			graphics_quality = quality
	apply_volume()

static func save() -> void:
	var config := ConfigFile.new()
	config.set_value("controls", "sensitivity", sensitivity)
	config.set_value("audio", "volume", volume)
	config.set_value("audio", "barrage", barrage_audio)
	config.set_value("display", "barrage_shake", barrage_shake)
	config.set_value("display", "fullscreen", fullscreen)
	config.set_value("display", "view_distance", view_distance)
	config.set_value("display", "graphics_quality", graphics_quality)
	config.save(FILE)

static func apply_volume() -> void:
	AudioServer.set_bus_mute(0, volume <= 0.0)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.001)))

static func apply_display(window: Window) -> void:
	if DisplayServer.get_name() == "headless":
		return
	window.mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED

static func graphics_controls(parent: Control, apply: Callable) -> VBoxContainer:
	var box := VBoxContainer.new()
	parent.add_child(box)
	box.add_theme_constant_override(&"separation", 7)
	var caption := Label.new()
	caption.add_theme_color_override(&"font_color", Color("#aebdc9"))
	box.add_child(caption)
	_update_graphics_caption(caption)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	box.add_child(row)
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
		button.set_pressed_no_signal(index == graphics_quality)
		button.pressed.connect(_select_graphics.bind(index, caption, apply))
	return box

static func _select_graphics(quality: int, caption: Label, apply: Callable) -> void:
	if graphics_quality == quality:
		return
	graphics_quality = quality
	_update_graphics_caption(caption)
	apply.call()
	save()

static func _update_graphics_caption(caption: Label) -> void:
	var quality := AsterGraphics.effective_quality(graphics_quality)
	var value: String = AsterGraphics.TITLES[quality]
	caption.text = "Графика   ·   Авто (%s)" % value if graphics_quality == AsterGraphics.AUTO else "Графика   ·   %s" % value

static func barrage_controls(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 24)
	parent.add_child(row)
	var shake := _barrage_slider(row, "Тряска от залпа", barrage_shake)
	shake.value_changed.connect(func(value: float) -> void: barrage_shake = value)
	var audio := _barrage_slider(row, "Звук залпа", barrage_audio)
	audio.value_changed.connect(func(value: float) -> void: barrage_audio = value)
	return row

static func _barrage_slider(row: HBoxContainer, title: String, initial: float) -> HSlider:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)
	var caption := Label.new()
	caption.add_theme_color_override(&"font_color", Color("#aebdc9"))
	caption.text = "%s · %d%%" % [title, roundi(initial * 100.0)]
	column.add_child(caption)
	var slider := HSlider.new()
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = initial
	slider.value_changed.connect(func(value: float) -> void: caption.text = "%s · %d%%" % [title, roundi(value * 100.0)])
	column.add_child(slider)
	return slider
