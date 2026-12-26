extends Control
# Neck, hip, knees, soles and hand, in an 80px square.
const POSES := {
	&"idle":[36,21,34,44,30,56,44,55,25,70,46,70,53,34],
	&"walk":[41,22,35,45,29,57,49,54,16,68,55,70,55,36],
	&"sprint":[46,25,33,44,23,56,52,41,9,53,45,62,57,42],
	&"crouch":[38,35,30,55,27,68,51,53,12,69,49,70,56,44],
	&"prone":[49,54,28,60,17,63,18,59,6,66,5,61,63,57],
	&"crawl":[48,49,29,55,16,61,41,66,6,64,20,68,60,55],
}
var pose := &"idle"
var spent := false

func show_state(next: StringName, fatigue: bool) -> void:
	if next != pose or fatigue != spent:
		pose = next
		spent = fatigue
		queue_redraw()

func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0., size / 80.)
	var ink := Color("#ffc368") if spent else Color("#99e4db")
	var p := PackedVector2Array()
	var coords: Array = POSES[pose]
	for i in range(0,14,2):
		p.append(Vector2(coords[i],coords[i+1]))
	var low := pose == &"prone" or pose == &"crawl"
	var head := p[0] + (Vector2(7,-6) if low else Vector2(3,-9))
	var elbow := p[0] + Vector2(0,14)
	var muzzle := p[6] + (Vector2(13,0) if low else Vector2(16,7) if pose == &"sprint" else Vector2(17,-1))
	for side in 2:
		var tint := ink if side else ink.darkened(.34)
		var foot := p[4+side]
		draw_line(p[1],p[2+side],tint,8,true)
		draw_line(p[2+side],foot,tint,6,true)
		draw_circle(p[2+side],4,tint,true,-1,true)
		draw_line(foot-Vector2(2,0),foot+Vector2(6,0),tint,5,true)
	draw_line(p[0],p[1],ink,13,true)
	draw_circle(p[1],6,ink,true,-1,true)
	draw_line(p[0],head,ink,6,true)
	draw_circle(head,6,ink,true,-1,true)
	draw_line(head+Vector2(-6,-1),head+Vector2(8,-1),ink,4,true)
	draw_line(head+Vector2(2,1),head+Vector2(7,1),Color("#142328"),2,true)
	draw_line(p[0],elbow,ink.darkened(.22),6,true)
	draw_line(elbow,p[6],ink,5,true)
	draw_line(p[0]+Vector2(2,4),p[6],ink,5,true)
	draw_line(p[6]-Vector2(5,1),muzzle,ink,3,true)
	draw_line(p[6],p[6]+Vector2(-2,6),ink,3,true)
	if spent:
		for i in 3:
			draw_line(Vector2(5+i*6,16),Vector2(9+i*6,7),ink,3,true)
