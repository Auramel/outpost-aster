extends SceneTree
# --fixed-fps 60 --script tests/product_displays.gd -- --automated [--capture-dir DIR] [--wide]

const Page := AsterTuningPanel.Page
const Base := AsterTuningPanel.BaseTab
const Status := AsterCommandPanel.Status
var game: Node
var player: AsterPlayer
var folder := ""
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args:
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-displays-%d.cfg" % OS.get_process_id())
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file") + 1]
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		folder = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(folder)
		RenderingServer.render_loop_enabled = false
	root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72., true)
	game.set_test_funds()
	await _wait()
	await _hmg()
	await _shops()
	await _map()
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER PRODUCT DISPLAYS ", root.content_scale_size, " checks=", checks, " failures=", failures)
	quit(int(failures > 0))

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1

func _wait() -> void:
	for i in 6:
		await physics_frame

func _capture(id: String, panel: Control, expected: String) -> void:
	await _wait()
	if panel == game.hud:
		# Saving the previous frame can batch several physics ticks before
		# the next _process. Allow two real 60 ms HUD refreshes to elapse.
		await create_timer(.13).timeout
		var hud: AsterHUD = game.hud
		var hint := hud._hint_box.get_global_rect()
		_check(hud._hint_box.is_visible_in_tree() and hud.get_global_rect().encloses(hint)
			and absf(hint.get_center().x - hud.size.x * .5) <= 1. and hint.size.x <= hud.size.x * .42 + 2.
			and not hint.intersects(hud._vitals_panel.get_global_rect()) and not hint.intersects(hud._ammo_panel.get_global_rect()), "context fits " + id)
		if player.mounted:
			var bounds := hud._ammo_panel.get_global_rect()
			for label in [hud._weapon, hud._rifle, hud._reserve, hud._pouches]:
				_check(label.is_visible_in_tree() and bounds.encloses(label.get_global_rect()),id + " fits " + label.text)
			_check(hud._reload_bar.is_visible_in_tree() == (id == "reload"), "belt progress " + id)
	var found := false
	for label: Label in panel.find_children("*", "Label", true, false):
		if not label.is_visible_in_tree() or label.text.is_empty():
			continue
		if expected in label.text:
			found = true
		if label.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS:
			var width := label.get_theme_font(&"font").get_string_size(label.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size(&"font_size")).x
			_check(width <= label.size.x + 1., "truncated %s in %s" % [label.text,id])
	_check(found, id + " shows " + expected)
	if folder.is_empty():
		return
	for frame in 3:
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size and image.save_jpg(folder.path_join(id + ".jpg"), .96) == OK, "native " + id)

func _stand(point: Vector3, target: Vector3) -> void:
	player.global_position = point
	player.velocity = Vector3.ZERO
	var direction := player.eye.global_position.direction_to(target)
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(direction.y)
	player.interaction.refresh()

func _hmg() -> void:
	var gun := player.emplacements[0]
	_stand(gun.to_global(Vector3(0, .03, 1.65)), gun.to_global(Vector3(0, 1.05, .28)))
	await _capture("post", game.hud, "КП-12 «Заслон» ×3")
	player.interaction.refresh()
	player.interaction.start()
	player.interaction.tick(game.balance.terminal_access_time + .05)
	_check(player.mounted == gun, "manned mount")
	if not player.mounted:
		return
	await _capture("loaded", game.hud, "КП-12 ЗАСЛОН")
	_check(game.hud._rifle.text == "1000" and game.hud._reserve.text == AsterUI.count(10000), "belt and local reserve")
	_check(gun.trigger(true), "first shot with the issued belt")
	gun.trigger(false)
	_check(gun.load_from_stock() == 1 and gun.reserve == 9999, "one round from reserve")
	await _capture("reload", game.hud, "ПЕРЕЗАРЯДКА")
	# Let the belt finish in the normal game loop.
	for step in range(ceil(Engine.physics_ticks_per_second * preload("res://scripts/operator_config.gd").HMG_RELOAD)):
		if gun.reload_left <= 0.:
			break
		await physics_frame
	_check(gun.reload_left <= 0. and gun.rounds == 1000 and gun.reserve == 9999, "belt change complete")
	await _capture("optic", game.hud, "КП-12 ЗАСЛОН")
	_check(game.hud._rifle.text == "1000" and game.hud._reserve.text == AsterUI.count(9999), "reloaded belt and reserve")
	_check(game.hud._weapon.text.ends_with("×3"), "HUD restores 3x magnification after reload")
	gun.leave()

func _open(page: int) -> void:
	game.set_tuning(false)
	var node: Node3D = game.command_lift.room.table if page == Page.MAP else game.terminals[page]
	if page == Page.MAP:
		_stand(node.global_position + Vector3(0, -.92, -1.76), node.global_position)
	else:
		var at := node.global_position + node.global_basis.z * 1.85
		at.y = AsterCommandLift.FLOOR_Y + .06
		_stand(at, node.to_global(Vector3(0, 1.05, .32)))
	game.set_tuning(true, page)
	_check(game.tuning_open and game.terminal_page == page, "access %d" % page)

func _shops() -> void:
	_open(Page.ARMORY)
	var terminal: AsterTuningPanel = game.hud._tuning
	terminal.select_armory(5)
	await _capture("sniper", terminal, "СВ-12 «Копьё»")
	terminal.select_armory(6)
	await _capture("equipment", terminal, "РМ-4 «Лекарь»")
	_open(Page.BASE)
	terminal.select_base(Base.DRONES)
	for kind in 3:
		terminal.select_drone(kind)
		await _capture(["courier", "engineer", "carrier"][kind], terminal, ["ТЗ-02 «Шмель»", "ИР-01 «Кузнец»", "ОТ-04 «Бурлак»"][kind])
	game.set_tuning(false)
	game.set_test_base()
	_open(Page.COMMANDER)
	var panel: AsterCommandPanel = game.hud._command_panel
	panel.select_status(Status.RELOAD)
	await _capture("drones", panel, "Курьер-10")
	panel.select_status(Status.TECHNICAL)
	await _capture("ksm", panel, "КСМ-06")
	panel.select_status(Status.ORBITAL)
	await _capture("orbital", panel, "ОТ-04 «Бурлак»")
	panel.select_tab(AsterCommandPanel.Tab.STOCK)
	panel._stock.select_ammo(AsterSupply.Ammo.SNIPER)
	await _capture("supply", panel, "СВ-12 «Копьё»")

func _map() -> void:
	_open(Page.MAP)
	var panel: AsterCommandPanel = game.hud._command_panel
	panel._switch_support(1)
	await _capture("support", panel, "МП-10 «Капкан»")
	_check("МП-10" in panel._mines.details.text and panel._mines.action.text == "Заминировать периметр" and "48" in panel._salvo.details.text, "mine count and salvo inventory")
	panel._switch_support(2)
	await _capture("scout", panel, "БР-03 «Сыч»")
