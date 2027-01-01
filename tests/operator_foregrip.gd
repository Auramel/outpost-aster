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
	for id in [Kind.RIFLE, Kind.LMG]:
		await _ready_at(id, Mode.FIRST, TERRACE)
		var frame: Node3D = player._rifle_visual if id == Kind.RIFLE else player.weapon_view
		var steel: MeshInstance3D = frame.get_node("carbine") if id == Kind.RIFLE else frame._model.get_node("Body")
		var front: MeshInstance3D = steel if id == Kind.RIFLE else frame._model.get_node("Foregrip")
		var support := _surface(frame,front)
		var grip := _surface(frame,steel) if front != steel else support
		var key: String = Catalog.IDS[id]
		var reference := _pose_in(frame)
		_patch(key+" support",frame,support,true)
		_patch(key+" grip",frame,grip,false)
		_grip(id,"rest")
		_physical(KEY_W,true)
		_physical(KEY_SHIFT,true)
		await _frames(34)
		_check(player.view.body._sprint > .4,key+" sprint")
		_slip(key+" sprint",frame,reference)
		_physical(KEY_SHIFT,false)
		_physical(KEY_W,false)
		await _frames(10)
		Input.action_press("aim")
		await _frames(7)
		_slip(key+" raise",frame,reference)
		await _frames(24)
		_check(player.aim_amount > .95,key+" aimed")
		_slip(key+" aim",frame,reference)
		var count := player.magazine
		Input.action_press("fire")
		await _frames(1)
		Input.action_release("fire")
		_check(player.magazine == count-1 and player.trigger_pull > .95,key+" accepted shot")
		_slip(key+" fire",frame,reference)
		_grip(id,"fire")
		_patch(key+" fire support",frame,support,true)
		_patch(key+" fire grip",frame,grip,false)
		Input.action_release("aim")
		await _frames(40)
		_physical(KEY_R,true)
		await _frames(3)
		_physical(KEY_R,false)
		_check(player.reload_left > 0.,key+" reload started")
		var exchange := false
		var lid := false
		while player.reload_left > 0.:
			await _frames(6)
			if not player.motion.loading:
				continue
			# Both current clips exchange magazines with the right hand.
			# The left glove stays on the fore-end, including during pickup.
			var motion: RefCounted = player.motion
			var box: float = motion.transfer.blend(1) if id == Kind.RIFLE else player.weapon_view.feed.grip
			var feed: float = 0. if id == Kind.RIFLE else player.weapon_view.feed.pinch
			var released: bool = motion.weight(1) > .95
			exchange = exchange or (released and box > .95 and motion.transfer.active)
			lid = lid or (released and feed > .95 and absf(motion.action.z) > .95)
			if box > .95 and feed == 0.:
				_slip(key+" box",frame,reference,true,false)
		_check(exchange and (id == Kind.RIFLE or lid),key+" released to reload")
		await _frames(6)
		_slip(key+" return",frame,reference)
		_patch(key+" return support",frame,support,true)
		player.view.select(Mode.FOLLOW)
		await _frames(15)
		_slip(key+" follow",frame,reference)
		_patch(key+" follow support",frame,support,true)
	current_scene = null
	game.free()
	for i in 8:
		await process_frame
		OS.delay_msec(15)
	print("OPERATOR FOREGRIP checks=",checks," failures=",failures)
	quit(int(failures > 0))


# Work in millimetres in the weapon frame, including its uniform scale.
func _millimetres(frame: Node3D) -> Transform3D:
	var mm := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*1000.),Vector3.ZERO)
	return mm*frame.global_transform.orthonormalized().affine_inverse()


func _surface(frame: Node3D, body: MeshInstance3D) -> TriangleMesh:
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = (_millimetres(frame)*body.global_transform)*body.mesh.get_faces()
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	return surface.generate_triangle_mesh()


# A transverse line through a solid grip enters at the outside wall.
# Bound penetration by the nearest exit, including the bevels and base.
func _clearance(tree: TriangleMesh, p: Vector3) -> float:
	var outside := Vector3.RIGHT if p.x >= 0. else Vector3.LEFT
	var wall := tree.intersect_segment(p+outside*80.,p)
	var inside := not wall.is_empty()
	var gap := INF
	for axis in AXES:
		var hit := tree.intersect_segment(p,p+axis*(120. if inside else 3.))
		if hit:
			gap = minf(gap,p.distance_to(hit.position))
		elif inside:
			inside = false
	return -gap if inside else gap


func _patch(state: String, frame: Node3D, tree: TriangleMesh, left: bool) -> void:
	var glove := _skin("LeftSleeve" if left else "Arms",_millimetres(frame))
	var suffix := "L" if left else "R"
	var contact := {}
	var deepest := 0.
	var who := ""
	var phalanges := 0
	for digit: String in ["Hand","Index","Middle","Ring","Little","Thumb"]:
		var samples := {}
		var tip := false
		var joints := {}
		var gap := INF
		for label: String in glove:
			if not label.ends_with(digit+suffix):
				continue
			for p: Vector3 in glove[label]:
				var distance := _clearance(tree,p)
				if distance < deepest:
					deepest = distance
					who = label
				if left and player.weapons.primary == Kind.RIFLE:
					# Keep the original contact bands on the lower rail
					# and opposite cheeks. Check depth outside them too.
					if p.z < -340. or p.z > -236.:
						continue
					if digit == "Hand":
						if p.y > -9.:
							continue
					elif (p.x if digit != "Thumb" else -p.x) < 10. or p.y < 5.:
						continue
				gap = minf(gap,absf(distance))
				if absf(distance) <= 2.:
					samples[p.round()] = true
					joints[label] = true
					if label.begins_with("Tip") and (p.x > 5. if left else p.x < -5.):
						tip = true
		if digit == "Index" and not left:
			continue
		var span := 0.
		for p: Vector3 in samples:
			for q: Vector3 in samples:
				span = maxf(span,p.distance_to(q))
		contact[digit] = [samples.size(),snappedf(span,.1),snappedf(gap,.1),joints.size()]
		_check(span > (30. if digit == "Hand" else 4.) and samples.size() >= 3 and gap <= 1., state+" "+digit)
		if digit not in ["Hand","Thumb"]:
			_check(tip,state+" wraps "+digit)
		if digit != "Thumb" and joints.size() >= 2:
			phalanges += 1
	print("PATCH ",state," [cells, span mm, gap mm, joints] ",contact," depth mm ",deepest)
	_check(deepest >= -2.,state+" penetration "+who)
	_check(phalanges >= 2,state+" distributed phalanges")


func _pose_in(frame: Node3D) -> Dictionary:
	var rig := player.view.body.skeleton
	var local := _millimetres(frame)*rig.global_transform
	var points := {}
	for i in rig.get_bone_count():
		var label := String(rig.get_bone_name(i))
		if label.begins_with("Hand") or label.begins_with("Tip"):
			if label == "TipIndexR":
				continue
			var pose := rig.get_bone_global_pose(i)
			points[label] = local * (pose * (Vector3.UP*.017))
	return points


func _slip(state: String, frame: Node3D, reference: Dictionary, left := true, right := true) -> void:
	var current := _pose_in(frame)
	var shift := 0.
	for label: String in current:
		if (left if label.ends_with("L") else right):
			shift = maxf(shift,reference[label].distance_to(current[label]))
	print("SLIP ",state," mm ",shift)
	_check(shift < 1.,state+" stable grip")
