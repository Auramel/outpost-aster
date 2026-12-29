extends SceneTree

# --headless --fixed-fps 60 --script tests/flyer_altitude.gd -- --automated
const GAME := preload("res://scenes/outpost.tscn")
const Kind := AsterBug.Kind
const Roles := preload("res://scripts/legacy_roles.gd")
var game: Node
var assault: AsterAssault
var dragonfly: AsterTurret
var player: AsterPlayer
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(723)
	if "--capture-dir" in OS.get_cmdline_user_args():
		RenderingServer.render_loop_enabled = false
	await _fresh()
	await _cruise_and_storm()
	for kind in [Kind.FLYER, Kind.KAMIKAZE]:
		await _fresh()
		await _attack(kind)
	await _fresh()
	await _transport()
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER FLYER ALTITUDE failures=", failures)
	quit(int(failures > 0))

func _fresh() -> void:
	if is_instance_valid(game):
		game.free()
	game = GAME.instantiate()
	root.add_child(game)
	# Suppress automatic fire and additional spawns. Keep the actual scene,
	# flight physics, collision geometry, perception and targets active.
	game.set_physics_process(false)
	game.environment_audio.set_process(false)
	player = game.player
	player.set_physics_process(false)
	assault = game.assault
	assault.set_physics_process(false)
	dragonfly = game.get_node("DRAGONFLY_03_Installed")
	await physics_frame
	await physics_frame

func _check(value: bool, label: String) -> void:
	if value:
		print("PASS ", label)
	else:
		failures += 1
		printerr("FAIL ", label)

func _cruise_and_storm() -> void:
	var group: Array[AsterFlyingBug] = []
	for kind in [Kind.FLYER, Kind.KAMIKAZE, Kind.TRANSPORTER]:
		var start := Vector3((group.size() - 1) * 9.0, 30.0, 132.0)
		group.append(assault.spawn_enemy(start, kind) as AsterFlyingBug)
	var level := dragonfly._head.global_position.y
	var spread := 0.0
	# The low attacker needs longer to descend from the same spawn height.
	for tick in 360:
		await physics_frame
		if tick >= 270:
			for bug in group:
				var expected := Roles.LOW_FLIGHT if bug.kind == Kind.KAMIKAZE else level
				spread = maxf(spread, absf(bug.hit_point().y - expected))
	if "--capture-dir" in OS.get_cmdline_user_args():
		await _capture_cruise(group)
	print("T-3 axis Y=", level, " maximum cruise error=", spread)
	_check(spread < 0.12, "hornet and carrier level with T-3, kamikaze at low flight height")
	assault.ground_flyers_in_storm()
	for bug in group:
		_check(bug.hp == 0.0 and not bug.awards_kill and not bug.is_airborne() and not bug.is_ground_target(),
			"storm kills species %d immediately without leaving a target" % bug.kind)
		_check(not AsterBugMovementAudio._can_fly(bug) and not AsterBugMovementAudio._can_step(bug),
			"silenced wings and no steps for species %d" % bug.kind)
	_check(assault.flyer_count == 0 and assault.enemies.is_empty() and game.kills == 0
		and game.combat_points == 0, "storm frees every slot without a reward")
	for tick in 90:
		await physics_frame
	_check(not is_instance_valid(group[1]), "detonated kamikaze is removed")
	for index in [0, 2]:
		var corpse := group[index]
		_check(is_instance_valid(corpse) and corpse.is_on_floor() and corpse.global_position.y < level - 10.0,
			"body %d hits the terrain from cruise height before cleanup" % index)
	for tick in 15:
		await physics_frame
	_check(not is_instance_valid(group[0]) and not is_instance_valid(group[2]), "bodies expire after the fall")

func _capture_cruise(group: Array[AsterFlyingBug]) -> void:
	var args := OS.get_cmdline_user_args()
	var dest := args[args.find("--capture-dir") + 1]
	DirAccess.make_dir_recursive_absolute(dest)
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.cull_mask &= ~AsterModels.VIEWMODEL_LAYER
	camera.fov = 37
	game.daylight.set_clock(76., true)
	game.hud.hide()
	var center: Vector3 = (group[0].hit_point() + group[-1].hit_point()) * .5
	camera.global_position = center + Vector3(3.0, 3.2, 20.0)
	camera.look_at(center)
	camera.make_current()
	for i in 4:
		await process_frame
		RenderingServer.force_draw()
	var image := root.get_texture().get_image()
	_check(image.save_jpg(dest.path_join("cruise.jpg"), .97) == OK, "airborne group snapshot")
	camera.queue_free()
	player.eye.make_current()

func _attack(kind: AsterBug.Kind) -> void:
	player.global_position = Vector3(0, 0.06, 30.8)
	var before := player.hp
	var flyer := assault.spawn_enemy(Vector3(0, 21, 86), kind) as AsterFlyingBug
	var acquired := false
	var dived := false
	for tick in 720:
		await physics_frame
		if player.hp < before or not is_instance_valid(flyer) or flyer.hp <= 0.0:
			break
		if not acquired and flyer.global_position.z < 64.0:
			acquired = dragonfly._find_enemy(assault.enemies, dragonfly._head.global_position) == flyer
		if flyer.state == &"dive" and flyer._victim == player:
			dived = true
	_check(acquired, "T-3 acquires airborne species %d" % kind)
	_check(dived and player.hp < before, "species %d descends into a player attack" % kind)
	if kind == Kind.KAMIKAZE:
		_check(flyer not in assault.enemies and game.kills == 0, "contact detonation grants no kill")
	else:
		_check(flyer.state == &"recover", "ordinary flyer pulls up after a strike")

func _transport() -> void:
	var passenger := assault.spawn_enemy(Vector3(-1, .06, 54))
	passenger.set_entry_path(PackedVector3Array([Vector3(-1, 0, 19)]))
	var carrier := assault.spawn_enemy(Vector3(-1, 21, 70), Kind.TRANSPORTER) as AsterSpecialFlyer
	var peak := -INF
	var passage := AsterRedCanyon.authored(AsterSpecialFlyer.DELIVERY_PASSAGE)
	var cleared := false
	var dropped := false
	var landed := false
	for tick in 1350:
		await physics_frame
		if passenger.state == &"carried":
			peak = maxf(peak, carrier.hit_point().y)
			if carrier.global_position.distance_to(passage) < 1.0:
				cleared = true
		elif passenger.state == &"transport_fall" and not dropped:
			dropped = passenger.transport == null and carrier.global_position.z < 0.0 \
				and absf(carrier.global_position.y - carrier._drop_site.y - AsterSpecialFlyer.DELIVERY_CLEAR_HEIGHT) < .75
		elif passenger.state == &"transport_stun":
			landed = passenger.global_position.z < 0.0 and absf(passenger.global_position.y - carrier._drop_site.y) < .3
			break
	print("Loaded peak Y=", peak, " drop site=", carrier._drop_site)
	_check(absf(peak - dragonfly._head.global_position.y) < 0.25, "loaded transporter regains cruise altitude")
	_check(cleared and dropped and landed, "carrier descends through the safe passage and lands its passenger in the courtyard")
