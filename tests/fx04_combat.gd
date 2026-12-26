extends SceneTree
## External driver for both packs. --headless --fixed-fps 60 --script ... --
## --automated [--hidden] [--fx04] [--capture-dir DIR] [--wide]
const Catalog = preload("res://scripts/weapon_tuning.gd")
const Kind = Catalog.Kind
const Weapons = preload("res://scripts/operator_weapons.gd")
const DT := 1.0 / 60.0

class Battle extends "res://scripts/game.gd":
	var step := 0
	var events := []
	func artillery_impact(point: Vector3, normal: Vector3, damage: float, radius: float, rocket := false,
			penetration := 0.0, payload := AsterTurretTuning.Payload.STANDARD, source: Node3D = null) -> void:
		events.append([step, point, normal, damage, radius, rocket, penetration, payload])
		super.artillery_impact(point, normal, damage, radius, rocket, penetration, payload, source)

	func projectile_impact(point: Vector3, normal: Vector3) -> void:
		events.append([step, point, normal])
		super.projectile_impact(point, normal)

var game: Battle
var player: AsterPlayer
var target: AsterBug
var paths := HashingContext.new()
# Ejected brass originates at the visible port. Compare actual projectiles separately.
var projectiles := HashingContext.new()
var checks := 0
var failed := 0
var shots := [0, 0, 0, 0, 0]
var hidden := false
var fx04 := false
var folder := ""
var dims: Vector2i
var saved := 0

func _initialize() -> void:
	RenderingServer.render_loop_enabled = false
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ", game.step, " ", label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-fx04-%d.cfg" % OS.get_process_id())
	hidden = "--hidden" in args
	fx04 = "--fx04" in args
	if "--capture-dir" in args:
		folder = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(folder)
		dims = Vector2i(3440, 1440) if "--wide" in args else Vector2i(1920, 1080)
		root.content_scale_size = dims
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		AsterSettings.graphics_overrides = AsterGraphics.valid_overrides({&"scale": 100})
	seed(723)
	game = Battle.new()
	game.balance = preload("res://scenes/balance.tres").duplicate()
	root.add_child(game)
	current_scene = game
	player = game.player
	# SandFault owns a separate generator. Reproduce the same sand exposure
	# in both runs without changing its real probability or combat behaviour.
	if "fault" in player:
		player.fault.rng.seed = 723
	for node: Node in [game, player, game.assault, game.effects]:
		node.set_physics_process(false)
	for node: Node in [game.ballistics, game.effects, game.dust, game.bug_fx]:
		node.set_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	game.dust._rng.seed = 724
	game.effects._blast_rng.seed = 725
	if hidden:
		player.set_fire_fx_visible(false)
		for node in [game.effects, game.ballistics, game.dust, game.bug_fx]:
			node.hide()
	player.global_position = Vector3(0., AsterTerrain.surface_height(0., 50.) + .025, 50.)
	target = _place_bug(0., 12.)
	for i in 18:
		_place_bug((i % 6 - 2.5) * 3.8, 18. + (i / 6) * 4.2)
	await physics_frame
	await physics_frame
	seed(723)
	paths.start(HashingContext.HASH_SHA256)
	projectiles.start(HashingContext.HASH_SHA256)
	var before := target.hp
	for id in range(Kind.KNIFE):
		var tuning := player.weapons.tunings[id]
		if id == Kind.RIFLE and not "enhanced" in tuning:
			# Preserve the original setup when driving the archived pre-FX04 pack.
			for i in 5:
				tuning.apply_upgrade(Catalog.P.PENETRATION)
				tuning.apply_upgrade(Catalog.P.ACCURACY)
		elif id != Kind.RIFLE:
			player.weapons.issue(id)
		for mode in 2:
			if "enhanced" in tuning:
				tuning.set("enhanced", mode == 1)
			elif id == Kind.LMG and mode == 1:
				for i in 5:
					tuning.apply_upgrade(Catalog.P.RECOIL)
			var aimed := mode == 1
			game.daylight.storm_strength = .86 if id == Kind.LMG and aimed else 0.
			game.daylight.set_clock(384. if aimed else 75., true)
			player.flashlight.visible = aimed
			player.clear_aim()
			_look(target.hit_point())
			player._update_aim(.4, aimed)
			player._shot_timer = 0.
			var count := (22 if aimed else 14) if id == Kind.LMG else 2 if id == Kind.LAUNCHER else 1
			var start := player.magazine
			var initial_reserve := player.reserve
			var label := "%02d-%s-%s" % [1 + id * 2 + mode, Catalog.IDS[id], "ads" if aimed else "hip"]
			for index in count:
				while player._shot_timer > 0.:
					_tick(aimed)
				_look(target.hit_point())
				var prior := game.ballistics._rounds.size()
				player.fire_rifle()
				shots[id] += 1
				_check(game.ballistics._rounds.size() - prior == (9 if id == Kind.SHOTGUN else 1), "one salvo")
				if fx04 and id != Kind.RIFLE:
					var state = player.weapon_view.get("salvo")
					_check(state.visible == (not hidden and not player.scoped()), "jet admission")
					_check(state.active_bore == 0 and state.heat.size() == 1 and state.heat[0] > 0.
						and state._skins.size() == 1, "one hot muzzle")
				_tick(aimed)
				# Capture the launcher before the first impact can obscure the target.
				if index == (0 if id == Kind.LAUNCHER else count - 1):
					await _snap(label)
				if id == Kind.LAUNCHER:
					var reserve := player.reserve
					_check(player.magazine == 0 and player.reload_left > 0., "spent tube starts replacement")
					for frame in ceili(Catalog.RELOAD[id] / DT) + 1:
						if player.reload_left <= 0.:
							break
						player._advance_reload(DT)
						_tick(false)
						if aimed and index == count - 1 and frame == 18:
							await _snap("18-launcher-impact")
					_check(player.magazine == 1 and player.reserve == reserve - 1, "one tube seated")
					player._update_aim(.4, aimed)
			var spent := start - player.magazine
			if id == Kind.LAUNCHER:
				spent += initial_reserve - player.reserve
			_check(spent == count, "ammunition spent")
			if id == Kind.SHOTGUN and not aimed:
				_tick(aimed)
				_check(player.weapon_view._bolt.position.x > .02, "DK-12 bolt recoils after the shot")
				await _snap("11-bolt")
			if id == Kind.LMG and aimed:
				for i in 13:
					_tick(aimed)
				await _snap("12-cool")
			for i in 68:
				_tick(aimed)
			if id == Kind.LAUNCHER:
				# Clear the dust before the next pair.
				for i in 126:
					_tick(aimed)
	_check(target.hp < before, "operator damaged the target")
	_check(game.events.size() >= 4, "launcher impacts")
	print("FX04 FIRE ", shots, " damage=", before - target.hp, " ticks=", game.step)
	game.daylight.storm_strength = 0.
	game.daylight.set_clock(75., true)
	player.flashlight.hide()
	player.clear_aim()
	for pulse: bool in [false, true]:
		player.eye.rotation.x = -.23
		player.weapons.select_grenade()
		player.weapons.throw_grenade()
		var contacts := game.events.size()
		var detonation := -1
		for i in 90:
			if player.weapons.throw_left > 0.:
				player.weapons.advance_throw(DT)
			for node in game.get_children():
				if node is Weapons.Grenade and not node.is_queued_for_deletion():
					node.set_physics_process(false)
					paths.update(var_to_bytes([game.step, node.position, node.velocity]))
					node._physics_process(DT)
			_tick(false)
			if game.events.size() > contacts and detonation < 0:
				detonation = i
				if fx04:
					var gear = game.effects.get("gear")
					_check((gear._impacts[0].age < INF) != hidden and gear._impacts[1].age == INF, "single grenade accent")
			if detonation >= 0 and i == detonation + 7:
				await _snap("14-pulse" if pulse else "13-frag")
		_check(game.events.size() == contacts + 1 and player.tool == 1 and player.weapons.grenades[int(pulse)] == 0, "one explosion, return")
	player.set_tool(AsterPlayer.KNIFE_SLOT)
	target.global_position = player.global_position + Vector3.BACK * 2.24
	target.rotation.y = .42
	await physics_frame
	await physics_frame
	for stab: bool in [false, true]:
		_look(target.hit_point())
		before = target.hp
		player.weapons.strike(stab)
		_check(before > target.hp, "K-9 contact")
		_tick(false)
		if fx04:
			var gear = game.effects.get("gear")
			_check(gear._used == (0 if hidden else 3 if stab else 5), "blade chips")
		for i in 3:
			_tick(false)
		await _snap("16-stab" if stab else "15-cut")
		for i in 28:
			_tick(false)
	player.eye.rotation.x = 1.2
	player.weapons.strike(false)
	_tick(false)
	if fx04:
		_check(game.effects.get("gear")._used == 0, "no chips on miss")
	await _repair()
	await _cover()
	var impacts := HashingContext.new()
	impacts.start(HashingContext.HASH_SHA256)
	impacts.update(var_to_bytes(game.events))
	print("FX04 CONTACTS ", game.events.size(), " ", impacts.finish().hex_encode())
	print("FX04 PROJECTILES ", projectiles.finish().hex_encode())
	print("FX04 PATHS ", game.step, " ", paths.finish().hex_encode())
	print("FX04 END hp=", target.hp, " kills=", game.kills, " rewards=", game.combat_points, " rng=", randi())
	if not folder.is_empty():
		_check(saved == 18, "all frames")
	print("FX04 checks=", checks, " failed=", failed, " frames=", saved)
	current_scene = null
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(15)
	quit(int(failed > 0))

func _place_bug(x: float, distance: float) -> AsterBug:
	var at := Vector3(x, AsterTerrain.surface_height(x, 50. + distance) + .025, 50. + distance)
	var bug := game.assault.spawn_enemy(at, AsterBug.Kind.GROUND)
	bug.set_physics_process(false)
	# Both phases normally inherit get_instance_id(), which changes with the number of FX nodes.
	bug._phase = .5
	bug._stride_phase = .25
	bug._update_pose(DT)
	bug.max_hp = 100000.
	bug.hp = bug.max_hp
	for organ in bug._organs:
		organ.max_hp = bug.max_hp
		organ.hp = bug.max_hp
	return bug

func _look(point: Vector3) -> void:
	player._set_view_kick(0.)
	var axis := player.eye.global_position.direction_to(point)
	player.rotation.y = atan2(-axis.x, -axis.z)
	player.eye.rotation.x = asin(axis.y)

func _tick(aimed: bool) -> void:
	game.step += 1
	paths.update(var_to_bytes([game.step, player.tool, player.magazine, player.reserve, player._shot_timer, target.hp]))
	for bullet in game.ballistics._rounds:
		var end := bullet.point_at(minf(bullet.duration, bullet.flight_age + DT))
		var hit := AsterBallistics.trace(game.get_world_3d(), bullet.position, end, Weapons.MASK, bullet.blast_radius <= 0.)
		if not hit.is_empty() and bullet.blast_radius <= 0. and hit.has("organ"):
			game.events.append([game.step, hit.position, hit.normal, hit.get("organ", -1), bullet.damage])
		var sample := var_to_bytes([bullet.position, bullet.direction, bullet.damage, bullet.penetration, bullet.traveled, bullet.remaining])
		paths.update(sample)
		projectiles.update(sample)
	for casing in game.ballistics._cases:
		paths.update(var_to_bytes([casing.position, casing.velocity, casing.life, casing.audio_pending]))
	player.hit_flash = maxf(0., player.hit_flash - DT)
	player._shot_timer = maxf(-DT, player._shot_timer - DT)
	if player.has_method(&"_advance_recoil"):
		player.call(&"_advance_recoil", DT)
	else:
		# Archived pre-FX04 packs had only the linear return.
		player._recoil = move_toward(player._recoil, 0., DT * .64)
		player._set_view_kick(move_toward(player._view_kick, 0., DT * .24))
	player._firing_visual = maxf(0., player._firing_visual - DT)
	player._gun_flash.visible = player._fire_fx_visible and player._firing_visual > 0.
	player._flash_light.visible = player._gun_flash.visible
	if player._gun_flash.visible:
		var strength := player._firing_visual / player._flash_duration
		player._gun_flash.scale = player._flash_size * lerpf(.62, 1., strength)
		player._flash_light.light_energy = player._flash_energy * strength * strength
	player._bolt_left = maxf(0., player._bolt_left - DT)
	player._update_bolt()
	if player._barrel.heat > 0.:
		var tail := player._barrel.tick(DT)
		var allowed := player._rifle.visible and player._fire_fx_visible
		player._carbine.update_heat(player._visual_heat(), allowed)
		if tail and allowed and player._muzzle_visible():
			game.effects.rifle_gas(player._barrel, player._gun_flash.global_position, -player._rifle_visual.global_basis.z, aimed, true)
	player.weapon_view.advance_fx(DT)
	player._update_aim(DT, aimed)
	game.ballistics.tick(DT)
	game.ballistics._process(DT)
	game.effects._physics_process(DT)
	game.effects._process(DT)
	game.dust.storm(DT, player.eye)
	game.dust._process(DT)
	game.bug_fx._process(DT)

func _repair() -> void:
	player.set_tool(2)
	for site: AsterTurretSite in game.turret_sites:
		if not is_instance_valid(site.turret) or site.service_point.is_finite():
			continue
		for side: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.RIGHT, Vector3.LEFT]:
			player.position = site.position + side * 2.45 + Vector3.UP * .08
			_look(site.turret.attack_position())
			player._update_aim(.4, false)
			player.interaction.refresh()
			if player.interaction.aimed not in [site, site.turret]:
				continue
			site.turret.damage(155., INF)
			var before := site.turret.hp
			for i in 4:
				player.repair_target(DT)
				player.position.x += .005
				_tick(false)
			_check(site.turret.hp > before, "repair credited")
			if fx04:
				var gear = game.effects.get("gear")
				_check(gear._count == int(not hidden), "only successful contacts")
				if not hidden:
					_check(gear._origin.is_equal_approx(player.call("repair_tip")), "moving tip")
			print("FX04 REPAIR ", before, " -> ", site.turret.hp, " ", player.interaction.aimed_point)
			await _snap("17-repair")
			# One full unit of manual repair credit, then check rejection at full health.
			for i in 323:
				player._repair_effect_left = maxf(0., player._repair_effect_left - DT)
				player.repair_target(DT)
				_tick(false)
			_check(game.combat_points == 1 and site.turret.hp == site.turret.max_hp, "repair reward")
			if fx04:
				_check(not game.effects.get("gear").repairing(), "full health releases the beam")
			player.set_tool(1)
			_tick(false)
			if fx04:
				_check(game.effects.get("gear")._used == 0, "stowed tool released")
			return
	_check(false, "repair target")

func _cover() -> void:
	player.weapons.issue(Kind.LMG)
	player.clear_aim()
	player.global_position = game.SPAWN
	player.rotation.y = 0.
	player.eye.rotation.x = 0.
	# Insert a solid between the camera and the sampled muzzle, before retraction.
	var wall := AsterArt.collider(game, Vector3(3., 3., .16), player.eye.to_global(Vector3(0, 0, -.62)), AsterArt.SOLID)
	await physics_frame
	await physics_frame
	player._shot_timer = 0.
	var slot := game.effects._next_fume
	player.fire_rifle()
	if game.ballistics._rounds.is_empty():
		_check(false, "covered launch missing")
		wall.free()
		return
	var bullet := game.ballistics._rounds.back() as AsterBallistics.Round
	var contact := AsterArt.ray(player.get_world_3d(), bullet.position, bullet.position + bullet.direction * .04, AsterArt.SOLID)
	_check(contact.get("collider") == wall and bullet.position.distance_to(player.eye.global_position) > .45
		and absf(bullet.position.distance_to(contact.position) - .016) < .001
		and not player.weapon_view._flash.visible
		and game.effects._next_fume == slot, "shot starts just before cover and suppresses flash and gas")
	if fx04:
		_check(not bullet.get("operator_visible") and not player.weapon_view._light.visible, "no body or light inside cover")
	_tick(false)
	wall.free()
	_check(game.ballistics._rounds.is_empty(), "wall stopped the shot")
	var magazine := player.magazine
	player.magazine = 0
	player._shot_timer = 0.
	player.fire_rifle()
	_check(player.reload_left > 0. and game.ballistics._rounds.is_empty() and not player.weapon_view._flash.visible,
		"empty magazine initiates reload only")
	player.set_tool(2)
	player.magazine = magazine

func _snap(label: String) -> void:
	if folder.is_empty():
		return
	game.hud._update()
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	RenderingServer.force_draw()
	var image := root.get_texture().get_image()
	_check(image != null and image.get_size() == dims and image.save_jpg(folder.path_join(label + ".jpg"), .94) == OK, label)
	saved += 1
