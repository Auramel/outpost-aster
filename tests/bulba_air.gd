extends "res://tests/swarm_fixture.gd"

# --headless --fixed-fps 60 --script tests/bulba_air.gd -- --automated
# This fixture owns the native pool and advances projectiles explicitly.
const Path = AsterTurretTuning.BulbaPath
const Air = AsterTurret.AirPod
var guns: Array[AsterTurret] = []
var gun: AsterTurret
var tuning: AsterTurretTuning
var ammo: AsterBallistics

func exercise() -> void:
	game.daylight.set_clock(150., true)
	game.daylight._storm_wait = 1000.
	ammo = game.ballistics
	for t: AsterTurret in game.turrets:
		if t.tuning.type == AsterTurretTuning.Type.BULBA:
			guns.append(t)
			t.fill_for_test()
	check(guns.size() == 4, "four launchers")
	gun = guns[1]
	tuning = gun.tuning
	if not spawn([K.FLYER], [Vector3(0, 27, 38)]):
		return
	for i in 120:
		gun.tick(DT, [])
	check(gun.rounds == 12 and ammo._rounds.is_empty() and not gun.air_pod, "stock ground-only")
	check(tuning.apply_upgrade(Path.SALVO_SIZE) and tuning.stat(Path.SALVO_SIZE) == 4, "stock four-round rank")
	check(tuning.queue_upgrade(Path.AIR_MISSILES) and not tuning.queue_upgrade(Path.AIR_MISSILES), "one order")
	tuning.advance_upgrades(14.)
	check(not gun.air_pod and game.support.salvo_size() == 12, "unchanged during installation")
	_pending_order()
	check(guns.all(func(t: AsterTurret): return t.air_pod and t.air_pod.rounds == 6 and t.ground_rounds() == 6),
		"shared 6 + 6 without extra stock")
	check(is_equal_approx(tuning.launch_interval(), .21) and tuning.stat(Path.SALVO_SIZE) == 6 and game.support.salvo_size() == 6,
		"rank converted and order respects ground pod")
	if not gun.air_pod:
		return
	_priority()
	_reservations()
	_retarget()
	_mixed()
	_live()
	_orders()
	_service()
	_legacy()

func _pending_order() -> void:
	for t in guns:
		if t != gun:
			t.rounds = 0
	game.tuning_open = true
	game.terminal_page = AsterTuningPanel.Page.MAP
	game.combat_points = game.balance.salvo_price
	check(game.support.order_salvo(Vector2(0,40)) and game.support.reserved(gun), "order just before installation")
	for i in 30:
		game._rocket_launch_wait = maxf(0., game._rocket_launch_wait - DT)
		gun.tick(DT, [])
		ammo.tick(DT)
	tuning.advance_upgrades(1.)
	check(not gun.air_pod and guns[0].air_pod and game.support.launched > 0, "paid launcher finishes original order first")
	for i in 400:
		game._rocket_launch_wait = maxf(0., game._rocket_launch_wait - DT)
		gun.tick(DT, [])
		ammo.tick(DT)
	check(game.support.launched == 12 and gun.air_pod and not gun.rounds and not gun.air_pod.rounds, "old order consumes its twelve rounds")
	for t in guns:
		t.fill_for_test()
		t._shot_timer = 0.
	game.support.salvo_left = 0.

func _priority() -> void:
	if not spawn([K.GROUND,K.FLYER,K.KAMIKAZE,K.THUNDERWING,K.TRANSPORTER,K.TRANSPORTER],
			[at(0,53),Vector3(-6,25,30),Vector3(4,22,32),Vector3(0,31,45),Vector3(8,24,36),Vector3(-9,27,48)]):
		return
	var loaded := id(K.TRANSPORTER, 1)
	check(pool.embark(loaded, id(K.GROUND)), "loaded carrier")
	pool.reindex()
	var ordered := pool.rank_gun(gun.global_position, 83., 0., 0., 0, 0., PackedVector3Array(), Air.SENSOR)
	check(ordered == PackedInt64Array([id(K.THUNDERWING),id(K.KAMIKAZE),loaded,id(K.FLYER),id(K.TRANSPORTER)]), "five priority levels")
	check(not Air.acquire(game, gun.global_position, 10., []), "range")
	check(not pool.gun_track(id(K.GROUND), Air.SENSOR, 0.).size(), "passenger not tracked")

func _reservations() -> void:
	if not spawn([K.FLYER], [Vector3(0, 29, 42)]):
		return
	var target := id(K.FLYER)
	for t in guns:
		t.tick(DT, [])
	check(ammo._rounds.is_empty() and gun._visual_elevation.rotation_degrees.x > AsterBulbaKit.REST_DEGREES,
		"intercept raises both cassettes before release")
	for i in 30:
		for t in guns:
			t.tick(DT, [])
		if not ammo._rounds.is_empty():
			break
	check(ammo._rounds.size() == 1 and ammo._rounds[0].air_id == target, "four guns coordinate against one flyer")
	check(guns[0].charge.last_bore == 0, "first guided launch heats right pod")
	check(ammo.rocket_impacts().is_empty(), "air lock excluded from ground density")
	if not ammo._rounds.is_empty():
		var shot := ammo._rounds[0]
		check(is_equal_approx(shot.marker_axis.y, sin(AsterBulbaKit.AIR_PITCH)), "independent intercept at 60 degrees")
		ammo.tick(DT)
		check(shot.direction.is_equal_approx(shot.marker_axis) and shot.launch.direction_to(shot.position).dot(shot.marker_axis) > .99999,
			"first step clears the tube before steering")
		ammo.tick(DT)
		var turn := shot.marker_axis.angle_to(shot.direction)
		check(turn > 0. and turn <= game.balance.bulba_air_turn * DT + .00001, "guided turn limited after exit")
	for i in 180:
		tick()
		ammo.tick(DT)
	check(not pool.health(target) and ammo._rounds.is_empty(), "intercepts moving flyer")
	for t in guns:
		t.fill_for_test()

func _retarget() -> void:
	if not spawn([K.FLYER,K.FLYER], [Vector3(1, 25, 30), Vector3(-3, 30, 43)]):
		return
	var first := id(K.FLYER)
	var second := id(K.FLYER, 1)
	for i in 30:
		gun.tick(DT, [])
		if not ammo._rounds.is_empty():
			break
	check(ammo._rounds.size() == 1 and ammo._rounds[0].air_id == first, "nearer target on tie")
	for i in 12:
		ammo.tick(DT)
	damage.hit(first, -1, 1000., Vector3.INF, Vector3.UP, INF)
	ammo.tick(DT)
	check(ammo._rounds.size() == 1 and ammo._rounds[0].air_id == second, "invalidated handle replaced in flight")
	for i in 180:
		ammo.tick(DT)
	check(not pool.health(second) and gun.rounds == 11 and gun.ground_rounds() == 6, "second intercept uses original round")
	gun.fill_for_test()

func _mixed() -> void:
	var types := [K.GROUND]
	var points := [at(-5., 52.)]
	for i in 6:
		types.append(K.FLYER)
		points.append(Vector3(-25 + 8 * i, 28, 44))
	if not spawn(types, points):
		return
	check(tuning.apply_upgrade(Path.SPECIAL_AMMO) and tuning.apply_upgrade(Path.SALVO_SIZE), "cluster and fastest rank")
	var before: int = game.turret_audio.metrics.totals.get(&"events", 0)
	var hits: int = game.impact_audio.events.get(&"Grad_Hit", 0)
	var first_ground := -1
	var first_air := -1
	var last_air := -1
	for i in 105:
		var air := gun.air_pod.rounds
		gun.tick(DT, [])
		if gun.ground_rounds() < 6 and first_ground < 0:
			first_ground = i
		if gun.air_pod.rounds < air:
			if first_air < 0:
				first_air = i
			last_air = i
	var guided := 0
	var clusters := 0
	for shot in ammo._rounds:
		var axis := shot.initial_velocity.normalized()
		check(shot.launch == shot.marker_point and axis.dot(shot.marker_axis) > .999999
			and axis.y >= sin(AsterBulbaKit.MIN_PITCH) - .00001 and axis.y <= sin(AsterBulbaKit.MAX_PITCH) + .00001,
			"mixed launch follows elevated bore")
		if shot.air_id:
			guided += int(shot.payload == AsterTurretTuning.Payload.STANDARD and shot.impact_id == &"Grad_Hit")
		else:
			clusters += int(shot.payload == AsterTurretTuning.Payload.CLUSTER and shot.impact_id == &"Grad_Cluster")
	print("MIXED ground=", clusters, " air=", guided, " first ground=", first_ground, " first air=", first_air, " last air=", last_air)
	check(Array(gun.charge.idle).max() < 2., "all twelve physical ports heated")
	check(guided == 6 and clusters == 6 and gun.rounds == 0 and gun.air_pod.rounds == 0, "six rockets from each pod")
	check(first_ground >= 0 and first_ground < last_air and first_air >= 0 and last_air - first_air <= 50, "overlapping salvos at upgraded cadence")
	check(is_equal_approx(gun._visual_elevation.rotation_degrees.x, AsterBulbaKit.REST_DEGREES)
		and (-gun._head.global_basis.z).dot(gun.facing) > .99999, "empty launcher returns to rest")
	check(game.turret_audio.metrics.totals.get(&"events", 0) - before == 12, "twelve launch events")
	check(gun.air_pod.wait > 0. and gun._shot_timer > 0., "separate recovery timers")
	for i in 240:
		ammo.tick(DT)
	check(game.impact_audio.events.get(&"Grad_Hit", 0) - hits == 6 and game.impact_audio.events.get(&"Grad_Cluster", 0) == 6,
		"one correct detonation per missile")
	check(ammo._rounds.is_empty(), "all flights resolved")

func _live() -> void:
	var types := [K.GROUND]
	var points := [at(-5., 52.)]
	for i in 6:
		types.append(K.FLYER)
		points.append(Vector3(-25 + 8 * i, 28, 44))
	if not spawn(types, points):
		return
	gun.fill_for_test()
	gun._shot_timer = 0.
	var before := gun.shots_fired
	for i in 230:
		tick()
		gun.tick(DT, [])
		ammo.tick(DT)
	check(gun.shots_fired - before == 12 and not gun.rounds, "both pods discharge in live combat")
	check(not id(K.FLYER) and ammo._rounds.is_empty(), "six moving flyers intercepted in a mixed engagement")

func _orders() -> void:
	if not spawn([K.FLYER,K.FLYER,K.FLYER,K.FLYER], [Vector3(-28,29,30),Vector3(-6,29,34),Vector3(10,30,34),Vector3(28,27,30)]):
		return
	for t in guns:
		t.fill_for_test()
		t._shot_timer = 0.
	game.tuning_open = true
	game.terminal_page = AsterTuningPanel.Page.MAP
	game.combat_points = game.balance.salvo_price
	check(game.support.order_salvo(Vector2(0,40)) and game.support._queue.size() == 4 and not game.combat_points, "four paid ground pods, one debit")
	var intercept := false
	for i in 240:
		tick()
		for t in guns:
			t.tick(DT, [])
			if game.support.reserved(t) and t.air_pod.rounds < 6:
				intercept = true
		ammo.tick(DT)
	check(intercept and not id(K.FLYER), "moving air targets intercepted during map order")
	check(game.support.launched == 24 and game.support._queue.is_empty() and game.combat_points > 0, "24 map rockets and air kill rewards")
	check(guns.all(func(t: AsterTurret): return not t.ground_rounds() and t.rounds == 5 and t.charge.last_bore == 11),
		"map order leaves unspent air rounds and heats last left port")
	check(ammo._rounds.is_empty(), "simultaneous live flights resolved")

func _service() -> void:
	gun.air_pod.reset(0)
	gun.rounds = 0
	check(gun.start_drone_reload(5) == 5, "courier handoff")
	gun._advance_reload(20.)
	check(gun.rounds == 5 and gun.air_pod.rounds == 2 and gun.ground_rounds() == 3, "odd cargo conserved")
	gun.fill_for_test()
	gun._shot_timer = 0.
	if not spawn([K.GROUND], [at(-5., 52.)]):
		return
	for i in 160:
		gun.tick(DT, [])
	check(gun.ground_rounds() == 0 and gun.rounds == 6 and gun.air_pod.rounds == 6, "ground cannot borrow from quiet air pod")
	check(gun.needs_drone_ammo(12) and gun.start_drone_reload(12) == 6, "one empty pod requests a partial load")
	gun._advance_reload(20.)
	check(gun.ground_rounds() == 6 and gun.air_pod.rounds == 6, "delivery fills the depleted pod")
	gun.destroy()
	for i in 240:
		ammo.tick(DT)
	check(ammo._rounds.is_empty(), "flights complete after destruction")
	check(gun.rounds == 0 and not gun.air_pod.rounds, "destruction empties both pods")
	gun.repair(gun.max_hp)
	check(not gun.ready_to_fire() and gun.air_pod and not gun.rebuilding, "restored launchers retain upgrade but not ammo")

func _legacy() -> void:
	_release()
	var first: AsterBug = game.assault.spawn_enemy(Vector3(0, 29, 29), K.FLYER)
	var second: AsterBug = game.assault.spawn_enemy(Vector3(0, 29, 42), K.FLYER)
	if not first or not second:
		check(false, "HQ-14 roster")
		return
	second.state = &"dive"
	var launcher := guns[2]
	launcher.fill_for_test()
	for i in 30:
		launcher.tick(DT, game.assault.enemies)
		if not ammo._rounds.is_empty():
			break
	check(ammo._rounds.size() == 1 and ammo._rounds[0].air_id == second.get_instance_id(), "HQ-14 diving flyer first")
	second.damage(1000., Vector3.INF, Vector3.UP, INF)
	for i in 190:
		ammo.tick(DT)
	check(first.hp <= 0. and launcher.rounds == 11 and ammo._rounds.is_empty(), "HQ-14 retarget and detonation")
