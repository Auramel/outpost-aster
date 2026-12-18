extends SceneTree

# Two starts from the actual menu in one process. Do not preload the match here.
var args := OS.get_cmdline_user_args()
var failed := false
var focus_lost := false
var counters: Array[int] = []

func _initialize() -> void:
	root.focus_exited.connect(func(): focus_lost = true)
	_run.call_deferred()

func _run() -> void:
	if DisplayServer.get_name() == "headless" or "--fixed-fps" in OS.get_cmdline_args() or "--automated" not in args:
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("m4-start-%s.cfg" % OS.get_process_id())
	await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, Vector2i(3440,1440))
	root.content_scale_size = Vector2i(3440,1440)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	Engine.max_fps = 0
	for key in ClassDB.class_get_integer_constant_list(&"Performance"):
		if "PIPELINE_COMPILATIONS_" in key:
			counters.append(ClassDB.class_get_integer_constant(&"Performance",key))
	change_scene_to_file("res://scenes/loading.tscn")
	await scene_changed
	await scene_changed
	for index in 2:
		if not root.has_focus():
			root.grab_focus()
		for i in 30:
			await RenderingServer.frame_post_draw
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		AsterSettings.graphics_overrides = AsterGraphics.valid_overrides({&"scale":100})
		AsterSettings.vsync = false
		AsterSettings.frame_limit = 0
		focus_lost = not root.has_focus()
		seed(723)
		var click := Time.get_ticks_usec()
		current_scene._start.pressed.emit()
		await scene_changed
		await scene_changed
		var loaded := Time.get_ticks_usec()
		var game := current_scene
		if game.turret_sites.size() != 24 or game.turrets.size() != 7 or game.dreadnoughts.size() != 0:
			printerr("Unexpected defenses at match start")
			failed = true
		game.assault._rng.seed = 723
		game.assault._flyer_rng.seed = 724
		game.assault._special_rng.seed = 725
		var tick := Engine.get_physics_frames()
		await physics_frame
		await RenderingServer.frame_post_draw
		var ready := Time.get_ticks_usec()
		var info := {"match":index+1, "scene_ms":(loaded-click)/1000., "input_ms":(ready-click)/1000.,
			"first_tick":Engine.get_physics_frames()-tick, "first_elapsed":game.assault.elapsed,
			"enabled":game.player.input_enabled, "cached":AsterBug._surfaces.size(),
			"positions":game.turret_sites.size(), "active":game.turrets.size()}
		var last := ready
		tick = Engine.get_physics_frames()
		var rows := []
		var steady := 0
		var worst := 0.
		var worst_after := 0.
		while game.assault.elapsed < 2.5:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			var count: int = game.assault.enemies.size()
			var dt := (now-last)/1000.
			var pending := []
			for kind in [0,1]:
				var path: String = AsterFaunaModels._requested.get(kind,"")
				pending.append(ResourceLoader.load_threaded_get_status(path) if not path.is_empty() else -1)
			var pipelines := 0
			for monitor in counters:
				pipelines += int(Performance.get_monitor(monitor))
			var current := Engine.get_physics_frames()
			rows.append([now-click,now-last,current-tick,roundi(game.assault.elapsed*1000),count,
				game.assault._cave_cursor,AsterBug._surfaces.size(),pending[0],pending[1],pipelines,
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
			worst = maxf(worst,dt)
			if count > 0:
				if not info.has("spawn_ms"):
					info.spawn_ms = (now-click)/1000.
					info.spawn_frame_ms = dt
				worst_after = maxf(worst_after,dt)
				steady = steady + 1 if dt <= 33.33 else 0
				if steady == 10 and not info.has("steady_ms"):
					info.steady_ms = (now-click)/1000.
			tick = current
			last = now
		info.worst_ms = worst
		info.worst_after_ms = worst_after
		info.buffers = game.daylight.render_sample.last
		info.focused = root.has_focus() and not focus_lost
		info.vsync = DisplayServer.window_get_vsync_mode()
		print("ENTRY DATA ",JSON.stringify(info))
		print("ENTRY FRAMES ",JSON.stringify(rows))
		if not info.has("spawn_ms") or not info.enabled or not info.focused or info.vsync != 0:
			failed = true
		game.set_paused(true)
		game.hud._main_menu.pressed.emit()
		game.hud._confirm.confirmed.emit()
		await scene_changed
	if failed:
		quit(1)
	else:
		print("ENTRY returning to menu and pressing Exit")
		current_scene._exit.pressed.emit()
