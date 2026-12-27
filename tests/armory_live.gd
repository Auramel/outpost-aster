extends SceneTree

# Godot --script tests/armory_live.gd -- --automated [--capture-dir DIR] [--wide]
const Page = AsterTuningPanel.Page
const Catalog = preload("res://scripts/weapon_tuning.gd")
const Kind = Catalog.Kind
const Grenade = preload("res://scripts/operator_weapons.gd").Grenade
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
	# Observe transient feedback on the first frame after the hit. Waiting
	# for a static pose can let the 160 ms indicator expire between draws.
	var hit := label == "04-launcher-hit"
	for frame in (1 if hit else 4):
		await RenderingServer.frame_post_draw
	if hit:
		_check(player.hit_flash > 0., "hit marker still active on the sampled frame")
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size, "resolution " + label)
	if label == "04-launcher-hit":
		var center := image.get_size() / 2
		for corner in [Vector2i(-1, -1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(1, 1)]:
			var pixel := center + Vector2i(corner) * 9
			var color := image.get_pixelv(pixel)
			_check(color.r > .8 and color.g > .5 and color.b < .65, "amber hit marker " + str(corner))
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
	await _loadout()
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

func _key(code: Key, frames := 1) -> void:
	# Several physics ticks can run before the next draw drains the input queue.
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await _wait(frames + 1)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await _wait(2)

func _loadout() -> void:
	_check(player.weapons.grenades == [Catalog.STARTING_GRENADES, Catalog.STARTING_GRENADES], "both grenades issued on spawn")
	var blade := player.weapons.tunings[Kind.KNIFE]
	for path in blade.path_count():
		_check(blade.level_cap(path) == 0 and not blade.queue_upgrade(path) and not blade.apply_upgrade(path), "fixed knife stats")
	await _key(KEY_1)
	_check(player.tool == AsterPlayer.KNIFE_SLOT and player.weapon_view.visible, "1 draws knife at spawn")
	await _key(KEY_2)
	_check(player.tool == 2, "2 draws repair tool")
	game.hud._update()
	_check(game.hud._weapon.text == "РМ-4 ЛЕКАРЬ", "repair tool label")
	var status := (game.hud as AsterHUD)._rifle.get_parent()
	for picture in status.find_children("*", "TextureRect", true, false):
		_check(picture.get_parent() == game.hud._health.get_parent(), "only health has an icon in operator status")
	await _key(KEY_G)
	_check(player.tool == 2 and player.weapons.throw_left == 0., "G does not select or throw")
	await _key(KEY_4, 42)
	_check(player.tool == 3 and player.weapon_view.visible and player.weapons.throw_left == 0., "holding 4 draws F-3 once")
	await _key(KEY_4)
	_check(player.tool == 4 and player.weapons.grenades == [1, 1] and player.weapons.throw_left == 0., "4 cycles to P-8 without throwing")
	await _key(KEY_4)
	_check(player.tool == 3 and player.weapons.grenades == [1, 1], "4 cycles back to F-3")
	await _press(&"fire")
	_check(player.weapons.throw_left > 0. and player.weapons.grenades[0] == 1, "fire starts the throw before release")
	await _key(KEY_4)
	await _key(KEY_3)
	await _wait(28)
	_check(player.tool == 2 and player.weapons.grenades == [0, 1], "switching blocked during throw, original repair tool restored")
	await _key(KEY_3)
	_check(player.tool == 1 and player.weapons.primary == Kind.RIFLE, "3 returns to primary")
	game.hud._update()
	_check(game.hud._weapon.text == "А-02 КРЕЧЕТ" and game.hud._weapon.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT,
		"right-aligned Aster-02 label")
	await _key(KEY_4)
	await _key(KEY_4)
	_check(player.tool == 4 and player.weapons.grenades == [0, 1], "empty pouch skipped when selecting or cycling")
	await _press(&"fire", 42)
	_check(player.weapons.grenades == [0, 0] and player.tool == 1, "held fire throws once and restores the rifle")
	await _key(KEY_4)
	_check(player.tool == 1 and player.weapons.throw_left == 0. and player.magazine == player.magazine_capacity(), "empty pouches never switch or fire")
	var old := AsterSettings.bindings
	AsterSettings.bindings = old.duplicate()
	AsterSettings.bindings[&"knife"] = KEY_K
	AsterSettings.bindings[&"interact"] = KEY_I
	AsterSettings.bindings[&"grenade"] = KEY_J
	AsterSettings.configure_input()
	await _key(KEY_1)
	_check(player.tool == 1, "old binding inactive")
	await _key(KEY_K)
	game.hud._update()
	_check(player.tool == AsterPlayer.KNIFE_SLOT and game.hud._weapon.text == "К-9 СЕКАЧ", "custom knife binding leaves the HUD name unchanged")
	await _approach()
	_check(player.interaction.action_hint().begins_with("I ·"), "rebound interaction prompt")
	await _key(KEY_I, 6)
	_check(game.tuning_open and game.hud._rack._keys[Kind.KNIFE].text == "K", "custom key opens rack with rebound labels")
	_check(game.hud._rack._keys[Kind.FRAG].text == "J" and game.hud._rack._keys[Kind.PULSE].text == "J", "one rebound grenade key")
	game.set_tuning(false)
	AsterSettings.bindings = old
	AsterSettings.configure_input()
	await _key(KEY_3)
	player.position = game.SPAWN
	player.velocity = Vector3.ZERO
	player.rotation.y = 0.
	player.eye.rotation.x = 0.
	await _wait(5)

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
	_check(ui.buttons[Kind.KNIFE].disabled and not game.purchase_weapon(Kind.KNIFE), "knife is personal gear")
	_check(ui._keys[Kind.RIFLE].text == "3" and ui._keys[Kind.FRAG].text == "4" and ui._keys[Kind.PULSE].text == "4", "default keys restored")
	await _key(KEY_4)
	_check(player.weapons.throw_left == 0.0, "no throw while shopping")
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
	_check(not game.purchase_weapon(Kind.RIFLE), "equipped weapon cannot be purchased again")
	var ammo := AsterSupply.Ammo.SNIPER
	var removed: int = game.warehouse.take(ammo, game.warehouse.stock(ammo))
	_check(not game.purchase_weapon(Kind.SNIPER), "no charge for unavailable caliber")
	game.warehouse.return_rounds(ammo, removed)
	await _wait(3)
	_check(ui.get_global_rect().encloses(ui.get_child(0).get_global_rect()), "rack bounds")
	for button in ui.buttons:
		_check(ui.get_global_rect().encloses(button.get_global_rect()), "rack fits screen")
	_check(ui.details[Kind.LAUNCHER].text.contains("Заряжено 1") and ui.details[Kind.LAUNCHER].text.contains("Резерв 20"), "ready tube and actual reserve")
	var cost: int = game.combat_points
	ui.buttons[Kind.SNIPER].pressed.emit()
	_check(not game.tuning_open and game.combat_points == cost - Catalog.PRICES[Kind.SNIPER] and player.tool == 1, "click replaces rifle")
	_check(not player._rifle.visible and player.weapon_view.visible and player.magazine == 10 and player.reserve == 50, "new model and ammunition")
	_check(game.warehouse.stock(ammo) == removed - 60, "warehouse debit")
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
			_check(round_.gauss and round_.penetration == 68., "sniper penetration")
		if id == Kind.LAUNCHER:
			_check(round_.blast_radius == 5.25, "launcher splash")
			_check(player.magazine == 0 and player.reload_left > 0., "automatic tube change after miss")
			# The shot may have been triggered by frame_post_draw, after this tick.
			await _wait(ceili(player.reload_left * Engine.physics_ticks_per_second) + 3)
			_check(player.magazine == 1 and player.reserve == total - 2, "one tube ready after miss")
			await _launcher_hit()
			total -= 1 # Extra live shot for the hit marker check.
		if id == Kind.SHOTGUN:
			_check(game.ballistics._cases.size() == cases+1, "one shell")
		await _press(&"reload")
		_check(player.reload_left > 0.0, "reload started")
		if id == Kind.LAUNCHER:
			await _wait(ceili((player.reload_left - .36 * player._reload_duration) * Engine.physics_ticks_per_second))
			_check(player.magazine == 0 and player.reload_left > 0., "no rounds granted until tube seats")
			await _capture("launcher-reload")
			await _press(&"knife")
			_check(player.magazine == 0 and player.reload_left == 0., "cancelled tube change")
			await _press(&"rifle")
			await _press(&"reload")
		player._advance_reload(player.reload_left)
		_check(player.magazine == player.magazine_capacity() and player.magazine + player.reserve == total-1, "reload conservation")
		await _press(&"repair")
		await _press(&"rifle")
		_check(player.weapons.primary == id and player.tool == 1 and player.weapon_view.visible, "slot survives repair")
	await _approach()
	await _open()
	var original: int = game.combat_points
	_check(game.purchase_weapon(Kind.RIFLE) and player.magazine == 150 and player.reserve == 750, "return default")
	_check(game.combat_points == original and game.warehouse.stock(AsterSupply.Ammo.RIFLE) == game.warehouse.capacity(AsterSupply.Ammo.RIFLE), "no duplicate ammo")
	await _open()
	_check(game.purchase_weapon(Kind.SNIPER), "reequip")
	_check(game.warehouse.stock(AsterSupply.Ammo.SNIPER) == game.warehouse.capacity(AsterSupply.Ammo.SNIPER)-61, "only top off missing rounds")
	player.position = game.SPAWN
	player.rotation.y = 0.
	player.eye.rotation.x = -.55
	await _wait(8)
	for id in [Kind.FRAG, Kind.PULSE]:
		await _key(KEY_4)
		if id == Kind.PULSE:
			await _key(KEY_4)
		_check(player.tool == 3 + id - Kind.FRAG and player.weapons.throw_left == 0., "selected grenade waits for fire")
		await _press(&"fire", 3)
		_check(player.weapons.throw_left > 0., "fire starts grenade throw")
		var nearby: AsterBug = game.assault.spawn_enemy(game.SPAWN + Vector3.FORWARD * 2.5)
		nearby.set_physics_process(false)
		nearby.hp = 1.0
		var previous: int = game.kills
		await _wait(9)
		var launched := false
		for child in game.get_children():
			if child is Grenade:
				var actual := Vector3(child.power, child.penetration, child.radius)
				var expected := Vector3(165, 10, 6.75) if id == Kind.FRAG else Vector3(145, 72.5, 5)
				launched = actual == expected and not child.model.has_node("WeaponModules")
		_check(launched, "in-flight grenade carries fixed midpoint stats and stock shell")
		await _wait(31)
		_check(game.kills == previous + 1, "grenade inflicts damage %d" % id)
		_check(player.tool == 1 and player.weapons.grenades[id - Kind.FRAG] == Catalog.GRENADE_LIMIT - 1 and player.magazine == 10, "throw once and return to weapon")
	Input.action_press(&"aim")
	await _press(&"knife")
	_check(player._shot_timer <= 0., "switching while aiming does not stab")
	Input.action_release(&"aim")
	var target: AsterBug = game.assault.spawn_enemy(game.SPAWN + Vector3.FORWARD * 1.36)
	target.set_physics_process(false)
	target.hp = 500.
	await _wait(5)
	player.eye.rotation.x = asin(player.eye.global_position.direction_to(target.hit_point()).y)
	var hp := target.hp
	await _press(&"fire")
	_check(player.tool == AsterPlayer.KNIFE_SLOT and target.hp < hp and not player.weapon_view._stabbing, "slash damage")
	hp = target.hp
	await _press(&"aim")
	_check(target.hp == hp and not player.weapon_view._stabbing, "shared cooldown")
	await _wait(30)
	await _press(&"aim")
	_check(target.hp < hp and player.weapon_view._stabbing, "stab damage")
	_check(player.aim_amount == 0. and player.eye.fov == game.balance.hip_fov and player.magazine == 10, "stab without zoom or ammo use")
	await _wait(30)
	hp = target.hp
	Input.action_press(&"aim")
	await _press(&"fire")
	Input.action_release(&"aim")
	_check(target.hp < hp and hp - target.hp <= player.weapons.tunings[Kind.KNIFE].stat(P.DAMAGE) and not player.weapon_view._stabbing, "simultaneous input makes one cut")
	target.damage(1000.)
	await _press(&"rifle")

func _launcher_hit() -> void:
	await _wait(45)
	_check(player.hit_flash == 0., "launcher miss")
	var target: AsterBug = game.assault.spawn_enemy(game.SPAWN + Vector3.FORWARD * 5.)
	target.set_physics_process(false)
	target.hp = 500.
	await _wait(3)
	var contact := target.hit_point()
	game.artillery_impact(contact, Vector3.UP, 5., 4.)
	_check(player.hit_flash == 0. and target.hp < 500., "friendly artillery does not give the operator a hit marker")
	var hp := target.hp
	player.eye.rotation.x = asin(player.eye.global_position.direction_to(contact).y)
	player._shot_timer = 0.
	player.hit_armored = true
	player.fire_rifle()
	await _wait(4)
	_check(target.hp < hp and player.hit_flash > 0. and not player.hit_armored, "RG-4 confirms blast damage")
	await _capture("04-launcher-hit")
	target.damage(1000.)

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
	var weapons := player.weapons
	game.combat_points = 1999
	_check(not game.purchase_personal_ammo(Kind.SNIPER), "wrong tab")
	panel.select_armory(panel.AMMO_TAB)
	var buttons := panel._ammo_panel.buttons
	_check(buttons.size() == Kind.KNIFE and panel._cards.is_empty() and panel._groups.is_empty(), "single ammo page")
	_check(buttons[Kind.SNIPER].disabled and not game.purchase_personal_ammo(Kind.SNIPER) and game.combat_points == 1999, "insufficient funds")
	game.combat_points = 10000
	panel.refresh()
	for bad_id in [-1, Kind.KNIFE, Kind.FRAG, Kind.PULSE, Kind.size()]:
		_check(not game.purchase_personal_ammo(bad_id), "invalid ammunition")
	var rig := player.weapon_view._model
	var rounds := Vector2i(player.magazine, player.reserve)
	var rates := [11.5, 1.425, 1.275, 18., 2.1, 2., 0., 0.]
	var damage := [24., 125., 145., 19., 16., 72., 165., 145.]
	var upgraded := [28., 145., 170., 23., 19.]
	var penetration := [12.5, 80., 27., 9.5, 9.]
	await _wait(3)
	await _capture("05-ammunition")
	for id in Kind.size():
		var gear := weapons.tunings[id]
		_check(gear not in game._tunings and not weapons.has_ammo_upgrade(id), "no weapon workshop")
		for path in gear.path_count():
			_check(gear.level_cap(path) == 0 and gear.upgrade_price(path) == 0 and panel.card_for(gear, path) == null
				and not game.purchase_tuning(gear, path) and not gear.queue_upgrade(path) and not gear.apply_upgrade(path),
				"fixed gear rejects every upgrade %d/%d" % [id, path])
		for preview in [0, AsterTuning.MAX_LEVEL]:
			_check(is_equal_approx(gear.stat(P.RATE, preview), rates[id]) and gear.stat(P.DAMAGE, preview) == damage[id], "base stats")
		if id >= Kind.KNIFE:
			continue
		var button := buttons[id]
		var rect := button.get_global_rect()
		_check(not button.disabled and panel._scroll.get_global_rect().encloses(rect), "visible purchase %d" % id)
		button.pressed.emit()
		await _wait(2)
		_check(button.disabled and button.get_global_rect() == rect and not game.purchase_personal_ammo(id), "stable one-time purchase")
		_check(game.combat_points == 10000 - (id + 1) * 2000, "exact charge")
		_check(gear.stat(P.DAMAGE) == upgraded[id] and gear.stat(P.PENETRATION) == penetration[id]
			and is_equal_approx(gear.stat(P.RATE), rates[id]), "upgraded stats")
		if id == Kind.LAUNCHER:
			_check(gear.stat(Catalog.RADIUS) == 6.25, "larger blast")
			await _capture("06-ammunition-active")
		if id == Kind.LMG:
			_check(gear.stat(P.RANGE) == 162.5, "extended range")
	_check(rounds == Vector2i(player.magazine, player.reserve) and rig == player.weapon_view._model, "same ammo count and model")
	game.set_tuning(false)
	_check(not game.purchase_personal_ammo(Kind.RIFLE), "closed terminal")
	game.set_test_funds()
	await _approach()
	await _open()
	_check(game.purchase_weapon(Kind.LAUNCHER), "switch to upgraded launcher")
	player.position = game.SPAWN
	player.eye.rotation.x = .33
	await _wait(8)
	player._shot_timer = 0.
	player.fire_rifle()
	var rocket: AsterBallistics.Round = game.ballistics._rounds.back()
	_check(rocket.damage == 170. and rocket.blast_radius == 6.25 and rocket.penetration == 27., "live enhanced projectile")
	await _approach()
	await _open()
	_check(game.purchase_weapon(Kind.SNIPER) and weapons.active().stat(P.DAMAGE) == 145., "switch back retains enhanced ammo")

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
	var pouches := player.weapons.grenades.duplicate()
	player.respawn(game.SPAWN)
	_check(player.weapons.grenades == pouches, "no free grenade refill on respawn")
	_check(player.weapons.has_ammo_upgrade(Kind.SNIPER) and player.weapons.active().stat(P.DAMAGE) == 145., "ammo survives respawn")
	_check(player.weapons.primary == Kind.SNIPER and game.warehouse.stock(AsterSupply.Ammo.SNIPER) == stock - player.magazine - player.reserve, "respawn draws own caliber")
	await _key(KEY_4)
	await _key(KEY_F3)
	await _press(&"fire", 5)
	_check(not player.view.inspecting and player.tool == 3 and player.weapons.throw_left == 0., "exit orbit without releasing grenade")
	await _key(KEY_F1)
	await _key(KEY_3)
	_check(player.tool == 1 and player.weapons.grenades == pouches, "stowing a selected grenade costs nothing")
	var defaults := AsterSettings.bindings
	AsterSettings.bindings = defaults.duplicate()
	AsterSettings.bindings[&"grenade"] = KEY_J
	AsterSettings.bindings[&"fire"] = KEY_H
	AsterSettings.configure_input()
	await _key(KEY_4)
	_check(player.tool == 1, "old grenade key inactive after rebind")
	await _key(KEY_J)
	await _key(KEY_J)
	game.hud._update()
	_check(player.tool == 4 and game.hud._weapon.text == "ИГ-8 ×%d" % pouches[1] and game.hud._pouches.text == "Ф-3 ×%d" % pouches[0], "rebound keys cycle without adding prompts to HUD")
	await _key(KEY_H)
	_check(player.weapons.throw_left > 0., "rebound fire starts throw")
	AsterSettings.bindings = defaults
	AsterSettings.configure_input()
	player.damage(10000.)
	player.respawn(game.SPAWN)
	await _wait(38)
	_check(player.tool == 1 and player.weapons.throw_left == 0. and player.weapons.grenades == pouches, "death before release cancels pending throw")
