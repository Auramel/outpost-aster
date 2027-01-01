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
	_shotgun(player)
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
		_check(not view._model.has_node("Pump") and not view._model.has_node("Shells") and view._bolt.position.x == 0., "DK-12 self-loading action returned")
		await _capture(key + "-cycle")
	if key == &"sniper":
		_check(view._bolt.transform.is_equal_approx(Transform3D.IDENTITY), "SV-12 stays locked through recoil")
		view.animate(.47, 0., 1.)
		_check(view._bolt.position.x > .03 and view._bolt.rotation.x > .5 and view.right_bolt > .95 and view.bolt_grasp == 0., "right hand lifts and draws the bolt")
		view.animate(.48, 0., .35, true, null, true)
		_check(view._bolt.transform.is_equal_approx(Transform3D.IDENTITY) and view.right_bolt == 0., "SV-12 retained reload leaves closed bolt")
		view.animate(.02,0.,.51)
		_check(view._bolt.position.x > .06 and view.right_bolt == 0., "empty action held open during exchange")
		view.animate(.02,0.,.84)
		_check(view.right_bolt > .95 and view._bolt.position.x > 0. and view.magazine_grasp == 0., "right hand feeds after seating")
		view.animate(.34,0.,.98)
		_check(view._bolt.transform.is_equal_approx(Transform3D.IDENTITY), "lock before returning to the trigger")
	holder.position = view.hip + Vector3(-.032, .057, -.19)
	holder.rotation = Vector3(.12, .36, .52)
	var belt := view._model.get_node_or_null("Magazine/Belt") as Node3D
	var nested := belt.transform if belt else Transform3D.IDENTITY
	var optic_rest := Transform3D.IDENTITY
	if key == &"lmg":
		optic_rest = view._feed_cover.transform.affine_inverse() * view._bridge.transform
	view.animate(1., 0., .51)
	if key == &"lmg":
		_check(belt != null and belt.transform.is_equal_approx(nested), "belt inherits one box transfer")
		_check(view._feed_cover.rotation.z > 1. and view._model.has_node("Foregrip"), "latch and stock foregrip")
		_check((view._feed_cover.transform * optic_rest).is_equal_approx(view._bridge.transform), "optic follows the top rail")
	if view._magazine:
		_check(view._magazine.position.y < -.12, key + " removed magazine")
	await _capture(key + "-reload")
	holder.position = view.ads
	holder.rotation = Vector3.ZERO
	camera.fov = 55.
	view.animate(.1, 1., 1.)
	if key == &"lmg":
		_check(view._feed_cover.rotation.is_zero_approx() and view._bridge.transform.is_equal_approx(view._bridge_rest), "cover and optic return to zero")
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
		var count := 1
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

func _launcher(player: AsterPlayer) -> void:
	const Kind = WeaponView.Catalog.Kind
	player._weapon_slot.show()
	player.weapons.issue(Kind.LAUNCHER)
	view = player.weapon_view
	player._update_aim(.4, false)
	var ammo := current_scene.ballistics as AsterBallistics
	var warehouse = current_scene.warehouse
	var caliber := WeaponView.Catalog.caliber(Kind.LAUNCHER)
	var capacity := player.reserve_capacity()
	_check(player.magazine == 1 and player.reserve == capacity, "one rocket loaded")
	var barrel := view._model.get_node("Tube")
	var round_mesh := view._rocket
	_check(round_mesh != null and not round_mesh.visible and round_mesh.position.x-view.ROUND_HALF > view._mouth.x, "round fully inside tube")
	for old in ["Round", "Cassette", "Sockets", "Cell"]:
		_check(not view._model.find_child(old + "*", true, false), "no " + old)
	for piece: MeshInstance3D in view._model.find_children("*", "MeshInstance3D", true, false):
		_check(piece.layers == AsterModels.VIEWMODEL_LAYER and piece.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "RG-4 layer")
	await _capture("launcher")
	player.reload_rifle()
	_check(player.reload_left == 0., "cannot reload a full tube")
	for aimed in [false, true]:
		player._update_aim(1., aimed)
		if aimed:
			var bead := camera.to_local(view._model.get_node("FrontSightMount").global_position)
			_check(absf(bead.x) < .001 and absf(bead.y) < .003, "RG-4 sight axis")
			await _capture("launcher-ads")
		var pose := view.global_transform
		var origin: Vector3 = view._model.get_node("Muzzle").global_position
		var physical := player.eye.global_transform * (player._weapon_slot.transform * view.muzzle())
		var cases := ammo._cases.size()
		var reserve := player.reserve
		player._shot_timer = 0.
		player.fire_rifle()
		_check(player.magazine == 0 and player.reserve == reserve and player.reload_left == WeaponView.Catalog.RELOAD[Kind.LAUNCHER], "one fired, automatic reload")
		_check(not round_mesh.visible, "discharge clears the visible head immediately")
		_check(ammo._cases.size() == cases and ammo._rounds.back().position.distance_to(physical) < .0001, "no casing and original launch ray")
		var round_: AsterBallistics.Round = ammo._rounds.back()
		_check((round_.position + round_.lip_delta).distance_to(origin) < .0001, "projectile drawn at Muzzle")
		_check(origin.is_equal_approx(pose * view._flash.position), "RG-4 flash at Muzzle")
		_check(view.salvo.active_bore == 0 and view.salvo.heat.size() == 1 and view.salvo.heat[0] >= .58 and view.salvo._skins[0].piece.visible, "single heated channel")
		player._update_aim(.015, false)
		_check(is_equal_approx(view.salvo.age, .015) and view._flash.visible, "one flash clock")
		await _capture("launcher-ads-fire" if aimed else "launcher-fire")
		player._recoil = 0.
		player._set_view_kick(0.)
		player._advance_reload(.446*player._reload_duration)
		player._update_aim(.4, false)
		var mouth := view._model.get_node("Muzzle") as Node3D
		var tail := round_mesh.position + Vector3.RIGHT*view.ROUND_HALF
		_check(view._model.get_node("Tube") == barrel and absf(view.position.y) < .02
			and absf(view._sling.rotation.x) > .1 and view._front_sight.rotation.z == 0., "retain tube with sights raised")
		_check(round_mesh.is_visible_in_tree() and view.rocket_hold > .99 and round_mesh.basis.is_equal_approx(Basis.IDENTITY)
			and tail.x < mouth.position.x and tail.x > mouth.position.x-.08
			and is_equal_approx(tail.y,mouth.position.y) and is_equal_approx(tail.z,mouth.position.z), "one separate rocket aligned ahead of muzzle")
		_check(player.magazine == 0 and player.reserve == reserve, "no early debit")
		await _capture("launcher-reload")
		player._advance_reload(.15*player._reload_duration)
		player._update_aim(.1, false)
		_check(round_mesh.visible and round_mesh.position.x - view.ROUND_HALF < mouth.position.x
			and round_mesh.position.x + view.ROUND_HALF > mouth.position.x
			and round_mesh.basis.is_equal_approx(Basis.IDENTITY), "rocket passes through front collar on axis")
		await _capture("launcher-feed")
		if not aimed:
			player.set_tool(6)
			_check(not round_mesh.visible, "loose rocket removed on cancellation")
			_check(player.reload_left == 0. and not view._models[&"launcher"].is_visible_in_tree(), "RG-4 interrupted")
			player.set_tool(1)
			player._update_aim(.4, false)
			_check(player.magazine == 0 and player.reserve == reserve and view.transform.is_equal_approx(Transform3D.IDENTITY), "cancelled reload keeps empty tube")
			player.reload_rifle()
		player._advance_reload(player.reload_left)
		player._update_aim(.4, false)
		_check(player.magazine == 1 and player.reserve == reserve - 1 and view.transform.is_equal_approx(Transform3D.IDENTITY), "one rocket seated")
		_check(not round_mesh.visible and round_mesh.position.x-view.ROUND_HALF > mouth.position.x and view.rocket_hold == 0. and view._model.get_node("Tube") == barrel, "same launcher after loading")
		_check(is_equal_approx(view._cover.rotation.z, 2.67) and view._front_sight.rotation.z == 0., "open cap and sights")
	var available: int = warehouse.stock(caliber) + player.magazine + player.reserve
	player._shot_timer = 0.
	player.fire_rifle()
	player._advance_reload(.75)
	player.weapons.issue(Kind.RIFLE)
	_check(player.weapons._stored[Kind.LAUNCHER] + warehouse.stock(caliber) == available - 1, "stowed empty tube")
	player.weapons.issue(Kind.LAUNCHER)
	_check(player.magazine == 1 and player.reserve + 1 + warehouse.stock(caliber) == available - 1, "exchange conserves stock")
	# Model a single remaining charge in the depot. Crossing the boundary
	# twice must not mint a second reserve round.
	player.reserve = 0
	warehouse.take(caliber, warehouse.stock(caliber) - 1)
	var point := AsterRedCanyonDepot.ISSUE_ZONE.get_center()
	for i in 2:
		player.reserve = AsterRedCanyonDepot.refill(point, current_scene, warehouse, player.reserve, capacity, caliber)
		_check(player.reserve == 1 and warehouse.stock(caliber) == 0, "last charge picked up at depot")
	player._shot_timer = 0.
	player.fire_rifle()
	player._advance_reload(.5)
	player.weapons.issue(Kind.RIFLE)
	_check(player.weapons.available(Kind.LAUNCHER) == 1, "one stowed charge, empty warehouse")
	player.weapons.issue(Kind.LAUNCHER)
	_check(player.magazine == 1 and player.reserve == 0 and warehouse.stock(caliber) == 0, "last reserve issued once")
	player._shot_timer = 0.
	player.set_fire_fx_visible(false)
	player.fire_rifle()
	_check(not view._flash.visible, "disabled flash")
	player.reload_rifle()
	player._update_aim(.1, false)
	_check(player.reload_left == 0. and player.magazine == 0 and player.reserve == 0 and not round_mesh.visible, "last shot stays empty")
	player.weapons.issue(Kind.RIFLE)
	_check(player.weapons.available(Kind.LAUNCHER) == 0 and player.weapons.unavailable(Kind.LAUNCHER) == "Нет боеприпасов", "empty launcher issue blocked")

func _shotgun(player: AsterPlayer) -> void:
	var ammo := current_scene.ballistics as AsterBallistics
	player.weapons.issue(WeaponView.Catalog.Kind.SHOTGUN)
	player.set_fire_fx_visible(true)
	player._update_aim(.4, false)
	var shots := ammo._rounds.size()
	var cases := ammo._cases.size()
	var before := player.magazine
	player._shot_timer = 0.
	player.fire_rifle()
	_check(player.magazine == before - 1 and ammo._rounds.size() == shots + 9 and ammo._cases.size() == cases + 1, "DK-12 one shell, nine pellets, one case")
	player._update_aim(.04, false)
	_check(view._bolt.position.x > .03 and view._support.position.is_equal_approx(view._support_rest), "automatic bolt and fixed fore-end")
	player.reload_rifle()
	player._advance_reload(.9)
	player._update_aim(.4, false)
	player.set_tool(2)
	player.set_tool(1)
	player._update_aim(.4, false)
	_check(player.magazine == before - 1 and player.reload_left == 0. and view._magazine.transform.is_equal_approx(Transform3D.IDENTITY), "DK-12 mid-motion cancel")
	for loaded in [before - 1, 0]:
		player.magazine = loaded
		var reserve := player.reserve
		player.reload_rifle()
		var exchange := player.motion.transfer
		for percent in range(1, 73):
			var tick := .01*player._reload_duration
			player._advance_reload(tick)
			player._update_aim(tick, false)
			var frame: float = player.motion._time/player.motion._clip.step
			if frame >= 16. and frame < 72.:
				_check(exchange.blend(0) > .99, "DK-12 support hand controls reload %d" % percent)
				_check(view._magazine.visible == (frame < 23. or frame >= 34.), "spare appears at pickup %d" % percent)
				if frame >= 23.:
					_check(exchange.active and exchange.outgoing != view._magazine and player.reserve == reserve, "separate box without early debit")
				if frame >= 72.-1.:
					_check(view._magazine.position.length() < .01, "box reaches receiver")
		player._advance_reload(.25*player._reload_duration)
		player._update_aim(.02, false)
		_check(player.reload_left > 0. and player.reserve == reserve, "no early debit after seating")
		player.set_tool(2)
		player.set_tool(1)
		player._update_aim(.4, false)
		_check(player.reload_left == 0. and player.magazine == loaded and player.reserve == reserve and view._magazine.transform.is_equal_approx(Transform3D.IDENTITY), "interrupt preserves magazine")
		player.reload_rifle()
		player._advance_reload(player._reload_duration)
		_check(player.magazine == 12 and player.reserve == reserve - 12 + loaded, "box reload")
	player.fault.severity = 2
	player.reload_rifle()
	player.fault.advance(.6)
	player.view.body.jam_severity = 2
	player.view.body.jam_progress = player.fault.progress()
	player._update_aim(.02, false)
	_check(view._bolt.position.x > 0. and view._support.position.distance_to(view._bolt_handle()) < .01, "jam grip follows bolt")
	player.fault.advance(2.)
	player.view.body.jam_progress = 0.
	player._update_aim(.4, false)
	_check(player.fault.severity == 0 and player.magazine == 12 and view._bolt.position.x == 0., "jam cleared without debit")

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
	_check(is_equal_approx(tan(deg_to_rad(player.EYE_FOV*.5))/tan(deg_to_rad(camera.fov*.5)),8.) and not view.visible and not view._light.visible and not view._flash.visible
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
