extends "res://tests/bipod_motion.gd"

const SPOTS := [Vector3(-14.5,7.0117,6.75),Vector3(6.5,7.02,3.),Vector3(18.5,5.2957,13.5)]

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file")+1]
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
		root.content_scale_size = Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		RenderingServer.render_loop_enabled = false
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	await _frames(8)
	var target: AsterBug = game.assault.spawn_enemy(Vector3(0,0,86), AsterBug.Kind.SUPER_TANK)
	target.set_physics_process(false)
	target.hp = 50000.
	seed(723)
	for index in SPOTS.size():
		var spot: Vector3 = SPOTS[index]
		var tx: float = spot.x + (86.-spot.z)*tan([.18,0.,-.18][index])
		target.global_position = Vector3(tx, AsterTerrain.surface_height(tx,86.)+.02,86.)
		for kind in [Kind.RIFLE, Kind.SNIPER, Kind.LMG]:
			var baseline := PackedVector3Array()
			for mode in [Mode.FIRST,Mode.FOLLOW]:
				var label := "%d-%s-F%d" % [index,Catalog.IDS[kind],mode+1]
				player.weapons.issue(kind)
				player.clear_aim()
				player.global_position = spot + Vector3.UP*.014
				player.rotation.y = PI + [.18,0.,-.18][index]
				player.velocity = Vector3.ZERO
				player.view.select(mode)
				player._set_stance(false,true)
				await _frames(24)
				var muzzle_speed: float = AsterBallistics.OPERATOR_SPEEDS[Catalog.IDS[kind]]
				var distance := player.eye.global_position.distance_to(target.hit_point())
				var drop := .5 * AsterBallistics.GRAVITY * pow(distance / muzzle_speed, 2.)
				var axis := player.eye.global_position.direction_to(target.hit_point() + Vector3.UP * drop)
				player.eye.rotation.x = asin(axis.y)
				Input.action_press(&"aim")
				await _frames(36)
				var rest := player.bipod
				var pads := rest.feet.duplicate()
				_check(player._legs_clear(player.global_transform), "stance " + label)
				if kind == Kind.RIFLE:
					_check(not rest.active and pads.is_empty() and not rest.root.visible and rest.hint.is_empty() and rest._blend == 0., "unsupported " + label)
				else:
					_contact(pads,label)
					if mode == Mode.FIRST:
						baseline = pads
					else:
						_check(pads.size() == 2 and baseline.size() == 2 and pads[0].distance_to(baseline[0]) < .01 and pads[1].distance_to(baseline[1]) < .01,"world pair " + label)
				var los := AsterArt.ray(player.get_world_3d(),player.eye.global_position,target.hit_point(),player.WEAPON_COVER)
				if los:
					print("LOS ", label, " ",los.collider.name," ",los.position)
				_capture(label,false)
				var hp := target.hp
				var ammo := player.magazine
				player._shot_timer = 0.
				player.fire_rifle()
				var round_fired = game.ballistics._rounds.back() if not game.ballistics._rounds.is_empty() else null
				for step in 50:
					game.ballistics.tick(1./60.)
				if round_fired and hp == target.hp:
					print("MISS ",label," start=",round_fired.launch," end=",round_fired.position," center=",target.hit_point()," eye=",player.eye.global_position," direction=",-player.eye.global_basis.z)
				print("RANGE ",label," at=",player.global_position," pads=",pads," active=",rest.active," damage=",hp-target.hp)
				_check(player.magazine == ammo - 1 and target.hp < hp, "target hit " + label)
				Input.action_release(&"aim")
				await _frames(24)
	current_scene = null
	game.free()
	for i in 12:
		await process_frame
	OS.delay_msec(200)
	print("RANGE checks=",checks," failures=",failures)
	quit(int(failures > 0))
