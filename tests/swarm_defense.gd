extends "res://tests/swarm_fixture.gd"

const Type = AsterTurretTuning.Type
const FRONT := AsterTerrain.FRONT_APPROACH_Z
var aa: AsterTurret

func exercise() -> void:
	game.daylight.set_clock(150., true)
	for gun: AsterTurret in game.turrets:
		if gun.tuning.type == Type.DRAGONFLY and not gun.rebuilding:
			aa = gun
			break
	check(aa != null, "T-3 installed")
	if not aa:
		return
	_priority()
	_fragmentation()
	_tracking()

func _targets(family: int, minimum := 1) -> PackedInt64Array:
	return pool.rank_gun(Vector3(0, 0, 45), 100., 12., FRONT, minimum, game.balance.bulba_overlap_penalty,
		PackedVector3Array(), family)

func _priority() -> void:
	if not spawn([K.GROUND, K.FLYER, K.TRANSPORTER, K.THUNDERWING, K.KAMIKAZE],
			[at(0, 63), Vector3(3, 8, 59), Vector3(-3, 9, 54), Vector3(0, 15, 69), Vector3(8, 2, 75)]):
		return
	var passenger := id(K.GROUND)
	var carrier := id(K.TRANSPORTER)
	var hornet := id(K.FLYER)
	var bomber := id(K.THUNDERWING)
	var kamikaze := id(K.KAMIKAZE)
	check(_targets(Type.DRAGONFLY) == PackedInt64Array([kamikaze, hornet, bomber, carrier]), "T-3 priorities and empty grip")
	var direct := _targets(Type.THRESHER)
	check(direct.size() == 5 and direct[0] == passenger, "T-1 prefers ground")
	check(_targets(Type.STINGER) == PackedInt64Array([passenger]), "T-2 excludes aircraft")
	check(_targets(Type.BULBA) == PackedInt64Array([passenger]) and _targets(Type.BULBA, 2).is_empty(), "T-4 excludes aircraft from density")
	check(pool.artillery(FRONT, 100.)[0].size() == 1, "T-5 ground scan")
	check(not pool.mine_contact(at(8, 75), 1.) and pool.mine_contact(at(0, 63), 1.), "mine ignores low flyer")
	check(pool.embark(carrier, passenger), "load passenger")
	pool.reindex()
	check(_targets(Type.DRAGONFLY) == PackedInt64Array([kamikaze, carrier, hornet, bomber]), "loaded carrier priority")
	check(passenger not in _targets(Type.THRESHER) and _targets(Type.STINGER).is_empty()
		and _targets(Type.BULBA).is_empty() and pool.artillery(FRONT, 100.)[0].is_empty(), "no passenger lock")
	check(passenger in pool.contacts()[0] and passenger not in pool.contacts(true)[0]
		and pool.recon(carrier).delivery, "passenger independent of carrier marker")
	check(game.threat.estimate(game) > 0., "combined threat")
	damage.hit(passenger, -1, 1e6, Vector3.INF, Vector3.UP, INF)
	check(_targets(Type.DRAGONFLY) == PackedInt64Array([kamikaze, hornet, bomber, carrier]), "passenger death resets carrier priority")

func _fragmentation() -> void:
	var origin := at(0, 60)
	if not spawn([K.FLYER, K.FLYER, K.GROUND], [origin + Vector3.UP * 2., origin + Vector3(2, 2, 0), origin]):
		return
	var direct := id(K.FLYER)
	var other := id(K.FLYER, 1)
	var before := pool.health(other)
	var crawler := id(K.GROUND)
	var untouched := pool.health(crawler)
	game.special_round_impact(AsterTurretTuning.Payload.FRAGMENTATION, pool.track(direct)[0], Vector3.UP,
		aa.tuning.damage(), aa.tuning.penetration(), null, false, aa, direct)
	check(pool.health(other) < before and pool.health(direct) == before and pool.health(crawler) == untouched,
		"T-3 fragments hit only other airborne targets")

func _tracking() -> void:
	var pivot := aa._head.global_position
	if not spawn([K.FLYER, K.FLYER], [pivot + Vector3(1, 6, 32), pivot + Vector3(-5, 9, 43)]):
		return
	var near := id(K.FLYER)
	var far := id(K.FLYER, 1)
	var room: AsterCommandRoom = game.command_lift.room
	room.update_table(game.command_contacts(), game.orbital.point)
	var markers: Array = room.plotter.contacts
	check(near in markers and room.plotter.swarm_air.get(near, false), "air contact on map")
	if near in markers:
		# The headless renderer returns identity for every MultiMesh transform.
		var pose := room._beacon_pose(near, room.plotter.swarm_positions())
		check(is_equal_approx(pose.basis.y.length(), .095) and is_equal_approx(pose.origin.y, .0475)
			and room._signals.visible_instance_count == markers.size(), "raised air beacon")
		if DisplayServer.get_name() != "headless":
			check(room._signals.get_instance_transform(markers.find(near)).is_equal_approx(pose), "air beacon uploaded")
	var camera := Camera3D.new()
	game.add_child(camera)
	var point := pool.track(near)[0]
	camera.global_position = point + Vector3(0, 9, 1)
	camera.look_at(point)
	var intel = game.recon.contacts
	intel.tick(game, camera, .2, true, true)
	if intel.frames.has(near):
		intel.select(intel.frames[near].get_center())
	check(intel.swarm_id == near and pool.bounds(near).has_volume() and pool.recon(near).off_ground, "recon air track")
	aa.fill_for_test()
	aa._search = 0.
	var shots: AsterBallistics = game.ballistics
	for step in 120:
		aa.tick(DT, game.assault.enemies)
		if not shots._rounds.is_empty():
			break
	check(aa._swarm_id == near and shots._rounds.size() == 1, "T-3 fires on nearest flyer")
	cut(near, ground.stats[K.FLYER].dmg_zones.find(AsterDamage.Zone.WING))
	check(pool.gun_track(near, Type.DRAGONFLY, FRONT).is_empty() and intel.swarm_id == 0
		and not room.plotter.swarm_positions().has(near), "lost wing clears lock and marker")
	camera.free()
	aa.tick(DT, game.assault.enemies)
	check(aa._swarm_id == far, "T-3 reacquires on next tick")
	if not shots._rounds.is_empty():
		var bullet := shots._rounds[0]
		var start := bullet.position
		shots.tick(DT)
		check(bullet.position.distance_to(start) > 0. and bullet.position.is_equal_approx(bullet.point_at(DT))
			and is_equal_approx(bullet.duration * bullet.speed, game.balance.dragonfly_round_range), "fired round keeps trajectory and range")
		var distance := aa.detection_range() + 8.
		while bullet in shots._rounds and bullet.traveled < distance and bullet.flight_age < bullet.duration:
			shots.tick(DT)
		check(bullet.traveled >= distance and bullet.position.is_equal_approx(bullet.point_at(bullet.flight_age)),
			"original round passes the dead flyer beyond detection")
	tick(3)
	var pair := pool.gun_track(far, Type.DRAGONFLY, FRONT)
	if pair.size() == 2:
		var lead := aa._intercept(pivot, pair[0], pair[1], 0.)
		var arc := AsterBallistics.intercept(pivot, pair[0], pair[1], AsterBallistics.DRAGONFLY_SPEED)
		check(pair[1].length() > 0. and lead.is_equal_approx(arc) and not lead.is_equal_approx(pair[0]), "moving target lead")
		aa.tick(DT, game.assault.enemies)
		check(aa._swarm_id == far, "lock follows moving target")
	else:
		check(false, "moving flyer track")
	cut(far, ground.stats[K.FLYER].dmg_zones.find(AsterDamage.Zone.WING))
	var pitch := aa._elevation.rotation.x
	var fired := aa.shots_fired
	for step in 12:
		aa.tick(DT, game.assault.enemies)
	check(not aa._swarm_id and aa.shots_fired == fired and is_equal_approx(aa._elevation.rotation.x, pitch),
		"no tracking or fire at falling bodies")
