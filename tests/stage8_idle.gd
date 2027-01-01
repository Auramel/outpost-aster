extends Node

# Release-only probe hosted in a separate pack. Use the actual game and HUD.
func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var low := "--battle-low" in args
	var where := args[args.find("--idle") + 1]
	var window := get_window()
	var size := Vector2i(3440, 1440)
	var dir := OS.get_environment("ASTER_MARCH_DIR")
	AsterSettings.config_path = dir.path_join("idle.cfg")
	AsterSettings.graphics_quality = AsterGraphics.Quality.LOW if low else AsterGraphics.Quality.HIGH
	AsterSettings.graphics_overrides.clear()
	AsterSettings.vsync = false
	await AsterDisplay.apply(window, AsterDisplay.Mode.FULLSCREEN, size)
	window.content_scale_size = size
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var key := int(args[args.find("--key") + 1])
	seed(key)
	var start := Time.get_ticks_usec()
	var game := preload("res://scenes/outpost.tscn").instantiate()
	add_child(game)
	var load_us := Time.get_ticks_usec() - start
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF, key)
	game.daylight._storm_wait = 1000.
	game.daylight.set_clock(116., false)
	game.dust._rng.seed = key + 5
	if where == "inside":
		game.player.global_position = AsterCommandLift.CENTER + Vector3(-3.2, .08, -2.)
		game.player.rotation.y = PI + .48
		game.player.eye.rotation.x = -.18
	elif where == "open":
		game.player.global_position = Vector3(0, 9.64, 13.18)
		game.player.rotation.y = PI
		game.player.eye.rotation.x = -.26
	elif where == "empty":
		var eye := Camera3D.new()
		game.add_child(eye)
		eye.position = Vector3(0, 25, 30)
		eye.look_at(Vector3(0, 0, 138))
		eye.make_current()
	else:
		get_tree().quit(2)
		return
	var focus := [0]
	window.focus_exited.connect(func(): focus[0] += 1)
	for i in 150:
		await get_tree().physics_frame
	await RenderingServer.frame_post_draw
	if "--march-trace" in args:
		var marker := FileAccess.open(dir.path_join("begin"), FileAccess.WRITE)
		marker.close()
	var last := Time.get_ticks_usec()
	var begin := last
	var origin := Engine.get_physics_frames()
	var raw := PackedInt64Array()
	var samples := []
	var frames := 0
	var max_live := 0
	while Engine.get_physics_frames() < origin + 960:
		Engine.max_physics_steps_per_frame = mini(8, origin + 960 - Engine.get_physics_frames())
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		raw.append(now - last)
		last = now
		frames += 1
		max_live = maxi(max_live, game.assault.native_match.pending)
		if now - begin >= samples.size() * 1000000:
			samples.append({"draws":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				"prim":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
				"physics_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.,
				"objects":Performance.get_monitor(Performance.OBJECT_COUNT)})
	Engine.max_physics_steps_per_frame = 8
	var elapsed := (last - begin) * .000001
	print("RAW_US ", JSON.stringify(raw))
	print("MARCH RESULT ", JSON.stringify({"key":key, "seconds":elapsed, "steps":Engine.get_physics_frames() - origin,
		"release":OS.has_feature("release"), "renderer":RenderingServer.get_current_rendering_method(),
		"cap":Engine.max_fps, "fps":frames / elapsed, "low":low, "samples":samples, "focus_losses":focus[0], "peak":max_live,
		"load_us":load_us, "eye":str(window.get_camera_3d().global_transform),
		"inside":AsterCommandLift.INTERIOR.has_point(game.player.eye.global_position),
		"display":game.daylight.render_sample.last, "driver":RenderingServer.get_current_rendering_driver_name(),
		"vsync":DisplayServer.window_get_vsync_mode()}))
	window.get_texture().get_image().save_png(dir.path_join("idle.png"))
	game._close_match.call_deferred()
