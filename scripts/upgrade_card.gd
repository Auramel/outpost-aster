class_name AsterUpgradeCard
extends PanelContainer

var tuning: AsterTuning
var index: int
var button: Button
var figures: AsterDataTable
var caption: Label
var _game: Node
var _values: Callable
var _rank: Label
var _time: Label
var _last_level := -1

func setup(game: Node, target: AsterTuning, path: int, title: String, description: String, values: Callable) -> void:
	_game = game
	tuning = target
	index = path
	_values = values
	custom_minimum_size.y = 224
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.CARD, AsterUI.FRAME, 12))
	var body := AsterUI.column(self, 5)
	var header := HBoxContainer.new()
	body.add_child(header)
	caption = AsterUI.label(header, title, 23, AsterUI.INK, &"UIHeading")
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	caption.tooltip_text = title
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rank = AsterUI.label(header, "", 19, AsterUI.INK, &"UIValue")
	_rank.custom_minimum_size.x = 65
	_rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var details := AsterUI.column(body, 3)
	if not description.is_empty():
		var note := AsterUI.label(details, description, 17, AsterUI.MUTED)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if _values.is_valid():
		figures = AsterDataTable.new()
		details.add_child(figures)
		figures.setup(["Параметр", "Сейчас", "След.", "Макс."], [1.32, 1.0, 1.0, 1.0], [1, 2, 3], true)
	var footer := HBoxContainer.new()
	body.add_child(footer)
	_time = AsterUI.label(footer, "", 17, AsterUI.MUTED)
	_time.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button = AsterUI.button(footer, "", 34)
	button.custom_minimum_size.x = 239
	button.pressed.connect(func() -> void:
		_game.purchase_tuning(tuning, index)
		refresh())
	refresh()

func refresh() -> void:
	var level := tuning.upgrade_level(index)
	var cap := tuning.level_cap(index)
	var price := tuning.upgrade_price(index)
	var left := tuning.remaining(index)
	var currency := tuning.upgrade_currency(index)
	var unit := "КО" if currency == AsterTuning.Currency.COMMAND else "БО"
	if _last_level != level:
		_last_level = level
		_rank.text = "%d/%d" % [level, cap]
		if figures != null:
			var current: Array = _values.call(level)
			var next: Array = _values.call(mini(cap, level + 1))
			var maximum: Array = _values.call(cap)
			var rows: Array = []
			for row in range(current.size()):
				rows.append([current[row][0], current[row][1], next[row][1] if level < cap else "—", maximum[row][1]])
			figures.update_rows(rows)
	_time.text = "Установка · %s с" % AsterUI.amount(tuning.upgrade_time(index)) if price > 0 else ""
	if left > 0.0:
		button.text = "Установка · %s" % AsterUI.timer(left)
	elif price > 0:
		button.text = "%s · %s %s" % ["Приобрести" if cap == 1 else "Улучшить", AsterUI.count(price), unit]
	else:
		button.text = "Приобретено" if cap == 1 else "Максимальный уровень"
	button.disabled = price <= 0 or left > 0.0 or price > _game.funds(currency)
	button.tooltip_text = "Недостаточно %s" % unit if price > _game.funds(currency) else ""
