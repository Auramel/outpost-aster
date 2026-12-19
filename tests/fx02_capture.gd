extends SceneTree
## Run this same script against both revisions. Only the requested views are
## drawn. The staged targets and forced draws are unsuitable for FPS estimates.
## --fixed-fps 60 --script tests/fx02_capture.gd -- --automated
##   --capture-dir /absolute/path [--wide] [--only 01,06,08]

const GAME := preload("res://scenes/outpost.tscn")
const STEP := 1.0 / 60.0
var game: Node
var player: AsterPlayer
var gun: AsterTurret
var target: AsterBug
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
	game.balance.initial_turrets = PackedInt32Array([0, 1, 1, 0])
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
	var stinger: AsterTurret = game.get_node("STINGER_01").turret
	var dragonfly: AsterTurret = game.get_node("DRAGONFLY_03").turret
	var ground := Vector3(0, 0, 58.081) # STINGER_01 firing lane in wall_sockets.gd
	ground.y = AsterTerrain.surface_height(ground.x, ground.z) + .06
	gun = stinger
	target = _stationary(ground, AsterBug.Kind.GROUND)
	await physics_frame
	await physics_frame
	seed(723)
	_weather(75)
	_close(Vector3(3, 1.05, -3.72), Vector3(0, 0, -1.75), 44)
	await _shot("01-t2-right", 1, .003)
	_upgrade()
	_weather(384)
	_close(Vector3(-2, .38, -3.15), Vector3(0, 0, -2.52), 43)
	await _shot("02-t2-left-ap", 5, .003)
	_weather(75, .88)
	_operator(stinger.global_position + Vector3(1.70, AsterPlayer.STAND_EYE, -1.25),
		stinger._head.global_position + stinger.facing * 1.4)
	await _shot("03-t2-wall-storm", 6, .005)
	_weather(75)
	gun = dragonfly
	target = _stationary(dragonfly.position + dragonfly.facing * 22 + Vector3.UP * 14, AsterBug.Kind.FLYER)
	await physics_frame
	await physics_frame
	_close(Vector3(3.9, .92, -2.68), Vector3(.3, 0, -1.32), 48)
	await _shot("04-t3-right", 1, .005)
	_close(Vector3(-3.8, .67, -1.9), Vector3(-.48, 0, -1.44), 48)
	await _shot("05-t3-left", 12, .005)
	_upgrade()
	_weather(384)
	_close(Vector3(3.6, .68, -3.1), Vector3(.52, 0, -1.56), 46)
	await _shot("06-t3-frag", 111, .005)
	_weather(75)
	_close(Vector3(-2.04, .36, -.56), Vector3(-1.14, 0, -.28), 49)
	await _shot("07-t3-brass", 120, .012)
	_operator(stinger.global_position + Vector3(1.8, AsterPlayer.STAND_EYE, .25),
		dragonfly._carriage.to_global(dragonfly._visual_muzzle(-1.0)), 8)
	await _shot("08-t3-binoculars", 128, .006)
	_close(Vector3(1.1, .42, -3.88), Vector3(0, 0, -.72), 40)
	gun.target = null
	target = null
	gun.rounds = 0
	gun.has_box = false
	for tick in 12:
		_step(STEP)
	await _snap("09-t3-hot")
	var count := gun.start_drone_reload(gun.capacity())
	for tick in ceili(maxf(9.0, gun.reload_left) / STEP):
		_step(STEP)
	if count != gun.capacity() or gun.rounds != count or not gun.has_box:
		_fail("T3 reload")
	await _snap("10-t3-cold-refilled")
	gun.destroy()
	await _snap("11-t3-wreck")
	if not gun.repair(gun.max_hp):
		_fail("T3 repair")
	await _snap("12-t3-restored")
	if not dest.is_empty() and (saved == 0 or not only.is_empty() and saved != only.size()):
		_fail("capture count")
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("FX02 CAPTURE saved=", saved, " failed=", failed)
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

func _upgrade() -> void:
	for path in gun.tuning.path_count():
		for rank in gun.tuning.level_cap(path):
			if not gun.tuning.apply_upgrade(path):
				_fail("upgrade")

func _close(offset: Vector3, focus: Vector3, fov: float) -> void:
	game.hud.hide()
	player._weapon_slot.hide()
	var center := gun._head.global_position
	var aim := Basis.looking_at(center.direction_to(target.hit_point()))
	player.eye.fov = fov
	player.eye.look_at_from_position(center + aim * offset, center + aim * focus)

func _operator(at: Vector3, focus: Vector3, zoom := 1) -> void:
	game.hud.show()
	player._weapon_slot.show()
	player.set_tool(AsterPlayer.BINOCULAR_SLOT if zoom > 1 else 1)
	player.clear_aim()
	if zoom > 1:
		player._binocular_step = AsterPlayer.BINOCULAR_ZOOMS.find(zoom)
		player._update_binocular_fov()
	player.eye.look_at_from_position(at, focus)

func _step(dt: float) -> void:
	game.effects._physics_process(dt)
	game.effects._process(dt)
	game.ballistics.tick(dt)
	game.dust.storm(dt, player.eye)
	game.dust._process(dt)
	game.bug_fx._process(dt)
	gun.tick(dt, [target] if target != null else [])

func _shot(label: String, number: int, elapsed: float) -> void:
	for tick in 720:
		_step(STEP)
		if gun.shots_fired == number:
			_step(elapsed)
			await _snap(label)
			return
	_fail("No shot %d for %s" % [number, label])

func _snap(label: String) -> void:
	game.ballistics._process(0.0)
	await process_frame
	await process_frame
	print("FX02 ", label, " shots=", gun.shots_fired, " rounds=", gun.rounds,
		" rate=", gun.tuning.firing_rate(), " payload=", gun.tuning.payload())
	if dest.is_empty() or not only.is_empty() and label.left(2) not in only:
		return
	RenderingServer.force_draw()
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != size or image.save_jpg(dest.path_join(label + ".jpg"), .97) != OK:
		_fail("Saving " + label)
	else:
		saved += 1

func _fail(message: String) -> void:
	failed = true
	printerr("FAIL ", message)
