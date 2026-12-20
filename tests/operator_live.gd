extends SceneTree
# Godot --headless --fixed-fps 60 --script tests/operator_live.gd -- --automated

const Kind := preload("res://scripts/weapon_tuning.gd").Kind
const Config := preload("res://scripts/operator_config.gd")
const Path := AsterPlayerTuning.Path
var game: Node
var player: AsterPlayer
var checks := 0
var failures := 0
var capture_dir := ""


func _initialize() -> void:
	_run.call_deferred()


func _check(success: bool, label: String) -> void:
	checks += 1
	if not success:
		failures += 1
		printerr("FAIL ", label)


func _frames(count := 3) -> void:
	for i in count:
		await physics_frame


func _capture(label: String) -> void:
	if capture_dir.is_empty():
		return
	for i in 4:
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(capture_dir.path_join(label + ".png"))


func _measure(label: String) -> void:
	if capture_dir.is_empty():
		return
	for i in 12:
		await RenderingServer.frame_post_draw
	var start := Time.get_ticks_usec()
	for i in 36:
		await RenderingServer.frame_post_draw
	var micros := Time.get_ticks_usec() - start
	print("METAL ", label, " ", root.get_texture().get_size(), " 36 frames %.1f FPS, %.2f ms" % [
		36000000. / micros, micros / 36000.])


func _angle(label: String, local_eye: Vector3, local_target: Vector3) -> void:
	if capture_dir.is_empty():
		return
	var current := root.get_camera_3d()
	var reverse := Camera3D.new()
	game.add_child(reverse)
	reverse.cull_mask = player.view.chase.cull_mask
	reverse.fov = 43.
	reverse.global_position = player.to_global(local_eye)
	reverse.look_at(player.to_global(local_target))
	reverse.make_current()
	game.hud.hide()
	await _capture(label)
	game.hud.show()
	current.make_current()
	reverse.queue_free()


func _warp(spot: Vector3, yaw := PI) -> void:
	player.clear_aim()
	player.global_position = spot + Vector3.UP * .014
	player.rotation.y = yaw
	player.eye.rotation.x = 0.
	player.velocity = Vector3.ZERO
	await _frames(5)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() != "headless" and args.has("--capture-dir"):
		capture_dir = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(capture_dir)
		if args.has("--hd"):
			root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
			root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
			root.content_scale_size = Vector2i(1920, 1080)
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player = game.player
	await _frames(5)
	await _body()
	await _shelter()
	await _rests()
	await _emplacements()
	await _support_loss()
	print("ASTER OPERATOR checks=", checks, " failures=", failures)
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	quit(int(failures != 0))


func _view_key(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _frames(2)


func _check_views() -> void:
	var view := player.view
	var direction := player.eye.global_basis
	var rounds := player.magazine
	var stats: bool = game.hud._fps.visible
	await _view_key(KEY_F3)
	await _frames(14)
	_check(view.orbiting and view.chase.current and game.hud._fps.visible == stats, "F3 opens orbit without toggling FPS")
	var initial := view.chase.global_position
	player.look(Vector2(2.42, -.14) / player.sensitivity)
	await _frames(15)
	_check(player.eye.global_basis.is_equal_approx(direction) and view.chase.global_position.distance_to(initial) > 2.,
		"orbit changes the viewpoint without rotating the weapon")
	_check(view.chase.global_basis.z.dot(direction.z) < -.45 and view.body.model.is_visible_in_tree(), "orbit sees operator from front")
	await _capture("02-orbit")
	Input.action_press(&"fire")
	await _frames(9)
	_check(not view.inspecting and view.third and rounds == player.magazine and not player._firing_visual, "exit orbit without shooting")
	Input.action_release(&"fire")
	await _frames()
	await _view_key(KEY_F3)
	Input.action_press(&"aim")
	await _frames(4)
	_check(not view.inspecting and view.third and player.aim_amount > 0., "aim restores shoulder camera")
	Input.action_release(&"aim")
	await _frames(14)
	await _view_key(KEY_F1)
	_check(player.eye.current and not view.requested and not view.body.model.visible, "F1 restores first person")
	await _view_key(KEY_F1)
	_check(player.eye.current and not view.requested, "F1 does not toggle")
	await _view_key(KEY_F3)
	Input.action_press(&"fire")
	await _view_key(KEY_F2)
	_check(view.chase.current and view.third and not view.inspecting, "F2 restores shoulder from orbit")
	_check(rounds == player.magazine, "simultaneous click and F2 leave the magazine untouched")
	Input.action_release(&"fire")
	await _frames()
	await _view_key(KEY_V)
	_check(player.eye.current and not view.requested, "V still returns to first person")
	await _view_key(KEY_V)
	_check(view.third and not view.inspecting, "V still selects shoulder view")


func _body() -> void:
	await _warp(Vector3(31.3, 16.193, 5.96))
	_check(player.eye.current and not player.view.requested, "first person on entry")
	await _measure("visor")
	await _capture("01-visor")
	await _view_key(KEY_F2)
	_check(player.view.third and not player.view.inspecting, "F2 selects shoulder camera")
	await _frames()
	var body := player.view.body
	_check(player.view.chase.current and body.model.visible and body.skeleton.get_bone_count() == 19, "rig in chase mode")
	_check((player.view.chase.cull_mask & player._support_hand.layers) == 0, "no duplicate sleeves")
	var finger := body.skeleton.find_bone("TipsL")
	var first := body.skeleton.get_bone_pose(finger)
	for frame in 20:
		player.view.tick(0.)
	_check(first.is_equal_approx(body.skeleton.get_bone_pose(finger)), "finger rotation does not accumulate")
	await _measure("third")
	await _capture("02-third")
	await _check_views()
	await _angle("02-front", Vector3(-1.3,1.53,-1.62), Vector3(0,1.1,-.17))
	for rank in range(6):
		if rank:
			player.operator_tuning.apply_upgrade(Path.ARMOR)
		player.view.tick(.1)
		for index in range(1, 6):
			var part := body.model.find_child("Rank%d" % index, true, false) as Node3D
			_check(part.visible == (rank >= index), "visible armor rank %d part %d" % [rank, index])
		await _capture("03-rank-%d" % rank)
		await _angle("03-armor-%d" % rank, Vector3(-1.06,1.58,-1.23), Vector3(0,1.23,-.17))
	Input.action_press(&"crouch")
	await _frames(19)
	player.view.tick(.1)
	_check(player.crouching and body.skeleton.get_bone_global_pose(body._bones.Pelvis).origin.y < .56, "crouched IK")
	await _capture("04-crouch")
	await _angle("04-legs",Vector3(1.7,.67,-.38),Vector3(0,.52,-.1))
	Input.action_release(&"crouch")
	await _frames(24)
	Input.action_press(&"jump")
	await _frames(5)
	Input.action_release(&"jump")
	player.view.tick(.1)
	_check(body._airborne > .5, "jump")
	await _frames(65)
	for kind in [Kind.SNIPER, Kind.SHOTGUN, Kind.LAUNCHER, Kind.LMG, Kind.RIFLE]:
		player.weapons.issue(kind)
		await _frames()
		player.view.tick(.1)
		_check(player.weapons.primary == kind and player.view.third, "third person primary %d" % kind)
		player.magazine -= 1
		player.reload_rifle()
		player._advance_reload(player._reload_duration * .52)
		player._update_aim(.1, false)
		player.view.tick(.1)
		_check(player.reload_left > 0. and body.skeleton.get_bone_global_pose(body._bones.HandL).is_finite(), "magazine IK %d" % kind)
		await _capture("05-reload-%d" % kind)
		await _angle("05-side-%d" % kind, Vector3(-1.38,1.35,-.66),Vector3(0,1.27,-.23))
		player._advance_reload(5.)
	for slot in [2, 3, 4, 5, 6, 1]:
		player.set_tool(slot)
		player.view.tick(.1)
		_check(player.tool == slot and player.view.third, "third person tool %d" % slot)
		await _capture("06-tool-%d" % slot)
		await _angle("06-grip-%d" % slot, Vector3(1.17,1.5,-1.),Vector3(0,1.27,-.23))
	player.set_remote(true)
	player.view.tick(.1)
	_check(body.model.is_visible_in_tree() and not player._weapon_slot.visible, "remote operator")
	player.set_remote(false)
	player.view.tick(.1)
	_check(player._weapon_slot.visible and player.view.chase.current, "return from console")
	var wall := AsterArt.collider(game, Vector3(2., 2., .1), player.global_position + Vector3(0, 1., -.51), AsterArt.SOLID)
	await _frames(2)
	player.view.tick(.1)
	_check(player.eye.current and not player.view.third and not body.model.visible, "near wall retracts chase")
	await _view_key(KEY_F3)
	_check(player.view.inspecting and not player.view.orbiting and player.eye.current, "orbit cannot cross a close wall")
	wall.queue_free()
	await _frames()
	player.view.tick(.1)
	_check(player.view.orbiting, "orbit resumes after wall clears")
	await _view_key(KEY_F2)
	_check(player.view.third, "chase resumes in the open")
	# With a vertical strip crossing the muzzle but not the offset camera,
	# the trace must stop against it on the player's side.
	player.set_physics_process(false)
	var muzzle := player._rifle.to_global(player.MUZZLE)
	var blocker := AsterArt.collider(game, Vector3(.28, .42, .04), player.eye.global_position.lerp(muzzle, .72), AsterArt.SOLID)
	await _frames()
	player._shot_timer = 0.
	player.fire_rifle()
	var bullet: AsterBallistics.Round = game.ballistics._rounds.back()
	_check(bullet.launch.z < blocker.global_position.z and bullet.launch.z > player.eye.global_position.z
		and not bullet.operator_visible, "chase obstruction launch")
	game.ballistics.tick(.05)
	_check(not game.ballistics._rounds.has(bullet), "projectile caught by cover")
	blocker.queue_free()
	player.set_physics_process(true)
	player.view.toggle()
	_check(player.eye.current and player._support_hand.layers == AsterModels.VIEWMODEL_LAYER, "hands restored")


func _shelter() -> void:
	var state := player.weather
	var open := Vector3(31.3, 16.193, 5.96)
	for spot: Vector3 in [AsterCommandLift.CENTER, game.field_hospital.global_position,
			Vector3(1.13, 7.02, -9.56), AsterCommandLift.LIFT_BASE]:
		player.global_position = spot
		_check(state.roof(player), "roof at %s" % spot)
	await _warp(open)
	_check(not state.roof(player), "open drone deck")
	var cable := AsterArt.collider(game, Vector3(2., .03, .04), open + Vector3.UP * 2.6, AsterArt.SOLID)
	await _frames()
	_check(not state.roof(player), "thin cable")
	cable.queue_free()
	var before := player.hp
	player.set_remote(true)
	game.daylight._storm_left = 4.
	await _frames(64)
	_check(is_equal_approx(player.hp, before - Config.STORM_DAMAGE), "storm hits body in remote mode through armor V")
	player.set_remote(false)
	var canopy := AsterArt.collider(game, Vector3(2., .165, 2.), open + Vector3.UP * 2.6, AsterArt.SOLID)
	await _frames(73)
	_check(state.sheltered and is_equal_approx(player.hp, before - Config.STORM_DAMAGE), "confirmed roof stops damage")
	canopy.queue_free()
	await _frames(19)
	_check(not state.sheltered, "leaving roof")
	player.operator_tuning.apply_upgrade(Path.STORM)
	await _frames(69)
	_check(is_equal_approx(player.hp, before - Config.STORM_DAMAGE) and state.label.contains("ГЕРМО"), "sealed helmet immunity")
	game.daylight._storm_left = 0.
	await _frames()
	_check(state.label.is_empty(), "storm ends")
	await _capture("06-seal-first")


func _rests() -> void:
	for kind in [Kind.RIFLE, Kind.SNIPER, Kind.LMG, Kind.SHOTGUN, Kind.LAUNCHER]:
		player.weapons.issue(kind)
		await _warp(Vector3(-15, 12.324, 5.72))
		Input.action_press(&"aim")
		await _frames(19)
		var capable: bool = kind in [Kind.RIFLE, Kind.SNIPER, Kind.LMG]
		_check(player.bipod.active == capable, "gallery support eligibility %d" % kind)
		if capable:
			_check(player.bipod.feet.size() == 2, "both pads %d" % kind)
			if kind == Kind.LMG:
				_lmg_range()
			player.look(Vector2(1700, 650))
			_check(absf(angle_difference(PI, player.rotation.y)) <= deg_to_rad(Config.BIPOD_YAW)+.001, "sector %d" % kind)
			player.rotation.y = PI
			player.eye.rotation.x = 0.
			player._shot_timer = 0.
			player.fire_rifle()
			_check(player._view_kick == 0. and player._recoil == 0., "no kick %d" % kind)
			await _capture("07-rest-%d" % kind)
			Input.action_press(&"left")
			await _frames(2)
			_check(not player.bipod.active and player.velocity.x > 0., "movement releases %d" % kind)
			Input.action_release(&"left")
		Input.action_release(&"aim")
		await _frames(14)
	player.weapons.issue(Kind.RIFLE)
	player.view.toggle()
	await _warp(Vector3(31.3, 16.193, 7.28))
	Input.action_press(&"aim")
	await _frames(19)
	_check(player.bipod.active and player.view.third, "flight deck height and third person rest")
	await _capture("07-chase-ads")
	await _angle("07-legs",Vector3(-1.81,1.11,-.72), Vector3(0,1.,-.3))
	player.view.toggle()
	Input.action_release(&"aim")
	await _warp(Vector3(31.3, 16.193, 3.28))
	Input.action_press(&"aim")
	await _frames(18)
	_check(not player.bipod.active, "no support in open space")
	Input.action_release(&"aim")
	var ledge := AsterArt.collider(game, Vector3(1.7, .42, .20), player.global_position + Vector3(0, .59, .79), AsterArt.SOLID)
	await _frames()
	Input.action_press(&"aim")
	await _frames(19)
	_check(player.bipod.active, "portable ledge")
	ledge.queue_free()
	await _frames()
	_check(not player.bipod.active, "lost support")
	Input.action_release(&"aim")
	await _frames()



func _lmg_range() -> void:
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = AsterArt.SOLID | AsterArt.ACCESS
	var world := player.get_world_3d()
	var speed: float = AsterBallistics.OPERATOR_SPEEDS[&"lmg"]
	var reach := player.weapons.active().stat(AsterRifleTuning.Path.RANGE)
	var from := player._weapon_slot.to_global(player.weapon_view.muzzle())
	var clear := PackedInt32Array()
	for metres in range(10, 127, 2):
		var target := Vector3(-15, AsterTerrain.surface_height(-15., 6.384 + metres) + .75, 6.384 + metres)
		var aim := AsterBallistics.intercept(from, target, Vector3.ZERO, speed)
		if from.distance_to(aim) <= reach and AsterBallistics.clear_path(world, query, from, aim, speed):
			clear.append(metres)
	print("M75 gallery front ", clear)
	_check(clear.size() > 5, "M75 clear flight paths")


func _trajectories(gun: Node3D, index: int) -> void:
	# Two-metre terrain samples at torso height. Count a reachable sample only
	# if the barrel clears the parapet and the curved flight clears cover.
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = AsterArt.SOLID | AsterArt.ACCESS
	var world := gun.get_world_3d()
	var speed: float = AsterBallistics.OPERATOR_SPEEDS[&"hmg"]
	var total := 0
	var bands: Array[String] = []
	for turn: float in [-40., -20., 0., 20., 40.]:
		gun.fork.rotation.y = deg_to_rad(turn)
		var heading: Vector3 = -gun.fork.global_basis.z
		var distances := PackedInt32Array()
		for metres in range(10, 127, 2):
			var target: Vector3 = gun.global_position + heading * metres
			target.y = AsterTerrain.surface_height(target.x, target.z) + .75
			var start: Vector3 = gun.gun.to_global(gun.MUZZLE)
			var aim := AsterBallistics.intercept(start, target, Vector3.ZERO, speed)
			var pitch := asin(start.direction_to(aim).y)
			if pitch < -deg_to_rad(Config.HMG_DOWN) or pitch > deg_to_rad(Config.HMG_UP):
				continue
			gun.cradle.rotation.x = pitch
			if not gun.clear_bore():
				continue
			start = gun.gun.to_global(gun.MUZZLE)
			aim = AsterBallistics.intercept(start, target, Vector3.ZERO, speed)
			if start.distance_to(aim) <= Config.HMG_RANGE and AsterBallistics.clear_path(world, query, start, aim, speed):
				distances.append(metres)
		total += distances.size()
		bands.append("none" if distances.is_empty() else "%d-%d (%d)" % [distances[0], distances[-1], distances.size()])
	print("HMG ", index, ": ", bands, "  sum ", total)
	_check(total > 30, "clear curved trajectories %d" % index)
	gun.fork.rotation.y = 0.
	gun.cradle.rotation.x = 0.


func _emplacements() -> void:
	_check(player.emplacements.size() == 4, "four emplacements")
	game.recon.flight.buy()
	await _frames()
	for index in player.emplacements.size():
		var gun := player.emplacements[index]
		await _warp(gun.to_global(Vector3(0, 0, 1.65)))
		player.interaction.refresh()
		_check(gun.supported and player.interaction.usable == gun, "reachable gun %d" % index)
		_check("КП-12 «Заслон» ×3" in player.interaction.action_hint(), "3x boarding prompt %d" % index)
		_check(not gun.trigger(true) and not gun.needs_drone_ammo(80), "unattended %d" % index)
		player.interaction.start()
		player.interaction.tick(game.balance.terminal_access_time + .05)
		_check(player.mounted == gun and gun.camera.current, "interact boards %d" % index)
		if not player.mounted:
			continue
		_trajectories(gun, index)
		_check(gun._heat != null, "barrel material %d" % index)
		var stock: int = game.warehouse.stock(gun.AMMO)
		var used: int = gun.load_from_stock()
		_check(used == gun.capacity() and gun.start_drone_reload(10) == 0, "exclusive loading %d" % index)
		_check(not gun.trigger(true) and gun.rounds == 0, "loading prevents fire %d" % index)
		gun._physics_process(Config.HMG_RELOAD)
		_check(gun.rounds + game.warehouse.stock(gun.AMMO) == stock, "finite pool %d" % index)
		var magazine := player.magazine
		player.fire_rifle()
		_check(magazine == player.magazine, "handheld blocked %d" % index)
		gun.look(Vector2(0, 130), player.sensitivity)
		if index == 0:
			await _measure("HMG")
		await _capture("08-emplacement-%d" % index)
		await _angle("08-support-%d" % index,Vector3(-2.28,1.35,-2.62), Vector3(0,.8,-1.67))
		var origin: Vector3 = gun.gun.to_global(gun.MUZZLE)
		var fired: bool = gun.trigger(true)
		_check(fired and gun.rounds == used - 1 and gun._barrel.heat > 0., "live shot %d" % index)
		if fired:
			var round_: AsterBallistics.Round = game.ballistics._rounds.back()
			_check(round_.operator_id == &"hmg" and round_.launch.is_equal_approx(origin)
				and round_.initial_velocity.length() > 179. and round_.damage == Config.HMG_DAMAGE,
				"muzzle and profile %d" % index)
		_check(not gun.trigger(true), "fire interval %d" % index)
		_check(gun.start_drone_reload(10) == 1 and gun.load_from_stock() == 0, "drone partial delivery %d" % index)
		gun._physics_process(Config.HMG_RELOAD)
		_check(gun.rounds == gun.capacity(), "drone keeps capacity %d" % index)
		# Keep the same traverse angle as the original 2x grip inspection.
		gun.look(Vector2(525., 135.), player.sensitivity)
		_check(is_equal_approx(gun.fork.rotation.y, -525. * player.sensitivity / 3.), "3x aim sensitivity %d" % index)
		player.view.tick(.1)
		_check(absf(gun.fork.rotation.y) > .3 and player.view.body.model.visible, "operator follows grips %d" % index)
		await _angle("08-grips-%d" % index,Vector3(-1.78,1.51,-.74),Vector3(0,1.13,-.69))
		gun.leave()
		_check(player.eye.current and not player.mounted and player._weapon_slot.visible, "exit %d" % index)
	var one := player.emplacements[0]
	await _warp(one.to_global(Vector3(0, 0, 1.5)))
	one.board()
	player.damage(100000., INF)
	_check(not player.mounted and not player.alive and not one.occupied, "death clears seat")
	player.respawn(Vector3(31.3, 16.193, 5.96))
	_check(player.eye.current and player._weapon_slot.visible and not player.bipod.active, "respawn resets view")


func _support_loss() -> void:
	var gun := player.emplacements[1]
	await _warp(gun.to_global(Vector3(0,0,1.52)))
	gun.board()
	_check(gun.occupied, "seat before support loss")
	gun.global_position += Vector3.UP * 1.1
	await _frames(3)
	_check(not gun.supported and not gun.occupied and player.eye.current, "lost support releases camera")
