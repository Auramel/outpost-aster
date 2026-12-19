extends SceneTree

# Godot --script tests/armory_live.gd -- --automated [--capture-dir DIR] [--wide]
const Page = AsterTuningPanel.Page
const Catalog = preload("res://scripts/weapon_tuning.gd")
const Kind = Catalog.Kind
const P = Catalog.P
var game: Node
var player: AsterPlayer
var captures := ""
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _wait(count: int) -> void:
	for frame in count:
		await physics_frame

func _capture(label: String) -> void:
	if captures.is_empty():
		return
	for frame in 4:
		await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size, "resolution " + label)
	_check(image.save_jpg(captures.path_join(label + ".jpg"), .94) == OK, "capture " + label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-live-%d.cfg" % OS.get_process_id())
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		captures = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(captures)
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72., true)
	await _wait(5)
	await _rack()
	await _combat()
	await _tuning()
	await _supplies()
	await _death()
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER LIVE ", checks, " checks, ", failures, " failures")
	quit(int(failures > 0))

func _press(action: StringName, frames := 1) -> void:
	Input.action_press(action)
	await _wait(frames)
	Input.action_release(action)
	await _wait(1)

func _approach() -> void:
	player.position = Vector3(2.44, 7.116, -8.6155)
	player.velocity = Vector3.ZERO
	player.rotation.y = PI*.5
	player.eye.rotation.x = -.208
	await _wait(6)

func _open() -> void:
	await _press(&"interact")
	await _wait(6)
	_check(game.tuning_open and game.terminal_page == Page.RACK and game.hud._rack.visible, "E opens rack")

func _rack() -> void:
	_check(not game.purchase_weapon(Kind.FRAG), "cannot buy remotely")
	game.set_tuning(true, Page.RACK)
	_check(not game.tuning_open, "cannot access rack from spawn")
	await _approach()
	_check(player.interaction.usable == game.weapon_rack and "Арсенал" in player.interaction.action_hint(), "rack prompt")
	await _capture("01-rack")
	await _open()
	var ui: Control = game.hud._rack
	_check(not game.purchase_weapon(Kind.SNIPER) and ui.buttons[Kind.SNIPER].disabled, "insufficient funds")
	_check(not game.purchase_weapon(-1) and not game.purchase_weapon(Kind.size()), "bad IDs")
	game.combat_points = 2100
	ui.refresh()
	_check(not game.purchase_weapon(Kind.RIFLE), "equipped")
	player.rotation.y = -PI*.5
	_check(not game.purchase_weapon(Kind.FRAG), "look away")
	player.rotation.y = PI*.5
	_check(game.combat_points == 2100, "no invalid charges")
	for id in [Kind.FRAG, Kind.PULSE]:
		for i in Catalog.GRENADE_LIMIT:
			var before: int = game.combat_points
			ui.buttons[id].pressed.emit()
			_check(game.combat_points == before - Catalog.PRICES[id] and player.weapons.grenades[id - Kind.FRAG] == i+1, "grenade")
			if id == Kind.PULSE and i == 0:
				await _capture("02-exchange")
		_check(ui.buttons[id].disabled and not game.purchase_weapon(id), "pouch limit")
	_check(game.command_points == 0 and not game.purchase_weapon(Kind.RIFLE), "rack uses combat currency only")
	var ammo := AsterSupply.Ammo.SNIPER
	var removed: int = game.warehouse.take(ammo, game.warehouse.stock(ammo))
	_check(not game.purchase_weapon(Kind.SNIPER), "no charge for unavailable caliber")
	game.warehouse.return_rounds(ammo, removed)
	await _wait(3)
	_check(ui.get_global_rect().encloses(ui.get_child(0).get_global_rect()), "rack bounds")
	for button in ui.buttons:
		_check(ui.get_global_rect().encloses(button.get_global_rect()), "rack fits screen")
	var cost: int = game.combat_points
	ui.buttons[Kind.SNIPER].pressed.emit()
	_check(not game.tuning_open and game.combat_points == cost - Catalog.PRICES[Kind.SNIPER] and player.tool == 1, "click replaces rifle")
	_check(not player._rifle.visible and player.weapon_view.visible and player.magazine == 6 and player.reserve == 36, "new model and ammunition")
	_check(game.warehouse.stock(ammo) == removed - 42, "warehouse debit")
	_check(not game.purchase_weapon(Kind.LMG), "no second click outside menu")

func _combat() -> void:
	game.combat_points = 8000
	player.position = game.SPAWN
	player.rotation.y = 0.
	player.eye.rotation.x = 0.
	await _wait(8)
	Input.action_press(&"aim")
	await _wait(12)
	_check(player.scoped() and not player.weapon_view.visible, "scope")
	await _capture("03-scope")
	Input.action_release(&"aim")
	await _wait(12)
	for id in range(Kind.SNIPER, Kind.KNIFE):
		if id != Kind.SNIPER:
			await _approach()
			await _open()
			_check(game.purchase_weapon(id), "new primary")
		player.position = game.SPAWN
		player.rotation.y = 0.
		player.eye.rotation.x = .33
		await _wait(8)
		await _capture("primary-%s" % Catalog.IDS[id])
		if id == Kind.LMG:
			if not captures.is_empty():
				var start := Time.get_ticks_usec()
				for frame in 45:
					await RenderingServer.frame_post_draw
				print("M75 frame wall time ms ", (Time.get_ticks_usec() - start) / 45000.)
		_check(player.weapons.primary == id and player.weapon_view.visible and not player._rifle.visible, "view %d" % id)
		var total := player.magazine + player.reserve
		var shots: int = game.ballistics._rounds.size()
		var cases: int = game.ballistics._cases.size()
		player._shot_timer = 0.
		player.fire_rifle()
		var count := Catalog.PELLETS if id == Kind.SHOTGUN else 1
		_check(game.ballistics._rounds.size() == shots + count and player.magazine == player.magazine_capacity()-1, "shot count")
		var round_: AsterBallistics.Round = game.ballistics._rounds.back()
		_check(round_.source == player and is_equal_approx(round_.damage, player.weapons.active().stat(P.DAMAGE)), "player credit and damage")
		if id == Kind.SNIPER:
			_check(round_.gauss and round_.penetration == game.balance.turret_penetration[1], "stinger penetration")
		if id == Kind.LAUNCHER:
			_check(round_.blast_radius == 4., "launcher splash")
		if id == Kind.SHOTGUN:
			_check(game.ballistics._cases.size() == cases+1, "one shell")
		await _press(&"reload")
		_check(player.reload_left > 0.0, "reload started")
		player._advance_reload(5.)
		_check(player.magazine == player.magazine_capacity() and player.magazine + player.reserve == total-1, "reload conservation")
		await _press(&"repair")
		await _press(&"rifle")
		_check(player.weapons.primary == id and player.tool == 1 and player.weapon_view.visible, "slot survives repair")
	await _approach()
	await _open()
	var original: int = game.combat_points
	_check(game.purchase_weapon(Kind.RIFLE) and player.magazine == 100 and player.reserve == 500, "return default")
	_check(game.combat_points == original and game.warehouse.stock(AsterSupply.Ammo.RIFLE) == game.warehouse.capacity(AsterSupply.Ammo.RIFLE), "no duplicate ammo")
	await _open()
	_check(game.purchase_weapon(Kind.SNIPER), "reequip")
	_check(game.warehouse.stock(AsterSupply.Ammo.SNIPER) == game.warehouse.capacity(AsterSupply.Ammo.SNIPER)-43, "only top off missing rounds")
	player.position = game.SPAWN
	player.rotation.y = 0.
	player.eye.rotation.x = -.55
	await _wait(8)
	for id in [Kind.FRAG, Kind.PULSE]:
		await _press(&"frag" if id == Kind.FRAG else &"pulse")
		_check(player.tool == 3 + id - Kind.FRAG, "grenade equipped")
		var nearby: AsterBug = game.assault.spawn_enemy(game.SPAWN + Vector3.FORWARD * 2.5)
		nearby.set_physics_process(false)
		nearby.hp = 1.0
		var previous: int = game.kills
		await _press(&"fire", 40)
		_check(game.kills == previous + 1, "grenade inflicts damage %d" % id)
		_check(player.tool == 1 and player.weapons.grenades[id - Kind.FRAG] == Catalog.GRENADE_LIMIT - 1 and player.magazine == 6, "throw once and return to weapon")
	await _press(&"knife")
	var target: AsterBug = game.assault.spawn_enemy(game.SPAWN + Vector3.FORWARD * 1.36)
	target.set_physics_process(false)
	await _wait(5)
	player.eye.rotation.x = asin(player.eye.global_position.direction_to(target.hit_point()).y)
	var hp := target.hp
	await _press(&"fire")
	_check(player.tool == 6 and (not is_instance_valid(target) or target.hp < hp) and player.magazine == 6, "knife damage")
	await _press(&"rifle")

func _station(page: int) -> void:
	game.set_tuning(false)
	var station: Node3D = game.terminals[page]
	player.global_position = Vector3(station.global_position.x, AsterCommandLift.FLOOR_Y + .06, station.global_position.z) + station.global_basis.z * 1.85
	player.velocity = Vector3.ZERO
	game.set_tuning(true, page)
	_check(game.tuning_open and game.terminal_page == page, "station")

func _tuning() -> void:
	_station(Page.ARMORY)
	var panel: AsterTuningPanel = game.hud._tuning
	panel.select_armory(5)
	_check(panel.weapon_tab == Kind.SNIPER and panel._weapon_tabs.size() == Kind.size(), "active weapon tab")
	game.set_test_funds()
	panel.refresh()
	await _capture("05-tuning")
	for id in Kind.size():
		panel._weapon_tabs[id].pressed.emit()
		var tuning := player.weapons.tunings[id]
		var count := 8 if id == Kind.RIFLE else (Catalog.STATS[id] as Dictionary).size()
		_check(panel._cards.size() == count and panel._groups.size() == 1, "correct tuning grid %d" % id)
		_check(not game.purchase_tuning(player.weapons.tunings[(id+1) % Kind.size()], P.DAMAGE), "hidden purchase rejected")
		panel.refresh()
		var group := panel._groups[0]
		var price := group.price
		var before := Vector2i(game.combat_points, game.command_points)
		group.button.pressed.emit()
		_check(game.combat_points == before.x-price and game.command_points == before.y+count, "bulk price %d" % id)
		_check(tuning.remaining(P.DAMAGE) > 0., "pending install")
	await _wait(125)
	for tuning: AsterTuning in player.weapons.tunings:
		_check(tuning.upgrade_level(P.DAMAGE) == 1, "parallel upgrades")
	panel.select_weapon(Kind.LAUNCHER)
	await _capture("06-launcher-upgrades")
	_check(player.magazine == 6 and player.magazine_capacity() == 7, "upgrade increases capacity only")

func _supplies() -> void:
	_station(Page.COMMANDER)
	var panel: AsterCommandPanel = game.hud._command_panel
	panel.select_tab(AsterCommandPanel.Tab.STOCK)
	panel._stock.select_ammo(AsterSupply.Ammo.SNIPER)
	await _capture("07-stock")
	panel._stock._buy.pressed.emit()
	_check(game.warehouse.reserved(AsterSupply.Ammo.SNIPER) > 0, "order new ammo from supply panel")
	game.set_tuning(false)

func _death() -> void:
	await _approach()
	await _open()
	player.damage(10000.)
	_check(not game.tuning_open and not game.hud._rack.visible and not game.purchase_weapon(Kind.FRAG), "death closes rack")
	var stock: int = game.warehouse.stock(AsterSupply.Ammo.SNIPER)
	player.respawn(game.SPAWN)
	_check(player.weapons.primary == Kind.SNIPER and game.warehouse.stock(AsterSupply.Ammo.SNIPER) == stock - player.magazine - player.reserve, "respawn draws own caliber")
