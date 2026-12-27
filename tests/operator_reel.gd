extends "res://tests/operator_contact.gd"
# --write-movie <dir>/take.png --fixed-fps 60 --resolution 1920x1080
# --script res://tests/operator_reel.gd -- --automated --settings-file ... --take ...
# Instead of --write-movie add --stills DIR after -- for selected live ticks.
# Optional --wide --full-kit --angle left|right|first|follow|detail --last-round
# Godot records the normal mixer. Firing and reload use input, not phase seeks.

const TAKES := {"rifle": Kind.RIFLE, "detail": Kind.RIFLE, "glass": Kind.RIFLE,
	"belt": Kind.LMG, "tube": Kind.LAUNCHER, "box": Kind.SHOTGUN, "bolt": Kind.SNIPER}
const LOAD_MARKS := [12, 24, 32, 39, 45, 54, 60, 67, 72, 76, 80, 86, 93, 98]
var _prefix := ""

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args or DisplayServer.get_name() == "headless":
		quit(2)
		return
	for option in ["--take", "--settings-file", "--angle", "--stills"]:
		if option not in args and option in ["--angle", "--stills"]:
			continue
		var ix := args.find(option) + 1
		if ix == 0 or ix >= args.size() or args[ix].is_empty() or args[ix].begins_with("--"):
			printerr("Missing ", option, " value")
			quit(2)
			return
	var take := args[args.find("--take")+1]
	var angle := "detail" if take in ["detail","belt","bolt"] else "first"
	if "--angle" in args:
		angle = args[args.find("--angle")+1]
	if take not in TAKES or angle not in ["first","follow","left","right","detail"] or (take == "glass" and (angle != "first" or "--last-round" in args)):
		printerr("Unsupported reel mode ", take, " / ", angle)
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	Controls.install(Controls.DEFAULTS)
	root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	if "--stills" in args:
		output = args[args.find("--stills")+1]
		if DirAccess.make_dir_recursive_absolute(output) != OK:
			printerr("Cannot create stills directory ", output)
			quit(2)
			return
		_prefix = "%s-%s-%d" % [take, angle, root.content_scale_size.x]
		if "--full-kit" in args:
			_prefix += "-full"
		if "--last-round" in args:
			_prefix += "-last"
		RenderingServer.render_loop_enabled = false
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	# Keep the world clock running, including ballistics.tick and casing contacts.
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	await _frames(8)
	var id: int = TAKES[take]
	await _ready_at(id, Mode.FIRST if angle == "first" else Mode.FOLLOW, TERRACE)
	if take == "glass":
		await _glass()
	else:
		await _weapon(id, angle, "--last-round" in args)
	current_scene = null
	game.free()
	for i in 8:
		await process_frame
		OS.delay_msec(15)
	print("OPERATOR REEL ",take," failures=",failures)
	quit(int(failures > 0))

func _glass() -> void:
	player.global_position = Vector3(0., AsterTerrain.surface_height(0.,26.)+.04,26.)
	_physical(KEY_W,true)
	_physical(KEY_SHIFT,true)
	await _frames(128)
	_shot(_prefix+"-01-sprint")
	_physical(KEY_W,false)
	_physical(KEY_SHIFT,false)
	player.weather.deposits = Vector3(.9,.65,.55)
	await _frames(15)
	_shot(_prefix+"-02-before")
	_physical(KEY_G,true)
	await _frames(5)
	_physical(KEY_G,false)
	await _frames(7)
	_shot(_prefix+"-03-contact")
	await _frames(14)
	_shot(_prefix+"-04-sweep")
	await _frames(16)
	_shot(_prefix+"-05-lift")
	await _frames(13)
	_shot(_prefix+"-06-streak")
	await _frames(65)
	_shot(_prefix+"-07-fading")
	_physical(KEY_J,true)
	await _frames(4)
	_physical(KEY_J,false)
	await _frames(30)
	_shot(_prefix+"-08-gesture")
	await _frames(50)
	_shot(_prefix+"-09-return")
	_physical(KEY_F2,true)
	await _frames(4)
	_physical(KEY_F2,false)
	await _frames(12)
	_physical(KEY_J,true)
	await _frames(24)
	_physical(KEY_J,false)
	_shot(_prefix+"-10-follow")
	Input.action_press("fire")
	await _frames(2)
	Input.action_release("fire")
	await _frames(20)
	_shot(_prefix+"-11-interrupted")
	_check(player.gesture_progress == 0. and player.magazine == player.magazine_capacity()-1, "interrupted gesture")

func _profile(angle: String, id: int) -> Camera3D:
	if angle in ["first","follow"]:
		return null
	var side := Camera3D.new()
	game.add_child(side)
	side.cull_mask = player.view.chase.cull_mask
	if angle == "detail":
		side.fov = 30.
	else:
		# Static framing keeps the grip and magazine in view all the way
		# down to the belt. Leave room for the projecting round ahead of the front sight.
		var sign_x := -1. if angle == "left" else 1.
		var distance := 2.15 if id == Kind.LAUNCHER else 1.95
		var height := 1.31 if id == Kind.LAUNCHER else 1.28
		side.fov = 44.
		side.global_position = player.to_global(Vector3(sign_x*distance, height+.07, -.46))
		side.look_at(player.to_global(Vector3(0.,height,-.23)))
	side.make_current()
	game.hud.hide()
	return side

func _weapon(id: int, angle: String, last_round: bool) -> void:
	var side := _profile(angle, id)
	if last_round:
		player.magazine = 1
	var loaded := player.magazine
	var mark := 0
	var settled := 0
	var casing: AsterBallistics.Casing
	var initial := Vector3.ZERO
	var minimum := 270 if id in [Kind.LAUNCHER, Kind.LMG] else 180
	# The normal reload clock owns the take length. Bound the wait in case
	# the input was lost or a malfunction prevented the reload from starting.
	for i in 600:
		if i == 16:
			Input.action_press("fire")
		if i == (42 if id == Kind.LMG and not last_round else 18):
			Input.action_release("fire")
		if loaded > 1:
			if i == 58:
				_physical(KEY_R,true)
			if i == 62:
				_physical(KEY_R,false)
		await _frames(1)
		if side:
			if angle == "detail":
				var point := player.trigger_pad().global_position
				var distance := lerpf(.32,1.12,smoothstep(35.,63.,i))
				side.global_position = point + player.global_basis * Vector3(distance, .026, -.12)
				side.look_at(point + player.global_basis * Vector3(0.,-.015,-.03))
			side.make_current()
			side.force_update_transform()
		if i in [14,16,17,18,19,21,24,33,45,58,98,118,146]:
			print("CONTACT tick=",i," us=",Time.get_ticks_usec()," rounds=",player.magazine," press=",player.trigger_pull," pad=",player.trigger_pad().global_position," reload=",player.reload_left)
		if i == 20:
			_check(player.magazine < loaded,"accepted shot")
			if id == Kind.RIFLE:
				if not game.ballistics._cases.is_empty():
					casing = game.ballistics._cases.back()
					initial = casing.position
				_check(casing != null, "rifle ejects case")
		if i == 32 and casing:
			_check(casing.position.distance_to(initial) > .02, "ejected case moves")
		if i in [14,16,18,21,33,45]:
			_shot(_prefix+"-%03d-trigger" % i)
		if player.reload_left > 0.:
			var progress := 1. - player.reload_left / player._reload_duration
			if mark < LOAD_MARKS.size() and progress * 100. >= LOAD_MARKS[mark]:
				print("TRANSFER tick=",i," phase=",progress," rounds=",player.magazine)
				_shot(_prefix+"-%03d-load-%02d" % [i,LOAD_MARKS[mark]])
				mark += 1
		elif mark > 0:
			settled += 1
			if settled == 1:
				_shot(_prefix+"-%03d-seated" % i)
			if settled >= 24 and i + 1 >= minimum:
				_shot(_prefix+"-%03d-return" % i)
				break
	_check(mark == LOAD_MARKS.size() and settled >= 24, "complete transfer and return")
	_check(player.reload_left == 0. and player.magazine == player.magazine_capacity(), "ready to fire")
	if side:
		side.free()
