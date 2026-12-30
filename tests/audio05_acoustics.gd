extends SceneTree
# Run with Godot --headless --fixed-fps 60 --script tests/audio05_acoustics.gd -- --automated
const GAME := preload("res://scenes/outpost.tscn")
const DEPOT := Vector3(1.56, 8.55, -9.)
const DOOR := DEPOT + Vector3.BACK * 4.5
const WALL := DEPOT + Vector3.RIGHT * 4.5
const DECK := Vector3(31., 8.6, -3.)
const OPEN := Vector3(0., 2.4, 50.)
const WINDOW := Vector3(10., 17.7, 7.)
const TEST_HEIGHT := Vector3(0., 90., 32.)
var game: Node
var sound: AsterAcoustics
var eye: Camera3D
var checked := 0
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checked += 1
	if not ok:
		failed += 1
		printerr("FAIL ", label)
	else:
		print("PASS ", label)

func _wait(steps: int = 1) -> void:
	for step in steps:
		await physics_frame

func _run() -> void:
	if not "--automated" in OS.get_cmdline_user_args():
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-acoustics-%d.cfg" % OS.get_process_id())
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	# Hold the actual map still. Its Jolt shapes, moving panels and audio scheduler stay live.
	# PROCESS_MODE_DISABLED would also remove the static wall and gate colliders.
	for node: Node in [game, game.player, game.assault, game.machine_audio, game.bug_movement_audio]:
		node.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	eye = game.player.eye
	eye.make_current()
	sound = game.acoustics
	sound.process_mode = Node.PROCESS_MODE_ALWAYS
	await _wait(3)
	_check(game.bug_movement_audio.acoustics == sound and game.machine_audio.acoustics == sound,
		"machine and bug pools share the match scheduler")
	await _environment()
	for gate in game.entry_gates:
		await _gate(gate)
	await _geometry()
	await _voices()
	print("AUDIO05 ACOUSTICS ", checked, " checks failed=", failed, " ", JSON.stringify(sound.stats()))
	current_scene = null
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(15)
	quit(int(failed > 0))

func _environment() -> void:
	# The ninth T-3 now occupies the old open roof sample.
	var roof := Vector3(16.64, 21., 7.)
	var overhead := AsterArt.ray(game.get_world_3d(), roof, roof + Vector3.UP * sound.PROBE_HEIGHT, AsterArt.SOLID)
	_check(not overhead.is_empty() and overhead.collider.global_position.is_equal_approx(game.get_node("DRAGONFLY_09").global_position),
		"roof probe below T-3/09")
	for sample in [[OPEN, &"canyon"], [DEPOT, &"hall"], [DECK, &"deck"],
			[WINDOW, &"hall"], [roof, &"deck"], [roof + Vector3.LEFT * 4., &"canyon"],
			[AsterCommandLift.LANDING + Vector3.UP * 1.5, &"deck"]]:
		eye.global_position = sample[0]
		await _wait(14)
		var room := sound.zone(eye.global_position, eye)
		_check(room == sample[1], "emitter at %s has %s, expected %s" % [sample[0], room, sample[1]])
	eye.global_position = DEPOT
	await _wait(15)
	_check(sound.zone(OPEN, game.turrets[0]) == &"canyon" and sound.zone(DECK, null) == &"deck"
		and sound.zone(DEPOT, eye) == &"hall",
		"outdoor shot keeps the canyon response for a listener in the depot")
	eye.global_position = Vector3(1.56, 8.55, -6.93)
	await _wait(15)
	var first := sound.zone(eye.global_position, eye)
	for i in 6:
		eye.global_position.z = -6.78 if i % 2 == 0 else -6.93
		await _wait(7)
		_check(sound.zone(eye.global_position, eye) == first, "doorway hysteresis " + str(i))
	eye.global_position.z = -6.40
	await _wait(20)
	_check(sound.zone(eye.global_position, eye) == &"deck", "moving out under the depot awning changes the response")

func _gate(gate: AsterStructure) -> void:
	var middle := gate.global_position + Vector3(.35, 1.4, 0)
	var side := gate.global_position + Vector3(gate._gate_leaf_width * .71, 1.4, 0)
	var owner := Node3D.new()
	root.add_child(owner)
	eye.global_position = middle + Vector3.FORWARD
	await _wait()
	_check(sound.prime(middle + Vector3.BACK, owner) > .9, gate.name + " closed")
	_check(gate.toggle_gate(), gate.name + " starts opening")
	gate.tick(AsterStructure.GATE_TRAVEL_TIME * .5)
	await _wait(18)
	_check(not gate.gate_open and sound.prime(middle + Vector3.BACK, owner) == 0., gate.name + " centre opens before flag")
	eye.global_position = side + Vector3.FORWARD
	_check(sound.prime(side + Vector3.BACK) > .5, gate.name + " half-open leaf still blocks off-centre path")
	gate.tick(AsterStructure.GATE_TRAVEL_TIME)
	await _wait(18)
	_check(gate.gate_open and sound.prime(side + Vector3.BACK) == 0., gate.name + " fully open")
	_check(gate.toggle_gate(), gate.name + " starts closing")
	gate.tick(AsterStructure.GATE_TRAVEL_TIME)
	await _wait(18)
	_check(sound.prime(side + Vector3.BACK) > .5, gate.name + " closed again")
	gate.damage(100000., INF)
	await _wait(18)
	_check(not gate.gate_open and sound.prime(side + Vector3.BACK) == 0., gate.name + " destroyed")
	owner.free()

func _geometry() -> void:
	eye.global_position = DEPOT
	await _wait()
	_check(sound.prime(DOOR) == 0., "open warehouse portal")
	_check(sound.prime(WALL) == 1., "solid warehouse wall, same distance")
	eye.global_position = WINDOW
	await _wait()
	var pane := sound.prime(WINDOW + Vector3.LEFT * 4.5)
	_check(is_equal_approx(pane, .74), "command window is one glazed barrier, got " + str(pane))
	_check(sound.prime(WINDOW + Vector3.RIGHT * 4.5) == 0., "open command hall")
	eye.global_position = Vector3(16.75, 17.67, -3.)
	_check(sound.prime(Vector3(16.75, 17.67, 1.)) == 0., "free passage from the lift")
	eye.global_position = DECK
	await _wait()
	_check(sound.prime(DECK + Vector3.UP * 10.) > .9, "solid flight deck")
	eye.global_position = OPEN
	_check(sound.prime(OPEN + Vector3.UP * 10.) == 0., "same elevation difference outdoors")
	var rig := Node3D.new()
	root.add_child(rig)
	AsterArt.collider(rig, Vector3(.05, 2., .05), TEST_HEIGHT, AsterArt.SOLID)
	AsterArt.collider(rig, Vector3(4., 2., .1), TEST_HEIGHT + Vector3.BACK,
		AsterArt.ACCESS | AsterArt.TARGET | AsterArt.OPERATOR_BARRIER)
	var own := Node3D.new()
	rig.add_child(own)
	AsterArt.collider(own, Vector3(1., 2., .2), TEST_HEIGHT + Vector3.BACK * 1.6, AsterArt.SOLID, own)
	eye.global_position = TEST_HEIGHT + Vector3.FORWARD * 2.
	await _wait(2)
	_check(sound.prime(TEST_HEIGHT + Vector3.BACK * 2., own) == 0., "ignore a thin post, service layers and owner")
	var lip := TEST_HEIGHT + Vector3.RIGHT * 10.
	AsterArt.collider(rig, Vector3(4., .35, 4.), lip + Vector3.RIGHT * 2., AsterArt.SOLID)
	await _wait(2)
	for x: float in [-.5, .05, .5]:
		eye.global_position = lip + Vector3(x, 2., 0.)
		var expected := 0. if x < 0. else .58 if x < .1 else 1.
		_check(is_equal_approx(sound.prime(eye.global_position + Vector3.DOWN * 4.), expected),
			"free edge / partial edge / solid slab, x=" + str(x))
	rig.free()

func _loop(at: Vector3, owner: Node3D) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	root.add_child(voice)
	voice.global_position = at
	voice.bus = &"Machines"
	voice.stream = AsterAudio03Bank.DRONE[&"flight_loop"][0]
	voice.unit_size = 12.
	voice.max_distance = 42.
	sound.bind_voice(voice, owner, -18.)
	voice.play()
	return voice

func _voices() -> void:
	eye.global_position = DEPOT
	await _wait(2)
	var owner := Node3D.new()
	root.add_child(owner)
	var a := _loop(WALL, owner)
	var checks: int = sound.stats().checks
	var b := _loop(WALL, owner)
	_check(sound.stats().checks == checks, "simultaneous layers share a path")
	var clear := _loop(DOOR, null)
	_check(a.volume_db == -24. and b.volume_db == -24. and a.attenuation_filter_db < -10.
		and clear.volume_db == -18. and clear.attenuation_filter_db == 0., "two independent sources on one bus")
	sound.set_level(a, -26.)
	_check(a.volume_db == -32. and a.max_db == -32. and b.volume_db == -24., "tail envelope and attenuation coexist")
	b.stop()
	b.free()
	eye.rotation.y += PI
	await _wait(3)
	_check(a.volume_db == -32. and clear.volume_db == -18., "camera rotation does not alter occlusion")
	a.global_position = DOOR
	var intermediate := false
	for i in 20:
		await _wait()
		if a.volume_db > -32. and a.volume_db < -26.:
			intermediate = true
	_check(intermediate and is_equal_approx(a.volume_db, -26.) and a.attenuation_filter_db == 0.,
		"moving source fades toward open without restarting")
	a.global_position = WALL
	await _wait(20)
	_check(a.volume_db == -32., "same loop becomes muffled again")
	sound.enabled = false
	_check(a.volume_db == -26. and a.attenuation_filter_db == 0., "bypass restores the envelope immediately")
	sound.enabled = true
	await _wait(2)
	_check(a.volume_db == -32., "re-enabling checks a live loop")
	a.stop()
	a.global_position = DOOR
	sound.bind_voice(a, null, -14.)
	a.play()
	_check(a.volume_db == -14. and a.attenuation_filter_db == 0., "reused player does not inherit the low-pass")
	a.pitch_scale = .72
	a.stop()
	clear.stop()
	await _wait(2)
	_check(a.pitch_scale == 1. and sound.stats().active == 0, "inactive players reset and leave the scheduler")
	a.free()
	clear.free()
	owner.free()
	var voices: Array[AudioStreamPlayer3D] = []
	for i in 36:
		voices.append(_loop(WALL + Vector3.BACK * (.01 * i), null))
	await _wait(16)
	var budget_ok := true
	for voice in voices:
		budget_ok = budget_ok and voice.volume_db == -24. and voice.playing
		voice.free()
	_check(budget_ok and sound.stats().peak_rays <= AsterAcoustics.RAY_BUDGET and sound.stats().budget_skips > 0,
		"burst overflow defers probes, never the source attacks")
	await _wait(2)
