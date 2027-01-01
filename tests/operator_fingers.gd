extends "res://tests/operator_fit.gd"
# --headless --fixed-fps 60 --script tests/operator_fingers.gd -- --automated --settings-file FILE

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
	for mode in [Mode.FIRST,Mode.FOLLOW]:
		for id in [Kind.RIFLE, Kind.LMG, Kind.SNIPER, Kind.SHOTGUN, Kind.LAUNCHER]:
			await _ready_at(id,mode,TERRACE)
			await _frames(18)
			var model: Node3D = player._rifle_visual if id == Kind.RIFLE else player.weapon_view._model
			var label := "%s %s" % [Catalog.IDS[id],mode]
			if mode == Mode.FIRST:
				_contacts(id,model,label)
			var initial := _fingers(model)
			var drift := 0.
			var turn := 0.
			var marker := ""
			for i in 84:
				if i == 6: Input.action_press("aim")
				if i == 34:
					if mode == Mode.FIRST and id == Kind.LAUNCHER:
						_sight_clear()
					Input.action_release("aim")
				if i == 55: Input.action_press("forward")
				if i == 73: Input.action_release("forward")
				if i == 82: Input.action_press("fire")
				await _frames(1)
				if i == 82: Input.action_release("fire")
				var now := _fingers(model)
				if id == Kind.LAUNCHER and i == 83:
					_check(player.reload_left > 0. and player.motion.weight(0) > 0.,label+" automatic transfer starts")
				for key: String in now:
					# Only the trigger finger can take up slack. The bolt
					# hand deliberately leaves the grip after an SV shot.
					if i >= 82 and (key.ends_with("IndexR") or (key.ends_with("R") and id == Kind.SNIPER)):
						continue
					# The single-shot launcher is already reloading one tick
					# after discharge. Its left glove starts to leave the tube.
					if id == Kind.LAUNCHER and key.ends_with("L") and player.reload_left > 0. and player.motion.weight(0) > 0.:
						continue
					var start: Transform3D = initial[key]
					var finish: Transform3D = now[key]
					var mm := start.origin.distance_to(finish.origin)*1000.
					if mm > drift:
						marker = key+"@"+str(i)
						drift = mm
					var a := start.basis.get_rotation_quaternion()
					var b := finish.basis.get_rotation_quaternion()
					turn = maxf(turn,rad_to_deg(a.angle_to(b)))
			print("LOCK ",label," drift=",snappedf(drift,.01)," mm ",marker," turn=",snappedf(turn,.01))
			_check(drift < 1.0 and turn < .15, label+" glove locked through sight, walk and discharge")
			_check(player.magazine == player.magazine_capacity()-1,label+" real shot")
	current_scene = null
	game.free()
	for i in 10:
		await process_frame
		OS.delay_msec(15)
	print("OPERATOR FINGERS checks=",checks," failures=",failures)
	quit(int(failures > 0))


func _fingers(model: Node3D) -> Dictionary:
	var rig := player.view.body.skeleton
	var relative := Transform3D(model.global_basis.orthonormalized(),model.global_position).affine_inverse() * rig.global_transform
	var poses := {}
	for side in ["L","R"]:
		for finger in ["Thumb","Index","Middle","Ring","Little"]:
			for joint in ["","Pip","Tip"]:
				if joint == "Pip" and finger == "Thumb":
					continue
				var key: String = joint+finger+side
				poses[key] = (relative * rig.get_bone_global_pose(player.view.body._bones[key])).orthonormalized()
	return poses


func _contacts(id: int, model: Node3D, label: String) -> void:
	for hand in ["R","L"]:
		# The carbine has a dedicated six-point fore-end test at mm scale.
		if hand == "L" and id == Kind.RIFLE:
			continue
		var part: MeshInstance3D = model.get_node("carbine" if id == Kind.RIFLE else ("Foregrip" if id == Kind.LMG and hand == "L" else "Body"))
		# Use millimetres for short rays so tiny bevels are not
		# discarded by the triangle intersection epsilon.
		var mm_space := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*1000.),Vector3.ZERO)
		var src := []
		src.resize(Mesh.ARRAY_MAX)
		src[Mesh.ARRAY_VERTEX] = mm_space * part.mesh.get_faces()
		var surface := ArrayMesh.new()
		surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,src)
		var tree := surface.generate_triangle_mesh()
		var points := _skin("Arms" if hand == "R" else "LeftSleeve",part.global_transform.affine_inverse())
		for digit in ["Hand","Thumb","Index","Middle","Ring","Little"]:
			if digit == "Index" and hand == "R":
				# Actual TriggerPad and pull are covered by operator_fit.
				continue
			var best := INF
			for key: String in points:
				if not key.ends_with(digit+hand):
					continue
				for q: Vector3 in points[key]:
					for axis in AXES:
						var hit := tree.intersect_segment(q*1000.,q*1000.+axis*5.)
						if hit:
							best = minf(best,(q*1000.).distance_to(hit.position))
			var mm := best * part.global_basis.x.length()
			_check(mm <= 2.5, label+" %s%s gap %.3f mm" % [digit,hand,mm])


func _sight_clear() -> void:
	_check(player.aim_amount > .99,"full launcher aim")
	for sleeve in ["Arms","LeftSleeve"]:
		var points := _skin(sleeve,player.eye.global_transform.affine_inverse())
		var nearest := INF
		for key in points:
			for vertex: Vector3 in points[key]:
				if vertex.z < -player.eye.near:
					nearest = minf(nearest,Vector2(vertex.x,vertex.y).length()/-vertex.z)
		print("SIGHT ",sleeve," clearance degrees=",rad_to_deg(atan(nearest)))
		_check(is_finite(nearest) and nearest > tan(deg_to_rad(2.)),sleeve+" clear of launcher sight")
