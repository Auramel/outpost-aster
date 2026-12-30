extends SceneTree
# --fixed-fps 60 --script tests/operator_motion.gd -- --automated [--capture-dir DIR] [--wide] [--reel]
# Run unchanged on HQ-7 and HQ-8. One fixed physics tick per sample, no
# waiting for extra render frames inside an action. --reel saves 30 fps.
const Mode := preload("res://scripts/operator_view.gd").Mode
const MARKS := {
	0:"ready", 6:"start", 15:"walk", 23:"run", 30:"stride", 37:"turn",
	44:"brake", 56:"left", 72:"stop", 83:"lift", 97:"apex", 111:"fall",
	119:"land", 136:"squat", 144:"crouch", 159:"kneel", 165:"elbows",
	173:"prone", 184:"crawl-a", 194:"crawl-b", 206:"rest", 217:"push",
	224:"rise", 239:"stand", 250:"wipe-l", 266:"wipe-m", 281:"wipe-r",
	296:"lower", 304:"raise", 310:"aim", 316:"kick", 322:"return",
	353:"grasp", 373:"retain", 390:"insert", 401:"release", 417:"ready",
	437:"extract", 453:"empty", 471:"seat", 483:"rack", 496:"grip",
	509:"draw", 526:"slash", 535:"follow", 559:"thrust", 578:"recover",
	594:"carbine", 611:"reach", 626:"pull", 640:"shake", 661:"push",
	685:"clear", 703:"finish"
}
var game: Node
var player: AsterPlayer
var output := ""
var reel := false
var failures := 0
var trace: FileAccess
var reference := PackedVector3Array()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file") + 1]
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
		trace = FileAccess.open(output.path_join("motion.csv"), FileAccess.WRITE)
		trace.store_line("view,tick,phase,actual_camera,ammo,prone_amount,foot_l,foot_r,hand_l,hand_r")
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		RenderingServer.render_loop_enabled = false
		reel = "--reel" in args
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player = game.player
	for i in 8:
		await physics_frame
	for mode in [Mode.FIRST, Mode.FOLLOW, Mode.FREE]:
		await _cycle(mode)
	if trace:
		trace.close()
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("ASTER MOTION failures=", failures)
	quit(int(failures > 0))

func _cycle(mode: int) -> void:
	var start := Vector3(0, AsterTerrain.surface_height(0, 26) + .065, 26)
	player.respawn(start, true)
	player.rotation.y = PI
	player.eye.rotation.x = -.07
	player.view.select(mode)
	if mode == Mode.FREE:
		player.view.orbit(Vector2(1.42, -.055), 1.)
	game.daylight.set_clock(72., true)
	for i in 30:
		await physics_frame
	var ran := false
	var jumped := false
	var crawled := false
	for frame in (298 if mode == Mode.FREE else 710):
		match frame:
			1: Input.action_press(&"forward")
			16: Input.action_press(&"sprint")
			32:
				Input.action_release(&"sprint")
				Input.action_release(&"forward")
				Input.action_press(&"left")
			56: Input.action_release(&"left")
			78: Input.action_press(&"jump")
			80: Input.action_release(&"jump")
			131: Input.action_press(&"crouch")
			154:
				Input.action_release(&"crouch")
				Input.action_press(&"prone")
			156: Input.action_release(&"prone")
			175: Input.action_press(&"forward")
			199: Input.action_release(&"forward")
			212: Input.action_press(&"prone")
			214: Input.action_release(&"prone")
			240:
				player.weather.deposits = Vector3(.66,.32,.11)
				Input.action_press(&"wipe")
			242: Input.action_release(&"wipe")
			300: Input.action_press(&"aim")
			314: Input.action_press(&"fire")
			316: Input.action_release(&"fire")
			326: Input.action_release(&"aim")
			336: player.reload_rifle()
			420:
				player.magazine = 0
				player.reload_rifle()
			502: player.set_tool(player.KNIFE_SLOT)
			520: Input.action_press(&"fire")
			522: Input.action_release(&"fire")
			550: Input.action_press(&"aim")
			552: Input.action_release(&"aim")
			585: player.set_tool(1)
			602:
				player.fault.severity = 2
				player.reload_rifle()
		if frame >= 32 and frame < 48:
			player.rotate_y(.051)
		await physics_frame
		ran = ran or player.sprinting
		jumped = jumped or (frame > 80 and frame < 106 and not player.is_on_floor())
		crawled = crawled or (player.prone and player.velocity.length() > .5)
		if mode == Mode.FIRST:
			reference.append(player.global_position)
		elif frame < 298:
			_check(player.global_position.distance_to(reference[frame]) < .02, "path F%d/%d" % [mode+1, frame])
		if MARKS.has(frame) or (reel and frame % 2 == 0):
			_sample(mode, frame)
	_check(ran and jumped and crawled, "run, jump, crawl F%d" % (mode+1))
	_check(not player.prone and not player.crouching and player.is_on_floor(), "standing")
	if mode != Mode.FREE:
		_check(player.tool == 1 and player.magazine == player.magazine_capacity() and player.fault.severity == 0, "back in battery")

func _sample(mode: int, frame: int) -> void:
	var label := "F%d-%04d" % [mode+1, frame]
	var rig := player.view.body.skeleton
	var row := PackedStringArray([str(mode+1), str(frame), MARKS.get(frame, ""), str(root.get_camera_3d().name), str(player.magazine), str(player.view.body.prone_amount)])
	for joint in ["FootL","FootR","HandL","HandR"]:
		var pose := rig.get_bone_global_pose(rig.find_bone(joint))
		_check(pose.is_finite(), label + joint)
		row.append(str(rig.to_global(pose.origin)))
	if output.is_empty():
		return
	trace.store_csv_line(row)
	if not reel or frame % 2 == 0:
		RenderingServer.force_draw(false)
		var shot := root.get_texture().get_image()
		if reel:
			label = "F%d-%04d" % [mode+1, frame >> 1]
		else:
			label += "-" + str(MARKS[frame])
		_check(shot.save_jpg(output.path_join(label + ".jpg"), .94) == OK, label)
