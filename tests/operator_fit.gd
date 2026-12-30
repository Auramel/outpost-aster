extends "res://tests/operator_contact.gd"
# --headless --fixed-fps 60 --script tests/operator_fit.gd -- --automated --settings-file FILE
# Sample simulated inputs on the live game clock. Distances below are millimetres.

const AXES := [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]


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
	for id in [Kind.RIFLE, Kind.LMG, Kind.SNIPER, Kind.SHOTGUN, Kind.LAUNCHER]:
		await _ready_at(id, Mode.FIRST, TERRACE)
		var count := player.magazine
		var start := _grip(id, "rest")
		Input.action_press("fire")
		await _frames(1)
		Input.action_release("fire")
		var shot := _grip(id, "fire")
		_check(player.magazine == count - 1 and player.trigger_pull > .95 and not shot.is_equal_approx(start),
			"trigger moves on accepted shot "+Catalog.IDS[id])
		if id == Kind.LAUNCHER:
			var rocket := player.weapon_view._rocket
			for phase in [.32,.39,.45,.48]:
				await _frames(maxi(0, ceili(60.*(player.reload_left - (1.-phase)*player._reload_duration))))
				_check(rocket.visible and player.magazine == 0 and player.weapon_view.rocket_hold > .99, "rocket carried %.2f" % phase)
				# Skinned glove in rocket space. The shank radius is 30 mm,
				# the rear lip 32 mm and its end face lies at x = 145 mm.
				var glove := _skin("LeftSleeve",rocket.global_transform.affine_inverse())
				var pads := {}
				var clearance := INF
				var tail := INF
				for marker: String in glove:
					if not marker.ends_with("L") or marker.begins_with("Lower") or marker.begins_with("Upper"):
						continue
					var near := INF
					for p: Vector3 in glove[marker]:
						if p.x < -.145:
							continue
						var radius := Vector2(p.y,p.z).length()
						var outer := .032 if p.x > .110 else .030 if p.x >= -.069 else lerpf(.020,.030,smoothstep(-.123,-.073,p.x))
						clearance = minf(clearance, maxf(radius - outer, p.x - .145))
						if p.x >= -.09 and radius <= .035:
							tail = minf(tail, absf(p.x))
						if p.x <= .145:
							near = minf(near, radius)
					if near < .09:
						pads[marker] = snappedf(near*1000.,.1)
				print("CRADLE ",phase," ",pads," clearance mm ",snappedf(clearance*1000.,.1))
				_check(clearance >= -.003, "glove clears rocket core %.2f" % phase)
				for pad in ["HandL","TipThumbL","TipIndexL","TipMiddleL","TipRingL","TipLittleL"]:
					_check(pads.get(pad, INF) <= 35., "rocket contact %s %.2f" % [pad, phase])
				_check(tail < .035, "supported across the middle %.2f" % phase)
			await _frames(ceili(60.*player.reload_left)+4)
			_check(player.magazine == 1 and not rocket.visible and rocket.position.x-player.weapon_view.ROUND_HALF > player.weapon_view._mouth.x, "rocket loaded")
			# The external camera has a different presentation of the tube.
			await _ready_at(id, Mode.FOLLOW, TERRACE)
			_grip(id,"F2 rest")
			Input.action_press("fire")
			await _frames(1)
			Input.action_release("fire")
			_grip(id,"F2 fire")
			await _frames(ceili(60.*player.reload_left)+4)
			continue
		await _frames(40)
		_physical(KEY_R,true)
		await _frames(3)
		_physical(KEY_R,false)
		if player.reload_left <= 0.:
			_check(false,"reload "+Catalog.IDS[id])
			continue
		var ex = player.view.exchange
		var incoming: MeshInstance3D = player.weapon_view._magazine
		if id == Kind.RIFLE:
			incoming = player._rifle_magazine.get_node("MagazineMesh")
		var right: bool = id in [Kind.RIFLE,Kind.LMG]
		var clip := player.motion._reload
		var frames := [70.,85.,117.] if id == Kind.LMG else [27.,37.,56.]
		if id == Kind.SHOTGUN:
			frames = [19.,28.,50.]
		elif id == Kind.SNIPER:
			frames = [30.,40.,60.]
		for i in frames.size():
			var phase: float = frames[i]*clip.step/clip.length
			await _frames(maxi(0, ceili(60.*(player.reload_left - (1.-phase)*player._reload_duration))))
			var progress := 1. - player.reload_left/player._reload_duration
			_check(ex.active == (i > 0) and ex.outgoing != incoming and player.magazine == count-1, "magazine exchange "+Catalog.IDS[id])
			if i == 1:
				_check(ex.outgoing.visible and not incoming.is_visible_in_tree() and (id == Kind.LMG or ex._opening > .8), "reach for spare "+Catalog.IDS[id])
				continue
			if id == Kind.LMG and i == 0:
				# The partial PKM take releases the box from the catch.
				# Only the incoming box is lifted into place by hand.
				_check(incoming.is_visible_in_tree() and player.weapon_view._belt.get_parent() == incoming, "old belt stays on original box")
				continue
			var distances := _magazine(incoming,right)
			print("MAG ",Catalog.IDS[id]," at ",progress," ",distances)
			var contacts := 0
			for gap in distances.values():
				if gap <= 2.:
					contacts += 1
			_check(absf(progress-phase) < .02 and contacts >= 2, "two fingers reach magazine %.2f " % phase + Catalog.IDS[id])
		await _frames(ceili(60.*player.reload_left)+4)
		_check(not ex.active and not ex.outgoing.visible and player.magazine == count, "seated "+Catalog.IDS[id])
	await _ready_at(Kind.RIFLE, Mode.FOLLOW, TERRACE)
	player.magazine = 1
	var stored := player.reserve
	Input.action_press("fire")
	await _frames(1)
	Input.action_release("fire")
	await _frames(maxi(0, ceili(60.*(player.reload_left - .64*player._reload_duration))))
	var exchange = player.view.exchange
	var height: float = exchange.outgoing.global_position.y
	await _frames(5)
	_check(exchange.active and exchange.outgoing.visible and exchange.outgoing.global_position.y < height - .04, "empty magazine falls separately")
	player.set_tool(6)
	_check(not exchange.active and not exchange.outgoing.visible and player.magazine == 0 and player.reserve == stored, "cancel hides spent magazine without taking rounds")
	await _ready_at(Kind.RIFLE, Mode.FOLLOW, TERRACE)
	await _frames(35)
	_physical(KEY_Z,true)
	await _frames(2)
	_physical(KEY_Z,false)
	await _frames(8)
	_supports(true, true)
	await _frames(77)
	_check(player.prone, "lying on deck")
	_supports()
	var start := player.global_position
	Input.action_press("forward")
	await _frames(12)
	Input.action_release("forward")
	await _frames(45)
	_check(player.prone and start.distance_to(player.global_position) > .05, "stopped after crawl")
	_supports()
	_physical(KEY_Z,true)
	await _frames(2)
	_physical(KEY_Z,false)
	await _frames(6)
	_supports(true)
	await _frames(63)
	_check(player.view.body._stance == 0. and not player.prone and player.is_on_floor(), "standing again")
	# On this rising patch the old sweep sent the grip behind the operator.
	await _ready_at(Kind.RIFLE, Mode.FREE, Vector3(.0095, -.31, 40.5456))
	_physical(KEY_Z,true)
	await _frames(2)
	_physical(KEY_Z,false)
	await _frames(60)
	for mode in [Mode.FREE, Mode.FOLLOW, Mode.FIRST]:
		player.view.select(mode)
		await _frames(18)
		var local_grip := player.to_local(player._rifle_visual.to_global(player.CARBINE_GRIP))
		print("SLOPE ",mode," grip=",local_grip," retract=",player._weapon_retract)
		_check(player.prone and player.view.third == (mode != Mode.FIRST)
			and local_grip.z < -.10, "grip stays forward on slope %d" % mode)
	current_scene = null
	game.free()
	# Let the audio driver release pending voices even with a fixed physics clock.
	for i in 8:
		await process_frame
		OS.delay_msec(15)
	print("OPERATOR FIT checks=",checks," failures=",failures)
	quit(int(failures > 0))


# Deform imported vertices using all influences. The strongest bind only labels
# each vertex, so the two hands and each finger can be inspected separately.
func _skin(key: String, frame := Transform3D.IDENTITY) -> Dictionary:
	var rig: Skeleton3D = player.view.body.skeleton
	var part := player.view.body.model.find_child(key,true,false) as MeshInstance3D
	var transforms: Array[Transform3D] = []
	var labels := PackedStringArray()
	var points := {}
	for i in part.skin.get_bind_count():
		var bone := rig.find_bone(part.skin.get_bind_name(i))
		labels.append(rig.get_bone_name(bone))
		var pose := rig.global_transform * rig.get_bone_global_pose(bone)
		transforms.append(frame * pose * part.skin.get_bind_pose(i))
	for surface in part.mesh.get_surface_count():
		var data := part.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var ids: PackedInt32Array = data[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
		var stride := ids.size() / vertices.size()
		for i in vertices.size():
			var p := Vector3.ZERO
			var main := i*stride
			for j in range(i*stride,(i+1)*stride):
				if weights[j] > 0.:
					p += (transforms[ids[j]] * vertices[i]) * weights[j]
					if weights[j] > weights[main]:
						main = j
			var bind := labels[ids[main]]
			if not points.has(bind):
				points[bind] = PackedVector3Array()
			points[bind].append(p)
	return points


# Short rays along the local axes give upper bounds on distance to the
# weapon's actual triangles. A miss is not proof of empty space.
func _magazine(part: MeshInstance3D, right := false) -> Dictionary:
	var points := _skin("Arms" if right else "LeftSleeve",part.global_transform.affine_inverse())
	var tree := part.mesh.generate_triangle_mesh()
	var scale := part.global_basis.x.length()
	var gaps := {}
	for finger in ["Index","Middle","Ring","Little","Thumb"]:
		var best := INF
		for label: String in points:
			if not label.ends_with(finger+("R" if right else "L")):
				continue
			for p: Vector3 in points[label]:
				for axis in AXES:
					var hit := tree.intersect_segment(p, p+axis*(.025/scale))
					if hit:
						best = minf(best,p.distance_to(hit.position))
		gaps[finger] = best * scale * 1000.
	return gaps


func _grip(id: int, state: String) -> Basis:
	var trigger := player.trigger_pad().get_parent_node_3d() as MeshInstance3D
	var points := _skin("Arms",trigger.global_transform.affine_inverse())
	var nearest := INF
	var pad_gap := INF
	var pad := player.trigger_pad().position
	var vertices := trigger.mesh.get_faces()
	for label: String in points:
		if label.ends_with("IndexR"):
			for p: Vector3 in points[label]:
				pad_gap = minf(pad_gap,p.distance_squared_to(pad))
				for q in vertices:
					nearest = minf(nearest,p.distance_squared_to(q))
	var scale := trigger.global_basis.x.length()*1000.
	var gap := sqrt(nearest)*scale
	var marker := sqrt(pad_gap)*scale
	print("TRIGGER %s %s nearest vertices %.3f marker %.3f" % [Catalog.IDS[id],state,gap,marker])
	_check(gap <= 3. and marker <= 9., "index tracks trigger "+Catalog.IDS[id]+" "+state)
	if id == Kind.LAUNCHER:
		var tube := player.weapon_view._model.get_node("Tube") as Node3D
		for key in ["Arms","LeftSleeve"]:
			var glove := _skin(key,tube.global_transform.affine_inverse())
			var radius := INF
			for label: String in glove:
				if label.begins_with("Upper") or label.begins_with("Lower"):
					continue
				for p: Vector3 in glove[label]:
					if -.458 < p.x and p.x < .405:
						radius = minf(radius,Vector2(p.y,p.z).length())
			# Nominal unscaled tube radius 45 mm. Allow 0.5 mm for the faceted surface.
			print("RG4 ",key," ",state," local radius=",1000.*radius)
			_check(is_finite(radius) and radius >= .0445, "outside tube "+key+" "+state)
	return trigger.basis


func _supports(transition := false, stepping_back := false) -> void:
	# Only use this fixture where the two boots and chest share one level deck.
	for offset: Vector3 in [Vector3(-.3,0.,1.24),Vector3(.3,0.,1.24),Vector3(0.,0.,-.25)]:
		var p := player.to_global(offset)
		var hit := AsterArt.ray(player.get_world_3d(),p+Vector3.UP*.66,p-Vector3.UP,
			player.collision_mask,false,[player.get_rid()])
		_check(not hit.is_empty() and absf(hit.position.y - TERRACE.y) < .0001,"flat deck under body")
	var low := {}
	var parts := ["Lowerbody"] if transition else ["Lowerbody","Cuirass","LeftSleeve","Arms"]
	for part in parts:
		var mesh := _skin(part)
		for label: String in mesh:
			var minimum := INF
			for v: Vector3 in mesh[label]:
				minimum = minf(minimum,v.y)
			low[label] = minf(low.get(label,INF),1000.*(minimum - TERRACE.y))
	low.FootL = minf(low.FootL,low.ToeL)
	low.FootR = minf(low.FootR,low.ToeR)
	print("BOOTS transition %s R %.2f L %.2f" % [transition,low.FootR,low.FootL])
	if stepping_back:
		_check(absf(low.FootR) <= 6. and low.FootL > 20. and low.FootL < 62., "rear foot steps back while front boot bears weight")
	else:
		_check(maxf(absf(low.FootR),absf(low.FootL)) <= 6., "both boots on deck")
	if not transition:
		var right := minf(low.ElbowR,minf(low.UpperR,low.LowerR))
		var left := minf(low.ElbowL,minf(low.UpperL,low.LowerL))
		print("PRONE elbows R %.2f L %.2f chest %.2f" % [right,left,low.Chest])
		_check(maxf(absf(right),absf(left)) <= 6., "both elbows on deck")
		_check(absf(low.Chest) <= 12., "chest on deck")
