class_name AsterHUD
extends Control

const INK := AsterUI.INK
const MUTED := AsterUI.MUTED
const FRAME := AsterUI.FRAME
const ACTIVE := AsterUI.INK
const AMBER := AsterUI.WARNING
const DANGER := AsterUI.DANGER
const Catalog = preload("res://scripts/weapon_tuning.gd")
const Kind = Catalog.Kind
const Products := Catalog.Products
const Operator := preload("res://scripts/operator_config.gd")
const Corners := preload("res://scripts/visor_corners.gd")
const KillRow := Corners.KillRow
const Instrument := preload("res://scripts/visor_instrument.gd")
const SECONDARY := Color("#cbd3da")
const BREATH := Color("#9bd6e1")
const NOTICE_TIME := 3.8
const NOTICE_FADE := 0.45
const KILL_FEED_LIMIT := 5
const WOUND_THRESHOLD := 0.40
const BUG_NAMES := ["Потрошитель", "Шершень", "Бастион", "Катапульта", "Смертник",
	"Хватун", "Таран", "Игломёт", "Крушитель", "Жнец", "Звездобой",
	"Громокрыл"]

class Visor extends Control:
	var lens := ShaderMaterial.new()
	var phase := 0.
	var exertion := 0.
	var soiled := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		lens.shader = preload("res://scripts/visor.gdshader")
		var noise := FastNoiseLite.new()
		noise.seed = 734
		noise.frequency = .087
		noise.fractal_octaves = 4
		var patina := NoiseTexture2D.new()
		patina.width = 512
		patina.height = 512
		patina.seamless = true
		patina.noise = noise
		lens.set_shader_parameter(&"patina", patina)
		material = lens

	func update_fit(player: AsterPlayer, sun: float, _delta: float) -> void:
		exertion = player.effort.breath
		phase = player.effort.phase
		var breath := smoothstep(-.4, .94, sin(phase))
		var stride := minf(1., AsterArt.horizontal(player.velocity).length() / 8.)
		var shift := stride * Vector2(.0028 * sin(player._walk_phase), .002 * cos(2. * player._walk_phase))
		shift.y += .0014 * sin(phase)
		shift *= 1. - player.aim_amount
		var surface = player.weather
		var active: bool = surface.deposits != Vector3.ZERO or surface.residual != Vector3.ZERO or surface.condensation > .01
		if not active and soiled:
			lens.set_shader_parameter(&"deposits", Vector3.ZERO)
			lens.set_shader_parameter(&"residual", Vector3.ZERO)
			lens.set_shader_parameter(&"has_stroke", false)
		if active != soiled:
			soiled = active
			queue_redraw()
		if active:
			lens.set_shader_parameter(&"deposits", surface.deposits)
			lens.set_shader_parameter(&"residual", surface.residual)
			var swept: ImageTexture = surface.stroke.sample_map()
			lens.set_shader_parameter(&"has_stroke", swept != null)
			if swept:
				lens.set_shader_parameter(&"contact_map", swept)
				lens.set_shader_parameter(&"overflow_load", surface.stroke.overflow)
				lens.set_shader_parameter(&"stroke_clock", surface.stroke.time)
				lens.set_shader_parameter(&"stroke_fade", surface.stroke.FADE)
		lens.set_shader_parameter(&"moisture", surface.condensation)
		var wet := breath * (.36 + .42 * exertion) * (1. - .75 * player.aim_amount)
		lens.set_shader_parameter(&"motion", Vector4(shift.x, shift.y, wet, .48 + .50 * sun))

	func _draw() -> void:
		lens.set_shader_parameter(&"canvas_size", size)
		if soiled:
			draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE)
			return
		var rim := size.y * .34
		var side := size.y * .20
		draw_rect(Rect2(0, 0, size.x, rim), Color.WHITE)
		draw_rect(Rect2(0, size.y - rim, size.x, rim), Color.WHITE)
		draw_rect(Rect2(0, rim, side, size.y - 2. * rim), Color.WHITE)
		draw_rect(Rect2(size.x - side, rim, side, size.y - 2. * rim), Color.WHITE)

class Notice:
	var text: String
	var left := NOTICE_TIME

	func _init(content: String) -> void:
		text = content

var game: Node
var _visor := Visor.new()
var _readings: Dictionary[Label, int] = {}
var _damage_vignette: TextureRect
var _wound_phase := 0.0
var _wound_strength := 0.0
var _exposure := PanelContainer.new()
var _weather: Label
var _masks := Control.new()
var _compact_scene := BackBufferCopy.new()
var _thermal_view := ColorRect.new()
var _optic := ColorRect.new()
var _scope := ShaderMaterial.new()
var _reflex := ShaderMaterial.new()
var _compact := ShaderMaterial.new()
var _thermal_target := ShaderMaterial.new()
var _thermal_signatures := false
var _binocular_mask: ColorRect
var _fps: Label
var _score: Label
var _tuning: AsterTuningPanel
var _command_panel: AsterCommandPanel
var _rack := preload("res://scripts/rack_panel.gd").new()
var _points := Corners.Balance.new()
var _layout: Dictionary[Control, Rect2] = {}
var _vitals_panel := Instrument.new(false)
var _ammo_panel := Instrument.new(true)
var _heart: TextureRect
var _condition: Label
var _numbers: HBoxContainer
var _reserve: Label
var _rest: Label
var _ammo_bar: ProgressBar
var _reload_bar: ProgressBar
var _ammo_fill: StyleBoxFlat
var _breath_fill: StyleBoxFlat
var _hint_box := PanelContainer.new()
var _pouches: Label
var _figure := preload("res://scripts/visor_pose.gd").new()
var _health: Label
var _health_bar: ProgressBar
var _stamina: ProgressBar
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
var _kill_reward := 0
var _bonus_left := 0.0
var _bonus_points := 0
var _bonus_kills := 0
var _kill_feed: VBoxContainer
var _feed_order_dirty := false
var _kill_rows: Array[KillRow] = []
var _reticle_gap := 13.0
var _context: Label
var _overlay: ColorRect
var _menu_title: Label
var _menu_detail: Label
var _codex: Control
var _codex_button: Button
var _pause_card: PanelContainer
var _settings: AsterSettingsPanel
var _confirm: ConfirmationDialog
var _last_frame_usec := 0
var _frame_ms := 0.0
var _resume: Button
var _options: Button
var _restart: Button
var _main_menu: Button
var _refresh := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Keep every screen effect behind the hit marker and instruments.
	# Child order here is also the compositing order within the masks.
	_masks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_masks.show_behind_parent = true
	add_child(_masks)
	_masks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_thermal_target.shader = preload("res://assets/art/thermal_target.gdshader")
	var thermal := ShaderMaterial.new()
	thermal.shader = preload("res://assets/art/thermal_vision.gdshader")
	_thermal_view.material = thermal
	_thermal_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_thermal_view.hide()
	_masks.add_child(_thermal_view)
	_thermal_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_visor.hide()
	_masks.add_child(_visor)
	# The M-75 samples the screen for peripheral blur. Refresh the
	# screen texture after grading or thermal imaging and the visor.
	_compact_scene.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	_compact_scene.hide()
	_masks.add_child(_compact_scene)
	_scope.shader = preload("res://scripts/sniper_optic.gdshader")
	_reflex.shader = preload("res://scripts/reflex.gdshader")
	_reflex.set_shader_parameter("housing",preload("res://assets/optics/reflex.png"))
	_compact.shader = preload("res://scripts/rest_optic.gdshader")
	_compact.set_shader_parameter("housing",preload("res://assets/optics/compact.png"))
	_optic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_optic.hide()
	_masks.add_child(_optic)
	_optic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_binocular_mask = ColorRect.new()
	var lens := ShaderMaterial.new()
	lens.shader = preload("res://assets/art/binoculars.gdshader")
	_binocular_mask.material = lens
	_binocular_mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_binocular_mask.hide()
	_masks.add_child(_binocular_mask)
	_binocular_mask.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_binocular_mask.visibility_changed.connect(_sync_eyepiece)
	_build_damage_vignette()
	_fps = _label(self, "", 17, ACTIVE)
	_fps.z_index = 1
	_fps.add_theme_color_override(&"font_shadow_color", Color("#101010"))
	_fps.add_theme_constant_override(&"shadow_offset_x", 1)
	_fps.add_theme_constant_override(&"shadow_offset_y", 2)
	_fps.hide()
	add_child(_points)
	_score = _points.amount
	_build_kill_feed()
	_build_operator_status()
	_build_hint()
	resized.connect(_size_readings)
	_size_readings()
	_build_feed()
	_make_overlay()
	_tuning = AsterTuningPanel.new()
	add_child(_tuning)
	_tuning.setup(game)
	_tuning.codex_button.pressed.connect(_open_codex.bind(true))
	_command_panel = AsterCommandPanel.new()
	add_child(_command_panel)
	_command_panel.setup(game)
	add_child(_rack)
	_rack.setup(game)
	_update()

func _build_kill_feed() -> void:
	_kill_feed = VBoxContainer.new()
	_kill_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_kill_feed)
	_kill_feed.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	for index in range(KILL_FEED_LIMIT):
		var row := KillRow.new()
		_kill_feed.add_child(row)
		row.hide()
		_kill_rows.append(row)
	_kill_feed.hide()

func _size_readings() -> void:
	# Scale the edge gap with the instruments, independent of aspect ratio.
	var factor := clampf(size.y / 1080., 1., 4. / 3.)
	var margin := roundf(18 * factor)
	for label: Label in _readings:
		label.add_theme_font_size_override(&"font_size", roundi(_readings[label] * factor))
	_points.position = Vector2(margin, margin)
	_points.fit(factor)
	_fps.position = Vector2(margin, margin + roundf(64 * factor))
	_kill_feed.add_theme_constant_override(&"separation",roundi(3 * factor))
	# Keep the arrows aligned regardless of source, target or order of recent kills.
	var width := 0.
	var font := AsterUI.font(&"UIHeading")
	for species: String in BUG_NAMES:
		width = maxf(width,font.get_string_size(species,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(17 * factor)).x)
	for row in _kill_rows:
		row.fit(factor,ceilf(width))
	_kill_feed.offset_right = -margin
	_kill_feed.offset_left = -margin - roundf(480 * factor)
	_kill_feed.offset_top = margin
	_kill_feed.offset_bottom = margin
	var area := (Instrument.EXTENT * factor).round()
	_vitals_panel.size = area
	_ammo_panel.size = area
	_vitals_panel.position = Vector2(margin, size.y - margin - area.y)
	_ammo_panel.position = size - Vector2.ONE * margin - area
	# A container can still report the previous, larger font metrics on a downsize.
	_fit_instruments(factor)
	_fit_instruments.call_deferred(factor)

func _fit_instruments(factor: float) -> void:
	for part: Control in _layout:
		var bounds := _layout[part]
		part.position = (bounds.position * factor).round()
		part.size = (bounds.size * factor).round()
	_update_weapon_label()
	_size_hint()

func _reading(parent: Control, content: String, points: int, color := INK) -> Label:
	var label := _label(parent, content, points, color)
	_readings[label] = points
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.theme_type_variation = &"UIValue" if points >= 25 else &"UIHeading"
	label.add_theme_color_override(&"font_shadow_color", Color("#07090b99"))
	label.add_theme_constant_override(&"shadow_offset_y", 1)
	return label

func _place(part: Control, bounds: Rect2) -> void:
	_layout[part] = bounds
	part.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _gauge(parent: Control, bounds: Rect2, tint: Color) -> ProgressBar:
	var gauge := ProgressBar.new()
	gauge.show_percentage = false
	gauge.step = 0.
	gauge.add_theme_stylebox_override(&"background", _style(Color("#65727d88"), Color.TRANSPARENT, 0, 0))
	gauge.add_theme_stylebox_override(&"fill", _style(tint, Color.TRANSPARENT, 0, 0))
	parent.add_child(gauge)
	_place(gauge,bounds)
	return gauge

func _build_operator_status() -> void:
	add_child(_vitals_panel)
	add_child(_ammo_panel)
	_vitals_panel.add_child(_figure)
	_place(_figure,Rect2(7,9,66,66))
	_heart = AsterUI.picture(_vitals_panel,Vector2.ZERO,preload("res://assets/ui/icons/heart.svg"))
	_place(_heart,Rect2(95,18,24,24))
	_health = _reading(_vitals_panel,"",36)
	_place(_health,Rect2(128,5,84,45))
	_health_bar = _gauge(_vitals_panel,Rect2(95,53,196,8),INK)
	_health_fill = _health_bar.get_theme_stylebox(&"fill")
	_stamina = _gauge(_vitals_panel,Rect2(95,68,196,4),BREATH)
	_breath_fill = _stamina.get_theme_stylebox(&"fill")
	_condition = _reading(_vitals_panel,"",15)
	_condition.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_place(_condition,Rect2(196,16,95,28))
	_respawns = _reading(_vitals_panel,"",17,SECONDARY)
	_place(_respawns,Rect2(17,87,274,29))
	_vitals_panel.add_child(_exposure)
	_exposure.add_theme_stylebox_override(&"panel", _style(Color("#0c1116dc"),Color.TRANSPARENT,0,0,8))
	_place(_exposure,Rect2(0,-44,0,38))
	_weather = _reading(_exposure,"",19)
	_exposure.hide()

	_weapon = _reading(_ammo_panel,"",18)
	_weapon.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_numbers = HBoxContainer.new()
	_numbers.alignment = BoxContainer.ALIGNMENT_END
	_numbers.add_theme_constant_override(&"separation",10)
	_ammo_panel.add_child(_numbers)
	_place(_numbers,Rect2(70,23,221,46))
	_rifle = _reading(_numbers,"",36)
	_reading(_numbers,"/",23,Color("#9da9b3"))
	_reserve = _reading(_numbers,"",24,SECONDARY)
	_ammo_bar = _gauge(_ammo_panel,Rect2(17,71,274,5),INK)
	_ammo_bar.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	_ammo_fill = _ammo_bar.get_theme_stylebox(&"fill")
	_reload_bar = _gauge(_ammo_panel,Rect2(17,71,274,5),AMBER)
	_reload_bar.max_value = 1.
	_pouches = _reading(_ammo_panel,"",17,SECONDARY)
	_pouches.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_place(_pouches,Rect2(17,87,274,29))
	_rest = _reading(_ammo_panel,"",18)
	_rest.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_place(_rest,Rect2(0,-37,308,30))
	_outline(_rest)
	_rest.hide()

func _update_weapon_label() -> void:
	var factor := clampf(size.y / 1080., 1., 4. / 3.)
	var armed := _numbers.visible
	var points := roundi((18 if armed else 25) * factor)
	var width := roundf(274 * factor)
	var font := _weapon.get_theme_font(&"font")
	# Allow long, rebound key names without pushing the counter or the panel.
	var measured := font.get_string_size(_weapon.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	if measured > width:
		points = maxi(14, floori(points * width / measured))
	if points != _weapon.get_theme_font_size(&"font_size"):
		_weapon.add_theme_font_size_override(&"font_size",points)
	_weapon.size = Vector2(width,roundf((24 if armed else 79) * factor))
	_weapon.position = (Vector2(17,5 if armed else 3) * factor).round()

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
	line.add_theme_color_override(&"font_outline_color", Color("#101010ee"))
	line.add_theme_constant_override(&"outline_size", 5)

func post_notice(content: String) -> void:
	_events.push_front(Notice.new(content))
	if _events.size() > _event_lines.size():
		_events.pop_back()

func report_kill(reward: int, bonus: int, kind: AsterBug.Kind, source: Node3D) -> void:
	var killer := "Среда"
	if source is AsterPlayer:
		killer = "Игрок"
		_report_player_kill(reward)
	elif source is AsterTurret:
		killer = Products.battery(source.tuning.type, source.site.ordinal)
	elif source is AsterDreadnought:
		killer = Products.battery(AsterTurretTuning.Type.DREADNOUGHT, source.ordinal)
	elif source == game.support:
		killer = "Минное поле"
	elif source is AsterOrbitalStrike:
		killer = "Флотилия"
	var row: KillRow = _kill_rows.pop_back()
	row.show_kill(killer,BUG_NAMES[kind],source is AsterPlayer,NOTICE_TIME)
	_kill_rows.push_front(row)
	_feed_order_dirty = true
	_kill_feed.show()
	if bonus > 0:
		if _bonus_left < 2.1:
			_bonus_points = 0
			_bonus_kills = 0
		_bonus_points += bonus
		_bonus_kills += game.balance.kill_bonus_interval
		_bonus_line.text = "БОНУС ЗА %d УБИЙСТВ    +%d" % [_bonus_kills, _bonus_points]
		_bonus_left = 2.6

func _report_player_kill(reward: int) -> void:
	if _kill_group_left <= 0.0:
		_kill_count = 0
		_kill_reward = 0
		_kill_group_left = 1.4
	_kill_count += 1
	_kill_reward += reward
	var entry := "ЖУК УНИЧТОЖЕН" if _kill_count == 1 else "УНИЧТОЖЕНО ×%d" % _kill_count
	_kill_line.text = "%s    +%d" % [entry, _kill_reward]
	_kill_left = 2.25

func show_work(progress: float, area: bool, clearing := false) -> void:
	var percent := 100 if progress >= 1.0 else clampi(floori(progress * 100.0), 1, 99)
	var action := "УСТРАНЕНИЕ КЛИНА" if clearing else ("ПЛОЩАДНОЙ РЕМОНТ" if area else "РЕМОНТ")
	_work_line.text = "%s  %d%%" % [action, percent]
	_work_left = 0.68 if percent == 100 else 0.17

func _update_feed(delta: float) -> void:
	_feed.visible = not (game.paused or game.lost or game.tuning_open) and game.player.alive
	if game.paused:
		return
	# A salvo may replace the whole list many times in one physics step.
	# Finalize only the five surviving entries before updating their fade.
	if _feed_order_dirty:
		for i in _kill_rows.size():
			var entry := _kill_rows[i]
			if entry.get_index() != i:
				_kill_feed.move_child(entry, i)
			entry.publish()
		_feed_order_dirty = false
	var has_kill := false
	for row in _kill_rows:
		row.left = maxf(0.0, row.left - delta)
		row.visible = row.left > 0.0
		if row.visible:
			has_kill = true
			row.modulate.a = minf(row.left / NOTICE_FADE, 1.0) * (1. - .065 * row.get_index())
	_kill_feed.visible = has_kill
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

# Share the impact vignette so hits and the heartbeat never stack two full-screen washes.
func _update_damage(delta: float) -> void:
	var player: AsterPlayer = game.player
	if game.lost or not player.alive:
		_wound_strength = 0.0
		_wound_phase = 0.0
		_damage_vignette.hide()
		return
	if game.paused:
		_damage_vignette.hide()
		return
	var fraction := player.hp / maxf(player.max_hp, 1.0)
	var wound := clampf(1.0 - fraction / WOUND_THRESHOLD, 0.0, 1.0)
	_wound_strength = move_toward(_wound_strength, wound, delta * 3.5)
	var strength := player.damage_flash
	if _wound_strength > 0.0:
		var rate := lerpf(0.82, 1.62, _wound_strength)
		_wound_phase = fposmod(_wound_phase + rate * delta, 1.0)
		# A strong contraction and a much softer afterbeat, both smooth across phase zero.
		var beat := pow(0.5 + 0.5 * cos(TAU * _wound_phase), 5.0)
		beat += 0.35 * pow(0.5 + 0.5 * cos(TAU * (_wound_phase - 0.30)), 9.0)
		var pulse := _wound_strength * (0.25 + 0.70 * beat)
		strength += (1.0 - strength) * pulse
	else:
		_wound_phase = 0.0
	_damage_vignette.visible = strength > 0.0
	# Keep health and ammo legible. A fresh hit still warns an operator shopping at a terminal.
	_damage_vignette.z_index = 1 if game.tuning_open and player.damage_flash > 0.0 else 0
	_damage_vignette.modulate.a = strength

func _build_hint() -> void:
	_hint_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint_box)
	_hint_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var style := _style(Color("#0c1116dc"),AMBER,0,0,15)
	style.border_width_left = 3
	_hint_box.add_theme_stylebox_override(&"panel", style)
	_context = _reading(_hint_box, "", 19)
	_context.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_context.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_box.hide()

func _size_hint() -> void:
	var font := _context.get_theme_font(&"font")
	var width := font.get_string_size(_context.text,HORIZONTAL_ALIGNMENT_LEFT,-1,_context.get_theme_font_size(&"font_size")).x
	var half := ceilf(minf(width + 36.,size.x * .42) * .5)
	_hint_box.offset_left = -half
	_hint_box.offset_right = half
	_hint_box.offset_top = -roundf(size.y * .085)
	_hint_box.offset_bottom = _hint_box.offset_top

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
	if font_size >= 25:
		line.theme_type_variation = &"UIValue"
	line.add_theme_color_override(&"font_color", color)
	parent.add_child(line)
	return line

func _make_overlay() -> void:
	_overlay = ColorRect.new()
	_overlay.color = AsterUI.WASH
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_card = PanelContainer.new()
	_pause_card.custom_minimum_size = Vector2(525, 427)
	_pause_card.add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.BACKGROUND, FRAME, 31))
	center.add_child(_pause_card)
	var body := AsterUI.column(_pause_card, 12)
	_menu_title = AsterUI.label(body, "Пауза", 47, INK, &"UIHeading")
	_menu_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu_detail = AsterUI.label(body, "", 19, MUTED)
	_menu_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_resume = AsterUI.button(body, "Продолжить", 53)
	_resume.pressed.connect(func() -> void: game.set_paused(false))
	_codex_button = AsterUI.button(body, "Энциклопедия", 53)
	_codex_button.pressed.connect(_open_codex.bind(false))
	_options = AsterUI.button(body, "Настройки", 53)
	_options.pressed.connect(func() -> void:
		_pause_card.hide()
		_settings.open())
	_restart = AsterUI.button(body, "Начать заново", 53)
	_restart.pressed.connect(_confirm_exit.bind(true))
	_main_menu = AsterUI.button(body, "Главное меню", 53)
	_main_menu.pressed.connect(_confirm_exit.bind(false))
	_settings = AsterSettingsPanel.new()
	_settings.apply_graphics = game.apply_graphics
	_settings.sample = game.daylight.render_sample
	_settings.sensitivity_changed = func(value: float) -> void: game.player.sensitivity = value
	_settings.back_requested.connect(func() -> void:
		_pause_card.show()
		_options.grab_focus())
	_overlay.add_child(_settings)
	_settings.hide()
	_confirm = ConfirmationDialog.new()
	_confirm.title = "Прогресс партии будет потерян"
	_confirm.cancel_button_text = "Отмена"
	_confirm.confirmed.connect(func() -> void:
		if _confirm.get_meta(&"restart"):
			game.restart()
		else:
			game.return_to_main_menu())
	add_child(_confirm)
	_overlay.hide()

func _confirm_exit(restarting: bool) -> void:
	if game.lost:
		if restarting:
			game.restart()
		else:
			game.return_to_main_menu()
		return
	_confirm.set_meta(&"restart", restarting)
	_confirm.ok_button_text = "Начать заново" if restarting else "В главное меню"
	_confirm.dialog_text = "Начать новую партию?" if restarting else "Выйти из партии?"
	_confirm.popup_centered(Vector2i(462, 141))

func _open_codex(station: bool) -> void:
	if _codex or game.lost:
		return
	if station:
		if not game.tuning_open or game.terminal_page != AsterTuningPanel.Page.ARMORY:
			return
		# Keep the real terminal's cards active for its normal transaction checks.
		_tuning.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	elif game.paused:
		_pause_card.hide()
	else:
		return
	_codex = load("res://scripts/codex.gd").new()
	add_child(_codex)
	_codex.back_requested.connect(_return_from_codex.bind(station))
	_codex.open(game, station)

func _return_from_codex(station: bool) -> void:
	_codex = null
	if station:
		_tuning.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
		_tuning.refresh()
		_tuning.codex_button.grab_focus()
	else:
		_pause_card.show()
		_codex_button.grab_focus()

func show_tuning(value: bool) -> void:
	if not value:
		if _codex:
			_codex.close()
		_tuning.hide()
		_command_panel.hide()
		_rack.hide()
	elif game.terminal_page == AsterTuningPanel.Page.RACK:
		_rack.show_menu()
	elif game.terminal_page in [AsterTuningPanel.Page.COMMANDER, AsterTuningPanel.Page.MAP]:
		_command_panel.show_menu()
	else:
		_tuning.show_menu()

func show_pause(value: bool) -> void:
	if not value and _codex:
		_codex.close()
	_overlay.visible = value
	_settings.hide()
	_pause_card.show()
	if value:
		_menu_title.text = "Пауза"
		_menu_detail.text = "Esc · Продолжить"
		_resume.show()
		_codex_button.show()
		_options.show()
		_resume.grab_focus()

func show_loss() -> void:
	_overlay.show()
	_settings.hide()
	_pause_card.show()
	_menu_title.text = "Форпост потерян"
	_menu_detail.text = "%s\nОборона %s  ·  Уничтожено %d" % [game.loss_reason, AsterUI.defense_time(game.assault.elapsed), game.kills]
	_resume.hide()
	_codex_button.hide()
	_options.hide()
	_restart.grab_focus()

func _input(event: InputEvent) -> void:
	if AsterSettings.capturing_binding():
		return
	if not event is InputEventKey or not event.pressed or event.echo or AsterSettings.display_pending(get_window()):
		return
	match event.keycode:
		KEY_ESCAPE:
			if game.lost:
				return
			if _confirm.visible:
				_confirm.hide()
				(_restart if _confirm.get_meta(&"restart") else _main_menu).grab_focus()
			elif _settings.is_visible_in_tree():
				_settings.close()
			elif game.tuning_open:
				game.set_tuning(false)
			else:
				game.set_paused(not game.paused)
		KEY_F4:
			_fps.visible = not _fps.visible
		KEY_F5:
			game.set_test_funds()
		KEY_F6:
			game.set_test_base()
		KEY_F11:
			AsterSettings.toggle_display(get_window())
		_:
			return
	get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if _fps.visible:
		var now := Time.get_ticks_usec()
		if _last_frame_usec > 0:
			_frame_ms = lerpf(_frame_ms, (now - _last_frame_usec) / 1000.0, .13)
		_last_frame_usec = now
	else:
		_last_frame_usec = 0
	_update_feed(delta)
	_update_damage(delta)
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = 0.06
		_update()
	var player: AsterPlayer = game.player
	sync_thermal()
	_sync_optic(player)
	_binocular_mask.visible = player.alive and not player.mounted and not player.view.remote and player.binoculars_raised() and not (game.paused or game.lost or game.tuning_open)
	_visor.visible = player.alive and not (game.paused or game.lost or game.tuning_open) \
		and not (player.view.third or player.view.remote or player.mounted or player.scoped() or player.binoculars_raised())
	if _visor.visible:
		_visor.update_fit(player, 1. - game.daylight.sky_brightness, delta)
	if _binocular_mask.visible:
		_sync_eyepiece()
	_reticle_gap = lerpf(_reticle_gap, player.reticle_gap(), 1.0 - exp(-22.0 * delta))
	queue_redraw()

func _sync_optic(player: AsterPlayer) -> void:
	var sniper := player.weapons.primary == player.Kind.SNIPER
	_optic.visible = player.alive and player.tool == 1 and not (game.paused or game.lost or game.tuning_open) \
		and not (player.view.third or player.view.remote or player.mounted) and (player.through_optic() or (sniper and player.zoom > 0.))
	var instruments := not (_optic.visible and sniper and player.scoped())
	_points.visible = instruments
	_vitals_panel.visible = instruments
	_ammo_panel.visible = instruments
	if not instruments:
		_feed.hide()
		_kill_feed.hide()
	_compact_scene.visible = _optic.visible and player.weapons.primary == Kind.LMG
	if not _optic.visible:
		return
	if sniper:
		_optic.material = _scope
		_scope.set_shader_parameter("kick",player._view_kick)
	else:
		_optic.material = _reflex if player.weapons.primary == player.Kind.RIFLE else _compact
		var kick := Vector2(0.,player._view_kick*.65)
		kick += Vector2(player.bipod._recoil.y,-player.bipod._recoil.x)
		_optic.material.set_shader_parameter("kick",kick)
	_optic.material.set_shader_parameter("zoom",player.zoom)


# The helmet, emplacement and remote screens share the live enemy meshes.
# Handing off the camera must not let the hidden HUD clear their heat signatures.
func sync_thermal() -> void:
	var player: AsterPlayer = game.player
	var camera := get_viewport().get_camera_3d()
	var local: bool = player.thermal_enabled and player.alive and is_visible_in_tree() \
		and not (game.paused or game.lost or game.tuning_open) \
		and (camera == player.eye or camera == player.view.chase or (player.mounted and camera == player.mounted.camera))
	_thermal_view.visible = local
	var hot: bool = local or (game.recon.active and game.recon.thermal)
	if hot != _thermal_signatures:
		_thermal_signatures = hot
		game.film.visible = not hot
		game.assault.set_thermal(_thermal_target if hot else null)

func _sync_eyepiece() -> void:
	if not is_inside_tree() or not is_instance_valid(game.effects):
		return
	var view := get_viewport()
	# Leave full history for temporal reconstruction, even behind the mask.
	game.effects.set_eyepiece(_binocular_mask.is_visible_in_tree() and view.get_camera_3d() == game.player.eye
		and not view.use_taa and view.scaling_3d_mode != Viewport.SCALING_3D_MODE_FSR2
		and view.scaling_3d_mode != Viewport.SCALING_3D_MODE_METALFX_TEMPORAL)

func _update_render_stats() -> void:
	var window := get_window()
	var screen := AsterDisplay.screen_id(window)
	var frame := AsterSettings.frame_info(window, game.daylight.render_sample)
	_fps.text = ("%d FPS  ·  %.1f мс\nМонитор %s  ·  HiDPI ×%.1f\nОкно %s  ·  Viewport %s\n3D %s  ·  %d%%\n%s  ·  %s\nПресет · %s") % [
		Engine.get_frames_per_second(), _frame_ms,
		AsterGraphics.size_text(AsterDisplay.screen_pixels(screen)), DisplayServer.screen_get_scale(screen),
		AsterGraphics.size_text(window.size), AsterGraphics.size_text(frame.viewport),
		AsterGraphics.size_text(frame.internal), frame.scale,
		AsterGraphics.UPSCALE_TITLES[frame.upscale], AsterGraphics.AA_TITLES[frame.aa], AsterSettings.preset_title()]
	var wave: RefCounted = game.assault.horde
	if game.balance.horde_limit == AsterBalance.MAX_HORDE_CAP:
		_fps.text += "\nСледующая орда · %s" % AsterUI.count(AsterSettings.horde_size)
	if wave.number > 0 and wave.plan != Vector2i.ZERO:
		_fps.text += "\nОрда №%d · земля / воздух · %s" % [wave.number, "выпуск завершён" if wave.finished else "идёт штурм"]
		_fps.text += "\nФон %d / %d · охрана %d" % [wave.background.x, wave.background.y, wave.guards_at_start]
		_fps.text += "\nПлан %d / %d · вышло %d / %d" % [wave.plan.x, wave.plan.y, wave.issued.x, wave.issued.y]
		_fps.text += "\nЖивы %d / %d · потери %d / %d" % [wave.living.x, wave.living.y, wave.losses.x, wave.losses.y]

func _tint(label: Label, color: Color) -> void:
	if label.get_theme_color(&"font_color") != color:
		label.add_theme_color_override(&"font_color", color)

func _update() -> void:
	var player: AsterPlayer = game.player
	if _fps.visible:
		_update_render_stats()
	_score.text = AsterUI.count(game.combat_points)
	_health.text = str(ceili(player.hp))
	_health_bar.max_value = player.max_hp
	_health_bar.value = player.hp
	_stamina.value = player.effort.stamina
	var spent: bool = player.effort.exhausted
	_figure.show_state(player.gait, spent)
	_figure.modulate.a = 1. if player.alive else .34
	var energy := AMBER if spent else BREATH
	if _breath_fill.bg_color != energy:
		_breath_fill.bg_color = energy
	var low_health := player.hp <= player.max_hp * 0.30
	var health_color := DANGER if low_health else INK
	_heart.modulate = DANGER if low_health else Color.WHITE
	_tint(_health, health_color)
	if _health_fill.bg_color != health_color:
		_health_fill.bg_color = health_color
	_vitals_panel.set_state(health_color)
	_condition.text = "РАНЕНИЕ" if low_health else ("ОДЫШКА" if spent else "")
	_condition.visible = player.alive and (low_health or spent)
	_tint(_condition, DANGER if low_health else AMBER)
	_respawns.text = "ВОЗРОЖДЕНИЯ  ×%d" % game.points
	_tint(_respawns, SECONDARY if game.points > 0 else DANGER)
	_weather.text = player.weather.label
	_exposure.visible = not _weather.text.is_empty()
	_weather.visible = _exposure.visible
	_tint(_weather, AsterUI.READY if player.weather.sheltered else DANGER)
	_update_loadout(player)
	var hint := _local_context(player)
	if hint != _context.text:
		_context.text = hint
		_size_hint()
	_hint_box.visible = not hint.is_empty()

func _update_loadout(player: AsterPlayer) -> void:
	var gun := player.mounted
	var armed := gun != null or player.tool == 1
	var changed := armed != _numbers.visible
	_numbers.visible = armed
	var working := false
	var rest := ""
	var title := ""
	var item := player.weapons.item(player.tool)
	var grenades := player.weapons.grenades
	var pouches := "%s ×%d   ·   %s ×%d" % [Catalog.CODES[Kind.FRAG], grenades[0], Catalog.CODES[Kind.PULSE], grenades[1]]
	var title_color := INK
	var accent := INK
	if armed:
		var loaded: int = gun.rounds if gun else player.magazine
		var stock: int = gun.reserve if gun else player.reserve
		var capacity: int = gun.capacity() if gun else player.magazine_capacity()
		var warning := 15 if gun else mini(6,ceili(capacity * .2))
		if loaded == 0:
			accent = DANGER
		elif loaded < capacity and loaded <= warning:
			accent = AMBER
		_rifle.text = ("%03d" if gun else "%02d") % loaded
		_reserve.text = AsterUI.count(stock) if gun else "%03d" % stock
		_tint(_rifle, accent)
		_tint(_reserve, DANGER if stock == 0 else SECONDARY)
		if _ammo_fill.bg_color != accent:
			_ammo_fill.bg_color = accent
		_ammo_bar.max_value = capacity
		_ammo_bar.value = loaded
		if gun:
			title = Products.compact(&"hmg") + "   /   " + Operator.HMG_OPTIC
			pouches = "СКЛАД   ·   %s  ×%s" % [Products.code(Products.TURRETS[gun.tuning.type]), AsterUI.count(game.warehouse.stock(gun.tuning.type))]
		else:
			title = Catalog.COMPACT[item]
			if player.bipod.supports(item):
				if player.bipod.active:
					rest = "СОШКИ"
				elif player.alive and not game.tuning_open and not player.view.remote:
					rest = player.bipod.hint
		var fault: AsterPlayer.Fault = gun.fault if gun else player.fault
		var remaining: float = gun.reload_left if gun else player.reload_left
		if fault.severity:
			title = fault.label()
			title_color = AMBER if fault.remaining > 0. else DANGER
			if fault.remaining > 0.:
				_reload_bar.value = fault.progress()
				working = true
		elif remaining > 0.:
			title = "ПЕРЕЗАРЯДКА   ·   %.1f С" % remaining
			title_color = AMBER
			_reload_bar.value = 1. - remaining / (Operator.HMG_RELOAD if gun else player._reload_duration)
			working = true
	else:
		match player.tool:
			AsterPlayer.KNIFE_SLOT: title = Catalog.COMPACT[item]
			3, 4:
				if player.weapons.throw_left > 0.:
					title = "БРОСОК  /  %s" % Catalog.CODES[item]
				else:
					var pouch := item - Kind.FRAG
					var other := 1 - pouch
					title = "%s ×%d" % [Catalog.CODES[item], grenades[pouch]]
					pouches = "%s ×%d" % [Catalog.CODES[Kind.FRAG + other], grenades[other]]
			2: title = Products.compact(&"repair")
			AsterPlayer.BINOCULAR_SLOT:
				title = "БИНОКЛЬ"
				if player.binoculars_raised():
					title += "  ×%d" % player.binocular_magnification()
	if _thermal_view.visible:
		title += "  ·  ИК"
	_tint(_weapon, title_color)
	_ammo_panel.set_state(title_color if title_color != INK else accent,armed)
	_rest.text = rest
	_rest.visible = not rest.is_empty()
	_pouches.text = pouches
	_reload_bar.visible = working
	_ammo_bar.visible = armed and not working
	if changed or _weapon.text != title:
		_weapon.text = title
		_update_weapon_label()

func _local_context(player: AsterPlayer) -> String:
	if game.lost or game.tuning_open or player.view.inspecting:
		return ""
	if not player.alive:
		return "Возрождение через %.1f с" % game.respawn_left
	if player.mounted:
		return "%s · Покинуть %s      %s · Зарядить" % [AsterSettings.binding_name(&"interact"), Products.code(&"hmg"), AsterSettings.binding_name(&"reload")]
	if _work_left > 0.0:
		return ""
	var interaction := player.interaction
	if interaction.access_left > 0.0:
		return "Подключение к системе"
	var target := interaction.aimed
	if player.tool == 2 and player.repair_tuning.upgrade_level(AsterRepairTuning.Path.AREA) > 0 and AsterEngineering.area_anchor(target) != null:
		return "%s · Площадной ремонт" % AsterSettings.binding_name(&"fire")
	if player.tool == 2 and (target is AsterStructure or target is AsterTurret or target is AsterEngineer or target is AsterAmmoDrone):
		return "%s · Ремонт" % AsterSettings.binding_name(&"fire")
	return interaction.action_hint()

func _draw() -> void:
	if not is_instance_valid(game) or game.lost or game.paused or game.tuning_open:
		return
	var player: AsterPlayer = game.player
	if not player.alive:
		return
	var middle := size * 0.5
	if player.view.remote or (player.view.inspecting and player.aim_amount < .86):
		return
	if player.mounted:
		draw_circle(middle, 4., Color("#080e14"))
		draw_circle(middle, 2.2, AMBER)
		if player.hit_flash > 0.:
			_draw_hit_marker(middle, player.hit_armored, 1.18)
		else:
			if _thermal_view.visible:
				draw_arc(middle, 13., .44, TAU - .44, 38, Color("#080e14"), 4.5, true)
			draw_arc(middle, 13., .44, TAU - .44, 38, Color(AMBER, .88), 1.5, true)
		return
	if player.tool == AsterPlayer.BINOCULAR_SLOT:
		if player.binoculars_raised():
			_draw_binocular_reticle(middle)
		return
	if (_optic.visible and _optic.material == _scope) or (player.tool == 1 and player.weapons.primary == player.Kind.LAUNCHER and not player.view.third and player.aim_amount > .45):
		if player.hit_flash > 0.:
			_draw_hit_marker(middle, player.hit_armored)
		return
	# Keep the fading hip reticle through the approach until the red
	# ring or chevron appears, including the slower lift onto a bipod.
	var aim := player.aim_amount
	if player.tool == 1 and not player.view.third and player.weapons.primary in [Kind.RIFLE,Kind.LMG]:
		aim = minf(aim,player.bipod.sight(aim))
	var tone := ACTIVE if player.tool == 2 else INK
	if player.hit_flash > 0.0:
		_draw_hit_marker(middle, player.hit_armored)
	elif aim < 0.92:
		var fade := 0.93 * (1.0 - smoothstep(0.1, 0.92, aim))
		var gap := lerpf(_reticle_gap, 4.0, aim)
		for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var length := 9.0 if direction.x != 0.0 else 7.0
			draw_line(middle + direction * gap, middle + direction * (gap + length), Color(0.05, 0.09, 0.13, fade * 0.88), 3.9, true)
			draw_line(middle + direction * gap, middle + direction * (gap + length), Color(tone, fade), 1.95, true)
	if _optic.visible:
		return
	if player.view.third:
		if player.aim_amount >= .86:
			draw_circle(middle, 2.6, Color("#101419c0"))
			draw_circle(middle, 1.75, AMBER)
	elif player.has_window():
		var alpha := player.window_mark_alpha()
		if alpha > 0.0:
			var compact := player.rifle_tuning.visual_rank(AsterRifleTuning.Path.ACCURACY) == AsterCarbineModel.WINDOW_RANK
			_draw_window_mark(middle, alpha, compact, size.y * player.window_lower_edge())
	elif player.tool == 2 or player.aim_amount > 0.85:
		draw_circle(middle, 1.45, AMBER if player.aim_amount > 0.85 else tone)

func _draw_hit_marker(middle: Vector2, armored: bool, unit := 1.) -> void:
	# A dark edge separates the amber strokes from both thermal signatures and explosions.
	var outline := Color("#080e14") if _thermal_view.visible else Color("#101419e6")
	var width := 6.4 if _thermal_view.visible else 5.2
	for direction: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
		var step := direction * unit
		draw_line(middle + step * 5, middle + step * 14, outline, width * unit, true)
		draw_line(middle + step * 6, middle + step * 13, MUTED if armored else AMBER, 2.6 * unit, true)

func _draw_window_mark(middle: Vector2, alpha: float, compact: bool, bottom: float) -> void:
	# ADS-Mark.svg in logical canvas units, including its four 14/36 rad gaps.
	var radius := (13.0 if compact else 19.0) * size.y / 1080.0
	var unit := radius / 36.0
	if bottom < 5.0 * unit:
		return
	var angle := asin(clampf((bottom - 2.15 * unit) / radius, 0.0, 1.0))
	for i in 4:
		var start := i * PI * .5 + 7.0 / 36.0
		var end := (i + 1) * PI * .5 - 7.0 / 36.0
		if i == 0:
			end = minf(end, angle)
		elif i == 1:
			start = maxf(start, PI - angle)
		if end <= start:
			continue
		draw_arc(middle, radius, start, end, 16, Color("#752524", .42 * alpha), 4.3 * unit, true)
		draw_arc(middle, radius, start, end, 16, Color("#ff3d38", .92 * alpha), maxf(1., 2.55 * unit), true)
	for step in range(13, 4, -2):
		draw_circle(middle, minf(step * unit, bottom), Color("#ff2a23", .11 * alpha), true, -1.0, true)
	draw_circle(middle, 4.9 * unit, Color("#961312", .7 * alpha), true, -1.0, true)
	draw_circle(middle, 4.0 * unit, Color("#ff352b", alpha), true, -1.0, true)

func _draw_binocular_reticle(middle: Vector2) -> void:
	if _thermal_view.visible:
		_eyepiece_marks(middle, Color(0.03, 0.06, 0.08, .68), 3.0)
	_eyepiece_marks(middle, Color(ACTIVE, 0.73), 1.0)

func _eyepiece_marks(middle: Vector2, ink: Color, width: float) -> void:
	for side: float in [-1.0, 1.0]:
		var axis := Vector2.RIGHT * side
		draw_line(middle + axis * 8.0, middle + axis * 93.0, ink, width, true)
		for index in range(1, 8):
			var notch := middle + axis * (12.0 * index)
			var height := 6.0 if index % 3 == 0 else 3.0
			draw_line(notch + Vector2.UP * height, notch + Vector2.DOWN * height, ink, width, true)
	draw_line(middle + Vector2.UP * 26.0, middle + Vector2.UP * 8.0, ink, width, true)
	draw_line(middle + Vector2.DOWN * 8.0, middle + Vector2.DOWN * 32.0, ink, width, true)
	draw_circle(middle, .9 + width * .5, ink, true, -1.0, true)
