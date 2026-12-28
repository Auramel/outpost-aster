extends SceneTree

var _h11_query := KinematicCollision3D.new()
var _terrain: AsterRedCanyon.SandStep

func _initialize() -> void:
	_replay.call_deferred()

func _pose(parts: Array) -> Transform3D:
	return Transform3D(Basis(parts[1], parts[2], parts[3]), parts[0])

func _replay() -> void:
	var prefix := OS.get_cmdline_user_args()[0]
	var records := FileAccess.open(prefix + ".cases", FileAccess.READ)
	var results := FileAccess.open(prefix + ".static", FileAccess.WRITE)
	var world := Node3D.new()
	root.add_child(world)
	AsterRedCanyon.build(world)
	_terrain = world.get_meta(AsterRedCanyon.SAND_STEP)
	var count := 0
	while records.get_position() < records.get_length():
		var pair: Array = records.get_var()
		var row: Array = pair[0]
		var body: Array = row[10][0]
		var bug := CharacterBody3D.new()
		bug.collision_layer = body[5]
		bug.collision_mask = body[6]
		bug.safe_margin = row[10][1]
		var capsule := CapsuleShape3D.new()
		capsule.radius = body[11][0]
		capsule.height = body[11][1]
		var node := CollisionShape3D.new()
		node.shape = capsule
		node.transform = _pose(body[12])
		bug.add_child(node)
		bug.transform = _pose(body[13])
		world.add_child(bug)
		await physics_frame
		var copy := _h12_body(bug, 0)
		if copy.slice(11) != body.slice(11) or copy.slice(5, 8) != body.slice(5, 8) or bug.safe_margin != row[10][1]:
			push_error("Wadi: capsule reconstruction differs")
			quit(1)
			return
		var dy := maxf(0., row[10][2] - bug.global_position.y)
		var short := _h11_check(bug, .05, .1)
		var upper := _h11_check(bug, dy + .50, dy + 1.)
		results.store_var([row[0], row[1], row[2], row[3], row[4], row[5], copy, pair[1][0],
			pair[1][1], pair[1].slice(2), row.slice(11), short, upper])
		count += 1
		bug.free()
	results.close()
	records.close()
	world.free()
	print("HQ12 Wadi static cases ", count)
	quit(0)
