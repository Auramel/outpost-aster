extends "res://tests/bipod_motion.gd"
# --headless --fixed-fps 60 --script tests/bipod_stability.gd -- --automated --settings-file PATH

const SITE := Vector3(0.,40.,40.)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var settings := args.find("--settings-file")
	if "--automated" not in args or settings < 0 or settings+1 >= args.size():
		quit(2)
		return
	AsterSettings.config_path = args[settings+1]
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player = game.player
	await _frames(8)
	player.weapons.issue(Kind.SNIPER)
	player.clear_aim()
	player.view.select(Mode.FIRST)
	AsterArt.collider(game,Vector3(3.,.2,2.4),SITE+Vector3(0.,-.1,-.82),AsterArt.SOLID)
	# Only the .81 m pair fits. Removing the front strip leaves the centre
	# of the right-hand pad supported, but not its full footprint.
	_block(Vector3(.12,-.05,.81),Vector3(.09,.1,.11))
	_block(Vector3(-.12,-.05,.792),Vector3(.09,.1,.074))
	var strip := _block(Vector3(-.12,-.05,.847),Vector3(.09,.1,.036))
	player.global_position = SITE+Vector3.UP*.02
	player.rotation.y = PI
	player.eye.rotation.x = 0.
	player.velocity = Vector3.ZERO
	player._set_stance(false,true)
	await _frames(65)
	var rest := player.bipod
	# The standing ray from the eye passes over this beam. The sight
	# corridor from the actual bearing crosses it after the stock settles.
	var beam := _block(Vector3(0.,.226,1.39),Vector3(.08,.07,.045))
	await _reject("bearing takes precedence over unseated eye")
	beam.queue_free()
	# Clear centre line, obstructed side of the weapon.
	var side := _block(Vector3(.083,.24,.975),Vector3(.025,.056,.055))
	await _reject("barrel envelope")
	side.queue_free()
	await _frames(3)
	Input.action_press(&"aim")
	await _frames(8)
	_check(rest._tracking and not rest.active,"approach")
	_check(player.firing_transform().is_equal_approx(player._weapon_slot.global_transform),"physical muzzle during deployment")
	strip.queue_free()
	await _frames(3)
	_check(not rest.active and not rest._tracking,"missing toe cancels before touchdown")
	Input.action_release(&"aim")
	await _frames(28)
	strip = _block(Vector3(-.12,-.05,.847),Vector3(.09,.1,.036))
	await _frames(3)
	Input.action_press(&"aim")
	await _frames(32)
	_check(rest.active and rest.feet.size()==2,"valid pair accepted")
	if rest.active:
		var pair := rest.feet.duplicate()
		var pivot := rest._pivot
		var stable := true
		for i in 150:
			if i == 20:
				player.view.select(Mode.FOLLOW)
			if i == 80:
				player.view.select(Mode.FIRST)
			if i == 100:
				player.fire_rifle()
			await physics_frame
			stable = stable and rest.active and rest.feet==pair and rest._pivot==pivot
		_check(stable,"stationary support survives camera switch and shot")
		_contact(pair,"settled")
		strip.queue_free()
		await _frames(3)
		_check(not rest.active and not rest._tracking,"release when toe support disappears")
		_block(Vector3(-.12,-.05,.847),Vector3(.09,.1,.036))
		await _frames(40)
		_check(not rest.active and not rest._tracking,"no recapture until aim released")
		Input.action_release(&"aim")
		await _frames(28)
		Input.action_press(&"aim")
		await _frames(32)
		_check(rest.active,"manual redeploy")
	Input.action_release(&"aim")
	var rising := 0
	for tick in 25:
		await physics_frame
		if rest._seat > 0. and not rest.active:
			rising += 1
			_check(player.firing_transform().is_equal_approx(player._weapon_slot.global_transform),"physical muzzle during lift")
	_check(rising > 0,"saw the stock leave the support")
	_check(not rest.active and rest._blend==0.,"manual release")
	current_scene = null
	game.free()
	for i in 8:
		await process_frame
		OS.delay_msec(15)
	print("BIPOD STABILITY checks=",checks," failures=",failures)
	quit(int(failures > 0))


func _block(offset: Vector3, size: Vector3) -> Node3D:
	return AsterArt.collider(game,size,SITE+offset,AsterArt.SOLID)


func _reject(label: String) -> void:
	await _frames(3)
	Input.action_press(&"aim")
	var folded := true
	for i in 50:
		await physics_frame
		folded = folded and not player.bipod._tracking and not player.bipod.active and player.bipod._blend==0.
	_check(folded and player.aim_amount>.99,label)
	Input.action_release(&"aim")
	await _frames(26)
