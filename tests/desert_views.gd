extends SceneTree
# Fixed cameras in the running match. Keep readback and warm-up out of
# the timing intervals. These are inspection views, not benchmark FPS.
const SHOTS := [
	["post",Vector3(0,11.24,13.18),Vector3(-1,1.1,62),68.],
	["road",Vector3(-7.,1.62,48.),Vector3(0,.35,65.),68.],
	["sand",Vector3(1.,1.6,64.),Vector3(1.,0.,66.),66.],
	["rim",Vector3(3.,15.,20.),Vector3(44.,7.,50.),59.],
	["ledge",Vector3(-14.,3.2,62.),Vector3(-37.,5.,79.),57.],
	["sky",Vector3(26.,34.,-35.),Vector3(-2,3.,80.),60.],
	["ravine",Vector3(0.,19.,156.),Vector3(-30.,7.,244.),61.],
	["base",Vector3(5.,21.,75.),Vector3(4.,8.,1.),54.],
]

func _initialize() -> void:
	exercise.call_deferred()

func exercise() -> void:
	var dir := OS.get_environment("ASTER_MARCH_DIR")
	var args := OS.get_cmdline_user_args()
	if dir.is_empty() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, Vector2i(3440, 1440))
	AsterSettings.config_path = dir.path_join("profiles.cfg")
	AsterSettings.graphics_quality = AsterGraphics.Quality.LOW if "--low" in args else AsterGraphics.Quality.HIGH
	AsterSettings.graphics_overrides = {}
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	seed(71)
	var game: Node = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF, 71)
	game.player.input_enabled = false
	game.hud.hide()
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.far = game.player.eye.far
	camera.make_current()
	for i in 12:
		await physics_frame
	var failed := false
	for shot in SHOTS:
		var eye: Vector3 = shot[1]
		var at: Vector3 = shot[2]
		if shot[0] in ["sand","road","ledge"]:
			eye.y += AsterTerrain.surface_height(eye.x,eye.z)
			if shot[0] != "ledge":
				at.y += AsterTerrain.surface_height(at.x,at.z)
		camera.global_position = eye
		camera.look_at(at)
		camera.fov = shot[3]
		game.daylight.set_clock(116.,true)
		for i in 18:
			await RenderingServer.frame_post_draw
		var samples := PackedFloat64Array()
		for i in 40:
			var begin := Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			samples.append((Time.get_ticks_usec()-begin)*.001)
		samples.sort()
		print("DESERT ",shot[0]," ",eye," ",camera.fov," ms=",samples[20]," p95=",samples[37]," ",game.daylight.render_sample.last)
		if root.get_texture().get_image().save_jpg(dir.path_join(shot[0]+".jpg"),.96) != OK:
			failed = true
	await preload("res://tests/match_teardown.gd").finish(self,game)
	quit(int(failed))
