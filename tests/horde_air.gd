extends SceneTree
# --headless --fixed-fps 60 --script tests/horde_air.gd -- --automated [--forecast-only]
const Air := preload("res://scripts/horde_air.gd")
const Kind := AsterBug.Kind
const KEY := 720314
const CONTACT := 105.
var game: Node
var assault: AsterAssault
var sky: AsterDaylight
var air := Air.new()
var checks := 0
var failures := 0
var hz := Engine.physics_ticks_per_second
var dt := 1. / hz

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		if failures < 12:
			printerr("FAIL ", label)
		failures += 1

func _schedule() -> void:
	sky._storm_left = 0.
	sky._storm_wait = 9999.
	_check(air.plan(game, CONTACT, KEY), "clear forecast")
	_check(air.starts.size() == 500 and air.passengers == 60, "event roster")
	var counts := {}
	var nests := {}
	var previous := -1
	var max_tick := 0
	for f in air.starts:
		counts[f.kind] = counts.get(f.kind, 0) + 1
		_check(f.start_tick > previous and absf(f.start_tick - f.start * hz) < .00001, "discrete launch")
		previous = f.start_tick
		_check(f.start_tick >= nests.get(f.nest, 0), "shaft interval")
		nests[f.nest] = f.start_tick + ceili(.68 * hz)
		_check(f.points[0].is_equal_approx(game.nests[f.nest] - Vector3.UP * 8.) and f.ticks[1] > 0, "inside shaft")
		_check(f.points[2].y > game.nests[f.nest].y and f.ticks[2] > f.ticks[1], "actual climb")
		_check(f.passenger == (f.kind == Kind.TRANSPORTER), "passenger seat")
		max_tick = maxi(max_tick, f.start_tick + f.ticks[-1])
	_check(nests.size() == 13 and counts == {Kind.FLYER:260, Kind.KAMIKAZE:150, Kind.TRANSPORTER:60, Kind.THUNDERWING:30}, "all species and nests")
	_check(absf(air.last_eta * hz - max_tick) < .00001, "last arrival")
	for offset in [-1, 0, 1]:
		sky._storm_left = 0.
		sky._storm_wait = float(max_tick + offset) / hz
		_check(air.plan(game, CONTACT, KEY) == (offset == 1), "boundary %d" % offset)
		var onset := -1
		for i in max_tick + 2:
			if sky._advance_weather(dt):
				onset = i + 1
				break
		_check(onset == max_tick + offset, "same weather clock %d" % offset)
	_check(not air.plan(game, CONTACT, KEY), "active storm")
	sky._storm_left = 0.
	sky._storm_wait = float(max_tick + 1) / hz
	_check(air.plan(game, CONTACT, KEY), "one spare step")
	print("AIR plan first=", air.first_start, " last=", air.starts[-1].start, " eta=", air.last_eta, " counts=", counts)

func _fly() -> void:
	assault.horde.active = true
	assault.horde.ground_cap = 1000
	assault.horde.flyer_cap = 500
	var cursor := 0
	var live: Array[AsterFlyingBug] = []
	var last := 0
	var reached := 0
	var samples := 0
	var tick_end := roundi(air.last_eta * hz)
	var grid := 0.
	for tick in tick_end:
		await physics_frame
		if cursor < air.starts.size() and air.starts[cursor].start_tick == tick:
			var f := air.starts[cursor]
			var flyer := assault.spawn_enemy(f.origin, f.kind) as AsterFlyingBug
			if flyer == null:
				_check(false, "real launch %d" % cursor)
				return
			flyer.set_physics_process(false)
			var ground: AsterBug
			if f.passenger:
				ground = assault.spawn_enemy(f.origin, Kind.GROUND)
				ground.set_physics_process(false)
			air.launch(flyer, f, ground, true)
			flyer.set_meta(&"arrival", f.start_tick + f.ticks[-1])
			live.append(flyer)
			cursor += 1
		grid -= dt
		if grid <= 0.:
			assault._rebuild_grid()
			grid = .085
		_check(not sky._advance_weather(dt), "forecast stays clear")
		for i in range(live.size() - 1, -1, -1):
			var actor := live[i]
			actor._move(dt)
			if not actor.gate_reached:
				if actor._formation_end == 0:
					_check(false, "blocked route %s at %s" % [actor.kind, actor.global_position])
					live.remove_at(i)
				continue
			last = tick + 1
			reached += 1
			_check(last == actor.get_meta(&"arrival"), "ETA matches real arrival")
			_check(AsterArt.horizontal(actor.global_position - AsterTerrain.BUNKER_GATE).length() < .01, "bunker projection")
			if actor.kind == Kind.TRANSPORTER:
				samples += 1
				_check(actor.has_passenger() and actor._passenger.transport == actor, "same passenger")
			live.remove_at(i)
	_check(cursor == 500 and reached == 500 and live.is_empty() and last == tick_end, "all arrivals before storm")
	_check(samples == 60 and assault.ground_count() == 60 and assault.flyer_count == 500, "passengers counted once")
	_check(sky._advance_weather(dt), "next tick storm")
	print("AIR unopposed launched=", cursor, " reached=", reached, " passengers=", samples, " last=", last, " predicted=", tick_end)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file") + 1]
	RenderingServer.render_loop_enabled = false
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	assault = game.assault
	sky = game.daylight
	game.set_physics_process(false)
	assault.set_physics_process(false)
	game.player.set_physics_process(false)
	await physics_frame
	_schedule()
	if not "--forecast-only" in args:
		await _fly()
	print("ASTER HORDE AIR checks=", checks, " failures=", failures)
	current_scene = null
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(12)
	quit(int(failures > 0))
