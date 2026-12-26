extends SceneTree

# --script tests/rack_view.gd -- --automated [--capture-dir DIR] [--wide]
var game: Node3D
var player: AsterPlayer
var captures := ""
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _wait(count: int) -> void:
	for tick in count:
		await physics_frame


func _capture(label: String) -> void:
	if captures.is_empty():
		return
	for frame in 5:
		await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size, "resolution %s" % image.get_size())
	_check(image.save_png(captures.path_join(label + ".png")) == OK, label)


func _sweep(rack: Node3D, reach: float, stage: String) -> void:
	var pose := player.global_transform
	for z in [-8.6155, -9.573, -10.5305]:
		player.global_position = Vector3(2.44, 7.116, z)
		_check(rack.can_use(player.eye, reach), "both cells and seam usable " + stage + str(z))
		_check(AsterRedCanyonDepot.ISSUE_ZONE.has_point(game.to_local(player.global_position)), "stock access " + stage)
		var rear := AsterArt.ray(game.get_world_3d(), Vector3(-2.,8.42,z), Vector3(.5,8.42,z), AsterArt.SOLID)
		_check(not rear.is_empty() and AsterArt.hit_target(rear.collider) != rack, "outside wall intact " + stage)
		for y in [7.64, 8.44, 9.31]:
			# Start below the canopy on the wall side of the overhead loader (X=.9495).
			var hit := AsterArt.ray(game.get_world_3d(), Vector3(.9,y,z), Vector3(-1.,y,z), AsterArt.SOLID)
			if not hit.is_empty() and AsterArt.hit_target(hit.collider) != rack:
				printerr("Unexpected surface ", hit.collider.get_path(), " at ", hit.position)
			_check(not hit.is_empty() and AsterArt.hit_target(hit.collider) == rack
				and absf(hit.position.x - rack.anchor().x) < .002, "no protruding carrier " + stage + str(Vector2(y,z)))
	player.global_transform = pose

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		printerr("Use --automated to isolate player input.")
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-rack-%d.cfg" % OS.get_process_id())
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		captures = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(captures)
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72., true)
	await _wait(5)
	var rack: Node3D = game.weapon_rack
	var reach: float = game.balance.use_range
	for key in ["carbine","sniper","launcher","lmg","shotgun","knife","frag","pulse"]:
		_check(rack.has_node(key), key)
	_factory(rack)
	var local_rack := rack.global_transform.affine_inverse()
	_check(not rack.get_node("launcher").has_node("Round"), "no spare round in the niche")
	var tube := rack.get_node("launcher/Body") as MeshInstance3D
	var shell := local_rack * tube.global_transform * tube.get_aabb()
	for part: MeshInstance3D in rack.get_node("knife").find_children("*", "MeshInstance3D", true, false):
		var bounds := local_rack * part.global_transform * part.get_aabb()
		_check(bounds.end.y < shell.position.y and bounds.position.x > -rack.SIZE.x * .5, "K-9 clear of tube and side panel")
	var inset := local_rack * rack.get_node("WallMounts").global_transform * rack.get_node("WallMounts").get_aabb() as AABB
	_check(inset.size.x > 3.30 and rack.anchor().x < -.08, "two bays, inside structural face")
	for part: MeshInstance3D in rack.find_children("*", "MeshInstance3D", true, false):
		var bounds := local_rack * part.global_transform * part.get_aabb()
		_check(bounds.position.x > -1.662 and bounds.end.x < 1.662
			and bounds.position.z >= -.001 and bounds.end.z <= rack.SIZE.z + .001,
			"inside the wall " + str(part.name))
	player.global_position = Vector3(2.44, 7.116, -9.573)
	player.rotation.y = PI*.5
	player.eye.rotation.x = -.098
	await _wait(8)
	_check(rack.can_use(player.eye, reach), "front interaction")
	player.interaction.refresh()
	_check(player.interaction.usable == rack and player.interaction.aimed == rack, "actual E interaction target")
	_check(not rack.can_use(player.eye, .5), "too far")
	_check(AsterRedCanyonDepot.ISSUE_ZONE.has_point(game.to_local(player.global_position)), "still in issue zone")
	await _capture("rack")
	player.rotation.y = -PI*.5
	_check(not rack.can_use(player.eye, reach), "turned away")
	player.rotation.y = PI*.5
	game.hud.hide()
	player._weapon_slot.hide()
	await _capture("rack-detail")
	if not captures.is_empty():
		var started := Time.get_ticks_usec()
		for frame in 30:
			await RenderingServer.frame_post_draw
		print("Rack close-up, mean wall time ms per frame (30 rendered frames): ", (Time.get_ticks_usec() - started)/30000.)
	_sweep(rack, reach, "base")
	for path in AsterSupply.Path.size():
		for level in game.warehouse.level_cap(path):
			_check(game.warehouse.apply_upgrade(path), "upgrade %d" % path)
			if path == AsterSupply.Path.CAPACITY:
				await _wait(3)
				_sweep(rack, reach, "capacity %d" % (level + 1))
				if level == 2:
					await _capture("rack-rank3")
	game.daylight.set_clock(384., true)
	await _wait(7)
	_check(rack.can_use(player.eye, reach), "max rank")
	await _capture("rack-max")
	_sweep(rack, reach, "max")
	player.position = Vector3(1.7, 7.12, -6.94)
	player.rotation.y = .639
	player.eye.rotation.x = -.077
	await _wait(6)
	_check(rack.can_use(player.eye, reach), "accessible from the entrance at full capacity")
	await _capture("rack-door")
	player.position = Vector3(.37, 7.12, -7.08)
	player.rotation.y = .325
	player.eye.rotation.x = -.235
	await _wait(6)
	await _capture("rack-side")
	var hit := AsterArt.ray(game.get_world_3d(), Vector3(1.56, 8.5, -6.67), Vector3(1.56, 8.5, -12.21), AsterArt.SOLID)
	_check(hit.is_empty(), "central aisle")
	player.position = Vector3(1.9, 7.12, -8.616)
	player.rotation.y = PI*.5
	await _wait(5)
	_check(not player.test_move(player.global_transform, Vector3.LEFT*1.52), "former locker footprint is clear")
	_check(player.test_move(player.global_transform, Vector3.LEFT*2.15), "wall stops player at the recessed rack")
	_check(not player.test_move(player.global_transform, Vector3.FORWARD*2.), "free passage to counter")
	var transform := rack.global_transform
	current_scene = null
	game.free()
	var review := load("res://scenes/map_review.tscn").instantiate() as AsterOutpost
	root.add_child(review)
	current_scene = review
	await _wait(3)
	_check(review.weapon_rack.global_transform.is_equal_approx(transform), "same assembly in map review")
	_factory(review.weapon_rack)
	var camera := get_root().get_camera_3d()
	camera.global_position = Vector3(2.44, 8.67, -8.6155)
	camera.look_at(review.weapon_rack.anchor())
	_check(review.weapon_rack.can_use(camera, reach), "same collider in map review")
	current_scene = null
	review.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER RACK ",checks," checks, ",failures," failures")
	quit(int(failures > 0))

func _factory(rack: Node3D) -> void:
	var local := rack.global_transform.affine_inverse()
	var mounts := {"carbine": 6, "sniper": 8, "launcher": 6, "lmg": 12, "shotgun": 4}
	for key: String in mounts:
		var gun := rack.get_node(key) as Node3D
		var layers := gun.find_children("*", "MeshInstance3D", true, false)
		_check(gun.has_node("Mark") and gun.find_children("*_R*", "MeshInstance3D", true, false).is_empty(), key + " integral markings")
		_check(gun.get_node_or_null("Trigger") is MeshInstance3D and gun.has_node("Trigger/TriggerPad"), key + " trigger and finger contact")
		_check(layers.size() == mounts[key], key + " factory assembly")
		for layer: MeshInstance3D in layers:
			var box := local * layer.global_transform * layer.get_aabb()
			_check(layer.visible and layer.visibility_range_end == rack.RANGE_END, key + " same visibility range " + layer.name)
			_check(absf(box.position.x) < rack.SIZE.x * .5 and absf(box.end.x) < rack.SIZE.x * .5 and box.position.y >= 0. and box.end.y <= rack.SIZE.y, key + " modules inside niche " + layer.name)
		if key == "carbine":
			_check(gun.get_node("WindowGlass").visible and gun.has_node("Optic") and not gun.has_node("Foregrip"), "factory window")
