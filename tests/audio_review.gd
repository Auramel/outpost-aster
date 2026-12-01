extends SceneTree

const OUTPOST := preload("res://scenes/outpost.tscn")
const CAPTURE := preload("res://tests/audio_capture.gd")
const Kind = AsterBug.Kind
const Mix = preload("res://scripts/audio_mix.gd")

var game: Node
var capture: Node
var directory: String

func _initialize() -> void:
	call_deferred(&"_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var option := args.find("--capture-dir")
	if option < 0 or option + 1 >= args.size():
		printerr("Pass --capture-dir followed by a writable absolute directory.")
		quit(2)
		return
	directory = args[option + 1]
	DirAccess.make_dir_recursive_absolute(directory)
	AsterSettings.graphics_quality = AsterGraphics.Quality.MEDIUM
	game = OUTPOST.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([6, 3, 6, 6])
	game.balance.first_storm_delay = Vector2(3600.0, 3600.0)
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	game.daylight.set_clock(150.0)
	for mount: AsterTurret in game.turrets:
		mount.reload_left = 3600.0
	game._tunings.clear()
	capture = CAPTURE.new()
	root.add_child(capture)
	Mix.set_level(Mix.MUSIC, 0.0)
	Mix.set_level(Mix.VOICE, 0.0)
	Mix.set_level(Mix.AMBIENCE, 0.22)
	await _wait(1.0)
	await _player()
	for family in 4:
		await _turret(family)
	await _battery()
	await _wildlife()
	await _base()
	await _spatial()
	print("ASTER AUDIO DEMO ", JSON.stringify(game.sound.event_counts))
	quit()

func _start(file: String) -> void:
	capture.start(directory.path_join(file + ".wav"))

func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func _warp(point: Vector3, direction: Vector3) -> void:
	var player: AsterPlayer = game.player
	player.global_position = point
	player.velocity = Vector3.ZERO
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(clampf(direction.normalized().y, -1.0, 1.0))
	await physics_frame
	await physics_frame

func _player() -> void:
	await _warp(Vector3(-2.2, 0.20, 6.05), Vector3.LEFT)
	_start("01-player")
	Input.action_press(&"forward")
	await _wait(0.9)
	Input.action_press(&"sprint")
	await _wait(1.2)
	Input.action_release(&"forward")
	Input.action_release(&"sprint")
	Input.action_press(&"jump")
	await _wait(0.14)
	Input.action_release(&"jump")
	await _wait(1.0)
	var player: AsterPlayer = game.player
	for shot in 3:
		player.fire_rifle()
		await _wait(0.22)
	player.reload_rifle()
	await _wait(2.65)
	var held_rounds := player.magazine
	var held_ammo := player.reserve
	player.magazine = 0
	player.reserve = 0
	player.fire_rifle()
	await _wait(0.46)
	player.magazine = held_rounds
	player.reserve = held_ammo
	player.damage(21.0)
	await _wait(0.72)
	await _warp(game.field_hospital.global_position + Vector3.UP * 0.06, Vector3.FORWARD)
	await _wait(0.85)
	player.damage(5000.0, INF)
	await _wait(game.balance.respawn_delay + 0.62)
	capture.stop()

func _range_target(mount: AsterTurret) -> Vector3:
	var flying := mount.tuning.type == AsterTurretTuning.Type.DRAGONFLY
	for distance: float in [22.0, 29.0, 38.0, 49.0]:
		for turn: float in [0.0, -.26, .26, -.53, .53, -.85, .85]:
			var point := mount.global_position + mount.facing.rotated(Vector3.UP, turn) * distance
			point.z = maxf(point.z, AsterTerrain.FRONT_APPROACH_Z + 3.8)
			point.y = AsterTerrain.surface_height(point.x, point.z) + (9.5 if flying else 0.08)
			if mount.sees(point + Vector3.UP * 0.7):
				return point
	return Vector3(1.0, 9.0 if flying else 0.15, 36.0)

func _turret(family: int) -> void:
	var mount: AsterTurret
	for candidate: AsterTurret in game.turrets:
		if candidate.tuning.type == family:
			mount = candidate
			break
	if mount == null:
		return
	var target := _range_target(mount)
	var kind := Kind.FLYER if family == AsterTurretTuning.Type.DRAGONFLY else Kind.GROUND
	var bug: AsterBug = game.assault.spawn_enemy(target, kind)
	bug.set_physics_process(false)
	bug.hp = 15000.0
	var at := mount.global_position + Vector3.RIGHT * 4.65 - mount.facing * 1.45
	at.y += 1.55
	game.player.input_enabled = false
	await _warp(at, game.player.eye.global_position.direction_to(mount.global_position))
	game.player.rotation.y = atan2(-(mount.global_position.x - at.x), -(mount.global_position.z - at.z))
	game.player.eye.rotation.x = -.20
	_start("turret-%d" % (family + 1))
	mount._shot_timer = 0.48
	mount.reload_left = 0.0
	mount.rounds = 2 if family == 1 else 4 if family == 3 else 12
	if family == 1:
		var before := mount.shots_fired
		for frame in 142:
			await process_frame
			if mount.shots_fired > before:
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(directory.path_join("stinger-shot.png"))
				break
	await _wait(5.1 if family in [1, 3] else 3.9)
	printerr("ASTER AUDIO TURRET family=", family, " shots=", mount.shots_fired)
	capture.stop()
	mount.reload_left = 3600.0
	game.assault.enemies.erase(bug)
	bug.queue_free()
	await _wait(1.2)

func _battery() -> void:
	var gun: AsterDreadnought = game.dreadnoughts[2]
	var point := gun.global_position + Vector3(4.0, 1.1, -6.0)
	await _warp(point, point.direction_to(gun.global_position + Vector3.UP * 1.5))
	var target := Vector3(gun.global_position.x * 0.38, 0.4, 56.0)
	gun.aim_point = target
	_start("turret-5")
	await _wait(1.1)
	gun.fire_salvo()
	await _wait(5.1)
	capture.stop()
	gun.aim_point = Vector3.INF
	await _wait(0.7)

func _wildlife() -> void:
	var listener := Vector3(-13.0, 1.0, 33.6)
	var player: AsterPlayer = game.player
	await _warp(listener, Vector3.BACK)
	for family in [Kind.GROUND, Kind.FLYER, Kind.CATAPULT, Kind.KAMIKAZE, Kind.RAM, Kind.SHOOTER, Kind.TANK, Kind.TRANSPORTER, Kind.SUPER_TANK]:
		var flying := AsterAudioCatalog.WINGS.has(family)
		var at := listener + Vector3(3.2, 0.0, 5.2)
		at.y = AsterTerrain.surface_height(at.x, at.z) + (5.0 if flying else .07)
		var bug: AsterBug = game.assault.spawn_enemy(at, family)
		bug._voice_left = .19
		bug.awards_kill = false
		if not flying:
			bug.set_entry_path(PackedVector3Array([at + Vector3.RIGHT * 3.0, at + Vector3(1.0, 0.0, 4.0)]))
		_start("bug-%s" % AsterAudioCatalog.BUG_KINDS[family])
		await _wait(1.42)
		match family:
			Kind.CATAPULT:
				game.throw_rock(bug.hit_point(), player.global_position + Vector3.RIGHT * 4.0, bug)
				game.sound.emit_event(&"rock_throw", bug.hit_point())
			Kind.SHOOTER:
				game.fire_quill(bug.hit_point(), player.eye.global_position + Vector3.RIGHT * 1.25, bug)
				game.sound.emit_event(&"quill_shot", bug.hit_point())
			Kind.TRANSPORTER:
				var passenger: AsterBug = game.assault.spawn_enemy(bug.global_position - Vector3.UP * 4.0)
				bug._passenger = passenger
				passenger.begin_carry()
				game.sound.emit_event(&"carry_grab", bug.global_position)
				bug._release(.14)
				await _wait(.60)
				game.assault.enemies.erase(passenger)
				passenger.queue_free()
			_:
				if family != Kind.KAMIKAZE:
					game.sound.bug_cue(AsterSound.BugCue.WINDUP, bug.hit_point(), family)
		if is_instance_valid(bug) and bug.hp > 0.0:
			bug.damage(bug.hp * .10, bug.hit_point(), Vector3.UP, INF)
			await _wait(.47)
		if is_instance_valid(bug) and bug.hp > 0.0:
			bug.damage(bug.hp * 2.0, Vector3.INF, Vector3.UP, INF)
		await _wait(1.72)
		capture.stop()
		await _wait(.30)

func _base() -> void:
	var gate: AsterStructure = game.gate
	var point := gate.global_position + Vector3(0, .35, -7.0)
	await _warp(point, Vector3.BACK)
	Mix.set_level(Mix.AMBIENCE, Mix.DEFAULTS[3])
	_start("base-day-and-gate")
	await _wait(2.0)
	gate.toggle_gate()
	await _wait(3.2)
	gate.toggle_gate()
	await _wait(3.0)
	capture.stop()
	var approach: Vector3 = game.supply.global_position + Vector3(2.5, .15, -3.0)
	await _warp(approach, approach.direction_to(game.supply.global_position))
	_start("base-logistics")
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_INHERIT
	var mount: AsterTurret = game.turrets[1]
	mount.reload_left = 0.0
	mount.rounds = 0
	game.ammo_fleet.drones[0].dispatch(mount)
	var damaged: AsterStructure = game.walls[2]
	damaged.hp *= .52
	await _wait(10.0)
	capture.stop()
	await _warp(AsterCommandLift.COURTYARD, Vector3.FORWARD)
	_start("base-lift")
	game.command_lift.travel(game.player, true)
	await _wait(3.4)
	capture.stop()
	var out := Vector3(2.0, .3, 38.0)
	await _warp(out, Vector3.BACK)
	game.daylight.set_clock(410.0)
	await _wait(2.0)
	_start("base-night")
	await _wait(7.0)
	capture.stop()
	_start("base-storm")
	game.daylight._storm_wait = .04
	await _wait(11.0)
	capture.stop()

func _spatial() -> void:
	var source := Vector3(5.5, 6.0, 33.0)
	Mix.set_level(Mix.AMBIENCE, 0.0)
	Mix.set_level(Mix.MACHINES, 0.0)
	var empty := Vector3(0.0, 6.0, 24.0)
	await _warp(empty, Vector3.BACK)
	_start("spatial-01-near")
	game.sound.emit_event(&"t2_fire", source, 1.0, 1.0, Vector3.BACK)
	await _wait(2.8)
	capture.stop()
	var distant := Vector3(0.0, 8.0, 116.0)
	await _warp(distant, Vector3.FORWARD)
	_start("spatial-02-far")
	game.sound.emit_event(&"t2_fire", source, 1.0, 1.0, Vector3.BACK)
	await _wait(2.8)
	capture.stop()
	await _warp(empty, Vector3.BACK)
	var obstacle := AsterArt.collider(game, Vector3(21.0, 4.8, .45), empty.lerp(source, .48), AsterArt.SOLID)
	await _wait(.18)
	_start("spatial-03-covered")
	game.sound.emit_event(&"t2_fire", source, 1.0, 1.0, Vector3.BACK)
	await _wait(2.8)
	capture.stop()
	obstacle.queue_free()
	await _wait(.20)
	_start("spatial-04-moving")
	var key := AsterSound.emitter_key(game.player, 5)
	for i in 152:
		var u := i / 151.0
		game.player.global_position.x = lerpf(3.0, -3.0, u)
		game.sound.motion(&"rocket_flight", key, Vector3(lerpf(-24.0, 24.0, u), 8.0, 31.7), 1.10, 0.90, Vector3.RIGHT * 26.0)
		await physics_frame
	game.sound.end_motion(key)
	await _wait(.7)
	capture.stop()
