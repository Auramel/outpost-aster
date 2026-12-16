extends SceneTree

# Exercise the stock asynchronous loader and unmodified director, without
# synthetic health, accelerated time, forced spawns or extra resources.
const MENU := "res://scenes/main_menu.tscn"
const GAME := "res://scenes/outpost.tscn"
var snapshots := []
var game: Node
var match_id := 0

func _initialize() -> void:
	_run.call_deferred()

func _scene(path: String) -> void:
	var start := Time.get_ticks_msec()
	while current_scene == null or current_scene.scene_file_path != path:
		await process_frame
		if Time.get_ticks_msec()-start > 90000:
			printerr("FAIL loading ",path)
			quit(2)
			return
	await RenderingServer.frame_post_draw

func _open() -> void:
	var begin := Time.get_ticks_msec()
	current_scene._start.pressed.emit()
	await _scene(GAME)
	game = current_scene
	match_id += 1
	print("SESSION match ",match_id," load_ms=",Time.get_ticks_msec()-begin,
		" buffers=",game.daylight.render_sample.last)
	# Move the observer from the upper courtyard to the parapet
	# once, then let the director, AI, weather and logistics run normally.
	if not game.turrets.is_empty():
		var mount: AsterTurret = game.turrets[0]
		game.player.global_position = mount.global_position - mount.facing*1.6 + Vector3(1.05,.05,0)
		game.player.rotation.y = PI+.25
		game.player.eye.rotation.x = -.19

func _return() -> void:
	game.return_to_main_menu()
	await _scene(MENU)
	game = null
	await process_frame
	await process_frame
	print("SESSION menu nodes=",get_node_count()," orphan=",Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var duration := float(args[args.find("--soak")+1]) if "--soak" in args else 3.0
	var profile := OS.get_temp_dir().path_join("aster-session-%d.cfg" % OS.get_process_id())
	AsterSettings.config_path = profile
	AsterSettings.graphics_quality = 2
	AsterSettings.vsync = false
	AsterSettings.save()
	Engine.max_fps = 0
	await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, Vector2i(3440,1440))
	var start := Time.get_ticks_msec()
	change_scene_to_file("res://scenes/loading.tscn")
	await _scene(MENU)
	print("SESSION menu_ms=",Time.get_ticks_msec()-start," engine_ms=",Time.get_ticks_msec()," window=",root.size)
	await _open()
	var previous := Time.get_ticks_usec()
	var begin := previous
	var measured := 0.0
	var count := 0
	var worst := 0.0
	var high := 0
	var far := 0
	var peak := -200.0
	var frame_times := PackedFloat64Array()
	var scan := 0
	var storms := 0
	var was_storm := false
	var max_voices := -200.0
	while measured < duration:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		var dt := (now-previous)/1e6
		measured += dt
		frame_times.append(dt*1000)
		worst = maxf(worst,dt*1000)
		previous = now
		count += 1
		if measured >= scan:
			scan += 1
			high = maxi(high,game.assault.enemies.size())
			for enemy: AsterBug in game.assault.enemies:
				far = maxi(far,int(enemy.global_position.z))
			var storm: bool = game.daylight.storm_active()
			storms += int(storm and not was_storm)
			was_storm = storm
			peak = maxf(peak,AudioServer.get_bus_peak_volume_left_db(0,0))
			max_voices = maxf(max_voices,peak)
		if now-begin >= 30e6 or game.lost or measured >= duration:
			frame_times.sort()
			var n: int = game.assault.enemies.size()
			var row := {"s":measured,"match":match_id,"fps":count*1e6/(now-begin),"p99":frame_times[ceili(.99*count)-1],
				"max":worst,"active":n,"z_max":far,"dark":game.daylight.dark,"storm":game.daylight.storm_strength,
				"game_clock":game.daylight.elapsed,"lost":game.lost,"kills":game.kills,"master_peak_db":peak,
				"nodes":get_node_count(),"objects":Performance.get_monitor(Performance.OBJECT_COUNT),
				"orphan":Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
				"render_mib":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.0,
				"static_mib":Performance.get_monitor(Performance.MEMORY_STATIC)/1048576.0}
			snapshots.append(row)
			print("SESSION sample ",JSON.stringify(row))
			worst = 0.0
			count = 0
			peak = -200.0
			frame_times.clear()
			if game.lost and measured < duration:
				await _return()
				await _open()
			previous = Time.get_ticks_usec()
			begin = previous
	if not game.lost:
		game.defeat("Проверка возврата в меню")
	await _return()
	await _open()
	await create_timer(2.0).timeout
	var ok: bool = not game.lost and game.assault.elapsed > .9
	await _return()
	print("SESSION done seconds=",measured," matches=",match_id," peak_enemies=",high,
		" storms=",storms," far_z=",far," master_db=",max_voices," restart=",ok)
	DirAccess.remove_absolute(profile)
	quit(0 if ok else 1)
