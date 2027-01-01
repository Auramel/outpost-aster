extends SceneTree

# Real Forward+ window. Exercise the same live settings path as the pause menu.
func _initialize() -> void:
	exercise.call_deferred()

func exercise() -> void:
	var dir := OS.get_environment("ASTER_MARCH_DIR")
	var failed := false
	if dir.is_empty() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, Vector2i(3440, 1440))
	AsterSettings.config_path = dir.path_join("profiles.cfg")
	var fx := {&"aa":AsterGraphics.AA.FXAA}
	var startup := OS.get_environment("ASTER_PROFILE_START")
	var high := AsterGraphics.Quality.HIGH
	var low := AsterGraphics.Quality.LOW
	AsterSettings.graphics_quality = low if startup in ["low","fx"] else high
	AsterSettings.graphics_overrides = fx if startup == "fx" else {}
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	seed(71)
	var game: Node = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF, 71)
	game.player.global_position = Vector3(0, 9.64, 13.18)
	game.player.rotation.y = PI
	game.player.eye.rotation.x = -.26
	for i in 30:
		await physics_frame
	# Switching just AA leaves the shadow quality unchanged. In Forward+
	# depth writes must be rebound even for that transition.
	var first := ["fx",low,fx] if startup == "fx" else (
		["start",low,{}] if startup == "low" else ["high",high,{}])
	for config in [first, ["low",low,{}], ["ao",low,{&"ao":2}], ["low2",low,{}],
			["reflections",low,{&"reflections":1}], ["low3",low,{}], ["high2",high,{}]]:
		game.daylight.set_clock(116., false)
		AsterSettings.graphics_quality = config[1]
		AsterSettings.graphics_overrides = config[2]
		game.apply_graphics()
		for i in 45:
			await RenderingServer.frame_post_draw
		var samples := PackedFloat64Array()
		for i in 90:
			var begin := Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			samples.append((Time.get_ticks_usec() - begin) * .001)
		samples.sort()
		var profile := AsterSettings.profile()
		var prepass := bool(ProjectSettings.get_setting("rendering/driver/depth_prepass/enable"))
		var ao := bool(game.daylight._environment.ssao_enabled)
		var ssr := bool(game.daylight._environment.ssr_enabled)
		if ((config[0] == "fx" and profile.aa != AsterGraphics.AA.FXAA)
				or ao != (profile.ao > 0) or ssr != (profile.reflections > 0)
				or (RenderingServer.get_current_rendering_driver_name() == "metal"
				and prepass != (ao or ssr or profile.aa != AsterGraphics.AA.OFF))):
			failed = true
		print("PROFILE ",config[0]," prepass=",prepass," AO=",ao," SSR=",ssr,
			" median=",samples[45]," ",game.daylight.render_sample.last)
		if root.get_texture().get_image().save_png(dir.path_join(config[0]+".png")) != OK:
			failed = true
	await preload("res://tests/match_teardown.gd").finish(self,game)
	quit(int(failed))
