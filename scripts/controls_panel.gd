extends HBoxContainer
## Shared by the main menu and the pause overlay. Key capture runs before GUI
## navigation, including in a paused SceneTree, only while the prompt is open.

const Controls := preload("res://scripts/controls.gd")
const MOVEMENT := {
	&"forward": "Вперёд", &"back": "Назад", &"left": "Влево", &"right": "Вправо",
	&"jump": "Прыжок", &"sprint": "Спринт вперёд", &"crouch": "Присесть", &"prone": "Лечь / встать",
	&"view_first": "Вид из шлема", &"view_follow": "Вид из-за плеча",
	&"view_free": "Осмотр вокруг бойца", &"view": "Шлем / плечо",
	&"gesture": "Жест «шака»",
}
const Products := preload("res://scripts/products.gd")
const EQUIPMENT := {
	&"interact": "Взаимодействие", &"flashlight": "Фонарик", &"wipe": "Протереть визор",
	&"wipe_alt": "Протереть визор · вторая клавиша", &"thermal": "Тепловизор",
	&"fire": "Огонь, бросок, взмах, ремонт, зум", &"aim": "Прицеливание или укол", &"reload": "Перезарядка",
	&"knife": Products.ROWS.knife.category, &"repair": Products.ROWS.repair.category, &"rifle": Products.ROWS.rifle.role,
	&"grenade": "Достать или сменить гранату", &"binoculars": "Бинокль",
}
enum Prompt { NONE, LISTEN, SWAP, RESET }

var buttons: Dictionary[StringName, Button] = {}
var reset: Button
var _panel := ColorRect.new()
var _title: Label
var _message: Label
var _apply: Button
var _cancel: Button
var _prompt := Prompt.NONE
var _action: StringName
var _code := 0


func setup(settings: Control, reset_button: Button) -> void:
	reset = reset_button
	reset.pressed.connect(_show_reset)
	add_theme_constant_override(&"separation", 38)
	_section("Движение и обзор", MOVEMENT)
	_section("Действия и снаряжение", EQUIPMENT)
	_build_prompt(settings)
	visibility_changed.connect(_check_visibility)
	get_window().focus_exited.connect(cancel)
	set_process_input(false)
	refresh()


func _section(caption: String, actions: Dictionary) -> void:
	var column := AsterUI.column(self, 3)
	AsterUI.label(column, caption, 21, AsterUI.INK, &"UIHeading")
	var rule := ColorRect.new()
	rule.color = AsterUI.FRAME
	rule.custom_minimum_size.y = 1
	column.add_child(rule)
	for action: StringName in actions:
		var row := HBoxContainer.new()
		column.add_child(row)
		var title := AsterUI.label(row, actions[action], 19, AsterUI.MUTED)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var button := AsterUI.button(row, "", 29)
		button.custom_minimum_size.x = 143
		button.add_theme_font_size_override(&"font_size", 18)
		button.add_theme_font_override(&"font", AsterUI.font(&"UIValue"))
		button.clip_text = true
		button.accessibility_name = title.text
		button.pressed.connect(_listen.bind(action))
		buttons[action] = button


func refresh() -> void:
	for action: StringName in buttons:
		var button := buttons[action]
		button.text = AsterSettings.binding_name(action)
		button.tooltip_text = "Изменить назначение · " + button.text
		var changed: bool = AsterSettings.bindings[action] != Controls.DEFAULTS[action]
		button.add_theme_color_override(&"font_color", AsterUI.WARNING if changed else AsterUI.INK)
	reset.disabled = AsterSettings.bindings == Controls.DEFAULTS


func _build_prompt(settings: Control) -> void:
	_panel.hide()
	_panel.color = Color("#07080ac9")
	settings.add_child(_panel)
	var center := CenterContainer.new()
	_panel.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	var modal := PanelContainer.new()
	modal.add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.BACKGROUND, AsterUI.FRAME, 24))
	modal.custom_minimum_size.x = 612
	center.add_child(modal)
	var column := AsterUI.column(modal, 18)
	_title = AsterUI.label(column, "", 28, AsterUI.INK, &"UIHeading")
	_message = AsterUI.label(column, "", 20, AsterUI.MUTED)
	_message.custom_minimum_size = Vector2(560, 62)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override(&"separation", 10)
	column.add_child(row)
	_cancel = AsterUI.button(row, "Отмена  ·  Esc")
	_cancel.custom_minimum_size.x = 168
	_cancel.pressed.connect(cancel)
	_apply = AsterUI.button(row, "")
	_apply.custom_minimum_size.x = 168
	_apply.pressed.connect(_accept)
	_cancel.focus_next = _cancel.get_path_to(_apply)
	_cancel.focus_previous = _cancel.focus_next
	_apply.focus_next = _apply.get_path_to(_cancel)
	_apply.focus_previous = _apply.focus_next


func _show(mode: Prompt, heading: String, message: String, confirm := "") -> void:
	_prompt = mode
	_title.text = heading
	_message.text = message
	_message.add_theme_color_override(&"font_color", AsterUI.MUTED)
	_apply.visible = mode != Prompt.LISTEN
	_apply.text = confirm
	AsterSettings.binding_prompt = true
	_panel.show()
	set_process_input(true)
	_cancel.grab_focus()


func _listen(action: StringName) -> void:
	_action = action
	_show(Prompt.LISTEN, buttons[action].accessibility_name,
		"Нажмите клавишу или кнопку мыши.\nСейчас назначено  ·  %s" % AsterSettings.binding_name(action))


func _show_reset() -> void:
	_show(Prompt.RESET, "Вернуть стандартные назначения?",
		"Все клавиши и кнопки мыши вернутся к исходным значениям. Чувствительность мыши сохранится.", "Сбросить")


func _input(event: InputEvent) -> void:
	if _prompt == Prompt.NONE:
		return
	if event is InputEventKey and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		if event.pressed and not event.echo:
			cancel()
		return
	if _prompt != Prompt.LISTEN:
		if event is InputEventKey and event.keycode in Controls.RESERVED:
			get_viewport().set_input_as_handled()
			return
		# Keep keyboard focus inside the confirmation panel.
		if event is InputEventKey and event.pressed and event.keycode in [KEY_LEFT, KEY_UP, KEY_RIGHT, KEY_DOWN, KEY_TAB]:
			get_viewport().set_input_as_handled()
			(_apply if _cancel.has_focus() else _cancel).grab_focus()
		return
	if event is InputEventKey:
		get_viewport().set_input_as_handled()
		if not event.pressed or event.echo:
			return
		_code = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and _cancel.get_global_rect().has_point(event.position):
			return
		get_viewport().set_input_as_handled()
		if not event.pressed:
			return
		_code = -event.button_index
	else:
		return
	if not Controls.supported(_code):
		_message.text = "Эта клавиша зарезервирована." if _code in Controls.RESERVED else "Эта кнопка не поддерживается."
		_message.text += "\nВыберите другую клавишу или кнопку мыши."
		_message.add_theme_color_override(&"font_color", AsterUI.WARNING)
		return
	var other: Variant = AsterSettings.bindings.find_key(_code)
	if other == _action:
		cancel()
	elif other != null:
		_show(Prompt.SWAP, "Поменять назначения местами?",
			"%s  ·  %s → %s\n%s  ·  %s → %s" % [
				buttons[_action].accessibility_name, AsterSettings.binding_name(_action), Controls.caption(_code),
				buttons[other].accessibility_name, Controls.caption(_code), AsterSettings.binding_name(_action)],
			"Поменять")
	else:
		_accept()


func _accept() -> void:
	if _prompt == Prompt.RESET:
		AsterSettings.bindings = Controls.DEFAULTS.duplicate()
	else:
		Controls.assign(AsterSettings.bindings, _action, _code)
	AsterSettings.configure_input()
	refresh()
	cancel()


func cancel() -> void:
	if _prompt == Prompt.NONE:
		return
	var focus := buttons[_action] if _action != &"" else reset
	_action = &""
	_prompt = Prompt.NONE
	AsterSettings.binding_prompt = false
	set_process_input(false)
	_panel.hide()
	if is_visible_in_tree():
		(focus if not focus.disabled else buttons[&"forward"]).grab_focus()


func _check_visibility() -> void:
	if not is_visible_in_tree():
		cancel()


func _exit_tree() -> void:
	if _prompt != Prompt.NONE:
		AsterSettings.binding_prompt = false
