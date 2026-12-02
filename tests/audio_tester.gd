extends SceneTree

const Menu := preload("res://scenes/main_menu.tscn")
const TESTER_SCENE := "res://scenes/audio_tester.tscn"
const Outpost := preload("res://scenes/outpost.tscn")
const Review = preload("res://scripts/audio_review_catalog.gd")
const Profile = preload("res://scripts/audio_review_profile.gd")
const Scenarios = preload("res://scripts/audio_review_scenarios.gd")
const Mix = preload("res://scripts/audio_mix.gd")

var lab: Node
var checks := 0
var failures := 0
var directory := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var option := args.find("--audio-review-profile")
	if option < 0 or option + 1 >= args.size():
		printerr("Pass --audio-review-profile with a dedicated working path.")
		quit(2)
		return
	directory = args[option + 1].get_base_dir()
	if "--persist-review" in args:
		var profile := Profile.new(Review.build(), args[option + 1])
		_expect(profile.load_profile() == OK, "profile opens in a new process")
		_expect(profile.status(&"t2_fire") == 2 and profile.comment(&"t2_fire") == "Проверить хвост\nДальний слой.", "status and multiline comment persist")
		_expect(is_equal_approx(profile.values(&"t2_fire").gain_db, -22.5), "saved gain survives process restart")
		_finish()
		return
	var menu := Menu.instantiate()
	root.add_child(menu)
	current_scene = menu
	var button: Button = menu._audio_tester
	_expect(button != null and button.is_visible_in_tree() and button.text == "Аудиотестер",
		"audio tester button is visible in the main menu")
	if button == null:
		_finish()
		return
	button.pressed.emit()
	await _frames(8)
	lab = current_scene
	var opened := lab != null and lab.scene_file_path == TESTER_SCENE
	_expect(opened, "pressing the main menu button opens the audio tester scene")
	if not opened:
		_finish()
		return
	if "--persist-simple" in args:
		_expect(not lab._advanced and lab.selected == &"t2_fire", "reopening the lab restores the last selected event into simple mode")
		_expect(lab.profile.status(&"t5_fire") == 1 and lab.profile.status(&"t2_fire") == 2, "statuses persist across reopening")
		_expect(lab.profile.comment(&"t2_fire") == "Общее замечание." and
			lab.profile.detail(&"t2_fire", 2, 2) == "Слишком тихо вдали.", "general and scoped comments persist across reopening")
	elif "--simple-review" in args:
		_simple_review()
	elif "--scenarios" in args:
		lab._set_mode(true)
		await _scenarios()
	elif "--visual" in args:
		await _visual()
	else:
		lab._set_mode(true)
		await _review()
		await _live()
	_finish()

func _simple_review() -> void:
	_expect(not lab._advanced and lab._simple.is_visible_in_tree() and not lab._technical_header.is_visible_in_tree()
		and not lab._technical_form.is_visible_in_tree() and not lab._viewport_view.is_visible_in_tree() and
		lab._viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "simple mode is default and technical scene rendering is disabled")
	_find("Выстрел «Жала»")
	_expect(lab._list.item_count == 1 and lab.selected == &"t2_fire" and
		not lab._list.get_item_tooltip(0).contains("t2_fire"), "simple search and tooltips expose Russian titles")
	_expect(lab._simple._description.text.contains("откат"), "a short description tells the listener what to expect")
	lab._simple.source.select(1)
	lab._simple.distance.select(2)
	lab._simple.variant.select(1)
	lab._simple.play.pressed.emit()
	var raw: AudioStreamPlayer = lab._raw_players[2]
	_expect(raw.playing and raw.stream.resource_path.ends_with("t2_far_02.wav"), "simple preset and variant select the exact source file")
	lab._simple.stop_requested.emit()
	_expect(not raw.playing, "stop interrupts the raw audition")
	lab._simple.variant.select(3)
	lab._play()
	var randomized: int = lab._active_variant
	lab._simple.replay_requested.emit()
	_expect(lab._active_variant == randomized, "repeat replays the last randomized variant")
	lab._simple.variant.select(1)
	lab._simple.source.select(0)
	for pair in [[0, 0], [1, 1], [2, 2]]:
		lab._simple.distance.select(pair[0])
		lab._play()
		var active := _world_voices()
		_expect(active.size() == 1 and active[0].band == pair[1], "the simple distance preset reaches the game mixer")
	lab._simple.source.select(1)
	lab._simple.distance.select(0)
	lab._simple.series.pressed.emit()
	var near: AudioStreamPlayer = lab._raw_players[0]
	for index in 3:
		_expect(lab._active_variant == index and near.stream.resource_path.ends_with("_%02d.wav" % (index + 1)), "ordered audition of variant %d" % (index + 1))
		lab._repeat_elapsed()
	_expect(not lab._playing and lab._sequence == -1, "ordered playback terminates with the last variant")
	lab._simple.repeat.button_pressed = true
	lab._simple.series.pressed.emit()
	for _index in 3:
		lab._repeat_elapsed()
	_expect(lab._playing and lab._active_variant == 0, "looped series starts over")
	_find("")
	lab._open_id(&"t5_fire")
	_expect(not near.playing and not lab._playing, "selecting another sound cancels the previous sequence")
	var next_index: int = lab._visible_index() + 1
	var next: StringName = lab._list.get_item_metadata(next_index)
	lab._go(1)
	_expect(lab.selected == next, "next selects the subsequent visible event")
	lab._go(-1)
	_expect(lab.selected == &"t5_fire", "previous goes back")
	lab._accept_next.pressed.emit()
	_expect(lab.profile.status(&"t5_fire") == 1 and lab.selected == next, "accept and next saves the verdict and advances")
	lab._open_id(&"t2_fire")
	lab._status_changed(2)
	lab._comment.text = "Общее замечание."
	lab._note_changed()
	lab._note_variant.select(2)
	lab._note_layer.select(3)
	lab._comment_scope_changed(3)
	lab._comment.text = "Слишком тихо вдали."
	lab._note_changed()
	_expect(lab.profile.comment(&"t2_fire") == "Общее замечание." and lab.profile.detail(&"t2_fire", 2, 2) == "Слишком тихо вдали.",
		"a scoped comment keeps the general comment")
	lab._status_filter.select(3)
	lab._refresh_list()
	_expect(lab._list.item_count == 1 and lab._list.get_item_text(0).begins_with("●") and lab.selected == &"t2_fire",
		"status filtering displays only reviewed matches")
	lab._go_pending()
	_expect(lab.selected != &"t2_fire" and lab.profile.status(lab.selected) == 0 and
		lab._list.get_item_text(lab._visible_index()).begins_with("○"), "next unchecked bypasses an incompatible filter")
	lab._status_filter.select(0)
	lab._refresh_list()
	lab._open_id(&"t2_fire")
	_expect(lab._progress_title.text.begins_with("Проверено 2") and lab._progress_counts.text.contains("Требуется настройка   1"), "progress counts verdicts")
	for index in range(1, lab._category.item_count):
		if lab._category.get_item_metadata(index) == &"ground":
			lab._category.select(index)
			lab._refresh_list()
			_expect(lab._category.get_item_text(index).ends_with("/%d" % lab._list.item_count), "category progress counts shared events once")
			lab._category.select(0)
			lab._refresh_list()
			lab._open_id(&"t2_fire")
			break
	lab._set_mode(true)
	_expect(lab._technical_header.is_visible_in_tree() and lab._technical_form.is_visible_in_tree() and lab._viewport_view.is_visible_in_tree()
		and lab.selected == &"t2_fire" and lab._status.selected == 2, "advanced mode keeps the technical tools, selection and verdict")
	lab._set_mode(false)
	lab._save_notes()
	var export_path := directory.path_join("simple-acceptance")
	_expect(lab.profile.export_report(export_path) == OK, "simple mode exports both formats")
	var json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(export_path + ".json"))
	var rows: Array = json.events.filter(func(row: Dictionary) -> bool: return row.id == "t2_fire")
	var remark: Dictionary = rows[0].remarks[0]
	_expect(remark.variant == 2 and remark.layer == "far" and remark.resources.size() == 1 and
		str(remark.resources[0]).ends_with("t2_far_02.wav"), "JSON identifies the exact reviewed variant and layer")
	var markdown := FileAccess.get_file_as_string(export_path + ".md")
	_expect(markdown.contains("вариант 2 · Вдали") and markdown.contains("Слишком тихо вдали."), "Markdown carries the scoped comment")

func _review() -> void:
	var catalog := Review.Catalog.build()
	var expected := catalog.size() + Review.Catalog.ALERTS.size() + Review.Catalog.WEATHER.size() + AsterAudioScore.CUES.size()
	_expect(lab.entries.size() == expected and lab._list.item_count == expected, "the full runtime registry is browsable")
	for id: StringName in lab.entries:
		var row: Review.Entry = lab.entries[id]
		_expect(not row.label in ["Звуковое событие", "Голосовое оповещение"] and Review.CATEGORIES.has(row.category),
			"localized event %s" % id)
		for file: String in row.files():
			var stream := Review.Catalog.load_sample(file)
			_expect(stream != null and stream.get_length() > 0.0, "playable sample %s" % file)
	_find("t2_fire")
	_expect(lab._list.item_count == 1 and lab.selected == &"t2_fire", "search matches event ID")
	lab._search.text = "Жала"
	lab._search.text_changed.emit("Жала")
	_expect(lab._list.item_count >= 2, "search matches Russian titles")
	_find("t2_fire")
	lab._variant.select(2)
	lab._layer.select(2)
	lab._play_mode.select(1)
	lab._play()
	_expect(lab._raw_players[1].playing and lab._raw_players[1].stream.resource_path.ends_with("t2_mid_02.wav"),
		"selecting a file plays the specified raw variant and layer")
	_find("t5_salvo")
	_expect(not lab._raw_players[1].playing, "changing selection stops the former source")
	_find("t2_fire")
	lab._play_mode.select(0)
	lab._variant.select(3)
	lab._layer.select(0)
	for pair in [[5.0, 0], [42.0, 1], [136.0, 2]]:
		lab._distance.value = pair[0]
		lab._play()
		var voices := _world_voices()
		_expect(voices.size() == 1 and voices[0].band == pair[1], "automatic band at %.0f metres" % pair[0])
		_expect(voices.size() == 1 and voices[0].world.stream.resource_path.ends_with("_03.wav"), "variant overrides reach the game mixer")
	lab._distance.value = 200.0
	lab._play()
	_expect(_world_voices().is_empty(), "maximum range culls playback")
	_find("t5_salvo")
	lab._layer.select(4)
	lab._play()
	_expect(_world_voices().size() == 3, "manual sum plays all three bands even for a two-voice default volley")
	_find("t2_fire")
	lab._variant.select(1)
	lab._distance.value = 5.0
	lab._space.select(0)
	lab._geometry_changed(0.0)
	lab._play()
	var voices := _world_voices()
	_expect(voices.size() == 1 and voices[0].world.bus == Mix.WEAPONS, "outdoor direct routing")
	lab._space.select(1)
	lab._geometry_changed(0.0)
	lab._play()
	voices = _world_voices()
	_expect(voices.size() == 1 and voices[0].world.bus == Mix.ROOMS[Mix.WEAPONS], "room reverb routing")
	lab._space.select(2)
	lab._geometry_changed(0.0)
	lab._play()
	voices = _world_voices()
	_expect(voices.size() == 1 and voices[0].world.bus == Mix.CANYON[Mix.WEAPONS], "canyon reverb routing")
	lab._cover.button_pressed = true
	await _frames(12)
	_expect(voices.size() == 1 and voices[0].occlusion > 0.3, "physics obstacle attenuates and filters the source")
	lab._cover.button_pressed = false
	var receiver: Vector3 = lab._range.camera.position
	lab._source_x.value = 3.0
	_expect(lab._range.source_position.x == 3.0 and lab._range.camera.position.distance_to(receiver) < 0.15,
		"moving the source preserves the listener position")
	lab._source_x.value = 0.0
	lab._distance.value = 5.0
	lab._spins.gain_db.value = -22.5
	lab._spins.spread.value = 0.0
	lab._spins.pitch.value = 1.24
	lab._spins.near_db.value = 2.0
	await _frames(14)
	voices = _world_voices()
	_expect(voices.size() == 1 and is_equal_approx(voices[0].world.pitch_scale, 1.24), "edited pitch applies during playback")
	_expect(voices.size() == 1 and absf(voices[0].gain_db - (-20.5)) <= 0.75, "edited gain and layer fader apply during playback")
	lab._save_selected()
	lab._spins.gain_db.value = -30.0
	lab._cancel_selected()
	_expect(is_equal_approx(lab._spins.gain_db.value, -22.5), "cancel returns to the saved parameters")
	lab._restore_selected()
	_expect(is_equal_approx(lab._spins.gain_db.value, catalog[&"t2_fire"].gain_db), "restore previews the defaults")
	lab._cancel_selected()
	lab._status.select(2)
	lab._status.item_selected.emit(2)
	lab._comment.text = "Проверить хвост\nДальний слой."
	lab._comment.text_changed.emit()
	lab._save_notes()
	lab._status_filter.select(3)
	lab._status_filter.item_selected.emit(3)
	_expect(lab._list.item_count == 1 and lab.selected == &"t2_fire", "acceptance filter uses the status")
	var stem := directory.path_join("acceptance-validation")
	_expect(lab.profile.export_report(stem) == OK and lab.profile.export_parameters(stem + "-parameters.json") == OK, "exports JSON and Markdown")
	var json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(stem + ".json"))
	var rows: Array = json.events.filter(func(row: Dictionary) -> bool: return row.id == "t2_fire")
	_expect(json.events.size() == expected and rows.size() == 1 and rows[0].status == Profile.STATUSES[2]
		and rows[0].original.gain_db != rows[0].modified.gain_db and str(rows[0].comment).contains("Дальний слой"), "report contains every event and its decisions")
	_expect(FileAccess.get_file_as_string(stem + ".md").contains("Проверить хвост"), "Markdown contains review notes")
	lab._status_filter.select(0)
	lab._status_filter.item_selected.emit(0)
	_find("announcement/gate")
	lab._play()
	_expect(lab._range.sound._command.playing, "announcements use the actual dispatcher player")
	_find("weather/storm_wind")
	lab._play()
	_expect(lab._range.sound._weather[3].playing and lab._range.sound._weather[3].bus == Mix.AMBIENCE, "weather uses the existing ambience track")
	_find("music/siege")
	lab._variant.select(2)
	lab._play()
	var score: AsterAudioScore = lab._range.sound.score
	_expect(score._deck[score._active].stream.resource_path.ends_with("score_siege_02.ogg"), "music uses the existing score deck")
	lab._loop.button_pressed = true
	lab._repeat_elapsed()
	_expect(lab._playing and not lab._repeat.is_stopped(), "loop schedules a new playback")
	lab._loop.button_pressed = false
	lab._repeat_elapsed()
	_expect(not lab._playing, "one-shot playback is not scheduled again")
	lab._stop()

func _live() -> void:
	lab.queue_free()
	await process_frame
	var game := Outpost.instantiate()
	game.review_session = true
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	await _frames(8)
	_expect(game.sound.diagnostics == null and game.audio_panel == null, "no live instrumentation before opening the panel")
	var key := InputEventKey.new()
	key.keycode = KEY_F10
	key.pressed = true
	game.hud._input(key)
	var panel: AsterAudioLivePanel = game.audio_panel
	_expect(panel != null and not paused, "F10 opens the overlay without pausing the siege")
	var game_audio: AsterSound = game.sound
	panel.model.solo = &"t5"
	panel._apply()
	var at: Vector3 = game.player.eye.global_position + Vector3(3.0, 1.0, 4.0)
	var hp: float = game.core.hp
	var combat: int = game.combat_points
	_expect(not game_audio.emit_event(&"t1_fire", at) and not game_audio.emit_event(&"bug_ground_call", at),
		"T-5 solo excludes weapons on the shared weapon bus and creatures")
	_expect(game_audio.emit_event(&"t5_fire", at), "T-5 solo retains T-5")
	_expect(game_audio.emit_event(&"servo_start", at, 1.0, 1.0, Vector3.ZERO, game.dreadnoughts[0]),
		"shared effect follows the real turret family")
	_expect(not game_audio.emit_event(&"servo_start", at, 1.0, 1.0, Vector3.ZERO, game.turrets[0]),
		"shared effect from another family stays suppressed")
	panel.refresh()
	_expect(panel.last_snapshot.discarded >= 3 and panel.last_snapshot.active.size() >= 1
		and panel.last_snapshot.meters.size() == AudioServer.bus_count, "live snapshot has sources, meters and rejection reasons")
	panel.model.muted_events[&"t5_fire"] = true
	panel._apply()
	_expect(not game_audio.emit_event(&"t5_fire", at), "event mute overrides solo")
	panel.model.solo = &""
	panel.model.muted_categories[&"ground"] = true
	panel._apply()
	_expect(not game_audio.emit_event(&"bug_ground_hurt", at) and game_audio.emit_event(&"bug_ram_hurt", at),
		"category mute isolates one creature family")
	_expect(game.core.hp == hp and game.combat_points == combat, "filters do not touch defense or economy")
	game.hud._input(key)
	_expect(game_audio.diagnostics == null and game.audio_panel == null, "closing drops instrumentation and temporary filters")
	_expect(game_audio.emit_event(&"bug_ground_hurt", at), "audio resumes after removing temporary diagnostics")
	var cue_changes := {"gain_db": -20.0, "near_distance": 7.0, "radius": 20.0, "attenuation": 0.0, "spread": 0.0,
		"pitch": 0.88, "priority": 11.0, "limit": 1, "interval": 0.5}
	game_audio.apply_review_overrides({&"t1_fire": cue_changes})
	_expect(game.toggle_audio_diagnostics(), "diagnostics can be reopened")
	panel = game.audio_panel
	var camera: Vector3 = game.player.eye.global_position
	var origin := camera + Vector3.RIGHT * 3.0
	_expect(game_audio.emit_event(&"t1_fire", origin), "an edited event reaches the actual game pool")
	var slots := game_audio._world.filter(func(voice: AsterSound.Voice) -> bool: return voice.id == &"t1_fire" and voice.until > 0.0)
	_expect(slots.size() == 1 and slots[0].cue.priority == 11.0 and slots[0].cue.near_distance == 7.0
		and is_equal_approx(slots[0].world.pitch_scale, 0.88) and absf(slots[0].world.volume_db + 20.0) < 0.75,
		"priority, minimum distance, pitch and attenuation are applied")
	_expect(not game_audio.emit_event(&"t1_fire", origin) and panel.model.reasons.has(&"interval"), "edited recurrence interval suppresses repeat")
	_expect(not game_audio.emit_event(&"t1_fire", camera + Vector3.RIGHT * 13.0) and panel.model.reasons.has(&"limit"),
		"edited limit rejects another emitter in the live pool")
	_expect(not game_audio.emit_event(&"t1_fire", camera + Vector3.RIGHT * 25.0) and panel.model.reasons.has(&"distance"),
		"edited maximum distance rejects distant play")
	game.close_audio_diagnostics()

func _scenarios() -> void:
	lab._tabs.current_tab = 1
	var scenarios: AsterAudioReviewScenarios = lab._scenario_runner
	for family in Review.TURRETS.size():
		await _case(Scenarios.Case.SHOT, family, 460, [StringName("t%d_fire" % (family + 1))])
		var before: Dictionary = scenarios.game.sound.event_counts
		_expect(int(before.get(StringName("t%d_fire" % (family + 1)), 0)) == 1, "single shot family %d" % (family + 1))
		await _case(Scenarios.Case.BURST, family, 620, [StringName("t%d_fire" % (family + 1))])
		var game_audio: AsterSound = scenarios.game.sound
		_expect(int(game_audio.event_counts.get(StringName("t%d_fire" % (family + 1)), 0)) > 1, "sustained fire family %d" % (family + 1))
	for family in Scenarios.BUGS.size():
		var stem: String = Review.Catalog.BUG_KINDS[Scenarios.BUGS[family]]
		var attack: StringName = {"ram": &"ram_hit", "catapult": &"rock_throw", "shooter": &"quill_shot",
			"kamikaze": &"kamikaze_blast", "transporter": &"carry_drop"}.get(stem, StringName("bug_%s_attack" % stem))
		await _case(Scenarios.Case.BUG, family, 1020, [StringName("bug_%s_call" % stem), attack])
		print("ASTER BUG SCENARIO ", stem, " ", JSON.stringify(scenarios.game.sound.event_counts))
	await _case(Scenarios.Case.RELOAD, 0, 1000, [&"turret_reload", &"turret_seat"])
	await _case(Scenarios.Case.AIM, 1, 420, [&"servo_start", &"servo_stop"])
	await _case(Scenarios.Case.MULTIPLE, 0, 540, [&"t1_fire", &"t3_fire"])
	await _case(Scenarios.Case.BATTERY, 0, 1300, [&"t5_salvo", &"t5_fire"])
	for gun: AsterDreadnought in scenarios.game.dreadnoughts:
		_expect(gun.shots_fired > 0, "the full battery includes each Dreadnought mount")
	await _case(Scenarios.Case.SWARM, 0, 350, [&"bug_step_sand"])
	await _case(Scenarios.Case.DRONES, 0, 840, [&"drone_depart", &"drone_load"])
	await _case(Scenarios.Case.ENGINEERS, 0, 1200, [&"structure_crack", &"engineer_flight", &"engineer_tool"])
	await _case(Scenarios.Case.WALL, 0, 540, [&"structure_crack", &"structure_break"])
	await _case(Scenarios.Case.GATE, 0, 560, [&"gate_start", &"gate_stop"])
	await _case(Scenarios.Case.STORM, 0, 420, [&"storm"])
	await _case(Scenarios.Case.ORBITAL, 0, 420, [&"orbital_pass", &"orbital_impact"])
	var siege := Scenarios.Case.SIEGE
	lab._scenario_picker.select(siege)
	lab._refresh_families(siege)
	lab._start_scenario()
	await _frames(6)
	var number: int = scenarios.game.assault.enemies.size()
	var guns: int = scenarios.game.turrets.size() + scenarios.game.dreadnoughts.size()
	_expect(number == 120 and guns == 27, "siege starts at 120 bugs / 27 installations")
	lab._toggle_scenario_diagnostics()
	await _frames(260)
	lab._diagnostics.refresh()
	var view: Dictionary = lab._diagnostics.last_snapshot
	_expect(view.active.size() > 0 and view.discarded > 0 and not view.reasons.is_empty(), "live diagnostics show sources and culling under siege")
	lab._diagnostics.model.solo = &"t5"
	lab._diagnostics._apply()
	_expect(view.meters.size() == AudioServer.bus_count, "bus meters are polled in mass siege")
	await _frames(140)
	lab._diagnostics.refresh()
	for row: Dictionary in lab._diagnostics.last_snapshot.active:
		_expect(row.category == &"t5", "only T-5 survives siege solo")
	print("ASTER AUDIO TESTER SIEGE start=%d guns=%d active=%d discarded=%d" % [number, guns, view.active.size(), view.discarded])
	lab._stop_scenario()
	_expect(scenarios.game == null and lab._range != null, "stopping discards the fixture and restores the lab")

func _case(kind: int, family: int, frames: int, ids: Array) -> void:
	lab._scenario_picker.select(kind)
	lab._refresh_families(kind)
	if lab._scenario_family.item_count > family:
		lab._scenario_family.select(family)
	lab._start_scenario()
	await _frames(frames)
	var events: Dictionary = lab._scenario_runner.game.sound.event_counts
	for id: StringName in ids:
		_expect(events.has(id), "%s %d produces %s in the real game" % [Scenarios.TITLES[kind], family, id])

func _visual() -> void:
	_visual_category()
	for dims in [Vector2i(1920, 1080), Vector2i(3440, 1440)]:
		root.content_scale_size = dims
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.size = dims
		await _process_frames(14)
		lab._set_mode(false)
		await _process_frames(3)
		lab._open_id(&"t2_fire")
		lab._simple.variant.select(1)
		lab._play()
		await RenderingServer.frame_post_draw
		_capture(dims, "audio-acceptance")
		lab._set_mode(true)
		lab._variant.select(2)
		lab._play()
		await _process_frames(10)
		await RenderingServer.frame_post_draw
		var range_image: Image = lab._viewport.get_texture().get_image()
		var center := range_image.get_size() / 2
		_expect(range_image.get_pixelv(center).get_luminance() > 0.02, "advanced viewport renders the acoustic range")
		_capture(dims, "audio-advanced")
	lab._set_mode(false)
	var capture := AudioEffectCapture.new()
	AudioServer.add_bus_effect(0, capture)
	lab._play()
	await create_timer(0.65).timeout
	var samples := capture.get_buffer(capture.get_frames_available())
	var reached_master := false
	for frame: Vector2 in samples:
		if absf(frame.x) > 0.0002 or absf(frame.y) > 0.0002:
			reached_master = true
			break
	_expect(reached_master, "simple mode produces Master audio with the 3D viewport hidden and rendering disabled")
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	lab._set_mode(true)
	lab._tabs.current_tab = 1
	lab._scenario_picker.select(Scenarios.Case.SIEGE)
	lab._refresh_families(Scenarios.Case.SIEGE)
	lab._start_scenario()
	await _frames(8)
	var scenarios: AsterAudioReviewScenarios = lab._scenario_runner
	var count: int = scenarios.game.assault.enemies.size()
	var guns: int = scenarios.game.turrets.size() + scenarios.game.dreadnoughts.size()
	lab._toggle_scenario_diagnostics()
	await _frames(210)
	var panel: AsterAudioLivePanel = lab._diagnostics
	panel.refresh()
	var view := panel.last_snapshot
	_expect(view.active.size() > 0 and view.discarded > 0, "rendered siege panel contains live audio data")
	await RenderingServer.frame_post_draw
	var shot := root.get_texture().get_image()
	var saved := shot.save_png(directory.path_join("audio-diagnostics-3440x1440.png"))
	_expect(count == 120 and guns == 27 and saved == OK, "rendered siege at 120 bugs / 27 installations")
	print("ASTER AUDIO TESTER RENDERED SIEGE count=%d guns=%d active=%d discarded=%d" % [count, guns, view.active.size(), view.discarded])
	lab._stop_scenario()

func _visual_category() -> void:
	for index in range(1, lab._category.item_count):
		if lab._category.get_item_metadata(index) == &"t2":
			lab._category.select(index)
			lab._refresh_list()
			return

func _capture(dims: Vector2i, label: String) -> void:
	var shot := root.get_texture().get_image()
	var path := directory.path_join("%s-%dx%d.png" % [label, dims.x, dims.y])
	_expect(shot != null and shot.get_size() == dims and shot.save_png(path) == OK, "%s screenshot at %s" % [label, dims])

func _find(text: String) -> void:
	lab._search.text = text
	lab._search.text_changed.emit(text)

func _world_voices() -> Array:
	var sound: AsterSound = lab._range.sound
	return sound._world.filter(func(slot: AsterSound.Voice) -> bool: return slot.until > sound._clock)

func _frames(count: int) -> void:
	for _index in count:
		await physics_frame

func _process_frames(count: int) -> void:
	for _index in count:
		await process_frame

func _expect(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		printerr("FAIL ", label)

func _finish() -> void:
	print("ASTER AUDIO TESTER checks=", checks, " failures=", failures)
	quit(int(failures != 0))
