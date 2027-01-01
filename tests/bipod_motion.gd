extends SceneTree
# --fixed-fps 60 --script tests/bipod_motion.gd -- --automated [--capture-dir DIR] [--wide]

const GAME := preload("res://scenes/outpost.tscn")
const Catalog := preload("res://scripts/weapon_tuning.gd")
const Kind := Catalog.Kind
const Mode := preload("res://scripts/operator_view.gd").Mode

const TERRACE := Vector3(-14.5, 7.0117, 6.75)
const DECK := Vector3(32.83, 16.193, 3.28)
const SCOUT_CRADLE := Vector3(31.3, 16.193, 3.28)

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

func _capture(label: String, side: bool) -> void:
	if output.is_empty():
		return
	# Keep the side view on the same physics tick as the normal game camera.
	var current := root.get_camera_3d()
	var reverse: Camera3D
	var hud_visible: bool = game.hud.visible
	if side:
		if player.scoped() or not player.view.third:
			return
		reverse = Camera3D.new()
		game.add_child(reverse)
		reverse.cull_mask = player.view.chase.cull_mask
		reverse.fov = 43.
		reverse.global_position = player.to_global(Vector3(-1.21, .71, -1.35))
		reverse.look_at(player.to_global(Vector3(0, .34, -.45)))
		reverse.make_current()
		reverse.force_update_transform()
		game.hud.hide()
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	if side:
		_check(image.get_pixel(image.get_width() / 2, image.get_height() / 2).get_luminance() != image.get_pixel(10, image.get_height() / 2).get_luminance(), "side camera clear " + label)
		current.make_current()
		game.hud.visible = hud_visible
		reverse.free()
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
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72., true)
	player = game.player
	await _frames(5)
	for mode in [Mode.FIRST, Mode.FOLLOW]:
		await _free_rifle(mode)
		if mode == Mode.FOLLOW:
			await _free_rifle(mode, true)
		for id in [Kind.SNIPER, Kind.LMG]:
			await _cycle(id, mode)
			if mode == Mode.FOLLOW:
				await _cycle(id, mode, true)
	await _interrupt()
	current_scene = null
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(15)
	print("ASTER BIPOD checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))

func _prepare(id: int, mode: int, blocked := false) -> void:
	player.weapons.issue(id)
	player.clear_aim()
	player.global_position = (DECK if mode == Mode.FOLLOW else TERRACE) + Vector3.UP * .014
	player.rotation.y = PI
	player.eye.rotation.x = 0.
	player.velocity = Vector3.ZERO
	player.view.select(mode)
	player._set_stance(false, true)
	await _frames(54)
	_check(player._legs_clear(player.global_transform), "prone footprint fits between rails")
	_check(player.view.third == (mode == Mode.FOLLOW), "starting camera")
	if blocked:
		# Reproduce the original forced prone position. The scout supports
		# now block the leg sweep and the chase boom on the centreline.
		player.global_position = SCOUT_CRADLE + Vector3.UP * .014
		await _frames(54)
		_check(not player._legs_clear(player.global_transform), "scout cradle obstructs prone footprint")
		_check(player.view.mode == Mode.FOLLOW and not player.view.third and player.eye.current, "obstructed chase falls back to eye")
	_check(not player.bipod.active and player.bipod._blend == 0., "starts folded")

func _contact(feet: PackedVector3Array, label: String) -> void:
	var rest := player.bipod
	_check(rest.active and feet.size() == 2 and rest.feet == feet, "fixed supports " + label)
	if player.scoped():
		return
	for i in feet.size():
		var target := feet[i] + Vector3.UP * .0125
		_check(rest._shoes[i].global_position.distance_to(target) < .001, "shoe %d " % i + label)

func _free_rifle(mode: int, blocked := false) -> void:
	await _prepare(Kind.RIFLE, mode, blocked)
	var rest := player.bipod
	var side := mode == Mode.FOLLOW and not blocked
	var label := "rifle-" + ("cradle" if blocked else ("side" if side else "eye"))
	for leg in rest._legs:
		_check(leg.get_node_or_null(str(Kind.RIFLE)) == null, "no A-02 strut " + label)
	Input.action_press(&"aim")
	var free := true
	for frame in 48:
		await physics_frame
		free = free and not rest.active and not rest._tracking and rest._blend == 0. and rest.grip == 0. \
			and not rest.root.visible and rest.feet.is_empty() and rest._trusses.is_empty() and rest.hint.is_empty()
	_check(free and player.aim_amount == 1., "free aim " + label)
	_check(player.view.third == side, "aim camera " + label)
	game.hud._update()
	_check(not game.hud._rest.visible, "no rest prompt " + label)
	_capture(label + "-aim", side)
	player._shot_timer = 0.
	player.fire_rifle()
	_check(player._recoil > 0. and player._view_kick > 0., "unsupported impulse " + label)
	Input.action_release(&"aim")
	await _frames(24)

func _cycle(id: int, mode: int, blocked := false) -> void:
	await _prepare(id, mode, blocked)
	var side := mode == Mode.FOLLOW and not blocked
	var label := "%s-%s" % [Catalog.IDS[id], "cradle" if blocked else ("side" if side else "eye")]
	var hand := player.weapon_view._support
	var carry := hand.position
	var rest := player.bipod
	_capture(label + "-0-ready", side)
	Input.action_press(&"aim")
	var first := 0
	var settled := 0
	var raised: Vector3
	var feet: PackedVector3Array
	var machine := id == Kind.LMG
	var deploy := 45 if machine else 22
	var fold := 33 if machine else 20
	for frame in range(1, deploy+9):
		var previous := rest._blend
		await physics_frame
		_check(rest._blend >= previous and rest._blend - previous < .12, "smooth unfold %s %d" % [label, frame])
		if first == 0 and rest._blend > 0.:
			first = frame
		if settled == 0 and rest._blend == 1.:
			settled = frame
		if frame == 12:
			raised = player._weapon_slot.position
			_check(hand.position.z < carry.z - .08, "left hand reaches the catch " + label)
		if frame == deploy-3:
			_check(rest.active and rest._blend > 0. and rest._blend < 1., "deploying " + label)
			_check(player.scoped() == (id == Kind.SNIPER and not side), "optic " + label)
			_check(player.view.third == (side and not player.scoped()), "aim camera " + label)
		if frame == deploy+4:
			feet = rest.feet.duplicate()
			game.hud._update()
			_check(game.hud._rest.visible and game.hud._rest.text == "СОШКИ", "supported HUD " + label)
			_check(hand.position.is_equal_approx(carry), "support grip restored " + label)
		if frame >= deploy+4:
			_contact(feet, label)
		if frame in [7, 11, 15, 26]:
			_capture(label + "-1-down-%02d" % frame, side)
	_check(first > 0 and absi(settled-first+1-deploy) <= 1, "unfold time " + label)
	if not player.scoped():
		_check(player._weapon_slot.position.distance_to(raised) > .001, "weapon settles after ADS " + label)
	var yaw := player.rotation.y
	player.look(Vector2(50., -8.))
	await _frames(3)
	if blocked:
		_check(absf(angle_difference(player.rotation.y, yaw)) < .001, "no pivot through scout support " + label)
		_check(player.eye.current and not player.view.third, "safe aim beside scout " + label)
	else:
		_check(absf(angle_difference(player.rotation.y, yaw)) > .001, "pivot " + label)
	_contact(feet, label)
	player.look(Vector2(-50., 8.))
	await _frames(3)
	Input.action_release(&"aim")
	if id == Kind.LMG:
		await _frames(16)
		_contact(feet, label + " survey")
		_check(player.aim_amount == 0. and player.eye.fov == (player._balance.hip_fov if side else player.EYE_FOV), "open field " + label)
		var ready := player._weapon_slot.position
		player.look(Vector2(160., -24.))
		await _frames(4)
		_contact(feet, label + " sector")
		Input.action_press(&"aim")
		for tick in 14:
			await physics_frame
			_contact(feet, label + " re-aim")
			_check(rest._blend == 1. and rest.grip == 0., "no second setup " + label)
		_check(player._weapon_slot.position.distance_to(ready) > .05, "stock to cheek " + label)
		Input.action_release(&"aim")
		await _frames(14)
		Input.action_press(&"left")
	var folded := 0
	for frame in range(1, fold+5):
		var previous := rest._blend
		await physics_frame
		_check(not rest.active and rest._blend <= previous and previous - rest._blend < .12, "smooth fold %s %d" % [label, frame])
		if folded == 0 and rest._blend == 0.:
			folded = frame
		if frame == 5:
			_check(rest.offset.y > .025 and rest.offset.z > (.005 if machine else .02), "unload pads and draw back " + label)
		if frame in [5, 9, 12, 22]:
			_capture(label + "-2-up-%02d" % frame, side)
	Input.action_release(&"left")
	_check(absi(folded-fold) <= 1, "fold time " + label)
	_check(player.view.third == side, "camera restored " + label)
	if id == Kind.LMG:
		for leg_name in ["LegL", "LegR"]:
			var arm := player.weapon_view._model.get_node(leg_name) as Node3D
			_check(arm.transform.is_equal_approx(Transform3D.IDENTITY), "truss locked back against barrel")
	print("BIPOD ", label, " start=", first, " settled=", settled, " folded=", folded)

func _interrupt() -> void:
	await _prepare(Kind.LMG, Mode.FIRST)
	var rest := player.bipod
	Input.action_press(&"aim")
	await _frames(12)
	var partial := rest._blend
	var before := player._weapon_slot.position
	var fov := player.eye.fov
	Input.action_release(&"aim")
	await _frames(1)
	_check(not rest.active and partial < 1. and rest._blend > 0. and rest._blend < partial, "early reversal")
	_check(player._weapon_slot.position.distance_to(before) < .09 and absf(player.eye.fov - fov) < 6., "no snap on reversal")
	await _frames(23)
	_check(rest._blend == 0., "cancelled before touchdown")
	Input.action_press(&"aim")
	await _frames(52)
	_check(rest.active and rest._blend == 1., "redeploy after cancellation")
	var pads := rest.feet.duplicate()
	for index in 2:
		var arm: Node3D = rest._trusses[index]
		_check(not arm.transform.is_equal_approx(Transform3D.IDENTITY), "M-75 truss rotates")
	_contact(pads, "M-75")
	var shake := AsterSettings.barrage_shake
	AsterSettings.barrage_shake = 0.
	player.barrage_jolt(1.)
	var seat := player._weapon_slot.position
	var grip := player.weapon_view._grip.global_position
	player.fire_rifle()
	_check(player._recoil > 0. and player._view_kick == 0., "supported impulse")
	await _frames(1)
	_check(rest._recoil.x > .003 and player.weapon_view._grip.global_position.distance_to(grip) > .0005, "stock and grip recoil together")
	_check(player.eye.h_offset == 0. and player.eye.v_offset == 0., "no simulated camera shake")
	AsterSettings.barrage_shake = shake
	_contact(pads, "impulse")
	await _frames(12)
	_check(player._weapon_slot.position.distance_to(seat) < .001, "settled stock")
	player.reload_rifle()
	await _frames(5)
	_check(player.reload_left > 0. and rest.active and rest._blend == 1., "R retains rest")
	await _frames(20)
	_check(player.reload_left > 0. and rest.active and rest.feet == pads, "R holds both pads")
	player._advance_reload(player.reload_left)
	player.magazine = 1
	player.fire_rifle()
	await _frames(9)
	_check(player.reload_left > 0. and rest.active and rest.feet == pads, "automatic reload retains rest")
	rest.release(true)
	await _frames(36)
	_check(not rest.active and rest._blend == 0., "forced release while held")
	Input.action_release(&"aim")
	await _prepare(Kind.LMG, Mode.FIRST)
	Input.action_press(&"aim")
	await _frames(52)
	_check(rest.active and rest.feet.size() == 2, "mounted before swap")
	player.weapons.issue(Kind.RIFLE)
	game.hud._update()
	_check(not game.hud._rest.visible and not rest.root.visible and not rest.active and rest.feet.is_empty(), "A-02 clears mount immediately")
	await _frames(52)
	_check(not rest.active and rest._blend == 0. and not rest.root.visible and rest.hint.is_empty(), "A-02 stays free with aim held")
	Input.action_release(&"aim")
