class_name AsterDataTable
extends VBoxContainer

var _weights: Array
var _right: Array
var _center: Array
var _rows: Array[HBoxContainer] = []
var _compact := false
var _header_rule: StyleBoxFlat
var _row_rule: StyleBoxFlat

func setup(titles: Array, widths: Array, right_columns: Array = [], compact := false, centered_columns: Array = []) -> void:
	_weights = widths
	_right = right_columns
	_center = centered_columns
	_compact = compact
	add_theme_constant_override(&"separation", 0)
	_header_rule = _rule(AsterUI.FRAME)
	_row_rule = _rule(AsterUI.RULE)
	var header := _row(_header_rule)
	for index in range(titles.size()):
		var cell := _cell(header, index, 17, &"UIHeading")
		cell.text = titles[index]
		cell.add_theme_color_override(&"font_color", AsterUI.MUTED)

func update_rows(records: Array) -> void:
	for index in range(records.size()):
		if index >= _rows.size():
			var row := _row(_row_rule)
			for col in range(_weights.size()):
				_cell(row, col, 19 if _compact else 17)
			_rows.append(row)
		var values: Array = records[index]
		_rows[index].get_parent().show()
		for col in range(values.size()):
			var cell := _rows[index].get_child(col) as Label
			var entry: Variant = values[col]
			var words := str(entry[0]) if entry is Array else str(entry)
			var color: Color = entry[1] if entry is Array else AsterUI.INK
			if cell.text != words:
				cell.text = words
				cell.tooltip_text = words
			if cell.get_theme_color(&"font_color") != color:
				cell.add_theme_color_override(&"font_color", color)
	for index in range(records.size(), _rows.size()):
		_rows[index].get_parent().hide()

func _rule(ink: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.draw_center = false
	style.border_color = ink
	style.set_border_width(SIDE_BOTTOM, 1)
	style.content_margin_left = 0 if _compact else 6
	style.content_margin_right = style.content_margin_left
	style.content_margin_top = 1
	style.content_margin_bottom = 2
	return style

func _row(rule: StyleBoxFlat) -> HBoxContainer:
	var background := PanelContainer.new()
	background.add_theme_stylebox_override(&"panel", rule)
	add_child(background)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	background.add_child(row)
	return row

func _cell(row: HBoxContainer, index: int, points: int, weight := &"Label") -> Label:
	var cell := AsterUI.label(row, "", points, AsterUI.INK, weight)
	cell.custom_minimum_size.y = 25 if _compact else 27
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.size_flags_stretch_ratio = _weights[index]
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if index in _center else HORIZONTAL_ALIGNMENT_RIGHT if index in _right else HORIZONTAL_ALIGNMENT_LEFT
	cell.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cell.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return cell
