class_name AsterUI
extends RefCounted

const THEME := preload("res://assets/ui/interface.tres")
const INK := Color("#f1f1f1")
const MUTED := Color("#bebfc1")
const BACKGROUND := Color("#161719f5")
const CARD := Color("#222324")
const FRAME := Color("#505255")
const RULE := Color("#3a3b3d")
const WASH := Color("#0808089c")
const DANGER := Color("#ff807d")
const WARNING := Color("#ffc375")
const READY := Color("#89d7a2")

static func font(weight := &"Label") -> Font:
	return THEME.get_font(&"font", weight) if THEME.has_font(&"font", weight) else THEME.default_font

static func box(fill := BACKGROUND, edge := FRAME, padding := 0.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.content_margin_left = padding
	style.content_margin_right = padding
	style.content_margin_top = padding
	style.content_margin_bottom = padding
	return style

static func label(parent: Control, words: String, points := 21, color := INK, weight := &"Label") -> Label:
	var line := Label.new()
	line.text = words
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.theme_type_variation = weight if weight != &"Label" else &""
	line.add_theme_font_size_override(&"font_size", points)
	line.add_theme_color_override(&"font_color", color)
	parent.add_child(line)
	return line

static func button(parent: Control, words: String, height := 42.0) -> Button:
	var control := Button.new()
	control.text = words
	control.custom_minimum_size.y = height
	control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	parent.add_child(control)
	return control

static func picture(parent: Control, dimensions: Vector2, texture: Texture2D = null) -> TextureRect:
	var image := TextureRect.new()
	image.texture = texture
	image.custom_minimum_size = dimensions
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(image)
	return image

static func tabs(parent: Control, titles: Array, selected: Callable) -> Array[Button]:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	parent.add_child(row)
	var group := ButtonGroup.new()
	var result: Array[Button] = []
	for index in range(titles.size()):
		var control := button(row, titles[index])
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		control.toggle_mode = true
		control.button_group = group
		control.pressed.connect(selected.bind(index))
		result.append(control)
	return result

static func column(parent: Control, gap := 10) -> VBoxContainer:
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override(&"separation", gap)
	parent.add_child(content)
	return content

static func scroll(parent: Control) -> ScrollContainer:
	var control := ScrollContainer.new()
	control.size_flags_vertical = Control.SIZE_EXPAND_FILL
	control.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	control.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	control.follow_focus = true
	parent.add_child(control)
	return control

static func defense_time(seconds: float) -> String:
	# Round only the accumulated numerical error of the fixed-rate match clock.
	var whole := maxi(0, floori(seconds + .000001))
	return "%02d:%02d:%02d" % [floori(whole / 3600.0), floori(whole / 60.0) % 60, whole % 60]

static func timer(seconds: float) -> String:
	var whole := maxi(0, ceili(seconds - 0.00001))
	return "%02d:%02d" % [floori(whole / 60.0), whole % 60]

static func count(value: int) -> String:
	var digits := str(absi(value))
	var formatted := digits.right(3)
	for end in range(digits.length() - 3, 0, -3):
		formatted = digits.substr(maxi(end - 3, 0), mini(3, end)) + " " + formatted
	return ("−" if value < 0 else "") + formatted

static func amount(value: float, precision := 2) -> String:
	var parts := String.num(value, precision).split(".", false, 1)
	var whole := count(int(parts[0]))
	var decimal := parts[1].rstrip("0") if parts.size() > 1 else ""
	if decimal.is_empty():
		return whole
	if whole == "0" and parts[0].begins_with("-"):
		whole = "−0"
	return whole + "," + decimal
