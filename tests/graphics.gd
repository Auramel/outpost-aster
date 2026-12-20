extends Node

const MENU := "res://scenes/main_menu.tscn"
const LOADING := "res://scenes/loading.tscn"
const MAP := "res://scenes/map_review.tscn"
const Mode = AsterDisplay.Mode
const Quality = AsterGraphics.Quality
const Upscale = AsterGraphics.Upscale
const AA = AsterGraphics.AA

@onready var root: Window = get_tree().root
var _count := 0
var _failures := 0
var _capture_directory := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred(&"_run")

func _run() -> void:
	var tree := get_tree()
	tree.current_scene = null
	var flags := OS.get_cmdline_user_args()
	var destination := flags.find("--captures")
	if destination >= 0 and destination + 1 < flags.size():
		_capture_directory = flags[destination + 1]
		DirAccess.make_dir_recursive_absolute(_capture_directory)
	var profile := flags.find("--settings-file")
	if profile >= 0 and profile + 1 < flags.size():
		AsterSettings.config_path = flags[profile + 1]
	elif "--isolated-settings" not in flags or not ProjectSettings.get_setting("application/config/use_custom_user_dir"):
		printerr("Graphics checks require a separate user profile")
		tree.quit(2)
		return
	_settings_migration()
	if DisplayServer.get_name() != "headless":
		await _native_checks("--frames-only" in flags)
	print("ASTER GRAPHICS %d/%d" % [_count - _failures, _count])
	tree.quit(1 if _failures != 0 else 0)

func _settings_migration() -> void:
	var legacy := ConfigFile.new()
	legacy.set_value("display", "fullscreen", false)
	legacy.set_value("display", "graphics_quality", Quality.HIGH)
	legacy.set_value("display", "view_distance", 160)
	legacy.set_value("external", "keep", "untouched")
	_check(legacy.save(AsterSettings.config_path) == OK, "legacy test fixture was written")
	AsterSettings.load_from_disk()
	_check(AsterSettings.display_mode == Mode.WINDOWED and AsterSettings.graphics_quality == Quality.HIGH
		and AsterSettings.view_distance == 160, "legacy values migrate")
	AsterSettings.display_mode = Mode.BORDERLESS
	AsterSettings.window_resolution = Vector2i(2560, 1080)
	AsterSettings.graphics_overrides = {&"scale": 75, &"texture": Quality.ULTRA, &"particles": Quality.LOW}
	AsterSettings.frame_limit = 90
	AsterSettings.vsync = false
	AsterSettings.save()
	AsterSettings.graphics_overrides.clear()
	AsterSettings.load_from_disk()
	_check(AsterSettings.display_mode == Mode.BORDERLESS and AsterSettings.window_resolution == Vector2i(2560, 1080), "display choices survive reload")
	_check(AsterSettings.profile().scale == 75 and AsterSettings.profile().particles == Quality.LOW
		and AsterSettings.preset_title() == "Пользовательская", "manual render profile survives reload")
	_check(AsterSettings.frame_limit == 90 and not AsterSettings.vsync and legacy.load(AsterSettings.config_path) == OK
		and legacy.get_value("external", "keep") == "untouched", "sync, frame cap and unrelated config keys survive reload")
	var malformed := AsterGraphics.valid_overrides({&"scale": 16, &"aa": 55, &"ao": 20, &"shadows": -2, &"unknown": 7})
	_check(malformed == {&"scale": 50, &"ao": 4, &"shadows": Quality.LOW}, "invalid saved overrides are bounded")
	var small := Vector2i(1280, 730)
	var large := Vector2i(3440, 1360)
	var sizes := AsterDisplay.window_sizes(small, small, Vector2i(1280, 800))
	_check(Vector2i(1280, 720) in sizes and Vector2i(1920, 1080) not in sizes, "small desktop restricts window sizes")
	sizes = AsterDisplay.window_sizes(large, large, Vector2i(3440, 1440))
	_check(Vector2i(2560, 1080) in sizes and Vector2i(3440, 1440) not in sizes and large in sizes,
		"ultrawide choices keep window decorations inside visible desktop")
	_check(AsterDisplay.fit_window(Vector2i(3440, 1440), small) == Vector2i(1280, 535), "moving to a smaller desktop preserves the requested aspect ratio")

func _native_checks(frames_only: bool) -> void:
	AsterSettings.graphics_quality = Quality.ULTRA
	AsterSettings.graphics_overrides.clear()
	AsterSettings.display_mode = Mode.FULLSCREEN
	AsterSettings.window_resolution = Vector2i(1280, 720)
	AsterSettings.view_distance = AsterSettings.DEFAULT_VIEW_DISTANCE
	AsterSettings.frame_limit = 0
	AsterSettings.vsync = true
	AsterSettings.save()
	var tree := get_tree()
	tree.change_scene_to_file(LOADING)
	await tree.scene_changed
	await tree.scene_changed
	var menu := tree.current_scene
	await get_tree().create_timer(.9).timeout
	await _settle(3)
	_check(menu.scene_file_path == MENU and AsterDisplay.active_mode(root) != Mode.WINDOWED, "normal loading screen applies saved fullscreen mode")
	var desktop := DisplayServer.screen_get_size(AsterDisplay.screen_id(root))
	_check(root.get_texture().get_image().get_size() == root.size and root.size == desktop, "fullscreen viewport renders at drawable size")
	var panel: AsterGraphicsPanel = menu._settings.graphics
	menu._options.pressed.emit()
	await _settle(2)
	_check(root.get_visible_rect().encloses(menu._settings.get_global_rect()) and panel._resolution.disabled,
		"settings fit the ultrawide canvas and fullscreen advertises desktop-only resolution")
	if not frames_only:
		_capture_ui("settings-ultrawide")
		await _display_checks(menu, panel, desktop)
		await _control_checks(panel)
		await _in_game_controls(menu)
	if frames_only:
		menu._map_review.pressed.emit()
		await tree.scene_changed
		var review := tree.current_scene
		_check(review.scene_file_path == MAP, "comparison reached the same map through the normal menu")
		for child in review.get_children():
			if child is CanvasLayer:
				child.hide()
		await _compare_frames(review)

func _display_checks(menu: Node, panel: AsterGraphicsPanel, desktop: Vector2i) -> void:
	var start := Time.get_ticks_msec()
	AsterSettings.request_display(root, Mode.WINDOWED, Vector2i(1280, 720))
	await get_tree().create_timer(.85).timeout
	await _settle(4)
	var preview := root.get_node_or_null(AsterSettings.DISPLAY_PREVIEW) as AsterSettings.DisplayPreview
	if preview == null:
		_check(false, "mode change opens one confirmation")
		return
	var pending_timeout := preview._until
	_check(preview.visible and pending_timeout >= start + 15000 and AsterSettings.display_mode == Mode.FULLSCREEN,
		"mode change opens a 15 second confirmation before writing the config")
	preview.confirmed.emit()
	await get_tree().create_timer(.25).timeout
	_check(root.mode == Window.MODE_WINDOWED and root.size == Vector2i(1280, 720), "confirmed 1280×720 window")
	_check(root.get_texture().get_image().get_size() == root.size and root.get_visible_rect().encloses(menu._settings.get_global_rect()),
		"windowed viewport and compact settings layout remain usable")
	_check(not panel._resolution.disabled, "window sizes are selectable in windowed mode")
	_capture_ui("settings-1280x720")
	if AsterDisplay.window_limit(root).x >= 2560 and AsterDisplay.window_limit(root).y >= 1080:
		AsterSettings.request_display(root, Mode.WINDOWED, Vector2i(2560, 1080))
		await _settle(6)
		preview = root.get_node(AsterSettings.DISPLAY_PREVIEW)
		preview.confirmed.emit()
		await _settle(4)
		_check(root.size == Vector2i(2560, 1080) and AsterSettings.window_resolution == root.size,
			"new ultrawide resolution is confirmed and stored")
	var saved := root.size
	AsterSettings.request_display(root, Mode.BORDERLESS, AsterSettings.window_resolution)
	await get_tree().create_timer(.9).timeout
	preview = root.get_node_or_null(AsterSettings.DISPLAY_PREVIEW) as AsterSettings.DisplayPreview
	print("ASTER DISPLAY borderless mode=", AsterDisplay.active_mode(root), " | size=", root.size, " | expected=", desktop)
	_check(preview != null and preview.visible and AsterDisplay.active_mode(root) == Mode.BORDERLESS
		and root.size == desktop, "borderless uses desktop resolution")
	print("Wait for the unchanged 15 second rollback time")
	await get_tree().create_timer(16.0, true, false, true).timeout
	await _settle(20)
	_check(not AsterSettings.display_pending(root) and AsterDisplay.active_mode(root) == Mode.WINDOWED and root.size == saved,
		"unconfirmed borderless mode restores the previous window")
	AsterSettings.load_from_disk()
	_check(AsterSettings.display_mode == Mode.WINDOWED and AsterSettings.window_resolution == saved, "timeout leaves the previous values on disk")

func _control_checks(panel: AsterGraphicsPanel) -> void:
	var before := root.size
	panel._select_preset(Quality.HIGH)
	_check(root.size == before and root.scaling_3d_scale == 1.0, "High selects native 3D without altering the window")
	panel._scale.value = 75
	await _settle(8)
	_check(root.size == before and is_equal_approx(root.scaling_3d_scale, .75) and AsterSettings.preset_title() == "Пользовательская",
		"manual scale changes only the 3D buffer")
	panel._set_override(Quality.LOW, &"texture")
	panel._set_override(Quality.ULTRA, &"models")
	_check(root.anisotropic_filtering_level == Viewport.ANISOTROPY_2X
		and is_equal_approx(root.texture_mipmap_bias, .70) and is_equal_approx(root.mesh_lod_threshold, 1.0),
		"manual texture sampling and LOD are applied to the viewport")
	panel._sync.button_pressed = false
	panel._limit.item_selected.emit(panel._limit.get_item_index(60))
	_check(DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED and Engine.max_fps == 60, "VSync and FPS limit really change")
	var desktop := DisplayServer.screen_get_size(AsterDisplay.screen_id(root))
	panel._reset()
	var preview := root.get_node_or_null(AsterSettings.DISPLAY_PREVIEW) as AsterSettings.DisplayPreview
	var deadline := Time.get_ticks_msec() + 5000
	while is_instance_valid(preview) and not preview.visible and Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(.05, true, false, true).timeout
	if is_instance_valid(preview) and preview.visible:
		print("ASTER DISPLAY fullscreen preview mode=", AsterDisplay.active_mode(root), " | size=", root.size, " | expected=", desktop)
		preview.confirmed.emit()
	deadline = Time.get_ticks_msec() + 5000
	while AsterSettings.display_pending(root) and Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(.05, true, false, true).timeout
	await _settle(6)
	print("ASTER DISPLAY fullscreen saved mode=", AsterDisplay.active_mode(root), " | size=", root.size, " | expected=", desktop)
	_check(AsterSettings.graphics_quality == AsterGraphics.AUTO and AsterSettings.graphics_overrides.is_empty()
		and Engine.max_fps == 0 and not AsterSettings.display_pending(root)
		and AsterDisplay.active_mode(root) != Mode.WINDOWED and root.size == desktop,
		"reset restores default render options and confirms fullscreen at desktop resolution")

func _in_game_controls(menu: Node) -> void:
	menu._start.pressed.emit()
	await get_tree().scene_changed
	await get_tree().scene_changed
	var game := get_tree().current_scene
	game.set_paused(true)
	await _settle(12)
	var panel: AsterGraphicsPanel = game.hud._settings.graphics
	panel._set_override(Quality.LOW, &"shadows")
	panel._set_override(Quality.LOW, &"lighting")
	panel._set_override(Quality.HIGH, &"effects")
	panel._set_override(Quality.LOW, &"particles")
	_check(game.paused and not game.daylight._sun.shadow_enabled and not game.daylight._environment.glow_enabled
		and game.effects.quality == Quality.HIGH and game.dust.quality == Quality.LOW,
		"shadow, lighting, effects and particles apply independently during pause")
	if AsterGraphics.forward_plus():
		panel._set_override(2, &"ao")
		panel._set_override(1, &"reflections")
		var environment: Environment = game.daylight._environment
		_check(environment.ssao_enabled and environment.ssr_enabled and environment.ssr_max_steps == 24,
			"AO and reflection quality reach the active environment")
		panel._set_override(0, &"ao")
		_check(not environment.ssao_enabled and environment.ssr_enabled, "AO can be disabled independently")
	# R5 keeps the camera far plane beyond the hive. In clear weather the
	# canyon fog ends at 4.45 times the value sent by the slider.
	for distance in [AsterSettings.MAX_VIEW_DISTANCE, AsterSettings.MIN_VIEW_DISTANCE]:
		panel.view_distance_slider.value = distance
		_check(AsterSettings.view_distance == distance and is_equal_approx(game.daylight._view_distance, float(distance)),
			"the view distance slider sends %d to the active scene" % distance)
		_check(is_zero_approx(game.daylight.storm_strength)
			and is_equal_approx(game.daylight._environment.fog_depth_end, distance * 4.45)
			and is_equal_approx(game.player.eye.far, AsterCargoDrops.ORBIT_DRAW_DISTANCE),
			"clear R5 fog and orbital far plane at distance %d" % distance)
	var event := InputEventKey.new()
	event.keycode = KEY_F4
	event.pressed = true
	game.hud._input(event)
	await _settle(15)
	var stats: Label = game.hud._fps
	var desktop := DisplayServer.screen_get_size(AsterDisplay.screen_id(root))
	_check(root.size == desktop and stats.visible and stats.text.contains(AsterGraphics.size_text(root.size))
		and stats.text.contains("Пользовательская"), "F4 reports the active native resolution and profile")
	_capture_ui("paused-with-render-stats")
	game.hud._input(event)
	_check(not stats.visible, "F4 hides the render statistics")
	game.return_to_main_menu()
	await get_tree().scene_changed
	await _settle(3)

func _compare_frames(review: Node) -> void:
	if not AsterGraphics.forward_plus():
		_check(AsterGraphics.upscalers(75).size() == 2 and AA.TAA not in AsterGraphics.antialiasing(Upscale.BILINEAR),
			"Compatibility hides temporal modes and FSR")
		return
	await _snapshot(review, "normal-boot", 100, Upscale.NATIVE, AsterSettings.profile().aa, true)
	for aa: int in AsterGraphics.antialiasing(Upscale.NATIVE):
		var label: String = ["off", "fxaa", "taa", "msaa2", "msaa4", "msaa8", "smaa"][aa]
		await _snapshot(review, "native-" + label, 100, Upscale.NATIVE, aa)
	for algorithm: int in AsterGraphics.upscalers(75):
		var label: String = ["native", "bilinear", "fsr1", "fsr2", "metalfx-spatial", "metalfx-temporal", "nearest"][algorithm]
		await _snapshot(review, "75-" + label, 75, algorithm, AA.OFF)
	await _snapshot(review, "50-bilinear", 50, Upscale.BILINEAR, AA.OFF)

func _snapshot(review: Node, name: String, scale: int, algorithm: int, aa: int, normal := false) -> void:
	if not normal:
		var values := AsterGraphics.profile(Quality.ULTRA, {&"scale": scale, &"upscale": algorithm, &"aa": aa})
		AsterGraphics.apply_profile(root, values)
		review.daylight.apply_graphics(values)
	await _settle(40)
	var sample: AsterGraphics.BufferSample = review.daylight.render_sample
	var image := root.get_texture().get_image()
	var output := image.get_size()
	var expected := Vector2i(Vector2(output) * (scale / 100.0))
	var reported_aa := AA.TEMPORAL_UPSCALER if AsterGraphics.temporal(algorithm) else aa
	var frame := sample.last if sample != null else {}
	_check(not frame.is_empty() and frame.viewport == Vector2i(output) and frame.internal == expected
		and frame.aa == reported_aa and frame.upscale == algorithm, "actual Metal buffers " + name)
	print("ASTER IMAGE ", name, " | output=", output, " | measured=", frame, " | scale=", root.scaling_3d_scale)
	if _capture_directory != "":
		_check(image.save_png(_capture_directory.path_join(name + ".png")) == OK, "original PNG " + name)

func _capture_ui(name: String) -> void:
	if _capture_directory != "":
		var image := root.get_texture().get_image()
		_check(image.save_png(_capture_directory.path_join(name + ".png")) == OK, "original PNG " + name)

func _settle(frames: int) -> void:
	for index in range(frames):
		await RenderingServer.frame_post_draw

func _check(condition: bool, label: String) -> void:
	_count += 1
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
