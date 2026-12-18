extends SceneTree

const OUTPOST := preload("res://scenes/outpost.tscn")
const MENU := preload("res://scenes/main_menu.tscn")
const Page = AsterTuningPanel.Page
const Base = AsterTuningPanel.BaseTab
const Drone = AsterTuningPanel.DroneTab
const Operations = AsterCommandPanel.Tab
const SettingsTitles := ["grafika", "zvuk", "upravlenie", "obshee"]
const BaseTitles := ["stroitelstvo", "ekonomika", "drony-zaryazhayushchie", "ukrepleniya", "sklad"]
const StatusTitles := ["ukrepleniya", "tureli", "zaryazhayushchie", "tehnicheskie", "orbitalnyi"]

var game: Node
var hud: AsterHUD
var directory: String
var failed := false

func _initialize() -> void:
	call_deferred(&"_record")

func _record() -> void:
	var args := OS.get_cmdline_user_args()
	var output := args.find("--capture-dir")
	if output < 0 or output >= args.size() - 1 or DisplayServer.get_name() == "headless":
		quit(2)
		return
	directory = args[output + 1]
	DirAccess.make_dir_recursive_absolute(directory)
	AsterSettings.config_path = directory.path_join("isolated-settings.cfg")
	var widescreen := "--ultrawide" in args
	var resolution := Vector2i(3440, 1440) if widescreen else Vector2i(1920, 1080)
	var display := AsterDisplay.Mode.FULLSCREEN if widescreen else AsterDisplay.Mode.WINDOWED
	if not widescreen:
		await create_timer(1.0).timeout
	await AsterDisplay.apply(root, display, resolution)
	await create_timer(.4).timeout
	print("ASTER WINDOW mode=", root.mode, " size=", root.size)
	var menu := MENU.instantiate()
	root.add_child(menu)
	current_scene = menu
	menu._options.pressed.emit()
	for index in range(SettingsTitles.size()):
		menu._settings.select_tab(index)
		await _capture("01-nastroiki-" + SettingsTitles[index])
	root.remove_child(menu)
	menu.queue_free()
	game = OUTPOST.instantiate()
	root.add_child(game)
	current_scene = game
	hud = game.hud
	game.player.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.set_test_funds()
	game.daylight.set_clock(AsterDaylight.LIGHT_NIGHT_LENGTH * 0.5)
	for index in range(12):
		var spot := Vector3((index - 5.5) * 2.4, .10, 28.0 + index)
		var bug: AsterBug = game.assault.spawn_enemy(spot)
		bug.set_physics_process(false)
	_pose(Vector3(3.88, 6.46, 10.02), Vector3(2.0, 3.9, 26.0))
	await _capture("04-hud")
	game.set_paused(true)
	await _capture("03-pauza")
	hud._options.pressed.emit()
	await _capture("03-nastroiki-iz-pauzy")
	hud._settings.close()
	game.set_paused(false)
	_open(Page.ARMORY)
	for index in range(AsterTuningPanel.ARMORY_TABS.size()):
		hud._tuning.select_armory(index)
		await _capture("13-boevoi-%02d" % (index + 1))
	_open(Page.BASE)
	for index in range(BaseTitles.size()):
		hud._tuning.select_base(index)
		await _capture("15-baza-" + BaseTitles[index])
		if index == Base.DRONES:
			hud._tuning.select_drone(Drone.TECHNICAL)
			await _capture("15-baza-drony-tehnicheskie")
			hud._tuning.select_drone(Drone.ORBITAL)
			await _capture("15-baza-drony-orbitalnyi")
		elif index == Base.FORTIFICATIONS:
			hud._tuning._scroll.scroll_vertical = 750
			await _capture("15-baza-ukrepleniya-niz")
	hud._tuning.select_base(Base.BUILD)
	game.purchase_site(game.get_node("THRESHER_07").slot)
	game.walls[2].damage(70, INF)
	game.turrets[0].rounds = 0
	game.warehouse.take(AsterSupply.Ammo.THRESHER, 68000)
	game._order_ammo(AsterSupply.Ammo.THRESHER, 66000)
	_open(Page.MAP)
	var commander := hud._command_panel
	await _capture("18-komandir-karta")
	commander._strike.action.pressed.emit()
	commander._set_point(Vector2(15, 65))
	await _capture("18-komandir-vybor-udara")
	_open(Page.COMMANDER)
	for index in range(StatusTitles.size()):
		commander.select_status(index)
		await _capture("18-komandir-" + StatusTitles[index])
	commander.select_tab(Operations.STOCK)
	await _capture("18-komandir-sklad")
	game.set_tuning(false)
	var scene := root.get_texture().get_image().get_size()
	print("ASTER VISUAL expected=", resolution, " actual=", scene)
	quit(int(failed or scene != resolution))

func _open(page: int) -> void:
	game.set_tuning(false)
	if page == Page.MAP:
		_pose(Vector3(16.64, 16.19, 2.4), game.command_lift.room.table.global_position)
	else:
		var device: Node3D = game.terminals[page]
		var point := device.global_position
		_pose(Vector3(point.x, AsterCommandLift.FLOOR_Y + .06, point.z) + device.global_basis.z * 1.85,
			device.to_global(Vector3(0, 1.05, .32)))
	game.set_tuning(true, page)
	if not game.tuning_open:
		failed = true

func _pose(at: Vector3, target: Vector3) -> void:
	var player: AsterPlayer = game.player
	player.global_position = at
	var direction := player.eye.global_position.direction_to(target)
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(direction.y)

func _capture(name: String) -> void:
	for frame in range(5):
		await RenderingServer.frame_post_draw
	var result := root.get_texture().get_image().save_png(directory.path_join(name + ".png"))
	print("ASTER IMAGE ", name, " result=", result)
	if result != OK:
		failed = true
