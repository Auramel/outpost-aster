extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--capture-dir" in args:
		var hd := "--hd" in args
		var resolution := Vector2i(1920,1080) if hd else Vector2i(3440,1440)
		await AsterDisplay.apply(root, AsterDisplay.Mode.WINDOWED if hd else AsterDisplay.Mode.FULLSCREEN, resolution)
		root.content_scale_size = resolution
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = 2
	var game := GAME.instantiate()
	root.add_child(game)
	await physics_frame
	await physics_frame
	paused = true
	for i in 12:
		await RenderingServer.frame_post_draw
	var fx: AsterEffects = game.effects
	var dust: AsterBattleDust = game.dust
	var same := fx._fumes[0].sprite.texture == dust._sprites[0].texture
	var times := PackedInt64Array()
	var materials := {}
	seed(723)
	for i in 32:
		var x := float(i%8)-4.0
		var z := float(i/8)+43.0
		var floor_hit := AsterArt.ray(fx.get_world_3d(),Vector3(x,3,z),Vector3(x,-6,z),AsterArt.SOLID | AsterArt.ACCESS)
		if floor_hit.is_empty():
			printerr("FAIL missing ground ",x," ",z)
			quit(1)
			return
		var ground: Vector3 = floor_hit.position + Vector3.UP*.1
		var start := Time.get_ticks_usec()
		fx._ground_residue(ground,1.5,true)
		times.append(Time.get_ticks_usec()-start)
		if fx._scorches.size()!=i+1:
			printerr("FAIL missing scorch ",i)
			quit(1)
			return
		var mark := fx._scorches.back() as MeshInstance3D
		materials[mark.material_override] = true
	var scene := game.player.eye as Camera3D
	scene.global_position = Vector3(0,6,36)
	scene.look_at(Vector3(0,0,45))
	game.hud.hide()
	game.player._weapon_slot.hide()
	if "--capture-dir" in args:
		var directory := args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(directory)
		game.daylight.set_clock(75.0)
		game.player._weapon_slot.hide()
		for i in 12:
			await RenderingServer.frame_post_draw
		await _capture(directory,"ashes")
		var point := Vector3(0,.35,45)
		fx.fragmentation_impact(point,Vector3.UP)
		fx.piercing_impact(point+Vector3(1,.1,0),Vector3.UP)
		await _capture(directory,"hit")
		fx._process(.25)
		fx._blast_rng.seed = 723
		fx._blast_at(point,Vector3.UP,3.0,true)
		var blast = fx._blasts[0]
		for age in [.05,.18,.3,1.8,4.7]:
			blast.age = age
			fx._update_blast(blast,scene)
			await _capture(directory,"blast-%d" % roundi(age*100))
	if "--shot" in args:
		for i in 10:
			await RenderingServer.frame_post_draw
		var path := args[args.find("--shot")+1]
		if root.get_texture().get_image().save_png(path)!=OK:
			printerr("FAIL saving ground marks")
			quit(1)
			return
	var sorted := times.duplicate()
	sorted.sort()
	print("ASTER RESIDUE ",JSON.stringify({"marks":times.size(),"materials":materials.size(),
		"shared_mask":same,"median_us":(sorted[15]+sorted[16])*.5,"samples_us":Array(times)}))
	if "--shared" in args and (not same or materials.size()!=1):
		printerr("FAIL material sharing")
		quit(1)
		return
	paused = false
	game.queue_free()
	await process_frame
	await process_frame
	quit()

func _capture(directory: String, label: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image.save_png(directory.path_join(label+".png")) != OK:
		printerr("FAIL saving ",label)
	print("ASTER CAPTURE ",label," ",image.get_size())
