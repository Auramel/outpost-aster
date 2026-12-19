extends SceneTree

# Fixed-step gameplay checks. Use --display-driver headless --audio-driver CoreAudio
# without --fixed-fps and add --listen after -- for a real-time mixer capture.
const GAME := preload("res://scenes/outpost.tscn")
const Kind := AsterBug.Kind
var game: Node
var player: AsterPlayer
var hud: AsterHUD
var audio: AsterEnvironmentAudio
var assault: AsterAssault
var checks := 0
var failures := 0
var directory := ""

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + label)

func _frames(count: int) -> void:
	for i in count:
		await physics_frame

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file") + 1]
	else:
		AsterSettings.config_path = OS.get_temp_dir().path_join("aster-alerts-%d.cfg" % OS.get_process_id())
	if "--capture-dir" in args:
		directory = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(directory)
		var wide := "--wide" in args
		var size := Vector2i(3440, 1440) if wide else Vector2i(1920, 1080)
		await create_timer(.8).timeout
		await AsterDisplay.apply(root, AsterDisplay.Mode.BORDERLESS if wide else AsterDisplay.Mode.WINDOWED, size)
		await create_timer(.4).timeout
		root.content_scale_size = size
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		await process_frame
		RenderingServer.render_loop_enabled = false
	seed(723)
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([0, 0, 0, 0])
	root.add_child(game)
	current_scene = game
	player = game.player
	audio = game.environment_audio
	hud = game.hud
	assault = game.assault
	assault._timer = INF
	assault._ground_timer = INF
	game.daylight.set_clock(75.0, true)
	await _frames(18)
	if "--listen" in args:
		await _listen()
	else:
		await _health()
		await _intruders()
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER ALERTS ", checks - failures, "/", checks)
	quit(int(failures > 0))

func _snap(label: String) -> void:
	if directory.is_empty():
		return
	await process_frame
	RenderingServer.force_draw()
	var frame := root.get_texture().get_image()
	_check(frame.get_size() == root.content_scale_size and frame.save_jpg(directory.path_join(label + ".jpg"), .96) == OK, label)

func _pulse(fraction: float) -> Vector2:
	player.hp = fraction * player.max_hp
	await _frames(30)
	var peaks := 0
	var last := hud._wound_phase
	var low := 1.0
	var high := 0.0
	for tick in 240:
		await process_frame
		if hud._wound_phase < last:
			peaks += 1
		last = hud._wound_phase
		var value := hud._damage_vignette.modulate.a
		low = minf(low, value)
		high = maxf(high, value)
	print("PULSE ", fraction, " min=", low, " max=", high, " beats=", peaks)
	return Vector2(high - low, peaks)

func _health() -> void:
	await _snap("01-base")
	_check(not hud._damage_vignette.visible, "healthy at spawn")
	var rock := StaticBody3D.new()
	rock.set_meta(AsterArt.FOOTSTEP_SURFACE, &"stone")
	_check(AsterPlayerMovementAudio._surface_at(rock, Vector3.ZERO) == &"concrete", "cliff landing resolves to a hard-surface bank")
	rock.free()
	player.damage(5, INF)
	await _frames(3)
	_check(hud._damage_vignette.visible, "ordinary impact survives")
	await _frames(48)
	_check(not hud._damage_vignette.visible, "no persistent red at high HP")
	for path in player.rifle_tuning.path_count():
		for i in 5:
			player.rifle_tuning.apply_upgrade(path)
	await _frames(6)
	await _snap("02-max")
	var mild := await _pulse(.32)
	var grave := await _pulse(.05)
	_check(mild.x > .05 and grave.x > mild.x * 2.0 and grave.y > mild.y, "wounds increase amplitude and frequency")
	for frame in 60:
		if hud._wound_phase > .96:
			break
		await process_frame
	await _snap("03-critical")
	var phase := hud._wound_phase
	game.set_paused(true)
	await process_frame
	await process_frame
	_check(not hud._damage_vignette.visible and phase == hud._wound_phase, "hidden and frozen on pause")
	game.set_paused(false)
	player.max_hp = 150.0
	player.hp = 45.0
	await _frames(28)
	_check(is_equal_approx(hud._wound_strength, .25), "percentage respects upgraded HP")
	player.hp = 60.0
	await _frames(28)
	_check(not hud._damage_vignette.visible, "healing clears the pulse")
	player.damage(55, INF)
	await _frames(45)
	player.damage(12, INF)
	await _frames(3)
	_check(not player.alive and not hud._damage_vignette.visible, "death clears the pulse")
	await _frames(310)
	_check(player.alive and not hud._damage_vignette.visible, "clean respawn")

func _intruders() -> void:
	var breach := audio._breach
	var signal_clip := breach.stream as AudioStreamWAV
	_check(signal_clip.loop_mode == AudioStreamWAV.LOOP_FORWARD and signal_clip.mix_rate == 48000
			and signal_clip.loop_begin == 31200 and signal_clip.loop_end == 1341600 and not signal_clip.stereo
			and signal_clip.data.decode_s16(signal_clip.loop_end * 2 - 2) == signal_clip.data.decode_s16(signal_clip.loop_begin * 2 - 2),
			"breach recording loops over 42 pulse periods after the opening pulse")
	var start: Vector3 = game.gate.global_position + Vector3(0, .1, 1.15)
	game.gate.toggle_gate()
	player.global_position = AsterCommandLift.LANDING
	await _frames(90)
	var ground := assault.spawn_enemy(start)
	ground.wall = game.gate
	ground.state = &"cross"
	ground.set_physics_process(false)
	var air := assault.spawn_enemy(Vector3(0, 24, 0), Kind.FLYER)
	air.set_physics_process(false)
	await _frames(12)
	_check(not breach.playing and not audio._intrusion, "airlock and high overflight stay silent")
	_check(AsterAssault._in_base(air, Vector3(21.52, 9.0, 13.22))
			and not AsterAssault._in_base(air, Vector3(21.52, 9.0, 19.5)), "low approach over the curved east wing")
	ground.set_physics_process(true)
	for frame in 180:
		if ground.state == &"inside":
			break
		await physics_frame
	ground.set_physics_process(false)
	await _frames(28)
	_check(ground.state == &"inside" and breach.playing and not audio._siren.playing, "actual inner gate crossing")
	_check(not AsterAssault._in_base(ground, start), "pursuit back out through gate clears stale inside state")
	var side: AsterStructure = game.walls[1]
	ground.wall = side
	_check(AsterAssault._in_base(ground, side.global_position - side.outward)
			and not AsterAssault._in_base(ground, side.global_position + side.outward), "curved wall counts the inner face only")
	ground.wall = game.gate
	audio.set_horde_alert(true)
	air.global_position = Vector3(3, 10, 0)
	await _frames(30)
	_check(audio._siren.playing and audio._siren.stream != breach.stream and breach.bus == &"Environment"
			and audio._siren.volume_db < AsterEnvironmentAudio.SIREN_LEVEL, "two different alarms, intrusion has priority")
	game.set_paused(true)
	await process_frame
	_check(breach.stream_paused, "pause retains alarm phase")
	game.set_paused(false)
	ground.damage(10000, Vector3.INF, Vector3.UP, INF)
	await _frames(30)
	_check(breach.playing and not breach.stream_paused and audio.metrics.cues.get(&"breach_siren", 0) == 1, "remaining low flyer keeps one loop")
	air.global_position.z = 46.0
	await _frames(30)
	_check(not breach.playing and audio._siren.playing and is_equal_approx(audio._siren.volume_db, AsterEnvironmentAudio.SIREN_LEVEL), "yard clear restores horde level")
	var delivered := assault.spawn_enemy(game.SPAWN)
	delivered.set_physics_process(false)
	delivered.state = &"carried"
	await _frames(10)
	_check(not breach.playing, "suspended passenger alone is not a breach")
	delivered.state = &"transport_stun"
	await _frames(24)
	_check(breach.playing and audio.metrics.cues.get(&"breach_siren", 0) == 2, "a second alarm on landing")
	game.defeat("test")
	_check(not breach.playing and not audio._siren.playing and audio.active_loops == 0, "defeat stops both channels")

func _listen() -> void:
	_check(AudioServer.get_driver_name() == "CoreAudio", "CoreAudio")
	player.global_position = AsterCommandLift.LANDING
	player.eye.make_current()
	for bed: AsterEnvironmentAudio.Bed in audio._beds.values():
		bed.player.bus = &"Master"
	audio._gust.bus = &"Master"
	var tap := AudioEffectCapture.new()
	tap.buffer_length = 8.0
	var bus := AudioServer.get_bus_index(&"Environment")
	AudioServer.add_bus_effect(bus, tap)
	var bug := assault.spawn_enemy(game.SPAWN)
	bug.set_physics_process(false)
	await create_timer(.35).timeout
	_check(audio._breach.playing and not audio._siren.playing, "intruder triggers only breach")
	audio._breach.seek(25.95)
	await create_timer(.1).timeout
	_check(audio._breach.get_playback_position() > 25.0, "capture starts before the recording's loop point")
	tap.clear_buffer()
	await create_timer(5.2).timeout
	var samples := tap.get_buffer(tap.get_frames_available())
	var level := _level(samples, "BREACH")
	var rate := int(AudioServer.get_mix_rate())
	_check(samples.size() > rate * 5 and level.x > -55 and level.y < 0 and audio._breach.get_playback_position() < 6.0,
			"breach audible across loop at lift landing without clipping")
	var pulses: Array[float] = []
	var high := false
	var block := roundi(rate * .02)
	for start in range(0, samples.size() - block, block):
		var energy := 0.0
		for i in range(start, start + block):
			energy += samples[i].length_squared()
		var loud := linear_to_db(sqrt(energy / (2.0 * block))) > level.x - (6.0 if high else 2.0)
		if loud and not high:
			pulses.append(float(start) / rate)
		high = loud
	print("BREACH pulses=", pulses)
	var regular := pulses.size() >= 7
	for i in range(2, pulses.size()):
		regular = regular and absf(pulses[i] - pulses[i - 1] - .65) < .06
	_check(regular, "pulse rhythm survives the loop")
	audio.set_horde_alert(true)
	await create_timer(.4).timeout
	audio._siren.seek(18.9)
	await create_timer(.1).timeout
	tap.clear_buffer()
	await create_timer(2.6).timeout
	var mix := _level(tap.get_buffer(tap.get_frames_available()), "BOTH")
	_check(audio._siren.playing and audio._breach.playing and is_equal_approx(audio._siren.volume_db,
			audio.SIREN_LEVEL - audio.HORDE_DUCK_DB) and mix.y < 0 and mix.x > -55 and tap.get_discarded_frames() == 0,
			"both recordings audible with stable horde attenuation and no clipping or discarded frames")
	bug.damage(10000, Vector3.INF, Vector3.UP, INF)
	await create_timer(.55).timeout
	_check(not audio._breach.playing and is_equal_approx(audio._siren.volume_db, audio.SIREN_LEVEL), "clear yard restores full horde level")
	tap.clear_buffer()
	await create_timer(3.0).timeout
	var restored := _level(tap.get_buffer(tap.get_frames_available()), "HORDE")
	_check(restored.x > -55 and restored.y < 0 and tap.get_discarded_frames() == 0, "horde continues after breach ends")
	AudioServer.remove_bus_effect(bus, AudioServer.get_bus_effect_count(bus) - 1)

func _level(samples: PackedVector2Array, label: String) -> Vector2:
	var energy := 0.0
	var peak := 0.0
	for sample in samples:
		energy += sample.length_squared()
		peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
	var rms := linear_to_db(sqrt(energy / (2.0 * maxi(1, samples.size()))))
	print(label, " frames=", samples.size(), " RMS=", rms, " peak=", linear_to_db(peak))
	var args := OS.get_cmdline_user_args()
	var output := args.find("--audio-out")
	if output >= 0 and output + 1 < args.size():
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.stereo = true
		wav.mix_rate = int(AudioServer.get_mix_rate())
		var pcm := PackedByteArray()
		pcm.resize(samples.size() * 4)
		for i in samples.size():
			pcm.encode_s16(i * 4, roundi(clampf(samples[i].x, -1.0, 1.0) * 32767))
			pcm.encode_s16(i * 4 + 2, roundi(clampf(samples[i].y, -1.0, 1.0) * 32767))
		wav.data = pcm
		var path := args[output + 1].path_join(label.to_lower() + ".wav")
		_check(wav.save_to_wav(path) == OK, "saved stereo bus capture " + label)
	return Vector2(rms, linear_to_db(peak))
