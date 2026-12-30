extends "res://tests/swarm_fixture.gd"

const Zone := AsterDamage.Zone

func exercise() -> void:
	var p := at(0, 100) + Vector3.UP * 8.
	spawn([K.FLYER, K.KAMIKAZE, K.TRANSPORTER, K.THUNDERWING],
		[p, p + Vector3.RIGHT * 4., p + Vector3.LEFT * 4., p + Vector3.BACK * 5.])
	for k in ground.air.FLYING:
		var handle := id(k)
		var data: Dictionary = ground.stats[k]
		var organ: int = data.dmg_zones.find(Zone.WING)
		var hit: int = data.organs.find(organ)
		var partial: float = data.dmg_strength[organ] * .33
		damage.hit(handle, hit, partial, Vector3.INF, Vector3.UP, INF)
		check(is_equal_approx(pool.flight_info(handle).wing_factor, 1. - game.balance.wing_speed_loss * .165),
			"individual wing speed loss %d" % k)
		cut(handle, organ)
		check(pool.resolve(handle) < 0 and not pool.damage_hit(handle, hit, 100, p, Vector3.UP, INF, false), "lethal wing %d" % k)
	check(pool.falling_count() == 4 and trial.sources.size() == 4, "four deaths")
	check(ground.events.get("detonations", 0) == 1, "one explosion after wing destruction")
	pool.decay(2.5)
	check(pool.falling_count() == 0, "fall lifetime")
	_cluster(p)
	_transport(p)
	_weather(p)
	_eggs()
	_before_first_step(p)
	_terminal_step()

func _cluster(p: Vector3) -> void:
	var pack := []
	var points := []
	for i in 12:
		pack.append(K.KAMIKAZE)
		points.append(p + Vector3(i % 4, 0, i / 4))
	spawn(pack, points)
	var previous: int = game.kills
	var first := id(K.KAMIKAZE)
	cut(first, ground.stats[K.KAMIKAZE].dmg_zones.find(Zone.SAC))
	check(ground.events.detonations == 1 and trial.pending == 11, "HQ-14 sac blast spares friendly aircraft")
	for _i in 2:
		trial.splash(p, Vector3.UP, 1000., 10., INF, game.player, true)
	check(trial.pending == 0 and game.kills - previous == 12 and ground.events.detonations == 12,
		"simultaneous blasts once per slot, repeated blast cannot score")
	check(not pool.damage_hit(first, -1, 1., p, Vector3.UP, INF, true), "stale bomber")

func _transport(p: Vector3) -> void:
	for cause in ["grip", "carrier", "passenger", "blast", "storm"]:
		spawn([K.TRANSPORTER, K.GROUND, K.TRANSPORTER], [p, at(0,100), p + Vector3.RIGHT * 7.])
		var carrier := id(K.TRANSPORTER)
		var passenger := id(K.GROUND)
		var other := id(K.TRANSPORTER, 1)
		damage.hit(passenger, -1, 11., Vector3.INF, Vector3.UP, INF)
		var left := pool.health(passenger)
		check(pool.embark(carrier, passenger) and not pool.embark(other, passenger), "exclusive reservation " + cause)
		pool.reindex()
		check(pool.flight_info(passenger).carrier == carrier and pool.population()[0] == 3, "independent passenger " + cause)
		var previous: int = game.kills
		match cause:
			"grip":
				cut(carrier, ground.stats[K.TRANSPORTER].dmg_zones.find(Zone.GRIP))
				check(pool.flight_info(carrier).grip_lost, "lost grip")
			"carrier":
				damage.hit(carrier, -1, 999., Vector3.INF, Vector3.UP, INF)
			"passenger":
				damage.hit(passenger, -1, 999., Vector3.INF, Vector3.UP, INF)
				check(not pool.flight_info(carrier).passenger and game.kills == previous + 1, "seat cleared on passenger death")
				continue
			"blast":
				trial.splash(p, Vector3.UP, 1000., 4., INF, game.player, true)
				check(pool.resolve(carrier) == -1 and pool.resolve(passenger) == -1 and game.kills == previous + 2, "blast kills both")
				continue
			"storm":
				trial.weather(true)
				trial.weather(true)
				check(game.kills == previous and trial.pending == 1 and trial.assault.flyer_count == 0, "no awards or double death in storm")
		check(pool.flight_info(passenger).dropping and pool.health(passenger) == left, "release preserves wounds " + cause)
		var stunned := false
		for i in 210:
			tick()
			stunned = stunned or pool.flight_info(passenger).get("mode","") == "transport_stun"
		check(stunned and pool.resolve(passenger) == 1 and pool.health(passenger) == left, "fall, stun, same living passenger " + cause)

func _weather(p: Vector3) -> void:
	game.daylight._storm_wait = 1000.
	for step in [0, 2, 180]:
		var schedule := preload("res://scripts/horde_air.gd").new()
		check(schedule.plan(game, 280., 71), "flight forecast")
		var order = schedule.starts[0]
		spawn([order.kind], [p])
		var first := id(order.kind)
		check(pool.formation(first, order.points, order.ticks, 6, order.lane, 0), "real nest path")
		tick(step)
		trial.weather(true)
		check(trial.pending == 0 and not pool.launch_air(first, 0.), "storm blocks launch %d" % step)
		pool.decay(3.)
		var reserve := func() -> bool:
			return pool.reinforce(PackedVector3Array([p]), PackedVector3Array([p]), PackedVector3Array([Vector3(0,0,1)]),
				PackedVector2Array([Vector2.ZERO]), 1., PackedInt32Array([order.kind]))
		check(not reserve.call(), "storm blocks replacement before departure")
		trial.weather(false)
		check(reserve.call() and pool.resolve(first) == -1 and pool.resolve(id(order.kind)) == 0 and pool.launch_air(id(order.kind), 0.),
			"clear weather resumes launches with fresh generation")

func _eggs() -> void:
	game.player.respawn(at(0,120), true)
	var high: AsterTurret = game.turrets[0]
	for gun: AsterTurret in game.turrets:
		if gun.global_position.y > high.global_position.y:
			high = gun
	var p: Vector3 = high.attack_position()
	p.y = game.balance.thunderwing_altitude
	spawn([K.THUNDERWING], [p])
	var handle := id(K.THUNDERWING)
	for index in [0,4,11]:
		cut(handle, ground.stats[K.THUNDERWING]["keys"].find("egg%02d" % index))
	tick(720)
	var dropped := []
	for e in event_log:
		if e.type == "egg":
			dropped.append(e.egg)
	check(dropped == [1,2,3,5,6,7,8,9,10], "skip destroyed eggs, no repeat " + str(dropped))
	var projectiles := []
	for child in game.get_children():
		if child is AsterBugProjectile and child._swarm_source == handle:
			projectiles.append(child)
	check(projectiles.size() == 9, "released ordnance")
	trial.weather(true)
	pool.decay(3.)
	trial.weather(false)
	check(pool.reinforce(PackedVector3Array([p]), PackedVector3Array([p]), PackedVector3Array([Vector3(0,0,1)]),
		PackedVector2Array([Vector2.ZERO]), 1., PackedInt32Array([K.THUNDERWING])), "reuse bomber slot")
	check(pool.resolve(handle) == -1 and id(K.THUNDERWING) != handle, "new bomber generation")
	for shot in projectiles:
		check(shot._swarm_source == handle and not shot.is_queued_for_deletion(), "egg retains departed source")
		for _i in 300:
			shot._physics_process(DT)
			if shot.is_queued_for_deletion():
				break
		check(shot.is_queued_for_deletion() and shot._left > 0., "egg collides after carrier death")

# Reuse both slots after the first carrier finishes its roll. A fatal hit
# before the next flight tick must start the new fall at the new pose.
func _before_first_step(p: Vector3) -> void:
	if not spawn([K.TRANSPORTER, K.GROUND], [p, at(0,100)]):
		return
	var old := id(K.TRANSPORTER)
	var data: Dictionary = ground.stats[K.TRANSPORTER]
	var part: int = data.organs.find(data.dmg_zones.find(Zone.WING))
	var initial_wing := pool.part_transform(old, part)
	var initial_root := pool.instances().slice(0, 12)
	trial.weather(true)
	damage.hit(id(K.GROUND), -1, 1e6, Vector3.INF, Vector3.UP, INF)
	pool.decay(3.)
	trial.weather(false)
	if not pool.reserve_pair(p, 0.):
		check(false, "reuse carrier and passenger slots")
		return
	trial.pending += 2
	trial.assault.flyer_count += 1
	var carrier := id(K.TRANSPORTER)
	var rider := id(K.GROUND)
	check(pool.resolve(carrier) == 0 and pool.resolve(old) < 0 and initial_wing.origin.is_finite() and
		pool.part_transform(carrier, part).is_equal_approx(initial_wing), "fresh wing pose before first tick")
	check(pool.embark(carrier, rider), "fresh passenger before first tick")
	var previous: int = game.kills
	for repeat_hit in 2:
		damage.hit(carrier, -1, 1e6, Vector3.INF, Vector3.UP, INF)
	check(pool.instances().slice(0, 12) == initial_root and pool.falling_count() == 1 and
		trial.pending == 1 and game.kills == previous + 1, "one fresh fall before first movement")
	check(pool.flight_info(rider).dropping and pool.flight_totals().falls == 1 and
		not pool.flight_totals().active_passengers, "release the fresh passenger exactly once")
	pool.decay(3.)
	check(not pool.falling_count() and pool.resolve(rider) == 1, "early fall expires without removing the passenger")

# Separate the native step from event delivery, as when a simultaneous
# melee hit destroys the gate. The queued egg must never enter the scene.
func _terminal_step() -> void:
	var start := Vector3(0., game.balance.thunderwing_altitude, 90.)
	game.player.respawn(start - Vector3.UP * 2., true)
	if not spawn([K.THUNDERWING, K.KAMIKAZE, K.TRANSPORTER, K.GROUND],
			[start, Vector3(-12.,20.,170.), Vector3(12.,20.,170.), at(12.,170.)]):
		return
	var rider := id(K.GROUND)
	check(pool.embark(id(K.TRANSPORTER), rider), "load before the terminal step")
	tick(119)
	for frame in 2:
		ground.roles.before_step()
		routes.advance(DT)
		if pool.flight_totals().eggs == 1:
			break
		ground.roles.after_step()
		pool.reindex()
	check(pool.flight_totals().eggs == 1 and event_log.is_empty() and pool.flight_info(rider).held,
		"egg queued with an occupied seat")
	var previous: int = game.kills
	var revisions := []
	var changed := func() -> void: revisions.append(pool.passenger_revision())
	game.passenger_changed.connect(changed)
	pool.air_weather(true, 0.)
	game.defeat("Проверка завершения матча")
	ground.roles.after_step()
	ground.roles.after_step()
	game.passenger_changed.disconnect(changed)
	check(trial.pending == 1 and pool.population()[0] == 1 and not trial.assault.flyer_count and
		ground.air.casualties == 3 and trial.sources.size() == 3, "terminal losses accounted once")
	check(pool.flight_info(rider).dropping and revisions == [pool.passenger_revision()],
		"one passenger notification after defeat")
	check(event_log.size() == 3 and pool.role_events().is_empty() and game.kills == previous and
		not ground.events.get("detonations", 0) and not ground.events.get("egg", 0),
		"no attack, projectile, reward or repeated loss after defeat")
