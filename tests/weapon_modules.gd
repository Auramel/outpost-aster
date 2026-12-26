extends SceneTree

# --script tests/weapon_modules.gd -- --automated [--capture-dir DIR] [--wide]
const GAME := preload("res://scenes/outpost.tscn")
const BALANCE := preload("res://scenes/balance.tres")
const Catalog := preload("res://scripts/weapon_tuning.gd")
const View := preload("res://scripts/weapon_view.gd")
const Booth := preload("res://scripts/codex_viewer.gd")
const Modules := preload("res://scripts/weapon_modules.gd")

var folder := ""
var checks := 0
var failures := 0
var camera: Camera3D
var holder := Node3D.new()
var view := View.new()
var booth := Booth.new()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1

func _capture(label: String, preview := false) -> void:
	if folder.is_empty():
		return
	for frame in 4:
		await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if preview:
		image = booth._view.get_texture().get_image()
		image.convert(Image.FORMAT_RGBA8)
		var studio := Image.create_empty(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8)
		studio.fill(Color("#202329"))
		studio.blend_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ZERO)
		image = studio
	_check(image.get_size() == root.content_scale_size, "resolution %s" % image.get_size())
	_check(image.save_jpg(folder.path_join(label + ".jpg"), .94) == OK, label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		printerr("Use --automated to isolate player input.")
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-modules-%d.cfg" % OS.get_process_id())
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		folder = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(folder)
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	var game := GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72., true)
	for frame in 8:
		await physics_frame
	var player := game.player as AsterPlayer
	_fixed_stats(player)
	_camera_loadouts(player, game)
	player.set_physics_process(false)
	player._weapon_slot.hide()
	game.hud.hide()
	camera = player.eye
	camera.add_child(holder)
	holder.add_child(view)
	booth.hide()
	booth.size = Vector2(root.content_scale_size)
	root.add_child(booth)
	for key: StringName in Modules.SUPPORTED:
		await _exercise(key)
	for id in [Catalog.Kind.KNIFE, Catalog.Kind.FRAG, Catalog.Kind.PULSE]:
		var key: StringName = Catalog.IDS[id]
		view.equip(key, Catalog.new(BALANCE, id))
		_check(_count(view._model, key) == 0, key + " remains stock")
	game.environment_audio.stop_all()
	current_scene = null
	booth.free()
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER WEAPON MODULES ", checks, " checks, ", failures, " failures")
	quit(int(failures > 0))

func _count(model: Node3D, key: StringName) -> int:
	var count := 0
	for part: MeshInstance3D in model.find_children(key + "_*_R*", "MeshInstance3D", true, false):
		count += int(part.visible)
	return count

func _exercise(key: StringName) -> void:
	var kind := Catalog.IDS.find(key)
	var tuning := Catalog.new(BALANCE, kind)
	view.equip(key, tuning)
	holder.position = view.hip
	holder.rotation = Vector3.ZERO
	camera.fov = 79.
	view.animate(.01, 0., 1.)
	var count := 0
	var ranks := []
	var expected := [0, 0, 3, 3, 3, 3, 3, 3, 0]
	if key == &"launcher":
		expected = [0, 0, 0, 0, 3, 0, 3, 3, 3]
	for path in tuning.path_count():
		_check(tuning.visual_rank(path) == expected[path], key + " factory rank " + str(path))
		ranks.append(0)
	for name in ["Body", "Muzzle", "Mark", "Grip_R", "Grip_L", "Aim"]:
		_check(view._model.has_node(name), key + " " + name)
	var ordered := view._model.find_children("*", "MeshInstance3D", true, false)
	Modules.sync(view._model, key)
	_check(view._model.find_children("*", "MeshInstance3D", true, false) == ordered, key + " idempotent factory assembly")
	for piece: MeshInstance3D in ordered:
		_check(piece.mesh != null and piece.layers == AsterModels.VIEWMODEL_LAYER and piece.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, key + " layer " + piece.name)
	if key in [&"lmg", &"sniper"]:
		_check(view._model.find_children("WindowGlass", "MeshInstance3D", true, false).size() == 1, key + " single pane")
		_check(view._model.has_node("LegL") and view._model.has_node("LegR"), key + " folded legs")
	_check(_count(view._model, key) == count, key + " no retired layers")
	await _capture(key + "-hip")
	booth.show()
	booth.exhibit(1, key, ranks)
	_check(_count(booth._specimen, key) == count, key + " codex assembly")
	await _capture(key + "-preview", true)
	booth.hide()
	if key in [&"lmg", &"shotgun", &"launcher"]:
		holder.position = view.ads
		camera.fov = 55.
		view.animate(.1, 1., 1.)
		await _capture(key + "-ads")
	if view._magazine:
		holder.position = view.hip + Vector3(-.032, .057, -.19)
		holder.rotation = Vector3(.12, .36, .52)
		camera.fov = 79.
		view.animate(.1, 0., .51)
		await _capture(key + "-reload")
		view.animate(.1, 0., 1.)
	var alternate := Catalog.new(BALANCE, kind)
	alternate.enhanced = true
	view.equip(key, alternate)
	_check(_count(view._model, key) == count, key + " ammunition does not replace hardware")
	view.equip(key, tuning)
	_check(_count(view._model, key) == count, key + " no duplicates on re-equip")
	view.equip(key)
	_check(_count(view._model, key) == count, key + " default model")

func _fixed_stats(player: AsterPlayer) -> void:
	# RATE, DAMAGE, ACCURACY, RECOIL, PENETRATION, MAGAZINE, RESERVE, RANGE, RADIUS.
	const Stock := [
		[11.5, 24., .35, .325, 7.5, 150., 750., 120.],
		[1.425, 125., .35, .325, 68., 10., 50., 242.5, 0.],
		[1.275, 145., 0., 0., 27., 1., 20., 122.5, 5.25],
		[18., 19., .34, .35, 9.5, 500., 2500., 137.5, 0.],
		[2.1, 16., .23, .325, 7., 12., 70., 44., 0.]]
	for kind in Stock.size():
		var tuning: AsterTuning = player.weapons.tunings[kind]
		_check(tuning.path_count() == Stock[kind].size(), "fixed path count " + Catalog.IDS[kind])
		for path in tuning.path_count():
			var label: String = "%s %s" % [Catalog.IDS[kind], str(path)]
			_check(tuning.level_cap(path) == 0 and tuning.upgrade_price(path) == 0 and tuning.upgrade_time(path) == 0, "no upgrades " + label)
			_check(not tuning.queue_upgrade(path) and not tuning.apply_upgrade(path) and tuning.remaining(path) == 0, "reject rank " + label)
			for rank in range(-1, AsterTuning.MAX_LEVEL + 2):
				_check(is_equal_approx(tuning.stat(path, rank), Stock[kind][path]), "fixed " + label + " at " + str(rank))

func _camera_loadouts(player: AsterPlayer, game: Node) -> void:
	const Mode := preload("res://scripts/operator_view.gd").Mode
	const Magazines := [150, 10, 1, 500, 12]
	const Reserves := [750, 50, 20, 2500, 70]
	for id in Catalog.Kind.KNIFE:
		var key: StringName = Catalog.IDS[id]
		var ammo := Catalog.caliber(id)
		var before: int = game.warehouse.stock(ammo)
		if id != Catalog.Kind.RIFLE:
			player.weapons.issue(id)
			_check(game.warehouse.stock(ammo) == before - Magazines[id] - Reserves[id], key + " exact warehouse debit")
		_check(player.magazine == Magazines[id] and player.reserve == Reserves[id], key + " magazine and reserve")
		var gun := player._rifle_visual if id == Catalog.Kind.RIFLE else player.weapon_view._model
		var body := gun.get_node("carbine" if id == Catalog.Kind.RIFLE else "Body") as MeshInstance3D
		_check(Modules._finish != null and body.mesh.surface_get_material(0) == Modules._finish, key + " shared PBR maps")
		for mode in [Mode.FOLLOW, Mode.FREE, Mode.FIRST]:
			player.view.select(mode)
			_check(player.view.third == (mode != Mode.FIRST) and gun.is_visible_in_tree(), key + " camera " + str(mode))
			if id == Catalog.Kind.RIFLE:
				_check(player._carbine._glass.is_visible_in_tree() and player.has_window(), "A-02 optic " + str(mode))
			else:
				_check(_count(gun, key) == 0 and gun.has_node("Mark"), key + " same modules " + str(mode))
	var remaining: int = game.warehouse.stock(Catalog.caliber(Catalog.Kind.RIFLE))
	player.weapons.issue(Catalog.Kind.RIFLE)
	_check(game.warehouse.stock(Catalog.caliber(Catalog.Kind.RIFLE)) == remaining, "stowed rifle keeps its balance")
