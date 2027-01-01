extends "res://tests/operator_foregrip.gd"
# --fixed-fps 60 --script tests/prone_support.gd -- --automated --no-garrison --settings-file PATH [--capture-dir DIR]

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var settings := args.find("--settings-file")
	if "--automated" not in args or settings < 0 or settings+1 >= args.size():
		quit(2)
		return
	AsterSettings.config_path = args[settings+1]
	Controls.install(Controls.DEFAULTS)
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		root.content_scale_size = Vector2i(960,540)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		RenderingServer.render_loop_enabled = false
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	await _frames(18)
	print("spawn ",player.global_position," rot ",player.rotation," eye ",player.eye.rotation)
	var start := player.global_position
	Input.action_press("forward")
	await _frames(14)
	Input.action_release("forward")
	await _frames(26)
	for tick in 8:
		if player.is_on_floor():
			break
		await physics_frame
	_check(start.distance_to(player.global_position) > .5 and player.is_on_floor(),"walk from spawn")
	for kind in [Kind.RIFLE, Kind.SNIPER, Kind.LMG]:
		player.weapons.issue(kind)
		await _frames(25)
		player.view.select(Mode.FOLLOW)
		_physical(KEY_Z,true)
		await _frames(2)
		_physical(KEY_Z,false)
		await _frames(68)
		print("walk ",player.global_position," rot ",player.rotation," eye ",player.eye.rotation)
		for state in ["ready","aim"]:
			if state == "aim":
				player.view.select(Mode.FOLLOW)
				await _frames(12)
				Input.action_press("aim")
			await _travel(kind,state)
			for mode in [Mode.FOLLOW, Mode.FIRST]:
				player.view.select(mode)
				await _frames(12)
				var label := "%s-%s-F%d" % [Catalog.IDS[kind],state,mode+1]
				_check(player.prone and player.view.third == (mode == Mode.FOLLOW),label+" camera")
				_check(player.bipod.active == (state == "aim" and kind != Kind.RIFLE),label+" bipod")
				if kind == Kind.RIFLE:
					game.hud._update()
					_check(player.aim_amount == (1. if state == "aim" else 0.),label+" aim")
					_check(not player.bipod.root.visible and player.bipod.hint.is_empty() and not game.hud._rest.visible,label+" no bipod or prompt")
					_check(not player.bipod._tracking and player.bipod._blend == 0. and player.bipod.feet.is_empty(),label+" free grip")
				_probe(kind,label)
		player.view.select(Mode.FOLLOW)
		await _frames(12)
		Input.action_release("aim")
		await _travel(kind,"fold")
		_check(not player.bipod.active and player.bipod._blend == 0.,"rest released")
		_physical(KEY_Z,true)
		await _frames(2)
		_physical(KEY_Z,false)
		await _frames(48)
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("PRONE SUPPORT checks=",checks," failures=",failures)
	quit(int(failures>0))


func _travel(kind: int, state: String) -> void:
	var body := player.view.body
	var previous := body.skeleton.get_bone_global_pose(body._bones.Pelvis).origin
	var peak := 0.
	for tick in 60:
		# M-75 stays on its feet until a movement key is pressed.
		if state == "fold" and kind == Kind.LMG:
			if tick == 16:
				Input.action_press("left")
			if tick == 18:
				Input.action_release("left")
		await physics_frame
		var hip := body.skeleton.get_bone_global_pose(body._bones.Pelvis).origin
		peak = maxf(peak,previous.distance_to(hip))
		previous = hip
	print("SHIFT ",Catalog.IDS[kind]," ",state," peak per tick mm ",peak*body.Config.BODY_SCALE*1000.)
	_check(peak < .05,"smooth hip travel "+Catalog.IDS[kind]+" "+state)


func _probe(kind: int, label: String) -> void:
	var item: Node3D = player._rifle_visual if kind == Kind.RIFLE else player.weapon_view._model
	var support: Node3D = player._support_hand if kind == Kind.RIFLE else player.weapon_view._support
	var butt := item.get_node_or_null("Butt") as Node3D
	var floor := AsterArt.ray(player.get_world_3d(),player.global_position+Vector3.UP*.15,player.global_position-Vector3.UP*.25,player.collision_mask,false,[player.get_rid()])
	_check(not floor.is_empty() and floor.normal.y > .99,label+" level surface")
	var y: float = floor.position.y if not floor.is_empty() else player.global_position.y
	var frame := player.global_transform.affine_inverse()
	var delta := player.global_position.y-y
	print(label," grade ",delta," eye ",player.eye.position," slot ",frame*player._weapon_slot.global_position," butt ",frame*butt.global_position if butt else "-"," grip ",frame*support.global_position)
	if player.view.third:
		var rig := player.view.body.skeleton
		var shoulder := rig.get_bone_global_pose(rig.find_bone("UpperR")).origin
		var offset := shoulder-rig.to_local(butt.global_position)
		print("SHOULDER ",offset," ",offset.length())
		var low := {}
		var gap := INF
		var butt_gap := INF
		for part in ["Lowerbody","Cuirass","LeftSleeve","Arms"]:
			var skin := _skin(part)
			for bone: String in skin:
				for v: Vector3 in skin[bone]:
					low[bone] = minf(low.get(bone,INF),1000.*(v.y-y))
					if bone == "HandL":
						gap = minf(gap,v.distance_to(support.global_position))
					if bone in ["Chest","UpperR","ClavicleR","ScapulaR"] and butt:
						butt_gap = minf(butt_gap,v.distance_to(butt.global_position))
		low.ElbowL = minf(low.ElbowL,minf(low.UpperL,low.LowerL))
		low.ElbowR = minf(low.ElbowR,minf(low.UpperR,low.LowerR))
		var contacts := {}
		for key in ["Pelvis","Chest","ElbowL","ElbowR","PatellaL","PatellaR","ToeL","ToeR"]:
			contacts[key] = snappedf(low.get(key,INF),.1)
		print(" ground ",contacts," gaps mm hand, butt ",Vector2(gap,butt_gap)*1000.)
		_check(absf(low.Chest) < 12.,"load on breastplate "+label)
		for joint in ["ElbowL","ElbowR","PatellaL","PatellaR","ToeL","ToeR"]:
			_check(absf(low[joint]) < 6.,"contact "+joint+" "+label)
		_check(butt_gap < .02,"stock in shoulder pocket "+label)
		_check(gap < .016,"glove at foregrip "+label)
		_grip(kind,label)
		if kind == Kind.RIFLE or kind == Kind.LMG:
			var mount: Node3D = item if kind == Kind.RIFLE else player.weapon_view
			var rail: MeshInstance3D = item.get_node("carbine" if kind == Kind.RIFLE else "Foregrip")
			_patch(label+" support",mount,_surface(mount,rail),true)
	if output.is_empty():
		return
	game.hud._update()
	_capture(label,false)
	if not player.view.third:
		return
	var current := root.get_camera_3d()
	var side := Camera3D.new()
	game.add_child(side)
	side.cull_mask = player.view.chase.cull_mask
	side.fov = 29.
	game.hud.hide()
	for sign_side: int in [-1,1]:
		side.global_position = player.to_global(Vector3(sign_side*2.85,.29,-.12))
		side.look_at(player.to_global(Vector3(0,.27,.15)))
		side.make_current()
		side.force_update_transform()
		RenderingServer.force_draw(false)
		_capture(label+"-profile"+str(sign_side),false)
	current.make_current()
	game.hud.show()
	side.free()
