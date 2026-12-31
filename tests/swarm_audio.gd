extends SceneTree

# CoreAudio only. Run separately from FPS tests with -- --automated --capture-dir /absolute/path.
# Exercise the stock audio entry points in a real match without unrelated fire or camera movement.
const BUSES := [&"Master", &"Turrets", &"Weapon", &"Bugs", &"Machines"]
const T1 := AsterTurretTuning.Type.THRESHER
const SEED := 723
var game: Node
var player: AsterPlayer
var bank: AsterTurretAudio
var mounts: Array[AsterTurret] = []
var taps: Dictionary[StringName, AudioEffectCapture] = {}
var marks: Dictionary[String, Dictionary] = {}
var failures: Array[String] = []
var sample_rate: int
var reference := -1

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		printerr("SWARM_AUDIO FAIL ", message)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var pos := args.find("--capture-dir")
	var out := args[pos + 1] if pos >= 0 and pos + 1 < args.size() else OS.get_temp_dir().path_join("aster-audio")
	var driver := AudioServer.get_driver_name()
	sample_rate = int(AudioServer.get_mix_rate())
	print("SWARM_AUDIO driver=", driver, " device=", AudioServer.output_device, " mix_rate=", sample_rate)
	if driver != "CoreAudio" or AudioServer.get_speaker_mode() != AudioServer.SPEAKER_MODE_STEREO \
			or DirAccess.make_dir_recursive_absolute(out) != OK:
		printerr("SWARM_AUDIO needs stereo CoreAudio and a writable capture directory")
		quit(2)
		return
	AsterSettings.config_path = out.path_join("audio-probe.cfg")
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	bank = game.turret_audio
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player.set_physics_process(false)
	player.eye.make_current()
	for mount: AsterTurret in game.turrets:
		if mount.tuning.type == T1 and mounts.size() < 2:
			mounts.append(mount)
	if mounts.size() != 2 or game.ammo_fleet.drones.is_empty():
		printerr("SWARM_AUDIO requires two installed T1 and a drone")
		quit(2)
		return
	var ear := AsterTerrain.DRONE_STRIP + Vector3(0, 4, 7)
	player.rotation = Vector3.ZERO
	player.eye.rotation = Vector3.ZERO
	player.global_position += ear - player.eye.global_position
	for i in 2:
		var offset := 5.0 if i == 0 else -60.0
		mounts[i].global_position += ear + Vector3.RIGHT * offset - _tip(mounts[i])
	await create_timer(0.75).timeout
	for bus: StringName in BUSES:
		var tap := AudioEffectCapture.new()
		tap.buffer_length = 12.0
		AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), tap)
		taps[bus] = tap
	await create_timer(0.15).timeout
	for tap: AudioEffectCapture in taps.values():
		tap.clear_buffer()
	var events := {}
	for yaw: int in [0, 180]:
		player.rotation.y = deg_to_rad(yaw)
		await create_timer(0.2).timeout
		for i in 2:
			var key := ("near_" if i == 0 else "far_") + str(yaw)
			_mark(key)
			events[key] = _shot(mounts[i], true)
			await create_timer(0.75).timeout
	player.rotation.y = 0.0
	await create_timer(0.2).timeout
	_mark("mix")
	events.mix = await _burst(ear)
	await create_timer(0.65).timeout
	_mark("end")
	for bus: StringName in BUSES:
		var index := AudioServer.get_bus_index(bus)
		AudioServer.set_bus_effect_enabled(index, AudioServer.get_bus_effect_count(index) - 1, false)
	var report := {"driver":driver, "device":AudioServer.output_device, "sample_rate":sample_rate,
		"variant":reference, "events":events, "failures":failures, "captures":{}}
	for bus: StringName in BUSES:
		var tap := taps[bus]
		var index := AudioServer.get_bus_index(bus)
		var slot := AudioServer.get_bus_effect_count(index) - 1
		var frames := tap.get_buffer(tap.get_frames_available())
		var dropped := tap.get_discarded_frames()
		_check(frames.size() >= marks.end[bus], "incomplete %s" % bus)
		_check(dropped == 0 and not frames.is_empty(), "%s capture empty or overflow" % bus)
		AudioServer.remove_bus_effect(index, slot)
		var row := {"discarded_frames":dropped}
		for key: String in events:
			if key != "mix" and bus not in [&"Master", &"Turrets"]:
				continue
			var start: int = marks[key][bus]
			var stop: int = marks.end[bus] if key == "mix" else start + roundi(sample_rate * 0.65)
			row[key] = _levels(frames, start, mini(stop, frames.size()))
		report.captures[bus] = row
		if bus == &"Master":
			var end := mini(frames.size(), marks.end[bus])
			row.full = _levels(frames, 0, end)
			_check(row.full.clipped_samples == 0, "Master clipped")
			_check(_write_wav(frames, end, out.path_join("swarm_audio.wav")) == OK, "WAV write")
		_check(row.mix.peak_dbfs > -100.0, "%s silent during mix" % bus)
	_validate(report.captures[&"Turrets"])
	var file := FileAccess.open(out.path_join("swarm_audio.json"), FileAccess.WRITE)
	_check(file != null, "JSON write")
	if file:
		file.store_string(JSON.stringify(report, "\t"))
		file.close()
	print("SWARM_AUDIO ", "PASS" if failures.is_empty() else "FAIL", " ", out, " ", JSON.stringify(report))
	game.queue_free()
	await process_frame
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _mark(key: String) -> void:
	marks[key] = {}
	for bus: StringName in BUSES:
		marks[key][bus] = taps[bus].get_frames_available()

func _tip(mount: AsterTurret) -> Vector3:
	return mount._carriage.to_global(mount._visual_muzzle(-1.0))

func _shot(mount: AsterTurret, fixed_variant: bool) -> Dictionary:
	# Leave LAST_PLAYED, voice ranking and all gains intact.
	if fixed_variant:
		bank._rng.seed = SEED
		if mount.has_meta(AsterTurretAudio.LAST_VARIANT):
			mount.remove_meta(AsterTurretAudio.LAST_VARIANT)
	var tip := _tip(mount)
	var before := bank.metrics.totals.duplicate()
	bank.play_shot(T1, mount, tip)
	var counts := {}
	for key: StringName in [&"requests", &"started", &"pool", &"rate", &"missing", &"distance", &"stolen"]:
		counts[key] = bank.metrics.totals.get(key, 0) - before.get(key, 0)
	if fixed_variant:
		var variant := int(mount.get_meta(AsterTurretAudio.LAST_VARIANT, -1))
		if reference == -1:
			reference = variant
		_check(counts.started == 1 and variant == reference and variant >= 0, "reference variant")
		counts.variant = variant
		counts.metres = tip.distance_to(player.eye.global_position)
		var expected := 5.0 if mount == mounts[0] else 60.0
		_check(absf(counts.metres - expected) < 0.001, "muzzle distance")
	return counts

func _burst(ear: Vector3) -> Dictionary:
	var fleet: AsterAmmoFleet = game.ammo_fleet
	mounts[0].rounds = maxi(1, floori(mounts[0].capacity() * 0.5))
	fleet.drones[0].dispatch(mounts[0])
	var director: AsterAssault = game.assault
	var flyer := ear + Vector3(-5, 2, 8)
	if "--native-swarm" in OS.get_cmdline_user_args():
		var sim := director.native_match
		_check(sim != null and sim.active, "missing native match")
		if sim != null and sim.active:
			# The native roster accepts an entry path on the valley floor,
			# not an individual physics actor on the drone deck.
			var path := PackedVector3Array()
			for z in [38., 28.]:
				path.append(Vector3(29., AsterTerrain.surface_height(29., z) + .04, z))
			_check(sim.send_flight(AsterBug.Kind.FLYER, flyer), "native flyer admission")
			_check(sim.send_ground(AsterBug.Kind.GROUND, path, 0, Vector2.ZERO, 1.), "native ground admission")
	else:
		_check(director.spawn_enemy(flyer, AsterBug.Kind.FLYER) != null, "flyer admission")
		_check(director.spawn_enemy(ear + Vector3(-2, -4, 9), AsterBug.Kind.GROUND) != null, "ground admission")
	var totals := {"near":{}, "far":{}, "extra_pair":{}}
	var next_t1 := 0.0
	var next_rifle := 0.0
	var start := Time.get_ticks_msec()
	while true:
		var elapsed := (Time.get_ticks_msec() - start) * 0.001
		if elapsed >= 2.5:
			break
		# One extra pair at 50 ms challenges the remote gate independently
		# of the normal firing interval. Keep the two sources separate.
		var extra: bool = totals.extra_pair.is_empty() and elapsed >= 0.05 and elapsed < next_t1
		if elapsed >= next_t1 or extra:
			var first := next_t1 == 0.0
			for i in 2:
				var changes := _shot(mounts[i], first)
				var source := "near" if i == 0 else "far"
				if extra:
					totals.extra_pair[source] = changes
				var row: Dictionary = totals[source]
				for key in changes:
					if key not in ["variant", "metres"]:
						row[key] = row.get(key, 0) + changes[key]
			if extra:
				totals.extra_pair.ms = roundi(elapsed * 1000.0)
			else:
				next_t1 += 1.0 / mounts[0].tuning.firing_rate()
		if elapsed >= next_rifle:
			player.weapon_audio.shot()
			next_rifle += 1.0 / player.rifle_tuning.stat(AsterRifleTuning.Path.RATE)
		await physics_frame
		fleet.tick(1.0 / Engine.physics_ticks_per_second)
	_check(totals.near.requests == totals.near.started and totals.near.stolen == 0, "near loss")
	_check(totals.far.rate > 0 and totals.far.started > 0 and totals.far.started + totals.far.rate == totals.far.requests,
		"remote gate")
	_check(not totals.extra_pair.is_empty() and totals.extra_pair.near.started == 1
		and totals.extra_pair.far.rate == 1, "fast repeat did not discriminate by distance")
	var meters := {"Weapon":player.weapon_audio.metrics, "Machines":game.machine_audio.metrics,
		"Bugs":game.bug_movement_audio.metrics}
	if "--native-swarm" in OS.get_cmdline_user_args():
		var cues: Dictionary = game.bug_movement_audio.metrics.cues
		_check(cues.get(&"flyer", 0) > 0 and cues.get(&"scuttle", 0) > 0, "native wings and footfalls")
	for key in meters:
		totals[key] = {"cues":meters[key].cues, "counts":meters[key].totals}
	return totals

func _validate(turrets: Dictionary) -> void:
	for yaw: int in [0, 180]:
		var close: Dictionary = turrets["near_" + str(yaw)]
		var distant: Dictionary = turrets["far_" + str(yaw)]
		var side := 1 if yaw == 0 else -1
		_check((close.right_dbfs - close.left_dbfs) * side > 0.1, "near pan %d" % yaw)
		_check((distant.left_dbfs - distant.right_dbfs) * side > 0.1, "far pan %d" % yaw)
		_check(distant.rms_dbfs > -100.0 and close.rms_dbfs > distant.rms_dbfs, "attenuation %d" % yaw)

func _levels(frames: PackedVector2Array, start: int, stop: int) -> Dictionary:
	var left := 0.0
	var right := 0.0
	var peak := 0.0
	var clipped := 0
	for i in range(start, stop):
		var v := frames[i]
		left += v.x * v.x
		right += v.y * v.y
		peak = maxf(peak, maxf(absf(v.x), absf(v.y)))
		clipped += int(absf(v.x) >= 1.0) + int(absf(v.y) >= 1.0)
	var n := maxi(stop - start, 1)
	return {"start_frame":start, "frames":stop - start, "clipped_samples":clipped,
		"peak_dbfs":linear_to_db(maxf(1e-8, peak)),
		"rms_dbfs":linear_to_db(maxf(1e-8, sqrt((left + right) / (2 * n)))),
		"left_dbfs":linear_to_db(maxf(1e-8, sqrt(left / n))),
		"right_dbfs":linear_to_db(maxf(1e-8, sqrt(right / n)))}

func _write_wav(frames: PackedVector2Array, count: int, path: String) -> Error:
	var bytes := PackedByteArray()
	bytes.resize(count * 4)
	for i in count:
		bytes.encode_s16(i * 4, clampi(roundi(frames[i].x * 32768.0), -32768, 32767))
		bytes.encode_s16(i * 4 + 2, clampi(roundi(frames[i].y * 32768.0), -32768, 32767))
	var stream := AudioStreamWAV.new()
	stream.stereo = true
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.data = bytes
	return stream.save_to_wav(path)
