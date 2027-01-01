extends RefCounted
## Fixed parapet caps. The sockets are relative to the stock, in metres
## after RIFLE_SCALE and WORLD_GRIP. Simulation has no imported weapon scene.
const Bipod := preload("res://scripts/operator_bipod.gd")
const Config := preload("res://scripts/operator_config.gd")
const Kind := preload("res://scripts/weapon_tuning.gd").Kind
const Hardware := preload("res://scripts/hardware_mesh.gd")
const STATIONS := [2,4,6]
const TOP := 1.116
const RIGHT := .109
const REACH := .119
const YAW_LIMIT := deg_to_rad(Config.BIPOD_YAW)
const HINGE_LMG := Vector3(0.,.01869590,-.55249622)
const HINGE_SV := Vector3(0.,.00079542,-.58066086)
# Feet relative to the centreline of the M-75 bipod shelf.
const GUNNER_OFFSET := Vector3(RIGHT,0,HINGE_LMG.z-REACH-Config.BIPOD_TOE)
const STEEL := Color("48545a")
const FACE := Color("758285")
const PAD := Color("282e32")
const TRIM := Color("bd582e")


static func _pivot(post: Vector3, sniper: bool) -> Vector3:
	var hinge := HINGE_SV if sniper else HINGE_LMG
	var lift := .22259021 if sniper else .22270203
	return post + Vector3(-RIGHT,TOP+lift,REACH-hinge.z)


static func _angles(pivot: Vector3, aim: Vector3, sniper: bool) -> Vector2:
	if not aim.is_finite():
		return Vector2.ZERO
	var delta := aim-pivot
	var distance := maxf(.1,delta.length())
	var rise := .05488438 if sniper else .01934059
	return Vector2(atan2(delta.x,delta.z),asin(clampf(delta.y/distance,-1.,1.))-asin(rise/distance))


# A moving target inside the native scan sector can still require
# leading beyond the physical stops. The pose may clamp there, the trigger may not.
static func can_aim(post: Vector3, aim: Vector3, kind: int) -> bool:
	var sniper := kind == Kind.SNIPER
	var angles := _angles(_pivot(post,sniper),aim,sniper)
	return aim.is_finite() and absf(angles.x) <= YAW_LIMIT and angles.y >= Bipod.MIN_PITCH and angles.y <= Bipod.MAX_PITCH


static func frame(post: Vector3, aim: Vector3, age: float, kind: int) -> Transform3D:
	var sniper := kind == Kind.SNIPER
	var hinge := HINGE_SV if sniper else HINGE_LMG
	var pivot := _pivot(post,sniper)
	var angles := _angles(pivot,aim,sniper)
	var yaw := PI + clampf(angles.x,-YAW_LIMIT,YAW_LIMIT)
	var pitch := clampf(angles.y,Bipod.MIN_PITCH,Bipod.MAX_PITCH)
	var impulse := Bipod.impulse_curve(age)
	if not sniper:
		pitch += .0038*impulse.x-.00065*impulse.y
	var basis := Basis.from_euler(Vector3(pitch,yaw,0.))
	return Transform3D(basis,pivot-basis*hinge)


static func install(parent: Node3D, points: PackedVector3Array, visual: bool) -> void:
	var meshes := {}
	for slot in STATIONS:
		var sniper: bool = slot == 2
		var width := 1.27 if sniper else .86
		var depth := .54 if sniper else .38
		var hinge := HINGE_SV if sniper else HINGE_LMG
		var center := Vector3(-RIGHT,TOP,REACH-hinge.z+Config.BIPOD_TOE)
		var rack := Node3D.new()
		rack.name = "FiringRest%d" % slot
		parent.add_child(rack)
		rack.global_position = points[slot] + center
		# Two shapes leave the rear aisle and both neighbouring guns clear.
		AsterArt.collider(rack,Vector3(width,.089,depth),Vector3.DOWN*.0445,AsterArt.SOLID)
		AsterArt.collider(rack,Vector3(width-.13,TOP-.089,.147),Vector3(0,-(TOP+.089)*.5,.04),AsterArt.SOLID)
		if visual:
			if not meshes.has(sniper):
				meshes[sniper] = _fitting(width,depth,sniper)
			var panel := MeshInstance3D.new()
			panel.mesh = meshes[sniper]
			rack.add_child(panel)


static func _fitting(width: float, depth: float, sniper: bool) -> ArrayMesh:
	var kit := Hardware.new()
	kit.close_back = true
	var x := width*.5
	# Rolled lip facing the canyon, recessed rubber strip under both feet.
	kit.plate(Vector3(0,-.052,0),Vector3(width,.074,depth),STEEL,.023)
	kit.plate(Vector3(0,-.0075,0),Vector3(width-.065,.015,depth-.044),PAD,.01)
	kit.plate(Vector3(0,-.59,.04),Vector3(width-.15,1.04,.104),STEEL,.043)
	kit.plate(Vector3(0,-.336,.106),Vector3(width-.197,.432,.03),FACE,.054)
	kit.plate(Vector3(0,-.352,-.026),Vector3(width-.225,.38,.032),PAD,.039)
	for side: float in [-1.,1.]:
		var edge := side*(x-.096)
		kit.plate(Vector3(edge,-.593,.04),Vector3(.069,1.046,.164),FACE,.021)
		kit.plate(Vector3(edge,-1.082,.04),Vector3(.130,.066,.23),STEEL,.019)
		kit.plate(Vector3(edge,-.186,-.046),Vector3(.043,.203,.13),STEEL,.012)
		kit.plate(Vector3(edge,-.051,depth*.5+.002),Vector3(.128,.047,.013),TRIM,.009)
		kit.plate(Vector3(edge,-.193,-.117),Vector3(.048,.084,.013),TRIM,.009)
		for y: float in [-.16,-.48,-.88]:
			kit.plate(Vector3(edge,y,-.047),Vector3(.028,.028,.017),STEEL,.012,PI*.25)
			kit.plate(Vector3(edge,y,.127),Vector3(.026,.026,.014),PAD,.012,PI*.25)
		for j in 3:
			kit.plate(Vector3(side*(x-.16)-j*side*.043,-.27,.124),Vector3(.018,.138,.012),STEEL,.009,.24)
	if sniper:
		kit.plate(Vector3(0,-.138,-.18),Vector3(.76,.112,.13),STEEL,.023)
		for i in 8:
			kit.plate(Vector3(i*.077-.2695,-.137,-.247),Vector3(.041,.045,.009),PAD,.012)
	return kit.finish()
