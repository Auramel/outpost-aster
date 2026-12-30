extends "res://tests/swarm_fixture.gd"

const Plan := preload("res://scripts/horde_air.gd")

# Interrupt a real warning, then interrupt an active salvo. Weather is
# sampled by before_step on the same tick as normal flight and release.
func exercise() -> void:
	seed(723)
	game.daylight.set_clock(150., true)
	game.player.alive = false
	var gun: AsterTurret = game.turrets[0]
	for mount: AsterTurret in game.turrets:
		if mount.global_position.y > gun.global_position.y:
			gun = mount
	var start := gun.attack_position()
	start.y = game.balance.thunderwing_altitude
	if not spawn([K.THUNDERWING], [start]):
		return
	var before: int = game.kills
	var handle := id(K.THUNDERWING)
	tick(119)
	check(pool.flight_info(handle).mode == "bombing" and pool.flight_totals().eggs == 0,
		"an armed bomber is warning before release")
	game.daylight._storm_left = 60.
	tick(4)
	check(pool.resolve(handle) < 0 and pool.flight_totals().eggs == 0 and trial.pending == 0,
		"storm before the first drop supersedes the warning")
	check(game.kills == before and ground.air.casualties == 1, "one uncredited weather loss")

	game.daylight._storm_left = 0.
	if not spawn([K.THUNDERWING], [start]):
		return
	handle = id(K.THUNDERWING)
	tick(121)
	var shot: AsterBugProjectile
	for child in game.get_children():
		if child is AsterBugProjectile and child._swarm_source == handle:
			shot = child
	var state := pool.flight_info(handle)
	check(state.mode == "bombing" and state.released == 1 and shot != null,
		"one falling egg and the remaining rack still attached")
	if shot == null:
		return
	var origin := shot.global_position
	game.daylight._storm_left = 60.
	tick()
	check(pool.resolve(handle) < 0 and trial.pending == 0 and game.kills == before,
		"storm ends the salvo without a second kill or award")
	check(shot._swarm_source == handle and not shot.is_queued_for_deletion(),
		"released egg survives its carrier in the storm")
	for frame in 300:
		tick()
		shot._physics_process(DT)
		if shot.is_queued_for_deletion():
			break
	check(shot.global_position.y < origin.y and shot.is_queued_for_deletion() and shot._left > 0. and not game.lost,
		"egg falls under gravity and detonates before expiry")
	var released := []
	for event in event_log:
		if event.type == "egg":
			released.append(event.egg)
	check(released == [0] and pool.flight_totals().eggs == 1 and ground.air.casualties == 1,
		"no release of attached eggs or repeated weather losses")
	game.daylight._storm_left = 0.
	_storm_in_shafts()

func _storm_in_shafts() -> void:
	var nests: PackedVector3Array = game.nests
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	var flights: Array[Plan.Flight] = []
	var roster := []
	var starts := []
	for i in nests.size():
		var route := Plan._route(game.balance, nests, 410 + posmod(i - 410, nests.size()), rng, 60)
		flights.append(route)
		roster.append(route.kind)
		starts.append(route.origin)
	for route in flights:
		roster.append(K.GROUND)
		starts.append(route.origin - Vector3.UP * 1.43)
	if not spawn(roster, starts):
		return
	var before: int = game.kills
	var passengers := PackedInt64Array()
	for i in flights.size():
		var route := flights[i]
		var seat := pool.handle(i + flights.size())
		if not pool.formation(pool.handle(i), route.points, route.ticks, Plan.RUN_IN, route.lane, seat):
			check(false, "load passengers before departure")
			return
		passengers.append(seat)
	game.daylight._storm_left = 60.
	tick()
	check(trial.pending == passengers.size() and game.kills == before and pool.flight_totals().falls == passengers.size(),
		"storm in occupied shafts kills the carriers and releases each passenger once")
	tick(300)
	var resumed := 0
	for handle in passengers:
		resumed += int(pool.flight_info(handle).get("mode","") == "ground" and pool.health(handle) > 0.)
	check(resumed == passengers.size() and pool.flight_totals().active_passengers == 0,
		"each original passenger finds support below its nest and resumes marching")
	game.daylight._storm_left = 0.
