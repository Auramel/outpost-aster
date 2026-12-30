extends "res://tests/swarm_fixture.gd"
# --headless --fixed-fps 60 --script tests/swarm_flight.gd -- --automated --batch
# The same starts and world geometry as flyer_altitude, legacy_roles and
# horde_air. The fixture never adds a legacy actor to the running scene.
const Air := preload("res://scripts/horde_air.gd")
const Roles := preload("res://scripts/legacy_roles.gd")
const Zone = AsterDamage.Zone

func exercise() -> void:
	seed(723)
	game.daylight.set_clock(150., true)
	game.player.alive = false
	_cruise()
	_grid()
	_launch()
	_obstacle()
	_ledge()
	_needle()
	_search()
	_dives()
	_detonation()
	_reservation()
	_transport()
	_landing()
	_shelves()
	_bomber()
	_rebuilt_wall()
	_fall_edges()

func _mode(handle: int, state: String, limit: int) -> bool:
	for frame in limit:
		if pool.flight_info(handle).get("mode", "") == state:
			return true
		tick()
	return pool.flight_info(handle).get("mode", "") == state

func _cruise() -> void:
	var kinds := [K.FLYER, K.KAMIKAZE, K.TRANSPORTER, K.THUNDERWING]
	if not spawn(kinds, [Vector3(-9,30,132), Vector3(0,30,132), Vector3(9,30,132), Vector3(18,30,132)]):
		return
	var gun: AsterTurret = game.get_node("DRAGONFLY_03_Installed")
	var height := gun._head.global_position.y
	var spread := 0.
	for frame in 360:
		tick()
		if frame == 0:
			var wall := instance_from_id(pool.flight_info(id(K.KAMIKAZE)).victim) as AsterStructure
			check(wall != null and wall.blocking and not wall.is_core, "low attacker chooses a blocking wall")
			for k in [K.FLYER, K.TRANSPORTER, K.THUNDERWING]:
				var aim := instance_from_id(pool.flight_info(id(k)).victim)
				check(aim is AsterTurret or aim is AsterTurretSite, "mount before wall %d" % k)
		if frame >= 270:
			for k in [K.FLYER, K.KAMIKAZE, K.TRANSPORTER]:
				var level := Roles.LOW_FLIGHT if k == K.KAMIKAZE else height
				spread = maxf(spread, absf(pool.track(id(k))[0].y - level))
	check(spread < .12, "HQ-14 cruise heights within .12 m")
	check(absf(pool.positions()[3].y - game.balance.thunderwing_altitude) < .12, "bomber overhead altitude")
	for i in kinds.size():
		var speed: float = ground.stats[kinds[i]].speed
		var track := pool.track(id(kinds[i]))
		check(absf(AsterArt.horizontal(track[1]).length() - speed) < .02 and track[0].z < 95.,
			"full forward speed %d" % kinds[i])

func _grid() -> void:
	var kinds := [K.FLYER, K.FLYER]
	var points := [Vector3(-.9,21,130), Vector3(.9,21,130)]
	for i in 96:
		kinds.append(K.FLYER)
		points.append(Vector3((i % 12 - 6) * 5., 22. + i % 2, 145. + (i / 12) * 6.))
	if not spawn(kinds, points):
		return
	tick()
	var a: Vector3 = pool.flight_info(id(K.FLYER)).drift
	var b: Vector3 = pool.flight_info(id(K.FLYER, 1)).drift
	check(a.x < 0 and a.is_equal_approx(-b) and is_equal_approx(a.length(),
		2.7 * (1. - 1.8 / AsterAssault.AIR_SPACING)), "spatial field preserves exact pair force")
	var count: int = pool.flight_totals().neighbor_pairs
	check(count > 0 and count < kinds.size() * 12, "bounded adjacent-cell visits in sparse formation")
	tick(5)
	check(pool.flight_totals().neighbor_pairs == count, "six-step HQ-14 separation cadence")
	tick()
	check(pool.flight_totals().neighbor_pairs > count, "separation recomputed with live positions")

func _launch() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 720314
	var f := Air._route(game.balance, game.nests, 0, random, 60)
	if not spawn([K.FLYER], [at(0, 100)]):
		return
	var handle := id(K.FLYER)
	var invalid := f.ticks.duplicate()
	invalid[2] = invalid[1]
	check(not pool.formation(handle, f.points, invalid, Air.RUN_IN, f.lane, 0), "reject malformed nest clocks")
	check(pool.formation(handle, f.points, f.ticks, Air.RUN_IN, f.lane, 0), "real horde launch")
	tick(f.ticks[1])
	check(pool.positions()[0].is_equal_approx(f.origin) and pool.flight_info(handle).mode == "launch", "hold inside shaft")
	tick(f.ticks[2] - f.ticks[1])
	check(pool.positions()[0].distance_to(f.points[2]) < .01 and pool.flight_info(handle).mode == "formation",
		"ascend on predicted tick")
	tick(f.ticks[Air.RUN_IN] - f.ticks[2])
	check(pool.positions()[0].distance_to(f.points[Air.RUN_IN]) < .01 and pool.flight_info(handle).mode == "cruise",
		"handoff at attack line on original clock")
	check(pool.flight_totals().launches == 1, "one accepted launch")
	if not spawn([K.FLYER], [at(0, 100)]):
		return
	handle = id(K.FLYER)
	check(pool.formation(handle, f.points, f.ticks, Air.RUN_IN, f.lane, 0), "wounded flight")
	tick(f.ticks[2] + 8)
	var wing: int = ground.stats[K.FLYER].dmg_zones.find(Zone.WING)
	damage.hit(handle, ground.stats[K.FLYER].organs.find(wing), game.balance.wing_hp * .5, Vector3.INF, Vector3.UP, INF)
	tick()
	var state := pool.flight_info(handle)
	check(state.end == 0 and state.mode == "cruise" and state.wing_factor < 1., "damaged wing breaks formation")
	tick(100)
	check(absf(AsterArt.horizontal(pool.track(handle)[1]).length() - game.balance.flyer_speed * state.wing_factor) < .03,
		"physical slowing after wing damage")

func _obstacle() -> void:
	if not spawn([K.FLYER], [Vector3(0,21,125)]):
		return
	# A thin solid across the direct approach forces a climb. Verify that
	# the hull crosses its plane only after clearing the upper edge.
	var barrier := AsterArt.collider(game, Vector3(16, 5, .15), Vector3(0, 21, 119), AsterArt.SOLID)
	var clear := true
	var crossed := false
	for frame in 200:
		tick()
		var p := pool.positions()[0]
		if absf(p.z - 119.) < .45 and p.y + .64 < 23.5:
			clear = false
		if p.z < 116.:
			crossed = true
			break
	check(clear and crossed and pool.flight_totals().world_sweeps > 0, "climb and resume beyond solid barrier")
	barrier.free()

func _ledge() -> void:
	if not spawn([K.FLYER], [Vector3(0,21,125)]):
		return
	# Climbing the front wall directly would pin the hull under the lip.
	var wall := AsterArt.collider(game, Vector3(16, 5, .15), Vector3(0, 21, 119), AsterArt.SOLID)
	var lip := AsterArt.collider(game, Vector3(3.8, .15, 8), Vector3(0, 22.7, 125), AsterArt.SOLID)
	var skirted := false
	var crossed := false
	var previous := pool.positions()[0]
	var jump := false
	for frame in 360:
		tick()
		var p := pool.positions()[0]
		jump = jump or p.distance_to(previous) > (game.balance.flyer_speed + 7.) * DT
		previous = p
		skirted = skirted or absf(p.x) > 1.9 and p.z > 121.
		if p.z < 116.:
			crossed = true
			break
	check(skirted and crossed and not jump, "escape a blocked climb under a ledge without teleporting")
	lip.free()
	wall.free()

func _needle() -> void:
	var player: AsterPlayer = game.player
	player.respawn(Vector3(0,1,36), true)
	player.velocity = Vector3.RIGHT * 4.
	if not spawn([K.FLYER], [Vector3(0,8,52)]):
		return
	var hornet := id(K.FLYER)
	tick()
	check(pool.flight_info(hornet).mode == "needle_aim" and event_log.is_empty(), "tail preparation")
	tick(ceili(Roles.NEEDLE_AIM / DT) - 1)
	check(event_log.is_empty(), "no early needle")
	tick()
	var shot := event_log.front() as Dictionary if not event_log.is_empty() else {}
	check(shot.get("type") == "quill" and pool.flight_info(hornet).spent, "one committed needle before closing")
	if not shot.is_empty():
		var point := player.global_position + Vector3.UP * .90
		var aim := point + player.velocity * (point.distance_to(shot.from) * .70 / AsterBugProjectile.QUILL_SPEED)
		check(aim.distance_to(shot.to) < .001, "native quill leads moving player")
	player.velocity = Vector3.ZERO
	var hp := player.hp
	check(_mode(hornet, "dive", 200) and _mode(hornet, "recover", 150) and player.hp < hp,
		"dive, contact, pull-up")
	check(not pool.flight_info(hornet).spent and pool.flight_totals().needles == 1, "rearm only on exit")
	hp = player.hp
	check(_mode(hornet, "dive", 200) and _mode(hornet, "recover", 150) and player.hp < hp, "repeat dive")
	if not spawn([K.FLYER], [Vector3(0,8,52)]):
		return
	hornet = id(K.FLYER)
	tick(12)
	cut(hornet, ground.stats[K.FLYER].dmg_zones.find(Zone.TAIL))
	hp = player.hp
	check(_mode(hornet, "recover", 330) and pool.flight_totals().needles == 0, "severed tail cancels pending shot")
	var expected := AsterDamage.after_armor(game.balance.flyer_damage * game.balance.claw_damage_factor,
		game.balance.player_armor, game.balance.melee_penetration)
	check(is_equal_approx(hp - player.hp, expected), "claws after tail loss use reduced damage")

func _search() -> void:
	var player: AsterPlayer = game.player
	player.respawn(at(0,62), true)
	if not spawn([K.FLYER], [Vector3(0,7,77)]):
		return
	var hornet := id(K.FLYER)
	tick(3)
	check(pool.flight_info(hornet).victim == player.get_instance_id(), "player overrides base")
	player.global_position = at(0, 250)
	tick(10)
	check(not pool.flight_info(hornet).victim and pool.recon(hornet).searching, "pursue last visible point")
	tick(ceili(game.balance.player_search_time / DT))
	check(pool.flight_info(hornet).victim != 0 and not pool.recon(hornet).searching, "return to assault after search")

func _dives() -> void:
	var origin := at(0,62)
	game.player.respawn(origin, true)
	var kinds := []
	var starts := []
	for i in 8:
		kinds.append(K.FLYER)
		starts.append(origin + Vector3(4.4,4.,0.).rotated(Vector3.UP, TAU * i / 8.))
	if not spawn(kinds, starts):
		return
	var peak := 0
	for frame in 22:
		tick()
		var diving := 0
		for handle in pool.role_handles(K.FLYER):
			var flight := pool.flight_info(handle)
			diving += int(flight.mode == "dive" and flight.victim == game.player.get_instance_id())
		peak = maxi(peak, diving)
	check(peak == AsterAssault.PLAYER_DIVE_LIMIT, "three simultaneous player dives, others orbit")
	var kills: int = game.kills
	trial.weather(true)
	check(trial.pending == 0 and game.kills == kills and pool.flight_totals().player_dives == 0,
		"storm interrupts all dives without reward")

func _detonation() -> void:
	var origin := at(0,62)
	var player: AsterPlayer = game.player
	player.respawn(origin, true)
	if not spawn([K.KAMIKAZE], [origin + Vector3(0, 4, 4)]):
		return
	var attacker := id(K.KAMIKAZE)
	var kills: int = game.kills
	var hp := player.hp
	check(_mode(attacker, "dive", 10), "kamikaze aims at player")
	tick(120)
	check(player.hp < hp and pool.resolve(attacker) == -1 and game.kills == kills and
		ground.events.get("detonations", 0) == 1, "one contact detonation without kill")
	player.alive = false

func _reservation() -> void:
	if not spawn([K.TRANSPORTER, K.TRANSPORTER, K.GROUND, K.GROUND],
			[Vector3(-1,15,62), Vector3(3,15,62), at(-1,59), at(3,120)]):
		return
	var carrier := id(K.TRANSPORTER)
	var other := id(K.TRANSPORTER, 1)
	var passenger := id(K.GROUND)
	var initial := pool.positions()[2]
	tick(8)
	check(pool.flight_info(passenger).carrier == carrier and pool.flight_info(carrier).passenger == passenger and
		not pool.flight_info(other).passenger and not pool.flight_info(carrier).loaded, "exclusive reservation before lift")
	check(pool.positions()[2].z < initial.z and pool.flight_totals().active_passengers == 0, "reserved soldier still marches")
	damage.hit(carrier, -1, 1e6, Vector3.INF, Vector3.UP, INF)
	check(not pool.flight_info(passenger).carrier and not pool.flight_info(passenger).dropping, "release reservation on death")
	tick(32)
	check(pool.flight_info(other).passenger == passenger, "another free carrier can reserve the same ID")

func _transport() -> void:
	if not spawn([K.GROUND, K.TRANSPORTER], [at(-1,54), Vector3(-1,21,70)]):
		return
	var carrier := id(K.TRANSPORTER)
	var passenger := id(K.GROUND)
	check(pool.role_entry(passenger, PackedVector3Array([Vector3(-1,0,19)]), 0), "incoming route")
	var leg: int = ground.stats[K.GROUND].dmg_zones.find(Zone.LEG)
	cut(passenger, leg)
	var hp := pool.health(passenger)
	var speed: float = info(K.GROUND).leg_factor
	var peak := 0.
	var attached := false
	var crossed := false
	var passage := AsterRedCanyon.authored(AsterSpecialFlyer.DELIVERY_PASSAGE)
	var original := Vector3.INF
	var replacement := Vector3.INF
	var obstruction: CollisionObject3D
	for frame in 1350:
		tick()
		var state := pool.flight_info(carrier)
		var cargo := pool.flight_info(passenger)
		if cargo.held:
			attached = attached or (state.loaded and state.passenger == passenger and cargo.carrier == carrier)
			peak = maxf(peak, pool.track(carrier)[0].y)
			crossed = crossed or pool.positions()[1].distance_to(passage) < 1.
			if state.drop_leg == 2 and not is_instance_valid(obstruction):
				# A new collision in the selected column after the route is
				# committed must invalidate the previous clearance.
				original = state.delivery[2]
				var site := original - Vector3.UP * AsterSpecialFlyer.DELIVERY_CLEAR_HEIGHT
				obstruction = AsterArt.collider(game, Vector3(.45, 1.3, .45), site + Vector3.UP * .65, AsterArt.SOLID)
			if state.drop_leg == 2 and original != state.delivery[2]:
				replacement = state.delivery[2]
		elif cargo.dropping or cargo.stun > 0.:
			break
	if is_instance_valid(obstruction):
		obstruction.free()
	check(attached and crossed and absf(peak - game.balance.flyer_cruise_height) < .25, "pickup, climb and safe passage")
	check(replacement.is_finite() and replacement != original and pool.flight_totals().deliveries == 1,
		"recheck live landing column and choose another clear site")
	check(_mode(passenger, "transport_stun", 90) and pool.positions()[0].z < 0. and
		absf(pool.positions()[0].y + AsterSpecialFlyer.DELIVERY_CLEAR_HEIGHT - replacement.y) < .30, "courtyard landing")
	check(_mode(passenger, "ground", 8) and pool.health(passenger) == hp and info(K.GROUND).leg_factor == speed and
		pool.population()[0] == 2 and pool.flight_totals().active_passengers == 0, "same wounded walker after brief stun")
	check(not pool.flight_info(carrier).loaded and pool.flight_info(carrier).victim != 0, "empty carrier resumes assault")

func _landing() -> void:
	# Two simultaneous losses over the same ground point. The first
	# stunned passenger occupies its landing spot before the second falls.
	var low := at(0, 62) + Vector3.UP * 5.
	if not spawn([K.TRANSPORTER, K.TRANSPORTER, K.GROUND, K.GROUND],
			[low, low + Vector3.UP * 4., at(-2,62), at(2,62)]):
		return
	var boarded := pool.embark(pool.handle(0), pool.handle(2)) and pool.embark(pool.handle(1), pool.handle(3))
	check(boarded, "two distinct occupied seats above the same landing column")
	for i in 2:
		damage.hit(pool.handle(i), -1, 1e6, Vector3.INF, Vector3.UP, INF)
	var landed := _mode(pool.handle(3), "transport_stun", 110)
	var radius: float = ground.stats[K.GROUND].capsule.x
	var spacing := pool.positions()[2].distance_to(pool.positions()[3])
	check(landed and pool.flight_info(pool.handle(2)).stun > 0. and spacing >= 2. * radius - .001,
		"stunned passengers reserve separate supported ground spots")
	var second := pool.handle(3)
	game.player.respawn(at(3.,62.), true)
	for frame in 125:
		if pool.flight_info(second).stun < .34:
			break
		tick()
	check(pool.recon(second).searching, "player seen while the passenger is stunned")
	game.player.global_position = at(0.,250.)
	check(_mode(second, "ground", 24) and pool.recon(second).searching,
		"passenger keeps last sighting when a ground route replaces the fall")
	game.player.alive = false
	tick(125)
	check(pool.flight_info(pool.handle(2)).mode == "ground" and pool.flight_info(pool.handle(3)).mode == "ground",
		"both fallen passengers resume their own route")

func _shelves() -> void:
	# Three high shelves from the full key-71 approach. Use the actual
	# collision world and inspect the whole carried capsule at every step.
	var sites := [Vector2(-31.79755,440.13617), Vector2(49.82948,480.96661), Vector2(28.89617,492.40137)]
	var starts := []
	for site: Vector2 in sites:
		starts.append(at(site.x, site.y) + Vector3.UP * 1.52)
	for i in 3:
		starts.append(at(i * 5., 60.))
	if not spawn([K.TRANSPORTER,K.TRANSPORTER,K.TRANSPORTER,K.GROUND,K.GROUND,K.GROUND], starts):
		return
	for i in 3:
		check(pool.embark(pool.handle(i),pool.handle(i+3)), "load at shelf %d" % i)
	var body: Vector4 = ground.stats[K.GROUND].capsule
	var volume := CapsuleShape3D.new()
	volume.radius = body.x
	volume.height = body.y
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = volume
	q.collision_mask = AsterFlyingBug.COVER
	var hits := 0
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	for frame in 600:
		tick()
		var positions := pool.positions()
		for i in 3:
			q.transform = Transform3D(Basis(), positions[i+3] + Vector3.UP * body.z)
			hits += int(not space.intersect_shape(q, 1).is_empty())
	check(hits == 0, "passenger hulls stay clear of sloping rock during descent")
	for i in 3:
		check(starts[i].z - pool.positions()[i].z > 60. and pool.flight_info(pool.handle(i)).loaded,
			"loaded carrier clears shelf %d" % i)

func _bomber() -> void:
	var gun: AsterTurret = game.turrets[0]
	for mount: AsterTurret in game.turrets:
		if mount.global_position.y > gun.global_position.y:
			gun = mount
	var start := gun.attack_position()
	start.y = game.balance.thunderwing_altitude
	if not spawn([K.THUNDERWING], [start]):
		return
	var bomber := id(K.THUNDERWING)
	tick(119)
	check(pool.flight_info(bomber).mode == "bombing" and pool.flight_totals().eggs == 0, "two-second warning")
	tick(2)
	check(pool.flight_totals().eggs == 1, "first live egg")
	var interval := ceili(game.balance.egg_delay / DT)
	tick(interval * 11)
	var slots := []
	for e in event_log:
		if e.type == "egg":
			slots.append(e.egg)
	check(slots == range(12) and pool.flight_info(bomber).released == 12, "entire rack in original order")
	tick(interval * 2)
	check(pool.flight_totals().eggs == 12 and pool.positions()[0].y < start.y, "empty bomber returns to ordinary attack")

	# The player disappears during the warning, exposing a live gun
	# directly below. There is no second approach to restart the timer.
	game.player.respawn(start - Vector3.UP * 2., true)
	if not spawn([K.THUNDERWING], [start]):
		return
	bomber = id(K.THUNDERWING)
	tick(100)
	check(pool.flight_info(bomber).mode == "bombing" and pool.flight_info(bomber).victim == game.player.get_instance_id(),
		"warning starts over the visible player")
	game.player.alive = false
	tick(21)
	check(pool.flight_info(bomber).victim == gun.get_instance_id() and pool.flight_totals().eggs == 1,
		"nearby replacement target retains the original warning deadline")

func _rebuilt_wall() -> void:
	var start := Vector3(-1., 23., 61.)
	if not spawn([K.TRANSPORTER, K.GROUND], [start, at(-1.,61.)]):
		return
	var carrier := pool.handle(0)
	var passenger := pool.handle(1)
	check(pool.embark(carrier, passenger), "load before the wall changes")
	tick()
	var route := pool.flight_info(carrier)
	if route.drop_leg < 0:
		check(false, "chart an initial landing")
		return
	var site: Vector3 = route.delivery[2] - Vector3.UP * AsterSpecialFlyer.DELIVERY_CLEAR_HEIGHT
	var wall: AsterStructure
	var best := INF
	for section: AsterStructure in game.walls:
		if section.authored_section.is_empty() or section.is_gate or not section.blocking:
			continue
		var distance := section.closest_point(site).distance_squared_to(site)
		if distance < best:
			wall = section
			best = distance
	if wall == null:
		check(false, "find the authored wall closest to the landing site")
		return
	wall.damage(1e6, INF)
	tick(30)
	check(not wall.blocking and pool.flight_info(passenger).held, "an open breach near a planned landing")
	wall.repair(wall.max_hp)
	wall.tick(DT)
	check(wall.blocking and pool.flight_info(carrier).loaded, "rebuild the real wall before passage")
	check(_mode(passenger, "transport_stun", 1100) and pool.flight_totals().deliveries == 1,
		"safe delivery behind the rebuilt wall")

	damage.hit(carrier, -1, 1e6, Vector3.INF, Vector3.UP, INF)
	damage.hit(passenger, -1, 1e6, Vector3.INF, Vector3.UP, INF)
	pool.decay(3.)
	if not pool.reserve_pair(start, 0.):
		check(false, "admit a new pair after both falls")
		return
	var fresh := pool.admissions()
	check(pool.resolve(carrier) < 0 and pool.resolve(passenger) < 0 and pool.resolve(fresh[0]) == 0 and
		pool.resolve(fresh[1]) == 1, "same slots with two fresh generations")
	check(not pool.embark(fresh[0], passenger) and not pool.embark(carrier, fresh[1]) and
		pool.embark(fresh[0], fresh[1]) and pool.flight_info(fresh[1]).carrier == fresh[0],
		"neither stale handle can acquire the new seat")

func _fall_edges() -> void:
	# The centre lines all miss the platform by 16 cm. The upright dead
	# hulls, including the carried walker, must still catch its edge.
	var kinds := [K.THUNDERWING, K.FLYER, K.TRANSPORTER, K.GROUND, K.KAMIKAZE]
	var starts := [Vector3(-.16,16,50), Vector3(-.16,16,55), Vector3(-.16,16,60), at(4,72), Vector3(-.16,16,70)]
	if not spawn(kinds, starts):
		return
	var edge := AsterArt.collider(game, Vector3(3.,.30,32.), Vector3(1.5,11.85,62.), AsterArt.SOLID)
	check(pool.embark(pool.handle(2), pool.handle(3)), "passenger above the edge")
	var seat := pool.positions()[3]
	# Only the kamikaze is beyond Z=65 after its neighbour seats the rider.
	# Its living pose bobs with the wings. The hidden slot stays at the
	# physical impact point at zero yaw until the .12 s clip expires.
	var isolate: Array[Plane] = [Plane(Vector3.FORWARD, -65.)]
	var impact: Vector3 = starts[4]
	var anchor := PackedFloat32Array([1.,0.,0.,impact.x, 0.,1.,0.,impact.y, 0.,0.,1.,impact.z])
	var attacker := pool.handle(4)
	check(pool.render_parts(Transform3D.IDENTITY, isolate, false) and pool.view_metrics().parts > 0,
		"kamikaze visible before detonation")
	for i in [3,2,1,0,4]:
		damage.hit(pool.handle(i), -1, 1e6, Vector3.INF, Vector3.UP, INF)
	damage.hit(attacker, -1, 1e6, Vector3.INF, Vector3.UP, INF)
	var stationary := true
	var hidden := true
	for frame in 8:
		if frame > 0:
			pool.decay(DT)
		var rows := pool.instances()
		stationary = stationary and rows.size() == 80 and rows.slice(4*16, 4*16 + 12) == anchor
		hidden = hidden and pool.render_parts(Transform3D.IDENTITY, isolate, false) and pool.view_metrics().parts == 0
	check(stationary and pool.resolve(attacker) < 0 and trial.pending == 0 and ground.events.get("detonations",0) == 1,
		"kamikaze detonates once without a falling shell")
	check(hidden, "no kamikaze parts rendered from detonation through the final clip tick")
	for frame in 43:
		pool.decay(DT)
	var landed := pool.instances()
	check(landed.size() == 64 and pool.falling_count() == 4, "only the kamikaze shell has expired")
	if landed.size() == 64:
		var bomber_y := 12. - .585 + (1.12 / 2. - .48) + sqrt(.48 * .48 - .16 * .16)
		var hull: Vector4 = ground.stats[K.GROUND].capsule
		var rider_y := 12. - hull.z + (hull.y * .5 - hull.x) + sqrt(hull.x * hull.x - seat.x * seat.x)
		check(absf(landed[7] - bomber_y) < .04 and absf(landed[3*16+7] - rider_y) < .04,
			"short upright bomber and original passenger hulls rest on the edge")
		check(absf(landed[16+7] - 12.) < .65 and absf(landed[2*16+7] - 12.) < .95,
			"hornet and transporter roll on the platform instead of falling through")
	edge.free()
	pool.decay(3.)
	check(pool.falling_count() == 0 and pool.instances().is_empty(), "fall clips release all four slots")

	# A wall blocks the advancing capsule horizontally, not vertically.
	if not spawn([K.THUNDERWING], [Vector3(0.,23.,76.)]):
		return
	tick(30)
	var at_impact := pool.positions()[0]
	var forward := pool.track(pool.handle(0))[1].z
	var barrier := AsterArt.collider(game, Vector3(12.,12.,.1), at_impact - Vector3(0,4,1), AsterArt.SOLID)
	damage.hit(pool.handle(0), -1, 1e6, Vector3.INF, Vector3.UP, INF)
	for frame in 30:
		pool.decay(DT)
	var sliding := pool.instances()
	check(forward < -3. and sliding[11] > at_impact.z - .65 and sliding[7] < at_impact.y - 2.,
		"a side contact during a fall does not suspend the body above ground")
	barrier.free()
