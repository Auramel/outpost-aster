extends SceneTree
# --fixed-fps 60 --script tests/orbital_formation.gd -- --automated --no-garrison
# --settings-file PATH [--capture-dir DIR] [--wide]

const Scene := preload("res://scenes/outpost.tscn")
const Shuttle := preload("res://scripts/garrison_transport.gd")
const DECK := Vector3(32.83,16.207,3.28)
const STATIONS := [Vector3(62.42123,390.7039,250.3909), Vector3(143.4958,405.8549,238.3223),
	Vector3(4.495847,411.8549,270.3224)]
const ORDER := [0,1,2,0,2,1,0,1,2]
var game: Node
var player: AsterPlayer
var drops: AsterCargoDrops
var checks := 0
var failures := 0
var output := ""
var fixed: Array[Vector4] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var settings := args.find("--settings-file")
	if "--automated" not in args or "--no-garrison" not in args or settings < 0 or settings+1 >= args.size():
		quit(2)
		return
	AsterSettings.config_path = args[settings+1]
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		RenderingServer.render_loop_enabled = false
	seed(727)
	game = Scene.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	drops = game.cargo_drops
	player = game.player
	player.view.select(preload("res://scripts/operator_view.gd").Mode.FIRST)
	player.global_position = DECK
	await _frames(18)
	_formation()
	_patrol()
	if not output.is_empty():
		await _pictures()
	_mission()
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("ORBITAL FORMATION checks=",checks," failures=",failures)
	quit(int(failures > 0))


func _formation() -> void:
	var fleet := drops._fleet
	_check(fleet.get_child_count() == 7,"three launch platforms and four batches")
	var total := 0
	var draws := 0
	var order := {&"orbital_carrier":2, &"orbital_frigate":3, &"orbital_corvette":4, &"orbital_fighter":9}
	for ship: MeshInstance3D in fleet.find_children("*","MeshInstance3D",true,false):
		_bound(ship.global_transform, ship.mesh.get_aabb())
		draws += ship.mesh.get_surface_count()
		total += 1
	for group: MultiMeshInstance3D in fleet.find_children("*","MultiMeshInstance3D",true,false):
		var batch := group.multimesh
		_check(batch.instance_count == order.get(group.name,0), "class count "+group.name)
		_check(group.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"no ground shadows "+group.name)
		if group.name != &"orbital_fighter" and DisplayServer.get_name() != "headless":
			for i in batch.instance_count:
				_bound(group.global_transform * batch.get_instance_transform(i), batch.mesh.get_aabb())
		total += batch.instance_count
		draws += batch.mesh.get_surface_count()
	print("FLEET ships=",total," surfaces per pass=",draws)
	_check(total == 21 and draws <= 32,"complete formation within original surface budget")
	var transport := Shuttle.new()
	game.add_child(transport)
	transport.setup(game)
	_check(transport._start.distance_to(STATIONS[1]) < .001,"relief shuttle at starboard escort")
	transport.queue_free()


func _bound(at: Transform3D, box: AABB) -> void:
	var center := at * box.get_center()
	fixed.append(Vector4(center.x, center.y, center.z, box.size.length()*.5*at.basis.x.length()))


func _patrol() -> void:
	var wings := drops._wings
	var synced := true
	var initial := wings[0]
	var previous := initial
	var clear := true
	var aligned := true
	var stride := 0.
	var margin := INF
	var radius := wings[0].basis.x.length() * drops._fighters.mesh.get_aabb().size.length()*.5
	for sample in 240:
		drops.tick(drops.PATROL_PERIOD / 240.)
		var current := wings[0]
		var heading := previous.origin.direction_to(current.origin)
		aligned = aligned and heading.dot(-current.basis.z.normalized()) > .99
		stride += current.origin.distance_to(previous.origin)
		previous = current
		for i in wings.size():
			var ship := wings[i]
			# The headless dummy renderer returns identity for every instance.
			if DisplayServer.get_name() != "headless":
				synced = synced and drops._fighters.get_instance_transform(i).is_equal_approx(ship)
			var world := drops._fleet.to_global(ship.origin)
			clear = clear and world.distance_to(DECK) < player.eye.far-10.
			for hull in fixed:
				var center := Vector3(hull.x, hull.y, hull.z)
				margin = minf(margin, world.distance_to(center) - hull.w - radius)
			for j in i:
				clear = clear and ship.origin.distance_squared_to(wings[j].origin) > 20.*20.
	if DisplayServer.get_name() != "headless":
		_check(synced, "rendered patrol follows all nine flight paths")
	print("PATROL path=",stride," minimum hull gap=", margin," checked against ",fixed.size()," ships")
	_check(margin > 5.,"moving wings clear of capital ships")
	_check(clear and aligned,"patrol clearance, heading and far plane")
	_check(stride > 800. and previous.origin.distance_to(initial.origin) < .001,"continuous orbit and return")
	for i in ORDER.size():
		_check(drops.orbital_origin(i).distance_to(STATIONS[ORDER[i]]) < .001,"unchanged station %d" % i)


func _weather(clock: float, strength: float) -> void:
	game.daylight._storm_duration = 120.
	game.daylight._storm_left = 60. if strength > 0. else 0.
	game.daylight.storm_strength = strength
	game.daylight.set_clock(clock,true)
	game._tick_supply(0.)
	drops.tick(0.)
	_check(drops._fleet.visible == (strength < .71),"fleet visibility %.2f" % strength)


func _mission() -> void:
	_weather(72.,0.)
	var store: AsterSupply = game.warehouse
	const KIND := AsterSupply.Ammo.THRESHER
	var stock := store.physical_stock(KIND)
	store.take(KIND,150)
	var price := store.price(KIND,150)
	game.combat_points = price
	_check(game._order_ammo(KIND,150) and game.combat_points == 0,"one debit")
	var order := store.next_delivery()
	if not order:
		return
	drops.tick(0.)
	_check(drops._courier.visible and drops._courier.global_position.distance_to(STATIONS[0]) < .001,"cargo released by cruiser")
	var salvo: AsterOrbitalStrike = game.orbital
	_check(salvo.start(Vector2(0,125)) and salvo._bolts.size() == ORDER.size(),"nine shells")
	game._tick_supply(.8)
	drops.tick(.8)
	salvo.tick(.8)
	for i in salvo._bolts.size():
		var bolt := salvo._bolts[i]
		var phase := (.8-i*salvo.SHOT_INTERVAL)/salvo.FLIGHT_TIME
		var point: Vector3 = STATIONS[ORDER[i]].lerp(salvo._impacts[i],phase*phase)
		var tip := bolt.global_position - bolt.global_basis.z * salvo.BOLT_LENGTH*.5
		_check(bolt.visible and point.distance_to(tip) < .001,"muzzle and flight path %d" % i)
	var paused := drops._courier.global_position
	var cooldown := salvo.cooldown
	_weather(447.,1.)
	game._tick_supply(10.)
	drops.tick(10.)
	salvo.tick(10.)
	_check(not store.fleet_ready and store.next_delivery() == order and drops._courier.global_position == paused,"held delivery")
	_check(salvo.cooldown == cooldown and not salvo._bolts[0].visible,"held salvo")
	_weather(447.,0.)
	salvo.tick(4.)
	_check(not salvo.point.is_finite() and salvo._next_impact == ORDER.size(),"all impacts resume")
	var descent := store.time_until(order) - order.unload_time*.5
	game._tick_supply(descent)
	drops.tick(descent)
	_check(drops._courier.global_position.is_equal_approx(drops._landing) and store.reserved(KIND) == 150,"landing before credit")
	game._tick_supply(order.unload_time*.5)
	drops.tick(0.)
	_check(store.physical_stock(KIND) == stock and store.reserved(KIND) == 0 and drops._returning,"one delivery")
	game._tick_supply(game.balance.orbital_return_time)
	drops.tick(0.)
	_check(not drops._courier.visible and drops._courier.global_position.distance_to(STATIONS[0]) < .001,"docked at cruiser")


func _pictures() -> void:
	var axis := player.eye.global_position.direction_to(drops._fleet.global_position)
	player.rotation.y = atan2(-axis.x,-axis.z)
	for clock in [72.,447.]:
		var tag := "day" if clock < 100. else "night"
		_weather(clock,0.)
		player.set_tool(1)
		player.eye.rotation.x = asin(axis.y)-.153
		await _frames(24)
		_frame(tag+"-formation")
		if clock < 100.:
			var calls := root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			drops._fleet.hide()
			for i in 3:
				RenderingServer.force_draw(false)
			calls -= root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			print("View from deck, fleet draw calls=",calls)
			_check(calls > 0 and calls <= 32,"visible fleet draw budget")
			drops._fleet.show()
			player.eye.rotation.x = asin(axis.y)-.299
			await _frames(4)
			_frame("day-base")
		player.eye.rotation.x = asin(axis.y)
		player.set_tool(player.BINOCULAR_SLOT)
		for step in [1,2,3]:
			player._binocular_step = step
			player._update_binocular_fov()
			await _frames(8)
			_frame(tag+"-x%d" % player.binocular_magnification())
		player.set_tool(1)
		drops.tick(10.)
		player.eye.rotation.x = asin(axis.y)-.153
		await _frames(24)
		_frame(tag+"-pass")
	_weather(72.,1.)
	await _frames(4)
	_frame("storm")


func _frame(key: String) -> void:
	game.hud._update()
	for i in 3:
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size and image.save_jpg(output.path_join(key+".jpg"),.96) == OK,key)
	print("VIEW ",key," calls ",root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		" primitives ",root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
