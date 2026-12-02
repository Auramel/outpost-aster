class_name AsterDataTable
extends VBoxContainer

var _weights: Array
var _right: Array
var _rows: Array[HBoxContainer] = []
var _compact := false

func setup(titles: Array, widths: Array, right_columns: Array = [], compact := false) -> void:
	_weights = widths
	_right = right_columns
	_compact = compact
	add_theme_constant_override(&"separation", 1)
	var header := _row(Color("#292a2c"))
	for index in range(titles.size()):
		_cell(header, index, 17, &"UIHeading").text = titles[index]

func update_rows(records: Array) -> void:
	for index in range(records.size()):
		if index >= _rows.size():
			var row := _row(Color("#1b1c1e") if index % 2 == 0 else Color("#212224"))
			for col in range(_weights.size()):
				_cell(row, col, 17)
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

func _row(fill: Color) -> HBoxContainer:
	var background := PanelContainer.new()
	background.add_theme_stylebox_override(&"panel", AsterUI.box(fill, fill, 2 if _compact else 3))
	add_child(background)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	background.add_child(row)
	return row

func _cell(row: HBoxContainer, index: int, points: int, weight := &"Label") -> Label:
	var cell := AsterUI.label(row, "", points - 2 if _compact else points, AsterUI.INK, weight)
	cell.custom_minimum_size = Vector2(0, 19 if _compact else 27)
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.size_flags_stretch_ratio = _weights[index]
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if index in _right else HORIZONTAL_ALIGNMENT_LEFT
	cell.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cell.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return cell
