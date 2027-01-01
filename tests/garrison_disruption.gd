extends SceneTree
# --headless --fixed-fps 60 --script tests/garrison_disruption.gd -- --automated --native-swarm --garrison --settings-file PATH
# Only hazards, wounds and access to services are scripted. Orders, collisions,
# health changes, movement, manifest and landing are those of the live match.
const Director := preload("res://scripts/garrison_director.gd")
const Job := Director.Job
const Flight := preload("res://scripts/garrison_transport.gd")
const Phase := Flight.State
const Weather := preload("res://scripts/operator_weather.gd")
const Close := preload("res://tests/match_teardown.gd")
var game: Node
var staff: Director
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> bool:
	checks += 1
	if ok:
		print("PASS ",label)
	else:
		failures += 1
		printerr("FAIL ",label," at ",staff.clock if staff else 0.)
	return ok


func _advance(limit: int, until := Callable()) -> bool:
	for i in limit:
		await physics_frame
		if game.lost:
			return false
		if until.is_valid() and until.call():
			return true
	return not until.is_valid()


func _barrier(at: Vector3, size: Vector3) -> StaticBody3D:
	var blocker := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	blocker.add_child(shape)
	blocker.position = at
	game.add_child(blocker)
	return blocker


func _home(m: Dictionary) -> bool:
	return m.job == Job.POST and m.at and m.body.global_position.distance_to(staff.points[m.post]) < .32


func _storms() -> void:
	var rifle := staff.roster[3]
	var officer := staff.roster[11]
	var identity: int = rifle.id
	var rounds: int = rifle.magazine + rifle.reserve
	for cycle in [1,2]:
		var hp: float = rifle.hp
		var indoor: Vector3 = officer.body.global_position
		var indoor_hp: float = officer.hp
		game.daylight._storm_duration = 50.
		game.daylight._storm_left = 44.
		var sheltered := await _advance(750,func(): return rifle.job == Job.SHELTER and rifle.at and rifle.covered)
		_check(sheltered and rifle.hp < hp and Weather.roof_at(rifle.body,1.58)
			and rifle.body.global_position.distance_to(staff.points[3]) > 1., "G09 exposed journey and real cover %d" % cycle)
		var protected_hp: float = rifle.hp
		await _advance(45)
		_check(rifle.hp == protected_hp and officer.hp == indoor_hp and Weather.roof_at(officer.body,1.58)
			and officer.body.global_position.distance_to(indoor) < .3,"G09 both roofs protect %d" % cycle)
		game.daylight._storm_left = 0.
		game.daylight._storm_wait = 1000.
		var back := await _advance(1050,func(): return _home(rifle) and _home(officer) and _home(staff.roster[7]))
		_check(back and rifle.id == identity and rifle.magazine + rifle.reserve == rounds,
			"G09 same soldier and ammunition after all-clear %d" % cycle)


func _ward() -> int:
	var patient := staff.roster[7]
	var medic := staff.roster[9]
	var other := staff.roster[18]
	var start: Vector3 = patient.body.global_position
	patient.body.damage(patient.hp-4.,INF)
	var wounded: float = patient.hp
	var moving := await _advance(180,func(): return patient.job == Job.REST and not patient.at and patient.body.global_position.distance_to(start)>1.)
	_check(moving and wounded > 0. and patient.hp == wounded,"G08 physical approach without remote healing")
	# The hospital node exposes service availability. Its authored portal
	# is part of the fortress, so also close the opening with a solid body.
	var door := _barrier(staff.points[195]+Vector3.UP*1.1,Vector3(2.15,2.2,.22))
	game.field_hospital.hide()
	await _advance(90)
	_check(patient.job != Job.REST and patient.hp == wounded and patient.body.global_position.z > door.position.z
		and patient.body.global_position.distance_to(start) < .4,"G08 closure cancels bed and returns wounded guard")
	door.queue_free()
	game.field_hospital.show()
	var admitted := await _advance(600,func(): return patient.job == Job.REST and patient.at)
	if not _check(admitted and patient.body.global_position.distance_to(staff.points[patient.goal])<.15,
			"G08 reopened ward receives same patient"):
		return -1
	var aid: int = Director.AID + patient.goal - Director.BED
	var arrived := await _advance(295,func(): return medic.job == Job.ASSIST and medic.at and medic.goal == aid)
	if not _check(arrived and medic.body.global_position.distance_to(staff.points[aid])<.32 and patient.hp<game.balance.player_hp,
			"G08 first medic reaches bedside"):
		return -1
	var old_id: int = medic.id
	var second_post: Vector3 = other.body.global_position
	medic.body.damage(1000.,INF)
	_check(staff.roster[9].is_empty() and not medic.body.alive and not medic.body.collision_layer and staff.active==AsterBalance.GARRISON_MAX-1,
		"G08 dead medic leaves a real vacancy")
	var relieved := await _advance(375,func(): return other.job == Job.ASSIST and other.at and other.goal == aid)
	_check(relieved and other.body.global_position.distance_to(second_post)>1. and other.body.global_position.distance_to(staff.points[aid])<.32
		and patient.job==Job.REST and patient.at,"G08 second medic walks to same occupied bed")
	_check(await _advance(640,func(): return _home(patient) and patient.hp==game.balance.player_hp),
		"G08 patient recovers and walks back to guard duty")
	return old_id


func _flight(old_id: int) -> void:
	var ship := staff.transport
	var pad := Flight.PAD
	var inbound := await _advance(1200,func(): return ship.phase==Phase.INBOUND and ship.global_position.distance_to(pad)<20.)
	if not _check(inbound and ship.is_visible_in_tree() and ship.global_position.y>pad.y+8.,"G11 visible inbound transport"):
		return
	var before := ship.global_position
	var obstacle := _barrier(pad+Vector3.UP,Vector3(1.,2.,1.))
	var aborted := await _advance(90,func(): return ship.phase==Phase.OUTBOUND)
	var closest := ship.global_position.distance_to(pad)
	var clear_of_pad := await _advance(180,func(): return ship.global_position.distance_to(pad)>before.distance_to(pad)+4.)
	_check(aborted and closest>3. and clear_of_pad and staff.arrivals==0 and staff.roster[9].is_empty(),
		"G11 obstacle forces climb before touchdown with no spawn")
	var away := await _advance(720,func(): return ship.phase==Phase.DOCKED)
	await _advance(40)
	_check(away and not ship.visible and staff.arrivals==0 and staff.active==AsterBalance.GARRISON_MAX-1,"G11 occupied pad holds vacancy")
	obstacle.queue_free()
	var landed := await _advance(850,func(): return staff.arrivals>0)
	if not _check(landed and ship.phase==Phase.UNLOADING and ship.global_position.distance_to(pad)<.1
			and staff.active==AsterBalance.GARRISON_MAX and not staff.roster[9].is_empty(),"G11 replacement lands after pad clears"):
		return
	var recruit := staff.roster[9]
	_check(recruit.id!=old_id and recruit.body.global_position.distance_to(Director.Routes.threshold(pad,0))<.3
		and recruit.body.global_position.distance_to(staff.points[9])>5.,"G11 new medic exits at ship")
	var done := await _advance(1200,func(): return ship.phase==Phase.DOCKED and _home(recruit))
	_check(done and not ship.visible and staff.arrivals==1 and staff.losses==1 and staff.active==AsterBalance.GARRISON_MAX,
		"G11 one replacement walks to duty and ship departs")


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
	# Leave enough time for bedside handover. Only the pre-flight wait is shortened.
	game.balance.garrison_replacement_delay = 14.
	root.add_child(game)
	current_scene = game
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF,71)
	game.daylight._storm_wait = 1000.
	game.daylight.set_clock(116.,true)
	game.player.input_enabled = false
	staff = game.garrison
	if _check(staff != null and staff.active==AsterBalance.GARRISON_MAX and game.assault.native_match!=null,"native match and full crew"):
		await _advance(16)
		await _storms()
		var old_id := await _ward()
		if old_id >= 0:
			await _flight(old_id)
	failures += await Close.finish(self,game)
	print("GARRISON DISRUPTION checks=",checks," failures=",failures)
	quit(int(failures>0))
