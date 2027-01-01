extends SceneTree
# --script tests/marked_battery.gd -- --automated [--capture-dir DIR] [--wide]
# Use --pair to frame just the first two mounted Т-3 for a marking pass.
const Marks := preload("res://scripts/factory_marks.gd")
const Config := preload("res://scripts/operator_config.gd")
const Book := preload("res://scripts/codex.gd")
const KEYS := ["thresher", "stinger", "dragonfly", "bulba", "dreadnought", "hmg"]

var game: Node
var player: AsterPlayer
var captures := ""
var checks := 0
var failures := 0
var serials := {}
var samples := {}
var killer: Node3D

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		printerr("Use --automated with a separate test profile.")
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-battery-%d.cfg" % OS.get_process_id())
	if args.has("--settings-file"):
		AsterSettings.config_path = args[args.find("--settings-file") + 1]
	if args.has("--capture-dir") and DisplayServer.get_name() != "headless":
		captures = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(captures)
		root.content_scale_size = Vector2i(3440, 1440) if "--wide" in args else Vector2i(1920, 1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	game.assault.bug_defeated.connect(_record_kill)
	game.assault.set_physics_process(false)
	game.set_physics_process(false)
	game.daylight.set_clock(72., true)
	await _frames(5)
	if not args.has("--pair"):
		_manifest(34)
		await _codex()
		await _emplacements()
		await _breach()
	await _build()
	for i in [3, 4]:
		var station := game.get_node("DRAGONFLY_%02d" % i) as AsterTurretSite
		await _inspect(station.turret, "dragonfly-%02d" % i, Vector3(.26 if i == 3 else -.25, .17, 1.))
	if not args.has("--pair"):
		_manifest(34)
		for family: String in KEYS.slice(0, 5):
			if family == "dragonfly":
				continue
			var station := game.get_node(family.to_upper() + "_01") as AsterTurretSite
			var gun: Node3D = station.dreadnought if station.dreadnought else station.turret
			await _inspect(gun, family, Vector3(.1, -.4, 1.) if family == "bulba" else Vector3(.18, .16, 1.))
		await _press(KEY_F2)
		await _press(KEY_F3)
		await _press(KEY_F1)
		await _codex()
		_manifest(34)
		_restore()
		await _build()
		_manifest(34)
		await _support_credit()
	print("ASTER MARKED BATTERY checks=%d failures=%d" % [checks, failures])
	current_scene = null
	game.free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	quit(int(failures != 0))

func _check(passed: bool, label: String) -> void:
	checks += 1
	if not passed:
		printerr("FAIL ", label)
		failures += 1

func _frames(count: int) -> void:
	for tick in count:
		await physics_frame

func _press(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _frames(2)

func _capture(label: String) -> void:
	if captures.is_empty():
		return
	for tick in 6:
		await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.get_size() == root.content_scale_size, "resolution " + label)
	_check(frame.save_png(captures.path_join(label + ".png")) == OK, "capture " + label)

func _angle(label: String, from: Vector3, to: Vector3) -> void:
	if captures.is_empty():
		return
	var current := root.get_camera_3d()
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.cull_mask = player.view.chase.cull_mask
	camera.fov = 42.
	camera.near = .025
	camera.global_position = from
	camera.look_at(to)
	camera.make_current()
	game.hud.hide()
	await _capture(label)
	game.hud.show()
	current.make_current()
	camera.free()

func _inspect(gun: Node3D, label: String, offset: Vector3) -> void:
	var plate := gun.find_child("FactoryMark", true, false) as MeshInstance3D
	_check(plate != null and plate.is_visible_in_tree(), "mounted " + label)
	if plate == null:
		return
	print(label, " ", plate.get_meta("serial"), " at ", plate.global_position)
	var span := plate.get_aabb().size.x * plate.global_basis.x.length()
	var eye := plate.global_position + plate.global_basis.orthonormalized() * offset * span * 2.15
	if captures.is_empty():
		return
	# The gunner's standard flashlight at inspection distance, independent
	# from the lens. One slight grazing angle for the brushed backing.
	var beam := player.flashlight.duplicate() as SpotLight3D
	game.add_child(beam)
	beam.global_position = plate.global_position + plate.global_basis.orthonormalized() * Vector3(signf(offset.x) * 2.15, -.16, 3.64)
	beam.look_at(plate.global_position)
	beam.show()
	await _angle(label, eye, plate.global_position)
	beam.free()

func _build() -> void:
	var before := 12347
	var weapon := player.weapons.primary
	game.combat_points = before
	await _press(KEY_F6)
	_check(game.combat_points == before, "F6 preserves funds")
	_check(player.weapons.primary == weapon, "F6 preserves weapon")
	_check(game.turrets.size() == 28 and game.dreadnoughts.size() == 2, "all gun sites")
	_check(not game.recon.active and game.support.active.is_empty() and game.support.pending.is_empty(), "orders remain idle")

func _manifest(total: int) -> void:
	var present := {}
	var serial_meshes := {}
	var material: Material
	for gun: Node3D in game.turrets + game.dreadnoughts + game.player.emplacements:
		var key := "hmg"
		var slot := Config.HMG_SOCKETS.find(gun.position) + 1
		if gun is AsterTurret:
			key = KEYS[gun.tuning.type]
			slot = String(gun.site.name).get_slice("_", 1).to_int()
		elif gun is AsterDreadnought:
			key = "dreadnought"
			slot = String(gun.name).get_slice("_", 1).to_int()
		var id := "%s %02d" % [key, slot]
		var plates := gun.find_children("FactoryMark*", "MeshInstance3D", true, false)
		_check(plates.size() == 1, "one plate " + id)
		if plates.size() != 1:
			continue
		var plate := plates[0] as MeshInstance3D
		var number := String(plate.get_meta(&"serial"))
		_check(plate.is_visible_in_tree() and plate.get_meta(&"product_key") == key, "visible " + id)
		_check(slot > 0 and slot == plate.get_meta(&"slot"), "position " + id)
		_check(number == Marks.serial(key, slot) and number.length() == 6 and number.is_valid_int(), "number " + id)
		_check(not present.has(number) and number not in samples.values(), "unique across live and display mounts " + id)
		present[number] = id
		_check(not serial_meshes.has(plate.mesh), "different glyph geometry " + id)
		serial_meshes[plate.mesh] = true
		_check(_digit_row(plate.mesh) == number, "serial UVs " + id)
		if not material:
			material = plate.get_active_material(0)
		_check(material and plate.get_active_material(0) == material, "shared atlas material " + id)
		_check(serials.get(id, number) == number, "serial persists " + id)
		serials[id] = number
	_check(present.size() == total, "installed serials %d/%d" % [present.size(), total])
	print("Installed ", present)

# Read the six digit strips independently of node metadata. Adjacent serials
# must address different atlas cells without altering the shared material.
func _digit_row(mesh: Mesh) -> String:
	var arrays := mesh.surface_get_arrays(0)
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var row := ""
	for column in 6:
		for i in vertices.size():
			var pixel := uvs[i] * 2048.
			if absf(pixel.y - 1630.) > 1.:
				continue
			var x := vertices[i].x * 480. + 240.
			var digit := (pixel.x - 27.) / 64.
			if absf(x - (160. + 30. * column)) < .1 and absf(digit - roundf(digit)) < .02:
				row += str(roundi(digit))
				break
	return row

func _codex() -> void:
	game.set_paused(true)
	game.hud._open_codex(false)
	await process_frame
	var book := game.hud._codex as Book
	for kind in KEYS.size():
		var key: String = KEYS[kind]
		book.select_group(Book.Group.EQUIPMENT if key == "hmg" else Book.Group.TURRETS)
		book.select_entry(1 if key == "hmg" else kind)
		if key == "hmg":
			var labels := book._stats_body.find_children("*", "Label", true, false).map(func(l: Label): return l.text)
			_check("Коллиматор" in labels and "×3" in labels, "3x collimator in equipment card")
		var holder := book._viewer._specimen
		var plate := holder.find_child("FactoryMark", true, false) as MeshInstance3D
		_check(plate != null and plate.get_meta(&"product_key") == key, "correct codex equipment " + key)
		if plate:
			var number := String(plate.get_meta(&"serial"))
			_check(plate.get_meta(&"slot") == 0 and number == Marks.serial(key, 0), "demonstrator " + key)
			_check(samples.get(key, number) == number, "same demonstrator on reopen " + key)
			samples[key] = number
	book.close()
	await process_frame
	game.set_paused(false)
	await _frames(3)

func _restore() -> void:
	for turret: AsterTurret in game.turrets:
		var plate := turret.find_child("FactoryMark", true, false) as MeshInstance3D
		if not plate:
			continue
		var number := String(plate.get_meta(&"serial"))
		turret.damage(turret.max_hp, INF)
		_check(turret.rebuilding and not plate.is_visible_in_tree(), "wreck hides " + number)
		turret.repair(turret.max_hp)
		_check(plate.is_visible_in_tree() and number == plate.get_meta(&"serial"), "repaired " + number)

func _breach() -> void:
	var site := game.get_node("THRESHER_09") as AsterTurretSite
	var gun := site.turret
	var plate := gun.find_child("FactoryMark", true, false) as MeshInstance3D
	_check(plate != null and plate.is_visible_in_tree(), "installed before breach")
	site.wall.damage(site.wall.max_hp, INF)
	player.global_position = site.wall.to_global(Vector3(0, .1, AsterStructure.WALL_CENTER))
	player.set_physics_process(false)
	await _press(KEY_F6)
	_check(not site.wall.blocking and site.turret == gun and gun.rebuilding
		and is_instance_valid(plate) and not plate.is_visible_in_tree(), "occupied breach has no floating plate")
	player.global_position = game.SPAWN
	player.set_physics_process(true)
	game.set_physics_process(true)
	await _frames(4)
	game.set_physics_process(false)
	_check(site.wall.blocking and site.turret == gun and not gun.rebuilding
		and is_instance_valid(plate) and plate.is_visible_in_tree(), "foundation completes once after actor leaves")

func _emplacements() -> void:
	for existing: AsterTurret in game.turrets:
		existing.fill_for_test()
	_check(player.emplacements.size() == 4, "four sockets")
	for i in player.emplacements.size():
		var gun := player.emplacements[i]
		var label := "hmg-%02d" % (i + 1)
		player.clear_aim()
		player.global_position = gun.to_global(Vector3(0, .014, 1.65))
		player.rotation.y = PI
		player.eye.rotation.x = 0.
		player.velocity = Vector3.ZERO
		await _frames(5)
		player.interaction.refresh()
		_check(gun.supported and player.interaction.usable == gun, "reachable " + label)
		var magazine := player.magazine
		var reserve := player.reserve
		var plate := gun.find_child("FactoryMark", true, false) as MeshInstance3D
		if not plate:
			continue
		var fixed := plate.transform
		if i == 2:
			player._weapon_slot.hide()
			await _angle("hmg-mounted", gun.to_global(Vector3(1.9, 1.56, 1.35)), gun.to_global(Vector3(0, .82, -.19)))
			player._weapon_slot.show()
			await _inspect(gun, "hmg-plate", Vector3(-.25, .16, 1.))
			await _capture("hmg-approach")
		player.interaction.start()
		player.interaction.tick(game.balance.terminal_access_time + .05)
		_check(gun.occupied and player.mounted == gun and gun.camera.current, "board " + label)
		if not gun.occupied:
			continue
		var magnification := tan(deg_to_rad(game.balance.hip_fov * .5)) / tan(deg_to_rad(gun.camera.fov * .5))
		_check(is_equal_approx(magnification, 3.), "3x collimator " + label)
		var stock: int = game.warehouse.stock(gun.AMMO)
		_check(gun.rounds == 1000 and gun.reserve == 10000 and gun.belt.visible, "issued belt and reserve " + label)
		gun.rounds = 0
		var loaded: int = gun.load_from_stock()
		_check(loaded == Config.HMG_CAPACITY and not gun.trigger(true), "manual loading " + label)
		gun._physics_process(Config.HMG_RELOAD * .5)
		_check(plate.transform == fixed and plate.get_parent() == gun.gun, "plate independent of box " + label)
		gun._physics_process(Config.HMG_RELOAD * .5)
		_check(gun.rounds + gun.reserve == 10000 and game.warehouse.stock(gun.AMMO) == stock, "local reserve " + label)
		gun.look(Vector2(0, 130), player.sensitivity)
		if i == 2:
			await _capture("hmg-sight")
		var fired: bool = gun.trigger(true)
		_check(fired and gun.rounds == loaded - 1, "shot " + label)
		if fired:
			var bullet: AsterBallistics.Round = game.ballistics._rounds.back()
			_check(bullet.source == player and bullet.operator_id == &"hmg", "operator credit " + label)
			await _target(bullet.point_at(.032) - Vector3.UP * .54)
			game.ballistics.tick(.1)
			_check(killer == player, "emplacement kill credited to operator " + label)
		gun.trigger(false)
		gun.reserve = 3333
		for tick in 600:
			game.ammo_fleet.tick(.1)
			if gun.delivery_drone != null:
				break
		var courier: AsterAmmoDrone = gun.delivery_drone
		_check(courier != null, "dispatched " + label)
		if courier:
			var count := courier.flights_completed
			var title := courier.title
			for tick in 600:
				game.ammo_fleet.tick(.1)
				if courier.flights_completed > count:
					break
			_check(courier.flights_completed == count + 1 and title == courier.title, "same courier delivered " + label)
			if i==0:
				var adjacent := player.emplacements[1]
				_check(adjacent.standing_spot(Vector3(0,0,1.27)).is_finite(),"adjacent operator clear of delivery")
			_check(gun.reload_left == 0. and gun.rounds == loaded - 1, "delivery preserves mounted belt " + label)
			_check(gun.reserve > 3333 and game.warehouse.stock(gun.AMMO) + gun.reserve == stock + 3333, "finite handoff " + label)
		for direction: float in [-1., 1.]:
			gun.look(Vector2(2700. * direction, -2600.), player.sensitivity)
			_check(plate.transform == fixed and plate.is_visible_in_tree(), "aim retains plate " + label)
		gun.leave()
		_check(not gun.occupied and player.eye.current and player.magazine == magazine and player.reserve == reserve,
			"exit preserves personal ammunition " + label)

func _record_kill(_point: Vector3, _kind: AsterBug.Kind, source: Node3D) -> void:
	killer = source

func _target(at: Vector3) -> void:
	killer = null
	var bug: AsterBug = game.assault.spawn_enemy(at)
	bug.set_physics_process(false)
	bug.global_position = at
	bug.hp = 1.
	await _frames(3)

func _support_credit() -> void:
	# Leave the assault disabled. Step only the ordering and ballistic paths,
	# so an autonomous gun cannot take the intended test target's last hit.
	var panel: AsterCommandPanel = game.hud._command_panel
	game.set_test_funds()
	var at := Vector2(0, 40)
	for mines in [false, true]:
		game.tuning_open = true
		game.terminal_page = AsterTuningPanel.Page.MAP
		panel.show_menu()
		panel._switch_support(1)
		if mines:
			_check(preload("res://tests/perimeter_fixture.gd").populate(game), "perimeter from the map")
			if not game.support.mine_count():
				return
			var charge: MeshInstance3D = game.support.active.values().front()
			await _target(charge.global_position)
			for tick in 8:
				game.support.tick(1. / 60.)
			_check(killer == game.support and game.support.mine_count() == game.support.sites.size() - 1, "mine attributed to defense")
			await _frames(2)
			_check(not is_instance_valid(charge), "consumed mine removed with markings")
		else:
			_check(game.support.order_salvo(at), "command salvo")
			if game.support._queue.is_empty():
				return
			var gun: AsterTurret = game.support._queue.front()
			for tick in 180:
				game.support.guide(gun, 1. / 60.)
				if game.support.launched:
					break
			_check(game.support.launched == 1, "one ordered rocket launched")
			if not game.support.launched:
				return
			var rocket: AsterBallistics.Round = game.ballistics._rounds.back()
			var end := rocket.point_at(rocket.duration)
			await _target(end - Vector3.UP * .1)
			game.ballistics.tick(rocket.duration + .05)
			_check(killer == gun, "ordered rocket attributed to firing T-4")
