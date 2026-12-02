class_name AsterStatusRing
extends Control

var fraction := 0.0
var value := ""
var ink := AsterUI.INK
var text_size := 27

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func update_value(fill: float, words: String, color := AsterUI.INK) -> void:
	fill = clampf(fill, 0.0, 1.0)
	if is_equal_approx(fraction, fill) and value == words and ink == color:
		return
	fraction = fill
	value = words
	ink = color
	queue_redraw()

func _draw() -> void:
	var radius := minf(size.x, size.y) * 0.5 - 4.0
	if radius <= 1.0:
		return
	var middle := size * 0.5
	draw_arc(middle, radius, 0.0, TAU, 48, AsterUI.FRAME, 2.0, true)
	if fraction > 0.0:
		draw_arc(middle, radius, -PI * 0.5, (fraction - 0.25) * TAU, maxi(3, ceili(48.0 * fraction)), ink, 3.0, true)
	var face := AsterUI.font(&"UIValue")
	var points := text_size
	var width := face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	if width > radius * 1.75:
		points = maxi(7, floori(points * radius * 1.75 / width))
		width = face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	draw_string(face, middle + Vector2(-width * 0.5, (face.get_ascent(points) - face.get_descent(points)) * 0.5), value, HORIZONTAL_ALIGNMENT_LEFT, -1, points, ink)
