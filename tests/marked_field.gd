extends SceneTree
# --script tests/marked_field.gd -- --automated --capture-dir DIR [--wide]
# Also runs on a private clone of a release export through swarm_perf.release_run().
const Book = preload("res://scripts/codex.gd")
var folder: String
var failed := 0
var player: AsterPlayer
var game: Node

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		printerr("FAIL ",label)

func _key(code: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _wait(3)

func _wait(count: int) -> void:
	for i in count:
		await physics_frame

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size and image.save_jpg(folder.path_join(label+".jpg"),.97) == OK,label)

func _reload(prefix: String) -> void:
	player.magazine -= 9
	player.reload_rifle()
	_check(player.reload_left > 0., "reload started")
	var mark := player._rifle_visual.get_node("carbine") as MeshInstance3D
	_check(mark.has_node("Mark") and not mark.find_child("FactoryMark", true, false), "integral rifle stamp")
	_check(mark != null and mark.layers == AsterModels.VIEWMODEL_LAYER,"carbine marking layer")
	for percent in [26,44,57,72]:
		while player.reload_left > (1.-.01*percent)*player._reload_duration:
			await physics_frame
		_check(mark.is_visible_in_tree() and player.reload_left > 0.,"reload in progress")
		await _shot("%s-%02d" % [prefix,percent])
	while player.reload_left > 0.:
		await physics_frame

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--capture-dir" not in args or DisplayServer.get_name() == "headless":
		quit(2)
		return
	folder = args[args.find("--capture-dir")+1]
	DirAccess.make_dir_recursive_absolute(folder)
	AsterSettings.config_path = folder.path_join("mark-field.cfg")
	root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	change_scene_to_file("res://scenes/loading.tscn")
	await scene_changed
	await scene_changed
	await _wait(6)
	current_scene._codex_button.pressed.emit()
	await _wait(6)
	var book := current_scene.get_child(-1) as Book
	book.select_group(3)
	for i in 7:
		book.select_entry(i)
		await _wait(3)
		_check(not book._product_index.text.is_empty() and book._viewer._specimen != null,"equipment %d" % i)
		if i == 1:
			await _shot("hmg-book")
	book.select_group(1)
	for i in 9:
		book.select_entry(i)
		await _wait(2)
		var item := book._viewer._specimen
		var key: String = book._catalog.groups[1][i].key
		if key in ["rifle", "sniper", "lmg", "shotgun", "launcher"]:
			_check(item.find_child("Mark",true,false) != null and not item.find_child("FactoryMark",true,false), "integral stamp " + key)
		else:
			_check(item.find_child("FactoryMark",true,false) != null,"weapon %d" % i)
	await _key(KEY_ESCAPE)
	_check(current_scene._home.visible, "return from book")
	current_scene._start.pressed.emit()
	await scene_changed
	await scene_changed
	game = current_scene
	game.assault.set_physics_process(false)
	player = game.player
	await _wait(10)
	game.daylight.set_clock(72.,true)
	player.global_position = Vector3(31.3,16.207,5.96)
	player.rotation.y = PI
	player.eye.rotation.x = -.105
	await _wait(16)
	await _reload("reload")
	await _key(KEY_F2)
	_check(player.view.third,"follow")
	await _key(KEY_F3)
	_check(player.view.orbiting and not game.hud._visor.visible,"F3")
	await _shot("suit")
	await _key(KEY_F1)
	_check(player.eye.current,"first")
	game.set_test_funds()
	await _key(KEY_F6)
	_check(game.combat_points == 500000,"F6 funds")
	await _wait(155)
	await _reload("upgraded")
	await _key(KEY_F3)
	await _shot("suit-full")
	await _key(KEY_F1)
	player.global_position = Vector3(2.44,7.116,-9.573)
	player.rotation.y = PI/2.
	player.eye.rotation.x = -.098
	await _wait(14)
	await _shot("rack")
	_check(player.interaction.usable == game.weapon_rack,"issue access")
	game.set_tuning(true,AsterTuningPanel.Page.RACK)
	await _wait(5)
	await _shot("issue")
	_check(game.purchase_weapon(1),"issue sniper")
	await _wait(6)
	game.set_tuning(true,AsterTuningPanel.Page.RACK)
	_check(game.purchase_weapon(0),"return rifle")
	await _wait(8)
	game.daylight.set_clock(388., true)
	await _key(KEY_L)
	await _wait(12)
	_check(game.daylight.dark and player.flashlight.visible, "flashlight in deep night")
	await _shot("lamp")
	var gun := player.emplacements[0]
	_check(gun.find_child("FactoryMark", true, false) != null, "HMG plate in match")
	player.global_position = gun.to_global(Vector3(0,.014,1.65))
	player.rotation.y = PI
	player.eye.rotation.x = -.18
	game.daylight.set_clock(72.,true)
	await _wait(15)
	_check(gun.board(),"mount HMG")
	await _wait(8)
	await _shot("mounted")
	gun.leave()
	await _wait(5)
	game.tuning_open = true
	game.terminal_page = AsterTuningPanel.Page.MAP
	_check(preload("res://tests/perimeter_fixture.gd").populate(game), "place minefield")
	game.set_tuning(false)
	var mines: Array = game.support.active.values()
	_check(mines.size() == game.support.sites.size() and mines.size() >= 3, "perimeter installed")
	if mines.size() < 3:
		return
	for charge in mines:
		_check(charge.mesh==mines[0].mesh and charge.mesh.has_meta(&"product_key"), "one stamped mesh")
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.make_current()
	game.hud.hide()
	var mine := mines[2] as Node3D
	var center := mine.global_position
	camera.global_position = center + Vector3(.35,.76,.76)
	camera.look_at(center)
	await _wait(4)
	await _shot("mine")
	camera.global_position = Vector3(3.2,9.,48.)
	camera.look_at(Vector3(0,0,40))
	await _wait(4)
	await _shot("field")
	player.eye.make_current()
	camera.queue_free()
	game.hud.show()
	game.set_paused(true)
	game.hud._main_menu.pressed.emit()
	game.hud._confirm.confirmed.emit()
	await scene_changed
	await _wait(12)
	_check(current_scene._home.visible, "returned to menu")
	print("ASTER MARK FIELD menu match equipment cameras guns mines return failures=",failed)
	quit(int(failed>0))
