extends "res://tests/soldier.gd"
# --headless --fixed-fps 60 --script tests/operator_storm.gd -- --automated --settings-file FILE


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var profile := args.find("--settings-file") + 1
	if not "--automated" in args or profile <= 0 or profile >= args.size():
		quit(2)
		return
	AsterSettings.config_path = args[profile]
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player = game.player
	AsterArt.collider(game, Vector3(16., .4, 16.), Vector3(0, 79.8, 0), AsterArt.SOLID)
	AsterArt.collider(game, Vector3(3., .2, 3.), START + Vector3(4., 3., 0.), AsterArt.SOLID)
	player.respawn(START, true)
	await _frames(10)
	_check(player.hp == 100. and player.max_hp == 100., "full health in clear weather")
	game.daylight._storm_duration = 55.
	game.daylight._storm_left = 55.
	game.daylight.storm_strength = 0.
	await _frames(1)
	_check(player.hp < 100. and player.hp > 99.9 and player.damage_flash == 0., "first tick before visible sand")
	_check(player.weather.label == "БУРЯ · −25 ОЗ/МИН", "readable minute rate")
	var before := player.hp
	game.set_paused(true)
	for i in 5:
		await process_frame
	_check(game.paused and player.hp == before, "paused")
	game.set_paused(false)
	game.daylight.storm_strength = 1.
	player.set_remote(true)
	# We resumed in process_frame. Compare two physics_frame boundaries
	# so that all 30 physics steps have actually run.
	await physics_frame
	before = player.hp
	await _frames(30)
	_check(is_equal_approx(before - player.hp, Config.STORM_DPS * .5), "remote operator exposed")
	player.set_remote(false)
	player.global_position = START + Vector3.RIGHT * 4.
	await _frames(20)
	_check(player.weather.sheltered and "УКРЫТИЕ" in player.weather.label, "enter cover")
	before = player.hp
	await _frames(60)
	_check(player.hp == before, "no damage under roof")
	player.global_position = START
	await _frames(20)
	_check(not player.weather.sheltered and player.hp < before, "damage resumes after cover")
	before = player.hp
	game.daylight._storm_left = 0.
	await _frames(3)
	_check(player.hp == before and player.weather.label.is_empty(), "end of storm")
	player.damage(5., INF)
	_check(player.damage_flash > 0. and is_equal_approx(player.hp, before - 5.), "impact feedback preserved")

	# Advance the live weather component directly, leaving the level clock frozen.
	# Durations here are cumulative outdoor exposure across weather events.
	player.set_physics_process(false)
	for hz: int in [30, 60, 120]:
		_lifetime(hz)
		await _frames(2)
	current_scene = null
	game.free()
	# Give the audio thread time to release the ambient loop.
	for i in 8:
		await process_frame
		OS.delay_msec(15)
	print("ASTER STORM checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))


func _lifetime(hz: int) -> void:
	player.respawn(START, true)
	_check(player.hp == 100. and player.weather.label.is_empty(), "reset %d Hz" % hz)
	var dt := 1. / hz
	for second in 240:
		for frame in hz:
			if second == 239 and frame == hz - 1:
				_check(player.alive and ceili(player.hp) == 1, "last living frame %d Hz" % hz)
			player.weather.tick(player, dt, true)
		if (second + 1) % 60 == 0:
			var expected := 100. - (second + 1) * 25. / 60.
			_check(player.hp == expected, "%d Hz, %d s, %f HP" % [hz, second + 1, player.hp])
		if (second + 1) % 37 == 0:
			# Fractional damage must survive breaks between storms.
			player.weather.tick(player, dt, false)
	_check(not player.alive and game.respawn_left > 0. and player.damage_flash == 0., "death after 240 s at %d Hz" % hz)
