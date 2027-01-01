extends "res://tests/ads_recoil.gd"
# --fixed-fps 60 --script tests/hud_aim.gd -- --automated --settings-file PATH [--capture-dir DIR]

var hud: AsterHUD


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var settings := args.find("--settings-file")
	if "--automated" not in args or settings < 0 or settings+1 >= args.size():
		quit(2)
		return
	AsterSettings.config_path = args[settings+1]
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	hud = game.hud
	player.global_position = Vector3(31.3,16.207,3.28)
	player.rotation.y = PI
	player.eye.rotation.x = .035
	await _frames(8)
	var masks := hud._masks
	_check(masks.show_behind_parent and masks.get_parent() == hud,"masks below reticle")
	for layer in [hud._thermal_view,hud._visor,hud._compact_scene,hud._optic,hud._binocular_mask]:
		_check(layer.get_parent() == masks and not layer.show_behind_parent,"single ordered mask stack")
	_check(hud._thermal_view.get_index() < hud._visor.get_index() and hud._visor.get_index() < hud._compact_scene.get_index()
		and hud._compact_scene.get_index() < hud._optic.get_index(),"thermal and visor included in M-75 image")
	for resolution: Vector2i in [Vector2i(1920,1080),Vector2i(3440,1440)]:
		root.content_scale_size = resolution
		root.size = resolution
		await _frames(6)
		for id in [Kind.RIFLE,Kind.LMG,Kind.LAUNCHER,Kind.SHOTGUN,Kind.SNIPER]:
			await _exercise_gun(id)
		await _ready_gun(Kind.RIFLE,Mode.FOLLOW)
		await _frames(4)
		_check(not hud._optic.visible and not hud._visor.visible and hud._rifle.is_visible_in_tree(),"shoulder ADS")
		Input.action_release(&"aim")
		await _frames(24)
		player.view.select(Mode.FIRST)
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("HUD AIM checks=",checks," failures=",failures)
	quit(int(failures > 0))


func _exercise_gun(id: int) -> void:
	var label := "%d-%s" % [root.content_scale_size.x,Catalog.IDS[id]]
	player.weapons.issue(id)
	player.weapons.fill_for_test()
	player.clear_aim()
	await _frames(5)
	var helmet := true
	Input.action_press(&"aim")
	for tick in 32:
		await physics_frame
		helmet = helmet and hud._visor.is_visible_in_tree()
	_check(player.aim_amount == 1. and player.eye.current,label+" ADS")
	_check(not hud._visor.visible if id == Kind.SNIPER else helmet,label+" helmet through transition")
	var optical := id in [Kind.RIFLE,Kind.LMG,Kind.SNIPER]
	var expected := hud._scope if id == Kind.SNIPER else hud._compact if id == Kind.LMG else hud._reflex
	for heat in [false,true]:
		player.thermal_enabled = heat
		await _frames(8)
		var state := label+("-ir" if heat else "-day")
		var screen := hud.get_global_rect()
		_check(hud._visor.get_global_rect() == screen and hud._thermal_view.get_global_rect() == screen,state+" mask bounds")
		_check(screen.size == Vector2(root.content_scale_size) and hud._masks.get_global_rect() == screen,state+" screen")
		_check(hud._thermal_view.visible == heat and game.film.visible != heat,state+" thermal")
		_check(hud._optic.visible == optical and hud._compact_scene.visible == (id == Kind.LMG),state+" optical mode")
		if optical:
			_check(hud._optic.material == expected and hud._optic.get_global_rect() == screen
				and is_equal_approx(expected.get_shader_parameter("zoom"),1.),state+" aligned lens")
		for panel in [hud._vitals_panel,hud._ammo_panel,hud._points,hud._health,hud._rifle,hud._reserve]:
			_check(panel.is_visible_in_tree() == (id != Kind.SNIPER) and panel.get_global_rect().has_area() and screen.encloses(panel.get_global_rect()),state+" instrument visibility")
		_check(hud._rifle.text.to_int()==player.magazine and hud._health.text.to_int()==ceili(player.hp),state+" readings current")
		if DisplayServer.get_name() != "headless":
			_pixels(state,id)
	player.thermal_enabled = false
	Input.action_release(&"aim")
	await _frames(26)
	_check(hud._vitals_panel.visible and hud._ammo_panel.visible and hud._points.visible and hud._visor.visible and not hud._optic.visible and not hud._compact_scene.visible,label+" release")


# Confirm that actual text pixels survived compositing, not just node flags.
func _pixels(label: String, id: int) -> void:
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size,label+" image bounds")
	if image.get_size() != root.content_scale_size:
		return
	if not output.is_empty():
		_check(image.save_png(output.path_join(label+".png")) == OK,label+" capture")
	for text: Label in [hud._health,hud._rifle,hud._reserve]:
		var rect := Rect2i(text.get_global_rect())
		var lit := 0
		for x in range(rect.position.x,rect.end.x):
			for y in range(rect.position.y,rect.end.y):
				var color := image.get_pixel(x,y)
				if minf(color.r,minf(color.g,color.b)) > .72:
					lit += 1
		_check(lit == 0 if id == Kind.SNIPER else lit > 12,label+" text pixels "+text.text)
	if id in [Kind.RIFLE,Kind.LMG]:
		var center := image.get_size()/2
		var red := false
		for x in range(center.x-2,center.x+3):
			for y in range(center.y-2,center.y+3):
				var color := image.get_pixel(x,y)
				red = red or (color.r>.75 and color.g<.42 and color.b<.35)
		_check(red,label+" reticle at screen centre")
