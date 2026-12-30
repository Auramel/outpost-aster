extends "res://tests/swarm_fixture.gd"

# Two independent test surfaces outside the playable canyon. Geometry is
# real Jolt collision and a new native sand index for each map.
var solids: Array[StaticBody3D] = []
const WIDTH := 30.
const Z := 350.

func _box(center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = AsterArt.SOLID
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	shape.margin = 0. # square test corners for the analytic distance check
	collider.shape = shape
	body.add_child(collider)
	game.add_child(body)
	body.global_position = center
	body.force_update_transform()
	solids.append(body)
	return body

func exercise() -> void:
	var original: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
	for fork in [true, false]:
		_course(fork)
		_release()
		for obstacle in solids:
			obstacle.free()
		solids.clear()
	game.set_meta(AsterRedCanyon.SAND_STEP, original)

func _course(fork: bool) -> void:
	var x := 1200. if fork else -1200.
	var floor_body := _box(Vector3(x,-.5,Z), Vector3(2*WIDTH,1,160))
	var terrain: Array[RID] = [floor_body.get_rid()]
	var map := AsterRedCanyon.SandStep.new(terrain)
	var a := Vector3(x-WIDTH,0,Z-80.)
	var b := Vector3(x+WIDTH,0,Z-80.)
	var c := Vector3(x+WIDTH,0,Z+80.)
	var e := Vector3(x-WIDTH,0,Z+80.)
	map.faces = PackedVector3Array([a,b,c,a,c,e])
	game.set_meta(AsterRedCanyon.SAND_STEP, map)
	var barrier: StaticBody3D
	if fork:
		_box(Vector3(x,2,Z), Vector3(7,4,9))
	else:
		barrier = _box(Vector3(x,2,Z), Vector3(4,4,1))
		for sign_x in [-1,1]:
			_box(Vector3(x + sign_x*16.,2,Z), Vector3(28,4,1))
	var roster := []
	var starts := []
	for i in 48:
		roster.append(K.GROUND)
		starts.append(Vector3(x + (i % 8 - 3.5) * 1.65,0,Z + 15. + floori(i/8.)*1.6))
	if not spawn(roster, starts):
		return
	var accepted := 0
	for i in starts.size():
		var side := -1. if i%8 < 4 else 1.
		var lane := side * (6. + i%3 * 1.4) if fork else side * .7
		var path := PackedVector3Array([Vector3(x+lane,0,Z+7.),Vector3(x+lane,0,Z-7.),Vector3(x+lane,0,Z-55.)])
		accepted += int(pool.role_entry(pool.handle(i),path,0))
	check(accepted == 48, "all route orders")
	var crossed := {}
	var sides := Vector2i.ZERO
	var invalid := 0
	var closest := INF
	var max_step := 0.
	var previous := PackedVector3Array()
	var opening := 0
	for frame in 1400:
		if frame == 375 and not fork:
			opening = crossed.size()
			barrier.collision_layer = 0
		tick()
		var points: PackedVector3Array = pool.contacts()[7]
		for i in points.size():
			var p := points[i]
			if previous.size():
				max_step = maxf(max_step, p.distance_to(previous[i]))
			# Shortest horizontal distance to a box, including its corners.
			var dx := absf(p.x-x)
			var dz := absf(p.z-Z)
			var gap := Vector2(maxf(dx-3.5,0.),maxf(dz-4.5,0.)) if fork else Vector2(maxf(2.-dx,0.) if frame >= 375 else 0., maxf(dz-.5,0.))
			if gap.length() < AsterRedCanyon.SandStep.STANDARD.x - .002:
				if invalid < 3:
					print("CONTACT ", frame, " ", i, " ", p, " gap=", gap.length())
				invalid += 1
			if p.z < Z-5. and not crossed.has(i):
				crossed[i] = frame
				sides[int(p.x > x)] += 1
			for j in i:
				closest = minf(closest,p.distance_to(points[j]))
		previous = points
		if crossed.size() == points.size():
			break
	print("MAP ", "fork" if fork else "gate", " crossings=",sides," earliest=",crossed.values().min()," last=",crossed.values().max()," overlap=",invalid," min=",closest," step=",max_step)
	check(invalid == 0 and not opening, "no wall crossings before opening")
	check(closest >= 1.038 and max_step < .17, "continuous separated capsules")
	check(crossed.size() == 48, "entire column passes")
	check(not fork or mini(sides.x, sides.y) >= 16, "both branches")
