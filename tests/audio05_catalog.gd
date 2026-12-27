extends SceneTree
# Also runs as an external script on the actual exported PCK.
const Bank = preload("res://scripts/audio_05_bank.gd")
const Personal = preload("res://scripts/stcs_audio.gd")
const Types = AsterTurretTuning.Type
const VIEW_COUNTS := {&"Aster02":6, &"S12":3, &"RG4":4, &"M75":8, &"DK12":4, &"T1":4,
	&"T2":3, &"T3":4, &"Grad":4, &"T5":2, &"F3":3, &"P8":2, &"RG4_Hit":3,
	&"Grad_Hit":3, &"Grad_Cluster":2}
var failures := 0
var checks := 0
var seen := {}
var imported := 0
var source_root: String
var game: Node
var mount: Node3D
var ear: Vector3

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	var i := args.find("--sources")
	source_root = args[i + 1] if i >= 0 else ProjectSettings.globalize_path("res://")
	AsterSettings.config_path = OS.get_temp_dir().path_join("audio05-catalog-%d.cfg" % OS.get_process_id())
	_check(Bank.PROFILES.size() == VIEW_COUNTS.size() and not Bank.PROFILES.has(&"T4"), "one approved launcher")
	for id in VIEW_COUNTS:
		var profile: Dictionary = Bank.PROFILES[id]
		var count: int = VIEW_COUNTS[id]
		var world := Bank.ANCHORS.has(id)
		for role in [&"near",&"wet_canyon",&"wet_deck",&"wet_hall"]:
			_check(profile.has(role), "missing " + id + "/" + role)
		_check(profile.has(&"mid") == world and profile.has(&"far") == world, "perspectives " + id)
		for role in profile:
			_check(profile[role].size() == count, "variant count " + id + "/" + role)
			for index in count:
				var clip: AudioStreamWAV = profile[role][index]
				_pcm(clip)
				_check(clip.resource_path.ends_with("_%02d.wav" % (index+1)), "linked index " + id)
				if role in [&"mid",&"far"]:
					_check(clip.get_length() == profile.near[index].get_length(), "phase length " + id)
	for id in Bank.ACTIONS:
		for role in Bank.ACTIONS[id]:
			for clip in Bank.ACTIONS[id][role]:
				_pcm(clip)
	_check(seen.size() == 350 and imported == 334, "PCM coverage")
	for id in Personal.PROFILES:
		var count := 3 if id in [&"rifle",&"lmg"] else 2
		for layer in [&"fire",&"canyon",&"deck",&"hall"]:
			var takes: Array = Personal.PROFILES[id][layer]
			_check(takes.size() == count, "hand-held takes " + id + "/" + layer)
			for index in takes.size():
				_pcm(takes[index])
				_check(takes[index].resource_path.ends_with("/%s/%s_%02d.wav" % [id, layer, index+1]), "same take on every return")
		for clip in Personal.ACTIONS[id].values():
			_pcm(clip)
	_check(seen.size() == 417, "additional 12 shots, 36 matching returns and 19 actions")
	_check(FileAccess.file_exists("res://assets/audio/audio-05/CREDITS.txt"), "credit file")
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	for node: Node in [game, game.assault, game.player]:
		node.set_physics_process(false)
	game.player.eye.make_current()
	game.player.eye.global_position = Vector3(0, 68, 0)
	ear = game.player.eye.global_position
	mount = Node3D.new()
	game.add_child(mount)
	await physics_frame
	_perspectives()
	_pressure()
	await _independent()
	_mixer()
	await _lifecycle()
	_check(game.turret_audio._voices.size() == 48 and game.impact_audio._voices.size() == 12, "unchanged pool budgets")
	print("AUDIO05 CATALOG checks=", checks, " failures=", failures, " PCM=", seen.size(), " new=", imported)
	current_scene = null
	game.free()
	for tick in 15:
		await process_frame
		# Let the audio thread release stopped streams even under --fixed-fps.
		OS.delay_msec(12)
	quit(int(failures != 0))

func _pcm(clip: AudioStreamWAV) -> void:
	var key := clip.resource_path
	_check(not seen.has(key), "duplicate path " + key)
	seen[key] = true
	imported += int(key.contains("/audio-05/"))
	_check(clip.mix_rate == 48000 and not clip.stereo and clip.format == AudioStreamWAV.FORMAT_16_BITS
		and clip.loop_mode == AudioStreamWAV.LOOP_DISABLED, "mono PCM " + key)
	var raw := FileAccess.get_file_as_bytes(source_root.path_join(key.trim_prefix("res://")))
	var pos := 12
	while pos + 8 <= raw.size():
		var length := raw.decode_u32(pos + 4)
		if raw.slice(pos, pos + 4).get_string_from_ascii() == "data":
			_check(raw.slice(pos + 8, pos + 8 + length) == clip.data, "sample preservation " + key)
			return
		pos += 8 + length + (length & 1)
	_check(false,"missing source data " + key)

func _perspectives() -> void:
	for id in Bank.ANCHORS:
		var anchors: Vector4 = Bank.ANCHORS[id]
		var type := AsterTurretAudio.FAMILY.find(id)
		var pool: AsterSpatialReports = game.turret_audio if type >= 0 else game.impact_audio
		var distances := [anchors.x, (anchors.x + anchors.y)*.5, anchors.y, (anchors.y + anchors.z)*.5,
			anchors.z, anchors.w - .01, anchors.w, anchors.w + 1.]
		for i in distances.size():
			var distance: float = distances[i]
			pool.stop_all()
			pool._rng.seed = 734
			pool._previous.clear()
			for k in [pool.LAST_VARIANT, AsterTurretAudio.LAST_PLAYED]:
				if mount.has_meta(k):
					mount.remove_meta(k)
			var before := int(pool.metrics.totals.get(&"started", 0))
			var at := ear + Vector3.RIGHT * distance
			if type >= 0:
				game.turret_audio.play_shot(type, mount, at)
			else:
				game.impact_audio.detonation(id, at)
			var direct := 0
			var sum := 0.
			var take := -1
			for v in pool._voices:
				if not v.playing:
					continue
				var number := int(v.stream.resource_path.get_basename().right(2))
				_check(take < 0 or number == take, "same take " + id)
				take = number
				var turret: bool = id in AsterTurretAudio.FAMILY or id in [&"Grad_Hit",&"Grad_Cluster"]
				_check(v.global_position == at and v.bus == (&"Turrets" if turret else &"Weapon"), "bus and emitter " + id)
				if v.layer in [&"dry",&"pair"]:
					direct += 1
					sum += db_to_linear(v.level)
			var wanted := 0 if i >= 6 else 2 if i in [1,3] else 1
			_check(direct == wanted and int(pool.metrics.totals.get(&"started",0)) == before + int(i < 6),
				"one event, correct layers %s at %.2f" % [id, distance])
			if direct:
				var gain: float = AsterTurretAudio.LEVEL_DB[type] if type >= 0 else AsterImpactAudio.PROFILES[id][1]
				_check(is_equal_approx(sum, db_to_linear(gain)), "linear gain " + id)
		pool.stop_all()

func _pressure() -> void:
	var pool: AsterTurretAudio = game.turret_audio
	var before := int(pool.metrics.totals.get(&"started",0))
	for i in 48:
		pool.play_shot(Types.STINGER, mount, ear + Vector3.RIGHT * 18.)
	_check(pool.metrics.totals.started == before + 48 and pool.metrics.totals.get(&"simplified",0) > 0
		and pool.metrics.totals.get(&"layer_reclaimed",0) > 0, "48 attacks survive secondary exhaustion")
	var occupied := 0
	for v in pool._voices:
		occupied += int(v.playing and v.layer == &"dry")
		_check(is_equal_approx(v.level, AsterTurretAudio.LEVEL_DB[Types.STINGER]), "reclaimed pair restores dry gain")
	_check(occupied == 48, "no extras after saturation")
	pool.play_shot(Types.DREADNOUGHT, mount, ear)
	_check(pool.metrics.totals.get(&"pool",0) == 1, "fresh reports protected")
	pool.stop_all()
	for i in 42:
		pool.play_shot(Types.STINGER, mount, ear + Vector3.RIGHT * 45.)
	pool.play_shot(Types.STINGER, mount, ear + Vector3.RIGHT * 26.5)
	_check(pool._idle.size() == 5 and pool._extras == 0, "transition protects all five spare seats")
	pool.stop_all()
	pool.play_shot(Types.STINGER, mount, ear + Vector3.RIGHT * 26.5)
	for v in pool._voices:
		if v.playing and v.layer == &"pair":
			var main := v.companion
			main.fade(1.25)
			v.reclaim()
			_check(is_equal_approx(main.level, -19.25), "pair recovery preserves envelope")
			main.fade(2.)
			_check(is_equal_approx(main.level, -20.), "next fade preserves recovered gain")
	pool.stop_all()
	game.acoustics.dense_horde = true
	var attacks := int(pool.metrics.totals.started)
	for i in 12:
		pool.play_shot(Types.STINGER, mount, ear + Vector3.RIGHT * 18.)
	_check(pool.metrics.totals.started == attacks + 12 and pool._extras == 4, "horde trims only secondary layers")
	pool.stop_all()
	game.acoustics.dense_horde = false
	pool.case_hit(&"T3", ear + Vector3.LEFT, true)
	_check(pool.metrics.totals.get(&"case_started",0) == 1, "late contact after pool release")
	pool.stop_all()

func _independent() -> void:
	var pool: AsterTurretAudio = game.turret_audio
	var other := Node3D.new()
	game.add_child(other)
	for side in [-1,1]:
		for tick in 5:
			await physics_frame
		var station := mount if side == -1 else other
		pool.play_shot(Types.DREADNOUGHT, station, ear + Vector3.RIGHT * side * 15.)
	var left := 0
	var right := 0
	for v in pool._voices:
		if v.playing and v.layer == &"dry":
			left += int(v.global_position.x == -15.)
			right += int(v.global_position.x == 15.)
	_check(left == 1 and right == 1, "two distinct T5 origins")
	pool.stop_all()
	var previous := -1
	for i in 15:
		pool.play_shot(Types.BULBA, mount, ear + Vector3.RIGHT * 6.)
		var current := int(mount.get_meta(pool.LAST_VARIANT))
		_check(current != previous and current < 4, "no immediate Grad repeat")
		previous = current
		pool.stop_all()

func _mixer() -> void:
	var cfg := ConfigFile.new()
	var weapon := AudioServer.get_bus_index(&"Weapon")
	var turrets := AudioServer.get_bus_index(&"Turrets")
	var env := AudioServer.get_bus_index(&"Environment")
	_check(AsterSettings.AUDIO_BUSES.size() == 7, "master plus six independent groups")
	for group in ["turrets", "weapon"]:
		cfg.set_value("audio", group, -60.)
		_check(cfg.save(AsterSettings.config_path) == OK, "isolated group preferences")
		AsterSettings.load_from_disk()
		_check(AudioServer.is_bus_mute(weapon) == (group == "weapon")
			and AudioServer.is_bus_mute(turrets) == (group == "turrets")
			and not AudioServer.is_bus_mute(env), "independent controls " + group)
		cfg.clear()
	_check(cfg.save(AsterSettings.config_path) == OK, "restore defaults")
	AsterSettings.load_from_disk()

func _lifecycle() -> void:
	var guns: AsterTurretAudio = game.turret_audio
	var bursts: AsterImpactAudio = game.impact_audio
	game.player.weapon_audio.shot()
	guns.play_shot(Types.DREADNOUGHT, mount, ear + Vector3.RIGHT * 7.)
	bursts.detonation(&"P8", ear + Vector3.FORWARD * 3.)
	await physics_frame
	var n := int(bursts.metrics.totals.started)
	game.set_paused(true)
	bursts.detonation(&"F3", ear)
	_check(bursts.metrics.totals.started == n and not guns.can_process(), "pause blocks new reports")
	game.set_paused(false)
	_check(guns.can_process() and bursts.can_process(), "resume restores both pools")
	game.player.damage(game.player.hp, INF)
	var local := 0
	for child in game.player.weapon_audio.get_children():
		if child is AudioStreamPlayer3D or child is AudioStreamPlayer:
			local += int(child.playing)
	_check(not game.player.alive and local == 0 and game.respawn_left > 0., "death silences local players")
	game.player.respawn(game.player.position)
	game.player.weapon_audio.shot()
	_check(game.player.alive and game.player.weapon_audio._shots.any(func(v): return v.playing), "fresh attack after respawn")
	game.defeat("Audio control")
	bursts.detonation(&"Grad_Hit", ear)
	var live := 0
	for pool in [guns, bursts, game.player.weapon_audio]:
		for child in pool.get_children():
			if child is AudioStreamPlayer3D or child is AudioStreamPlayer:
				live += int(child.playing)
	_check(live == 0 and bursts.metrics.totals.started == n, "defeat stops and blocks reports")
