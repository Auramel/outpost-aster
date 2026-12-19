extends SceneTree

# --script tests/weapon_view.gd -- --automated [--capture-dir DIR] [--wide]
# Use the live game camera and lighting, but drive animation time explicitly.
const GAME := preload("res://scenes/outpost.tscn")
const WeaponView := preload("res://scripts/weapon_view.gd")
const ITEMS := [&"sniper", &"launcher", &"lmg", &"shotgun", &"knife", &"frag", &"pulse"]

var folder := ""
var checks := 0
var failures := 0
var camera: Camera3D
var holder := Node3D.new()
var view := WeaponView.new()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1

func _capture(label: String) -> void:
	if folder.is_empty():
		return
	for frame in 4:
		await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size, "resolution %s" % image.get_size())
	_check(image.save_jpg(folder.path_join(label + ".jpg"), .94) == OK, label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		printerr("Use --automated to isolate player input.")
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-art-%d.cfg" % OS.get_process_id())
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
	for key: StringName in ITEMS:
		await _exercise(key)
	view.equip(&"")
	_check(not view.visible and not view._flash.visible, "stowed")
	game.environment_audio.stop_all()
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER WEAPON VIEW ", checks, " checks, ", failures, " failures")
	quit(int(failures > 0))

func _exercise(key: StringName) -> void:
	view.equip(key)
	holder.position = view.hip
	holder.rotation = Vector3.ZERO
	camera.fov = 79.0
	view.animate(.02, 0., 1.)
	_check(view._model.is_visible_in_tree() and view._grip.visible, key + " held")
	_check(not view._flash.visible, key + " initial flash")
	_check(view.tip.is_finite() and view.tip.z < 0, key + " weapon tip")
	for piece: MeshInstance3D in view.find_children("*", "MeshInstance3D", true, false):
		if piece.is_visible_in_tree():
			_check(piece.layers == AsterModels.VIEWMODEL_LAYER and piece.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, key + " layer")
	await _capture(key)
	if key in [&"frag", &"pulse", &"knife"]:
		view.fire(true)
		view.animate(.155, 0., 1.)
		_check(not view._flash.visible and view._model.visible, key + " windup")
		await _capture(key + "-action")
		view.animate(.031, 0., 1.)
		_check(view._model.visible == (key == &"knife"), key + " release")
		view.animate(.4, 0., 1.)
		view.equip(key)
		_check(view._model.visible and view.transform.is_equal_approx(Transform3D.IDENTITY), key + " re-equip")
		return
	if key == &"launcher":
		_check(not view._round.visible, "launcher display round hidden")
	view.fire(true)
	view.animate(.015, 0., 1.)
	_check(view._flash.visible, key + " muzzle flash")
	await _capture(key + "-fire")
	view.animate(.235, 0., 1.)
	_check(not view._flash.visible, key + " flash decay")
	if key == &"shotgun":
		_check(view._pump.position.x > .05, "pump travelled")
		await _capture(key + "-pump")
	if key == &"sniper":
		_check(view._bolt.position.x > .03, "bolt travelled")
	holder.position = view.hip + Vector3(-.032, .057, -.19)
	holder.rotation = Vector3(.12, .36, .52)
	view.animate(1., 0., .51)
	if view._magazine:
		_check(view._magazine.position.y < -.12, key + " removed magazine")
	if key == &"launcher":
		_check(view._round.visible, "reload round")
	await _capture(key + "-reload")
	holder.position = view.ads
	holder.rotation = Vector3.ZERO
	camera.fov = 55.
	view.animate(.1, 1., 1.)
	if view._magazine:
		_check(view._magazine.transform.is_equal_approx(Transform3D.IDENTITY), key + " seated")
	if key != &"sniper":
		await _capture(key + "-ads")
	view.fire(false)
	_check(not view._flash.visible, key + " flash disabled")
