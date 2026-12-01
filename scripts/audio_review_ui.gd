class_name AsterAudioReviewUI
extends RefCounted

const INK := Color("#f0e6d7")
const MUTED := Color("#a6b0bb")
const AMBER := Color("#efad69")
const CYAN := Color("#9fc9cb")
const LINE := Color("#34424e")
const BACK := Color("#101820")
const CARD := Color("#19242e")

static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 19
	theme.set_color("font_color", "Label", INK)
	theme.set_color("font_color", "Button", INK)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", AMBER)
	theme.set_color("font_color", "LineEdit", INK)
	theme.set_color("font_color", "TextEdit", INK)
	theme.set_color("font_color", "Tree", INK)
	theme.set_color("font_color", "ItemList", INK)
	theme.set_stylebox("panel", "PanelContainer", box(CARD, LINE, 1, 13))
	theme.set_stylebox("normal", "Button", box(Color("#26343f"), LINE, 1, 8))
	theme.set_stylebox("hover", "Button", box(Color("#354650"), AMBER, 1, 8))
	theme.set_stylebox("pressed", "Button", box(Color("#473926"), AMBER, 1, 8))
	theme.set_stylebox("normal", "LineEdit", box(BACK, LINE, 1, 7))
	theme.set_stylebox("normal", "TextEdit", box(BACK, LINE, 1, 7))
	theme.set_stylebox("panel", "ItemList", box(BACK, LINE, 1, 5))
	theme.set_stylebox("selected_focus", "ItemList", box(Color("#423627"), AMBER, 1, 1))
	theme.set_stylebox("selected", "ItemList", box(Color("#423627"), LINE, 1, 1))
	theme.set_constant("v_separation", "ItemList", 6)
	return theme

static func box(color: Color, border: Color, width: int, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(4)
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		style.set_content_margin(side, margin)
	return style

static func add_label(parent: Node, title: String, size := 19, color := INK) -> Label:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override(&"font_size", size)
	label.add_theme_color_override(&"font_color", color)
	parent.add_child(label)
	return label

static func add_button(parent: Node, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.pressed.connect(action)
	parent.add_child(button)
	return button

static func add_check(parent: Node, title: String, action: Callable) -> CheckButton:
	var toggle := CheckButton.new()
	toggle.text = title
	toggle.toggled.connect(action)
	parent.add_child(toggle)
	return toggle

static func add_options(parent: Node) -> OptionButton:
	var item := OptionButton.new()
	item.fit_to_longest_item = false
	item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(item)
	return item

static func vbox(parent: Node, spacing := 8) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", spacing)
	parent.add_child(column)
	return column

static func hbox(parent: Node, spacing := 8) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", spacing)
	parent.add_child(row)
	return row

static func scroll(parent: Node) -> VBoxContainer:
	var panel := ScrollContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.follow_focus = true
	parent.add_child(panel)
	var content := vbox(panel)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return content

static func card(parent: Node, min_width := 0.0) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = min_width
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	return vbox(panel, 10)

static func number(parent: Node, lower: float, upper: float, step: float, value: float) -> SpinBox:
	var control := SpinBox.new()
	control.min_value = lower
	control.max_value = upper
	control.step = step
	control.value = value
	control.custom_minimum_size.x = 94.0
	parent.add_child(control)
	return control
