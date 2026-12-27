extends "res://tests/operator_contact.gd"
# --headless --fixed-fps 60 --script tests/operator_walk.gd -- --automated --settings-file FILE

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not ("--automated" in args and "--settings-file" in args):
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	Controls.install(Controls.DEFAULTS)
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	await _frames(8)
	var platform := AsterArt.collider(game,Vector3(80.,.2,80.),Vector3(0.,79.9,0.),AsterArt.SOLID)
	await _ready_at(Kind.RIFLE, Mode.FREE, platform.global_position + Vector3.UP*.135)
	await _frames(20)
	var rig := player.view.body.skeleton
	var previous := [Vector3.INF,Vector3.INF]
	var soles := _soles()
	_check(not soles[0].is_empty() and not soles[1].is_empty(), "both soles carry rigid vertices")
	_check(not soles[2].is_empty() and not soles[3].is_empty(), "both forefeet carry tread")
	var support := [0,0]
	var samples := [0,0]
	var extended := [0,0]
	var last_flex := [0.,0.]
	var change := [0.,0.]
	var pelvis := rig.get_bone_global_pose(rig.find_bone("Pelvis")).origin
	var hip_step := 0.
	var narrowest := INF
	var widest := 0.
	var minimum := 180.
	var roll := [0.,0.]
	var plants := [0,0]
	var peak := [0.,0.]
	var steps := [0,0]
	var sounds := [0,0]
	var last_half := 0.
	var old_events := 0
	for tick in 258:
		match tick:
			2: Input.action_press("forward")
			92: Input.action_press("sprint")
			161: Input.action_release("forward")
			162: Input.action_release("sprint")
			200: Input.action_press("left")
			238: Input.action_release("left")
		await _frames(1)
		var stage := 0 if tick < 92 else 1
		var cruising := (tick >= 33 and tick < 90) or (tick >= 117 and tick < 160)
		var half := fposmod(player.view.body._step, PI)
		var events: int = player.movement_audio.metrics.totals.get(&"events",0)
		if cruising:
			steps[stage] += int(half < last_half)
			sounds[stage] += events-old_events
		last_half = half
		old_events = events
		var next := rig.get_bone_global_pose(rig.find_bone("Pelvis")).origin
		hip_step = maxf(hip_step,absf(next.y-pelvis.y))
		pelvis = next
		var width := 0.
		var lowest := INF
		for i in 2:
			var suffix := "R" if i == 0 else "L"
			var hip := rig.get_bone_global_pose(rig.find_bone("Thigh"+suffix)).origin
			var knee := rig.get_bone_global_pose(rig.find_bone("Shin"+suffix)).origin
			var index := rig.find_bone("Foot"+suffix)
			var boot := rig.get_bone_global_pose(index)
			var world := rig.to_global(boot.origin)
			width += boot.origin.x * (1. if i == 0 else -1.)
			if cruising:
				var flex := rad_to_deg((knee-hip).angle_to(boot.origin-knee))
				minimum = minf(minimum,flex)
				if samples[stage] > 0:
					change[stage] = maxf(change[stage],absf(flex-last_flex[i]))
				last_flex[i] = flex
				extended[stage] += int(absf(boot.origin.z) > .40)
				var shoe := rig.global_transform * boot
				for point in soles[i]:
					lowest = minf(lowest,(shoe*point).y-80.)
				peak[stage] = maxf(peak[stage],flex)
				var toe := rig.global_transform * rig.get_bone_global_pose(rig.find_bone("Toe"+suffix))
				for point in soles[i+2]:
					lowest = minf(lowest,(toe*point).y-80.)
				var sole := boot.basis * rig.get_bone_global_rest(index).basis.inverse()
				roll[stage] = maxf(roll[stage],sole.z.y)
				# The loaded ankle stays fixed on a level deck during stance.
				if world.y < 80.14 and world.distance_to(previous[i]) < .002:
					plants[i] += 1
			if tick == 199:
				_check(world.distance_to(previous[i]) < .002 and world.y < 80.14, "settled boot "+suffix)
			previous[i] = world
		if cruising:
			samples[stage] += 1
			support[stage] += int(lowest <= .003 and lowest >= -.003)
		narrowest = minf(narrowest,width)
		if tick >= 200:
			widest = maxf(widest,width)
		if tick == 90 or tick == 160:
			_check(player.sprinting == (stage == 1) and player.velocity.length() > 3., "moving at requested gait")
			_check(plants.min() >= 2, "both ankles plant "+str(plants))
			plants.fill(0)
			# Flight is expected at speed. Avoid hovering at the end of
			# the leg's reach and snapping the knee back on touchdown.
			_check(support[stage] >= samples[stage]*(.46 if stage == 0 else .38), "stance duration at speed")
			_check(extended[stage] < .25*(2*samples[stage]), "less than one quarter of ankle samples beyond 40 cm")
			_check(change[stage] < (19. if stage == 0 else 23.), "controlled knee bend at 60 Hz")
	for stage in 2:
		_check(steps[stage] >= 3 and absi(steps[stage]-sounds[stage]) <= 1, "contacts match footstep cadence %d" % stage)
	print("FOOTFALL walk/sprint steps=",steps," events=",sounds)
	print("SUPPORT walk/sprint=", support, " of ", samples, " extended ankles=",extended," max knee step=",change)
	_check(hip_step < .04, "no sudden pelvis height change")
	print("STRAFE widest stance=",widest)
	_check(widest > .35 and widest < .76,"no wide split while braking sideways")
	_check(narrowest > .14, "sidestep keeps ankles on their own side")
	_check(minimum > 12., "no knee lock")
	_check(peak[0] > 65. and peak[1] > peak[0]+8., "greater sprint recovery")
	_check(roll[0] > .36 and roll[1] > roll[0]+.08, "heel rises on push-off")
	print("GAIT max hip step=",hip_step," ankle spacing=",narrowest," min knee=",minimum," peak=",peak," roll=",roll)
	await _frames(32)
	player.view.select(Mode.FOLLOW)
	await _slow_contact(soles,true)
	await _frames(36)
	await _slow_contact(soles,false)
	current_scene = null
	game.free()
	for i in 8:
		await process_frame
		OS.delay_msec(15)
	print("OPERATOR WALK checks=",checks," failures=",failures)
	quit(int(failures > 0))

# Collect rigid sole vertices once in foot bind space. An ankle rises during
# toe-off even while the boot is still in contact with the floor.
func _soles() -> Array[PackedVector3Array]:
	var part := player.view.body.model.find_child("Lowerbody",true,false) as MeshInstance3D
	var soles: Array[PackedVector3Array] = [PackedVector3Array(),PackedVector3Array(),PackedVector3Array(),PackedVector3Array()]
	var names := [&"FootR",&"FootL",&"ToeR",&"ToeL"]
	for surface in part.mesh.get_surface_count():
		var data := part.mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var ids: PackedInt32Array = data[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
		var stride := ids.size()/points.size()
		for j in points.size():
			if points[j].y > .035:
				continue
			for i in range(j*stride,(j+1)*stride):
				if weights[i] > .999:
					var side := names.find(part.skin.get_bind_name(ids[i]))
					if side >= 0:
						soles[side].append(part.skin.get_bind_pose(ids[i])*points[j])
	return soles


func _slow_contact(soles: Array[PackedVector3Array], turning: bool) -> void:
	var rig := player.view.body.skeleton
	var feet := [rig.find_bone("FootR"),rig.find_bone("FootL"),rig.find_bone("ToeR"),rig.find_bone("ToeL")]
	var origin := player.global_position
	var heading := player.global_rotation.y
	var lifts := [0.,0.]
	var gap := 0.
	var misses := 0
	if not turning:
		Input.action_press("crouch")
		Input.action_press("aim")
		await _frames(24)
		Input.action_press("forward")
	for tick in 120:
		if turning:
			player.look(Vector2((.042 if tick < 60 else -.042)/player.sensitivity,0.))
		elif tick == 96:
			Input.action_release("forward")
		await _frames(1)
		if tick == 59:
			if turning:
				_check(absf(angle_difference(heading,player.global_rotation.y)) > 2. and origin.distance_to(player.global_position) < .01, "turn in place")
			else:
				_check(player.crouching and player.velocity.length() > 1. and player.velocity.length() < 3., "slow crouched step")
		var lowest := INF
		for i in 2:
			var foot := rig.global_transform * rig.get_bone_global_pose(feet[i])
			var shoe := INF
			for v in soles[i]:
				shoe = minf(shoe,(foot*v).y - 80.)
			var toe := rig.global_transform * rig.get_bone_global_pose(feet[i+2])
			for v in soles[i+2]:
				shoe = minf(shoe,(toe*v).y - 80.)
			lifts[i] = maxf(lifts[i],shoe)
			lowest = minf(lowest,shoe)
		gap = maxf(gap,lowest)
		if lowest > .003:
			misses += 1
	Input.action_release("aim")
	Input.action_release("crouch")
	var label := "turn" if turning else "crouch"
	print("SUPPORT ",label," missing frames=",misses," max gap mm=",gap*1000.," lifts=",lifts)
	_check(misses == 0 and lifts.min() > .015, label+" plants one boot while the other advances")
