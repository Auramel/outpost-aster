extends SceneTree

# --headless --fixed-fps 60 --script tests/siege_groups.gd -- --automated
# A normal opening followed by staged director, weather and occupancy checks.
const GAME := preload("res://scenes/outpost.tscn")
const SEED := 723
const HZ := 60
const Kind := AsterBug.Kind

var game: Node
var assault: AsterAssault
var cycle: AsterDaylight
var failures := 0
var exits := {}
var observed := {}

func _initialize() -> void:
	call_deferred(&"_run")

func _expect(condition: bool, description: String) -> void:
	if condition:
		print("PASS ", description)
	else:
		failures += 1
		printerr("FAIL ", description)

func _run() -> void:
	seed(SEED)
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	root.add_child(game)
	assault = game.assault
	if "horde" in assault:
		assault.get("horde").schedule(INF, SEED)
	cycle = game.daylight
	assault._rng.seed = SEED
	assault._flyer_rng.seed = SEED+1
	assault._special_rng.seed = SEED+2
	assault._next_super_tank = assault._special_rng.randf_range(game.balance.super_tank_first.x,game.balance.super_tank_first.y)
	cycle._weather_rng.seed = SEED+3
	var delay: Vector2 = game.balance.first_storm_delay
	cycle._storm_wait = cycle._weather_rng.randf_range(delay.x, delay.y)
	cycle._clear_duration = cycle._storm_wait
	cycle.set_clock(0.,true)
	game.player.global_position = Vector3(-14.59697,2.4,17.30684)
	game.player.rotation.y = PI+.028
	game.player.eye.rotation.x = .015
	await physics_frame
	await _opening()
	await _blockade()
	await _peak()
	await _reduced_limit()
	_quota_curves()
	_march_envelope()
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER SIEGE GROUPS failures=", failures)
	quit(1 if failures else 0)

func _frames(count: int) -> void:
	for frame in count:
		await physics_frame

func _clear() -> void:
	for bug: AsterBug in assault.enemies.duplicate():
		bug.damage(1e6, Vector3.INF, Vector3.UP, INF)

func _origin(bug: AsterBug) -> int:
	for index in assault._cave_routes.size():
		if bug.global_position.distance_squared_to(assault._cave_routes[index][0]) < 2.:
			return index
	return -1

func _opening() -> void:
	var launches := []
	var hidden := true
	var walking := false
	var strides := true
	var previous := 0.0
	var leader: AsterBug
	var planned := true
	var prepared := false
	for frame in 35*HZ:
		await physics_frame
		if frame == 36:
			prepared = assault._cave_routes.size() == 12 and assault._route_costs.size() == 12 and assault.enemies.is_empty()
		for bug in assault.enemies:
			if bug is AsterFlyingBug or observed.has(bug.get_instance_id()):
				continue
			observed[bug.get_instance_id()] = true
			var cave := _origin(bug)
			if not leader:
				leader = bug
			planned = planned and bug.march_scale >= 1.8 and bug.march_scale <= 2.06 and bug._march_factor() == 1.
			hidden = hidden and cave >= 0 and assault._is_screened(game.get_world_3d(),game.player.eye.global_position,bug.global_position)
			if bug._entry.size() < 3:
				continue
			var last := bug.global_position
			var distance := 0.
			# The bend lies at different Z on each branch. Compare the same
			# cross-section of the valley for every trajectory.
			for waypoint in bug._entry:
				var point := waypoint
				if point.z <= 77.0 and last.z > 77.0:
					point = last.lerp(point, (last.z - 77.0) / (last.z - point.z))
					distance += AsterArt.horizontal(point-last).length()
					last = point
					break
				var weight := AsterBalance.march_weight((last.z+point.z)*.5,bug._march_exit_z)
				distance += AsterArt.horizontal(point-last).length() / lerpf(1.,bug.march_scale,weight)
				last = point
			launches.append({"tick":frame,"cave":cave,"x":last.x,"eta":frame/float(HZ)+distance/bug._speed})
		if leader:
			if leader._march_factor() > 1.75 and leader.velocity.length() > 6.5:
				var step := AsterArt.horizontal(leader.get_position_delta()).length()
				strides = strides and absf(fposmod(leader._stride_phase - previous + .5,1.) - .5 - step/1.36) < .001
				walking = true
			previous = leader._stride_phase
	_expect(prepared and not launches.is_empty() and launches[0].tick == 38, "all route checks finish before tick 39")
	_expect(planned and walking and strides, "march starts outside and advances leg phase by physical stride")
	var fronts := {}
	var groups := 0
	# Disjoint triples in one second. These thresholds never direct the live siege.
	print("Opening trajectories ", JSON.stringify(launches))
	var next := 0
	for i in launches.size():
		if i < next:
			continue
		var a: Dictionary = launches[i]
		for j in range(i+1,launches.size()):
			var b: Dictionary = launches[j]
			if next > i or b.tick-a.tick > HZ:
				break
			for k in range(j+1,launches.size()):
				var c: Dictionary = launches[k]
				if c.tick-a.tick > HZ:
					break
				if a.cave == b.cave or a.cave == c.cave or b.cave == c.cave:
					continue
				if max(a.x,b.x,c.x)-min(a.x,b.x,c.x) > 24. or max(a.eta,b.eta,c.eta)-min(a.eta,b.eta,c.eta) > 5.:
					continue
				fronts[roundi((a.x+b.x+c.x)/90.)] = true
				groups += 1
				next = k+1
				break
	print("Opening ground=",observed.size()," groups=",groups," fronts=",fronts.keys())
	_expect(hidden, "opening launches are screened at authored exits")
	_expect(groups >= 2 and fronts.size() >= 2, "multiple coherent opening groups approach different sectors")

func _blockade() -> void:
	_clear()
	game.balance.active_limit = 80
	assault.elapsed = game.balance.assault_ramp_time + 1.
	cycle.set_clock(AsterDaylight.LIGHT_NIGHT_LENGTH-.04,true)
	cycle._storm_wait = .04
	var blockers: Array[AsterBug] = []
	for route in assault._cave_routes:
		var bug := assault.spawn_enemy(route[0])
		bug.set_physics_process(false)
		blockers.append(bug)
	await _frames(4*HZ)
	_expect(cycle.special_waves_available() and cycle.storm_active() and assault.enemies.size() == 12 and not assault.flyer_count,
		"all twelve exits blocked during the special wave window and storm")
	var slot := 5
	blockers[slot].damage(1e6)
	blockers.remove_at(slot)
	for frame in 3*HZ:
		await physics_frame
		if assault.enemies.size() > blockers.size():
			break
	_expect(assault.enemies.size() == 12 and _origin(assault.enemies.back()) == slot and not assault.flyer_count,
		"one open exit suffices for ground reinforcement during the storm")
	for bug in blockers:
		bug.damage(1e6)
	cycle.set_clock(AsterDaylight.CYCLE_LENGTH-.04,true)
	cycle._storm_left = .04
	await _frames(6)
	_expect(not cycle.dark and not cycle.storm_active() and assault.flyer_count < assault.flyer_cap(),
		"the light night resumes without releasing an entire air quota")

func _fill(seconds: int) -> bool:
	for frame in seconds*HZ:
		await physics_frame
		if assault.flyer_count > assault.flyer_cap() or assault.enemies.size()-assault.flyer_count > assault.ground_cap():
			return false
		for bug in assault.enemies:
			if bug is AsterFlyingBug or observed.has(bug.get_instance_id()):
				continue
			observed[bug.get_instance_id()] = true
			var cave := _origin(bug)
			if cave >= 0:
				exits[cave] = true
		if assault.enemies.size() == assault.active_cap():
			return true
	return false

func _peak() -> void:
	var full := await _fill(40)
	_expect(full and assault.enemies.size() == 120 and assault.flyer_count == 40, "late siege fills 80 ground and 40 air slots")
	var removed := [0,0]
	for bug: AsterBug in assault.enemies.duplicate():
		var index := int(bug is AsterFlyingBug)
		if removed[index] < (20 if index else 40):
			removed[index] += 1
			bug.damage(1e6)
	full = await _fill(30)
	_expect(removed == [40,20] and full, "both quotas recover after simultaneous mass losses")
	_expect(exits.size() == 12, "late launches use every authored cave")
	_clear()
	var wait := 0
	while assault.enemies.is_empty() and wait < 3*HZ:
		await physics_frame
		wait += 1
	_expect(wait >= 2*HZ-1 and not assault.enemies.is_empty() and assault.enemies.size() < 120,
		"a full clear leaves a two-second pause before the first replacements")

func _quota_curves() -> void:
	var identical := true
	var late := true
	for second in [0., 120., 299., 300., 400., 510., 720., 1800., 3300., 3600., 3900.]:
		assault.elapsed = second
		var reference := assault.target_population(80)
		for ground in [80, 95, 110, 125, 140]:
			game.balance.active_limit = ground
			var goal := assault.target_population(assault.ground_cap())
			identical = identical and assault.active_cap() == ground + 40 and assault.flyer_cap() == 40
			if second <= 300.:
				identical = identical and goal == reference
			elif second >= 3600.:
				late = late and goal == ground
			else:
				late = late and goal >= reference and goal < ground
	_expect(identical and late, "five independent quotas share the opening and only grow late")
	game.balance.active_limit = 999
	_expect(assault.active_cap() == 180 and assault.ground_cap() == 140, "absolute ceiling is 140 + 40")
	for ground in [1, 2, 9, 41, 79]:
		game.balance.active_limit = ground
		_expect(assault.flyer_cap() == floori(ground*.5), "small independent air quota %d" % ground)

func _march_envelope() -> void:
	_clear()
	game.balance.active_limit = 80
	var start := Vector3(0, 3, 628)
	var walker := assault.spawn_enemy(start)
	walker.set_entry_path(PackedVector3Array([Vector3(0, 3, 60)]))
	walker.march_scale = 2.
	var valid := true
	for depth in [610., 602., 595., 588., 400., 248., 234., 220., 130., 39.]:
		walker.global_position.z = depth
		var expected := 1. if depth >= 602. or depth <= 220. else (1.5 if depth in [595., 234.] else 2.)
		valid = valid and is_equal_approx(walker._march_factor(), expected)
	_expect(valid,"throat and combat speeds, smooth transitions and open-valley boost")
	walker.global_position.z = 400.
	for distance in [65., 80., 95.]:
		game.player.global_position = walker.global_position + Vector3.FORWARD * distance
		_expect(is_equal_approx(walker._march_factor(), 1.+(distance-65.)/30.),"advanced player at %d m" % distance)
	walker.damage(1.,Vector3.INF,Vector3.UP,INF)
	_expect(walker.hp < walker.max_hp and walker._march_factor() == 1., "damage ends boost before combat")
	walker.begin_carry()
	_expect(walker.march_scale == 1., "passenger loses march order")

func _reduced_limit() -> void:
	_clear()
	game.balance.active_limit = 3
	var passenger := assault.spawn_enemy(Vector3(0,8,105))
	var carrier := assault.spawn_enemy(Vector3(0,9.43,105),Kind.TRANSPORTER) as AsterSpecialFlyer
	carrier._passenger = passenger
	passenger.transport = carrier
	passenger.begin_carry()
	_expect(assault.enemies.size() == 2 and assault.flyer_count == 1 and passenger.state == &"carried",
		"a transported passenger occupies exactly one ground slot")
	cycle._storm_wait = .01
	await physics_frame
	_expect(cycle.storm_active() and carrier.hp == 0.0 and passenger.state == &"transport_fall"
		and passenger.transport == null and assault.flyer_count == 0 and assault.enemies.size() == 1,
		"storm kills the carrier, drops the passenger and frees the air slot")
	await _frames(6*HZ)
	_expect(assault.enemies.size() == 3 and not assault.flyer_count and assault.spawn_enemy(Vector3.ZERO) == null,
		"a small limit enforces three ground slots in the storm")
	await _frames(3*HZ)
	_expect(assault.enemies.size() == 3 and not assault.flyer_count, "vacant air slots remain empty throughout the storm")
	cycle._storm_left = .01
	var full := await _fill(4)
	_expect(full and assault.flyer_count == 1, "air replacements resume after the storm")
