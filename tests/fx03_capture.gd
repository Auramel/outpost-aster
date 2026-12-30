extends SceneTree
## Run this same script against both revisions. Only the requested views are
## drawn. The staged targets and forced draws are unsuitable for FPS estimates.
## --fixed-fps 60 --script tests/fx03_capture.gd -- --automated
##   --capture-dir /absolute/path [--wide] [--only 01,05,08]

const GAME := preload("res://scenes/outpost.tscn")
const STEP := 1.0 / 60.0
var game: Node
var player: AsterPlayer
var launcher: AsterTurret
var cannon: AsterDreadnought
var size: Vector2i
var dest := ""
var only := PackedStringArray()
var failed := false
var saved := 0

func _initialize() -> void:
	RenderingServer.render_loop_enabled = false
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var output := args.find("--capture-dir")
	if output >= 0 and output + 1 < args.size():
		dest = args[output + 1]
	if "--only" in args:
		only = args[args.find("--only") + 1].split(",", false)
	if not dest.is_empty() and DirAccess.make_dir_recursive_absolute(dest) != OK:
		printerr("Cannot create ", dest)
		quit(1)
		return
	size = Vector2i(3440, 1440) if "--wide" in args else Vector2i(1920, 1080)
	root.content_scale_size = size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	AsterSettings.graphics_overrides = AsterGraphics.valid_overrides({&"scale": 100})
	seed(723)
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([6, 2, 1, 4])
	root.add_child(game)
	current_scene = game
	player = game.player
	# Keep the collision world live. Step the selected turret and its FX
	# ourselves, including the first few milliseconds of a projectile's path.
	for node: Node in [game, player, game.assault, game.effects]:
		node.set_physics_process(false)
	for node: Node in [game.ballistics, game.effects, game.dust, game.bug_fx]:
		node.set_process(false)
	game.dust._rng.seed = 723
	for site: AsterTurretSite in game.turret_sites:
		if site.type == AsterTurretTuning.Type.DREADNOUGHT:
			site.begin()
			site.repair(game.balance.construction_work[site.type])
	launcher = game.get_node("BULBA_04").turret
	cannon = game.dreadnoughts[0]
	for i in 24:
		var point := Vector3((i % 8) * 2.8 - 7, 0, 44 + (i / 8) * 3)
		point.y = AsterTerrain.surface_height(point.x, point.z) + .06
		_stationary(point, AsterBug.Kind.TANK if i % 5 == 0 else AsterBug.Kind.GROUND)
	await physics_frame
	await physics_frame
	seed(723)
	_weather(75)
	print("T4 ", launcher.global_position, " T5 ", cannon.global_position, " other ", game.dreadnoughts[1].global_position)
	launcher._head.rotation.y = PI
	launcher._set_elevation(deg_to_rad(52))
	launcher._salvo_aim = Vector3(launcher.position.x, 0, 24)
	var pod := launcher._visual_carriage
	_close(pod, Vector3(3.1, .52, -2.44), Vector3(0, .03, -.75), 33)
	_launch()
	_advance(.042)
	await _snap("01-t4-launch")
	_advance(.24)
	_upgrade(launcher.tuning)
	_close(pod, Vector3(-2.16, .43, -1.65), Vector3(-.5, -.11, -.96), 33)
	_launch()
	_advance(.026)
	await _snap("02-t4-cluster")
	_weather(384)
	_advance(.26)
	_close(pod, Vector3(.1, .14, -3.46), Vector3(0, .08, 0), 30)
	_launch()
	_advance(.106)
	await _snap("03-t4-rims")
	_weather(75, .88)
	_advance(.19)
	_operator(launcher.global_position + Vector3(1.7, AsterPlayer.STAND_EYE, -.62),
		pod.to_global(Vector3(0, .1, -1.04)))
	_launch()
	_advance(.051)
	await _snap("04-t4-storm")
	_weather(75)
	_advance(.24)
	_operator(launcher.global_position + Vector3(-7.3, AsterPlayer.STAND_EYE, 3.8),
		pod.to_global(Vector3(.38, .32, -1.54)), 4)
	_launch()
	_advance(.063)
	await _snap("05-t4-optics")
	_advance(3.2)
	_weather(384)
	var barrels := cannon._barrels
	for side in 2:
		_aim(cannon)
		_close(barrels, Vector3(-2.36, 2.8, -11.4), Vector3(0, -.10, -3.9), 34)
		_fire(cannon)
		_advance(.036)
		await _snap("06-t5-left" if side == 0 else "07-t5-right")
		_advance(.39)
		if side == 1:
			await _snap("08-t5-recoil")
		_rest()
	_weather(75)
	_upgrade(cannon.tuning)
	_aim(cannon)
	_close(barrels, Vector3(-4.75, .24, -7.08), Vector3(-.74, -.12, -6.48), 32)
	_fire(cannon)
	_advance(.020)
	await _snap("09-t5-he")
	_rest()
	_aim(cannon)
	_operator(game.dreadnoughts[1].global_position + Vector3(-2.8, AsterPlayer.STAND_EYE, 2.74),
		barrels.to_global(Vector3(.2, 0, -4.3)), 4)
	_fire(cannon)
	_advance(.047)
	await _snap("10-t5-optics")
	_rest()
	_weather(384)
	_aim(cannon)
	_operator(cannon.global_position + Vector3(2.76, AsterPlayer.STAND_EYE, 2.35),
		barrels.to_global(Vector3(-.1, 0, -5.7)))
	_fire(cannon)
	_advance(.056)
	await _snap("11-t5-roof")
	_rest()
	_weather(75)
	_aim(cannon)
	var other: AsterDreadnought = game.dreadnoughts[1]
	_aim(other)
	_operator(cannon.global_position.lerp(other.global_position, .5) + Vector3(0, 2.67, -1.08),
		Vector3(15, 11, 48))
	_launch()
	_fire(cannon)
	_fire(other)
	_advance(.034)
	await _snap("12-crossfire")
	_advance(.33)
	await _snap("13-crossfire-clear")
	_operator(cannon.global_position + Vector3(2.8, AsterPlayer.STAND_EYE, 3.75), Vector3(6, .9, 47), 4)
	_advance(.036)
	await _snap("14-field")
	if not dest.is_empty() and (saved == 0 or not only.is_empty() and saved != only.size()):
		_fail("capture count")
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("FX03 CAPTURE saved=", saved, " failed=", failed)
	quit(int(failed))

func _stationary(point: Vector3, kind: AsterBug.Kind) -> AsterBug:
	var bug: AsterBug = game.assault.spawn_enemy(point, kind)
	bug.set_physics_process(false)
	bug.max_hp = 100000
	bug.hp = bug.max_hp
	for organ in bug._organs:
		organ.max_hp = bug.max_hp
		organ.hp = organ.max_hp
	return bug

func _weather(clock: float, storm := 0.0) -> void:
	game.daylight.storm_strength = storm
	game.daylight.set_clock(clock, true)

func _upgrade(tuning: AsterTurretTuning) -> void:
	for path in tuning.path_count():
		for rank in tuning.level_cap(path):
			if not tuning.apply_upgrade(path):
				_fail("upgrade")

func _close(pivot: Node3D, at: Vector3, focus: Vector3, fov: float) -> void:
	game.hud.hide()
	player._weapon_slot.hide()
	player.set_tool(1)
	player.clear_aim()
	player.eye.fov = fov
	player.eye.look_at_from_position(pivot.to_global(at), pivot.to_global(focus))

func _operator(at: Vector3, focus: Vector3, zoom := 1) -> void:
	game.hud.show()
	player._weapon_slot.show()
	player.set_tool(AsterPlayer.BINOCULAR_SLOT if zoom > 1 else 1)
	player.clear_aim()
	if zoom > 1:
		player._binocular_step = AsterPlayer.BINOCULAR_ZOOMS.find(zoom)
		player._update_binocular_fov()
	player.eye.look_at_from_position(at, focus)

func _launch() -> void:
	var count := launcher.shots_fired
	launcher._salvo_left = 1
	launcher._launch_bulba(launcher.detection_range(), 1.)
	if launcher.shots_fired != count + 1:
		_fail("T4 launch")

func _aim(gun: AsterDreadnought) -> void:
	gun.aim_point = Vector3(gun.position.x, .1, 121)
	gun.tick(2, 1.0)

func _fire(gun: AsterDreadnought) -> void:
	var count := gun.shots_fired
	gun.fire()
	if gun.shots_fired != count + 1:
		_fail("T5 fire")

func _rest() -> void:
	_advance(3.1)
	# Skip the rest of the reload, including all cooling. No active rounds.
	cannon.tick(cannon.cooldown, 0.0)

func _advance(seconds: float) -> void:
	while seconds > 0.000001:
		var dt := minf(seconds, STEP)
		seconds -= dt
		game.effects._physics_process(dt)
		game.effects._process(dt)
		game.ballistics.tick(dt)
		game.dust.storm(dt, player.eye)
		game.dust._process(dt)
		game.bug_fx._process(dt)
		game._rocket_launch_wait = maxf(0.0, game._rocket_launch_wait - dt)
		launcher.tick(dt, [])
		for gun in game.dreadnoughts:
			gun.tick(dt, 0.0)

func _snap(label: String) -> void:
	game.ballistics._process(0.0)
	await process_frame
	await process_frame
	print("FX03 ", label, " T4=", launcher.shots_fired, " T5=", cannon.shots_fired, " eye=", player.eye.global_position)
	if dest.is_empty() or not only.is_empty() and label.left(2) not in only:
		return
	RenderingServer.force_draw(false)
	RenderingServer.force_draw()
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != size or image.save_jpg(dest.path_join(label + ".jpg"), .97) != OK:
		_fail("Saving " + label)
	else:
		saved += 1

func _fail(message: String) -> void:
	failed = true
	printerr("FAIL ", message)
