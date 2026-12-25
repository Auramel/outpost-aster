extends SceneTree

const PLATES := ["reaper", "burrower", "starbreaker", "thunderwing", "leviathan", "stormcaller", "scavenger"]
var folder: String
var failed := 0
var saved := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--capture-dir" not in args or "--automated" not in args:
		quit(2)
		return
	folder = args[args.find("--capture-dir") + 1]
	DirAccess.make_dir_recursive_absolute(folder)
	AsterSettings.config_path = folder.path_join("anubis.cfg")
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	root.content_scale_size = Vector2i(3440, 1440) if "--wide" in args else Vector2i(1920, 1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	var game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	await physics_frame
	game.process_mode = Node.PROCESS_MODE_DISABLED
	game.hud.hide()
	game.player.hide()
	game.daylight.set_clock(87.0, true)
	var camera := Camera3D.new()
	camera.fov = 46.0
	root.add_child(camera)
	camera.make_current()
	var floor_point := Vector3(3.0, AsterTerrain.surface_height(3, 54), 54)
	for family in PLATES:
		var actor := (load("res://assets/art/models/anubis/" + family + ".glb") as PackedScene).instantiate() as Node3D
		root.add_child(actor)
		var animator: AnimationPlayer
		var players := actor.find_children("*", "AnimationPlayer", true, false)
		if players.is_empty():
			failed += 1
			actor.free()
			continue
		animator = players[0]
		print("PLATE ", family, " ", animator.get_animation_list())
		if not animator.has_animation(family):
			failed += 1
			actor.free()
			continue
		animator.play(family)
		animator.pause()
		animator.seek(.26, true)
		var bounds := AABB()
		for piece: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
			var box := piece.global_transform * piece.get_aabb()
			bounds = bounds.merge(box) if bounds.has_volume() else box
		if not bounds.has_volume():
			failed += 1
			actor.free()
			continue
		actor.position = floor_point - Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)
		# Skinned bounds include root travel. Use the authored ground datum
		# for the emergence clip and bury the lower lip of the tunnel.
		if family != "thunderwing":
			actor.position.y = floor_point.y
		if family == "leviathan":
			actor.rotation.x = .27
			actor.position.y -= .61
		if family == "thunderwing":
			actor.position.y += 6.0
		var center := actor.position + bounds.get_center()
		if family in ["burrower", "leviathan"]:
			center.y = floor_point.y + (1.85 if family == "leviathan" else .62)
		var reach := maxf(bounds.size.y * 1.94, bounds.size.length() * .93)
		camera.position = center + Vector3(.65, -.27 if family == "thunderwing" else .25, -1.0).normalized() * reach
		camera.look_at(center)
		if "--reel" in args:
			for frame in 96:
				animator.seek(frame / 24., true)
				await RenderingServer.frame_post_draw
				if root.get_texture().get_image().save_jpg(folder.path_join("%04d.jpg" % saved), .94) != OK:
					failed += 1
				saved += 1
			actor.free()
			continue
		for index in 2:
			animator.seek([1.13 if family == "burrower" else .26, 1.78][index], true)
			await _capture(family + str(index))
		actor.free()
	camera.position = floor_point + Vector3(1.0, 5.0, -6.0)
	camera.look_at(floor_point)
	await _capture("site0")
	game.dust.history.mark(floor_point, 2.8)
	game.dust.history.mark(floor_point + Vector3(2, 0, .8), 1.35, true)
	game.dust.history.tick(.5, game.daylight)
	await _capture("site1")
	game.dust.history.deposited = 1.0
	game.dust.history.tick(.5, game.daylight)
	await _capture("site2")
	current_scene = null
	game.free()
	camera.free()
	print("ANUBIS failures=", failed)
	quit(int(failed != 0))

func _capture(label: String) -> void:
	for frame in 6:
		await RenderingServer.frame_post_draw
	var buffer := root.get_texture().get_image()
	print(label, " buffer=", buffer.get_size(), " requested=", root.content_scale_size)
	if buffer.get_size() != root.content_scale_size or buffer.save_jpg(folder.path_join(label + ".jpg"), .94) != OK:
		failed += 1
