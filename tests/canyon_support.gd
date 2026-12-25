extends SceneTree

const Fixture := preload("res://tests/perimeter_fixture.gd")
const Config := preload("res://scripts/perimeter.gd")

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
	check(panel._selection.distance_to(at) < .02 and panel._coordinates.visible, "salvo point preserved")
	await _capture("mines")
	game.set_tuning(false)
	var robot: AsterEngineer = game.engineering.robots.front()
	for frame in 3600:
		if robot.mine_cargo and not robot.is_traveling() and robot._mine_time > .9:
			break
		await physics_frame
	check(robot.mine_cargo != null and not robot.is_traveling(), "real delivery to site")
	if not robot.mine_cargo:
		return
	var point: Vector3 = game.support.sites[robot.mine_slot].origin
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.make_current()
	game.hud.hide()
	camera.global_position = point + Vector3(1.7,1.35,-1.7)
	camera.look_at(point + Vector3.UP * .45)
	await _capture("install")
	await _frames(65)
	check(Fixture.finish(game), "complete both lines")

	camera.global_position = point + Vector3(1.05,1.12,-1.92)
	camera.look_at(point)
	camera.fov = 49.
	await _capture("charge")
	camera.global_position = Vector3(4.,62.,-12.)
	camera.look_at(Vector3(4.,0.,29.))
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
	two.repair(1e6)
	await _perimeter(panel)

func _perimeter(panel: AsterCommandPanel) -> void:
	var support = game.support
	var fleet: AsterEngineering = game.engineering
	var total: int = support.sites.size()
	var price := total * Config.PRICE
	check(total > Config.COLUMNS and support.sites.front().origin.x < -32 and support.sites.back().origin.x > 40, "both flanks on R6")
	check(not support.order_mines(price), "no order outside CP")
	_open(panel)
	game.combat_points = price - 1
	check(not support.order_mines(price) and support.pending.is_empty() and game.combat_points == price - 1, "insufficient funds")
	game.combat_points = price + 500
	fleet.complete_for_test()
	game.core.damage(game.core.max_hp * .75, INF)
	fleet._update_orders()
	panel._refresh_defense()
	panel._mines.action.pressed.emit()
	fleet._update_orders()
	check(support.mine_count() == 0 and support.pending.size() == total and game.combat_points == 500, "paid queue, no instant mines")
	check(not support.order_mines(price) and game.combat_points == 500, "repeat ignored")
	for robot in fleet.robots:
		check(robot.assignment == game.core and robot.mine_slot == -1, "busy repairing core")
	game.core.repair(1e6)
	fleet._update_orders()
	var unique := {}
	for robot in fleet.robots:
		check(robot.mine_slot >= 0 and not unique.has(robot.mine_slot), "unique mining job")
		unique[robot.mine_slot] = true
		Fixture.arrive(robot)
		robot.tick(Config.LOAD_TIME)
		check(robot.mine_cargo != null and robot.is_traveling(), "pickup before transport")
		check(not support.pickup(robot.mine_slot, robot.number) and support.claim(robot) < 0, "no duplicate cargo or task")
	var first := fleet.robots[0]
	var lost := first.mine_slot
	first.damage(1e6, INF)
	check(support.pending.get(lost) == 0 and first.mine_cargo == null and not support.cargo.has(lost), "destroyed carrier releases cargo")
	var second := fleet.robots[0]
	var stopped := second.mine_slot
	Fixture.arrive(second)
	second.tick(Config.INSTALL_TIME * .8)
	check(support.active.is_empty(), "inactive until final pose")
	second.set_mining_suspended(true)
	check(support.pending.get(stopped) == 0 and second.mine_cargo == null and not support.cargo.has(stopped), "interrupted install remains paid")
	game.core.damage(game.core.max_hp * .75, INF)
	fleet._update_orders()
	for robot in fleet.robots:
		check(robot.mine_slot == -1 and not robot.mine_cargo and (robot == second or robot.assignment == game.core), "repair preempts mining")
	game.core.repair(1e6)
	second.set_mining_suspended(false)
	fleet._update_orders()
	Fixture.arrive(second)
	second.tick(Config.LOAD_TIME)
	Fixture.arrive(second)
	second.tick(Config.INSTALL_TIME)
	check(support.mine_count() == 1 and game.combat_points == 500, "single completed charge")
	if not support.mine_count():
		return
	var position: Vector3 = support.active.values()[0].global_position
	var air: AsterBug = game.assault.spawn_enemy(position + Vector3.UP * 1.8, AsterBug.Kind.FLYER)
	air.set_physics_process(false)
	var hp := air.hp
	await _frames(12)
	check(support.mine_count() == 1, "flyer safe")
	var passenger: AsterBug = game.assault.spawn_enemy(position + Vector3.UP * 5.)
	passenger.set_physics_process(false)
	passenger.begin_carry()
	await _frames(12)
	check(support.mine_count() == 1, "passenger cannot trigger a mine below its carrier")
	passenger.awards_kill = false
	game.assault._remove_enemy(passenger)
	passenger.free()
	var digger: AsterBug = game.assault.spawn_enemy(position, AsterBug.Kind.BURROWER)
	digger.set_physics_process(false)
	digger.state = &"burrowing"
	await _frames(12)
	check(support.mine_count() == 1, "underground movement is not surface contact")
	digger.awards_kill = false
	game.assault._remove_enemy(digger)
	digger.free()
	var kills: int = game.kills
	for offset in [-.3,.3]:
		_contact(position + Vector3.RIGHT * offset)
	await _frames(16)
	check(support.mine_count() == 0 and support.detonated == 1 and air.hp == hp, "detonation while other jobs are active")
	check(game.kills == kills + 2 and "Минное поле" in game.hud._kill_rows[0].text, "two kills counted once")
	var before: int = game.combat_points
	check(not support.order_mines(0) and support.quote() == Config.PRICE, "one missing charge")
	check(support.order_mines(Config.PRICE) and game.combat_points == before - Config.PRICE, "pay only for replacement")
	check(Fixture.finish(game) and support.active.has(lost) and support.active.has(stopped), "interrupted sites reassigned")
	check(support.quote() == 0 and support.cargo.is_empty() and not support.order_mines(price) and game.combat_points == before - Config.PRICE, "complete perimeter cannot double charge")
	game.set_tuning(false)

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
