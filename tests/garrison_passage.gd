extends SceneTree
# --headless --fixed-fps 60 --script tests/garrison_passage.gd -- --automated --native-swarm --garrison --settings-file PATH
# Only the player is placed by this fixture. All passenger movement, door
# timing, physical support and manifest changes come from the live match.
const Director := preload("res://scripts/garrison_director.gd")
const Flight := preload("res://scripts/garrison_transport.gd")
const Close := preload("res://tests/match_teardown.gd")
const PAD := Flight.PAD
const POST := 9
var game: Node
var staff: Director
var ship: Flight
var player: CharacterBody3D
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> bool:
	checks += 1
	if ok:
		print("PASS G11 ",label)
	else:
		failures += 1
		printerr("FAIL G11 ",label," at ",staff.clock if staff else 0.)
	return ok


func _until(limit: int, condition: Callable) -> bool:
	for frame in limit:
		await physics_frame
		if game.lost:
			return false
		if condition.call():
			return true
	return false


func _place(at: Vector3) -> void:
	player.velocity = Vector3.ZERO
	player.global_position = at


func _closed() -> bool:
	# Test with the player's actual standing capsule just clear of the sill.
	var pose := Transform3D(Basis.IDENTITY,PAD+Vector3(0,.37,1.94))
	var hit := KinematicCollision3D.new()
	return player.test_move(pose,Vector3.FORWARD*1.35,hit) and hit.get_collider()==ship._shutter


func _open() -> bool:
	var pose := Transform3D(Basis.IDENTITY,PAD+Vector3(0,.37,1.94))
	return ship._left.position.x < -2. and ship._right.position.x > 2. \
		and not player.test_move(pose,Vector3.FORWARD*1.35)


func _support(z: float, surface: StaticBody3D, y: float) -> bool:
	var at := PAD+Vector3(-.82,0,z)
	var ray := PhysicsRayQueryParameters3D.create(at+Vector3.UP*.65,at-Vector3.UP*.1,AsterArt.OPERATOR_BARRIER)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(ray)
	return not hit.is_empty() and hit.collider==surface and absf(hit.position.y-PAD.y-y)<.02


func _exercise() -> void:
	for frame in 8:
		await physics_frame
	var old: int = staff.roster[POST].id
	staff.roster[POST].body.damage(1000.,INF)
	var landed := await _until(1000,func(): return ship.phase==Flight.State.UNLOADING and ship._open>.12)
	if not _check(landed and ship.visible and ship.global_position.distance_to(PAD)<.05 and _closed(),
			"touchdown with physical door closed"):
		return
	# Board the deployed ramp before the two leaves have slid apart.
	var deploying := await _until(40,func(): return ship._open>.57)
	var ramp := PAD+Vector3(-.82,.17,1.79)
	_place(ramp)
	_check(deploying and ship._open<1. and _support(1.79,ship._slope,.15),"player on ramp during opening")
	var held := true
	for frame in 110:
		await physics_frame
		held = held and ship.phase==Flight.State.UNLOADING and staff.brain.manifest_pending() \
			and staff.roster[POST].is_empty() and staff.arrivals==0 and staff.active==AsterBalance.GARRISON_MAX-1 \
			and player.global_position.distance_to(ramp)<.12
	_check(held and player.is_on_floor() and _open(),"occupied ramp prevents spawning through player")
	_place(game.SPAWN)
	var released := await _until(180,func(): return staff.arrivals==1)
	if not _check(released and not staff.roster[POST].is_empty(),"clear passage releases one passenger"):
		return
	var recruit := staff.roster[POST]
	var id: int = recruit.id
	var previous: Vector3 = recruit.body.global_position
	_check(id!=old and previous.distance_to(Director.Routes.threshold(PAD,0))<.16,
		"replacement begins inside the ship")
	var on_slope := false
	var walked := true
	for frame in 240:
		await physics_frame
		var p: Vector3 = recruit.body.global_position
		walked = walked and p.distance_to(previous)<.18 and ship.phase==Flight.State.UNLOADING
		if p.z>PAD.z+1.5 and p.z<PAD.z+2.1 and recruit.body.is_on_floor():
			on_slope = true
		previous = p
		if not staff.brain.ramp_busy():
			break
	if not _check(walked and on_slope and previous.z>PAD.z+2.92 and absf(previous.y-PAD.y)<.06
			and not staff.brain.ramp_busy() and not staff.brain.manifest_pending(),"continuous exit to apron"):
		return
	var doorway := PAD+Vector3(-.82,.32,1.08)
	_place(doorway)
	# Outlast both the native departure clock and the complete closing cycle.
	var duration := maxf(game.balance.garrison_landing,Flight.HOLD_TIME+Flight.OPEN_TIME)+1.
	held = true
	for frame in ceili(duration*60.):
		await physics_frame
		held = held and ship.phase==Flight.State.UNLOADING and ship.visible and _open() \
			and _support(1.79,ship._slope,.15) and _support(.72,ship._shell,.30) \
			and player.global_position.distance_to(doorway)<.12 and staff.arrivals==1 \
			and staff.active==AsterBalance.GARRISON_MAX and staff.brain.identity(POST)==id
	_check(held and player.is_on_floor(),"player holds open door and ramp beyond departure with no duplicate")
	_place(game.SPAWN)
	var closing := await _until(300,func(): return ship.phase==Flight.State.UNLOADING and ship._open<.45)
	_check(closing and _closed() and not _support(1.79,ship._slope,.15),"door blocks passage as ramp retracts")
	var launched := await _until(270,func(): return ship.phase==Flight.State.OUTBOUND)
	_check(launched and not _closed() and not _support(.72,ship._shell,.30),"departure clears ground colliders")
	var away := await _until(800,func(): return ship.phase==Flight.State.DOCKED)
	_check(away and not ship.visible and staff.arrivals==1 and staff.losses==1 and staff.active==AsterBalance.GARRISON_MAX
		and staff.brain.identity(POST)==id,"single arrival through end of flight")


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
	player = game.player
	staff = game.garrison
	if _check(staff != null and staff.active==AsterBalance.GARRISON_MAX and game.assault.native_match!=null,"native match"):
		ship = staff.transport
		await _exercise()
	failures += await Close.finish(self,game)
	print("GARRISON PASSAGE checks=",checks," failures=",failures)
	quit(int(failures>0))
