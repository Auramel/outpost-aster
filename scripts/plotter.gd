extends AsterTacticalMap

const DIAMETER := 768
const CENTER := Vector2(0, 25)
const RADIUS := 125.0
const CYAN := Color("#75e8fa")

func _ready() -> void:
	size = Vector2.ONE * DIAMETER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker_scale = 1.65

func _pixel(at: Vector2, plot: Rect2) -> Vector2:
	# World-aligned local picture. Contacts farther away stay on the bearing ring.
	return plot.get_center() + (at - CENTER).limit_length(RADIUS) * pixels_per_metre()

func local_point(at: Vector3) -> Vector2:
	return _pixel(_horizontal(at), Rect2(-size * .5, size)) / size

func pixels_per_metre() -> float:
	return (DIAMETER * .5 - 24.0) / RADIUS

func _draw() -> void:
	if not is_instance_valid(game):
		return
	var plot := Rect2(Vector2.ZERO, size)
	var center := plot.get_center()
	var radius := RADIUS * pixels_per_metre()
	draw_circle(center, radius, Color("#041320b0"), true, -1.0, true)
	for step in range(1, 5):
		draw_arc(center, step * 25.0 * pixels_per_metre(), 0, TAU, 128, Color("#62d5ec55"), 1.6, true)
	draw_arc(center, radius, 0, TAU, 192, CYAN, 2.8, true)
	for step in range(72):
		var axis := Vector2.from_angle(step * TAU / 72.0)
		var length := 16.0 if step % 9 == 0 else 6.0
		draw_line(center + axis * radius, center + axis * (radius + length), CYAN, 2.5, true)
		if step % 18 == 0:
			draw_line(center, center + axis * radius, Color("#73d1ea55"), 2.0, true)
	if _static_outlines.is_empty():
		_build_outlines()
	for outline in _static_outlines:
		_draw_bounds(outline, plot, FOOTPRINT, AsterUI.MUTED)
	_draw_walls(plot)
	_draw_units(plot)
	if designation.is_finite():
		var target := _pixel(designation, plot)
		draw_arc(target, 20.0, 0, TAU, 32, DESIGNATION, 4.0, true)

func _draw_turret(at: Vector3, _family: int, color: Color, plot: Rect2) -> void:
	var position_on_map := _pixel(_horizontal(at), plot)
	var ink := CYAN if color == BASE else color
	draw_rect(Rect2(position_on_map - Vector2.ONE * 7, Vector2.ONE * 14), ink, false, 3.5)

func _draw_enemy(at: Vector2, kind: int, airborne: bool) -> void:
	draw_circle(at, 15, Color("#ff392352"), true, -1.0, true)
	draw_set_transform(at, 0.0, Vector2.ONE * 1.7)
	super._draw_enemy(Vector2.ZERO, kind, airborne)
	draw_set_transform(Vector2.ZERO)
