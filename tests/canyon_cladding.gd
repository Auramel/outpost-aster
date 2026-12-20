extends SceneTree

var game: Node
var failures := 0
var checks := 0

var output := ""
var camera := Camera3D.new()

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)
	else:
		print("PASS ", label)

func _frames(n: int) -> void:
	for i in n:
		await physics_frame

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
		RenderingServer.render_loop_enabled = false
		root.content_scale_size = Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	game = preload("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	game.balance.first_storm_delay = Vector2(10000, 10000)
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(3)
	for site: AsterTurretSite in game.turret_sites:
		if site.can_order() and site.begin():
			site.repair(1e6)
	await _frames(10)
	await _verify()
	current_scene = null
	game.free()
	for frame in 10:
		OS.delay_msec(20)
		await process_frame
	print("DEFENSE checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func _verify() -> void:
	var fort: AsterFortificationTuning = game.fortification_tuning
	var targets: Dictionary = {}
	for wall: AsterStructure in game.walls:
		if String(wall.name) in ["MainWall06","OuterGate","InnerGate","Outwork04"]:
			targets[wall.name] = wall
	targets["core"] = game.core
	for t: AsterTurret in game.turrets:
		var key := "T%d" % (t.tuning.type+1)
		if not targets.has(key):
			targets[key] = t
	targets["T5"] = game.dreadnoughts[0]
	check(targets.size() == 10, "five surfaces and five mounts")
	game.daylight.set_clock(72.)
	game.hud.hide()
	game.add_child(camera)
	camera.fov = 49.
	camera.make_current()
	game.set_physics_process(false)
	game.player.set_physics_process(false)
	for rank in 6:
		if rank:
			for path in fort.path_count():
				check(fort.apply_upgrade(path), "fortification %d, rank %d" % [path,rank])
			for profile: AsterTurretTuning in game.turret_tunings:
				for path in profile.path_count():
					profile.apply_upgrade(path)
		for key in targets:
			var obj: Node3D = targets[key]
			if key != "T5":
				var shield: MeshInstance3D = obj._defense._panels[0]
				check(shield.visible == (rank > 0) and obj._defense._stage == 0 and not shield.get_child_count(), "%s shield %d" % [key,rank])
			await _shoot(obj,"%s-rank%d" % [key,rank])
	for key in targets:
		if key == "T5" or key == "core":
			continue
		var obj: Node3D = targets[key]
		# A previous wall cycle can have taken a mounted weapon down with it.
		obj.repair(1e6)
		var kit = obj._defense
		var nodes := obj.get_child_count()
		var reference: Mesh = kit._panels[0].mesh
		for cycle in 2:
			obj.damage(obj.max_hp*.79,INF)
			check(kit._stage == 3 and kit._panels[0].mesh != reference, "damaged " + key)
			if not cycle:
				await _shoot(obj, key+"-damaged")
			obj.repair(obj.max_hp*.51)
			check(kit._stage == 1, "partial repair " + key)
			obj.repair(1e6)
			check(kit._stage == 0 and kit._panels[0].mesh == reference, "purchased shield retained " + key)
			obj.damage(1e6,INF)
			if not cycle:
				await _shoot(obj, key+"-wreck")
			if obj is AsterStructure:
				check(not obj.blocking and not obj._body_visual.visible, "open breach " + key)
			else:
				check(obj.rebuilding and not obj._complete.visible and obj._wreck.visible, "wreck " + key)
			obj.repair(1e6)
			if obj is AsterStructure:
				obj.tick(.02)
			check(obj.get_child_count() == nodes and kit._panels[0].mesh == reference, "bounded recovery " + key)
	game.core.damage(game.core.max_hp * .8, INF)
	await _shoot(game.core,"core-damaged")
	game.core.repair(1e6)
	check(game.core._defense._stage == 0, "core restored")

func _shoot(obj: Node3D, label: String) -> void:
	if output == "":
		return
	var at := obj.global_position
	var offset := Vector3.ZERO
	if obj is AsterStructure:
		var axis: Vector3 = obj.outward if not obj.is_core else Vector3.BACK
		at += Vector3.UP * obj.ceiling * .51
		if not obj.is_core and not obj.is_gate:
			at -= axis * (1.11 if obj.is_outwork else 1.65)
			offset = axis * obj.ceiling * 1.26 + Vector3.UP * obj.ceiling * .84
		else:
			offset = axis * obj.ceiling * 1.32 + Vector3.UP * .41
	else:
		at += Vector3.UP * .76
		offset = obj._head.global_basis * Vector3(2.42,1.21,-2.55)
		if obj is AsterDreadnought:
			offset *= 2.45
			at.y += .68
		elif obj.tuning.type in [AsterTurretTuning.Type.DRAGONFLY,AsterTurretTuning.Type.BULBA]:
			offset *= 1.27
	camera.global_position = at + offset
	camera.look_at(at)
	await _frames(2)
	for i in 3:
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	check(image.save_jpg(output.path_join(label+".jpg"),.94) == OK,"capture " + label)
