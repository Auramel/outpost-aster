extends SceneTree

const Weather := preload("res://scripts/surface_exposure.gd")
const MatchScene := preload("res://scripts/game.gd")
var failures := 0

func _initialize() -> void:
	RenderingServer.render_loop_enabled = false
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ", label)
		failures += 1

func _run() -> void:
	var game := MatchScene.new()
	game.balance = preload("res://scenes/balance.tres").duplicate()
	root.add_child(game)
	current_scene = game
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var weather := game.exposure
	var player := game.player
	var start := Vector3(0., 92., 0.)
	var fixture := Node3D.new()
	root.add_child(fixture)
	AsterArt.collider(fixture, Vector3(4., .1, 4.), start + Vector3.UP * 4., AsterArt.SOLID)
	AsterArt.collider(fixture, Vector3(.3, 5., 5.), start + Vector3.BACK * 10. + Vector3.LEFT, AsterArt.SOLID)
	await physics_frame
	await physics_frame
	var world := game.get_world_3d()
	var lee := Weather.exposure(world, start + Vector3.BACK * 10.)
	_check(Weather.exposure(world, start) == 0., "roof blocks vertical probe")
	_check(lee > 0. and lee < .5, "upwind wall cuts deposition")
	var clear := start + Vector3.RIGHT * 10.
	_check(Weather.exposure(world, clear) == 1., "open sampling")
	player.global_position = clear
	player.set_tool(1, true)
	game.daylight.storm_strength = 1.
	game.dust.history.deposited = .56
	var before := player.global_transform
	for i in 200:
		weather.tick(game, .025)
	_check(weather.base.applied and weather.base.parts.size() > 5, "sand on fortress panels")
	_check(weather.armor.level > .1 and weather.armor.applied, "exposed operator")
	_check(weather.weapons.has(0) and weather.weapons[0].parts.size() > 0 and weather.weapons[0].applied, "rifle finish")
	_check(weather.machines.has(game.engineering.robots[0].get_instance_id()), "engineer tracked")
	_check(before == player.global_transform, "visual effects do not move player")
	var amount := weather.armor.level
	player.global_position = start
	for i in 4:
		weather.tick(game, .2)
	_check(is_equal_approx(weather.armor.level, amount), "shelter preserves existing deposits")
	game.daylight.storm_strength = 0.
	player.global_position = clear
	weather.tick(game, .25)
	_check(is_equal_approx(weather.armor.level, amount), "survives calm")
	game.dust.history.gust = 1.
	weather.tick(game, .25)
	_check(weather.armor.level > 0. and weather.armor.level < amount, "partial removal during squall")
	_check(game.effects.squall.dot(AsterBattleDust.STORM_WIND) > 0., "leeward smoke and fire")
	_check(Weather.vibration(1., 0., 1., 0.) == 0. and Weather.vibration(1., 1., 1., 1.) == 0., "motion disabled or aimed")
	_check(Weather.vibration(1., 1., 1., 0.) <= .009, "motion bounded")
	for name_ in ["CommandRoofScreen", "ClinicRoofScreen"]:
		var line := game.get_node_or_null("RedCanyonFortress/" + name_ + "/ServiceLine") as MeshInstance3D
		_check(line != null and line.mesh != null and line.get_child_count() == 0, "render-only cables " + name_)
	print("Surface exposure failures ", failures)
	fixture.queue_free()
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
