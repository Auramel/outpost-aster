extends SceneTree
# Run with --fixed-fps 60 --script tests/garrison_live.gd -- --automated
# --native-swarm --garrison --settings-file ... [--capture-dir ...]
# No direct relocation of a crew member. Only test stimuli use privileged calls.

const Director := preload("res://scripts/garrison_director.gd")
const Job := Director.Job
const Ammo := AsterSupply.Ammo
const Flow := AsterSupply.Flow
const Close := preload("res://tests/match_teardown.gd")
var game: Node
var staff: Director
var checks := 0
var failures := 0
var args := OS.get_cmdline_user_args()
var camera: Camera3D
var capture := ""
var reel := ""
var frames := 0
var previous: Dictionary = {}
var legs: Array = []
var casualties := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)
	else:
		print("PASS ",label)


func _run() -> void:
	if "--settings-file" not in args or "--native-swarm" not in args or "--automated" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		capture = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(capture)
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	seed(71)
	game = load("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	# Shorten only the departure wait in this fixture. Orders tests verify 120 s.
	game.balance.garrison_replacement_delay = 4.
	root.add_child(game)
	current_scene = game
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF,71)
	game.daylight._storm_wait = 1000.
	game.daylight.set_clock(116.,true)
	game.player.input_enabled = false
	staff = game.garrison
	if not staff or not game.assault.native_match:
		printerr("Missing native match or garrison")
		quit(3)
		return
	if not capture.is_empty():
		# A hidden or unfocused window may skip presentation entirely. Capture
		# a deterministic frame on its physics tick, just like bipod_motion.
		RenderingServer.render_loop_enabled = false
		camera = Camera3D.new()
		game.add_child(camera)
		camera.fov = 66.
		camera.make_current()
		game.hud.hide()
	if "--garrison-one" in args:
		await _one()
	else:
		await _roster()
		await _stock()
		await _patients()
		await _repair_and_storm()
		await _relief()
	_balance()
	print("GARRISON CPU samples,observe,brain,move,combat,pose,max_us ",staff.cpu,
		" queries=",staff.combat.target_calls," target_us=",staff.combat.target_us)
	print("GARRISON SESSION ", JSON.stringify({"seconds":staff.clock,"crew":staff.active,"losses":staff.losses,
		"arrivals":staff.arrivals,"shots":staff.shots,"checks":checks,"failed":failures,"changes":legs}))
	failures += await Close.finish(self,game)
	print("GARRISON LIVE checks=",checks," failures=",failures)
	quit(int(failures>0))


func _watch(label: String, eye: Vector3, target: Vector3) -> void:
	if capture.is_empty():
		return
	reel = label
	frames = 0
	camera.global_position = eye
	camera.look_at(target)
	DirAccess.make_dir_recursive_absolute(capture.path_join(label))


func _advance(n: int, until := Callable()) -> bool:
	for i in n:
		await physics_frame
		if game.lost:
			printerr("Unexpected loss ",game.loss_reason)
			return false
		if i % 30 == 0:
			for m in staff.roster:
				if m.is_empty():
					continue
				var state := [m.id,m.job,m.at,m.goal]
				if previous.get(m.post) != state:
					legs.append([snappedf(staff.clock,.01), m.post, state, str(m.pos), snappedf(m.hp,.01),m.reserve])
					previous[m.post] = state
		if not reel.is_empty() and Engine.get_physics_frames() % 5 == 0 and frames < 108:
			camera.make_current()
			camera.force_update_transform()
			RenderingServer.force_draw(false, 1./12.)
			var path := capture.path_join(reel).path_join("%04d.jpg" % frames)
			if root.get_texture().get_image().save_jpg(path,.91)!=OK:
				printerr("Capture failed ",path)
				failures += 1
			frames += 1
		if until.is_valid() and until.call():
			return true
	return not until.is_valid()


func _one() -> void:
	_check(staff.active==1,"G01 single live rifle")
	var m: Dictionary = staff.roster[3]
	await _advance(20)
	var trial: Node = game.assault.native_match
	# Disable the other sources only for attribution of this single hit.
	for turret in game.turrets:
		turret.rounds = 0
	for gun in game.dreadnoughts:
		gun.rounds = 0
	var before: int = game.warehouse.stock(m.kind)
	_watch("fire",m.pos+Vector3(1.75,1.58,-1.23),m.pos+Vector3.UP*1.35)
	for j in 8:
		var x: float = m.pos.x + (j-4)*1.6
		var at := Vector3(x,0.,52.+j*1.3)
		at.y = AsterTerrain.surface_height(x,at.z)+.03
		_check(trial.send_ground(AsterBug.Kind.GROUND,PackedVector3Array([at, Vector3(x,0.,22.)]),0,Vector2.ZERO,1.),"G03 spawn %d" % j)
	trial.loss.connect(func(_id: int, _at: Vector3, source: Node3D, _area: bool):
		if source==m.body:
			casualties+=1)
	_check(await _advance(840,func(): return casualties>0),"G03 attributed lethal hit")
	if not capture.is_empty():
		await _advance(260)
	_check(staff.shots>0 and m.magazine<m.capacity and game.warehouse.stock(m.kind)==before,"G04b shot from magazine")
	m.reserve = 0
	_watch("departure",m.pos+Vector3(-1.6,1.5,-3.1),m.pos+Vector3.UP)
	_check(await _advance(1200,func(): return m.issued>0),"G04 actual pickup")
	_check(m.issued==m.reserve_cap and before-game.warehouse.stock(m.kind)==m.issued,"G04 ledger")
	_check(await _advance(1500,func(): return m.job==Job.POST and m.at),"G04 post restored")
	print("GARRISON ONE hits=",casualties," shots=",staff.shots," issued=",m.issued," position=",m.pos)


func _roster() -> void:
	var size: int = 15 if "--garrison-15" in args else game.balance.garrison_size
	_check(staff.active==size,"G01 headcount")
	_watch("warehouse",Vector3(1.07,8.6,-6.94),Vector3(2.86,8.05,-9.42))
	await _advance(441)
	var persons := {}
	for i in size:
		var m := staff.roster[i]
		_check(m.post==i and m.person>0 and not persons.has(m.person),"G01 unique post %d" % i)
		persons[m.person] = true
		if i!=8:
			_check(m.at and m.pos.distance_to(staff.points[i])<.52,"G01 reach post %d, %s" % [i,m.pos])
	_check(staff.roster[8].at and staff.roster[8].goal==119 and game.warehouse.flows[Flow.CREW].count(0)==Ammo.size(),"G02 clerk activity without stock change")
	_watch("command",Vector3(16.64,17.92,1.69),Vector3(16.64,17.36,5.55))
	await _advance(150)
	var moment := staff.clock
	game.paused = true
	staff.tick(1.)
	_check(moment==staff.clock,"G12 pause")
	game.paused = false
	_watch("optic",staff.points[3]+Vector3(3.2,1.62,3.8),staff.points[3]+Vector3.UP*1.3)
	if camera:
		camera.fov = 14.
	await _advance(90)
	if camera:
		camera.fov = 66.
	reel = ""


func _stock() -> void:
	var m := staff.roster[3]
	var store: AsterSupply = game.warehouse
	var start := store.stock(m.kind)
	m.magazine = 0
	m.reserve = 0
	_check(await _advance(100,func(): return m.job==Job.REFILL),"G04 dispatch")
	_check(staff.issue(m.id,m.version)==0 and store.stock(m.kind)==start,"G04 no issue in transit")
	game.supply.hide()
	await _advance(5)
	_check(m.job!=Job.REFILL and store.stock(m.kind)==start,"G04 depot blocked")
	game.supply.show()
	_check(await _advance(1500,func(): return m.issued>0),"G04 reached counter")
	_check(start-store.stock(m.kind)==m.issued and staff.issue(m.id,m.version)==0,"G04 single grant")
	_stock_hint()
	_check(await _advance(1500,func(): return m.at and m.job==Job.POST and m.magazine>0),"G04 loaded on return")
	_check(m.magazine+m.reserve==m.issued,"G04b reload conservation")
	_balance()


func _patients() -> void:
	var a := staff.roster[7]
	var b := staff.roster[3]
	var ammo: int = b.magazine+b.reserve
	game.player.global_position = staff.beds[0]
	# The wall is about five seconds farther from the ward than the depot.
	# Stage the two injuries so the patients need care at the same time.
	staff.hit(b.id,74.,INF)
	await _advance(286)
	staff.hit(a.id,80.,INF)
	_check(await _advance(1500,func(): return a.job==Job.REST and b.job==Job.REST and a.at and b.at),"G08 reach ward")
	_check(a.goal!=b.goal and a.goal!=60 and b.goal!=60,"G08 player and two beds")
	_watch("hospital",Vector3(-6.96,9.,-7.45),Vector3(-6.92,7.99,-11.9))
	var helped := false
	var together := false
	for i in 12:
		await _advance(25)
		var worker := staff.roster[9]
		helped = helped or (worker.job==Job.ASSIST and worker.at)
		var other := staff.roster[18]
		if not other.is_empty() and other.job==Job.ASSIST and other.at:
			together = together or (worker.job==Job.ASSIST and worker.at and worker.goal!=other.goal)
	_check(helped,"G08 attendant arrived")
	if "--garrison-15" not in args:
		_check(together,"G08 two nurses at distinct beds")
	_check(await _advance(1850,func(): return a.job==Job.POST and b.job==Job.POST and a.at and b.at),"G08 return")
	_check(a.hp==game.balance.player_hp and b.hp==game.balance.player_hp and b.magazine+b.reserve==ammo,"G08 health only")
	game.player.global_position = game.SPAWN
	reel = ""


func _repair_and_storm() -> void:
	var m := staff.roster[0]
	var left: Node3D = game.player.emplacements[0]
	var right: Node3D = game.player.emplacements[3]
	var previous_ammo: int = left.reserve + left.rounds
	_watch("repair",m.pos+Vector3(2.79,1.84,2.1),m.pos+Vector3(.48,.91,1.))
	left.damage(10000.,INF)
	right.damage(10000.,INF)
	staff.hit(m.id,76.,INF)
	game.daylight._storm_duration = 60.
	game.daylight._storm_left = 54.
	await _advance(30)
	_check(m.job==Job.REPAIR and staff.roster[1].job==Job.REPAIR,"G06 both guns during storm")
	var first: float = left.hp
	await _advance(228)
	_check(left.hp>first and right.hp>0. and m.repairing,"G06 work at mount")
	_watch("storm",Vector3(-17.24,8.45,1.52),Vector3(-17.1,8.13,4.6))
	await _advance(251)
	_check(m.hp<24.,"G09 storm on exposed repairer")
	_check(await _advance(1200,func(): return not left.rebuilding and not right.rebuilding),"G07 finish shared repair")
	_check(left.hp==left.max_hp and right.hp==right.max_hp and previous_ammo==left.reserve+left.rounds,"G07 cap and ammo")
	var indoors := 0
	for person in staff.roster:
		if not person.is_empty() and person.covered:
			indoors += 1
	print("GARRISON SHELTER ",indoors,"/",staff.active)
	_check(indoors>=staff.active-2,"G09 physical roof")
	game.daylight._storm_left = 0.
	game.daylight._storm_wait = 1000.
	reel = ""
	_check(await _advance(2400,func(): return m.at and m.job==Job.POST and left.crew==m.id),"G06 treatment and return")
	left.claim_for_player()
	await _advance(2)
	_check(not left.crew and m.job==Job.STAND_BY,"G14 released controls")
	_check(await _advance(200,func(): return left.crew==m.id),"G14 operator back")


func _relief() -> void:
	var store: AsterSupply = game.warehouse
	store.take(Ammo.RIFLE,store.stock(Ammo.RIFLE))
	var before := staff.active
	var old: int = staff.roster[3].id
	for i in [3,9,13]:
		staff.hit(staff.roster[i].id,1000.,INF)
	_check(staff.active==before-3,"G11 vacancies")
	reel = ""
	await _advance(595)
	_watch("landing",Vector3(4.01,8.8,2.38),Vector3(8.35,8.48,-4.55))
	_check(await _advance(720,func(): return staff.arrivals==3),"G11 land three replacements")
	if staff.arrivals!=3:
		return
	var recruit := staff.roster[3]
	staff.hit(old,1000.,INF)
	_check(staff.active==before and recruit.id!=old and recruit.magazine+recruit.reserve==0,"G11 fresh identities with empty packs")
	await _advance(165)
	_check(store.stock(Ammo.RIFLE)==0 and not staff.spend_round(recruit.id),"G04c passengers bring no cargo")
	# Stay by the shelf, clear of the crew's issue point. The player's
	# automatic refill must consume part of this same physical delivery.
	var player: AsterPlayer = game.player
	var start: int = store.flows[Flow.PLAYER][Ammo.RIFLE]
	player.reserve = player.reserve_capacity()-4
	player.global_position = staff.points[Director.Routes.COVER+17]
	player.input_enabled = true
	_check(store.order(Ammo.RIFLE,600,100000)>0,"G04c real shipment")
	_check(await _advance(4800,func(): return recruit.issued>0),"G04c resume after delivery")
	player.input_enabled = false
	var personal: int = store.flows[Flow.PLAYER][Ammo.RIFLE]-start
	_check(personal==4 and player.reserve==player.reserve_capacity(),"G04c player shares delivery")
	_check(store.stock(Ammo.RIFLE)+recruit.issued+personal==600 and recruit.issued==596,"G04c exact expenditure")
	_stock_hint()
	player.global_position = game.SPAWN
	_check(await _advance(2400,func(): return recruit.at and staff.roster[9].at and staff.roster[13].at and recruit.job==Job.POST),"G11 report for duty")
	reel = ""


func _stock_hint() -> void:
	var interaction: AsterInteraction = game.player.interaction
	var prior := interaction.aimed
	var usable := interaction.usable
	interaction.aimed = game.supply
	interaction.usable = null
	var hint := interaction.action_hint()
	interaction.aimed = prior
	interaction.usable = usable
	var amount: int = game.warehouse.stock(Ammo.RIFLE)
	_check(hint=="Склад · %s · %d шт." % [AsterSupply.TITLES[Ammo.RIFLE],amount],"G04c HUD " + hint)


func _balance() -> void:
	var store: AsterSupply = game.warehouse
	for i in Ammo.size():
		_check(store.stock(i)==store.accounted(i) and store.stock(i)>=0,"G04 balance %d" % i)
	print("GARRISON LEDGER ",JSON.stringify(store.flows))
