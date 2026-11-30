class_name AsterHUD
extends Control

const INK := Color("#f1f5f8")
const MUTED := Color("#aebdc9")
const DIM := Color("#121e2ad9")
const FRAME := Color("#536b81")
const ACTIVE := Color("#8cddff")
const AMBER := Color("#ffad64")
const DANGER := Color("#ff807d")
const NOTICE_TIME := 3.8
const NOTICE_FADE := 0.45

class Notice:
	var text: String
	var left := NOTICE_TIME

	func _init(content: String) -> void:
		text = content

var game: Node
var _damage_vignette: TextureRect
var _binocular_mask: ColorRect
var _fps: Label
var _phase: Label
var _weather: Label
var _score: Label
var _command_score: Label
var _tuning: AsterTuningPanel
var _objective: Label
var _health: Label
var _health_bar: ProgressBar
var _health_fill: StyleBoxFlat
var _respawns: Label
var _weapon: Label
var _rifle: Label
var _feed: VBoxContainer
var _work_line: Label
var _kill_line: Label
var _bonus_line: Label
var _event_lines: Array[Label] = []
var _events: Array[Notice] = []
var _work_left := 0.0
var _kill_left := 0.0
var _kill_group_left := 0.0
var _kill_count := 0
var _kill_reward := Vector2i.ZERO
var _bonus_left := 0.0
var _bonus_points := 0
var _bonus_kills := 0
var _reticle_gap := 13.0
var _context: Label
var _overlay: ColorRect
var _menu_title: Label
var _menu_detail: Label
var _menu_controls: Label
var _sensitivity: HSlider
var _sensitivity_caption: Label
var _view_distance: HSlider
var _view_distance_caption: Label
var _graphics_options: VBoxContainer
var _barrage_options: HBoxContainer
var _resume: Button
var _restart: Button
var _main_menu: Button
var _refresh := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_binocular_mask = ColorRect.new()
	var lens := ShaderMaterial.new()
	lens.shader = preload("res://assets/art/binoculars.gdshader")
	_binocular_mask.material = lens
	_binocular_mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_binocular_mask.hide()
	add_child(_binocular_mask)
	_binocular_mask.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fps = _label(self, "", 17, ACTIVE)
	_fps.position = Vector2(40, 33)
	_fps.hide()
	var phase := _card(Vector2(0.5, 0), Vector2(-264, 30), 528, AMBER)
	_phase = _label(phase, "", 25, INK)
	_objective = _label(phase, "", 17, MUTED)
	_phase.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_weather = _label(phase, "", 14, AMBER)
	_weather.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var score_panel := _card(Vector2(1, 0), Vector2(-255, 30), 219, AMBER)
	_label(score_panel, "БОЕВЫЕ ОЧКИ", 15, AMBER)
	_score = _label(score_panel, "", 28, INK)
	_label(score_panel, "КОМАНДНЫЕ ОЧКИ", 15, ACTIVE)
	_command_score = _label(score_panel, "", 28, INK)
	_build_operator_status()
	var hints := _card(Vector2(0.5, 1), Vector2(-300, -146), 600)
	_context = _label(hints, "", 20, INK)
	_context.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_context.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_feed()
	_make_overlay()
	_tuning = AsterTuningPanel.new()
	add_child(_tuning)
	_tuning.setup(game, self)
	_build_damage_vignette()
	_update()

func _build_operator_status() -> void:
	_respawns = _label(self, "", 18, INK)
	_respawns.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_respawns.offset_left = 36
	_respawns.offset_top = -64
	_outline(_respawns)

	var panel := _card(Vector2.ONE, Vector2(-284, -36), 248, ACTIVE)
	var frame := panel.get_parent() as Control
	frame.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var finish := frame.get_theme_stylebox(&"panel") as StyleBoxFlat
	finish.bg_color = Color("#14202bc4")
	_weapon = _label(panel, "", 15, ACTIVE)
	_weapon.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_rifle = _label(panel, "", 32, INK)
	_rifle.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var health_row := HBoxContainer.new()
	health_row.add_theme_constant_override(&"separation", 9)
	panel.add_child(health_row)
	_health_bar = ProgressBar.new()
	_health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size.y = 4
	_health_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_health_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_health_bar.add_theme_stylebox_override(&"background", _style(Color("#3d5262"), Color.TRANSPARENT, 0, 0))
	_health_fill = _style(ACTIVE, Color.TRANSPARENT, 0, 0)
	_health_bar.add_theme_stylebox_override(&"fill", _health_fill)
	health_row.add_child(_health_bar)
	_health = _label(health_row, "", 20, INK)
	_health.custom_minimum_size.x = 67
	_health.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

func _build_feed() -> void:
	_feed = VBoxContainer.new()
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_feed)
	_feed.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_feed.offset_left = -310
	_feed.offset_right = 310
	_feed.offset_top = 76
	_feed.offset_bottom = 76
	_feed.add_theme_constant_override(&"separation", 5)
	_work_line = _feed_label(23, ACTIVE)
	_kill_line = _feed_label(22, INK)
	_bonus_line = _feed_label(19, AMBER)
	for index in range(2):
		_event_lines.append(_feed_label(19, INK))

func _feed_label(font_size: int, color: Color) -> Label:
	var line := _label(_feed, "", font_size, color)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.hide()
	_outline(line)
	return line

func _outline(line: Label) -> void:
	line.add_theme_color_override(&"font_outline_color", Color("#0b131eee"))
	line.add_theme_constant_override(&"outline_size", 5)

func post_notice(content: String) -> void:
	_events.push_front(Notice.new(content))
	if _events.size() > _event_lines.size():
		_events.pop_back()

func report_kill(reward: Vector2i, bonus: int) -> void:
	if _kill_group_left <= 0.0:
		_kill_count = 0
		_kill_reward = Vector2i.ZERO
		_kill_group_left = 1.4
	_kill_count += 1
	_kill_reward += reward
	var entry := "ЖУК УНИЧТОЖЕН" if _kill_count == 1 else "УНИЧТОЖЕНО ×%d" % _kill_count
	_kill_line.text = "%s    +%d БО · +%d КО" % [entry, _kill_reward.x, _kill_reward.y]
	_kill_left = 2.25
	if bonus > 0:
		if _bonus_left < 2.1:
			_bonus_points = 0
			_bonus_kills = 0
		_bonus_points += bonus
		_bonus_kills += game.balance.kill_bonus_interval
		_bonus_line.text = "БОНУС ЗА %d УБИЙСТВ    +%d БО" % [_bonus_kills, _bonus_points]
		_bonus_left = 2.6

func show_work(building: bool, progress: float, area: bool) -> void:
	var percent := 100 if progress >= 1.0 else clampi(floori(progress * 100.0), 1, 99)
	var action := "СТРОИТЕЛЬСТВО" if building else ("ПЛОЩАДНОЙ РЕМОНТ" if area else "РЕМОНТ")
	_work_line.text = "%s  %d%%" % [action, percent]
	_work_left = 0.68 if percent == 100 else 0.17

func _update_feed(delta: float) -> void:
	_feed.visible = not (game.paused or game.lost or game.tuning_open) and game.player.alive
	if game.paused:
		return
	_kill_group_left -= delta
	_kill_left -= delta
	_bonus_left -= delta
	_work_left -= delta
	_show_timed_line(_kill_line, _kill_left)
	_show_timed_line(_bonus_line, _bonus_left)
	_show_timed_line(_work_line, _work_left, 0.12)
	for index in range(_events.size() - 1, -1, -1):
		_events[index].left -= delta
		if _events[index].left <= 0.0:
			_events.remove_at(index)
	for index in range(_event_lines.size()):
		var line := _event_lines[index]
		if index < _events.size():
			line.text = _events[index].text
			_show_timed_line(line, _events[index].left)
		else:
			line.hide()

func _show_timed_line(line: Label, remaining: float, fade := NOTICE_FADE) -> void:
	line.visible = remaining > 0.0
	if line.visible:
		line.modulate.a = minf(remaining / fade, 1.0)

func _build_damage_vignette() -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.44, 0.73, 1.0])
	gradient.colors = PackedColorArray([Color(0.83, 0.025, 0.015, 0.02), Color(0.84, 0.025, 0.015, 0.0), Color(0.84, 0.025, 0.015, 0.20), Color(0.70, 0.01, 0.005, 0.79)])
	var glow := GradientTexture2D.new()
	glow.gradient = gradient
	glow.width = 128
	glow.height = 128
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(1.0, 0.5)
	_damage_vignette = TextureRect.new()
	_damage_vignette.texture = glow
	_damage_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_damage_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_damage_vignette)
	_damage_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_damage_vignette.hide()

func _card(anchor: Vector2, offset: Vector2, min_width: float, accent: Color = Color.TRANSPARENT) -> VBoxContainer:
	var box := PanelContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	box.anchor_left = anchor.x
	box.anchor_top = anchor.y
	box.anchor_right = anchor.x
	box.anchor_bottom = anchor.y
	box.offset_left = offset.x
	box.offset_top = offset.y
	box.offset_right = offset.x + min_width
	box.offset_bottom = offset.y
	var trim := FRAME if accent == Color.TRANSPARENT else accent
	var style := _style(DIM, trim, 0, 0, 19)
	style.border_width_left = 3 if accent != Color.TRANSPARENT else 0
	style.border_width_bottom = 1
	box.add_theme_stylebox_override(&"panel", style)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 4)
	box.add_child(column)
	return column

func _style(background: Color, border: Color, width: int, radius: int, padding: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = padding
	style.content_margin_right = padding
	style.content_margin_top = padding * 0.69
	style.content_margin_bottom = padding * 0.69
	return style

func _label(parent: Control, text: String, font_size: int, color: Color) -> Label:
	var line := Label.new()
	line.text = text
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_font_size_override(&"font_size", font_size)
	line.add_theme_color_override(&"font_color", color)
	parent.add_child(line)
	return line

func _make_overlay() -> void:
	_overlay = ColorRect.new()
	_overlay.color = Color("#0b1523d9")
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 650
	panel.add_theme_stylebox_override(&"panel", _style(Color("#172333"), FRAME, 1, 0, 36))
	center.add_child(panel)
	var options := VBoxContainer.new()
	options.add_theme_constant_override(&"separation", 18)
	panel.add_child(options)
	_label(options, "АСТЕР  /  ФОРПОСТ", 17, ACTIVE)
	_menu_title = _label(options, "", 51, INK)
	_menu_detail = _label(options, "", 24, AMBER)
	_menu_controls = _label(options, "WASD · Движение     Пробел · Прыжок\nCtrl · Присесть     Shift · Спринт вперёд\nМышь · Обзор     ПКМ · Прицеливание автоматом\nЛКМ · Стрельба или ремонт     E · Взаимодействие     Удерж. E · Обслуживание\n1 / 2 · Смена инструмента     5 · Бинокль (ЛКМ · зум)     R · Перезарядка\nL · Фонарик     F3 · Частота кадров     F11 · Полный экран", 21, MUTED)
	_sensitivity_caption = _label(options, "Чувствительность мыши", 20, MUTED)
	_sensitivity = HSlider.new()
	_sensitivity.min_value = 0.0006
	_sensitivity.max_value = 0.008
	_sensitivity.step = 0.00005
	_sensitivity.value = game.player.sensitivity
	_sensitivity.value_changed.connect(_change_sensitivity)
	options.add_child(_sensitivity)
	_view_distance_caption = _label(options, "Дальность прорисовки   ·   %d м" % AsterSettings.view_distance, 20, MUTED)
	_view_distance = HSlider.new()
	_view_distance.min_value = AsterSettings.MIN_VIEW_DISTANCE
	_view_distance.max_value = AsterSettings.MAX_VIEW_DISTANCE
	_view_distance.step = AsterSettings.VIEW_DISTANCE_STEP
	_view_distance.value = AsterSettings.view_distance
	_view_distance.value_changed.connect(_change_view_distance)
	_view_distance.drag_ended.connect(func(changed: bool) -> void:
		if changed:
			AsterSettings.save()
	)
	options.add_child(_view_distance)
	_graphics_options = AsterSettings.graphics_controls(options, game.apply_graphics)
	_barrage_options = AsterSettings.barrage_controls(options)
	_resume = _button(options, "Продолжить")
	_resume.pressed.connect(func() -> void: game.set_paused(false))
	_restart = _button(options, "Начать заново")
	_restart.pressed.connect(func() -> void: game.restart())
	_main_menu = _button(options, "Главное меню")
	_main_menu.pressed.connect(func() -> void: game.return_to_main_menu())
	_overlay.hide()

func _change_sensitivity(value: float) -> void:
	game.player.sensitivity = value
	AsterSettings.sensitivity = value
	_sensitivity_caption.text = "Чувствительность мыши   ·   %d%%" % roundi(value / 0.00255 * 100.0)

func _change_view_distance(value: float) -> void:
	AsterSettings.view_distance = roundi(value)
	game.apply_view_distance()
	_view_distance_caption.text = "Дальность прорисовки   ·   %d м" % AsterSettings.view_distance

func _button(parent: Control, text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 54
	button.add_theme_font_size_override(&"font_size", 22)
	button.add_theme_color_override(&"font_color", INK)
	button.add_theme_stylebox_override(&"normal", _style(Color("#293d52"), FRAME, 1, 0, 13))
	button.add_theme_stylebox_override(&"hover", _style(Color("#36556e"), AMBER, 2, 0, 13))
	button.add_theme_stylebox_override(&"pressed", _style(Color("#1d3147"), AMBER, 2, 0, 13))
	parent.add_child(button)
	return button

func show_tuning(value: bool) -> void:
	if value:
		_tuning.show_menu()
	else:
		_tuning.hide()

func show_pause(value: bool) -> void:
	_overlay.visible = value
	if value:
		_menu_title.text = "Пауза"
		_menu_detail.text = "Esc · Вернуться к обороне"
		_menu_controls.show()
		_sensitivity.show()
		_sensitivity_caption.show()
		_view_distance.show()
		_view_distance_caption.show()
		_graphics_options.show()
		_barrage_options.show()
		_resume.show()
		_restart.hide()
		_resume.grab_focus()

func show_loss() -> void:
	_overlay.show()
	_menu_title.text = "Форпост потерян"
	_menu_detail.text = "%s\nОборона: %s  ·  Уничтожено: %d" % [game.loss_reason, _time_label(game.assault.elapsed), game.kills]
	_menu_controls.hide()
	_sensitivity.hide()
	_sensitivity_caption.hide()
	_view_distance.hide()
	_view_distance_caption.hide()
	_graphics_options.hide()
	_barrage_options.hide()
	_resume.hide()
	_restart.show()
	_restart.grab_focus()

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE:
			if game.lost:
				return
			if game.tuning_open:
				game.set_tuning(false)
			else:
				game.set_paused(not game.paused)
		KEY_F3:
			_fps.visible = not _fps.visible
		KEY_F11:
			var window := get_window()
			var is_fullscreen := window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
			AsterSettings.fullscreen = not is_fullscreen
			AsterSettings.apply_display(window)
			AsterSettings.save()
		_:
			return
	get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	_update_feed(delta)
	var strength: float = game.player.damage_flash
	_damage_vignette.visible = strength > 0.0 and not game.lost and not game.paused
	_damage_vignette.modulate.a = strength
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = 0.06
		_update()
	var player: AsterPlayer = game.player
	_binocular_mask.visible = player.alive and player.tool == AsterPlayer.BINOCULAR_SLOT and not (game.paused or game.lost or game.tuning_open)
	_reticle_gap = lerpf(_reticle_gap, player.reticle_gap(), 1.0 - exp(-22.0 * delta))
	queue_redraw()

func _update() -> void:
	var player: AsterPlayer = game.player
	var assault: AsterAssault = game.assault
	if _fps.visible:
		_fps.text = "%d FPS" % Engine.get_frames_per_second()
	_phase.text = "%s   /   %s" % ["ПОРАЖЕНИЕ" if game.lost else "ОСАДА", _time_label(assault.elapsed)]
	_phase.add_theme_color_override(&"font_color", AMBER if assault.pressure() >= 0.7 else INK)
	_objective.text = "Уничтожено: %d   ·   На поле: %d/%d" % [game.kills, assault.enemies.size(), assault.active_cap()]
	var daylight: AsterDaylight = game.daylight
	_weather.text = "ПЕСЧАНАЯ БУРЯ" if daylight.storm_strength > 0.01 else ("НОЧЬ" if daylight.dark else "ДЕНЬ")
	_weather.add_theme_color_override(&"font_color", AMBER if daylight.storm_strength > 0.01 else MUTED)
	_score.text = str(game.combat_points)
	_command_score.text = str(game.command_points)
	_health.text = "+ %d" % ceili(player.hp)
	_health_bar.max_value = player.max_hp
	_health_bar.value = player.hp
	var low_health := player.hp <= player.max_hp * 0.30
	_health.add_theme_color_override(&"font_color", DANGER if low_health else INK)
	_health_fill.bg_color = DANGER if low_health else ACTIVE
	_respawns.text = "ВОЗРОЖДЕНИЯ  ×%d" % game.points
	match player.tool:
		1: _weapon.text = "01  /  АВТОМАТ"
		2: _weapon.text = "02  /  РЕМКОМПЛЕКТ"
		AsterPlayer.BINOCULAR_SLOT: _weapon.text = "05  /  БИНОКЛЬ  ×%d" % player.binocular_magnification()
	_rifle.visible = player.tool == 1
	_rifle.text = "%02d   /   %03d" % [player.magazine, player.reserve]
	if player.reload_left > 0.0:
		_weapon.text = "ПЕРЕЗАРЯДКА   ·   %.1f С" % player.reload_left
	_rifle.add_theme_color_override(&"font_color", AMBER if player.magazine <= 6 else INK)
	_context.text = _local_context(player)
	_context.get_parent().get_parent().visible = not _context.text.is_empty()

func _time_label(seconds: float) -> String:
	var whole := floori(seconds)
	return "%02d:%02d" % [floori(whole / 60.0), whole % 60]

func _local_context(player: AsterPlayer) -> String:
	if game.lost or game.tuning_open:
		return ""
	if not player.alive:
		return "Возрождение через %.1f с" % game.respawn_left
	if _work_left > 0.0:
		return ""
	var interaction := player.interaction
	if interaction.access_left > 0.0:
		return "Подключение к системе"
	var target := interaction.aimed
	if player.tool == 2 and player.repair_tuning.upgrade_level(AsterRepairTuning.Path.AREA) > 0 and AsterEngineering.area_anchor(target) != null:
		return "ЛКМ · Площадной ремонт"
	if player.tool == 2 and (target is AsterStructure or target is AsterTurret or target is AsterEngineer):
		return "ЛКМ · Ремонт"
	return interaction.action_hint()

func _draw() -> void:
	if not is_instance_valid(game) or game.lost or game.paused or game.tuning_open:
		return
	var player: AsterPlayer = game.player
	if not player.alive:
		return
	var middle := size * 0.5
	if player.tool == AsterPlayer.BINOCULAR_SLOT:
		_draw_binocular_reticle(middle)
		return
	var tone := ACTIVE if player.tool == 2 else INK
	if player.hit_flash > 0.0:
		for direction: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
			draw_line(middle + direction * 6, middle + direction * 12, MUTED if player.hit_armored else AMBER, 2.1, true)
	elif player.aim_amount < 0.92:
		var fade := 0.93 * (1.0 - smoothstep(0.1, 0.92, player.aim_amount))
		var gap := lerpf(_reticle_gap, 4.0, player.aim_amount)
		for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var length := 9.0 if direction.x != 0.0 else 7.0
			draw_line(middle + direction * gap, middle + direction * (gap + length), Color(0.05, 0.09, 0.13, fade * 0.88), 3.9, true)
			draw_line(middle + direction * gap, middle + direction * (gap + length), Color(tone, fade), 1.95, true)
	if player.tool == 2 or player.aim_amount > 0.85:
		draw_circle(middle, 1.45, AMBER if player.aim_amount > 0.85 else tone)

func _draw_binocular_reticle(middle: Vector2) -> void:
	var ink := Color(ACTIVE, 0.73)
	for side: float in [-1.0, 1.0]:
		var axis := Vector2.RIGHT * side
		draw_line(middle + axis * 8.0, middle + axis * 93.0, ink, 1.0, true)
		for index in range(1, 8):
			var notch := middle + axis * (12.0 * index)
			var height := 6.0 if index % 3 == 0 else 3.0
			draw_line(notch + Vector2.UP * height, notch + Vector2.DOWN * height, ink, 1.0, true)
	draw_line(middle + Vector2.UP * 26.0, middle + Vector2.UP * 8.0, ink, 1.0, true)
	draw_line(middle + Vector2.DOWN * 8.0, middle + Vector2.DOWN * 32.0, ink, 1.0, true)
	draw_circle(middle, 1.4, ink, true, -1.0, true)
