extends SceneTree

# --script tests/weapon_view.gd -- --automated [--capture-dir DIR] [--wide]
# Use the live game camera and lighting, but drive animation time explicitly.
const GAME := preload("res://scenes/outpost.tscn")
const WeaponView := preload("res://scripts/weapon_view.gd")
const ITEMS := [&"sniper", &"lmg", &"shotgun", &"knife", &"frag", &"pulse"]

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
	_fire_profiles()
	view.equip(&"")
	_check(not view.visible and not view._flash.visible, "stowed")
	await _cover(player)
	await _launcher(player)
	_live_fx(player)
	game.environment_audio.stop_all()
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER WEAPON VIEW ", checks, " checks, ", failures, " failures")
	quit(int(failures > 0))

func _cover(player: AsterPlayer) -> void:
	player.set_tool(AsterPlayer.KNIFE_SLOT)
	player._weapon_slot.show()
	var wall := AsterArt.collider(player.get_parent_node_3d(), Vector3(3., 3., .16),
			player.get_parent_node_3d().to_local(camera.to_global(Vector3(0, 0, -.62))), AsterArt.SOLID)
	await physics_frame
	var knife := player.weapon_view
	for stab in [false, true]:
		knife.strike(stab)
		var clear := true
		for i in 30:
			player._update_aim(1./60., false)
			var point := camera.to_local(knife.to_global(knife.tip))
			clear = clear and point.z > -.54
		_check(clear and player._weapon_retract > 0., "K-9 clears cover on " + ("stab" if stab else "slash"))
	wall.free()
	player.set_tool(1)
	player._weapon_slot.hide()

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
	if key == &"knife":
		var blade := view._model.find_child("Blade", true, false) as MeshInstance3D
		var point := view._model.transform.affine_inverse() * view.tip
		var bounds := blade.get_aabb()
		_check(bounds.size.x > .55 and absf(point.x - bounds.position.x) < .001, "K-9 long blade and tip")
		_check(absf(point.y - bounds.end.y) < .001, "K-9 raised point")
		_check(not camera.is_position_behind(view.to_global(view.tip)), "K-9 in front of camera")
	await _capture(key)
	if key in [&"frag", &"pulse", &"knife"]:
		if key == &"knife":
			view.strike(false)
		else:
			view.fire(true)
		view.animate(.155, 0., 1.)
		_check(not view._flash.visible and view._model.visible, key + " windup")
		await _capture(key + "-action")
		view.animate(.031, 0., 1.)
		_check(view._model.visible == (key == &"knife"), key + " release")
		if key == &"knife":
			_check((view.transform * view.tip).x < -.7, "K-9 cuts across the body")
			view.animate(.4, 0., 1.)
			_check(view.transform.is_equal_approx(Transform3D.IDENTITY), "cut recovery")
			view.strike(true)
			view.animate(.15, 0., 1.)
			var point := view.hip + view.transform * view.tip
			_check(absf(point.x) < .01 and absf(point.y) < .01 and point.z < -1.69, "K-9 thrust follows the reticle")
			await _capture("knife-stab")
		view.animate(.4, 0., 1.)
		if key == &"knife":
			_check(view.transform.is_equal_approx(Transform3D.IDENTITY), "thrust recovery")
		view.equip(key)
		_check(view._model.visible and view.transform.is_equal_approx(Transform3D.IDENTITY), key + " re-equip")
		return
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

func _fire_profiles() -> void:
	const Flare = WeaponView.Fx04Flare
	const Salvo = WeaponView.Fx04Salvo
	view.reset_fx()
	for key in Salvo.KEYS:
		view.equip(key)
		var state := view.salvo
		var profile := Salvo.KEYS.find(key)
		var body := view._model.find_child("Body", true, false)
		var count := 4 if key == &"launcher" else 1
		_check(state.profile == profile and state._skins.size() == count, key + " profile")
		for skin in state._skins:
			_check(skin.piece.get_parent() == body and skin.piece.layers == WeaponView.LAYER, key + " fixed heat layer")
		for aimed in [false, true]:
			view.animate(0., float(aimed), 1.)
			view.fire(true)
			var life: float = Salvo.AIM_LIFE[profile] if aimed else Salvo.LIFE[profile]
			var energy: float = Flare.ENERGY[profile] * (.31 if aimed else 1.)
			_check(state.aimed == aimed and view._flash.mesh == Flare.select(state), key + " jet")
			_check(view._light.visible and view._light.light_cull_mask == WeaponView.LAYER
				and view._light.light_color == Flare.COLOR[profile] and is_equal_approx(view._light.light_energy, energy), key + " light")
			view.animate(life - .001, float(aimed), 1.)
			_check(view._flash.visible and view._light.light_energy < energy, key + " fading")
			view.animate(.002, float(aimed), 1.)
			_check(not view._flash.visible and not view._light.visible and view._light.light_energy == 0., key + " expiry")
		view.fire(true)
		var bore := state.active_bore
		var initial := state.heat[bore]
		view.equip(&"")
		_check(not state.visible and not state._pending and not view._light.visible, key + " stow cancels gas and light")
		view.animate(.35, 0., 1.)
		_check(state.heat[bore] > 0. and state.heat[bore] < initial, key + " cooling in empty slot")
		view.equip(key)
		_check(view.salvo == state and body.find_children("Fx04Tint*", "MeshInstance3D", true, false).size() == count,
			key + " retains a single set of heat layers")
		view.fire(true)
		view.set_fire_fx_visible(false, .7)
		view.set_fire_fx_visible(true, .7)
		_check(not state.visible and not state._pending and not view._flash.visible and not view._light.visible,
			key + " hidden flash never reappears")
	view.reset_fx()
	for key in Salvo.KEYS:
		var state := view._salvos[key]
		_check(state.variant == 0 and state.heat.count(0.) == state.heat.size(), key + " reset")

func _check_pack(rounds: int, seated: bool) -> void:
	var visible_rounds := 0
	var lights := 0
	for charge in view._charges:
		visible_rounds += int(charge.visible)
	for lamp in view._cells:
		lights += int(lamp.visible)
	_check(visible_rounds == rounds and lights == (rounds if seated else 0), "RG-4 charges / lamps %d" % rounds)
	_check(view._sockets.visible != seated, "RG-4 socket visibility")
	_check(view._cassette.transform.is_equal_approx(Transform3D.IDENTITY) == seated, "RG-4 cassette seating")

# Use the actual player slot and reload clock to catch cancellation, rounding
# and partial-reserve errors that cannot be seen in a standalone pose.
func _launcher(player: AsterPlayer) -> void:
	player._weapon_slot.show()
	player.weapons.issue(WeaponView.Catalog.Kind.LAUNCHER)
	view = player.weapon_view
	player.magazine = 4
	player.reserve = 8
	player._update_aim(.4, false)
	_check(not view._model.find_child("Round", true, false).visible, "RG-4 display round hidden")
	for piece: MeshInstance3D in view._model.find_children("*", "MeshInstance3D", true, false):
		_check(piece.layers == AsterModels.VIEWMODEL_LAYER and piece.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "RG-4 layer")
	_check_pack(4, true)
	await _capture("launcher")
	player.reload_rifle()
	_check(player.reload_left == 0., "RG-4 cannot reload a full cassette")
	player._update_aim(.4, true)
	var bead := camera.to_local(view._model.to_global(Vector3(-.40761, .16938, 0)))
	_check(absf(bead.x) < .001 and bead.y < 0 and bead.y > -.007, "RG-4 front sight below centre")
	await _capture("launcher-ads")
	player._update_aim(.4, false)
	var flashes: Array[Vector3] = []
	var rounds := (current_scene.ballistics as AsterBallistics)._rounds
	for shot in 4:
		var aimed := shot >= 2
		player._update_aim(.4, aimed)
		player._shot_timer = 0.
		# Capture the pre-kick pose. fire_rifle also rotates the camera.
		var pose := view.global_transform
		var origin := player._weapon_slot.to_global(view.muzzle())
		player.fire_rifle()
		_check(not rounds.is_empty() and origin.is_equal_approx(rounds.back().position), "RG-4 shot starts at channel")
		_check(origin.is_equal_approx(pose * view._flash.position), "RG-4 origin matches active channel")
		_check(view.salvo.active_bore == shot and view.salvo.heat[shot] == .58
			and view.salvo._skins[shot].piece.visible, "RG-4 heats the fired tube")
		for other in range(shot + 1, 4):
			_check(view.salvo.heat[other] == 0., "RG-4 untouched tube stays cold")
		player._update_aim(.015, aimed)
		_check(is_equal_approx(view.salvo.age, .015), "RG-4 aim advances one visual step")
		_check(view._flash.visible and view._flash.position not in flashes, "RG-4 unique port")
		flashes.append(view._flash.position)
		_check_pack(3 - shot, true)
		if shot == 0:
			await _capture("launcher-fire")
		if shot == 2:
			await _capture("launcher-ads-fire")
		player._recoil = 0.
		player._set_view_kick(0.)
		player._update_aim(.4, false)
		_check(not view._flash.visible and view.transform.is_equal_approx(Transform3D.IDENTITY), "RG-4 settles")
	await _reload(player, 0, 8, 4)
	await _reload(player, 2, 6, 4)
	await _reload(player, 1, 2, 3, true)
	await _reload(player, 0, 1, 1)
	player.reserve = 0
	player.reload_rifle()
	_check(player.reload_left == 0., "RG-4 empty reserve")
	player.reserve = 3
	player.reload_rifle()
	player._advance_reload(player._reload_duration * .65)
	player._update_aim(.01, false)
	_check_pack(4, false)
	player.set_tool(6)
	_check(player.reload_left == 0. and not view._cassette.is_visible_in_tree(), "RG-4 interrupted")
	player.set_tool(1)
	_check(player.magazine == 1 and player.reserve == 3, "RG-4 cancelled reload keeps ammo")
	_check_pack(1, true)
	_check(view.muzzle().is_equal_approx(flashes[3]), "RG-4 returns to the last loaded port")
	player.set_fire_fx_visible(false)
	player._shot_timer = 0.
	player.fire_rifle()
	_check(not view._flash.visible, "RG-4 disabled flash")

func _live_fx(player: AsterPlayer) -> void:
	const Kind = WeaponView.Catalog.Kind
	var fx := current_scene.effects as AsterEffects
	player.set_fire_fx_visible(true)
	player.global_position = Vector3(0, 400, 0)
	player.weapons.issue(Kind.SNIPER)
	player._update_aim(.4, false)
	fx._physics_process(.4)
	var puff := fx._fumes[fx._next_fume]
	player._shot_timer = 0.
	player.fire_rifle()
	_check(view._flash.visible and view._light.visible and puff.operator_gas and puff.sprite.visible, "S-12 hip shot")
	player.aim_amount = .7
	player._update_aim(.015, true)
	_check(player.scoped() and not view._flash.visible and not view._light.visible and not puff.sprite.visible,
		"S-12 entering scope clears the live jet and gas")
	player._update_aim(.4, true)
	var gas_slot := fx._next_fume
	var heat := view.salvo.heat[0]
	player._shot_timer = 0.
	player.fire_rifle()
	_check(camera.fov == 22. and not view.visible and not view._light.visible and not view._flash.visible
		and fx._next_fume == gas_slot and view.salvo.heat[0] > heat, "S-12 scope hides FX but retains heat")
	player._update_aim(.4, false)
	_check(view.visible and not view._flash.visible and not view._light.visible, "S-12 lowering scope never replays FX")

	player.weapons.issue(Kind.LMG)
	var barrel := view.salvo
	for shot in 20:
		player._update_aim(1./14., false)
		player._shot_timer = 0.
		player.fire_rifle()
	player._physics_process(1./60.)
	_check(is_equal_approx(barrel.age, 1./60.) and is_equal_approx(barrel.heat[0], .54)
		and barrel._skins[0].piece.visible, "M-75 one heat dose per shot, one clock step per physics tick")
	player.set_tool(AsterPlayer.BINOCULAR_SLOT)
	player._update_aim(.4, false)
	heat = barrel.heat[0]
	player.input_enabled = false
	player._physics_process(.4)
	player.input_enabled = true
	_check(heat < .54 and is_equal_approx(barrel.heat[0], heat - .05) and not barrel._skins[0].piece.visible,
		"M-75 cools behind binoculars and during disabled input")
	player.set_tool(1)
	_check(view.salvo == barrel and barrel._skins[0].piece.visible and not view._flash.visible, "M-75 warm on return")
	player._shot_timer = 0.
	player.fire_rifle()
	player.damage(10000.)
	_check(not player.alive and not view._flash.visible and not view._light.visible and not barrel._skins[0].piece.visible,
		"death clears the active view")
	player.respawn(current_scene.SPAWN)
	for id in view._salvos:
		var state := view._salvos[id]
		_check(state.heat.count(0.) == state.heat.size() and not state.visible, id + " cold on respawn")

func _reload(player: AsterPlayer, before: int, reserve: int, expected: int, capture := false) -> void:
	player.magazine = before
	player.reserve = reserve
	player.reload_rifle()
	var last := 0
	for percent: int in [22, 31, 35, 48, 64, 69, 78, 84]:
		player._advance_reload(player._reload_duration * (percent - last) * .01)
		player._update_aim(.02, false)
		last = percent
		_check_pack(before if percent < 49 else expected, percent < 24 or percent >= 77)
		_check(player.magazine == before and player.reserve == reserve, "RG-4 visual transfer only")
		if capture:
			await _capture("launcher-reload" if percent == 31 else "launcher-%02d" % percent)
	player._advance_reload(player.reload_left)
	player._update_aim(.02, false)
	_check_pack(expected, true)
	_check(player.magazine == expected and player.reserve == reserve + before - expected, "RG-4 ammo transferred")
