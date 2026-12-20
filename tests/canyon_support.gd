extends SceneTree

var game: Node
var failures := 0
var checks := 0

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
		RenderingServer.render_loop_enabled = false
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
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
	if "--overview" in args:
		await _overview()
	else:
		await _verify()
		await _frames(180)
	current_scene = null
	game.free()
	for frame in 10:
		OS.delay_msec(20)
		await process_frame
	print("DEFENSE checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func _overview() -> void:
	var panel: AsterCommandPanel = game.hud._command_panel
	game.combat_points = 30000
	_open(panel)
	var at := Vector2(0,40)
	await _frames(4)
	panel._salvo.action.pressed.emit()
	panel._map.selected.emit(at)
	check("48" in panel._salvo.details.text and not panel._salvo.action.disabled, "ready to fire")
	await _capture("salvo")
	panel._mines.action.pressed.emit()
	var plot := panel._map._plot()
	var pixel := panel._map._pixel(at,plot)
	for down in [true,false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = pixel + panel._map.global_position
		click.global_position = click.position
		click.pressed = down
		root.push_input(click,true)
	check(panel._selection.distance_to(at) < .02 and panel._coordinates.visible, "mapped minefield")
	await _capture("mines")
	panel._mines.action.pressed.emit()
	check(game.support.mine_count() == 10, "ten visible charges")
	if not game.support.mine_count():
		return
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.make_current()
	game.hud.hide()
	var point: Vector3 = game.support.fields[0].charges[2].global_position
	camera.global_position = point + Vector3(1.05,1.12,-1.92)
	camera.look_at(point)
	camera.fov = 49.
	await _capture("charge")
	camera.global_position = point + Vector3(3.2,7.4,-9.6)
	camera.look_at(point+Vector3.BACK*2.)
	await _capture("field")

func _verify() -> void:
	var support = game.support
	var panel: AsterCommandPanel = game.hud._command_panel
	var mounts := []
	for t: AsterTurret in game.turrets:
		if t.tuning.type == AsterTurretTuning.Type.BULBA:
			mounts.append(t)
		else:
			t.rounds = 0
	check(mounts.size() == 4, "four real launchers")
	game.combat_points = 30000
	var before: int = game.combat_points
	var at := Vector2(0, 40)
	check(not support.order_salvo(at), "no order outside CP")
	_open(panel)
	panel._field_action(1)
	panel._set_point(Vector2(0, 800))
	check(panel._salvo.action.disabled and not support.order_salvo(Vector2(0,800)), "outside range")
	panel._cancel_targeting()
	check(game.combat_points == before and not panel._map.targeting, "cancel without charge")
	for t: AsterTurret in mounts:
		t.rounds = 11
	check(not support.order_salvo(at) and game.combat_points == before, "no partial packs")
	for t: AsterTurret in mounts:
		t.rounds = 12
	game.combat_points = 0
	check(not support.order_salvo(at), "insufficient funds")
	game.combat_points = before
	panel._salvo.action.pressed.emit()
	panel._map.selected.emit(at)
	check(not panel._salvo.action.disabled and "48" in panel._salvo.details.text, "48 rockets preview")
	await _capture("salvo")
	panel._salvo.action.pressed.emit()
	check(game.combat_points == before - game.balance.salvo_price and support._queue.size() == 4, "one debit")
	_open(panel)
	check(not support.order_salvo(at) and game.combat_points == before - game.balance.salvo_price, "no duplicate")
	game.set_tuning(false)
	var first := -1
	var last := -1
	for tick in 1300:
		var count: int = support.launched
		await _frames(1)
		if count != support.launched:
			if first < 0:
				first = tick
			last = tick
			if support.launched == 8:
				check(mounts[0].start_drone_reload(2) == 0, "drone cannot steal reservation")
		if support._queue.is_empty():
			break
	await _frames(300)
	check(support.launched == 48 and (last - first) / 60. >= 12.69, "48 rockets staggered %.2fs" % ((last-first)/60.))
	for t: AsterTurret in mounts:
		check(t.rounds == 0 and t.shots_fired == 12 and not support.reserved(t), "12 consumed " + t.title)
	check(game.impact_audio.events.get(&"Grad_Hit",0) == 48, "one spatial event per standard rocket")
	var one: AsterTurret = mounts.front()
	var two: AsterTurret = mounts.back()
	one.tuning.apply_upgrade(AsterTurretTuning.Path.SPECIAL_AMMO)
	for t: AsterTurret in mounts:
		t._shot_timer = 0.
		t.rounds = 12
		t.has_box = true
	support.salvo_left = 0.
	_open(panel)
	panel._field_action(1)
	panel._set_point(at)
	for index in [1,2]:
		mounts[index].rounds = 11
	check(support.order_salvo(at) and support._queue.size() == 2, "readiness rechecked at confirmation")
	await _frames(55)
	two.destroy()
	await _frames(610)
	check(not support.reserved(two) and support._queue.is_empty() and one.rounds == 0, "destroyed launcher released")
	check(support.launched < 24 and support.launched >= 12 and game.impact_audio.events.get(&"Grad_Cluster",0) == support.launched, "cluster contacts match launches")
	for t: AsterTurret in mounts:
		t.rounds = 0
	_open(panel)
	before = game.combat_points
	check(not support.order_mines(Vector2.ZERO) and not support.order_mines(Vector2.INF) and before == game.combat_points, "invalid field free")
	panel._field_action(2)
	panel._set_point(at)
	await _capture("mines")
	panel._mines.action.pressed.emit()
	check(support.mine_count() == 10 and game.combat_points == before - game.balance.minefield_price, "ten charged mines")
	if not support.mine_count():
		return
	_open(panel)
	check(not support.order_mines(at + Vector2(0,-8)), "mine cooldown")
	support.mines_left = 0.
	check(not support.order_mines(at), "no stacking")
	game.set_tuning(false)
	var position: Vector3 = support.fields[0].charges[0].position
	var air: AsterBug = game.assault.spawn_enemy(position + Vector3.UP * 1.8, AsterBug.Kind.FLYER)
	air.set_physics_process(false)
	var hp := air.hp
	game.walls[0].damage(100.)
	game.walls[0].repair(150.)
	await _frames(12)
	check(support.mine_count() == 10, "flyer and repair do not trigger")
	var kills: int = game.kills
	for offset in [-.3,.3]:
		_contact(position + Vector3.RIGHT * offset)
	await _frames(16)
	check(support.mine_count() == 9 and support.detonated == 1 and air.hp == hp, "one charge, two ground targets, air safe")
	check(game.kills == kills + 2 and "Минное поле" in game.hud._kill_rows[0].text, "two kills counted once")
	while support.mine_count() > 0 and support.detonated < 11:
		var count: int = support.mine_count()
		_contact(support.fields[0].charges[0].position)
		await _frames(9)
		if count == support.mine_count():
			break
	check(support.fields.is_empty() and support.detonated == 10, "finite field exhausted")
	_open(panel)
	before = game.combat_points
	check(support.order_mines(at) and game.combat_points == before - game.balance.minefield_price, "paid replacement")

func _contact(p: Vector3) -> void:
	var bug: AsterBug = game.assault.spawn_enemy(p)
	bug.set_physics_process(false)
	bug.hp = 5.

func _open(panel: AsterCommandPanel) -> void:
	game.tuning_open = true
	game.terminal_page = AsterTuningPanel.Page.MAP
	panel.show_menu()
	panel._switch_support(1)

func _capture(label: String) -> void:
	var args := OS.get_cmdline_user_args()
	if not "--capture-dir" in args or DisplayServer.get_name() == "headless":
		return
	var folder := args[args.find("--capture-dir")+1]
	DirAccess.make_dir_recursive_absolute(folder)
	await _frames(3)
	for frame in 3:
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	check(image.get_size() == root.content_scale_size and image.save_jpg(folder.path_join(label + ".jpg"), .94) == OK, "native layout " + label)
