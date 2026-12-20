extends "res://tests/audio05_matrix.gd"
# Reuse the matrix entry point, stereo metering and PCM writer.
const OPEN := Vector3(0., 2.4, 50.)
const DECK := Vector3(31., 8.6, -3.)
const DEPOT := Vector3(1.56, 8.55, -9.)
const DOOR := DEPOT + Vector3.BACK * 4.5
const WALL := DEPOT + Vector3.RIGHT * 4.5
const YAW := -.75 * PI
var eye: Camera3D
var sound: AsterAcoustics
var turrets: AsterTurretAudio
var readings := {}
var rehearsal := false

func _check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		printerr("FAIL ", label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var driver := AudioServer.get_driver_name()
	rehearsal = driver == "Dummy" and "--rehearse" in args
	if not "--automated" in args or not "--capture-dir" in args or (driver != "CoreAudio" and not rehearsal):
		quit(2)
		return
	folder = args[args.find("--capture-dir") + 1]
	DirAccess.make_dir_recursive_absolute(folder)
	AsterSettings.config_path = folder.path_join("rooms.cfg")
	sample_rate = int(AudioServer.get_mix_rate())
	if not rehearsal and (sample_rate != 48000 or AudioServer.get_speaker_mode() != AudioServer.SPEAKER_MODE_STEREO):
		printerr("Expected stereo 48 kHz")
		quit(2)
		return
	seed(723)
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	eye = player.eye
	eye.make_current()
	sound = game.acoustics
	turrets = game.turret_audio
	for n: Node in [game, game.assault, player, game.machine_audio, game.bug_movement_audio]:
		n.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	game.machine_audio.stop_all()
	game.bug_movement_audio.stop_all()
	game.environment_audio.stop_all()
	# Leave Master processing intact. Only the signal after the tap is padded.
	post.buffer_length = 5.
	AudioServer.add_bus_effect(0, post)
	var pad := AudioEffectAmplify.new()
	pad.volume_db = -60.
	AudioServer.add_bus_effect(0, pad)
	await create_timer(.4).timeout
	for room in ["dry", "canyon", "deck", "hall"]:
		var at: Vector3 = {"dry": OPEN, "canyon": OPEN, "deck": DECK, "hall": DEPOT}[room]
		await _take(room, at + Vector3.BACK * 4.5, 0., [at], true)
	for point in ["door", "wall"]:
		var at := DOOR if point == "door" else WALL
		await _take(point + "-bypass", DEPOT, YAW, [at], false)
		await _take(point, DEPOT, YAW, [at], true, 1. if point == "wall" else 0.)
	await _take("both", DEPOT, YAW, [DOOR, WALL], true, 1.)
	await _take("turned", DEPOT, YAW + PI, [DOOR, WALL], true, 1.)
	var window := Vector3(10., 17.7, 7.)
	await _take("command", window, -PI * .5, [window + Vector3.RIGHT * 4.5], true)
	await _take("window", window, PI * .5, [window + Vector3.LEFT * 4.5], true, .74)
	var gallery := Vector3(16.75, 17.67, -3.)
	await _take("lift", gallery, PI, [gallery + Vector3.BACK * 4.5], true)
	var centre_hall := Vector3(16.64, 17.7, 7.)
	await _take("roof", centre_hall, 0., [centre_hall + Vector3.UP * 4.5], true, 1.)
	var slab := Vector3(31., 13.2, -3.)
	await _take("sky", OPEN, 0., [OPEN + Vector3.UP * 4.5], true)
	await _take("slab", slab, 0., [slab + Vector3.UP * 4.5], true, 1.)
	var gate: AsterStructure = game.entry_gates[0]
	var centre := gate.global_position + Vector3(.35, 1.4, 0.)
	var side := Vector3.BACK * 2.25
	await _take("closed", centre + side, 0., [centre - side], true, 1.)
	_check(gate.toggle_gate(), "gate begins to open")
	gate.tick(AsterStructure.GATE_TRAVEL_TIME)
	await _take("opened", centre + side, 0., [centre - side], true)
	await _burst()
	if not rehearsal:
		_verify_levels()
	var report := {"recordings":readings, "driver":driver, "rate":sample_rate, "failures":failed,
		"discarded_frames":post.get_discarded_frames(), "acoustics":sound.stats()}
	var file := FileAccess.open(folder.path_join("rooms.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	print("AUDIO ROOMS ", readings.size(), " failures=", failed, " ", driver)
	current_scene = null
	game.free()
	for i in 4:
		await process_frame
	quit(int(failed > 0))

func _take(label: String, ear: Vector3, yaw: float, points: Array, enabled: bool, last_cover := 0.) -> void:
	turrets.stop_all()
	eye.global_position = ear
	eye.global_rotation = Vector3(0., yaw, 0.)
	sound.enabled = enabled
	turrets.acoustics = null if label == "dry" else sound
	for i in 12:
		await physics_frame
	var sources: Array[Node3D] = []
	var row := {"ear": ear, "yaw_deg": rad_to_deg(yaw), "obstruction_enabled": enabled and label != "dry", "sources": []}
	for at: Vector3 in points:
		var source := Node3D.new()
		game.add_child(source)
		source.global_position = at
		sources.append(source)
		var room := sound.zone(at, source)
		var cover := sound.prime(at, source)
		_check(is_equal_approx(ear.distance_to(at), 4.5), label + " distance")
		_check(is_equal_approx(cover, last_cover if at == points.back() else 0.), label + " cover " + str(cover))
		if label in ["canyon", "deck", "hall"]:
			_check(String(room) == label, label + " wet room " + room)
		row.sources.append({"at": at, "room": room, "cover": cover, "layers": []})
	await physics_frame
	post.clear_buffer()
	for source in sources:
		# Each report uses the same take even when the two emitters fire together.
		turrets._rng.seed = 723
		turrets.play_shot(AsterTurretTuning.Type.STINGER, source, source.global_position)
	var dry_count := 0
	var wet_count := 0
	var mech_count := 0
	for v in turrets._voices:
		if not v.playing:
			continue
		dry_count += int(v.layer == &"dry")
		wet_count += int(v.layer == &"wet")
		mech_count += int(v.layer == &"mech")
		_check(v.stream.resource_path.ends_with("_03.wav") and is_equal_approx(v.level, -18.),
			label + " consistent T2 take and gain")
		for emitter: Dictionary in row.sources:
			if emitter.at == v.global_position:
				emitter.layers.append({"take": v.stream.resource_path.get_file(), "base_db": v.level,
					"initial_db": v.volume_db, "cutoff_hz": v.attenuation_filter_cutoff_hz,
					"filter_db": v.attenuation_filter_db})
	_check(dry_count == points.size() and mech_count == points.size()
		and wet_count == (0 if label == "dry" else points.size()), label + " layers")
	await _record(label, row, 2.1)
	for source in sources:
		source.free()

func _burst() -> void:
	turrets.stop_all()
	eye.global_rotation = Vector3(0., PI, 0.)
	var start := Vector3(1.56, 8.55, -6.4)
	eye.global_position = start
	player.weapons.issue(Catalog.Kind.LMG)
	player.weapon_audio._rng.seed = 723
	player.magazine = player.magazine_capacity()
	player._shot_timer = 0.
	for i in 20:
		await physics_frame
	var before := player.magazine
	var stats := player.weapon_audio.shot_stats[&"lmg"]
	var old := stats.duplicate()
	var zones := []
	var layers := {}
	var tick := 0
	post.clear_buffer()
	while before - player.magazine < 28 and tick < 160:
		await physics_frame
		eye.global_position = start.lerp(DEPOT, clampf((tick - 12) / 88., 0., 1.))
		player._shot_timer = maxf(-DT, player._shot_timer - DT)
		if player._shot_timer <= 0.:
			var free_layer: AsterWeaponAudio.Voice
			for voice in player.weapon_audio._wet:
				if not voice.playing:
					free_layer = voice
					break
			var zone := sound.zone(eye.global_position, eye)
			player.fire_rifle()
			if zones.is_empty() or zones.back().room != zone:
				zones.append({"room": zone, "shot": before - player.magazine, "at": eye.global_position})
			if free_layer and free_layer.playing:
				_check(free_layer.cue == zone, "M75 reflection belongs to emitter room")
				layers[zone] = layers.get(zone, 0) + 1
		tick += 1
	var spent := before - player.magazine
	var started: int = stats.started - old.started
	_check(spent == 28 and started == spent, "M75 attacks")
	_check(zones.size() == 2 and layers.has(&"deck") and layers.has(&"hall"), "M75 transition " + str(zones))
	await _record("m75", {"zones":zones, "spent":spent, "started":started, "reflections":layers}, 3.2)

func _record(label: String, row: Dictionary, seconds: float) -> void:
	readings[label] = row
	print("ROOM ", label, " ", JSON.stringify(row))
	if rehearsal:
		if label == "m75":
			await create_timer(1.2).timeout
		return
	var count := roundi(sample_rate * seconds)
	var timeout := Time.get_ticks_msec() + 5000
	while post.get_frames_available() < count and Time.get_ticks_msec() < timeout:
		await process_frame
	if post.get_frames_available() < count:
		_check(false, label + " too few audio frames")
		return
	var frames := post.get_buffer(count)
	var levels := _levels(frames, 0, count)
	row.full = levels
	_check(levels.clipped_samples == 0 and post.get_discarded_frames() == 0, label + " intact")
	_check(_write_wav(frames, count, folder.path_join(label + ".wav")) == OK, label + " saved")
	var onset := 0
	while onset < count and frames[onset].length_squared() < 1e-8:
		onset += 1
	if onset > sample_rate * .25:
		_check(false, label + " missing onset")
		return
	row.attack = _levels(frames, onset, onset + 4800)
	row.attack.high_dbfs = _high(frames, onset, onset + 4800)
	row.tail = _levels(frames, onset + 24000, onset + 76800)
	print("LEVEL ", label, " ", JSON.stringify(row.attack))

# Two biquads, 4th order Butterworth high-pass at 4 kHz. Analysis only.
func _high(frames: PackedVector2Array, first: int, last: int) -> float:
	var band := frames.slice(first, last)
	var w := TAU * 4000. / sample_rate
	for q: float in [.5411961, 1.306563]:
		var alpha := sin(w) / (2. * q)
		var a1 := -2. * cos(w) / (1. + alpha)
		var a2 := (1. - alpha) / (1. + alpha)
		var b0 := (1. + cos(w)) / (2. * (1. + alpha))
		var x1 := Vector2.ZERO
		var x2 := Vector2.ZERO
		var y1 := Vector2.ZERO
		var y2 := Vector2.ZERO
		for i in band.size():
			var x := band[i]
			band[i] = b0 * (x - 2. * x1 + x2) - a1 * y1 - a2 * y2
			x2 = x1
			x1 = x
			y2 = y1
			y1 = band[i]
	return _levels(band, 0, band.size()).rms_dbfs

func _verify_levels() -> void:
	for row: Dictionary in readings.values():
		if not row.has("attack"):
			return
	for point in ["slab", "roof", "closed"]:
		var reference: Dictionary = readings.opened if point == "closed" else readings.sky
		_check(reference.attack.rms_dbfs > readings[point].attack.rms_dbfs + 4.
			and reference.attack.high_dbfs > readings[point].attack.high_dbfs + 9., point + " attenuation")
	var wall: Dictionary = readings.wall.attack
	var bypass: Dictionary = readings["wall-bypass"].attack
	var loss: float = bypass.rms_dbfs - wall.rms_dbfs
	_check(loss > 4. and bypass.high_dbfs - wall.high_dbfs > loss + 5., "highs attenuated beyond level reduction")
	_check(absf(readings.door.attack.high_dbfs - readings["door-bypass"].attack.high_dbfs) < 1., "door unaffected")
	_check(readings.both.attack.right_dbfs > readings.both.attack.left_dbfs + 1. and
		readings.turned.attack.left_dbfs > readings.turned.attack.right_dbfs + 1., "stereo follows turn")
