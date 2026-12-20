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
		_check(not view._model.has_node("WeaponModules"), key + " remains stock")
		for part in Modules._meshes:
			_check(not String(part).begins_with(String(key) + "_"), key + " has no cached modules")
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
	for rank in range(AsterTuning.MAX_LEVEL + 1):
		var ranks := []
		for path in tuning.path_count():
			if rank != 0 and tuning.level_cap(path) > 0:
				_check(tuning.queue_upgrade(path), key + " queue")
				tuning.advance_upgrades(.001)
				_check(_count(view._model, key) == count, key + " not yet installed")
				tuning.advance_upgrades(tuning.upgrade_time(path))
				count += 1
				var label := "%s_%s_R%d" % [key, Modules.BRANCHES[path], rank]
				var part := view._model.find_child(label, true, false) as MeshInstance3D
				_check(part and part.mesh and part.visible, label)
				if part:
					_check(part.layers == AsterModels.VIEWMODEL_LAYER and part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, label + " layer")
					var moving := path == AsterRifleTuning.Path.MAGAZINE and key in [&"sniper", &"lmg"]
					_check(part.get_parent() == view._magazine if moving else part.get_parent().name == &"Body", label + " mounting")
			ranks.append(tuning.upgrade_level(path))
		_check(_count(view._model, key) == count, key + " cumulative ranks")
		if rank in [0, 1, 5]:
			await _capture("%s-hip-%d" % [key,rank])
			booth.show()
			booth.exhibit(1, key, ranks)
			_check(_count(booth._specimen, key) == count, key + " in codex")
			await _capture("%s-preview-%d" % [key,rank], true)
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
	var empty := Catalog.new(BALANCE, kind)
	view.equip(key, empty)
	_check(_count(view._model, key) == 0, key + " stock after rebind")
	view.equip(key, tuning)
	_check(_count(view._model, key) == count, key + " no duplicates on re-equip")
	_check(not empty.apply_upgrade(AsterRifleTuning.Path.DAMAGE) and not empty.queue_upgrade(AsterRifleTuning.Path.RATE), key + " fixed stats")
	empty.apply_upgrade(AsterRifleTuning.Path.PENETRATION)
	_check(_count(view._model, key) == count, key + " old signals disconnected")
	view.equip(key)
	_check(_count(view._model, key) == 0, key + " reset")
