extends SceneTree

# --headless --fixed-fps 60 --script tests/assault_stream.gd -- --automated --native-swarm
# Count first sightings at the hive and across Z 200, including the first
# turnover under real turret fire. Fixed weather isolates the regular streams.
const SECONDS := 300
const HZ := 60
const KEY := 71
var seen := {}
var crossed := {}
var departures := PackedFloat64Array()
var arrivals := PackedFloat64Array()
var ground := PackedFloat64Array()
var air := PackedFloat64Array()
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ", label)
		failures += 1

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--native-swarm" not in args or Engine.physics_ticks_per_second != HZ:
		quit(2)
		return
	var dir := OS.get_environment("OA_TASK_DIR")
	if dir.is_empty():
		dir = "res://.tools/tmp/assault-stream"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	AsterSettings.config_path = dir.path_join("stream-%d.cfg" % OS.get_process_id())
	AsterSettings.horde_size = 1500
	seed(KEY)
	var game = preload("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	game.balance.first_storm_delay = Vector2(10000, 10000)
	root.add_child(game)
	current_scene = game
	var a: AsterAssault = game.assault
	var sim := a.native_match
	if not sim:
		printerr("FAIL missing native match")
		quit(1)
		return
	a._rng.seed = KEY
	a._flyer_rng.seed = KEY + 1
	a._special_rng.seed = KEY + 2
	sim._phase.seed = KEY + 3
	var peak := Vector2i.ZERO
	var staff: Node = game.garrison
	var fired := PackedInt32Array([0,0,0,0,0,0,0])
	var last_shot := -1
	var longest := 0
	for step in HZ * SECONDS:
		await physics_frame
		if game.lost or a.horde.active:
			break
		if staff:
			for slot in [0,1,2,4,6]:
				var member: Dictionary = staff.roster[slot]
				if not member.is_empty() and member.shot:
					fired[slot] += 1
					if last_shot >= 0:
						longest = maxi(longest,step-last_shot)
					last_shot = step
		peak.x = maxi(peak.x, a.ground_count())
		peak.y = maxi(peak.y, a.flyer_count)
		if step % 6:
			continue
		var contacts: Array = sim.pool.contacts(false, true)
		for index in contacts[0].size():
			var id: int = contacts[0][index]
			if not seen.has(id):
				seen[id] = true
				departures.append(a.elapsed)
				if contacts[3][index] in sim.ground.air.FLYING:
					air.append(a.elapsed)
				else:
					ground.append(a.elapsed)
			if contacts[7][index].z < 200. and not crossed.has(id):
				crossed[id] = true
				arrivals.append(a.elapsed)
	_check(a.elapsed >= SECONDS - .1 and not game.lost and a.horde.number == 0, "regular siege only")
	_check(peak.x > 180 and peak.y > 40, "both streams exceed the former ceilings")
	_check(ground.size() >= 1150 and air.size() >= 330 and game.kills > 0, "sustained ground and flight departures")
	_check(sim.departures == sim.pending + sim.casualties and sim.pending == sim.pool.population()[0], "all losses accounted")
	_check(not ground.is_empty() and ground[0] < 1. and not air.is_empty() and air[0] < 2., "opening seconds")
	_check(_gap(departures, 0.) < 1., "no idle spawn windows")
	_check(_gap(arrivals, 80.) < 3., "continuous approach after transit")
	var bins := Vector2i(1000, 0)
	for start in range(80, SECONDS, 10):
		var count := arrivals.bsearch(start + 10.) - arrivals.bsearch(start)
		bins.x = mini(bins.x, count)
		bins.y = maxi(bins.y, count)
	_check(bins.x >= 25 and bins.y <= 100, "sustained dense approach without a backlog burst")
	print("STREAM time=", a.elapsed, " lost=", game.lost, " ground=", ground.size(), " air=", air.size(), " peak=", peak, " deaths=", game.kills,
		" z200=", arrivals.size(), " per_10s=", bins, " gaps=", _gap(departures, 0.), "/", _gap(arrivals, 80.))
	if "--garrison" in args:
		print("CREW STREAM posts=", fired, " longest between shots=", float(longest)/HZ)
		for slot in [0,1,2,4,6]:
			_check(fired[slot]>0, "station %d fires from its assigned post" % slot)
	# Keep surviving regulars. Jump the director to the scheduled muster
	# without replacing or reseeding the event.
	var wave := a.horde
	_check(wave.contact >= game.balance.first_front.x and wave.contact <= game.balance.first_front.y, "rare first contact")
	a.elapsed = wave._ground_start + .02
	wave.tick()
	_check(wave.active and wave.number == 1 and wave.plan == Vector2i(1000, 500), "separate mixed assault")
	_check(wave.background.x > 0 and wave.background.y > 0, "current defenders still face the stream")
	_check(a.ground_cap() >= wave.background.x + wave.plan.x and a.flyer_cap() >= wave.background.y + wave.plan.y, "additional event quotas")
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("ASTER STREAM failures=", failures)
	quit(int(failures > 0))

func _gap(times: PackedFloat64Array, start: float) -> float:
	var last := start
	var longest := 0.
	for t in times:
		if t >= start:
			longest = maxf(longest, t - last)
			last = t
	return maxf(longest, SECONDS - last)
