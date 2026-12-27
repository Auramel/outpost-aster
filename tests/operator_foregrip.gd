extends "res://tests/operator_fit.gd"
# --headless --fixed-fps 60 --script tests/operator_foregrip.gd -- --automated --settings-file FILE

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var profile := args.find("--settings-file")+1
	if not "--automated" in args or profile <= 0 or profile >= args.size():
		quit(2)
		return
	AsterSettings.config_path = args[profile]
	Controls.install(Controls.DEFAULTS)
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	await _frames(8)
	await _ready_at(Kind.RIFLE, Mode.FIRST, TERRACE)
	var body: MeshInstance3D = player._rifle_visual.get_node("carbine")
	# Scale to millimetres before short segment tests. The small vent bevels
	# otherwise fall below the intersection tolerance of the triangle mesh.
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	var mm := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*1000.),Vector3.ZERO)
	data[Mesh.ARRAY_VERTEX] = mm * body.mesh.get_faces()
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	var tree := surface.generate_triangle_mesh()
	_forend("rest",body,tree)
	var count := player.magazine
	Input.action_press("fire")
	await _frames(1)
	Input.action_release("fire")
	_check(player.magazine == count-1 and player.trigger_pull > .95,"accepted shot")
	_forend("fire",body,tree)
	await _frames(40)
	_physical(KEY_R,true)
	await _frames(3)
	_physical(KEY_R,false)
	_check(player.reload_left > 0.,"reload started")
	await _frames(ceili(60.*player.reload_left)+6)
	_forend("return",body,tree)
	player.view.select(Mode.FOLLOW)
	await _frames(15)
	_forend("follow",body,tree)
	current_scene = null
	game.free()
	for i in 8:
		await process_frame
		OS.delay_msec(15)
	print("OPERATOR FOREGRIP checks=",checks," failures=",failures)
	quit(int(failures > 0))


func _forend(state: String, body: MeshInstance3D, tree: TriangleMesh) -> void:
	_check(player.carbine_grasp == 0.,state+" released magazine")
	var glove := _skin("LeftSleeve",player._rifle_visual.global_transform.affine_inverse())
	var to_mesh := body.transform.affine_inverse()
	var gaps := {}
	for digit: String in ["HandL","IndexL","MiddleL","RingL","LittleL","ThumbL"]:
		var near := INF
		for label: String in glove:
			if not label.ends_with(digit):
				continue
			for p: Vector3 in glove[label]:
				# Check the underside for the palm and opposite walls for the fingers.
				if p.z < -.66 or p.z > -.46:
					continue
				if digit == "HandL":
					if p.y > -.018:
						continue
				elif (p.x if digit != "ThumbL" else -p.x) < .02 or p.y < .01:
					continue
				var sample := (to_mesh*p)*1000.
				for axis in AXES:
					var hit := tree.intersect_segment(sample,sample+axis*4.)
					if hit:
						near = minf(near,sample.distance_to(hit.position))
		gaps[digit] = snappedf(near * body.global_basis.x.length(),.01)
		_check(gaps[digit] <= 1., state+" fore-end contact "+digit)
	print("FOREGRIP ",state," gaps (mm) ",gaps)
