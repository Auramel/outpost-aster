extends SceneTree
# --headless --fixed-fps 60 --script tests/soldier.gd -- --automated

const Effort := preload("res://scripts/operator_effort.gd")
const Config := preload("res://scripts/operator_config.gd")
const START := Vector3(0, 80.04, 0)
var game: Node
var player: AsterPlayer
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _frames(count: int) -> void:
	for i in count:
		await physics_frame

func _tap(action: StringName) -> void:
	Input.action_press(action)
	await _frames(2)
	Input.action_release(action)
	await _frames(2)

func _rest(moving: bool, lying: bool, clinic: bool) -> float:
	var state := Effort.new()
	state.spend(90.)
	state.advance(Config.REST_DELAY + 1., false, moving, lying, clinic, 1.)
	return state.stamina

func _rates() -> void:
	var state := Effort.new()
	for i in 10:
		state.advance(1., true, true, false, false, 1.)
	_check(state.exhausted and not state.can_jump() and state.breath > .85, "finite sprint")
	state.advance(Config.REST_DELAY, false, false, false, false, 1.)
	_check(state.stamina == 0., "delay before recovery")
	state.advance((Config.RESUME - 1.) / Config.STILL_GAIN, false, false, false, false, 1.)
	_check(state.exhausted and not state.can_jump(), "hysteresis")
	state.advance(.2, false, false, false, false, 1.)
	_check(not state.exhausted and state.can_jump(), "recovered")
	var still := _rest(false, false, false)
	var lying := _rest(false, true, false)
	_check(_rest(true, false, false) < still and still < lying and lying < _rest(false, true, true), "rest order")
	var heat := Effort.burden(1., false, 0., 0., false, false, false)
	var head := Effort.burden(1., false, 1., 1., false, false, false)
	_check(heat > 1. and heat > Effort.burden(1., false, 0., 0., false, true, false), "shade")
	_check(Effort.burden(0., true, 0., 0., false, false, false) < 1., "night")
	_check(head <= 1.65 and head > heat and heat > Effort.burden(1., false, 1., -1., false, false, false), "storm axis")
	_check(head > Effort.burden(1., false, 1., 1., false, false, true) and Effort.burden(1., false, 1., 1., true, true, true) < 1., "shelter")
	_check(Effort.impact(-12., -5.) == 0. and Effort.impact(-12., 3.) == 7. and Effort.impact(-5.5, 0.) == 0., "relative impact")

func _posture() -> void:
	Input.action_press(&"sprint")
	await _frames(8)
	_check(player.effort.stamina == 100., "sprint requires travel")
	Input.action_press(&"forward")
	await _frames(12)
	_check(player.sprinting and player.effort.stamina < 100., "running cost")
	Input.action_release(&"forward")
	Input.action_release(&"sprint")
	await _frames(18)
	await _tap(&"prone")
	await _frames(55)
	_check(player.prone and player.eye.position.y == player.PRONE_EYE, "Z lowers camera")
	var ceiling := AsterArt.collider(game, Vector3(4, .1, 4), player.global_position + Vector3.UP, AsterArt.SOLID)
	await _frames(3)
	await _tap(&"prone")
	_check(player.prone, "blocked rise")
	var at := player.global_position
	Input.action_press(&"forward")
	await _frames(15)
	Input.action_release(&"forward")
	await _frames(5)
	var distance := player.global_position.distance_to(at)
	_check(distance > .1 and distance < .8 and player.prone, "crawl")
	ceiling.queue_free()
	await _tap(&"binoculars")
	await _tap(&"fire")
	_check(player.binoculars_raised() and player.prone, "prone binoculars")
	await _tap(&"rifle")
	player.weather.deposits = Vector3.ONE
	player.weather.condensation = .8
	await _tap(&"wipe")
	_check(player.weather.wipe > 0. and player.view.body.wipe_progress > 0., "F wipe")
	await _frames(55)
	_check(player.weather.deposits == Vector3.ZERO and player.weather.residual.length() > 0. and player.weather.condensation > .5, "exterior only")
	player.weapons.issue(player.Kind.SNIPER)
	# Fixed-length legs reject a step under just one foot. Cover the
	# complete search interval, so there is no alternate level pair.
	var size := Vector3(.21, .1, .56)
	var pad := AsterArt.collider(game, size, player.global_position + Vector3(.18, .06, -.85), AsterArt.SOLID)
	await _frames(3)
	Input.action_press(&"aim")
	await _frames(29)
	var rest := player.bipod
	_check(not rest.active and not rest._tracking and player.aim_amount == 1., "uneven contacts refused")
	var other := AsterArt.collider(game, size, player.global_position + Vector3(-.18, .06, -.85), AsterArt.SOLID)
	await _frames(36)
	_check(rest.active and rest.feet.size() == 2 and minf(rest.feet[0].y, rest.feet[1].y) > player.global_position.y + .06, "two elevated contacts")
	pad.queue_free()
	await _frames(32)
	_check(not rest.active and rest._blend == 0. and player.aim_amount == 1., "no recycle on support loss")
	other.queue_free()
	Input.action_release(&"aim")
	await _frames(15)

func _edge() -> void:
	player.global_position = Vector3(0., 80.04, -7.52)
	player.velocity = Vector3.ZERO
	await _frames(8)
	Input.action_press(&"aim")
	await _frames(30)
	_check(player.is_on_floor() and player.prone and not player.bipod.active and player.aim_amount == 1., "no support beyond edge")
	Input.action_release(&"aim")
	player.global_position = START
	await _frames(18)

func _cover() -> void:
	player.view.select(preload("res://scripts/operator_view.gd").Mode.FOLLOW)
	var wall := AsterArt.collider(game, Vector3(3., 2., .1), player.eye.global_position + Vector3.BACK * .6, AsterArt.SOLID)
	await _frames(6)
	_check(player.eye.current and not player.view.third, "prone chase blocked")
	wall.queue_free()
	await _frames(20)
	_check(player.view.third, "clear chase camera")
	player.set_physics_process(false)
	var muzzle := player._rifle.to_global(player.MUZZLE)
	var blocker := AsterArt.collider(game, Vector3(.33, .45, .04), player.eye.global_position.lerp(muzzle, .72), AsterArt.SOLID)
	await _frames(3)
	player.effort.spend(100.)
	player.fire_rifle()
	var bullet: AsterBallistics.Round = game.ballistics._rounds.back()
	_check(bullet.launch.z > blocker.global_position.z and not bullet.operator_visible, "prone muzzle stays behind cover")
	game.ballistics.tick(.05)
	_check(not game.ballistics._rounds.has(bullet), "projectile caught by cover")
	blocker.queue_free()
	player.set_physics_process(true)
	await _tap(&"reload")
	_check(player.prone and player.reload_left > 0., "exhausted reload")
	player._advance_reload(player.reload_left)
	await _tap(&"prone")
	_check(not player.prone, "rise")
	await _tap(&"jump")
	_check(player.is_on_floor(), "exhausted jump denied")

func _platforms() -> void:
	player.respawn(START, true)
	await _frames(8)
	_check(game.command_lift.travel(player, true), "lift travel")
	await _frames(3)
	game.command_lift.tick(10.)
	await _frames(12)
	_check(player.input_enabled and player.hp == player.max_hp, "lift relocation")
	# The same operator-only surfaces serve moving drones and stationary turrets.
	var support := AsterOperatorSurface._carrier(game)
	var box := BoxShape3D.new()
	box.size = Vector3(3., .2, 3.)
	AsterOperatorSurface._add(support, box)
	support.global_position = START + Vector3.UP * 5.
	player.respawn(support.global_position + Vector3.UP * .16, true)
	await _frames(12)
	var original := player.global_position
	for i in 12:
		support.global_position += Vector3(.02, .04, 0)
		await physics_frame
	_check(player.hp == player.max_hp and player.global_position.y > original.y + .3, "riding moving drone")
	support.queue_free()
	var turret := AsterOperatorSurface._body(game)
	AsterOperatorSurface._add(turret, box)
	turret.global_position = START + Vector3.UP * 5.
	player.respawn(turret.global_position + Vector3.UP * .9, true)
	await _frames(28)
	_check(player.hp == player.max_hp and player.is_on_floor() and player.global_position.y > 84., "turret short drop")
	turret.queue_free()

func _falls() -> void:
	player.respawn(START, true)
	await _frames(9)
	await _tap(&"jump")
	_check(not player.is_on_floor() and player.effort.stamina == 100. - Config.JUMP_COST, "jump charged once")
	await _frames(55)
	_check(player.is_on_floor() and player.hp == player.max_hp, "normal landing")
	player.global_position = START + Vector3.UP * 6.
	await _frames(56)
	var after := player.hp
	_check(player.is_on_floor() and after == player.max_hp and player.effort.stamina < 100., "hard landing costs stamina only")
	await _frames(12)
	_check(player.hp == after, "no repeat on floor")
	player.global_position = START + Vector3.UP * 16.
	await _frames(49)
	_check(player.velocity.y < -10., "fall before relocation")
	player.global_position = START
	await _frames(8)
	_check(player.hp == after and player.is_on_floor(), "warp discards incoming velocity")
	player.damage(25., INF)
	var wounded := player.hp
	_check(wounded == after - 25., "direct damage still applies")
	player.global_position = START + Vector3.UP * 16.
	await _frames(95)
	_check(player.alive and player.is_on_floor() and player.hp == wounded, "high fall preserves remaining health")
	player.damage(player.hp, INF)
	_check(not player.alive, "lethal direct damage")
	player.respawn(START, true)
	await _frames(10)
	_check(player.alive and player.hp == player.max_hp and player.effort.stamina == 100. and not player.prone, "respawn reset")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file") + 1]
	_rates()
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	AsterArt.collider(game, Vector3(16., .4, 16.), Vector3(0, 79.8, 0), AsterArt.SOLID)
	player = game.player
	player.respawn(START, true)
	await _frames(12)
	await _posture()
	await _edge()
	player.weapons.issue(player.Kind.RIFLE)
	player.clear_aim()
	await _cover()
	await _platforms()
	await _falls()
	current_scene = null
	game.free()
	# The ambient loop is mixed on another thread, even with dummy audio.
	for tick in 8:
		await process_frame
		OS.delay_msec(15)
	print("ASTER SOLDIER checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))
