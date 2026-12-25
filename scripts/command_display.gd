class_name AsterCommandDisplay
extends Control

const PIXELS := Vector2i(264, 172)
const TITLES := ["СКЛАД", "КУРЬЕРЫ", "ТЕХНИЧЕСКИЕ", "ВРЕМЯ ОБОРОНЫ", "ФЛОТИЛИЯ", "БУРЯ", AsterDaylight.PHASE_NAMES[0]]

var _title: Label
var _clock: Label
var _ring: AsterStatusRing

func setup(words: String) -> void:
	size = Vector2(PIXELS)
	var background := ColorRect.new()
	background.color = Color("#0c0c0c")
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var body := AsterUI.column(self, 2)
	body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.offset_top = 8
	_title = AsterUI.label(body, words, 25, AsterUI.INK, &"UIHeading")
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.custom_minimum_size.y = 31
	if words == TITLES[3]:
		_title.add_theme_font_size_override(&"font_size", 22)
		_clock = AsterUI.label(body, "00:00:00", 49, AsterUI.INK, &"UIValue")
		_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_clock.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_clock.clip_text = true
		return
	_ring = AsterStatusRing.new()
	_ring.custom_minimum_size = Vector2(122, 122)
	_ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_ring.text_size = 33
	body.add_child(_ring)

func set_title(words: String) -> void:
	if _title.text != words:
		_title.text = words

func reading(fraction: float, words: String, ink := AsterUI.INK) -> void:
	if _clock != null:
		_clock.text = words
		return
	_ring.update_value(fraction, words, ink)
