extends RefCounted

static func build() -> ArrayMesh:
	var mesh := preload("res://scripts/hardware_mesh.gd").new()
	var body := Color("aa8660")
	var lip := Color("d6b682")
	var joint := Color("483932")
	var cap := Color("584841")
	var center := Vector3.ZERO
	mesh.band(center, Vector2(.31, -.12), Vector2(.355, .035), joint)
	mesh.band(center, Vector2(.355, .035), Vector2(.35, .065), lip)
	mesh.band(center, Vector2(.35, .065), Vector2(.335, .09), body)
	mesh.band(center, Vector2(.335, .09), Vector2(.32, .115), Color("ffa94799"), 24, true)
	mesh.band(center, Vector2(.32, .115), Vector2(.24, .12), body)
	mesh.band(center, Vector2(.24, .12), Vector2(.22, .155), joint)
	mesh.band(center, Vector2(.22, .155), Vector2(.17, .162), Color("ffac2a"), 32, true)
	mesh.band(center, Vector2(.17, .162), Vector2(.15, .175), lip)
	mesh.band(center, Vector2(.15, .175), Vector2(.05, .175), cap)
	mesh.band(center, Vector2(.05, .175), Vector2(.0, .185), Color("ff652b00"))
	for i in 8:
		var bolt := Vector3.RIGHT.rotated(Vector3.UP, i * PI / 4.) * .283
		mesh.band(bolt, Vector2(.023, .11), Vector2(.02, .129), joint, 6)
		mesh.band(bolt, Vector2(.02, .129), Vector2(0, .129), lip, 6)
	return preload("res://scripts/factory_marks.gd").mine(mesh.finish())
