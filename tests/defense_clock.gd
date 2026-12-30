extends SceneTree

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await physics_frame
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	var player: AsterPlayer = game.player
	player.global_position = AsterCommandLift.INTERIOR.get_center() - player.eye.position
	var center: AsterCommandDisplay = game._command_screens[3]
	for sample in [[0., "00:00:00"], [3599.99, "00:59:59"], [3600., "01:00:00"], [7384., "02:03:04"]]:
		game.assault.elapsed = sample[0]
		game._tick_command_screens(1.)
		if center._clock.text != sample[1]:
			failures += 1
			printerr("FAIL ", sample, " got ", center._clock.text)
	player.respawn(player.global_position)
	game._tick_command_screens(1.)
	if center._clock.text != "02:03:04":
		failures += 1
	paused = true
	var before: float = game.assault.elapsed
	game.assault.set_physics_process(true)
	for tick in 5:
		await physics_frame
	if game.assault.elapsed != before:
		failures += 1
	game.assault.set_physics_process(false)
	paused = false
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		var folder := args[args.find("--capture-dir")+1]
		for frame in 6:
			await RenderingServer.frame_post_draw
		var atlas: Image = game._command_atlas.get_texture().get_image()
		if atlas.save_png(folder.path_join("screens.png")) != OK:
			failures += 1
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("CLOCK failures=", failures)
	quit(int(failures > 0))
