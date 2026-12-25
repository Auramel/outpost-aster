extends SceneTree
## --fixed-fps 60 --script res://tests/payload_show.gd -- --automated --capture-dir DIR --hd|--wide [--reel]
## Plates use the same staged firing lane in two fresh matches. The reel runs
## the actual garrison, aiming, cooldowns and movement on the normal game clock.

const GAME := preload("res://scenes/outpost.tscn")
const Catalog := preload("res://scripts/weapon_tuning.gd")
const Kind = AsterBug.Kind
const Type = AsterTurretTuning.Type
const DT := 1.0 / 60.0
const LABELS := ["t1", "t2", "t3", "t4", "t5", "a02", "sv12", "rg4", "m75", "dk12"]
const SEED := 723
const SECONDS := 3
var game: Node
var player: AsterPlayer
var shots: AsterBallistics
var observer: Camera3D
var dest := ""
var saved := 0
var failures := 0
var staged: Array[AsterBug] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var pos := args.find("--capture-dir")
	if "--automated" not in args or pos < 0 or pos + 1 >= args.size() or ("--hd" in args and "--wide" in args):
		printerr("Expected --automated --capture-dir DIR [--wide|--hd] [--reel]")
		quit(2)
		return
	dest = ProjectSettings.globalize_path(args[pos + 1])
	if not dest.is_absolute_path():
		dest = ProjectSettings.globalize_path("res://").path_join(dest)
	if DirAccess.make_dir_recursive_absolute(dest) != OK or DisplayServer.get_name() == "headless":
		printerr("Need a writable capture directory and a graphical renderer")
		quit(2)
		return
	root.content_scale_size = Vector2i(3440, 1440) if "--wide" in args else Vector2i(1920, 1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.config_path = dest.path_join("payload-show.cfg")
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	AsterSettings.graphics_overrides = AsterGraphics.valid_overrides({&"scale": 100})
	var reel := "--reel" in args
	RenderingServer.render_loop_enabled = reel
	if reel:
		_start(true)
		await _crossfire()
		_stop()
		_check(saved == 24 * SECONDS, "incomplete reel")
	else:
		for enhanced in [false, true]:
			_start(false)
			await physics_frame
			await physics_frame
			for i in LABELS.size():
				var label := "%02d-%s-%s" % [i + 1, LABELS[i], "special" if enhanced else "base"]
				if i < 5:
					await _battery(i, enhanced, label)
				else:
					await _personal(i - 5, enhanced, label)
				_drain()
			_stop()
			await process_frame
		_check(saved == 44, "expected 22 paired plates")
	print("PAYLOAD SHOW saved=", saved, " size=", root.content_scale_size, " failures=", failures)
	quit(int(failures > 0))

func _start(reel: bool) -> void:
	seed(SEED)
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([6, 2, 1, 4])
	root.add_child(game)
	current_scene = game
	player = game.player
	shots = game.ballistics
	game.hud.hide()
	player._weapon_slot.hide()
	player.set_physics_process(false)
	player.set_process(false)
	game.daylight.set_clock(75.0, true)
	game.dust._rng.seed = SEED
	observer = Camera3D.new()
	root.add_child(observer)
	observer.make_current()
	if reel:
		game.set_test_base()
	else:
		# Physics bodies must stay registered for direct hit tests.
		for node: Node in [game, game.assault, game.effects]:
			node.set_physics_process(false)
		for node: Node in [shots, game.effects, game.dust, game.bug_fx]:
			node.set_process(false)
		for site: AsterTurretSite in game.turret_sites:
			if site.type == Type.DREADNOUGHT:
				site.complete_for_test()
		player.weapons.fill_for_test()

func _stop() -> void:
	current_scene = null
	observer.free()
	game.free()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("PAYLOAD SHOW FAIL ", why)

func _save(label: String) -> void:
	var image := root.get_texture().get_image()
	if image == null or image.get_size() != root.content_scale_size or image.save_jpg(dest.path_join(label + ".jpg"), .96) != OK:
		_check(false, "write " + label)
		return
	saved += 1

func _plate(label: String) -> void:
	game.hud.hide()
	shots._process(0.0)
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	RenderingServer.force_draw()
	_save(label)
	print("PAYLOAD ", label, " active=", shots._rounds.size(), " chips=", game.effects.payload_fx._chip_count,
		" lights=", game.effects.payload_fx._light_count, " embers=", game.effects.payload_fx._embers.size())

func _view(center: Vector3, offset: Vector3, angle: float) -> void:
	player._weapon_slot.hide()
	observer.make_current()
	observer.fov = angle
	observer.look_at_from_position(center + offset, center)

func _ground(x: float, z: float) -> Vector3:
	return Vector3(x, AsterTerrain.surface_height(x, z) + .04, z)

func _target(at: Vector3, kind: AsterBug.Kind) -> AsterBug:
	var bug: AsterBug = game.assault.spawn_enemy(at, kind)
	if bug:
		bug.set_physics_process(false)
		bug._phase = .31
		bug._update_pose(DT)
		staged.append(bug)
	else:
		_check(false, "target spawn")
	return bug

func _step(dt: float = DT) -> void:
	game._rocket_launch_wait = maxf(0.0, game._rocket_launch_wait - dt)
	game.effects._physics_process(dt)
	shots.tick(dt)
	game.effects._process(dt)
	game.dust._process(dt)
	game.bug_fx._process(dt)

func _drain() -> void:
	for tick in 240:
		if shots._rounds.is_empty():
			break
		_step()
	_check(shots._rounds.is_empty(), "stray rounds")
	for bug in staged:
		if is_instance_valid(bug):
			if bug in game.assault.enemies:
				game.assault.enemies.erase(bug)
				if bug is AsterFlyingBug:
					game.assault.flyer_count -= 1
			bug.free()
	staged.clear()
	for tick in 48:
		_step()

func _load_mount(type: int, label: String) -> void:
	var mount: Variant = null
	if type == Type.DREADNOUGHT and not game.dreadnoughts.is_empty():
		mount = game.dreadnoughts[0]
	else:
		for gun: AsterTurret in game.turrets:
			if gun.tuning.type == type:
				mount = gun
				break
	if not mount:
		_check(false, label + " missing emplacement")
		return
	var gun_head: Node3D = mount._head
	var reach := 2.3 if type == Type.DREADNOUGHT else 1.0
	_view(gun_head.to_global(Vector3(0, .28, -.16) * reach), gun_head.global_basis * Vector3(2.42, 1.26, 2.18) * reach, 40.)
	mount.rounds = 0
	if mount is AsterTurret:
		mount.has_box = false
		mount._refresh_visual()
	var amount: int = mount.start_drone_reload(mount.capacity())
	_check(amount > 0, label + " service handoff")
	for i in 1200:
		if mount.reload_left <= 0.0:
			break
		if type != Type.DREADNOUGHT:
			mount.tick(DT, [])
		else:
			mount.tick(DT, 0.0)
	_check(mount.rounds == amount and mount.reload_left <= 0.0, label + " reload complete")
	await _plate(label + "-loaded")

func _battery(type: int, enhanced: bool, label: String) -> void:
	var tuning: AsterTurretTuning = game.turret_tunings[type]
	if enhanced:
		_check(tuning.apply_upgrade(AsterTurretTuning.Path.SPECIAL_AMMO), label + " upgrade")
	await _load_mount(type, label)
	seed(SEED + type)
	var center := _ground(0, 51 + 4 * type)
	if type < Type.BULBA:
		var kind := Kind.GROUND
		if type == Type.STINGER:
			kind = Kind.TANK
		if type == Type.DRAGONFLY:
			kind = Kind.FLYER
			center.y += 6.0
			_target(center + Vector3(2.45, .35, 1.2), kind)
			_target(center + Vector3(-2.44, -.41, 1.36), kind)
		var bug := _target(center, kind)
		if not bug:
			return
		await physics_frame
		await physics_frame
		var point := bug.hit_point()
		var before := bug.hp
		_view(point, Vector3(2.15, 1.2, -3.72) * (2.12 if type == Type.DRAGONFLY else 1.0), 38.)
		var muzzle := point + Vector3(-1.6, 1.9, -15.)
		var speed: float = [AsterBallistics.TURRET_SPEED, AsterBallistics.GAUSS_SPEED, AsterBallistics.DRAGONFLY_SPEED][type]
		var aim := AsterBallistics.intercept(muzzle, point, Vector3.ZERO, speed)
		game.fire_round(muzzle, muzzle.direction_to(aim), 32., tuning.damage(), true, muzzle, Vector3.RIGHT, type)
		_check(not shots._rounds.is_empty() and shots._rounds.back().payload == tuning.payload(), label + " payload")
		for i in 18:
			if shots._rounds.is_empty():
				break
			_step()
		_check(bug.hp < before, label + " direct hit")
		if type == Type.THRESHER and enhanced:
			_check(bug._burn_left > 0.0, label + " ignition")
		for i in (5 if type == Type.THRESHER else 2):
			if type == Type.THRESHER and bug.hp > 0.0:
				bug.velocity = Vector3(2.4, 0., 0.)
				bug.position += bug.velocity * DT
				bug._update_pose(DT)
				bug._tick_burn(DT)
			_step()
		await _plate(label + "-impact")
		return
	var origin := center + Vector3(0, 12, -24)
	center.y -= .09
	_view(center + Vector3.UP * 1.45, Vector3(6.7, 4.3, -9.1), 46.)
	if type == Type.BULBA:
		_check(game.fire_rocket(origin, center, tuning.damage()), label + " launch")
	else:
		if game.dreadnoughts.is_empty():
			_check(false, "no T5")
			return
		var aim := AsterBallistics.intercept(origin, center, Vector3.ZERO, AsterBallistics.ARTILLERY_SPEED)
		game.fire_artillery(origin, origin.direction_to(aim), tuning.damage(),
			tuning.stat(AsterTurretTuning.SupportPath.BLAST_RADIUS), origin.distance_to(aim), game.dreadnoughts[0], origin)
	if shots._rounds.is_empty():
		_check(false, label + " no round")
		return
	var projectile: AsterBallistics.Round = shots._rounds[0]
	_check(projectile.payload == tuning.payload(), label + " explosive payload")
	if type == Type.BULBA:
		while not shots._rounds.is_empty() and projectile.flight_age < projectile.duration - .11:
			_step()
		_check(not shots._rounds.is_empty(), label + " arc interrupted")
		_view(projectile.position, Vector3(3.5, 1.5, -4.6), 43.)
		await _plate(label + "-descent")
		_view(center + Vector3.UP * 1.45, Vector3(6.7, 4.3, -9.1), 46.)
	for tick in 60:
		if shots._rounds.is_empty():
			break
		_step()
	_check(shots._rounds.is_empty(), label + " detonation")
	for tick in 5:
		_step()
	await _plate(label + "-impact")

func _personal(id: int, enhanced: bool, label: String) -> void:
	if id != player.weapons.primary:
		player.weapons.issue(id)
	player.weapons.fill_for_test()
	if enhanced:
		_check(player.weapons.enhance(id), label + " upgrade")
	player.clear_aim()
	var launcher := id == Catalog.Kind.LAUNCHER
	var center := _ground(-6, 59) if launcher else _ground(0, 52)
	var distance: float = [9., 12., 12., 20., 6.][id]
	var bug: AsterBug
	var focus := center
	if not launcher:
		bug = _target(center, Kind.TANK if id == Catalog.Kind.SNIPER else Kind.GROUND)
		if not bug:
			return
		focus = bug.hit_point()
	player.global_position = _ground(center.x, center.z - distance)
	player.rotation.y = PI
	player._weapon_slot.show()
	player.eye.make_current()
	player.eye.look_at(focus)
	await physics_frame
	await physics_frame
	player.magazine = 0
	player.reload_rifle()
	var ticks := ceili(player._reload_duration / DT) + 1
	for tick in ticks:
		if player.reload_left > 0.0:
			player._advance_reload(DT)
		player._update_aim(DT, false)
		if tick == roundi(.57 * ticks):
			await _plate(label + "-reload")
	_check(player.magazine > 0 and player.reload_left <= 0.0, label + " reload complete")
	player._shot_timer = 0.
	player.hit_flash = 0.
	seed(SEED + id)
	player.fire_rifle()
	var expected := Catalog.PELLETS if id == Catalog.Kind.SHOTGUN else 1
	_check(shots._rounds.size() == expected, label + " pellet count")
	if shots._rounds.is_empty():
		return
	for bullet: AsterBallistics.Round in shots._rounds:
		_check(bullet.enhanced == enhanced and bullet.operator_id == Catalog.IDS[id], label + " projectile")
	if id == Catalog.Kind.LMG:
		for tick in 4:
			_step()
		if not shots._rounds.is_empty():
			_view(shots._rounds[0].position, Vector3(3.2, 1.3, -1.7), 39.)
			await _plate(label + "-flight")
		else:
			_check(false, label + " early impact")
	if launcher:
		_view(focus + Vector3.UP, Vector3(4.5, 2.4, -6), 47.)
	else:
		_view(focus, Vector3(1.7, 1.4, -3.0) * (1.4 if id == Catalog.Kind.SNIPER else 1.0), 39.)
	for tick in 90:
		if shots._rounds.is_empty() or player.hit_flash > 0.:
			break
		_step()
	if launcher:
		_check(shots._rounds.is_empty(), label + " detonation")
	else:
		_check(player.hit_flash > 0., label + " direct hit")
	for tick in (5 if launcher else 2):
		_step()
	await _plate(label + "-impact")

func _shot_count() -> int:
	var total := 0
	for gun: AsterTurret in game.turrets:
		total += gun.shots_fired
	for cannon: AsterDreadnought in game.dreadnoughts:
		total += cannon.shots_fired
	return total

func _crossfire() -> void:
	var spawned := 0
	for i in 16:
		var air := _ground((i % 8 - 3.5) * 4., 38. + floori(i / 8.) * 10.)
		air.y += 12. + i % 6
		if game.assault.spawn_enemy(air, Kind.FLYER):
			spawned += 1
	for i in 64:
		var at := _ground((i % 12 - 5.5) * 3.1, 34. + floori(i / 12.) * 5.)
		if game.assault.spawn_enemy(at, Kind.TANK if i % 6 == 2 else Kind.GROUND):
			spawned += 1
	var start := Vector3(-19., 8., 19.)
	var finish := Vector3(-12., 6.8, 21.)
	var focus := Vector3(8., 3., 36.)
	_view(focus, start - focus, 57.)
	game.hud.hide()
	for warmup in 18:
		await RenderingServer.frame_post_draw
	var previous := _shot_count()
	var frame := 0
	for tick in SECONDS * 60:
		var t := float(tick) / float(SECONDS * 60 - 1)
		observer.look_at_from_position(start.lerp(finish, t), focus)
		await RenderingServer.frame_post_draw
		# Sample the 60 Hz simulation at the first tick of each 1/24 s interval.
		if (tick * 24) % 60 < 24:
			_save("%04d" % frame)
			frame += 1
	var fired := _shot_count() - previous
	_check(spawned > 0 and fired > 0, "inactive garrison")
	print("PAYLOAD REEL spawned=", spawned, " shots=", fired, " frames=", frame)
