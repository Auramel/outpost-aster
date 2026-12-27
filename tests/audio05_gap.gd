extends "res://tests/audio05_matrix.gd"
# Short, controlled time gap between bursts. Keep the actual mixer and
# movement loops running while holding the two source positions fixed.
func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args or not "--capture-dir" in args or AudioServer.get_driver_name() != "CoreAudio":
		quit(2)
		return
	folder = args[args.find("--capture-dir") + 1]
	DirAccess.make_dir_recursive_absolute(folder)
	AsterSettings.config_path = folder.path_join("gap.cfg")
	sample_rate = int(AudioServer.get_mix_rate())
	if sample_rate != 48000 or AudioServer.get_speaker_mode() != AudioServer.SPEAKER_MODE_STEREO:
		quit(2)
		return
	seed(723)
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	for n: Node in [game, game.assault, player, game.daylight]:
		n.set_physics_process(false)
	player.eye.make_current()
	player.position = Vector3(0., AsterTerrain.surface_height(0., 50.) + .025, 50.)
	player.rotation.y = 0.
	game.daylight.storm_strength = .92
	game.environment_audio.set_horde_alert(true)
	game.environment_audio.set_breach_alert(true)
	var bug: AsterFlyingBug = game.assault.spawn_enemy(player.eye.global_position + Vector3(2., .3, 0.), AsterBug.Kind.FLYER)
	bug.set_physics_process(false)
	bug._launch_wait = 0.
	bug.global_position += player.eye.global_position + Vector3(2., .3, 0.) - bug.hit_point()
	for name in ["Master", "Weapon", "Bugs", "Environment", "PlayerMovement"]:
		var tap := AudioEffectCapture.new()
		tap.buffer_length = 9.
		AudioServer.add_bus_effect(AudioServer.get_bus_index(name), tap)
		taps[name] = tap
	var pad := AudioEffectAmplify.new()
	pad.volume_db = -60.
	AudioServer.add_bus_effect(0, pad)
	await create_timer(1.0).timeout
	for tap: AudioEffectCapture in taps.values():
		tap.clear_buffer()
	for i in 360:
		await physics_frame
		player._shot_timer = maxf(0., player._shot_timer - DT)
		if i in [3, 12, 21, 310, 319, 328]:
			player.fire_rifle()
		if i == 38:
			player.reload_rifle()
		if player.reload_left > 0.:
			player._advance_reload(DT)
		if i in [61, 110, 233, 278]:
			player.movement_audio._foot(&"sand", &"walk")
		if i == 180:
			player.rotation.y = PI
		game.ballistics.tick(DT)
	var data := {"weapon":player.weapon_audio.metrics.cues, "movement":player.movement_audio.metrics.cues,
		"bugs":game.bug_movement_audio.metrics.cues, "environment":game.environment_audio.metrics.cues}
	for k in taps:
		var tap: AudioEffectCapture = taps[k]
		var frames := tap.get_buffer(tap.get_frames_available())
		if frames.size() < 5 * sample_rate or tap.get_discarded_frames():
			failed += 1
			continue
		var m := {"full":_levels(frames,0,frames.size()), "front":_levels(frames,48000,120000),
			"turned":_levels(frames,168000,240000)}
		data[k] = m
		if m.full.clipped_samples or m.full.peak_dbfs < -90.:
			failed += 1
		if k == "Bugs" and (m.front.right_dbfs <= m.front.left_dbfs or m.turned.right_dbfs >= m.turned.left_dbfs):
			failed += 1
		if k == "Master" and _write_wav(frames,frames.size(),folder.path_join("gap.wav")) != OK:
			failed += 1
	# The partial reload seats the new magazine without cycling the action.
	if data.weapon.get(&"shot",0) != 6 or data.weapon.get(&"reload_in",0) != 1 or data.weapon.get(&"reload_end",0) != 0:
		failed += 1
	var f := FileAccess.open(folder.path_join("gap.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(data,"\t"))
	f.close()
	print("AUDIO GAP failures=",failed," cues=",data.weapon," ",data.bugs," ",data.environment)
	current_scene = null
	game.free()
	await process_frame
	await process_frame
	quit(int(failed > 0))
