extends SceneTree

const MIX = preload("res://scripts/audio_mix.gd")
const CATALOG = preload("res://scripts/audio_catalog.gd")
const OUTPOST := preload("res://scenes/outpost.tscn")
const MENU := preload("res://scenes/main_menu.tscn")
const TEST_LEVELS := [0.24, 0.0, 0.47, 0.0, 0.68, 0.18, 0.0]

var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"_run")

func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var catalog_arg := args.find("--catalog-file")
	if catalog_arg >= 0 and catalog_arg + 1 < args.size():
		var file := FileAccess.open(args[catalog_arg + 1], FileAccess.WRITE)
		if file == null:
			quit(2)
			return
		file.store_string(JSON.stringify(_inventory(), "  ") + "\n")
		file.close()
		quit()
		return
	var file_arg := args.find("--settings-file")
	if file_arg < 0 or file_arg + 1 >= args.size():
		printerr("Pass --settings-file to use an isolated settings profile.")
		quit(2)
		return
	AsterSettings.config_path = args[file_arg + 1]
	if "--persist-read" in args:
		AsterSettings.load_from_disk()
		_check(is_equal_approx(AsterSettings.volume, 0.57), "master persisted across launch")
		_check(is_equal_approx(AsterSettings.barrage_audio, 0.31), "barrage persisted across launch")
		for index in TEST_LEVELS.size():
			_check(is_equal_approx(AsterSettings.audio_levels[index], TEST_LEVELS[index]), "category persisted across launch: %s" % MIX.KEYS[index])
			_check(AudioServer.is_bus_mute(AudioServer.get_bus_index(MIX.CATEGORIES[index])) == (TEST_LEVELS[index] == 0.0), "mute persisted across launch: %s" % MIX.KEYS[index])
		_finish()
		return
	var legacy := ConfigFile.new()
	legacy.set_value("audio", "volume", 0.49)
	legacy.set_value("audio", "barrage", 0.26)
	legacy.set_value("display", "barrage_shake", 0.66)
	_check(legacy.save(AsterSettings.config_path) == OK, "isolated legacy fixture written")
	AsterSettings.load_from_disk()
	_check(is_equal_approx(AsterSettings.volume, .49) and is_equal_approx(AsterSettings.barrage_audio, .26), "legacy values migrate")
	_check(AsterSettings.audio_levels == MIX.DEFAULTS, "new categories use defaults with legacy files")
	_check(AudioServer.get_bus_effect(0, 0) is AudioEffectHardLimiter, "master limiter in the actual bus graph")
	for key: StringName in MIX.ROOMS:
		var bus := AudioServer.get_bus_index(MIX.ROOMS[key])
		_check(AudioServer.get_bus_send(bus) == key and AudioServer.get_bus_effect(bus, 0) is AudioEffectReverb, "interior remains on category volume: %s" % key)
	_check(AudioServer.get_bus_send(AudioServer.get_bus_index(MIX.BARRAGE)) == MIX.WEAPONS, "battery inherits the weapons category")
	var remaining := {}
	var counts := 0
	var catalog := CATALOG.build()
	for id in catalog:
		var cue: CATALOG.Cue = catalog[id]
		_check(cue.clips.size() > 0 and cue.limit > 0, "registered cue is configured: %s" % id)
		for bank in [cue.clips, cue.middle, cue.far]:
			for path in bank:
				if not remaining.has(path):
					var stream := AsterSound.sample(path)
					_check(stream != null and stream.get_length() > .025, "registered sound imports: %s" % path)
					remaining[path] = true
					counts += 1
	for file in AsterSound.WEATHER:
		var loop := AsterSound.loop_stream(file)
		_check(loop != null and loop.loop and loop.get_length() > 20.0, "seamless environment stream %s" % file)
	for id in CATALOG.ALERTS:
		_check(AsterSound.sample("voice_%s.wav" % id) != null, "Russian line imports %s" % id)
	for cue in AsterAudioScore.CUES:
		for version in [1, 2]:
			_check(AsterSound.sample("score_%s_%02d.ogg" % [cue, version]) != null, "score variant imports %s:%d" % [cue, version])
	var menu := MENU.instantiate()
	root.add_child(menu)
	menu._options.pressed.emit()
	menu._settings.select_tab(1)
	var sliders := _sliders(menu._settings)
	_check(sliders.size() == 9, "shared menu contains eight controls and existing special battery gain")
	_poke_sliders(sliders)
	_check(_zeroed(sliders), "all category sliders apply zero and all nonzero sliders use their proper bus")
	_check(is_equal_approx(AudioServer.get_bus_volume_db(0), linear_to_db(.57)), "master slider applies to the actual mix")
	sliders[&"volume"].value = 0.0
	_check(AudioServer.is_bus_mute(0) and not MIX.audible(MIX.WEAPONS), "master zero silences all descendants")
	sliders[&"volume"].value = 0.57
	sliders[&"barrage"].value = 0.0
	_check(not MIX.audible(MIX.BARRAGE) and MIX.audible(MIX.WEAPONS), "battery zero preserves the rest of the weapons mix")
	var reset := _button_with_text(menu._settings, "Сбросить звук")
	reset.pressed.emit()
	_check(is_equal_approx(AsterSettings.volume, 1.0) and AsterSettings.audio_levels == MIX.DEFAULTS and is_equal_approx(AsterSettings.barrage_audio, AsterSettings.DEFAULT_BARRAGE_AUDIO), "reset sets and applies the audio defaults")
	_check(is_equal_approx(AsterSettings.barrage_shake, .66), "sound reset preserves display settings")
	menu.free()
	var game := OUTPOST.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	await _frames(8)
	var sound: AsterSound = game.sound
	var at: Vector3 = game.player.eye.global_position
	_check(sound.play(&"rifle_local") and sound.last_event[&"rifle_local"][2] == MIX.WEAPONS, "first person rifle has a local event")
	_check(sound.receive_event(72, 81, &"rifle_remote", at + Vector3.RIGHT * 8.0), "remote first occurrence is spatial")
	_check(not sound.receive_event(72, 81, &"rifle_remote", at + Vector3.RIGHT * 8.0), "network retries of one event deduplicate")
	_check(not sound.receive_event(72, 82, &"rifle_local", at), "remote packets cannot trigger a local rifle event")
	_check(not sound.emit_event(&"t2_fire", at + Vector3.BACK * 300.0), "inaudible events skip voice allocation")
	var start := int(sound.stats.played)
	for i in range(24):
		sound.emit_event(&"t3_fire", at + Vector3.LEFT * 2.0)
	_check(int(sound.stats.played) == start + 1 and sound.stats.limited > 0, "near-identical reports aggregate within the voice budget")
	sound.announce(&"supply")
	await _frames(4)
	_check(sound._command_current != null and sound._command_current.id == &"supply", "routine announcement reaches its audio player")
	sound.announce(&"gate")
	sound.announce(&"gate")
	await _frames(14)
	_check(sound._command_current != null and sound._command_current.id == &"gate" and sound._command_queue.is_empty(),
		"critical line preempts routine speech and duplicate warning is discarded")
	var motion_key := AsterSound.emitter_key(game.player, 5)
	sound.motion(&"drone_flight", motion_key, at + Vector3.LEFT * 3.0, 0.8, 1.0, Vector3.ZERO, 0.75)
	await _frames(13)
	_check(_has_emitter(sound, motion_key), "moving source is assigned a pooled positional loop")
	game.set_paused(true)
	await process_frame
	_check(not sound.play(&"rifle_local") and _loop_paused(sound, motion_key), "pause freezes the spatial loop and stops combat playback")
	_check(_sliders(game.hud._settings.sound).size() == 9, "pause uses the same sound controls")
	game.set_paused(false)
	sound.end_motion(motion_key)
	await _frames(28)
	_check(not _has_emitter(sound, motion_key), "ended motion fades and releases its pooled voice")
	var weak_session: WeakRef = weakref(sound)
	current_scene = null
	game.free()
	_check(weak_session.get_ref() == null, "leaving the scene frees its audio nodes and loops")
	menu = MENU.instantiate()
	root.add_child(menu)
	menu._options.pressed.emit()
	menu._settings.select_tab(1)
	sliders = _sliders(menu._settings)
	_poke_sliders(sliders)
	menu._settings._back.pressed.emit()
	menu.free()
	print("ASTER AUDIO ASSETS ", counts, " unique one shots from ", catalog.size(), " cues")
	_finish()

func _sliders(node: Node) -> Dictionary:
	if node.has_meta(&"audio_sliders"):
		return node.get_meta(&"audio_sliders")
	for child in node.get_children():
		var controls := _sliders(child)
		if not controls.is_empty():
			return controls
	return {}

func _button_with_text(node: Node, title: String) -> Button:
	for child in node.find_children("*", "Button", true, false):
		if child.text == title:
			return child
	return null

func _poke_sliders(sliders: Dictionary) -> void:
	sliders[&"volume"].value = 0.57
	sliders[&"barrage"].value = 0.31
	for index in TEST_LEVELS.size():
		sliders[MIX.KEYS[index]].value = TEST_LEVELS[index]

func _zeroed(sliders: Dictionary) -> bool:
	for index in TEST_LEVELS.size():
		var bus := AudioServer.get_bus_index(MIX.CATEGORIES[index])
		var value: float = sliders[MIX.KEYS[index]].value
		if not is_equal_approx(value, TEST_LEVELS[index]) or AudioServer.is_bus_mute(bus) != (value == 0.0):
			return false
		if value > 0.0 and not is_equal_approx(AudioServer.get_bus_volume_db(bus), linear_to_db(value)):
			return false
	return true

func _has_emitter(sound: AsterSound, key: int) -> bool:
	for voice in sound._loops:
		if voice.emitter == key:
			return true
	return false

func _loop_paused(sound: AsterSound, key: int) -> bool:
	for voice in sound._loops:
		if voice.emitter == key:
			return voice.world.stream_paused
	return false

func _frames(count: int) -> void:
	for index in count:
		await physics_frame

func _finish() -> void:
	print("ASTER AUDIO REGRESSION checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func _inventory() -> Dictionary:
	var rows := {}
	var catalog := CATALOG.build()
	for id in catalog:
		var cue: CATALOG.Cue = catalog[id]
		rows[id] = {"bus": str(cue.bus), "near":cue.clips, "mid":cue.middle, "far":cue.far,
			"distance_m":cue.radius, "loop":cue.looped, "variant_count":cue.clips.size(), "voice_limit":cue.limit}
	for id in CATALOG.ALERTS:
		rows["announcement/"+id] = {"bus": str(MIX.VOICE), "near":["voice_%s.wav" % id], "variant_count":1, "loop":false}
	for name in AsterAudioScore.CUES:
		rows["music/"+name] = {"bus":str(MIX.MUSIC), "near":["score_%s_01.ogg"%name,"score_%s_02.ogg"%name], "variant_count":2, "loop":false}
	for file in AsterSound.WEATHER:
		rows["weather/"+file.get_basename()] = {"bus":str(MIX.AMBIENCE), "near":[file], "variant_count":1, "loop":true}
	return rows
