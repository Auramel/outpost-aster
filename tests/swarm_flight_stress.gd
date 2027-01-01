extends "res://tests/swarm_fixture.gd"

# --headless --fixed-fps 60 --script tests/swarm_flight_stress.gd -- --automated --batch
# Optional --cargo, --east, --west, --nests, --wave or --scatter.
# Add --empty to a long wave to reproduce the unupgraded outpost.
# Diagnostics are outside Release timings.
const Air := preload("res://scripts/swarm_air.gd")
const Plan := preload("res://scripts/horde_air.gd")
const KEY := 71
var longest := 0
var worst := []
var stopped := {}
var previous := PackedVector3Array()
var lanes := {}
var sites := {}
var invalid := {}
var stale := false
var previous_rank := {}
var queue_wait := {}
var longest_wait := 0
var advances := 0

func exercise() -> void:
	seed(723)
	game.daylight.set_clock(150., true)
	var args := OS.get_cmdline_user_args()
	var wave := "--wave" in args or "--scatter" in args
	var empty := "--empty" in args
	if wave and not empty:
		# Field/full fortifications keep the core alive through the last
		# arrival. This isolated fixture advances the swarm, not gun AI.
		game.set_test_funds()
		game.set_test_base()
	game.player.alive = false
	if wave:
		_wave("--wave" in args, empty)
		return
	if "--nests" in args:
		_nests()
		return
	var cargo := "--cargo" in args
	var side := int("--east" in args) - int("--west" in args)
	var layout := Air.new()
	var list := layout.configure(PackedStringArray(["--air-breach" if cargo else "--air-mixed"]), game.balance, KEY)
	var points := PackedVector3Array()
	points.resize(list.size())
	layout.place(game, list, points, false, KEY)
	var roster := []
	var starts := []
	var approach := PackedFloat32Array()
	var carriers := []
	for i in list.size():
		if list[i] not in Air.FLYING or (cargo and list[i] != K.TRANSPORTER):
			continue
		var index := roster.size()
		if side != 0 and index == 96:
			break
		if list[i] == K.TRANSPORTER:
			carriers.append(index)
		var point := points[i]
		# Keep the approach as well as the start from the mixed battle.
		if not cargo and side == 0:
			approach.append(layout.approach_lanes[i])
		if side != 0:
			point.x = side * (18. + (index % 8) * 3.2)
			point.z = 56. + (index / 8) * 5.
			point.y = maxf(point.y, AsterTerrain.surface_height(point.x,point.z) + 2.)
		roster.append(list[i])
		starts.append(point)
	var n := roster.size()
	for i in carriers:
		roster.append(K.GROUND)
		starts.append(at(starts[i].x, starts[i].z))
	if not spawn(roster, starts, false, approach):
		return
	for i in approach.size():
		check(pool.flight_info(pool.handle(i)).lane == approach[i], "preserved lateral approach")
	var boarded := 0
	for j in carriers.size():
		boarded += int(pool.embark(pool.handle(carriers[j]), pool.handle(j+n)))
	check(boarded == carriers.size() and pool.flight_totals().active_passengers == boarded, "full seats, unique handles")
	previous = pool.positions()
	var peak_density := 0
	var crowded := []
	var peak_depth := 0.
	var overlaps := 0
	var seconds := 0
	var worst_pair := []
	var flown := 0
	pool.role_profile(true)
	for sample in 360:
		tick(6)
		var density := pool.flight_density()
		if density.density > peak_density:
			peak_density = density.density
			crowded = _crowd(n, density.peak, sample)
		overlaps += density.overlap
		if density.depth > peak_depth:
			peak_depth = density.depth
			worst_pair = [sample, density.first, density.second, pool.track(density.first), pool.track(density.second)]
		if sample % 10 == 9:
			seconds += 1
			_sample(n)
			if seconds == 17:
				flown = pool.flight_totals().deliveries
		if game.lost:
			break
	var totals := pool.flight_totals()
	var profile := pool.role_costs()
	print("AIR DENSITY ", JSON.stringify({"air":n, "cargo":boarded, "side":side, "seconds":seconds,
		"delivered_at_17s":flown, "delivered":totals.deliveries, "loaded":totals.active_passengers,
		"lanes":lanes.size(), "sites":sites.size(), "peak_2.6m":peak_density, "overlap_samples":overlaps,
		"max_depth":peak_depth, "pair":worst_pair, "longest_stop":longest, "worst_stop":worst,
		"peak_crowd":crowded, "queue_advances":advances, "longest_no_advance":longest_wait,
		"flight_us_per_tick":float(profile.flight) / maxi(profile.steps,1), "lost":game.lost}))
	check(overlaps == 0, "no interpenetration over 1 mm in sampled hulls and seats")
	check(not stale, "target handles do not remain stale")
	check(longest < 3, "no sustained stop on open approach")
	check(lanes.size() > 1 and sites.size() > 1, "multiple approach lanes and landing sites")
	check(totals.deliveries > 0, "loaded formations reach courtyard")
	check(longest_wait < 3, "no sustained stop in a release queue without advancing")
	# Upper bounds for these fixed starts and seed. Include the centre
	# aircraft in each sphere. A single physical overlap still fails above.
	var limit := 12 if cargo else (24 if side else 48)
	check(peak_density <= limit, "peak density within the scenario envelope")
	if side:
		check(totals.deliveries == boarded, "every flanking carrier reaches the courtyard")
	if boarded == 60:
		check(advances >= boarded, "a loaded column makes measurable progress")
		check(flown >= (15 if cargo else 9), "sustained releases by second seventeen")
		if seconds >= 20 and flown < boarded:
			check(totals.deliveries > flown, "deliveries continue after second seventeen")

func _crowd(n: int, centre: int, sample: int) -> Array:
	var positions := pool.positions()
	var origin := positions[pool.resolve(centre)]
	var cluster := {}
	for i in n:
		var handle := pool.handle(i)
		if not handle or origin.distance_to(positions[i]) >= AsterAssault.AIR_SPACING:
			continue
		var state := pool.flight_info(handle)
		var label := "%d %s" % [pool.kind_of(handle), state.mode]
		cluster[label] = cluster.get(label, 0) + 1
	return [float(sample + 1) / 10., origin, cluster]

func _sample(n: int) -> void:
	var positions := pool.positions()
	for i in n:
		var handle := pool.handle(i)
		if not handle:
			continue
		var f := pool.flight_info(handle)
		if f.drop_leg >= 0:
			lanes[roundi(f.delivery[0].x / AsterAssault.AIR_SPACING)] = true
			sites[f.site] = true
		if f.victim:
			var target := instance_from_id(f.victim)
			if target == null or target.hp <= 0.:
				stale = stale or invalid.get(i, 0) == f.victim
				invalid[i] = f.victim
			else:
				invalid.erase(i)
		var approaching: bool = f.mode in ["cruise", "transport_pickup", "transport_delivery", "formation"]
		var still := positions[i].distance_to(f.destination) > 1. and positions[i].distance_to(previous[i]) < .1
		var rank := Vector2i(f.site, f.queue)
		var last: Vector2i = previous_rank.get(handle, rank)
		if last.x == rank.x and last.y > rank.y:
			advances += 1
			queue_wait.erase(handle)
		elif f.queue > 0 and still:
			queue_wait[handle] = queue_wait.get(handle, 0) + 1
			longest_wait = maxi(longest_wait, queue_wait[handle])
		else:
			queue_wait.erase(handle)
		previous_rank[handle] = rank
		if approaching and f.queue == 0 and still:
			stopped[i] = stopped.get(i, 0) + 1
			if stopped[i] > longest:
				longest = stopped[i]
				worst = [i, pool.kind_of(handle), f.mode, positions[i], f.destination, f.victim, f.drop_leg, f.drift]
		else:
			stopped.erase(i)
	previous = positions

func _nests() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = KEY
	var nests: PackedVector3Array = game.nests
	var paths: Array[Plan.Flight] = []
	var starts := []
	var roster := []
	var seats := {}
	var last := 0
	# Take one real launch from every shaft. Cycle through all four types
	# without starting several aircraft at the same origin at the same tick.
	for nest in nests.size():
		var base: int = [0,260,410,470][nest % 4]
		var index := base + posmod(nest - base, nests.size())
		var route := Plan._route(game.balance, nests, index, rng, 60)
		roster.append(route.kind)
		starts.append(route.origin)
		paths.append(route)
		last = maxi(last, route.ticks[Plan.RUN_IN])
	for i in paths.size():
		if paths[i].passenger:
			seats[i] = roster.size()
			roster.append(K.GROUND)
			starts.append(paths[i].origin - Vector3.UP * 1.43)
	if not spawn(roster, starts):
		return
	var ready := 0
	var ascended := 0
	var arrivals := 0
	var overlap := 0
	var deviations := []
	for i in paths.size():
		var f := paths[i]
		var seat := pool.handle(seats[i]) if seats.has(i) else 0
		ready += int(pool.formation(pool.handle(i), f.points, f.ticks, Plan.RUN_IN, f.lane, seat))
	check(ready == paths.size() and ready == nests.size(), "one scheduled flight from each shaft")
	for frame in range(1, last + 1):
		tick()
		if frame % 6 == 0:
			overlap += pool.flight_density().overlap
		for i in paths.size():
			var f := paths[i]
			if frame == f.ticks[2]:
				ascended += int(pool.positions()[i].distance_to(f.points[2]) < .01)
			if frame != f.ticks[Plan.RUN_IN]:
				continue
			var state := pool.flight_info(pool.handle(i))
			if state.get("step", 0) == frame and pool.positions()[i].distance_to(f.points[Plan.RUN_IN]) < .01:
				arrivals += 1
			else:
				deviations.append([i, f.kind, state.get("step", 0), state.get("mode", "lost"), pool.positions()[i]])
	print("AIR DENSITY ", JSON.stringify({"nests":paths.size(), "steps":last, "ascended":ascended,
		"arrivals":arrivals, "deviations":deviations, "overlap_samples":overlap}))
	check(ascended == paths.size(), "every shaft reached the scheduled launch point")
	check(arrivals == paths.size(), "all planned routes arrive at the attack line on time")
	check(overlap == 0, "no interpenetration in flight from nests")

func _deploy(f: Plan.Flight) -> int:
	# Same admissions as a live match. A future passenger does not stand
	# in the shaft and cannot be hit before its own departure.
	if f.passenger:
		if not pool.reserve_pair(f.origin, 0.):
			return 0
	else:
		var start := PackedVector3Array([f.origin])
		if not pool.reinforce(start, start, PackedVector3Array([Vector3(0,0,1)]),
				PackedVector2Array([Vector2.ZERO]), 1., PackedInt32Array([f.kind])):
			return 0
	var handles := pool.admissions()
	var seat := handles[1] if f.passenger else 0
	if not pool.formation(handles[0], f.points, f.ticks, Plan.RUN_IN, f.lane, seat):
		return 0
	return handles[0]

func _wave(field: bool, empty: bool) -> void:
	var roster := []
	var starts := []
	for i in GROUND.TYPES:
		roster.append(i)
		starts.append(at((i - 6) * 4., 120.))
	if not spawn(roster, starts):
		return
	var plan := Plan.new()
	game.daylight._storm_wait = 1000.
	var rng := RandomNumberGenerator.new()
	rng.seed = KEY
	var air_key := rng.randi() if field else KEY
	if not pool.open_roster() or not plan.plan(game, 240., air_key):
		check(false, "real nest schedule and empty starting roster")
		return
	var launched := 0
	var scheduled := 0
	var exact := 0
	var overlap := 0
	var density := 0
	var arrivals := {}
	var deadlines := {}
	var last_frame := 0
	var approaches := {}
	var wait := {}
	var longest_stall := 0
	var worst_stall := []
	var final_step := ceili((plan.last_eta + 8.) * 60.)
	for frame in range(plan.starts[0].start_tick, final_step):
		last_frame = frame
		while launched < plan.starts.size() and frame >= plan.starts[launched].start_tick:
			var route := plan.starts[launched]
			var handle := _deploy(route)
			if not handle:
				check(false, "scheduled admission %d" % launched)
				return
			var due := frame + route.ticks[Plan.RUN_IN] - 1
			if not arrivals.has(due):
				arrivals[due] = []
			arrivals[due].append([handle, route.ticks[Plan.RUN_IN]])
			deadlines[handle] = due
			approaches[handle] = route.origin
			launched += 1
		tick()
		if arrivals.has(frame):
			for entry in arrivals[frame]:
				var state := pool.flight_info(entry[0])
				exact += int(state.get("step", 0) == entry[1])
				scheduled += 1
		if frame % 6 == 0:
			var d := pool.flight_density()
			overlap += d.overlap
			density = maxi(density, d.density)
		if frame % 60 == 0:
			var positions := pool.positions()
			for handle: int in approaches.keys():
				var i := pool.resolve(handle)
				if i < 0 or positions[i].z <= Plan.ATTACK_Z + .01:
					approaches.erase(handle)
				elif positions[i].distance_to(approaches[handle]) < .1:
					wait[handle] = wait.get(handle, 0) + 1
					if wait[handle] > longest_stall:
						longest_stall = wait[handle]
						worst_stall = [i, pool.kind_of(handle), positions[i]]
				else:
					wait.erase(handle)
					approaches[handle] = positions[i]
		if game.lost or scheduled == plan.starts.size() and approaches.is_empty():
			break
	# Defeat may fall between samples. Consult the last physical pose,
	# and distinguish a flight still on schedule from an overdue one.
	var final_positions := pool.positions()
	var behind := []
	var pending := []
	for handle: int in approaches:
		var i := pool.resolve(handle)
		if i < 0 or final_positions[i].z <= Plan.ATTACK_Z + .01:
			continue
		var state := pool.flight_info(handle)
		var row := [pool.kind_of(handle), final_positions[i], state.mode]
		if empty and game.lost and deadlines[handle] > last_frame and state.mode == "formation":
			pending.append(row)
		else:
			behind.append(row)
	print("AIR DENSITY ", JSON.stringify({"wave":launched, "scheduled":scheduled, "on_clock":exact,
		"empty":empty, "not_due_at_defeat":pending,
		"overlap_samples":overlap, "peak_2.6m":density, "behind":behind, "max_stop":longest_stall,
		"worst":worst_stall,"lost":game.lost}))
	if empty and game.lost:
		check(launched == Plan.COUNT and scheduled + pending.size() == launched and scheduled * 100 >= 95 * launched,
			"all admissions and every deadline before defeat accounted for")
	else:
		check(launched == Plan.COUNT and scheduled == launched, "entire nest plan executed")
	check(overlap == 0, "no sampled hull or passenger overlaps on the full plan")
	check(exact * 100 >= 95 * scheduled, "at least 95 percent keep the original attack-line tick")
	check(density <= 32, "bounded concentration along the full flight plan")
	check(behind.is_empty() and longest_stall < 3, "no stragglers on high shelves or approach lanes")
