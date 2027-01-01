extends "res://tests/bridge_shift.gd"
# Run a whole gesture cycle in the real room. Bones alone cannot detect
# detached fabric or a fingertip on the far side of the glass.
const Fleet := preload("res://scripts/fleet_config.gd")
const PERIOD := 456

class Cloth:
	var rig: Skeleton3D
	var part: MeshInstance3D
	var bones := PackedInt32Array()
	var skin: Array[Transform3D] = []
	var vertices := PackedVector3Array()
	var joints := PackedInt32Array()
	var weights := PackedFloat32Array()
	var soles := [PackedInt32Array(),PackedInt32Array()]
	var seam := [PackedInt32Array(),PackedInt32Array()]
	var glove := PackedInt32Array()
	var other := PackedInt32Array()
	var gloves := [PackedInt32Array(),PackedInt32Array()]

	func _init(body) -> void:
		rig = body.skeleton
		part = body.model.find_children("*","MeshInstance3D",true,false)[0]
		for i in part.skin.get_bind_count():
			bones.append(rig.find_bone(part.skin.get_bind_name(i)))
			skin.append(Transform3D.IDENTITY)
		for s in part.mesh.get_surface_count():
			var material := part.mesh.surface_get_material(s).resource_name
			var data := part.mesh.surface_get_arrays(s)
			var pos: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
			var binds: PackedInt32Array = data[Mesh.ARRAY_BONES]
			var influence: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
			for i in pos.size():
				var p := pos[i]
				if p.y<.024:
					soles[int(p.x>0.)].append(vertices.size())
				elif material not in ["fatigue","KZ-05 technical glove"]:
					continue
				elif material == "fatigue":
					if p.y<1.431 or p.y>1.494 or absf(p.x)>.16 or absf(p.x)<.12 or absf(p.z)>.035:
						continue
					seam[int(p.x>0.)].append(vertices.size())
				else:
					gloves[int(p.x>0.)].append(vertices.size())
					if p.y<.891:
						if p.x>0.:
							glove.append(vertices.size())
						else:
							other.append(vertices.size())
				vertices.append(p)
				for k in range(i*4,i*4+4):
					joints.append(binds[k])
					weights.append(influence[k])

	func deform() -> void:
		for i in bones.size():
			skin[i] = rig.get_bone_global_pose(bones[i])*part.skin.get_bind_pose(i)

	func at(index: int) -> Vector3:
		var v := Vector3.ZERO
		for i in range(index*4,index*4+4):
			v += (skin[joints[i]]*vertices[index])*weights[i]
		return v


	# The map stands on a raised skirt. Sample the highest walkable
	# surface at the boot itself, with the same mask as the moving body.
	func clearance(body: CharacterBody3D, side: int) -> float:
		var bottom := Vector3.INF
		for id in soles[side]:
			var p := rig.global_transform*at(id)
			if p.y<bottom.y:
				bottom = p
		if not bottom.is_finite():
			return INF
		var hit := AsterArt.ray(body.get_world_3d(), bottom+Vector3.UP*.1,
			bottom-Vector3.UP*.2,body.collision_mask,false,[body.get_rid()])
		return INF if hit.is_empty() else bottom.y-hit.position.y


	# Compare the two facing glove surfaces in the chest frame. Project
	# onto 3 mm cells so a folded finger cannot disappear into the other hand.
	func clasp_depth(frame: Transform3D) -> float:
		var outer := {}
		var gap := INF
		for side in 2:
			for id in gloves[side]:
				var p := frame*at(id)
				var key := Vector2i((Vector2(p.x,p.y)/.003).round())
				if side == 0:
					outer[key] = maxf(outer.get(key,-INF),p.z)
				elif outer.has(key):
					gap = minf(gap,p.z-outer[key])
		return gap


func _run() -> void:
	if not await _setup():
		return
	player.input_enabled = false
	camera.global_position = Vector3(15.05,17.42,6.69)
	camera.look_at(Vector3(15.05,17.1,4.62))
	camera.make_current()
	if DisplayServer.get_name()=="headless":
		for slot in [10,11,12,13,14]:
			var officer: Dictionary = game.garrison.roster[slot]
			officer.view = preload("res://scripts/garrison_view.gd").new()
			officer.view.setup(game,officer.body,slot)
	for step in 20:
		await physics_frame
	if not capture.is_empty():
		# Preview feeds update one at a time. Flush each before looking
		# at the seam against a bright, moving background.
		camera.global_position = Vector3(14.62,17.42,3.98)
		camera.fov = 66.
		camera.look_at(Fleet.RACK)
		for index in game.recon.station.previews.size():
			game.recon.station.tick(1.,camera,false)
			RenderingServer.force_draw(false,Tick)
	camera.fov = 50.
	_picture("standing",Vector3(14.9,17.33,4.52),Vector3(12.96,17.,3.98))
	_picture("hands",Vector3(13.71,17.18,3.98),Vector3(13.09,17.18,3.98))
	_picture("elbow",Vector3(13.55,17.29,4.60),Vector3(13.02,17.27,4.12))
	_picture("elbow2",Vector3(13.43,17.23,3.26),Vector3(13.06,17.30,3.80))
	camera.fov = 52.
	_picture("pair",Vector3(15.05,17.49,7.23),Vector3(14.86,17.06,4.62))
	camera.fov = 35.
	_picture("profile",Vector3(15.08,17.54,6.18),Vector3(15.12,17.38,4.61))
	_picture("shoulder",Vector3(13.71,17.46,4.91),Vector3(12.99,17.4,4.11))
	_picture("back",Vector3(13.70,17.45,5.),Vector3(15.04,17.4,4.63))
	_picture("near",Vector3(13.50,17.43,4.28),Vector3(12.96,17.47,4.12))
	_picture("side",Vector3(12.88,17.36,5.47),Vector3(12.74,17.44,4.06))
	_picture("top",Vector3(14.33,18.42,5.81),Vector3(15.23,17.46,4.62))
	_picture("desk",Vector3(16.93,17.76,6.99),Vector3(16.64,17.,8.42))
	_picture("seated",Vector3(19.77,17.15,8.48),Vector3(18.31,17.,8.48))
	_picture("low",Vector3(13.54,17.14,3.35),Vector3(12.88,17.51,3.82))
	camera.fov = 46.
	_picture("front",Vector3(16.74,17.71,5.51),Vector3(15.05,17.23,4.62))
	game.set_physics_process(false)
	for slot in [10,11,12,13,14]:
		await _cycle(slot)
	failures += await Close.finish(self,game)
	print("UNIFORM checks=",checks," failures=",failures)
	quit(int(failures>0))


func _cycle(slot: int) -> void:
	var m: Dictionary = game.garrison.roster[slot]
	var view = m.view
	var rig = view.rig
	var cloth := Cloth.new(rig)
	# Keep the sampled post in the near field even between captures.
	camera.global_position = m.pos + (Vector3(0.,1.24,1.43) if slot<12 else Vector3(.94,1.14,-.91))
	camera.look_at(m.pos+Vector3.UP*(1.17 if slot<12 else .79))
	camera.make_current()
	for step in 24:
		view.tick(Tick,&"work",game.garrison.looks[slot],0.,step*Tick)
	_check(view._last==&"work" and m.at,"working post "+str(slot))
	_check(cloth.seam[0].size()>5 and cloth.seam[1].size()>5 and cloth.glove.size()>50,"skinned samples")
	var clasp := Vector2(INF,-INF)
	var sole_gap := Vector2(INF,-INF)
	var arm_error := 0.
	var gaze := Vector2(INF,-INF)
	var behind := true
	var keys := Vector2(INF,INF)
	var lifted := Vector2.ZERO
	var tabletop := INF
	var excursion := 0.
	var shoulder := 0.
	var knee := 0.
	var min_reach := 1.
	var max_reach := 0.
	var extended := false
	var relaxed := false
	var n := PERIOD if slot<12 else 132
	for step in n:
		view.tick(Tick,&"work",game.garrison.looks[slot],0.,step*Tick)
		if slot<12 and step%3:
			continue
		cloth.deform()
		var local: Transform3D = rig._carrier.affine_inverse()
		for i in 2:
			var side := "L" if i==0 else "R"
			if slot<12 and step%60==0:
				var clearance := cloth.clearance(m.body,i)
				sole_gap.x = minf(sole_gap.x,clearance)
				sole_gap.y = maxf(sole_gap.y,clearance)
			var joint := cloth.rig.get_bone_global_pose(rig._bones["Upper"+side])
			shoulder = maxf(shoulder,rig._rest["Upper"+side].origin.y - (local*joint.origin).y)
			var elbow := cloth.rig.get_bone_global_pose(rig._bones["Lower"+side]).origin
			var wrist := cloth.rig.get_bone_global_pose(rig._bones["Hand"+side]).origin
			arm_error = maxf(arm_error,absf(joint.origin.distance_to(elbow)-rig._upper_length[i]))
			arm_error = maxf(arm_error,absf(elbow.distance_to(wrist)-rig._lower_length[i]))
			if slot==10:
				var p := local*wrist
				var e := local*elbow
				behind = behind and p.z>.175 and p.y<1.16 and p.y>1.0 and absf(p.x)<.125
				behind = behind and e.z>.10 and e.y<1.36 and absf(e.x)>.221 and absf(e.x)<.325
			var rib := 0.
			for id in cloth.seam[i]:
				var v := local*cloth.at(id)
				rib = maxf(rib,Vector2(v.x/.19,v.z/.118).length())
			excursion = maxf(excursion,rib)
			if slot<12:
				var thigh := cloth.rig.get_bone_global_pose(rig._bones["Thigh"+side]).origin
				var shin := cloth.rig.get_bone_global_pose(rig._bones["Shin"+side]).origin
				var ankle := cloth.rig.get_bone_global_pose(rig._bones["Foot"+side]).origin
				knee = maxf(knee,rad_to_deg((shin-thigh).angle_to(ankle-shin)))
		if slot>=12:
			for i in 2:
				var lowest := INF
				for id in (cloth.glove if i else cloth.other):
					var pos := cloth.rig.global_transform*cloth.at(id)
					lowest = minf(lowest,pos.y-16.7895)
				keys[i] = minf(keys[i],lowest)
				lifted[i] = maxf(lifted[i],lowest)
			continue
		if slot==10:
			var yaw: float = rig._face.get_euler().y
			gaze = Vector2(minf(gaze.x,yaw),maxf(gaze.y,yaw))
			if step%90==0:
				var gap := cloth.clasp_depth(local)
				clasp = Vector2(minf(clasp.x,gap),maxf(clasp.y,gap))
			continue
		for id in cloth.glove:
			var p := cloth.rig.global_transform*cloth.at(id)
			if Vector2(p.x-16.64,p.z-4.616).length()<1.15:
				tabletop = minf(tabletop,p.y-17.14)
		max_reach = maxf(max_reach,rig.indicate)
		min_reach = minf(min_reach,rig.indicate)
		if rig.indicate>.999 and not extended or rig.indicate<.001 and not relaxed:
			var tag := ("reach" if rig.indicate>.5 else "rest")+str(slot)
			extended = extended or rig.indicate>.5
			relaxed = relaxed or rig.indicate<.5
			# Submit updated skin buffers before capturing this phase.
			await process_frame
			camera.fov = 45.
			_picture(tag,Vector3(15.08,17.54,6.18),Vector3(15.12,17.38,4.61))
	print("POST ",slot," seam=",excursion," shoulder=",shoulder," knee=",knee," arm_error=",arm_error)
	_check(arm_error<.0001,"upper and lower arm lengths "+str(slot))
	if slot<12:
		print("BOOTS ",slot," clearance=",sole_gap)
		_check(sole_gap.x>=-.001 and sole_gap.y<.005,"both soles on deck "+str(slot))
		_check(shoulder<.034 and knee<18.,"standing alignment "+str(slot))
	_check(excursion<1.,"cloth under yoke "+str(slot))
	if slot>=12:
		print("KEYS ",slot," clearance=",keys," raised=",lifted)
		_check(keys.x>=0. and keys.y>=0. and keys.x<.006 and keys.y<.006,"keys "+str(slot))
		_check(lifted.x>.008 and lifted.y>.008,"alternating "+str(slot))
	if slot==10:
		print("WATCH clasp=",clasp," yaw=",gaze)
		_check(behind and gaze.y-gaze.x>.43,"look across feeds with hands behind belt")
		_check(clasp.x>-.002 and clasp.y<.006,"gloves rest together")
	if slot==11:
		_check(min_reach<.01 and max_reach>.99,"gesture range "+str(slot))
		_check(tabletop>0. and tabletop<.17,"indicating above the map")
