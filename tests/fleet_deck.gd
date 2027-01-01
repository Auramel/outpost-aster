extends SceneTree
# --fixed-fps 60 --script tests/fleet_deck.gd -- --automated --settings-file <profile>
# Optional --film --capture-dir <existing project directory> requires a graphical renderer.

const Config := preload("res://scripts/fleet_config.gd")
const Models := preload("res://scripts/fleet_models.gd")
const Scene := preload("res://scenes/outpost.tscn")
const Flight := AsterAmmoDrone.Flight
const Ammo := AsterSupply.Ammo
var game: Node
var cargo: AsterCargoDrops
var store: AsterSupply
var engineers: AsterEngineering
var loaders: AsterAmmoFleet
var camera := Camera3D.new()
var checks := 0
var failures := 0
var _dir := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(452)
	var args := OS.get_cmdline_user_args()
	if args.has("--film") and args.has("--capture-dir") and DisplayServer.get_name() != "headless":
		_dir = args[args.find("--capture-dir") + 1]
	AsterSettings.config_path = args[args.find("--settings-file") + 1] if args.has("--settings-file") else OS.get_temp_dir().path_join("aster-fleet-%s.cfg" % OS.get_process_id())
	if args.has("--native-wide"):
		root.content_scale_size = Vector2i(3440, 1440)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	elif not _dir.is_empty():
		root.content_scale_size = Vector2i(1920, 1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = Scene.instantiate()
	game.balance = game.balance.duplicate()
	root.add_child(game)
	current_scene = game
	store = game.warehouse
	cargo = game.cargo_drops
	engineers = game.engineering
	loaders = game.ammo_fleet
	game.set_physics_process(false)
	game.player.set_physics_process(false)
	game.assault.set_physics_process(false)
	await physics_frame
	await physics_frame
	game.add_child(camera)
	camera.far = AsterCargoDrops.ORBIT_DRAW_DISTANCE
	camera.cull_mask &= ~AsterModels.VIEWMODEL_LAYER
	camera.make_current()
	game.hud.hide()
	game.daylight.set_clock(72., true)
	await _roster()
	await _supply()
	await _upgrades()
	await _flight()
	current_scene = null
	game.free()
	for tick in 8:
		await process_frame
		OS.delay_msec(15)
	print("ASTER FLEET checks=", checks, " failures=", failures)
	quit(int(failures > 0))

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _capture(tag: String, from: Vector3, to: Vector3, fov := 48.) -> void:
	if _dir.is_empty():
		return
	camera.position = from
	camera.look_at(to)
	camera.fov = fov
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var filename := _dir.path_join(tag + ".png")
	_check(root.get_texture().get_image().save_png(filename) == OK, "saved " + tag)
	print("Captured ", filename)

func _roster() -> void:
	_check(engineers.population() == 1 and loaders.population() == 2, "starting crews")
	var fleet := preload("res://scripts/codex_fleet.gd").entries(game.balance, game)
	var local: Dictionary = fleet[Models.Kind.LOADER]
	var orbital: Dictionary = fleet[Models.Kind.ORBITAL]
	_check(local.key == &"loader" and local.title == "Курьер" and local.tuning == game.drone_tuning, "courier uses turret supply upgrades")
	_check(orbital.key == &"orbital_courier" and orbital.title == "Доставщик" and orbital.tuning == store.transport, "orbital supply uses shipping upgrades")
	_check(loaders.drones[0].title == "Курьер-01" and loaders.drones[1].title == "Курьер-02", "numbered courier titles")
	_check(AsterCommandDisplay.TITLES[1] == "КУРЬЕРЫ" and AsterTuningPanel.DRONE_TABS == ["Курьеры", "Технические", "Доставщик"]
		and AsterCommandPanel.STATUS_TABS.slice(2) == AsterTuningPanel.DRONE_TABS, "fleet names agree across terminals")
	for i in 8:
		_check(loaders.enqueue(10000), "parallel ammunition order")
		if i < 5:
			_check(engineers.enqueue(10000), "parallel repair order")
	_check(not engineers.enqueue(10000) and not loaders.enqueue(10000) and not loaders.add_drone(), "cap includes paid jobs")
	for i in 8:
		engineers.tick(20.)
		loaders._produce(20.)
	_check(engineers.robots.size() == 6 and loaders.drones.size() == 10, "full fleet deployed")
	var first := engineers.robots[0]
	var second := loaders.drones[1]
	var a := first.parking_slot
	var b := second.parking_slot
	first.damage(1e6)
	second.damage(1e6)
	await physics_frame
	_check(engineers.enqueue(10000) and loaders.enqueue(10000), "can replace both casualties")
	engineers.tick(20.)
	loaders._produce(20.)
	_check(engineers.robots.back().parking_slot == a and loaders.drones.back().parking_slot == b, "replace only freed berths")
	game.recon.flight.buy()
	var taken := {}
	var delivery := {}
	for robot in engineers.robots:
		_check(not taken.has(robot.position) and robot.find_children("*", "Label3D", true, false).is_empty(), "unique berth, no floating title")
		taken[robot.position] = true
		_check(engineers.flight_column(robot.position).is_finite(), "builder flight column")
	for drone in loaders.drones:
		var dock := drone._pickup()
		_check(not taken.has(drone.position) and not delivery.has(dock), "unique parking and loading port")
		taken[drone.position] = true
		delivery[dock] = true
		_check(AsterArt.ray(game.get_world_3d(), dock, dock + Vector3.UP * 30, AsterArt.SOLID).is_empty(), "free loading approach")
		_check(dock.y > 13 and dock.z - cargo._landing.z > 2.24, "upper deck outside landing path")
	var center := Vector3(31.3, 16.8, .03)
	await _capture("full_park", center + Vector3(6, 9.5, 9.3), center, 53.)
	var unit := engineers.robots[0]
	var focus := unit.position + Vector3.UP * .51
	await _capture("ksm_close", focus + Vector3(-1.54, .06, -1.32), focus, 38.)
	await _capture("ksm_range", focus + Vector3(-3.2, 1.8, -7.7), focus, 31.)
	var frame := game.recon.flight as Node3D
	await _capture("scout_berth", frame.position + Vector3(3.43, 2.2, -4.46), frame.position, 43.)

func _advance(delta: float) -> void:
	store.advance_orders(delta)
	cargo.tick(delta)

func _supply() -> void:
	var kind := AsterTurretTuning.Type.THRESHER
	for k in Ammo.size():
		store.take(k, store.capacity(k))
	_advance(1.)
	_check(store.fill_fraction() == 0.0 and game.depot._meter.visible_instance_count == 0, "empty warehouse display")
	for k in Ammo.size():
		store.return_rounds(k, store.capacity(k))
	store.take(kind, 150)
	_check(store.order(kind, 150, 100000) > 0 and store.order(kind, 1, 10000) == 0, "near-full rack reserves exact vacancy")
	store.take(Ammo.RIFLE, 8)
	_check(store.order(Ammo.RIFLE, 8, 10000) > 0 and store.shipments().size() == 2, "second delivery queued")
	var first := store.next_delivery()
	_advance(.9)
	var at := cargo._courier.global_position
	await _capture("orbital_flight", at + Vector3(3.43, 1.2, -4.46), at, 45.)
	store.fleet_ready = false
	_advance(45.)
	_check(store.next_delivery() == first and at == cargo._courier.global_position, "storm suspends route and inventory")
	store.fleet_ready = true
	_advance(store.time_until(first) - first.unload_time * .64)
	_check(cargo._touchdown and cargo._courier.global_position.is_equal_approx(cargo._landing)
		and cargo._landing.y > 13. and cargo._crate.visible, "upper-deck touchdown and payload")
	var unit := loaders.drones[0]
	var turret: AsterTurret = game.turrets[0]
	turret.rounds = 0
	unit.dispatch(turret)
	for i in 320:
		unit.tick(.05)
		if unit.flight == Flight.LOADING:
			break
	_check(unit.flight == Flight.LOADING and unit.position.distance_to(cargo._landing) > 2.4, "loader docks beside unloading courier")
	await _capture("cargo_deck", cargo._landing + Vector3(-6, 4.65, 6), cargo._landing + Vector3(0, .08, .68), 49.)
	var entry := game.supply.global_position as Vector3
	await _capture("depot_front", entry + Vector3(4.4, 4.87, 11), entry + Vector3(0, 3.9, -.48), 48.)
	unit.tick(1.0)
	var amount := unit.payload
	_check(amount > 0 and unit._crate.visible and not loaders.drones[1]._crate.visible, "independent cassette state")
	await _capture("loader_loaded", unit.position + Vector3(1.22, .08, -1.51), unit.position, 37.)
	unit.cancel_delivery()
	_check(not unit._crate.visible and unit.payload == 0, "cancellation releases payload")
	var before := store.stock(kind)
	_advance(store.time_until(first) + .002)
	_check(store.stock(kind) == before + 150 and not cargo._crate.visible and store.return_left() > 0.0, "one credit at hatch")
	_advance(store.return_left() + .01)
	_check(store.stock(kind) == before + 150 and store.next_delivery().kind == Ammo.RIFLE, "no second credit during return")
	var next := store.next_delivery()
	_advance(store.time_until(next) + .01)
	_advance(store.return_left() + .01)
	_check(store.stock(Ammo.RIFLE) == store.capacity(Ammo.RIFLE) and store.shipments().is_empty(), "queue drained")
	store.take(kind, 1)
	_check(store.order(kind, 1, 100000) > 0, "new order after return")

func _flight() -> void:
	game.daylight.set_clock(72., true)
	var unit := engineers.robots[0]
	var target: AsterStructure = game.core
	target.damage(580, INF)
	unit.global_position = engineers._service_point(target)
	unit.set_task(target, false, PackedVector3Array())
	for tick in 32:
		unit.tick(1.0 / 60.0)
	_check(unit.working and unit._reach > .94 and unit._boom.rotation.x < -.75, "servicing extends articulated arm")
	var at := unit.position + Vector3.UP * .44
	await _capture("ksm_repair", at + Vector3(1.96, .07, .71), at, 42.)
	var drone := game.recon.flight as Node3D
	drone.assign(Vector2(0, 68))
	for tick in 96:
		game.recon.tick(.1)
	_check(drone.airborne() and drone._sensor.rotation.x > .45, "in-flight sensor pitched at surface")
	await _capture("scout_air", drone.to_global(Vector3(3.92, 1.28, -5.05)), drone.position, 41.)

func _upgrades() -> void:
	for tuning: AsterTuning in [engineers.robot_tuning, game.drone_tuning, store.transport, store]:
		for path in tuning.path_count():
			for rank in tuning.level_cap(path):
				_check(tuning.apply_upgrade(path), "applied rank %d of path %d" % [rank + 1, path])
	var unit := engineers.robots[0]
	var focus := unit.position + Vector3.UP * .51
	await _capture("ksm_rank", focus + Vector3(-1.54, .06, -1.32), focus, 38.)
	var first := store.next_delivery()
	_advance(store.time_until(first) - first.unload_time * .48)
	await physics_frame
	_check(cargo._display.visible and game.depot._links.visible_instance_count == 2*AsterTuning.MAX_LEVEL, "full depot and counter discount visible")
	game.daylight.set_clock(300., true)
	await _capture("cargo_night", cargo._landing + Vector3(-6, 4.65, 6), cargo._landing + Vector3(0, .08, .68), 49.)
	var center := Vector3(31.3, 16.8, .03)
	await _capture("fleet_night", center + Vector3(6, 9.5, 9.3), center, 53.)
	for i in Models.Kind.size():
		var a := Models.build(game, i)
		var b := Models.build(game, i)
		_check(a.get_node("Hull").mesh == b.get_node("Hull").mesh and a.get_node("Hull") != b.get_node("Hull"), "shared mesh, independent rig %d" % i)
		var surfaces := 0
		var distance := 0
		for part: MeshInstance3D in a.find_children("*", "MeshInstance3D", true, false):
			if String(part.name).begins_with("Distant"):
				distance += part.mesh.get_surface_count()
				_check(part.visibility_range_begin > 0 and part.get_parent().visibility_range_end == part.visibility_range_begin, "distance transition")
			else:
				surfaces += part.mesh.get_surface_count()
		_check(distance > 0 and distance * 3 < surfaces, "lower draw surface count")
		print("ASTER MODEL ", Models.KEYS[i], " surfaces=", surfaces, " distant=", distance)
		a.free()
		b.free()
