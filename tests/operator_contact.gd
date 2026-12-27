extends "res://tests/arsenal_field.gd"
# Exercise the installed physical keys and the real player clock. A rendered
# pass can additionally record F1, F2 and F3 without driving animation phases.
const Weather = preload("res://scripts/operator_weather.gd")
const WipeSound = preload("res://scripts/visor_audio.gd")
const Controls = preload("res://scripts/controls.gd")

func _lens() -> void:
	var w := Weather.new()
	w.deposits = Vector3(.8,.33,.41)
	w.condensation = .8
	w.wipe_lens(.11)
	w.wipe_lens(0.)
	_check(w.stroke.image == null and w.deposits.x > .7, "cancel before touch")
	w.wipe_lens(.5)
	var trace: Image = w.stroke.image
	_check(trace.get_pixel(0,0).r > .7 and trace.get_pixel(84,0).r == 0., "only traversed column")
	w.wipe_lens(0.)
	_check(trace.get_pixel(31,0).g > .3 and trace.get_pixel(90,0).g == 0., "partial pass survives release")
	w.deposits.y = .77
	w.wipe_lens(.37)
	_check(trace.get_pixel(5,0).g > .7 and trace.get_pixel(40,0).g < .4, "new splash and second sweep")
	w.wipe_lens(.93)
	_check(trace.get_pixel(127,0).g > .7, "long frame covers through lift")
	w.wipe_lens(1.)
	_check(w.deposits.is_zero_approx() and w.residual.x > .5 and w.condensation == .8, "residue and internal moisture")
	_check(WipeSound.damp_glass(w), "fresh exterior streak is damp")
	w.stroke.time += w.stroke.FADE
	_check(not WipeSound.damp_glass(w), "inside moisture and old rim stains stay dry to the glove")
	w.reset_lens()
	w.soil(Vector3(0., .5, 0.))
	w.wipe_lens(.9)
	w.wipe_lens(0.)
	w.stroke.time += w.stroke.FADE
	_check(not WipeSound.damp_glass(w), "cancel after lift retains the dry swept area")
	w.reset_lens()
	w.soil(Vector3.ONE)
	w.wipe_lens(.5)
	w.soil(Vector3(.15,0.,0.))
	_check(w.stroke.overflow.x > .14, "saturated surface can be soiled again")
	w.wipe_lens(.88)
	w.soil(Vector3(0.,.21,0.))
	w.wipe_lens(1.)
	_check(w.stroke.image.get_pixel(4,0).g < -.20 and w.stroke.image.get_pixel(4,0).r < -.14, "late splash preserved")
	w.stroke.time += w.stroke.FADE
	_check(WipeSound.damp_glass(w), "late splash stays wet on the arc")
	w.reset_lens()
	w.wipe_lens(1.)
	_check(w.stroke.image.get_pixel(50,1).g == 0. and w.residual.is_zero_approx(), "no streak on clean lens")

func _physical(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _shot(label: String) -> void:
	if not output.is_empty():
		game.hud._update()
		_capture(label, false)

func _wipe_audio() -> void:
	var voice := player.wipe_audio
	_check(voice.bus == &"PlayerMovement" and voice.max_polyphony == 1, "single local gear voice")
	for clip: AudioStreamWAV in [WipeSound.CLOTH, WipeSound.DAMP]:
		_check(clip.format == AudioStreamWAV.FORMAT_16_BITS and clip.loop_mode == AudioStreamWAV.LOOP_DISABLED
			and not clip.stereo and clip.mix_rate == 48000 and is_equal_approx(clip.get_length(), AsterPlayer.Config.WIPE_TIME),
			"one complete mono PCM wipe " + clip.resource_path)
		if OS.has_feature("editor"):
			var raw := FileAccess.get_file_as_bytes(ProjectSettings.globalize_path(clip.resource_path))
			_check(raw.slice(44) == clip.data, "original samples " + clip.resource_path)
	var starts: int = voice.metrics.totals.get(&"started", 0)
	player.weather.reset_lens()
	player.weather.condensation = .8
	player.weather.soil(Vector3(.9, 0., .6))
	_physical(KEY_F, true)
	_physical(KEY_G, true)
	await _frames(3)
	_physical(KEY_F, false)
	_physical(KEY_G, false)
	_check(voice.playing and voice.stream == WipeSound.CLOTH, "dust, soot and inside condensation use cloth")
	player.weather.soil(Vector3(0., .48, 0.))
	for mode in [Mode.FOLLOW, Mode.FREE, Mode.FIRST]:
		player.view.select(mode)
		await _frames(2)
	_check(voice.metrics.totals.get(&"started", 0) == starts + 1 and voice.stream == WipeSound.CLOTH,
		"both keys, changing cameras and new droplets keep the same take")
	game.set_paused(true)
	for i in 5:
		await process_frame
	game.set_paused(false)
	_check(not voice.playing and player.weather.wipe == 0., "no leftover sound after pause")
	_physical(KEY_G, true)
	await _frames(4)
	_physical(KEY_G, false)
	_check(voice.playing and voice.stream == WipeSound.DAMP and voice.volume_db == WipeSound.LEVEL_DB,
		"next pass hears splash and restores gain")
	player.cancel_hand_action()
	await _frames(5)
	_check(not voice.playing, "hand cancellation fades out")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args or not "--settings-file" in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	Controls.install(Controls.DEFAULTS)
	_lens()
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		RenderingServer.render_loop_enabled = false
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	await _frames(8)
	await _ready_at(Kind.RIFLE, Mode.FIRST, TERRACE)
	for stance in ["standing","step","crouch","prone"]:
		player._set_stance(stance == "crouch",stance == "prone")
		player.eye.rotation.x = -1.42
		if stance == "crouch":
			_physical(KEY_CTRL,true)
		if stance == "step":
			_physical(KEY_W,true)
		await _frames(54 if stance == "prone" else 26)
		_check(player.crouching == (stance == "crouch") and player.prone == (stance == "prone"), "actual "+stance)
		_shot("down-"+stance)
		_physical(KEY_CTRL,false)
		_physical(KEY_W,false)
		await _frames(6)
	await _ready_at(Kind.RIFLE, Mode.FIRST, TERRACE)
	_physical(KEY_W, true)
	_physical(KEY_SHIFT, true)
	await _frames(108)
	_shot("sprint")
	_physical(KEY_W, false)
	_physical(KEY_SHIFT, false)
	await _frames(3)
	_check(player.weather.condensation > 0., "sprinting starts condensation")
	var humid: float = player.weather.condensation
	player.weather.deposits = Vector3(.93,.68,.44)
	_shot("before")
	_physical(KEY_G, true)
	await _frames(4)
	_physical(KEY_G, false)
	await _frames(22)
	_check(player.weather.wipe > .3 and player.weather.wipe < .7, "G starts wipe")
	_shot("sweep")
	Input.action_press("aim")
	await _frames(3)
	Input.action_release("aim")
	_check(player.weather.wipe == 0. and player.weather.deposits.x > .9, "aim interrupts")
	await _frames(12)
	_check(not player.wipe_audio.playing and player.wipe_audio.metrics.cues.get(&"damp", 0) == 1, "G starts once, aim cuts audio")
	_shot("partial")
	_physical(KEY_F, true)
	await _frames(3)
	_physical(KEY_F, false)
	await _frames(45)
	_shot("streak")
	await _frames(12)
	_check(player.weather.deposits.is_zero_approx() and player.weather.residual.length() > 0., "F finishes")
	await _frames(102)
	_check(not player.wipe_audio.playing and player.wipe_audio.metrics.cues.get(&"damp", 0) == 2, "F completes one wet wipe")
	_shot("settled")
	print("LENS breath=", humid, " later=", player.weather.condensation)
	for mode in [Mode.FIRST, Mode.FOLLOW, Mode.FREE]:
		await _ready_at(Kind.RIFLE, mode, TERRACE)
		var total: int = player.magazine + player.reserve
		_physical(KEY_J, true)
		await _frames(34)
		_check(player.gesture_progress > .3 and player.gesture_progress < .65, "J pose %d" % mode)
		_shot("J-%d" % mode)
		await _frames(51)
		_check(player.gesture_progress == 0. and player.magazine+player.reserve == total, "held J once")
		_physical(KEY_J, false)
		await _frames(3)
		if mode != Mode.FIRST:
			_physical(KEY_F, true)
			await _frames(25)
			_shot("wipe-%d" % mode)
			_physical(KEY_F,false)
			await _frames(34)
	await _ready_at(Kind.RIFLE, Mode.FIRST, TERRACE)
	_physical(KEY_J, true)
	await _frames(26)
	_physical(KEY_J, false)
	game.set_paused(true)
	_check(player.gesture_progress == 0., "pause cancels gesture before clock stops")
	game.set_paused(false)
	await _frames(3)
	_physical(KEY_J,true)
	await _frames(24)
	_physical(KEY_J,false)
	var count: int = player.magazine
	Input.action_press("fire")
	await _frames(2)
	_check(player.gesture_progress == 0. and player.trigger_pull == 1. and player.magazine == count-1, "fire preempts pose")
	Input.action_release("fire")
	await _frames(7)
	_check(player.trigger_pull == 0., "finger returns")
	for id in [Kind.RIFLE,Kind.LMG,Kind.SNIPER,Kind.SHOTGUN,Kind.LAUNCHER]:
		await _ready_at(id, Mode.FIRST, TERRACE)
		var pad := player.trigger_pad()
		if pad == null:
			_check(false,"missing trigger %d" % id)
			continue
		var trigger := pad.get_parent_node_3d()
		var rest := trigger.basis
		count = player.magazine
		player.fire_rifle()
		player.view.tick(0.)
		_check(player.magazine == count-1 and not trigger.basis.is_equal_approx(rest), "pull %d" % id)
		player.view.select(Mode.FOLLOW)
		_check(player.magazine == count-1 and player.trigger_pull == 1., "view change cannot refire")
		await _frames(9)
		_check(trigger.basis.is_equal_approx(rest), "release %d" % id)
	player.reload_left = 0.
	player.magazine = 0
	player.reserve = 0
	player._shot_timer = 0.
	player.fire_rifle()
	_check(player.trigger_pull == 1. and player.magazine == 0 and player.reserve == 0, "dry trigger, no consumption")
	await _frames(9)
	_check(player.trigger_pull == 0., "dry release")
	await _ready_at(Kind.RIFLE, Mode.FIRST, TERRACE)
	await _wipe_audio()
	current_scene = null
	game.free()
	# Leave the audio driver time to release voices even with --fixed-fps.
	for i in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER CONTACT checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))
