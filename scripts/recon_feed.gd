extends Control

const Config := preload("res://scripts/fleet_config.gd")
var recon: Node
var interference := ColorRect.new()
var thermal := ColorRect.new()
var _title: Label
var _signal: Label
var _operator: Label
var _hint: Label
var _controls := HBoxContainer.new()
var _optics: Button
var _list: Array[Button]
var _close: Button
var _details: Label
var _contact: Label
var _info: PanelContainer
var _zoom_in: Button
var _zoom_out: Button
var _reset: Button

func _bar(where: int, margin: float, bottom := false) -> PanelContainer:
	var box := PanelContainer.new()
	add_child(box)
	box.add_theme_stylebox_override(&"panel", AsterUI.box(Color("#101319d9"), Color("#697583a6"), 12))
	box.set_anchors_preset(where)
	box.offset_left = margin
	if bottom:
		box.grow_vertical = Control.GROW_DIRECTION_BEGIN
		box.offset_bottom = -margin
		box.offset_top = -margin
	else:
		box.offset_top = margin
	return box

func setup(system: Node) -> void:
	recon = system
	theme = AsterUI.THEME
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	var shader := ShaderMaterial.new()
	shader.shader = preload("res://assets/art/thermal_vision.gdshader")
	thermal.material = shader
	thermal.show_behind_parent = true
	thermal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(thermal)
	thermal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	thermal.hide()
	interference.mouse_filter = Control.MOUSE_FILTER_IGNORE
	interference.color = Color(.78,.62,.44,0.)
	add_child(interference)
	interference.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	interference.hide()
	var header := _bar(Control.PRESET_TOP_LEFT, 24)
	var line := AsterUI.column(header, 2)
	_title = AsterUI.label(line, "", 25, AsterUI.INK, &"UIHeading")
	_signal = AsterUI.label(line, "", 17, AsterUI.READY, &"UIValue")
	_operator = AsterUI.label(line, "", 17, AsterUI.MUTED)
	_info = _bar(Control.PRESET_TOP_RIGHT, 24)
	_info.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_info.offset_right = -24
	_info.offset_left = -24
	var body := AsterUI.column(_info, 6)
	_contact = AsterUI.label(body, "", 23, AsterUI.WARNING, &"UIHeading")
	_details = AsterUI.label(body, "", 18)
	_details.custom_minimum_size.x = 280
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var foot := AsterUI.column(_bar(Control.PRESET_BOTTOM_LEFT, 24, true), 8)
	foot.add_child(_controls)
	_controls.add_theme_constant_override(&"separation", 6)
	_list = AsterUI.tabs(_controls, ["01", "02", "03", "04", "05", "06"], recon.switch_to)
	_zoom_out = AsterUI.button(_controls, "−")
	_zoom_in = AsterUI.button(_controls, "+")
	_reset = AsterUI.button(_controls, "По центру")
	_optics = AsterUI.button(_controls, "Тепловизор")
	_close = AsterUI.button(_controls, "Закрыть")
	_zoom_out.pressed.connect(recon.zoom_by.bind(-1))
	_zoom_in.pressed.connect(recon.zoom_by.bind(1))
	_reset.pressed.connect(recon.center)
	_optics.pressed.connect(recon.toggle_thermal)
	_close.pressed.connect(recon.close)
	_hint = AsterUI.label(foot, "", 17, AsterUI.MUTED)

func update_status() -> void:
	var scout: bool = recon.scouting
	var player: AsterPlayer = recon.game.player
	_operator.text = "Оператор   %d/%d HP" % [ceili(player.hp), ceili(player.max_hp)]
	if not player.weather.label.is_empty():
		_operator.text += "   ·   " + player.weather.label
	_operator.add_theme_color_override(&"font_color", AsterUI.DANGER if player.damage_flash > 0 else AsterUI.MUTED)
	for i in _list.size():
		_list[i].visible = not scout
		_list[i].set_pressed_no_signal(recon.channel == i)
	for button in [_zoom_out, _zoom_in, _reset]:
		button.visible = scout
	_optics.text = "%s  %s" % ["Оптика" if recon.thermal else "Тепловизор", AsterSettings.binding_name(&"thermal")]
	_info.visible = scout and recon.contacts.last_position.is_finite()
	if _info.visible:
		_contact.text = recon.contacts.caption
		_details.text = recon.contacts.description()
	if scout:
		_title.text = "БПЛА    /    %s    ×%s" % ["ТЕПЛО" if recon.thermal else "ОПТИКА", AsterUI.amount(recon.zoom)]
		_signal.text = "%s   ·   запас %s" % [recon.flight.status(), AsterUI.timer(recon.flight.fuel)]
		_close.text = "К карте   Esc"
		_zoom_in.disabled = recon.zoom >= Config.MAX_ZOOM
		_zoom_out.disabled = recon.zoom <= Config.MIN_ZOOM
		_hint.text = "ЛКМ · Выбор цели     ПКМ · Обзор     Колесо · Зум"
	else:
		_title.text = "КП    /    %02d   %s" % [recon.channel + 1, Config.CHANNELS[recon.channel][0]]
		_signal.text = "Прямая трансляция   ·   " + ("Тепловизор" if recon.thermal else "Оптика")
		_close.text = "Закрыть   Esc"
		_hint.text = "%s   /   %s · Переключение камер" % [AsterSettings.binding_name(&"left"), AsterSettings.binding_name(&"right")]
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if not recon.scouting:
		return
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP: recon.zoom_by(1)
			MOUSE_BUTTON_WHEEL_DOWN: recon.zoom_by(-1)
			MOUSE_BUTTON_LEFT: recon.contacts.select(event.position)
			_: return
		accept_event()
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		recon.pan(event.relative)
		accept_event()

func _draw() -> void:
	if not recon.scouting:
		return
	for bug in recon.contacts.frames:
		if not recon.contacts.valid(bug):
			continue
		var rect: Rect2 = recon.contacts.frames[bug]
		var selected: bool = bug == recon.contacts.swarm_id if bug is int else bug == recon.contacts.subject
		var color := AsterUI.WARNING if selected else Color("#bcf3e8")
		for x: float in [-1, 1]:
			for y: float in [-1, 1]:
				var corner := rect.get_center() + rect.size * .5 * Vector2(x, y)
				var amount := clampf(minf(rect.size.x, rect.size.y) * .24, 3.0, 14.0)
				var path := PackedVector2Array([corner - Vector2(x * amount, 0), corner, corner - Vector2(0, y * amount)])
				draw_polyline(path, Color("#101619de"), 4.0)
				draw_polyline(path, color, 2.0)
