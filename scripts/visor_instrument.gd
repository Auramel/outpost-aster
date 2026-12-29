extends Control
# Both lower readouts use the same cut edge, mirrored towards the centre of the visor.
const EXTENT := Vector2(308, 118)
var right := false
var accent := AsterUI.INK
var cartridges := false

func _init(on_right: bool) -> void:
	right = on_right
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_state(tint: Color, armed := false) -> void:
	if accent != tint or cartridges != armed:
		accent = tint
		cartridges = armed
		queue_redraw()

func _draw() -> void:
	var unit := size / EXTENT
	draw_set_transform(Vector2(size.x if right else 0., 0.), 0., Vector2(-unit.x if right else unit.x, unit.y))
	var face := PackedVector2Array([Vector2(0,0), Vector2(292,0), Vector2(308,16),
		Vector2(308,118), Vector2(0,118)])
	var outer := Color("#0c1116ec")
	var inner := Color("#10171cc9")
	draw_polygon(face, PackedColorArray([outer, inner, inner, inner, outer]))
	draw_rect(Rect2(0,0,292,1), Color("#e8f4ff4d"))
	draw_line(Vector2(292,0),Vector2(308,16),Color("#e8f4ff4d"),1.,true)
	draw_rect(Rect2(0,0,3,83), accent)
	draw_rect(Rect2(0,87,3,31), Color(accent, .35))
	draw_rect(Rect2(16,85,276,1), Color("#d3e2ef46"))
	if not right:
		draw_rect(Rect2(78,13,1,59), Color("#d3e2ef46"))
	elif cartridges:
		# A constant symbol. The horizontal gauge below it carries the actual fraction.
		for x in [252,263,274]:
			draw_colored_polygon(PackedVector2Array([Vector2(x,62),Vector2(x,43),Vector2(x+2,40),
				Vector2(x+2,36),Vector2(x+4,32),Vector2(x+6,36),Vector2(x+6,40),
				Vector2(x+8,43),Vector2(x+8,62)]), Color(accent,.84))
			draw_rect(Rect2(x,64,8,2), Color(accent,.84))
