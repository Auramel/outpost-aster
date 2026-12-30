extends SceneTree
# Same external driver for a0b431f and Audio-05. Real time, audio device at 48 kHz.
const Catalog = preload("res://scripts/weapon_tuning.gd")
const DT := 1.0 / 60.0
const FAMILY := [&"rifle", &"sniper", &"launcher", &"lmg", &"shotgun"]
var game: Node
var player: AsterPlayer
var pre := AudioEffectCapture.new()
var post := AudioEffectCapture.new()
var taps := {}
var sample_rate := 48000
var folder: String
var failed := 0
var rows := []
var armed := false
var crowd := []
var clock := 0

# Cover a full belt, including the tail and CoreAudio scheduling slack.
func _capture_seconds() -> float:
	var lmg := player.weapons.tunings[Catalog.Kind.LMG] as AsterTuning
	return maxf(17., ceilf(lmg.stat(Catalog.P.MAGAZINE) / lmg.stat(Catalog.P.RATE)) + 5.)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args or not "--capture-dir" in args or AudioServer.get_driver_name() != "CoreAudio":
		quit(2)
		return
	folder = args[args.find("--capture-dir") + 1]
	DirAccess.make_dir_recursive_absolute(folder)
	armed = "--audio05" in args
	AsterSettings.config_path = folder.path_join("matrix.cfg")
	sample_rate = int(AudioServer.get_mix_rate())
	assert(sample_rate == 48000 and AudioServer.get_speaker_mode() == AudioServer.SPEAKER_MODE_STEREO)
	seed(723)
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	for n: Node in [game, game.assault, player]:
		n.set_physics_process(false)
	player.eye.make_current()
	player.position = Vector3(0., AsterTerrain.surface_height(0., 50.) + .025, 50.)
	player.rotation.y = 0.
	player.eye.rotation.x = .18
	if armed:
		game.get("acoustics").enabled = not "--open" in args
	for i in 12:
		var s := Node3D.new()
		game.add_child(s)
		s.global_position = player.eye.global_position + Vector3(16.0 * cos(i * 2.4), 2., 15.0 * sin(i * 2.4))
		crowd.append(s)
	for n in [game.turret_audio, player.weapon_audio, player.movement_audio, game.environment_audio]:
		if "_rng" in n:
			n._rng.seed = 723
	# Taps precede an output-only pad. It keeps the automatic test quiet without touching user volume.
	var seconds := _capture_seconds()
	for tap: AudioEffectCapture in [pre, post]:
		tap.buffer_length = seconds
	AudioServer.add_bus_effect(0, pre, 0)
	AudioServer.add_bus_effect(0, post)
	var pad := AudioEffectAmplify.new()
	pad.volume_db = -60.
	AudioServer.add_bus_effect(0, pad)
	for bus in ["Weapon", "Turrets", "Environment", "PlayerMovement", "Bugs"]:
		var tap := AudioEffectCapture.new()
		tap.buffer_length = seconds
		taps[bus] = tap
		AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), tap)
	await create_timer(.55).timeout
	for scene in ["quiet","wall","battle"]:
		var wall: Node3D
		# Suppress FX explicitly as the weapon can retract behind the cover after the first tick.
		player.set_fire_fx_visible(scene != "wall")
		if scene == "wall":
			wall = AsterArt.collider(game,Vector3(4.,4.,.2),player.eye.to_global(Vector3(0,0,-.57)),AsterArt.SOLID)
		if scene == "battle":
			game.daylight.storm_strength = .92
			game.environment_audio.set_horde_alert(true)
			game.environment_audio.set_breach_alert(true)
			game.assault.spawn_enemy(player.position + Vector3(4, 2, 1), AsterBug.Kind.FLYER)
			game.assault.spawn_enemy(player.position + Vector3(-3, 0, 3), AsterBug.Kind.GROUND)
		await physics_frame
		await physics_frame
		for rank in [0,5]:
			for id in 5:
				await _series(scene, rank, id)
		if is_instance_valid(wall):
			wall.free()
		if scene == "battle":
			game.environment_audio.set_breach_alert(false)
			game.environment_audio.set_horde_alert(false)
		# Rebuild the isolated tunings between environments, with no change to inventory prices.
		for tune: AsterTuning in player.weapons.tunings:
			if tune:
				for path in tune.path_count():
					tune._levels[path] = 0
	var report := {"rows":rows,"driver":AudioServer.get_driver_name(),"rate":sample_rate,"failures":failed,
		"turrets":game.turret_audio.metrics.totals,"environment":game.environment_audio.metrics.cues}
	if armed:
		report["acoustics"] = game.get("acoustics").stats()
		report["impacts"] = game.get("impact_audio").metrics.cues
	var file := FileAccess.open(folder.path_join("matrix.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t"))
	file.close()
	print("AUDIO MATRIX ", rows.size(), " failures=", failed)
	current_scene = null
	game.free()
	await process_frame
	await process_frame
	quit(int(failed > 0))

func _series(scene: String, rank: int, id: int) -> void:
	var tune: AsterTuning = player.weapons.tunings[id]
	var factory := "enhanced" in tune
	if factory:
		tune.set("enhanced", rank != 0)
	elif rank:
		# Retain the former loadout for the archived Audio-05 baseline.
		for path in tune.path_count():
			for level in tune.level_cap(path):
				tune.apply_upgrade(path)
	if id != player.weapons.primary:
		player.weapons.issue(id)
	player.magazine = player.magazine_capacity()
	player.reserve = player.reserve_capacity()
	player._shot_timer = 0.
	player.clear_aim()
	player._update_aim(.4, false)
	player.weapon_audio._rng.seed = 723 + id
	var full := scene == "battle" and id == 3
	var limit: int = player.magazine if full else [5,1,1,10,1][id]
	var label := "%s-r%d-%s" % [scene,rank,FAMILY[id]]
	if factory:
		label = "%s-%s-%s" % [scene, "enhanced" if rank else "standard", FAMILY[id]]
	await create_timer(.09).timeout
	for tap: AudioEffectCapture in [pre,post] + taps.values():
		tap.clear_buffer()
	var old := player.weapon_audio.metrics.totals.duplicate()
	var start := int(player.weapon_audio.metrics.cues.get(&"shot",0))
	var begin := player.magazine
	var requested := 0
	var peak := 0
	var frames := []
	var tail := 36 if id != 1 else 47
	var last := Time.get_ticks_usec()
	var tick := 0
	var max_ticks := ceili((limit / tune.stat(Catalog.P.RATE) + 1.) / DT) + tail
	while tick < max_ticks:
		await physics_frame
		var now := Time.get_ticks_usec()
		frames.append((now-last) * .001)
		last = now
		tick += 1
		player._recoil = move_toward(player._recoil,0.,DT*.64)
		player._set_view_kick(move_toward(player._view_kick,0.,DT*.24))
		player._shot_timer = maxf(-DT, player._shot_timer - DT)
		if requested < limit and player._shot_timer <= 0.:
			player.fire_rifle()
			requested += 1
			if scene == "wall":
				var gun := player._gun_flash if id == 0 else player.weapon_view._flash
				if gun.visible:
					failed += 1
		elif requested == limit:
			tail -= 1
			if tail <= 0:
				break
		if scene == "battle":
			_battle()
		player._update_aim(DT,false)
		game.ballistics.tick(DT)
		var voices := 0
		for v in player.weapon_audio._shots:
			voices += int(v.playing)
		peak = maxi(peak,voices)
	var attacks := int(player.weapon_audio.metrics.cues.get(&"shot",0)) - start
	var spent := begin - player.magazine
	var events := {}
	for k in player.weapon_audio.metrics.totals:
		events[k] = player.weapon_audio.metrics.totals[k] - old.get(k,0)
	var row := {"name":label,"spent":spent,"requests":requested,"started":attacks,"peak_shots":peak,"counts":events}
	frames.sort()
	row.frame_p95_ms = frames[int(.95 * frames.size())]
	row.frame_max_ms = frames.back()
	if armed:
		row.stats = player.weapon_audio.get("shot_stats").get(FAMILY[id],{}).duplicate()
	if full:
		player.reload_rifle()
		row.reload = player.reload_left > 0
		if not row.reload:
			failed += 1
		player.reload_left = 0.
	if spent != limit or (armed and attacks != spent):
		failed += 1
	var all := taps.duplicate()
	all["pre"] = pre
	all["post"] = post
	for key in all:
		var tap: AudioEffectCapture = all[key]
		var samples := tap.get_buffer(tap.get_frames_available())
		if samples.is_empty() or tap.get_discarded_frames() > 0:
			failed += 1
		row[key] = _levels(samples,0,samples.size())
		if key == "post":
			if row[key].clipped_samples:
				failed += 1
			if _write_wav(samples,samples.size(),folder.path_join(label+".wav")) != OK:
				failed += 1
	print("MATRIX ",label," ",spent,"/",attacks," peak=",peak," dBFS=",row.pre.peak_dbfs,"/",row.post.peak_dbfs," errors=",failed)
	rows.append(row)

func _battle() -> void:
	clock += 1
	for i in crowd.size():
		var type := i % 5
		if (clock + i * 7) % int([6,48,5,39,156][type]) == 0:
			game.turret_audio.play_shot(type,crowd[i],crowd[i].global_position)
	if clock % 26 == 2:
		player.movement_audio._foot(&"sand", &"walk")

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
