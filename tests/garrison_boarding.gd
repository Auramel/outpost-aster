extends SceneTree
# --headless --fixed-fps 60 --script tests/garrison_boarding.gd -- --automated --native-swarm --garrison --settings-file PATH
# Observe every foot position from the first frame a replacement exists.
const Director := preload("res://scripts/garrison_director.gd")
const Flight := preload("res://scripts/garrison_transport.gd")
const Routes := preload("res://scripts/garrison_routes.gd")
const Close := preload("res://tests/match_teardown.gd")
const POSTS := [3,4,5,6,7,9]
var game: Node
var staff: Director
var checks := 0
var failures := 0
var old := {}
var last := {}
var tracks := {}
var batches: Array[int] = []
var continuous := true
var supported := true
var separation := INF
var biggest_step := 0.
var grounded := 0
var aboard := 0
var flights := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL G11 ",label)
	else:
		print("PASS G11 ",label)


func _observe() -> void:
	var ship := staff.transport
	var fresh := 0
	var cleared := grounded
	for i: int in POSTS:
		var m := staff.roster[i]
		if m.is_empty():
			continue
		var p: Vector3 = m.body.global_position
		var local := p - Flight.PAD
		if not last.has(i):
			var door := Routes.threshold(Flight.PAD,fresh)
			_check(m.id != old[i] and p.distance_to(door)<.16 and m.job==Director.Job.WALK_OUT,
				"new passenger %d starts inside doorway" % i)
			_check(ship.visible and ship.phase==Flight.State.UNLOADING and ship.global_position.distance_to(Flight.PAD)<.05,
				"ship landed before exit %d" % i)
			tracks[i] = 0
			fresh += 1
			aboard += 1
		else:
			var previous: Vector3 = last[i]
			biggest_step = maxf(biggest_step,p.distance_to(previous))
		if tracks[i] < 2:
			continuous = continuous and ship.phase==Flight.State.UNLOADING and absf(local.x)<1.04
			if local.z > 1.28 and local.z < 2.26:
				var plane := .30*(2.42-local.z)/1.26
				supported = supported and m.body.is_on_floor() and absf(local.y-plane)<.055
				tracks[i] = 1
			if local.z > 2.92:
				_check(tracks[i]==1 and absf(local.y)<.06 and m.body.is_on_floor(),"walked down ramp %d" % i)
				tracks[i] = 2
				grounded += 1
			for j: int in POSTS:
				if i != j and not staff.roster[j].is_empty():
					separation = minf(separation,p.distance_to(staff.roster[j].body.global_position))
		last[i] = p
	if fresh:
		_check(cleared==aboard-fresh,"previous batch clear of foot of ramp")
		batches.append(fresh)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var settings := args.find("--settings-file")
	if settings<0 or settings+1>=args.size() or "--automated" not in args or "--native-swarm" not in args or "--garrison" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[settings+1]
	seed(71)
	game = preload("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	game.balance.garrison_replacement_delay = 1.
	root.add_child(game)
	current_scene = game
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF,71)
	game.daylight._storm_wait = 1000.
	game.daylight.set_clock(116.,true)
	game.player.input_enabled = false
	staff = game.garrison
	_check(staff != null and staff.active==AsterBalance.GARRISON_MAX and game.assault.native_match!=null,"native match")
	if not failures:
		await _exercise()
	failures += await Close.finish(self,game)
	print("GARRISON BOARDING checks=",checks," failures=",failures)
	quit(int(failures>0))


func _exercise() -> void:
	for frame in 8:
		await physics_frame
	for i: int in POSTS:
		var m := staff.roster[i]
		old[i] = m.id
		m.body.damage(1000.,INF)
	_check(staff.active==AsterBalance.GARRISON_MAX-POSTS.size(),"six vacancies")
	var ship := staff.transport
	var phase := ship.phase
	var departed := false
	for frame in 2700:
		await physics_frame
		if game.lost:
			break
		if ship.phase==Flight.State.INBOUND and phase!=ship.phase:
			flights += 1
		phase = ship.phase
		_observe()
		if ship.phase==Flight.State.OUTBOUND:
			departed = true
			continuous = continuous and grounded==POSTS.size()
		if departed and ship.phase==Flight.State.DOCKED:
			break
	_check(batches==[3,3] and flights==1 and grounded==6,"two batches in one flight")
	_check(continuous and biggest_step<.22 and supported,"continuous descent with physical support")
	_check(separation>=.57 and separation<1.,"separate capsules on ramp")
	_check(departed and ship.phase==Flight.State.DOCKED and not ship.visible and not game.lost,
		"departure only after last boots on ground")
	_check(staff.active==AsterBalance.GARRISON_MAX and staff.arrivals==6 and staff.losses==6,"one arrival per vacancy")
	print("G11 batches=",batches," grounded=",grounded," flights=",flights," min_gap=",separation," max_step=",biggest_step)
