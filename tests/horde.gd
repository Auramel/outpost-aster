extends SceneTree

# --headless --fixed-fps 60 --script tests/horde.gd -- --automated
# Add --march for the complete approach from the hive without defenders.
# Add --cost instead to time audio selection, blast submission and a single mass kill.
const GAME := preload("res://scenes/outpost.tscn")
const Kind := AsterBug.Kind
const SEED := 723
const CONTACT := 150.0

var game: Node
var assault: AsterAssault
var failures := 0
var checks := 0
var last_release := -1.0
var staggered := true
var screened := true
var allowed := true
var origins := {}
var last_ground := 0.0
var first_air := INF
var air_lanes := Vector2.ZERO

func _initialize() -> void:
	_run.call_deferred()

func _expect(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", label)
	else:
		print("PASS ", label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or Engine.physics_ticks_per_second != 60:
		quit(1)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-horde-%d.cfg" % OS.get_process_id())
	if "--march" in args:
		await _march()
	elif "--cost" in args:
		await _cost()
	else:
		await _lifecycle()
		await _weather()
		await _awards()
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER HORDE checks=", checks, " failures=", failures)
	quit(1 if failures else 0)

func _fresh() -> void:
	if is_instance_valid(game):
		game.free()
	seed(SEED)
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([0, 0, 0, 0])
	game.balance.horde_limit = 300
	root.add_child(game)
	current_scene = game
	assault = game.assault
	game.player.global_position = Vector3(-14.59697, 2.4, 17.30684)
	game.player.rotation.y = PI + .028
	game.player.eye.rotation.x = .015
	game.daylight._storm_wait = 9999.
	game.daylight._clear_duration = 9999.
	assault._timer = INF
	assault._ground_timer = INF
	_expect(assault.horde.contact >= 600. and assault.horde.contact <= 900. and not assault.horde.active,
		"normal first contact scheduled 10–15 minutes from match start")
	assault.horde.schedule(CONTACT, SEED)
	assault.horde.released.connect(_track)
	await _frames(42)

func _frames(count: int) -> void:
	for frame in count:
		await physics_frame

func _track(bug: AsterBug) -> void:
	staggered = staggered and assault.elapsed > last_release
	last_release = assault.elapsed
	screened = screened and assault.screened_from_camera(game.get_world_3d(), game.player.eye.global_position, bug.global_position)
	allowed = allowed and bug.kind in [Kind.GROUND, Kind.SHOOTER, Kind.FLYER]
	if bug is AsterFlyingBug:
		first_air = minf(first_air, assault.elapsed)
		air_lanes.x = minf(air_lanes.x, bug.horde_lane)
		air_lanes.y = maxf(air_lanes.y, bug.horde_lane)
		allowed = allowed and bug.state == &"launch" and not game.daylight.storm_active()
	else:
		last_ground = assault.elapsed
		origins[bug.global_position] = true
		allowed = allowed and bug.state == &"incoming" and bug._confined_entry_points > 0 \
			and bug.march_scale >= AsterBalance.MARCH_SLOW and bug.march_scale <= AsterBalance.MARCH_FAST

func _lifecycle() -> void:
	await _fresh()
	var horde := assault.horde
	_expect(assault.ground_cap() == 125 and assault.flyer_cap() == 40 and assault.active_cap() == 165,
		"ordinary quotas before contact")
	var tank := assault.spawn_enemy(Vector3(0, 0, 100), Kind.TANK)
	tank.set_physics_process(false)
	var blockers: Array[AsterBug] = []
	for path in assault._cave_routes:
		var bug := assault.spawn_enemy(path[0])
		bug.set_physics_process(false)
		blockers.append(bug)
	assault.elapsed = horde._ground_start - 1.
	_expect(not assault._spawn_wave(false), "ground lull suppresses regular departures")
	await _frames(600)
	_expect(horde.active and horde.launched == Vector3i.ZERO and assault.enemies.size() == 13,
		"occupied mouths do not create visible or overlapping spawns")
	_expect(assault.ground_cap() == 260 and assault.flyer_cap() == 40 and assault.active_cap() == 300,
		"temporary event quotas")
	var opened := blockers.pop_back() as AsterBug
	var exit := opened.global_position
	opened.damage(1e6)
	game.player.damage(1e6, INF)
	_expect(not horde._available(game.player.eye.global_position + Vector3.BACK * 4.0),
		"the camera still excludes exposed departures during respawn")
	await _frames(120)
	_expect(not game.player.alive and horde.launched.x + horde.launched.y > 0 and origins.size() == 1 and origins.has(exit),
		"available exit continues operating during respawn")
	for blocker in blockers:
		blocker.damage(1e6)
	await _frames(840)
	_expect(game.player.alive and horde.launched.x + horde.launched.y <= 247 and assault.enemies.has(tank) and tank.kind == Kind.TANK,
		"the reservation counts existing enemies, does not replace dead blockers and preserves the tank")
	assault.elapsed = CONTACT - 30.05
	await _frames(8)
	var warnings := 0
	for event in game.hud._events:
		warnings += int("Орда" in event.text)
	_expect(warnings == 1, "one existing HUD notice 30 seconds before impact")
	var issued := horde.launched
	var alive := assault.enemies.size()
	assault.elapsed = CONTACT + game.balance.horde_duration
	await _frames(4)
	_expect(not horde.active and horde.number == 1 and horde.contact >= CONTACT + 600. and horde.contact <= CONTACT + 900.,
		"next attack is timed from contact, not from end of cleanup")
	_expect(assault.active_cap() == 165 and assault.enemies.size() == alive and horde.launched == issued \
		and assault.spawn_enemy(Vector3(10, 0, 200)) == null, "survivors above restored cap remain, without extra spawns")
	assault.elapsed += game.balance.horde_duration * .5
	var rate := horde.reinforcement_factor(false)
	_expect(rate > .45 and rate < .55, "ordinary quota ramps gradually after impact")
	assault.elapsed = horde._ground_start
	await _frames(10)
	_expect(horde.active and horde.number == 2 and horde.launched.x + horde.launched.y < 10,
		"repeat creates a new finite manifest")
	game.defeat("Контроль завершения партии")
	var frozen := assault.elapsed
	var frozen_issue := horde.launched
	await _frames(120)
	_expect(assault.elapsed == frozen and horde.launched == frozen_issue, "defeat stops the director")
	game.restart()
	await process_frame
	await process_frame
	game = current_scene
	assault = game.assault
	_expect(assault.horde.number == 0 and not assault.horde.active and assault.horde.launched == Vector3i.ZERO \
		and assault.elapsed < 1.0 and assault.active_cap() == 165, "restart forgets the previous wave")

func _weather() -> void:
	await _fresh()
	var horde := assault.horde
	var previous := assault.spawn_enemy(Vector3(0, 25, 300), Kind.FLYER)
	assault.elapsed = horde._air_start
	game.daylight._storm_wait = .01
	await _frames(3)
	game.daylight._storm_left = 2.
	await _frames(90)
	_expect(game.daylight.storm_active() and horde.launched.z == 0 and assault.flyer_count == 1 \
		and previous is AsterFlyingBug and previous._flight_disabled and is_equal_approx(previous.hp, previous.max_hp * .5) \
		and assault.spawn_enemy(Vector3(8, 25, 300), Kind.FLYER) == null,
		"storm grounds a live flyer and forbids horde and manual launches")
	await _frames(60)
	_expect(not game.daylight.storm_active() and horde.launched.z > 0 and horde.launched.z <= 4,
		"storm clearance does not release a backlog")
	await _frames(660)
	_expect(horde.launched.z < 35 and horde.launched.z > 20, "missed slots expire")
	var launched := horde.launched
	for bug: AsterBug in assault.enemies.duplicate():
		bug.damage(1e6, Vector3.INF, Vector3.UP, INF)
	await _frames(60)
	_expect(horde.launched == launched and assault.enemies.is_empty(), "mass losses cannot replenish the horde")
	assault.elapsed = CONTACT - game.balance.horde_warning
	await _frames(3)
	_expect(horde._warned and game.hud._events.all(func(event) -> bool: return not "Орда" in event.text),
		"no false alert after a complete wipe")

func _awards() -> void:
	await _fresh()
	for i in 9:
		assault.bug_defeated.emit(Vector3.ZERO, Kind.GROUND, null)
	assault.elapsed = assault.horde._ground_start
	await _frames(2)
	assault.bug_defeated.emit(Vector3.ZERO, Kind.GROUND, null)
	_expect(assault.horde.active and game.kills == 10 and game.combat_points == 200 and game.command_points == 65,
		"the tenth award carries over into the horde")
	for i in 9:
		assault.bug_defeated.emit(Vector3.ZERO, Kind.GROUND, null)
	assault.elapsed = CONTACT + game.balance.horde_duration
	await _frames(2)
	assault.bug_defeated.emit(Vector3.ZERO, Kind.GROUND, null)
	_expect(not assault.horde.active and game.kills == 20 and game.combat_points == 400 and game.command_points == 130,
		"the twentieth award carries over into the regular siege")

func _cost() -> void:
	await _fresh()
	assault.horde._begin()
	# Synthetic stationary roster, outside the measured interval.
	for i in 300:
		var kind := Kind.GROUND if i < 200 else (Kind.SHOOTER if i < 260 else Kind.FLYER)
		var at := Vector3((i % 20 - 9.5) * 1.8, 10.0 if i >= 260 else 0.0, 33.0 + (i / 20) * 1.6)
		assault.spawn_enemy(at, kind)
	_expect(assault.enemies.size() == 300, "cost fixture at capacity")
	var priorities := PackedInt64Array()
	var blasts := PackedInt64Array()
	var ear: Vector3 = game.player.eye.global_position
	for i in 88:
		var start := Time.get_ticks_usec()
		game.bug_movement_audio._refresh_priority(ear)
		var sound := Time.get_ticks_usec()
		game.effects.barrage_impact(Vector3(0, .5, 50), Vector3.UP, 24.0)
		var end := Time.get_ticks_usec()
		if i >= 8:
			priorities.append(sound - start)
			blasts.append(end - sound)
	priorities.sort()
	blasts.sort()
	_expect(game.orbital.start(Vector2(0, 50)), "orbital launch with full roster")
	var begin := Time.get_ticks_usec()
	game.orbital.tick(AsterOrbitalStrike.FLIGHT_TIME)
	var elapsed := Time.get_ticks_usec() - begin
	_expect(assault.enemies.is_empty() and game.kills == 300 and game.combat_points == 6600 and game.command_points == 2110,
		"mass defeat, HUD and actual reward signals on the impact tick")
	print("HORDE CPU us median/p95 audio=", priorities[39], "/", priorities[75],
		" effect=", blasts[39], "/", blasts[75], " orbital=", elapsed)

func _march() -> void:
	await _fresh()
	var seen := {}
	var crossings: Array[float] = []
	var first_wall := INF
	var peak := 0
	while assault.elapsed < CONTACT + game.balance.horde_duration and not game.lost:
		await physics_frame
		peak = maxi(peak, assault.enemies.size())
		if assault.elapsed < CONTACT - 40.:
			continue
		for bug in assault.enemies:
			if bug is AsterFlyingBug:
				continue
			if bug.global_position.z <= 60. and not seen.has(bug):
				crossings.append(assault.elapsed)
				seen[bug] = true
			if bug.global_position.z <= 27.:
				first_wall = minf(first_wall, assault.elapsed)
	for bug in assault.enemies:
		if not bug is AsterFlyingBug and not seen.has(bug):
			print("Late ", bug.state, " at ", bug.global_position, " route ", bug._entry_index, " / ", bug._entry.size())
	var burst := 0
	var left := 0
	for i in crossings.size():
		while crossings[i] - crossings[left] >= 10.:
			left += 1
		burst = maxi(burst, i - left + 1)
	print("HORDE march peak=", peak, " crossings=", crossings.size(), " in10=", burst, " Z27=", first_wall)
	_expect(peak == 300 and assault.horde.launched == Vector3i(200, 60, 40), "finite unopposed roster")
	_expect(air_lanes.y - air_lanes.x > game.balance.horde_flight_spread, "flight paths span both sides of the approach")
	_expect(crossings.size() == 260, "all walkers clear the rocks before the event ends")
	_expect(staggered and screened and allowed and origins.size() == 12 and first_air > last_ground,
		"hidden real routes from twelve mouths followed by ordinary nest launches")
	_expect(burst >= 130 and absf(first_wall - CONTACT) <= 6., "majority reaches Z60 together, vanguard reaches the wall on time")
