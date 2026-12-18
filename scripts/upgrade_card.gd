class_name AsterUpgradeCard
extends PanelContainer

const RANK_SIZE := Vector2(44, 44)
const READOUT_TITLES := ["Сейчас", "След.", "Макс."]
const READOUT_ALIGNMENT := [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER, HORIZONTAL_ALIGNMENT_RIGHT]

var tuning: AsterTuning
var index: int
var button: Button
var figures: AsterDataTable
var readout: Array[Label] = []
var caption: Label
var _game: Node
var _values: Callable
var _body: VBoxContainer
var _header: HBoxContainer
var _rank: AsterStatusRing
var _time: Label
var _arrow: Label
var _last_level := -1

func setup(game: Node, target: AsterTuning, path: int, title: String, description: String,
		values: Callable, parameter_title: String) -> void:
	_game = game
	tuning = target
	index = path
	_values = values
	var sample: Array = _values.call(0) if _values.is_valid() else []
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.CARD, AsterUI.FRAME, 12))
	_body = AsterUI.column(self, 5)
	_header = HBoxContainer.new()
	_header.add_theme_constant_override(&"separation", 10)
	_body.add_child(_header)
	var title_column := AsterUI.column(_header, 0)
	title_column.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	caption = AsterUI.label(title_column, title, 23, AsterUI.INK, &"UIHeading")
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	caption.tooltip_text = title
	_rank = AsterStatusRing.new()
	_rank.custom_minimum_size = RANK_SIZE
	_rank.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_rank.text_size = 16
	_header.add_child(_rank)

	var details := AsterUI.column(_body, 3)
	if not description.is_empty():
		var note := AsterUI.label(details if sample.is_empty() else title_column, description, 17, AsterUI.MUTED)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	match sample.size():
		0:
			pass
		1:
			_build_readout(details)
		_:
			figures = AsterDataTable.new()
			details.add_child(figures)
			figures.setup([parameter_title, "Сейчас", "", "След.", "Макс."], [1.32, 1.0, .35, 1.0, 1.0], [1, 3, 4], true, [2])

	var rule := ColorRect.new()
	rule.color = AsterUI.RULE
	rule.custom_minimum_size.y = 1
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(rule)
	var footer := HBoxContainer.new()
	_body.add_child(footer)
	_time = AsterUI.label(footer, "", 17, AsterUI.MUTED)
	_time.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	button = AsterUI.button(footer, "", 38)
	button.add_theme_font_size_override(&"font_size", 20)
	var face := button.get_theme_font(&"font")
	var points := button.get_theme_font_size(&"font_size")
	var price_width := face.get_string_size("Приобрести · 999 999 999 КО", HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	button.custom_minimum_size.x = ceilf(price_width + button.get_theme_stylebox(&"normal").get_minimum_size().x)
	button.pressed.connect(func() -> void:
		_game.purchase_tuning(tuning, index)
		refresh())
	if _values.is_valid():
		tuning.upgraded.connect(_other_upgrade)
	refresh()

func _other_upgrade(path: int, _level: int) -> void:
	# A payload can also change the radius shown by another branch.
	if path != index:
		_refresh_values(tuning.upgrade_level(index), tuning.level_cap(index))

func content_minimum() -> Vector2:
	return _body.get_combined_minimum_size() + get_theme_stylebox(&"panel").get_minimum_size()

func _build_readout(parent: Control) -> void:
	var strip := Control.new()
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(strip)
	var label_height := 0.0
	var label_width := 0.0
	for column in range(READOUT_TITLES.size()):
		var field := AsterUI.column(strip, 0)
		field.mouse_filter = Control.MOUSE_FILTER_IGNORE
		field.anchor_left = column / 3.0
		field.anchor_right = (column + 1) / 3.0
		field.anchor_bottom = 1.0
		var title := AsterUI.label(field, READOUT_TITLES[column], 17, AsterUI.MUTED)
		title.horizontal_alignment = READOUT_ALIGNMENT[column]
		var value := AsterUI.label(field, "—", 31, AsterUI.INK, &"UIValue")
		value.horizontal_alignment = READOUT_ALIGNMENT[column]
		readout.append(value)
		label_height = maxf(label_height, title.get_combined_minimum_size().y)
		label_width = maxf(label_width, title.get_combined_minimum_size().x)

	var numerals := readout[0]
	var value_height := numerals.get_combined_minimum_size().y
	var reserved := label_width
	for level in range(tuning.level_cap(index) + 1):
		var words := str(_values.call(level)[0][1])
		reserved = maxf(reserved, AsterUI.font(&"UIValue").get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 31).x)
	_arrow = AsterUI.label(strip, "→", 24, AsterUI.MUTED)
	_arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var arrow_width := _arrow.get_combined_minimum_size().x
	strip.custom_minimum_size = Vector2(ceilf(3.0 * reserved + 2.0 * (arrow_width + 16.0)), label_height + value_height)
	_arrow.size = Vector2(arrow_width, value_height)
	# The arrow has its own bounds between the two numbers. The groups always span equal thirds.
	strip.resized.connect(func() -> void:
		var first_edge := reserved + 8.0
		var next_edge := (strip.size.x - reserved) * 0.5 - arrow_width - 8.0
		_arrow.position = Vector2(clampf(strip.size.x * 0.25 - arrow_width * 0.5, first_edge, maxf(first_edge, next_edge)), label_height))

func refresh() -> void:
	var level := tuning.upgrade_level(index)
	var cap := tuning.level_cap(index)
	var price := tuning.upgrade_price(index)
	var left := tuning.remaining(index)
	var currency := tuning.upgrade_currency(index)
	var unit := "КО" if currency == AsterTuning.Currency.COMMAND else "БО"
	if _last_level != level:
		var completed := level >= cap
		_rank.update_value(float(level) / maxi(1, cap), "%d/%d" % [level, cap], AsterUI.READY if completed else AsterUI.INK, _last_level >= 0)
		_last_level = level
		if _values.is_valid():
			_refresh_values(level, cap)
	_time.text = "Установка · %s с" % AsterUI.amount(tuning.upgrade_time(index)) if price > 0 else ""
	if left > 0.0:
		button.text = "Установка · %s" % AsterUI.timer(left)
	elif price > 0:
		button.text = "%s · %s %s" % ["Приобрести" if cap == 1 else "Улучшить", AsterUI.count(price), unit]
	else:
		button.text = "Приобретено" if cap == 1 else "Максимальный уровень"
	button.disabled = price <= 0 or left > 0.0 or price > _game.funds(currency)
	button.tooltip_text = "Недостаточно %s" % unit if price > _game.funds(currency) else ""

func _refresh_values(level: int, cap: int) -> void:
	var current: Array = _values.call(level)
	var next: Array = _values.call(mini(cap, level + 1))
	var maximum: Array = _values.call(cap)
	var has_next := level < cap
	var next_ink := AsterUI.READY if has_next else AsterUI.MUTED
	if not readout.is_empty():
		readout[0].text = current[0][1]
		readout[1].text = next[0][1] if has_next else "—"
		readout[1].add_theme_color_override(&"font_color", next_ink)
		readout[2].text = maximum[0][1]
		readout[2].add_theme_color_override(&"font_color", AsterUI.MUTED)
		_arrow.visible = has_next
	elif figures != null:
		var rows: Array = []
		for row in range(current.size()):
			rows.append([current[row][0], current[row][1], ["→" if has_next else "", AsterUI.MUTED],
				[next[row][1] if has_next else "—", next_ink], [maximum[row][1], AsterUI.MUTED]])
		figures.update_rows(rows)
