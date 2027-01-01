extends SceneTree
# --fixed-fps 60 --script tests/outwork_rifles.gd -- --automated --native-swarm
# --garrison --settings-file PATH [--capture-dir DIR]
const Game := preload("res://scenes/outpost.tscn")
const Director := preload("res://scripts/garrison_director.gd")
const Job := Director.Job
const Weather := preload("res://scripts/operator_weather.gd")
const FIRST := AsterGarrison.OUTWORK
const MAIN_WALL := [3,4,5,6,15,16]
const SECTIONS := [1,4,2,4,3,5,3,6]
var game: Node
var staff: Director
var errors := 0
var checks := 0
var capture := ""
var camera: Camera3D
var kills := {}


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ",label)
		errors += 1


func _picture(label: String, eye: Vector3, at: Vector3) -> void:
	if capture.is_empty():
		return
	camera.global_position = eye
	camera.look_at(at)
	camera.make_current()
	camera.force_update_transform()
	RenderingServer.force_draw(false,1./60.)
	var image := root.get_texture().get_image()
	print("View ",label," ",image.get_size())
	_check(image.get_size()==Vector2i(1920,1080) and image.save_jpg(capture.path_join(label+".jpg"),.95)==OK,label)


func _posts() -> void:
	var count := [0,0]
	for i in range(FIRST,Director.N):
		var m := staff.roster[i]
		var at: Vector3 = m.body.global_position
		var floor := AsterArt.ray(game.get_world_3d(),at+Vector3.UP*.15,at+Vector3.DOWN*.15,AsterArt.SOLID)
		_check(not floor.is_empty() and floor.collider.name=="Outwork%02dCollision" % SECTIONS[i-FIRST],"outwork floor %d" % i)
		_check(m.at and m.goal==i and m.job==Job.POST and m.duty==&"fire" and m.body.is_on_floor()
			and at.distance_to(staff.points[i])<.24,"on duty %d" % i)
		_check(m.kind==AsterSupply.Ammo.RIFLE and m.weapon==&"rifle" and m.magazine==m.capacity
			and m.reserve==m.reserve_cap and m.capacity>0 and m.reserve>0,"A-02 loadout %d" % i)
		count[int(at.x>0)] += 1
	_check(count==[4,4] and staff.active==27 and staff.combat.people.size()==27,"4+4 and original personnel")
	for i in MAIN_WALL:
		_check(staff.roster[i].at and staff.roster[i].duty==&"fire","main wall %d" % i)
	var gunner := staff.roster[4]
	var sockets := Director.Suit.HMG_SOCKETS
	var centre: Vector3 = (sockets[0]+sockets[1])*.5 + Director.Rest.GUNNER_OFFSET
	var at: Vector3 = gunner.body.global_position
	print("West M-75 at=",at," centre=",centre," time=",staff.clock)
	_check(gunner.job==Job.POST and gunner.goal==4 and gunner.braced and gunner.body.is_on_floor()
		and at.distance_to(centre)<.24 and absf(at.x-centre.x)<.04,"M-75 between the two heavy guns")


func _home() -> bool:
	# The upper western station takes two flights of stairs to reach.
	# Wait for the same posts that _posts() inspects, within the original timeout.
	for i in MAIN_WALL:
		var m := staff.roster[i]
		if m.is_empty() or m.job!=Job.POST or not m.at or m.goal!=i:
			return false
	for i in range(FIRST,Director.N):
		var m := staff.roster[i]
		if m.is_empty() or m.job!=Job.POST or not m.at or m.goal!=i:
			return false
	return true


func _exercise() -> void:
	var sheltered := range(FIRST,Director.N)
	sheltered.append(4)
	game.daylight._storm_left = 60.
	for step in 1800:
		await physics_frame
		if step%15 or step<90:
			continue
		var safe := true
		for i in sheltered:
			var m := staff.roster[i]
			if m.job!=Job.SHELTER or not m.at or not m.covered:
				safe = false
		if safe:
			break
	for i in sheltered:
		var m := staff.roster[i]
		print("Shelter ",i," job=",m.job," at=",m.pos," goal=",m.goal," time=",staff.clock)
		_check(m.job==Job.SHELTER and m.at and Weather.roof_at(m.body,1.58),"roof %d" % i)
	game.daylight._storm_left = 0.
	game.daylight._storm_wait = 1000.
	for step in 1800:
		await physics_frame
		if _home():
			break
	_check(_home(),"return after storm")
	_posts()
	var stock: int = game.warehouse.stock(AsterSupply.Ammo.RIFLE)
	var claimed := 0
	for i in [19,26]:
		var m := staff.roster[i]
		m.reserve = 0
		claimed += m.reserve_cap
	for step in 3300:
		await physics_frame
		if _home() and staff.roster[19].issued and staff.roster[26].issued:
			break
	for i in [19,26]:
		var m := staff.roster[i]
		print("Resupply ",i," at=",m.pos," job=",m.job," goal=",m.goal," issued=",m.issued)
		_check(m.issued==m.reserve_cap and m.reserve==m.reserve_cap and m.at and m.job==Job.POST,"resupply %d" % i)
	_check(stock-game.warehouse.stock(AsterSupply.Ammo.RIFLE)==claimed,"stock charged once per rifle")
	_check(_home(),"return from depot")


func _fire() -> void:
	var trial: Node = game.assault.native_match
	trial.loss.connect(func(_id: int, _at: Vector3, source: Node3D, _area: bool):
		if source: kills[source.name] = kills.get(source.name,0)+1)
	for row in 5:
		for col in 24:
			var x := -29.+col*2.5+float(row%2)*.7
			var z := 56.+row*3.
			var at := Vector3(x,AsterTerrain.surface_height(x,z)+.03,z)
			_check(trial.send_ground(AsterBug.Kind.GROUND,PackedVector3Array([at,Vector3(x,0.,26.)]),0,Vector2.ZERO,1.),"target admission")
	for step in 300:
		await physics_frame
		if step==43:
			_picture("west-fire",Vector3(-16.7,10.,33.),Vector3(-16.7,3.35,18.3))
			_picture("east-fire",Vector3(18.,10.,34.5),Vector3(18.,3.35,20.3))
		if step==64:
			_picture("west-detail",Vector3(-22.2,4.19,21.45),Vector3(-19.33,3.54,19.03))
			_picture("east-detail",Vector3(26.2,4.26,24.87),Vector3(24.34,3.57,21.60))
	var credited := [0,0]
	for i in range(FIRST,Director.N):
		var m := staff.roster[i]
		var hits: int = kills.get(m.body.name,0)
		print("Post ",i," at=",m.pos," shots=",m.capacity-m.magazine," kills=",hits)
		_check(m.capacity>m.magazine and m.at and m.job==Job.POST,"discharge %d" % i)
		credited[int(m.pos.x>0)] += hits
	_check(credited[0]>0 and credited[1]>0,"attributed kills on both wings")


func _breach() -> void:
	var walls: Array[AsterStructure] = []
	var identity := []
	for i in range(FIRST,Director.N):
		identity.append(staff.roster[i].id)
	for i in range(1,7):
		var wall := game.get_node("Outwork%02d"%i) as AsterStructure
		walls.append(wall)
		wall.damage(wall.max_hp,INF)
	for step in 45:
		await physics_frame
	for wall in walls:
		_check(not wall._volume_clear(),"occupied rubble "+wall.name)
		wall.repair(wall.max_hp)
	await physics_frame
	for wall in walls:
		_check(not wall.blocking,"wait for occupants "+wall.name)
	for step in 300:
		await physics_frame
	for i in range(FIRST,Director.N):
		var m := staff.roster[i]
		print("Apron ",i," ",m.pos," goal=",m.goal," at=",m.at)
		_check(m.at and m.goal<0 and m.duty==&"fire" and m.body.is_on_floor()
			and m.pos.y<.4 and m.pos.z>27.5,"guard the approach %d" % i)
	for wall in walls:
		_check(wall.blocking,"repaired "+wall.name)
	_check(game.gate.blocking and game.outer_gate.blocking,"defenders keep gates closed")
	for gate in game.entry_gates:
		_check(gate.toggle_gate(),"open "+gate.name)
	# Interrupt the return before the nearest soldier reaches the doors.
	for step in 100:
		await physics_frame
	_check(game.outer_gate.toggle_gate(),"interrupt return")
	for step in 85:
		await physics_frame
	var waiting := PackedVector3Array()
	for i in range(FIRST,Director.N):
		waiting.append(staff.roster[i].pos)
	for step in 30:
		await physics_frame
	for i in range(FIRST,Director.N):
		var m := staff.roster[i]
		_check(m.at and m.duty==&"fire" and m.pos.distance_to(waiting[i-FIRST])<.03,
			"hold when the route closes %d" % i)
	_check(game.outer_gate.toggle_gate(),"resume return")
	for step in 2400:
		await physics_frame
		if _home():
			break
		if step%360==359:
			for i in range(FIRST,Director.N):
				var m := staff.roster[i]
				if not m.at or m.goal<0:
					print("Rally ",step," ",i," ",m.pos," goal=",m.goal," at=",m.at)
	_check(_home() and not staff.losses,"return through open gates")
	for i in range(FIRST,Director.N):
		_check(staff.roster[i].id==identity[i-FIRST],"same soldier %d" % i)
	_posts()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--settings-file" not in args or "--automated" not in args or "--garrison" not in args or "--native-swarm" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	if "--capture-dir" in args and DisplayServer.get_name()!="headless":
		capture = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(capture)
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		root.content_scale_size = Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		RenderingServer.render_loop_enabled = false
	seed(71)
	game = Game.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF,71)
	game.daylight._storm_wait = 1000.
	game.daylight.set_clock(116.,true)
	game.player.input_enabled = false
	staff = game.garrison
	if not capture.is_empty():
		camera = Camera3D.new()
		game.add_child(camera)
		camera.fov = 62.
		game.hud.hide()
	for step in 20:
		await physics_frame
	_posts()
	if "--breach" in args and not errors:
		await _breach()
	elif not errors:
		if capture.is_empty() and "--fire-only" not in args:
			await _exercise()
		if not errors:
			await _fire()
	errors += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("OUTWORK checks=",checks," failures=",errors)
	quit(int(errors>0))
