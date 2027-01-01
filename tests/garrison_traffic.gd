extends SceneTree
# --headless --fixed-fps 60 --script tests/garrison_traffic.gd -- --automated --native-swarm --garrison --settings-file PATH
# G10: only the player and a temporary physical barrier are placed by the fixture.
# Real orders, bodies, stock and the native match continue to tick throughout.
const Director := preload("res://scripts/garrison_director.gd")
const Job := Director.Job
const Close := preload("res://tests/match_teardown.gd")
const POSTS := [5,7,17]
const PORTAL := Vector3(1.56,7.14,-6.78)
const BARRIER := Vector3(6.76,7.12,9.40)
var game: Node
var staff: Director
var checks := 0
var failures := 0
var previous: Dictionary = {}
var receipts: Array[int] = []
var greatest_step := 0.
var closest_pair := INF
var closest_player := INF
var player_drift := 0.
var doorway := false
var stair := false
var clear := false
var waiting := 0
var opposed := -1
var passed := false
var serial := true
var continuous := true
var held := true
var at_counter := true


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL G10 ", label)
	else:
		print("PASS G10 ", label)


func _sample() -> void:
	var runner := staff.roster[5]
	var player: Vector3 = game.player.global_position
	if doorway:
		player_drift = maxf(player_drift,Vector2(player.x-PORTAL.x,player.z-PORTAL.z).length())
		closest_player = minf(closest_player,Vector2(runner.pos.x-player.x,runner.pos.z-player.z).length())
	if not clear:
		held = held and runner.pos.z > BARRIER.z+.29 and runner.issued == 0
	elif runner.pos.z < 8. and runner.pos.z > 7. and absf(runner.pos.x-6.76)<.88 and runner.pos.y>6.9:
		stair = true
	var fetching := 0
	for i: int in POSTS:
		var m := staff.roster[i]
		var at: Vector3 = m.body.global_position
		var last: Vector3 = previous.get(i,staff.points[i])
		greatest_step = maxf(greatest_step,last.distance_to(at))
		continuous = continuous and at.is_finite() and at.is_equal_approx(m.pos)
		previous[i] = at
		if m.job == Job.REFILL:
			fetching += 1
		if m.issued and i not in receipts:
			receipts.append(i)
			at_counter = at_counter and at.distance_to(staff.points[Director.Routes.ISSUE])<.31
		for j: int in POSTS:
			if j > i:
				closest_pair = minf(closest_pair,at.distance_to(staff.roster[j].body.global_position))
		# The first man leaves while the next guard approaches through
		# the same aisle. Require both the encounter and reversal of order.
		if i != 5 and runner.issued and m.job == Job.REFILL and at.distance_to(runner.pos)<1.65:
			if runner.pos.z < at.z and runner.body.velocity.z > .1 and m.body.velocity.z < -.1:
				opposed = i
			if opposed == i and runner.pos.z > at.z:
				passed = true
	serial = serial and fetching <= 1
	if not runner.issued and runner.job == Job.REFILL:
		var a := staff.roster[7]
		var b := staff.roster[17]
		if not a.reserve and not b.reserve and a.job == Job.POST and b.job == Job.POST and a.at and b.at:
			waiting += 1


func _advance(limit: int, until: Callable) -> bool:
	for frame in limit:
		await physics_frame
		if game.lost or staff.active != AsterBalance.GARRISON_MAX:
			return false
		_sample()
		if until.call():
			return true
	return false


func _home() -> bool:
	for i: int in POSTS:
		var m := staff.roster[i]
		if not m.issued or m.job != Job.POST or not m.at or m.pos.distance_to(staff.points[i]) > .32:
			return false
	return true


func _exercise() -> void:
	var runner := staff.roster[5]
	var stock: int = game.warehouse.stock(runner.kind)
	# Own the whole disposable fixture in this scene. The default physics
	# layer is the solid layer used by the stair and the soldier capsule.
	var barrier := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.15,2.7,.20)
	var collision := CollisionShape3D.new()
	collision.shape = box
	barrier.add_child(collision)
	barrier.position = BARRIER
	game.add_child(barrier)
	await physics_frame
	await physics_frame
	runner.magazine = 0
	runner.reserve = 0
	var approached := await _advance(500,func(): return runner.job == Job.REFILL and runner.pos.z < BARRIER.z+1.25)
	_check(approached,"east wall rifle reaches closed stair")
	var revision: int = runner.version
	var stopped := await _advance(405,func(): return runner.job == Job.STAND_BY)
	_check(stopped and held and game.warehouse.stock(runner.kind)==stock,"physical closure blocks transit and release")
	var churn := await _advance(90,func(): return runner.job != Job.STAND_BY)
	_check(not churn and held and runner.version-revision <= 2,"bounded retries while blocked")
	barrier.queue_free()
	clear = true
	game.player.global_position = PORTAL
	game.player.velocity = Vector3.ZERO
	doorway = true
	_check(await _advance(900,func(): return runner.job==Job.REFILL and runner.pos.z<1.5) and stair,
		"automatic retry and continuous climb after reopening")
	# Compete for the single warehouse window while the first soldier
	# still has to get past the player. Do not assign orders from here.
	for i in [7,17]:
		staff.roster[i].magazine = 0
		staff.roster[i].reserve = 0
	var crossed := await _advance(510,func(): return runner.pos.z < PORTAL.z-1.)
	_check(crossed and closest_player<1.65 and closest_player>.57 and player_drift<.04,
		"passes stationary player without overlap or pushing")
	doorway = false
	game.player.global_position = game.SPAWN
	game.player.velocity = Vector3.ZERO
	var home := await _advance(1800,_home)
	_check(serial and waiting >= 20 and receipts.size()==3 and receipts[0]==5 and at_counter,
		"two queued guards, one window, three physical pickups")
	_check(opposed >= 0 and passed and closest_pair>.54,"opposing traffic separates and passes")
	_check(continuous and greatest_step < .22,"bounded movement every physics tick")
	_check(home and stair,"return through stair to all three posts")
	print("G10 orders=",receipts," queued_frames=",waiting," max_step=",greatest_step,
		" opposing_guard=",opposed," pair_min=",closest_pair," player_min=",closest_player," player_shift=",player_drift)
	for i: int in POSTS:
		var m := staff.roster[i]
		print("G10 post=",i," job=",m.job," goal=",m.goal," version=",m.version," pos=",m.pos," issued=",m.issued)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var settings := args.find("--settings-file")
	if settings<0 or settings+1>=args.size() or "--automated" not in args or "--native-swarm" not in args or "--garrison" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[settings+1]
	seed(71)
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF,71)
	game.daylight._storm_wait = 1000.
	game.daylight.set_clock(116.,true)
	staff = game.garrison
	_check(staff != null and staff.active==AsterBalance.GARRISON_MAX and game.assault.native_match!=null and Engine.physics_ticks_per_second==60,
		"live full native match at 60 Hz")
	if not failures:
		await _exercise()
	failures += await Close.finish(self,game)
	print("GARRISON TRAFFIC checks=",checks," failures=",failures)
	quit(int(failures>0))
