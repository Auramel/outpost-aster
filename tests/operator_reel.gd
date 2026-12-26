extends "res://tests/operator_contact.gd"
# --write-movie <dir>/take.png --fixed-fps 60 --resolution 1920x1080
# --script res://tests/operator_reel.gd -- --automated --settings-file ... --take ...
# Godot records the normal mixer. Firing and reload use input, not phase seeks.

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not ("--automated" in args and "--take" in args and "--settings-file" in args) or DisplayServer.get_name() == "headless":
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	var take := args[args.find("--take")+1]
	Controls.install(Controls.DEFAULTS)
	root.content_scale_size = Vector2i(1920,1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	await _frames(8)
	var id: int = Kind.RIFLE
	match take:
		"belt": id = Kind.LMG
		"tube": id = Kind.LAUNCHER
		"box": id = Kind.SHOTGUN
		"bolt": id = Kind.SNIPER
	var close := take in ["detail","belt","bolt"]
	await _ready_at(id, Mode.FOLLOW if close else Mode.FIRST, TERRACE)
	if take == "glass":
		player.global_position = Vector3(0., AsterTerrain.surface_height(0.,26.)+.04,26.)
		_physical(KEY_W,true)
		_physical(KEY_SHIFT,true)
		await _frames(128)
		_physical(KEY_W,false)
		_physical(KEY_SHIFT,false)
		player.weather.deposits = Vector3(.9,.65,.55)
		await _frames(15)
		_physical(KEY_G,true)
		await _frames(5)
		_physical(KEY_G,false)
		await _frames(115)
		_physical(KEY_J,true)
		await _frames(4)
		_physical(KEY_J,false)
		await _frames(80)
		_physical(KEY_F2,true)
		await _frames(4)
		_physical(KEY_F2,false)
		await _frames(12)
		_physical(KEY_J,true)
		await _frames(24)
		_physical(KEY_J,false)
		Input.action_press("fire")
		await _frames(2)
		Input.action_release("fire")
		await _frames(20)
		_check(player.gesture_progress == 0. and player.magazine == player.magazine_capacity()-1, "interrupted gesture")
	else:
		var side: Camera3D
		if close:
			side = Camera3D.new()
			game.add_child(side)
			side.cull_mask = player.view.chase.cull_mask
			side.fov = 30.
			side.make_current()
			game.hud.hide()
		var loaded := player.magazine
		var length := 270 if id in [Kind.LAUNCHER, Kind.LMG] else 180
		for i in length:
			if i == 16:
				Input.action_press("fire")
			if i == (42 if id == Kind.LMG else 18):
				Input.action_release("fire")
			if i == 58 and id != Kind.LAUNCHER:
				_physical(KEY_R,true)
			if i == 62:
				_physical(KEY_R,false)
			await _frames(1)
			if close:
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
		if side:
			side.free()
	current_scene = null
	game.free()
	await _frames(5)
	print("OPERATOR REEL ",take," failures=",failures)
	quit(int(failures > 0))
