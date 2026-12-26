extends RefCounted
## Physical key codes stay positive. Negative mouse button indices share the same
## namespace so that a swap works across keyboard and mouse as well.

const DEFAULTS := {
	&"forward": KEY_W, &"back": KEY_S, &"left": KEY_A, &"right": KEY_D,
	&"jump": KEY_SPACE, &"sprint": KEY_SHIFT, &"crouch": KEY_CTRL,
	&"prone": KEY_Z, &"wipe": KEY_F,
	&"interact": KEY_E, &"flashlight": KEY_L, &"thermal": KEY_N, &"view": KEY_V,
	&"view_first": KEY_F1, &"view_follow": KEY_F2, &"view_free": KEY_F3,
	&"fire": -MOUSE_BUTTON_LEFT, &"aim": -MOUSE_BUTTON_RIGHT, &"reload": KEY_R,
	&"knife": KEY_1, &"repair": KEY_2, &"rifle": KEY_3,
	&"grenade": KEY_4, &"binoculars": KEY_5,
	&"wipe_alt": KEY_G, &"gesture": KEY_J,
}
const RESERVED := [KEY_ESCAPE, KEY_F4, KEY_F5, KEY_F6, KEY_F11]
const MOUSE := {
	-MOUSE_BUTTON_LEFT: "ЛКМ", -MOUSE_BUTTON_RIGHT: "ПКМ", -MOUSE_BUTTON_MIDDLE: "СКМ",
	-MOUSE_BUTTON_XBUTTON1: "Мышь 4", -MOUSE_BUTTON_XBUTTON2: "Мышь 5",
}
const KEY_NAMES := {
	KEY_SPACE: "Пробел", KEY_CTRL: "Ctrl", KEY_SHIFT: "Shift", KEY_ALT: "Alt",
	KEY_META: "Meta",
	KEY_UP: "Вверх", KEY_DOWN: "Вниз", KEY_LEFT: "Влево", KEY_RIGHT: "Вправо",
	KEY_PAGEUP: "PgUp", KEY_PAGEDOWN: "PgDn", KEY_BACKSPACE: "Backspace",
	KEY_KP_ENTER: "Num Enter", KEY_CAPSLOCK: "Caps Lock",
}


static func supported(code: int) -> bool:
	if code <= 0:
		return MOUSE.has(code)
	if code in RESERVED:
		return false
	# Exclude modifier bitfields, media controls, unknown keys and IME events.
	return (code >= KEY_SPACE and code <= KEY_ASCIITILDE) or (code >= KEY_TAB and code <= KEY_HELP) \
		or (code >= KEY_F1 and code <= KEY_F35) or (code >= KEY_KP_MULTIPLY and code <= KEY_KP_9)


static func caption(code: int) -> String:
	if code <= 0:
		return MOUSE.get(code, "—")
	if KEY_NAMES.has(code):
		return KEY_NAMES[code]
	return OS.get_keycode_string(code).replace("Kp ", "Num ")


static func read(raw: Variant) -> Dictionary:
	var bindings := DEFAULTS.duplicate()
	if not raw is Dictionary:
		return bindings
	# Replay valid assignments. A partial or damaged file must never leave two
	# actions on the same button or remove the only way to trigger an action.
	var assigned := {}
	for action: StringName in DEFAULTS:
		var code: Variant = raw.get(action)
		if code is int and supported(code) and not assigned.has(code):
			assign(bindings, action, code)
			assigned[code] = true
	return bindings


static func assign(bindings: Dictionary, action: StringName, code: int) -> void:
	var other: Variant = bindings.find_key(code)
	if other != null:
		bindings[other] = bindings[action]
	bindings[action] = code


static func install(bindings: Dictionary) -> void:
	for action: StringName in DEFAULTS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		elif Input.is_action_pressed(action):
			Input.action_release(action)
		InputMap.action_erase_events(action)
		var code: int = bindings[action]
		if code > 0:
			var key := InputEventKey.new()
			key.physical_keycode = code as Key
			InputMap.action_add_event(action, key)
		else:
			var mouse := InputEventMouseButton.new()
			mouse.button_index = -code as MouseButton
			InputMap.action_add_event(action, mouse)
