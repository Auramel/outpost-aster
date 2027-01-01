extends SceneTree
# --fixed-fps 60 --script res://tests/bridge_shift.gd -- --automated --garrison
# --native-swarm --settings-file PATH [--capture-dir PATH --size 1920x1080]
const Game := preload("res://scenes/outpost.tscn")
const Close := preload("res://tests/match_teardown.gd")
const Tick := 1./60.
var game: Node
var player: AsterPlayer
var camera: Camera3D
var capture := ""
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ",label)
		failures += 1


func _picture(tag: String, from := Vector3.INF, target := Vector3.ZERO) -> void:
	if capture.is_empty():
		return
	if from.is_finite():
		camera.global_position = from
		camera.look_at(target)
		camera.force_update_transform()
		camera.make_current()
		game.assault.native_match._render()
		game.hud.hide()
	for step in 3:
		RenderingServer.force_draw(false,Tick)
	var image := root.get_texture().get_image()
	print("VIEW ",tag," ",image.get_size())
	_check(image.save_jpg(capture.path_join(tag+".jpg"),.95)==OK,tag)


func _setup() -> bool:
	var args := OS.get_cmdline_user_args()
	if "--settings-file" not in args or "--automated" not in args or "--garrison" not in args:
		quit(2)
		return false
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	if "--capture-dir" in args:
		capture = args[args.find("--capture-dir")+1]
		var size := args[args.find("--size")+1].split("x")
		await AsterDisplay.apply(root, AsterDisplay.Mode.WINDOWED,Vector2i(int(size[0]),int(size[1])))
		root.content_scale_size = Vector2i(int(size[0]),int(size[1]))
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
	player = game.player
	player.input_enabled = true
	camera = Camera3D.new()
	game.add_child(camera)
	camera.fov = 62.
	for step in 60:
		await physics_frame
	return true


func _run() -> void:
	if not await _setup():
		return
	for i in [12,13,14]:
		var officer: Dictionary = game.garrison.roster[i]
		_check(officer.at and officer.goal==i and officer.weapon==&"","staffed "+str(i))
	_check(game.find_child("OpsRoom_Communications*",true,false)==null,"no bay or lamp")
	for z in [1.32,2.4,3.8,4.73,5.46]:
		for y in [16.5,17.1,17.65]:
			_check(AsterArt.ray(game.get_world_3d(),Vector3(20.,y,z),Vector3(24.,y,z),AsterArt.SOLID|AsterArt.ACCESS).is_empty(),"flight deck aisle %f/%f" % [y,z])
	for tool in [1,2,5,6,1]:
		player.set_tool(tool)
		_check(player.tool==tool and is_equal_approx(player.eye.fov,AsterPlayer.EYE_FOV),"switch field "+str(tool))
		for step in 28:
			await physics_frame
		_check(is_equal_approx(player.eye.fov,AsterPlayer.EYE_FOV),"rest field "+str(tool))
		_picture("tool"+str(tool))
	player.view.toggle()
	for tool in [1,2,5,6,1]:
		player.set_tool(tool)
		for step in 19:
			await physics_frame
		_check(player.view.third and is_equal_approx(player.view.chase.fov,game.balance.hip_fov),"chase field "+str(tool))
	player.view.toggle()
	player.input_enabled = false
	_picture("desk",Vector3(16.74,18.3,5.80),Vector3(16.64,17.,8.42))
	_picture("aisle",Vector3(18.47,17.76,3.4),Vector3(25.71,17.19,3.68))
	_picture("post1",Vector3(-14.65,14.7,10.2),Vector3(-18.4,13.4,5.9))
	_picture("post4",Vector3(35.93,18.64,11.76),Vector3(33.4,17.38,7.53))
	await _maintenance()
	await _gallery()
	failures += await Close.finish(self,game)
	print("BRIDGE checks=",checks," failures=",failures)
	quit(int(failures>0))


func _maintenance() -> void:
	var service: AsterEngineering = game.engineering
	var robot: AsterEngineer = service.robots.front()
	service._plan_left = 1000.
	var wall: AsterStructure = game.get_node("Outwork02")
	for target in [wall,game.get_node("MainWall02"),game.gate,game.core,game.turrets[0],player.emplacements[0]]:
		target.hp = target.max_hp*.55
		robot.global_position = service._service_point(target)
		robot.set_task(target,false,PackedVector3Array())
		var working := 0
		var beams := 0
		for i in 82:
			await physics_frame
			if robot.working and i>18:
				working += 1
				if robot._pulse._batch.visible_instance_count>0:
					beams += 1
					if beams==2 and target in [wall,game.core,game.gate]:
						var p := robot.global_position
						_picture("repairCore" if target==game.core else "repair"+str(target.name),p+Vector3(-2.51,1.67,.67),p+Vector3(0,.41,-.49))
		print("REPAIR ",target.name," work=",working," light=",beams," tip=",robot._claw.to_global(Vector3(0,-.16,.594))," contact=",service.work_contact(robot,target))
		_check(working>30 and beams==working,"continuous beam at "+str(target.name))
		robot.set_task(null,false,PackedVector3Array())
		_check(robot._pulse._batch.visible_instance_count==0,"beam released")



func _gallery() -> void:
	game.garrison.stop()
	var outside := Vector3(0,3.8,24.)
	var entry := Vector3(0,2.4,12.)
	_picture("entry",outside,entry)
	for gate: AsterStructure in game.entry_gates:
		gate.damage(gate.hp+10.,INF)
	for gun: AsterTurret in game.turrets:
		gun.hp = 0.
	for step in 5:
		await physics_frame
	_picture("open",outside,entry)
	_picture("stairs",Vector3(0,9.,2.),Vector3(0,5.,10.5))
	var trial: Node = game.assault.native_match
	var pool: AsterSwarmMarch = trial.pool
	var start := Vector3(-1., AsterTerrain.surface_height(-1.,26.)+.04,26.)
	if not trial.send_ground(AsterBug.Kind.SUPER_TANK,PackedVector3Array([start,start+Vector3.FORWARD]),0,Vector2.ZERO,1.):
		_check(false,"crusher admission")
		return
	pool.reindex()
	var handle := pool.admissions()[0]
	pool.route_resume(handle,start,-1)
	var approaching := true
	var climbing := true
	for step in 1400:
		await physics_frame
		if pool.kind_of(handle) < 0:
			break
		var point := pool.positions()[0]
		if step==8:
			_picture("side",point+Vector3(11.9,3.8,5.6),point+Vector3.UP*1.72)
		if approaching and point.z<14.:
			_picture("breach",Vector3(1.,2.,21.),point+Vector3.UP*1.6)
			approaching = false
		if climbing and point.z<9.3:
			_picture("climb",Vector3(-.16,9.25,-1.15),point+Vector3.UP*1.8)
			climbing = false
		if point.z<0.:
			_picture("inside",Vector3(-2.09,11.86,-4.18),point+Vector3.UP*1.7)
			_check(not climbing and not approaching,"crusher traverses both gates")
			print("GALLERY inside ",point," step ",step)
			return
	_check(false,"no arrival in the upper courtyard")
