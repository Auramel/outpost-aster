class_name AsterDisplay
extends RefCounted

enum Mode { WINDOWED, BORDERLESS, FULLSCREEN }
const TITLES := ["Оконный", "Безрамочный полноэкранный", "Полноэкранный"]
const DESKTOP_FILL := &"aster_desktop_fill"
const DEFAULT_WINDOW := Vector2i(1280, 720)
const MIN_WINDOW := Vector2i(640, 360)
const COMMON_SIZES: Array[Vector2i] = [Vector2i(800, 600), Vector2i(960, 540), Vector2i(1024, 768),
	Vector2i(1280, 720), Vector2i(1280, 800), Vector2i(1366, 768), Vector2i(1440, 900), Vector2i(1600, 900),
	Vector2i(1680, 1050), Vector2i(1920, 1080), Vector2i(1920, 1200), Vector2i(2048, 1152),
	Vector2i(2560, 1080), Vector2i(2560, 1440), Vector2i(2560, 1600), Vector2i(2880, 1620),
	Vector2i(3200, 1800), Vector2i(3440, 1440), Vector2i(3840, 1600), Vector2i(3840, 2160),
	Vector2i(4096, 2160), Vector2i(5120, 1440), Vector2i(5120, 2160), Vector2i(5120, 2880), Vector2i(6016, 3384)]

static func active_mode(window: Window) -> Mode:
	if window.has_meta(DESKTOP_FILL):
		return Mode.BORDERLESS
	match window.mode:
		Window.MODE_FULLSCREEN: return Mode.BORDERLESS
		Window.MODE_EXCLUSIVE_FULLSCREEN: return Mode.FULLSCREEN
		_: return Mode.WINDOWED

static func screen_id(window: Window) -> int:
	return clampi(window.current_screen, 0, maxi(0, DisplayServer.get_screen_count() - 1))

static func screen_pixels(screen: int) -> Vector2i:
	var size := DisplayServer.screen_get_size(screen)
	if OS.has_feature("macos"):
		# Godot's window coordinates use the largest backing scale across displays.
		var ratio := DisplayServer.screen_get_scale(screen) / maxf(1.0, DisplayServer.screen_get_max_scale())
		size = Vector2i(Vector2(size) * ratio)
	return size

static func window_limit(window: Window) -> Vector2i:
	var usable := DisplayServer.screen_get_usable_rect(screen_id(window)).size
	var frame := DisplayServer.window_get_size_with_decorations(window.get_window_id()) - window.size
	if active_mode(window) != Mode.WINDOWED or frame.y < 1:
		var backing := DisplayServer.screen_get_max_scale() if OS.has_feature("macos") else 1.0
		frame = Vector2i(0, roundi(32.0 * backing))
	return (usable - frame.max(Vector2i.ZERO)).max(Vector2i.ONE)

static func window_sizes(limit: Vector2i, current: Vector2i, desktop: Vector2i) -> Array[Vector2i]:
	var sizes: Array[Vector2i] = []
	var candidates := COMMON_SIZES.duplicate()
	candidates.append_array([current, desktop, limit])
	for fraction in [.50, .60, .75, .85, .90]:
		# Also offer intermediate sizes in the monitor's own aspect ratio.
		candidates.append(Vector2i(Vector2(desktop) * fraction))
	for size in candidates:
		if size.x >= MIN_WINDOW.x and size.y >= MIN_WINDOW.y and size.x <= limit.x and size.y <= limit.y and size not in sizes:
			sizes.append(size)
	if sizes.is_empty():
		sizes.append(limit)
	sizes.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x if a.x != b.x else a.y < b.y)
	return sizes

static func fit_window(requested: Vector2i, limit: Vector2i) -> Vector2i:
	var size := requested.max(MIN_WINDOW)
	var factor := minf(1.0, minf(float(limit.x) / size.x, float(limit.y) / size.y))
	return Vector2i(Vector2(size) * factor).max(Vector2i.ONE)

static func apply(window: Window, mode: Mode, requested: Vector2i, restore_position: Variant = null) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mac := OS.has_feature("macos")
	if mac and mode == Mode.BORDERLESS:
		await _fill_desktop(window)
		return
	var was_native := window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
	if window.has_meta(DESKTOP_FILL):
		window.remove_meta(DESKTOP_FILL)
		window.borderless = false
		window.keep_title_visible = true
	var target: Window.Mode = [Window.MODE_WINDOWED, Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN][mode]
	if window.mode != target:
		window.mode = target
	if mode != Mode.WINDOWED:
		await stabilize_fullscreen(window)
		return
	if mac and was_native:
		# Cocoa restores the old frame asynchronously on exiting a fullscreen Space.
		await window.get_tree().create_timer(.6, true, false, true).timeout
	window.borderless = false
	var bounds := DisplayServer.screen_get_usable_rect(screen_id(window))
	var dimensions := fit_window(requested, window_limit(window))
	window.size = dimensions
	if restore_position is Vector2i and bounds.has_point(restore_position) and bounds.has_point(restore_position + dimensions - Vector2i.ONE):
		window.position = restore_position
	else:
		window.position = bounds.position + (bounds.size - dimensions) / 2

static func stabilize_fullscreen(window: Window) -> void:
	if not OS.has_feature("macos") or active_mode(window) != Mode.FULLSCREEN:
		return
	var deadline := Time.get_ticks_msec() + 1300
	var stable_since := -1
	var last_size := Vector2i.ZERO
	while Time.get_ticks_msec() < deadline:
		var now := Time.get_ticks_msec()
		var desktop := DisplayServer.screen_get_size(screen_id(window))
		if window.size == desktop and DisplayServer.window_get_size(window.get_window_id()) == desktop:
			if stable_since < 0 or desktop != last_size:
				stable_since = now
			elif now - stable_since >= 300:
				return
		else:
			stable_since = -1
		last_size = desktop
		await window.get_tree().create_timer(.05, true, false, true).timeout
	# Cocoa can leave a fullscreen Space with the previous window's drawable.
	await _fill_desktop(window)

static func _fill_desktop(window: Window) -> void:
	var screen := screen_id(window)
	var desktop := DisplayServer.screen_get_size(screen)
	var was_native := window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
	window.mode = Window.MODE_WINDOWED
	if was_native:
		await window.get_tree().create_timer(.6, true, false, true).timeout
	window.keep_title_visible = false
	window.borderless = true
	window.position = DisplayServer.screen_get_position(screen)
	window.size = desktop
	window.set_meta(DESKTOP_FILL, true)
	await window.get_tree().process_frame
