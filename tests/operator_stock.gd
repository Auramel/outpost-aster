extends "res://tests/operator_contact.gd"
# At 60 Hz. Measure the stock in the chest frame, independent of world yaw.

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not ("--automated" in args and "--settings-file" in args):
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	Controls.install(Controls.DEFAULTS)
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	player = game.player
	await _frames(8)
	var platform := AsterArt.collider(game,Vector3(80.,.2,80.),Vector3(0.,79.9,0.),AsterArt.SOLID)
	for id in [Kind.RIFLE, Kind.SNIPER, Kind.SHOTGUN, Kind.LMG]:
		await _ready_at(id, Mode.FOLLOW, platform.global_position + Vector3.UP*.135)
		var rig := player.view.body.skeleton
		var butt := (player._rifle_visual if id == Kind.RIFLE else player.weapon_view._model).get_node("Butt") as Node3D
		var lateral := 0.
		var aim := 0.
		var fore := 0.
		var aimed_frames := 0
		for i in 152:
			if i in [31,82]: Input.action_press("aim")
			if i in [56,103]: Input.action_release("aim")
			if i == 60: Input.action_press("forward")
			if i == 138: Input.action_release("forward")
			if i == 111: Input.action_press("sprint")
			if i == 138: Input.action_release("sprint")
			if i>10 and i<28:
				player.rotate_y(.051)
			await _frames(1)
			var shoulder := rig.get_bone_global_pose(rig.find_bone("UpperR")).origin
			var contact := rig.to_local(butt.global_position)
			var chest := rig.get_bone_global_pose(rig.find_bone("Chest"))
			if not player.view.third or player.sprinting or i > 108:
				continue
			var offset := chest.basis.inverse() * (contact-shoulder)
			if i >= 10 and i < 28:
				lateral = maxf(lateral,absf(offset.x+.095))
				fore = maxf(fore,absf(offset.z+.104))
			if player.aim_amount > .99:
				aimed_frames += 1
				aim = maxf(aim,absf(offset.x+.095))
		_check(lateral < .075 and fore < .13, "stock follows shoulder during turn "+Catalog.IDS[id])
		# The magnified SV-12 overlay belongs to F1. F2 retains the
		# shoulder camera and must meet the same stock limit as the rifle.
		_check(aimed_frames > 0 and aim < .143, "stock at shoulder on ADS "+Catalog.IDS[id])
		print("STOCK ", Catalog.IDS[id]," turn x/z ",lateral," ",fore," sight ",aim," frames ",aimed_frames)
	current_scene = null
	game.free()
	for tick in 8:
		await process_frame
		OS.delay_msec(15)
	print("OPERATOR STOCK checks=",checks," failures=",failures)
	quit(int(failures > 0))
