extends SceneTree
# --script tests/controls_test.gd -- --automated [--capture-dir DIR] [--wide]

const MENU := preload("res://scenes/main_menu.tscn")
const Controls := preload("res://scripts/controls.gd")
const Editor := preload("res://scripts/controls_panel.gd")
var checks := 0
var failures := 0
var captures := ""


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", label)


func _wait() -> void:
	for frame in 4:
		await process_frame


func _capture(label: String) -> void:
	if captures.is_empty():
		return
	await _wait()
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size, "resolution %s" % image.get_size())
	_check(image.save_png(captures.path_join(label + ".png")) == OK, label)


func _measure(label: String) -> void:
	if captures.is_empty():
		return
	var started := Time.get_ticks_usec()
	for frame in 30:
		await RenderingServer.frame_post_draw
	print("CONTROLS ", label, " mean time ms (30 rendered frames) ", (Time.get_ticks_usec() - started)/30000.)


func _press(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = down
		root.push_input(event, true)


func _click(point: Vector2, index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = index
		click.button_mask = 1 << (index - 1) if down else 0
		click.pressed = down
		click.position = point
		click.global_position = point
		root.push_input(click, true)


func _layout(panel: AsterSettingsPanel) -> void:
	var editor := panel.controls
	var area := panel._pages[1].get_global_rect()
	_check(editor.buttons.size() == 26 and root.get_visible_rect().encloses(panel.get_global_rect()), "settings fit")
	for action: StringName in Controls.DEFAULTS:
		var button := editor.buttons[action]
		_check(button.is_visible_in_tree() and area.encloses(button.get_global_rect()), "button inside page " + action)
		_check(button.text == AsterSettings.binding_name(action), "actual binding " + action)


func _defaults() -> void:
	var expected := {&"prone": "Z", &"wipe": "F", &"wipe_alt": "G", &"gesture": "J", &"view": "V", &"knife": "1", &"repair": "2", &"rifle": "3", &"grenade": "4",
		&"view_first": "F1", &"view_follow": "F2", &"view_free": "F3", &"binoculars": "5", &"fire": "ЛКМ", &"aim": "ПКМ"}
	for action: StringName in expected:
		_check(AsterSettings.binding_name(action) == expected[action], "new default " + action)
	for action: StringName in Controls.DEFAULTS:
		var events := InputMap.action_get_events(action)
		var code: int = Controls.DEFAULTS[action]
		_check(Controls.supported(code), "valid code " + action)
		_check(events.size() == 1 and (events[0].physical_keycode == code if code > 0 else events[0].button_index == -code),
			"InputMap " + action)
	var collision := Controls.read({&"reload": KEY_F, &"thermal": KEY_Z})
	_check(collision[&"reload"] == KEY_F and collision[&"thermal"] == KEY_Z
		and collision[&"prone"] == KEY_N and collision[&"wipe"] == KEY_R, "legacy F/Z assignments exchanged")
	var legacy := Controls.read({&"frag": KEY_G, &"pulse": KEY_4, &"knife": KEY_K})
	_check(legacy[&"grenade"] == KEY_4 and legacy[&"wipe_alt"] == KEY_G and not legacy.has(&"frag") and legacy[&"knife"] == KEY_K,
		"legacy quick throws removed without losing other assignments")
	var custom := Controls.read({&"reload": KEY_G, &"fire": KEY_J})
	_check(custom[&"reload"] == KEY_G and custom[&"fire"] == KEY_J
		and custom[&"wipe_alt"] == KEY_R and custom[&"gesture"] == -MOUSE_BUTTON_LEFT, "occupied G/J preserved on migration")
	_check(Controls.read(custom) == custom, "custom bindings survive restart")
	var seen := {}
	var repaired := Controls.read({"wrong": 12, "forward": KEY_ESCAPE, "back": KEY_U,
		"left": KEY_U, "right": -MOUSE_BUTTON_WHEEL_UP, "reload": "unknown", "crouch": 0})
	for action: StringName in repaired:
		var code: int = repaired[action]
		_check(Controls.supported(code) and not seen.has(code), "invalid config repair " + action)
		seen[code] = true
	_check(repaired[&"back"] == KEY_U, "keep independent valid entry")
	_check(AsterSettings.mouse_mask(&"aim") == MOUSE_BUTTON_MASK_RIGHT, "macOS right button")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-controls-%d.cfg" % OS.get_process_id())
	root.content_scale_size = Vector2i(3440, 1440) if "--wide" in args else Vector2i(1920, 1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		captures = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(captures)
	var initial := ConfigFile.new()
	initial.set_value("unrelated", "keep", true)
	initial.set_value("controls", "sensitivity", .003)
	_check(initial.save(AsterSettings.config_path) == OK, "isolated legacy config")
	var menu := MENU.instantiate()
	root.add_child(menu)
	current_scene = menu
	AsterSettings.configure_input()
	_defaults()
	menu._options.pressed.emit()
	var settings: AsterSettingsPanel = menu._settings
	settings.select_tab(1)
	await _wait()
	var editor := settings.controls
	_layout(settings)
	await _capture("01-menu")
	await _measure("menu")
	# Every listed action must be usable on a key, on a mouse button and after reset.
	for action: StringName in Controls.DEFAULTS:
		editor.buttons[action].pressed.emit()
		_press(KEY_U)
		var key := InputMap.action_get_events(action)[0] as InputEventKey
		_check(key and key.physical_keycode == KEY_U, "assign key " + action)
		editor.buttons[action].pressed.emit()
		_click(Vector2(50, 50), MOUSE_BUTTON_MIDDLE)
		_check(AsterSettings.mouse_mask(action) == MOUSE_BUTTON_MASK_MIDDLE, "assign button " + action)
		editor.reset.pressed.emit()
		editor._apply.pressed.emit()
		_check(AsterSettings.bindings == Controls.DEFAULTS, "reset after " + action)
	await _wait()
	_click(editor.buttons[&"reload"].get_global_rect().get_center())
	_check(AsterSettings.capturing_binding(), "capture started by click")
	await _capture("02-key")
	_press(KEY_F4)
	_check(AsterSettings.capturing_binding() and AsterSettings.binding_name(&"reload") == "R", "reserved key blocked")
	_press(KEY_ESCAPE)
	_check(not AsterSettings.capturing_binding() and settings.visible, "escape cancels capture")
	editor.buttons[&"reload"].pressed.emit()
	_press(KEY_E)
	_check(editor._prompt == Editor.Prompt.SWAP, "offer swap")
	await _capture("03-swap")
	_press(KEY_ESCAPE)
	_check(AsterSettings.binding_name(&"reload") == "R" and settings.visible, "swap cancelled")
	editor.buttons[&"reload"].pressed.emit()
	_press(KEY_E)
	await _wait()
	_click(editor._apply.get_global_rect().get_center())
	_check(AsterSettings.binding_name(&"reload") == "E" and AsterSettings.binding_name(&"interact") == "R", "swapped")
	editor.buttons[&"fire"].pressed.emit()
	_press(KEY_H)
	_check(AsterSettings.mouse_mask(&"fire") == 0 and InputMap.action_get_events(&"fire")[0].physical_keycode == KEY_H, "fire on keyboard")
	editor.buttons[&"aim"].pressed.emit()
	_click(Vector2(50, 50), MOUSE_BUTTON_XBUTTON1)
	_check(AsterSettings.mouse_mask(&"aim") == (1 << (MOUSE_BUTTON_XBUTTON1 - 1)), "mouse side button")
	editor.buttons[&"grenade"].pressed.emit()
	_click(Vector2(50, 50), MOUSE_BUTTON_LEFT)
	_check(AsterSettings.mouse_mask(&"grenade") == MOUSE_BUTTON_MASK_LEFT, "physical left click")
	editor.buttons[&"jump"].pressed.emit()
	_press(KEY_SHIFT)
	_check(editor._prompt == Editor.Prompt.SWAP, "modifier can be rebound")
	editor._apply.pressed.emit()
	_check(AsterSettings.binding_name(&"sprint") == "Пробел", "swapped modifier")
	var changed := AsterSettings.bindings.duplicate()
	_press(KEY_ESCAPE)
	_check(not settings.visible, "menu closed with Escape")
	AsterSettings.bindings = Controls.DEFAULTS.duplicate()
	AsterSettings.load_from_disk()
	_check(changed == AsterSettings.bindings and is_equal_approx(AsterSettings.sensitivity, .003), "save and reload")
	current_scene = null
	menu.queue_free()
	await _wait()
	var game: Node = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.set_paused(true)
	game.hud._options.pressed.emit()
	settings = game.hud._settings
	settings.select_tab(1)
	await _wait()
	_layout(settings)
	_check(changed == AsterSettings.bindings, "new match retains settings")
	await _capture("04-pause")
	await _measure("pause")
	editor = settings.controls
	editor.buttons[&"grenade"].pressed.emit()
	_press(KEY_F5)
	_check(game.combat_points == 0, "F5 blocked during capture")
	_press(KEY_F6)
	_check(not Controls.supported(KEY_F6) and AsterSettings.capturing_binding()
		and game.warehouse.upgrade_level(AsterSupply.Path.CAPACITY) == 0, "F6 reserved and blocked during capture")
	_press(KEY_ESCAPE)
	_check(settings.visible and paused and not AsterSettings.capturing_binding(), "capture cancelled on pause")
	editor.reset.pressed.emit()
	_press(KEY_ESCAPE)
	_check(changed == AsterSettings.bindings, "reset cancelled")
	editor.reset.pressed.emit()
	await _capture("05-reset")
	editor._apply.pressed.emit()
	_check(AsterSettings.bindings == Controls.DEFAULTS and is_equal_approx(AsterSettings.sensitivity, .003), "reset keys only")
	_press(KEY_ESCAPE)
	_check(paused and not settings.visible and game.hud._pause_card.visible, "return to pause")
	AsterSettings.load_from_disk()
	_check(AsterSettings.bindings == Controls.DEFAULTS, "reset saved")
	var after := ConfigFile.new()
	_check(after.load(AsterSettings.config_path) == OK and after.get_value("unrelated", "keep", false), "other settings retained")
	game.set_paused(false)
	current_scene = null
	game.free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER CONTROLS ", checks, " checks, ", failures, " failures")
	quit(int(failures > 0))
