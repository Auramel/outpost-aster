extends SceneTree
# --fixed-fps 60 --script tests/ads_recoil.gd -- --automated [--capture-dir DIR] [--wide]

const GAME := preload("res://scenes/outpost.tscn")
const Catalog := preload("res://scripts/weapon_tuning.gd")
const Kind := Catalog.Kind
const Mode := preload("res://scripts/operator_view.gd").Mode

var game: Node
var player: AsterPlayer
var checks := 0
var failures := 0
var output := ""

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

func _capture(label: String) -> void:
	if output.is_empty():
		return
	# Both frames sample the same physics tick on fast and slow displays.
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size and image.save_jpg(output.path_join(label + ".jpg"), .95) == OK, label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file") + 1]
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		RenderingServer.render_loop_enabled = false
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72., true)
	player = game.player
	player.rotation.y = PI
	player.eye.rotation.x = .035
	await _frames(8)
	for id in Kind.KNIFE:
		await _aimed(id, Mode.FIRST)
		await _aimed(id, Mode.FOLLOW)
	await _shoulder()
	await _burst(Kind.RIFLE)
	await _burst(Kind.LMG)
	current_scene = null
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(15)
	print("ASTER ADS checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

func _ready_gun(id: int, mode: int) -> void:
	if player.weapons.primary != id:
		player.weapons.issue(id)
	if id == Kind.LAUNCHER and player.magazine == 0:
		var reserve := player.reserve
		_check(player.reload_left > 0., "single shot starts tube exchange")
		await _frames(ceili(player.reload_left * 60.) + 2)
		_check(player.magazine == 1 and player.reserve == reserve - 1, "one tube before second camera")
	player.view.select(mode)
	player._shot_timer = 0.
	Input.action_press(&"aim")
	await _frames(18)
	_check(player.aim_amount == 1. and not player.bipod.active, "unsupported aim %d" % id)
	_check(player.view.third == (mode == Mode.FOLLOW), "camera selection %d" % id)
	_check(player.scoped() == (id == Kind.SNIPER and mode == Mode.FIRST), "sniper optic %d" % id)

func _aimed(id: int, mode: int) -> void:
	await _ready_gun(id, mode)
	var label := "%s-%s" % [Catalog.IDS[id], "eye" if mode == Mode.FIRST else "shoulder"]
	var reference := player.eye.rotation.x
	var camera := root.get_camera_3d()
	var axis := -camera.global_basis.z
	var rounds := player.magazine
	var seat := player._weapon_slot.transform
	if mode == Mode.FIRST or id == Kind.RIFLE:
		_capture(label + "-rest")
	Input.action_press(&"fire")
	await _frames(1)
	Input.action_release(&"fire")
	var impulse := player.eye.rotation.x - reference
	_check(rounds == player.magazine + 1 and impulse > .011, "one kick " + label)
	_check(is_equal_approx(impulse, .021 * Catalog.KICK[id] * (1. - player.weapons.active().stat(Catalog.P.RECOIL))), "one cartridge " + label)
	player.fire_rifle()
	_check(player.magazine == rounds - 1 and is_equal_approx(player.eye.rotation.x - reference, impulse), "cooldown " + label)
	await _frames(2)
	player.view.tick(0.)
	_check(-camera.global_basis.z.y > axis.y + .006, "visible camera rise after 33 ms " + label)
	_check(player._weapon_slot.position.distance_to(seat.origin) > .001 and not player._weapon_slot.basis.is_equal_approx(seat.basis), "physical stock movement " + label)
	_check(player._view_kick > .70 * impulse and player._view_kick < impulse, "controlled return " + label)
	if mode == Mode.FIRST or id == Kind.RIFLE:
		_capture(label + "-kick")
	print("ADS ", label, " launch=", rad_to_deg(impulse), " after 33ms=", rad_to_deg(player._view_kick))
	# Countersteering during the kick must not be erased by the recovery.
	player.look(Vector2(0., 6.))
	var steered := player.eye.rotation.x - player._view_kick
	await _frames(31)
	_check(steered < reference and absf(steered - player.eye.rotation.x) < .00001 and player._view_kick == 0.
		and player._recoil == 0., "restores steered pitch " + label)
	Input.action_release(&"aim")
	await _frames(2)

func _shoulder() -> void:
	player.weapons.issue(Kind.RIFLE)
	player.view.select(Mode.FIRST)
	player.clear_aim()
	var glass := player._carbine._glass
	var start := -player.eye.to_local(glass.global_position).z
	var last := player.eye.to_local(glass.global_position)
	for i in 30:
		if i in [0,8]:
			Input.action_press(&"aim")
		if i == 5:
			Input.action_release(&"aim")
		await _frames(1)
		var pane := player.eye.to_local(glass.global_position)
		_check(pane.distance_to(last) < .055, "continuous cheek weld %d" % i)
		if i == 7:
			_check(player.aim_amount > 0. and player.aim_amount < .4, "reverse before seating")
		if i >= 19:
			_check(-pane.z < start and absf(pane.x) < .001 and player.window_mark_alpha() > .99, "eye behind sight")
		last = pane
	Input.action_release(&"aim")
	await _frames(16)

func _burst(id: int) -> void:
	await _ready_gun(id, Mode.FIRST)
	var start := player.magazine
	var reference := player.eye.rotation.x
	Input.action_press(&"fire")
	await _frames(1)
	var single := player._view_kick
	var peak := single
	for i in 40:
		await _frames(1)
		if id == Kind.RIFLE:
			var pane := player._carbine._glass
			var ray := pane.global_transform.affine_inverse() * player.eye.get_camera_transform()
			var cross := ray.origin - ray.basis.z * (ray.origin.z / ray.basis.z.z)
			_check(absf(cross.x) < .023 and absf(cross.y) < .024 and player.window_mark_alpha() > .99, "clear optical axis %d" % i)
		peak = maxf(peak, player._view_kick)
		_check(player.eye.rotation.x > reference + .004, "uncompensated automatic climb %d" % id)
	Input.action_release(&"fire")
	_check(start - player.magazine >= 7 and peak > single * 1.6 and peak < .05, "bounded burst %d" % id)
	print("ADS burst ", Catalog.IDS[id], " peak=", rad_to_deg(peak))
	await _frames(32)
	_check(absf(reference - player.eye.rotation.x) < .00001, "no pitch drift %d" % id)
	Input.action_release(&"aim")
	await _frames(3)
