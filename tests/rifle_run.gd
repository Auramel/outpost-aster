extends "res://tests/body_profile.gd"
# --fixed-fps 60 --script tests/rifle_run.gd -- --automated --no-garrison --settings-file FILE [--capture-dir DIR | --stress 1 | --stress 2]
# A-02, 60 Hz. Bounds for the KZ-05 glove with a fixed grip, not a reload.
const METRICS := ["rest_deg", "moving_deg", "twist_deg", "wrist_step_deg", "sleeve_step_deg", "elbow_step_mm"]
const LIMITS := {"L":[30.,40.,18.,14.,16.,60.], "R":[45.,55.,20.,18.,21.,75.]}
var _previous := {}
var _peaks := {}
var _worst_ratio := {}


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--settings-file" not in args or "--no-garrison" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	Controls.install(Controls.DEFAULTS)
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
		root.content_scale_size = Vector2i(1280,720)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		RenderingServer.render_loop_enabled = false
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	await _frames(8)
	observer = Camera3D.new()
	game.add_child(observer)
	var place := Vector3(0.,AsterTerrain.surface_height(0.,26.)+.04,26.)
	var stress := args.find("--stress")
	if stress >= 0:
		# Two independent batches keep the initial stride and breathing phases reproducible.
		if stress+1 >= args.size() or args[stress+1] not in ["1","2"] or not output.is_empty():
			failures += await CloseScene.finish(self,game)
			quit(2)
			return
		var elevations := [-.06,.24,-.35] if args[stress+1] == "1" else [.11,.18,.36]
		for cycle in 12:
			player.effort.reset()
			var lift: float = elevations[cycle/4]
			var speed: float = [.075,.131,.157,.21][cycle%4]
			await _ready_at(Kind.RIFLE,Mode.FIRST,place)
			player.eye.rotation.x = lift
			await _run_turns("F1 %.2f pitch %.3f speed" % [lift,speed],speed)
	else:
		for mode in [Mode.FIRST,Mode.FOLLOW]:
			await _ready_at(Kind.RIFLE,mode,place)
			await _run_turns("F1" if mode == Mode.FIRST else "F2")
		await _crew_run(place)
	failures += await CloseScene.finish(self,game)
	print("RIFLE RUN samples=",samples," checks=",checks," failures=",failures)
	quit(int(failures>0))


func _run_turns(label: String, speed := .131) -> void:
	var running_turns := 0
	for i in 200:
		match i:
			20: Input.action_press("forward")
			44: Input.action_press("sprint")
			152:
				Input.action_release("forward")
				Input.action_release("sprint")
		var yaw := _turn(i)*speed/.131
		if yaw:
			player.look(Vector2(yaw/player.sensitivity,0.))
		await _frames(1)
		if yaw and player.sprinting and player.gait == &"sprint" and player.velocity.length() > game.balance.player_speed:
			running_turns += 1
		_measure(player,player.view.body,label,i)
	_check(running_turns >= (12 if speed > .2 else 24),label+" turns at sprint speed "+str(running_turns))
	_report(label)


func _turn(tick: int) -> float:
	# Two reversals at 450 degrees/s also exercise deceleration and renewed sprint.
	if tick < 75 or tick >= 147:
		return 0.
	return .131 if tick < 93 or tick >= 129 else -.131


func _crew_run(place: Vector3) -> void:
	game.hud.hide()
	player.global_position.x += 8.
	game.set_physics_process(false)
	var body := CharacterBody3D.new()
	game.add_child(body)
	body.global_position = place
	body.rotation.y = PI
	var view := Crew.new()
	view.setup(game,body,3)
	_check(view.weapon._key == &"rifle","operator carries A-02")
	observer.make_current()
	observer.fov = 38.
	for i in 200:
		var action := &"walk" if i >= 44 and i < 152 else &"watch"
		var speed: float = game.balance.player_speed*.84 if action == &"walk" else 0.
		body.rotate_y(-_turn(i))
		body.global_position -= body.global_basis.z*speed/60.
		# Keep the real close-up controller at full pose cadence.
		observer.global_position = body.to_global(Vector3(-1.,1.4,-.54))
		observer.look_at(body.to_global(Vector3(0.,1.34,-.32)))
		view.tick(1./60.,action,body.to_global(Vector3(0.,1.4,-45.)),speed,0.)
		if not output.is_empty():
			await process_frame
			observer.make_current()
		_measure(body,view.rig,"crew",i)
	_check(view.pixels > 162.,"crew sampled at full cadence")
	_report("crew")
	body.free()


func _measure(actor: Node3D, rig: RefCounted, label: String, tick: int) -> void:
	# Read imported bones after the camera-depth correction. Compare joint
	# rotations in bind space so a turn of the whole operator cancels out.
	var skeleton: Skeleton3D = rig.skeleton
	skeleton.force_update_all_bone_transforms()
	for side: String in ["L","R"]:
		_sample_arm(actor,rig,skeleton,label+side,tick,side)


func _sample_arm(actor: Node3D, rig: RefCounted, skeleton: Skeleton3D, label: String, tick: int, side: String) -> void:
	var previous: Dictionary = _previous.get(side,{})
	var limits: Array = LIMITS[side]
	if not _peaks.has(side):
		_peaks[side] = {}
	var peaks: Dictionary = _peaks[side]
	var lower := skeleton.get_bone_global_pose(rig._bones["Lower"+side])
	var roll := skeleton.get_bone_global_pose(rig._bones["ForearmRoll"+side])
	var hand := skeleton.get_bone_global_pose(rig._bones["Hand"+side])
	var middle := skeleton.get_bone_global_pose(rig._bones["Middle"+side])
	var axis: Vector3 = rig._rest["Lower"+side].origin.direction_to(rig._rest["Hand"+side].origin)
	var sleeve: Basis = roll.basis.orthonormalized()*rig._rest["ForearmRoll"+side].basis.transposed()
	var palm: Basis = hand.basis.orthonormalized()*rig._rest["Hand"+side].basis.transposed()
	var wrist := (sleeve.transposed()*palm).get_rotation_quaternion()
	var cuff := sleeve.get_rotation_quaternion()
	var bend := lower.origin.direction_to(hand.origin).angle_to(hand.origin.direction_to(middle.origin))
	var twist := wrapf(2.*atan2(Vector3(wrist.x,wrist.y,wrist.z).dot(axis),wrist.w),-PI,PI)
	var values := [
		rad_to_deg(bend) if tick < 20 else 0., rad_to_deg(bend) if tick >= 20 else 0.,
		absf(rad_to_deg(twist)), rad_to_deg(wrist.angle_to(previous.get("wrist",wrist))),
		rad_to_deg(cuff.angle_to(previous.get("cuff",cuff))),
		lower.origin.distance_to(previous.get("elbow",lower.origin))*1000.
	]
	_previous[side] = {"wrist":wrist,"cuff":cuff,"elbow":lower.origin}
	if tick < 8:
		return # Let the guard take the rifle from the initial bind pose.
	samples += 1
	var ratio := 0.
	for i in values.size():
		var key: String = METRICS[i]
		var value: float = values[i]
		_check(is_finite(value),label+" finite "+key)
		if not peaks.has(key) or value > peaks[key].x:
			peaks[key] = Vector2(value,tick)
		if i >= 3:
			ratio = maxf(ratio,value/limits[i])
	var fixed := tick in [16,78,117,130,131]
	if fixed or ratio > _worst_ratio.get(side,0.):
		var target := skeleton.to_global(hand.origin)
		if fixed:
			_capture_grip(actor,target,label+"-"+str(tick))
		if ratio > _worst_ratio.get(side,0.):
			_worst_ratio[side] = ratio
			peaks["worst_motion"] = Vector2(ratio,tick)
			_capture_grip(actor,target,label+"-peak")


func _report(label: String) -> void:
	for side: String in ["L","R"]:
		print("A-02 ",label,side," maxima (value, tick) ",_peaks[side])
		for i in METRICS.size():
			var top: Vector2 = _peaks[side][METRICS[i]]
			var limit: float = LIMITS[side][i]
			_check(top.x <= limit,"%s%s %s %.2f > %.2f at %d" % [label,side,METRICS[i],top.x,limit,top.y])
	_peaks.clear()
	_previous.clear()
	_worst_ratio.clear()


func _capture_grip(actor: Node3D, target: Vector3, label: String) -> void:
	if output.is_empty():
		return
	var current := root.get_camera_3d()
	var before := observer.global_transform
	var fov := observer.fov
	var mask := observer.cull_mask
	var hud: bool = game.hud.visible
	if actor == player:
		_photo(label+"-live")
		observer.cull_mask = current.cull_mask | AsterModels.VIEWMODEL_LAYER | player.view.body.SLEEVE_LAYER
	game.hud.hide()
	observer.make_current()
	observer.fov = 32.
	var angles := {"side":Vector3(-.91,.37,-.31),"front":Vector3(-.24,.15,-.83),"top":Vector3(-.39,.86,.13)}
	if label.begins_with("F1R") or label.begins_with("F2R") or label.begins_with("crewR"):
		angles = {"side":Vector3(.92,.10,-.1),"under":Vector3(.44,-.58,-.32)}
	else:
		angles["under"] = Vector3(.26,-.75,-.16)
	for key in angles:
		observer.global_position = target + actor.global_basis * angles[key]
		observer.look_at(target)
		observer.force_update_transform()
		_photo(label+"-"+key)
	observer.global_transform = before
	observer.fov = fov
	observer.cull_mask = mask
	current.make_current()
	game.hud.visible = hud


func _photo(label: String) -> void:
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	_check(root.get_texture().get_image().save_jpg(output.path_join(label+".jpg"),.95)==OK,label)
