extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")
const RAMP_FOOT := AsterTerrain.FRONT_Z - AsterTerrain.RAMP_START - .48
# The authored cave approaches take about three minutes at ordinary beetle speed.
const CANYON_ROUTE_TEST_TICKS := 230 * 60
var game: Node
var player: AsterPlayer
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred(&"_run")

func _expect(condition: bool, name: String) -> void:
	checks += 1
	if condition:
		print("PASS ", name)
	else:
		failures += 1
		printerr("FAIL ", name)

func _thresher_rank_visible(mount: AsterTurret, path: int, rank: int, expected := true) -> bool:
	var pieces: Array = mount._kit._ranked[path][rank - 1]
	if pieces.is_empty():
		return false
	for piece: MeshInstance3D in pieces:
		if piece.is_visible_in_tree() != expected:
			return false
	return true

func _mount_position(id: StringName) -> Vector3:
	for mount: Dictionary in AsterOutpost.DEFENSE_POSITIONS.data:
		if mount.id == id:
			return Vector3(mount.godot_m[0], mount.godot_m[1], mount.godot_m[2])
	return Vector3.INF

func _frames(count: int) -> void:
	for index in range(count):
		await physics_frame

func _fresh(run_assault := false, full_defenses := true, stinger_fixture := false, vacant_lower_bay := false) -> void:
	if is_instance_valid(game):
		current_scene = null
		game.free()
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.first_storm_delay = Vector2(10000, 10000)
	if full_defenses:
		game.balance.initial_turrets = PackedInt32Array([6, 1 if stinger_fixture else 0, 2, 4])
		game.balance.engineer_initial_count = 0
	elif vacant_lower_bay:
		game.balance.initial_turrets = PackedInt32Array([2])
	root.add_child(game)
	current_scene = game
	player = game.player
	game.assault._rng.seed = 723
	game.assault._flyer_rng.seed = 724
	game.assault.set_physics_process(run_assault)
	await _frames(5)

func _go(point: Vector3, limit: int = 360, crouch := false) -> bool:
	if crouch:
		Input.action_press(&"crouch")
	Input.action_press(&"forward")
	var arrived := false
	for index in range(limit):
		var direction := AsterArt.horizontal(point - player.global_position)
		if direction.length() < 0.23:
			arrived = true
			break
		player.rotation.y = atan2(-direction.x, -direction.z)
		await physics_frame
	Input.action_release(&"forward")
	if crouch:
		Input.action_release(&"crouch")
	await _frames(15)
	if not arrived:
		printerr("PATH ", point, " blocked at ", player.global_position)
	return arrived

func _sand_point(x: float, z: float) -> Vector3:
	return Vector3(x, AsterTerrain.surface_height(x, z) + .065, z)

func _warp(point: Vector3) -> void:
	player.global_position = point
	player.velocity = Vector3.ZERO
	await _frames(3)

func _aim(point: Vector3) -> void:
	var direction := (point - player.eye.global_position).normalized()
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(direction.y)
	await _frames(5)

func _press(action: StringName, frames: int) -> void:
	Input.action_press(action)
	await _frames(frames)
	Input.action_release(action)
	await _frames(3)

func _run() -> void:
	var user_args := OS.get_cmdline_user_args()
	var settings_arg := user_args.find("--settings-file")
	if settings_arg >= 0 and settings_arg + 1 < user_args.size():
		AsterSettings.config_path = user_args[settings_arg + 1]
	if "--artillery-only" in user_args:
		await _fresh(false, false)
		await _autonomous_artillery()
		current_scene = null
		game.queue_free()
		await process_frame
		print("ASTER ARTILLERY ", checks, " checks, ", failures, " failures")
		quit(int(failures > 0))
		return
	await _fresh(false, false)
	await _terminal_layout()
	await _fresh(false, false)
	await _commander_operations()
	await _fresh(false, false)
	await _engineer_construction()
	await _fresh(false, false)
	await _stinger_platforms()
	await _fresh(false, false)
	_stinger_visual_progression()
	await _fresh(false, false)
	await _engineer_production()
	await _fresh(false, false, false, true)
	await _engineer_support()
	await _fresh()
	await _assets_are_live()
	await _fresh()
	await _logistics()
	await _fresh()
	await _rampart_access()
	await _fresh()
	await _weapon_clearance()
	await _fresh()
	await _aim_and_tags()
	await _fresh()
	await _combat_hud()
	await _fresh()
	await _binoculars()
	await _fresh()
	await _player_flashlight()
	await _fresh()
	await _movement()
	await _fresh()
	await _expanded_base()
	await _fresh()
	await _tuning_and_points()
	await _fresh()
	await _economy()
	await _fresh()
	await _warehouse_orders()
	await _fresh()
	await _competing_drones()
	await _fresh(false, true, true)
	await _turret_specialists()
	await _fresh(false, true, true)
	await _specialist_upgrade_paths()
	await _fresh(false, false, true)
	await _special_ammunition()
	await _special_ammunition_combat()
	await _fresh()
	await _oversized_drone_delivery()
	await _fresh()
	await _rifle_tuning_tab()
	await _fresh()
	await _operator_tuning()
	await _fresh()
	await _repair_tuning()
	await _fresh()
	await _daylight_support_and_hospital()
	await _fresh(false, false)
	await _autonomous_artillery()
	await _fresh()
	await _emergency_recovery()
	await _fresh(true)
	await _night_assault_and_storm()
	await _fresh()
	await _turret_sustained_fire()
	await _fresh()
	await _threshers_against_tank()
	await _fresh()
	await _ballistics()
	await _fresh()
	await _creature_combat()
	await _fresh()
	await _player_aggro()
	await _fresh()
	await _flying_bugs()
	await _fresh()
	await _wall_stages()
	await _fresh()
	await _gate_and_mountain()
	await _fresh(true)
	await _continuous_siege()
	await _fresh()
	await _mountain_routes()
	await _fresh()
	await _rocks_on_the_approach()
	await _fresh(true)
	await _cap_and_replacements()
	await _fresh(true)
	await _spacing()
	await _fresh(true)
	await _screen_when_scouting()
	await _fresh()
	await _turret_visibility()
	await _fresh(false, false)
	await _bastion_flanks()
	await _fresh()
	await _turret_barrel_visibility()
	await _fresh()
	await _navigation()
	await _fresh()
	await _respawn()
	await _main_menu_flow()
	current_scene.queue_free()
	# Fixed-step tests can exit before the audio thread releases its voices.
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER CHECKS ", checks - failures, "/", checks)
	quit(0 if failures == 0 else 1)

func _assets_are_live() -> void:
	var carbine := player._rifle_visual.get_node("carbine") as MeshInstance3D
	var magazine := player._rifle_magazine.get_node("MagazineMesh") as MeshInstance3D
	var bolt := player._bolt.get_node("BoltMesh") as MeshInstance3D
	var trim := player._rifle_visual.get_node("OpenTrim") as MeshInstance3D
	var triangles := carbine.mesh.get_faces()
	triangles.append_array(trim.mesh.get_faces())
	var total_faces := triangles.size() + magazine.mesh.get_faces().size() + bolt.mesh.get_faces().size()
	_expect(total_faces == 181472 * 3 and carbine.layers == AsterModels.VIEWMODEL_LAYER and not player._rifle.has_node("carbine"),
		"first-person rig draws all approved Aster-02 geometry and uses only the new body")
	var mapped := true
	var indicator_surfaces := 0
	for part: MeshInstance3D in [carbine, trim, magazine, bolt]:
		for index in range(part.mesh.get_surface_count()):
			var finish := part.mesh.surface_get_material(index) as StandardMaterial3D
			var tangent: PackedFloat32Array = part.mesh.surface_get_arrays(index)[Mesh.ARRAY_TANGENT]
			mapped = (mapped and finish.albedo_texture != null and finish.albedo_texture.get_size() == Vector2(4096, 2048)
				and finish.normal_enabled and finish.roughness_texture != null and finish.metallic_texture != null
				and not tangent.is_empty())
			indicator_surfaces += int(finish.emission_enabled)
	_expect(mapped and indicator_surfaces == 1, "Aster-02 retains its atlases, tangents and separate emissive indicators")
	_expect(player._rifle_magazine.get_parent() == carbine.get_parent() and player._bolt.get_parent() == carbine.get_parent()
		and player._support_hand.get_parent() == carbine.get_parent(), "magazine, bolt and support hand are independent parts of the carbine rig")
	var grip := player._rifle_visual.get_node("carbine_grip") as MeshInstance3D
	_expect(grip.layers == AsterModels.VIEWMODEL_LAYER and grip.position == AsterPlayer.FIRING_GRIP, "the firing hand mounts separately to the new carbine")
	var clear_sight := true
	var into_mesh := carbine.transform.affine_inverse()
	var sight_y := AsterPlayer.SIGHT_HEIGHT - AsterPlayer.CARBINE_SIGHT_LIFT
	var sight_from := into_mesh * Vector3(0, sight_y, 0.55)
	var sight_to := into_mesh * Vector3(0, sight_y, -1.05)
	for index in range(0, triangles.size(), 3):
		if Geometry3D.segment_intersects_triangle(sight_from, sight_to, triangles[index], triangles[index + 1], triangles[index + 2]) != null:
			clear_sight = false
			break
	_expect(clear_sight and carbine.scale.is_equal_approx(Vector3.ONE * AsterCarbineModel.SCALE),
		"the optic leaves the center clear at the authored uniform scale")
	var flash := player._gun_flash
	var flash_material := flash.mesh.surface_get_material(0) as StandardMaterial3D
	_expect(flash.position == AsterPlayer.MUZZLE and flash.get_aabb().end.z <= 0.0 and not flash_material.no_depth_test,
		"rifle flash geometry stays in front of the muzzle and is occluded by the weapon")
	var mount: AsterTurret = game.turrets[0]
	var head: Node3D = mount.get("_head")
	var elevation: Node3D = mount.get("_elevation")
	_expect(head.has_node("turret_head") and mount._visual_elevation.has_node("thresher_mount")
		and mount._visual_elevation.get_parent() == head and mount._visual_carriage.get_parent() == mount._visual_elevation
		and mount._carriage.get_parent() == elevation and elevation.get_parent() == head, "new turret meshes follow independent aim pivots")
	var turret_mesh: MeshInstance3D = head.get_node("turret_head")
	var textured := false
	var emissive := false
	for surface in range(turret_mesh.mesh.get_surface_count()):
		var finish := turret_mesh.mesh.surface_get_material(surface) as StandardMaterial3D
		if finish == null:
			continue
		textured = textured or (finish.albedo_texture != null and finish.normal_enabled and finish.ao_enabled
			and finish.roughness_texture != null and finish.metallic_texture != null)
		emissive = emissive or finish.emission_enabled
	_expect(textured and emissive, "turret armor has PBR textures and the optics retain emission on the moving head")
	var left: MeshInstance3D = mount._barrels[0]
	var right: MeshInstance3D = mount._barrels[1]
	var barrels_aligned := left.get_aabb().end.x < 0.0 and right.get_aabb().position.x > 0.0
	for index in range(mount._barrels.size()):
		var barrel := mount._barrels[index]
		var bounds := barrel.get_aabb()
		var tip := barrel.to_global(Vector3(bounds.get_center().x, 0.0, bounds.position.z))
		var flash_origin := mount._carriage.to_global(mount._visual_muzzle(-1.0 if index == 0 else 1.0))
		barrels_aligned = barrels_aligned and barrel.get_parent() == mount._visual_carriage and tip.distance_to(flash_origin) < .015
	_expect(barrels_aligned, "both independent Thresher barrels align with their muzzle positions")
	_expect(mount._kit._mounted_box.visible and _thresher_rank_visible(mount, AsterTurretTuning.Path.CAPACITY, 1, false),
		"a stock turret shows its mounted ammunition cartridge with no reserve armor installed")
	var wall: AsterStructure = game.walls[0]
	var body: Node3D = wall.get("_body_visual")
	_expect(body.has_node("MainWall01") and game.get_node_or_null("RedCanyonFortress/R5/R5Depot_Room") is MeshInstance3D
		and game.get_node_or_null("RedCanyonFortress/BridgeConsoles") is MeshInstance3D, "authored Red Canyon wall, depot and terminal use imported meshes in the real scene")
	var actor: AsterBug = game.assault.spawn_enemy(Vector3(-6, 0.05, 29))
	var shell: MeshInstance3D = actor.get("_shell")
	var legs: Array = actor.get("_legs")
	_expect(legs.size() == 6 and legs[0].has_node("claw_left") and legs[3].has_node("claw_right")
		and legs[1].has_node("leg_left") and legs[5].has_node("leg_right"),
		"insect attaches four stride legs and two separate foreclaws")
	var finish := shell.mesh.surface_get_material(0) as StandardMaterial3D
	var stinger := actor._sting.get_node("bug_sting") as MeshInstance3D
	var stinger_finish := stinger.mesh.surface_get_material(0) as StandardMaterial3D
	_expect(shell.mesh.get_surface_count() == 1 and finish.albedo_texture != null
		and finish.normal_enabled and finish.ao_enabled and not finish.emission_enabled
		and actor._jaws.size() == 2 and stinger_finish == finish and actor._tail.has_node("bug_tail"),
		"the beetle has baked dielectric chitin, movable jaws and an armored two-part tail")
	var environment := actor.get_world_3d().environment
	_expect(environment.sky.sky_material is ShaderMaterial and AsterModels.floor_finish().normal_texture == AsterModels.CANYON_GRAVEL_NORMAL, "scene uses the daylight sky and textured canyon ground")
	await _frames(2)
	_expect(actor._tail.rotation.length_squared() > 0.0 and absf(actor._sting.rotation.x) > 0.0, "the lower and upper tail articulate during the bug's movement")

func _logistics() -> void:
	_expect(game.turrets.size() == 12 and game.dreadnoughts.is_empty() and game.walls.size() == 14
		and game.assault.enemies.is_empty(), "startup: both defense lines and twelve armed automatic sites")
	var has_ramp_sign := false
	for label: Label3D in game.find_children("*", "Label3D", true, false):
		has_ramp_sign = has_ramp_sign or (label.global_position.z >= 3.5 and "ПЛОЩАДКА" in label.text.to_upper())
	_expect(not has_ramp_sign, "the two ramps remain without platform signs")
	_expect(root.get_camera_3d() == player.eye, "first-person camera is active")
	await _frames(16)
	var rack: Vector3 = game.supply.global_position
	var landing := rack + Vector3.BACK * 2.35
	_expect(await _go(landing) and absf(player.global_position.y - rack.y) < .12,
		"the player can walk from spawn to the depot entrance")
	_expect(await _go(Vector3(1.56, 7.02, -8.0)), "the player can walk through the open depot door")
	var normal_speed := player.move_speed()
	player.reserve = 0
	var magazine_before := player.magazine
	await _frames(4)
	_expect(player.reserve == game.balance.rifle_reserve and player.magazine == magazine_before, "supply fills rifle reserve only")
	await _press(&"interact", 4)
	_expect(is_equal_approx(player.move_speed(), normal_speed), "the ammunition supply no longer gives the operator cargo")
	await _press(&"fire", 5)
	_expect(player.magazine == magazine_before - 1, "rifle works at the supply rack")
	await _press(&"reload", 85)
	_expect(player.magazine == game.balance.rifle_magazine, "rifle reload works")
	var right: AsterTurret = game.turrets[1]
	_expect(right.site.get_node_or_null("ServicePoint") == null and not right.direct_ramp,
		"the low wall turret is serviced directly from the deck")
	await _warp(right.global_position + Vector3(0, .04, -.87))
	await _aim(right.attack_position())
	right.damage(32, INF)
	var damaged := right.hp
	player.set_tool(2)
	await _press(&"fire", 9)
	_expect(right.hp > damaged, "the repair tool restores the outer turret from the deck")
	right.rounds = right.capacity()
	await _press(&"interact", 246)
	_expect(right.rounds == right.capacity() and right.has_box and right._kit._mounted_box.visible, "holding E cannot unload the mounted cartridge")

func _hold_fire(allowed: AsterTurret = null) -> void:
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	for turret: AsterTurret in game.turrets:
		if turret != allowed:
			turret.rounds = 0

func _special_ammunition() -> void:
	const Type = AsterTurretTuning.Type
	const Path = AsterTurretTuning.Path.SPECIAL_AMMO
	const Payload = AsterTurretTuning.Payload
	_hold_fire()
	var stock: int = game.warehouse.stock(AsterSupply.Ammo.STINGER)
	await _reach_tuning()
	var panel: AsterTuningPanel = game.hud._tuning
	game.combat_points = 9999
	panel.refresh()
	var thresher: AsterTurretTuning = game.turret_tunings[Type.THRESHER]
	_expect(panel.card_for(thresher, Path).visible and panel.card_for(thresher, Path).button.disabled and not game.purchase_tuning(thresher, Path),
		"the special ammo card is visible but the 10000 combat point cost is enforced")
	game.combat_points = 50000
	var queued := true
	for type in range(Type.size()):
		var tuning: AsterTurretTuning = game.turret_tunings[type]
		panel.select_armory(type)
		queued = queued and panel.card_for(tuning, Path).button.text == "Приобрести · 10 000 БО" and panel.card_for(tuning, Path)._time.text.ends_with("15 с")
		panel.card_for(tuning, Path).button.pressed.emit()
		queued = queued and tuning.upgrade_level(Path) == 0 and tuning.level_cap(Path) == 1 \
			and tuning.payload() == Payload.STANDARD and tuning.remaining(Path) == 15.0 and not game.purchase_tuning(tuning, Path)
	_expect(queued and game.combat_points == 0, "five independent technologies charge once each and stay inactive while installing")
	panel.select_armory(Type.DREADNOUGHT)
	var support: AsterTurretTuning = game.turret_tunings[Type.DREADNOUGHT]
	_expect(panel.card_for(support, Path).button.disabled and support.payload() == Payload.STANDARD and not game.purchase_tuning(support, Path),
		"the shared HE module is locked while installing")
	game.set_tuning(false)
	await _frames(904)
	var ready := true
	for type in range(Type.size()):
		var tuning: AsterTurretTuning = game.turret_tunings[type]
		ready = ready and tuning.payload() == AsterTurretTuning.SPECIAL_PAYLOADS[type] and not tuning.queue_upgrade(Path)
	var dragonfly: AsterTurret = game.get_node("DRAGONFLY_03").turret
	var frag := dragonfly.find_child("rank_frag_1_magazine", true, false) as MeshInstance3D
	var standard := dragonfly.find_child("rank_frag_0_magazine", true, false) as MeshInstance3D
	_expect(ready and _thresher_rank_visible(game.turrets[0], Path, 1) and frag != null and frag.is_visible_in_tree()
		and standard != null and not standard.is_visible_in_tree(),
		"all five upgrades finish after the timer and show special ammunition markings on compatible turrets")
	game.command_points = 5000
	panel = await _construction_terminal()
	var site: AsterTurretSite = game.get_node("STINGER_01")
	var ordered: bool = game.purchase_site(site.slot)
	game.set_tuning(false)
	site.repair(game.balance.construction_work[site.type])
	var turret := site.turret
	var ap := turret._stinger_magazine.get_node_or_null(^"rank_ap_1_magazine") as MeshInstance3D if is_instance_valid(turret) else null
	_expect(ordered and ap != null and ap.is_visible_in_tree() and turret.tuning.payload() == Payload.PIERCING
		and turret.tuning.type == Type.STINGER and game.warehouse.stock(AsterSupply.Ammo.STINGER) == stock,
		"a newly built Stinger inherits special ammo and uses the same warehouse caliber")

func _special_ammunition_combat() -> void:
	const Type = AsterTurretTuning.Type
	const Payload = AsterTurretTuning.Payload
	_hold_fire()
	var point := Vector3(0, 8, 41)
	var scorched := _ammo_target(point, AsterBug.Kind.GROUND)
	_fire_ammo_test(scorched.hit_point(), Type.THRESHER)
	await _frames(7)
	var hit_hp := scorched.hp
	_expect(hit_hp < 500.0 and scorched._burn_left > 0.0, "a special Thresher projectile penetrates and ignites a bug")
	scorched._tick_burn(0.25)
	scorched.ignite()
	scorched._tick_burn(0.25)
	_expect(is_equal_approx(scorched.hp, hit_hp - game.balance.incendiary_tick_damage), "a repeat hit refreshes burn without stacking or delaying its next tick")
	var burn_ticks := roundi(game.balance.incendiary_duration / game.balance.incendiary_tick_period)
	for index in range(burn_ticks):
		scorched._tick_burn(game.balance.incendiary_tick_period)
	_expect(scorched._burn_left == 0.0 and is_equal_approx(scorched.hp, hit_hp - burn_ticks * game.balance.incendiary_tick_damage),
		"burn expires and deals its configured damage over time")
	scorched.damage(scorched.hp, Vector3.INF, Vector3.UP, INF)
	var armored: AsterBug = game.assault.spawn_enemy(point, AsterBug.Kind.TANK)
	armored.hp = 500.0
	armored.set_physics_process(false)
	await _frames(3)
	game.ballistics.fire(armored.hit_point() + Vector3.UP * 5.0, Vector3.DOWN, 7.0, 83.0,
		true, Vector3.ZERO, Vector3.ZERO, 0.0, true, game.balance.turret_penetration[Type.STINGER])
	await _frames(7)
	var base_damage := 500.0 - armored.hp
	_fire_ammo_test(armored.hit_point(), Type.STINGER)
	await _frames(7)
	var piercing_damage := 500.0 - base_damage - armored.hp
	_expect(base_damage > 0.0 and base_damage < 83.0 and is_equal_approx(piercing_damage, 83.0),
		"armor-piercing Stinger rounds defeat the stock Tank's dorsal armor (%.1f → %.1f)" % [base_damage, piercing_damage])
	_fire_ammo_test(armored.hit_point(), Type.THRESHER, false)
	var round: AsterBallistics.Round = game.ballistics._rounds.back()
	_expect(round.payload == Payload.STANDARD and is_equal_approx(round.penetration, game.balance.rifle_penetration),
		"the player's rifle keeps ordinary rounds after turret upgrades")
	await _frames(7)
	armored.damage(armored.hp, Vector3.INF, Vector3.UP, INF)

	var primary := _ammo_target(point, AsterBug.Kind.FLYER)
	var neighbor := _ammo_target(point + Vector3.FORWARD * 2.0, AsterBug.Kind.FLYER)
	var ground := _ammo_target(point + Vector3.LEFT * 1.9, AsterBug.Kind.GROUND)
	var far := _ammo_target(point + Vector3.RIGHT * 5.0, AsterBug.Kind.FLYER)
	var sheltered := _ammo_target(point + Vector3.BACK * 2.1, AsterBug.Kind.FLYER)
	AsterArt.collider(game, Vector3(1.1, 2.0, 0.40), point + Vector3.BACK + Vector3.UP * 0.65, AsterArt.SOLID)
	await _frames(4)
	_fire_ammo_test(primary.hit_point(), Type.DRAGONFLY)
	await _frames(7)
	_expect(primary.hp == 417.0 and neighbor.hp < 500.0 and ground.hp == 500.0 and far.hp == 500.0 and sheltered.hp == 500.0,
		"flak hits the main bug once and splashes only nearby unobstructed flying bugs")

	var rocket_point := Vector3(0, AsterTerrain.surface_height(0.0, 60.0) + 0.25, 60.0)
	var outer := _ammo_target(rocket_point + Vector3.RIGHT * 5.15, AsterBug.Kind.GROUND)
	var core_hp: float = game.core.hp
	_expect(game.fire_rocket(rocket_point + Vector3.FORWARD * 7.0 + Vector3.UP * 2.0, rocket_point, 83.0),
		"a Bulba launches a cluster rocket through the ordinary ballistic launcher")
	var rocket: AsterBallistics.Round = game.ballistics._rounds.back()
	_expect(rocket.payload == Payload.CLUSTER and is_equal_approx(rocket.blast_radius, game.turret_tunings[Type.BULBA].stat(AsterTurretTuning.BulbaPath.BLAST_RADIUS) * game.balance.cluster_radius_factor),
		"the rocket carries the wider blast radius in flight")
	await _frames(105)
	_expect(outer.hp < 500.0 and game.core.hp == core_hp, "the cluster blast damages beyond the stock radius with friendly fire disabled")

func _ammo_target(point: Vector3, kind: AsterBug.Kind) -> AsterBug:
	var bug: AsterBug = game.assault.spawn_enemy(point, kind)
	bug.hp = 500.0
	var unarmored := PackedFloat32Array()
	unarmored.resize(bug._zone_armor.size())
	bug._zone_armor = unarmored
	bug.set_physics_process(false)
	return bug

func _fire_ammo_test(point: Vector3, type: AsterTurretTuning.Type, heavy := true) -> void:
	var origin := point + Vector3.UP * 5.0
	game.fire_round(origin, Vector3.DOWN, 7.0, 83.0, heavy, origin, Vector3.RIGHT, type)

func _rampart_access() -> void:
	var world := player.get_world_3d()
	var observed: Array[Vector3] = []
	for index in range(AsterCanyonFortress.THRESHER_BAYS.size()):
		var turret: AsterTurret = game.turrets[index]
		var at := _mount_position("THRESHER_%02d" % (index + 1))
		var mount := AsterArt.ray(world, at + Vector3.UP * .20, at - Vector3.UP * .20, AsterArt.SOLID)
		_expect(turret in turret.wall.mounted_turrets and turret.global_position.is_equal_approx(at)
			and not mount.is_empty() and AsterArt.hit_target(mount.collider) == turret.wall,
			turret.title + " is mounted on its recessed lower wall socket")
		observed.append(turret.global_position)
	_expect(observed.size() == 6 and observed[0].z != observed[1].z, "six authored mounts follow the staggered lower line")
	var left: AsterTurret = game.turrets[2]
	left.destroy()
	_expect(left.repair(left.max_hp) and not left.rebuilding and left.rounds == 0, "outer turret can be rebuilt on an intact wall")
	_expect(game.ammo_fleet.drones.size() == 2, "rebuilding does not create or replace fleet drones")
	for flight: Array in AsterCanyonFortress.FORTRESS_STAIR_FLIGHTS:
		var top := AsterRedCanyon.authored(flight[1]) + Vector3.FORWARD * .38
		var lower := AsterRedCanyon.authored(flight[0]) + Vector3.BACK * .17
		await _warp(top + Vector3.UP * .12)
		await _frames(6)
		_expect(await _sprint_march(lower, 1.0), "the facade march at %.0f runs down to the lower deck" % top.x)
		await _warp(lower + Vector3.UP * .12)
		await _frames(6)
		_expect(await _sprint_march(top, -1.0), "the facade march at %.0f runs back up without jumping" % top.x)

func _sprint_march(target: Vector3, direction: float) -> bool:
	Input.action_press(&"forward")
	Input.action_press(&"sprint")
	player.rotation.y = PI if direction > 0.0 else 0.0
	var contact := true
	var crossed := false
	var sprint_frames := 0
	for frame in range(120):
		await physics_frame
		sprint_frames += int(player.sprinting)
		contact = contact and player.is_on_floor()
		if (player.global_position.z - target.z) * direction > -.15:
			crossed = true
			break
	Input.action_release(&"sprint")
	Input.action_release(&"forward")
	return crossed and contact and sprint_frames >= 22 and absf(player.global_position.y - target.y) < .15

func _weapon_clearance() -> void:
	_hold_fire()
	var world := player.get_world_3d()
	await _warp(_sand_point(0.0, 26.0))
	await _aim(player.eye.global_position + Vector3.FORWARD * 8.0)
	var free_muzzle := player._rifle.to_global(AsterPlayer.MUZZLE)
	var barrier := AsterArt.collider(game, Vector3(2.0, 3.20, .16), player.global_position + Vector3(0, 1.60, -.53), AsterArt.SOLID)
	await _frames(5)
	var tucked := player._rifle.to_global(AsterPlayer.MUZZLE)
	_expect(player._weapon_retract > .35 and tucked.z > barrier.global_position.z + .08
		and AsterArt.ray(world, player.eye.global_position, tucked, AsterArt.SOLID).is_empty(),
		"near cover retracts the visible rifle before the muzzle goes inside")
	var target: AsterBug = game.assault.spawn_enemy(_sand_point(0.0, 22.7))
	target.set_physics_process(false)
	var health := target.hp
	player.fire_rifle()
	await _frames(12)
	_expect(target.hp == health and game.ballistics._rounds.is_empty(), "tucking the gun never lets a shot bypass solid cover")
	barrier.queue_free()
	await _frames(30)
	_expect(player._weapon_retract == 0.0 and player._rifle.to_global(AsterPlayer.MUZZLE).distance_to(free_muzzle) < .08,
		"the rifle smoothly returns to its normal firing position in the open")

func _aim_and_tags() -> void:
	_expect(ProjectSettings.get_setting("display/window/size/mode") == DisplayServer.WINDOW_MODE_FULLSCREEN, "the launcher enters the fullscreen desktop before restoring saved display settings")
	_expect(root.content_scale_mode == Window.CONTENT_SCALE_MODE_CANVAS_ITEMS and root.content_scale_size == Vector2i(1920, 1080), "the 1080p layout reference keeps a native window-sized render target")
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await _frames(5)
	_expect(player.aim_amount > 0.0 and player.aim_amount < 1.0 and player.eye.fov < game.balance.hip_fov, "right mouse starts a gradual sight transition")
	await _frames(13)
	var viewmodel: Node3D = player.get("_weapon_slot")
	_expect(is_equal_approx(player.eye.fov, game.balance.aim_fov) and absf(viewmodel.position.x) < 0.001, "held aim centers the optic and narrows camera FOV")
	var previous_yaw := player.rotation.y
	player.look(Vector2(30, 0))
	_expect(is_equal_approx(previous_yaw - player.rotation.y, player.sensitivity * 30.0 * game.balance.aim_sensitivity_factor), "mouse look applies aim sensitivity")
	_expect(is_equal_approx(player.move_speed(), game.balance.player_speed * game.balance.aim_speed_factor), "aiming slows movement")
	var previous_ammo := player.magazine
	await _press(&"fire", 5)
	_expect(player.magazine == previous_ammo - 1 and player.aim_amount == 1.0, "left mouse fires while right mouse stays held")
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await _frames(14)
	_expect(is_equal_approx(player.eye.fov, game.balance.hip_fov) and is_equal_approx(viewmodel.position.x, AsterPlayer.HIP_POSITION.x), "release returns to normal FOV and weapon pose")
	Input.action_press(&"aim")
	await _frames(14)
	await _press(&"repair", 2)
	_expect(player.tool == 2 and player.aim_amount == 0.0 and is_equal_approx(player.eye.fov, game.balance.hip_fov), "repair tool never zooms while aim is held")
	await _press(&"rifle", 2)
	await _frames(14)
	await _press(&"reload", 2)
	await _frames(14)
	_expect(player.reload_left > 0.0 and player.aim_amount == 0.0, "reload lowers a raised optic")
	Input.action_release(&"aim")
	await _frames(19)
	_expect(player._rifle_magazine.position.y < AsterPlayer.MAGAZINE_SEAT.y - 0.10 and player._support_hand.position.distance_to(AsterPlayer.SUPPORT_GRIP) > 0.18 and viewmodel.rotation.z > 0.20, "reload tilts the carbine while the off hand removes the magazine")
	await _frames(41)
	_expect(player.reload_left == 0.0 and player.magazine == game.balance.rifle_magazine and player._rifle_magazine.position.is_equal_approx(AsterPlayer.MAGAZINE_SEAT) and player._support_hand.position.is_equal_approx(AsterPlayer.SUPPORT_GRIP), "reload reseats the magazine and returns the off hand to the grip")

	var wall: AsterStructure = game.walls[0]
	var tower: AsterTurret = game.turrets[0]
	_expect(wall.find_children("*", "Sprite3D", true, false).is_empty() and tower.find_children("*", "Sprite3D", true, false).is_empty(),
		"wall and turret condition has no floating meters")
	wall.damage(wall.max_hp * 0.5, INF)
	tower.damage(tower.max_hp * 0.6, INF)
	tower.rounds = int(game.balance.turret_capacity * 0.25)
	await _frames(3)
	var layers: Node3D = tower._kit._round_layers[0]
	_expect(wall.damage_stage == 2 and tower._damage_heavy.visible and layers.get_child(1).visible and not layers.get_child(2).visible,
		"damage marks the wall and turret, and cartridges thin out as their ammunition drops")
	wall.damage(wall.hp, INF)
	tower.destroy()
	await _frames(3)
	_expect(not wall.blocking and tower._wreck.visible and not tower._complete.visible, "destroyed defenses leave damaged models")

func _top_center_clear() -> bool:
	var hud: AsterHUD = game.hud
	var center := Rect2(hud.size.x * 0.5 - 240, 0, 480, 128)
	for panel in hud.get_children():
		if panel is PanelContainer and panel.is_visible_in_tree() and panel.get_rect().intersects(center):
			return false
	return true

func _combat_hud() -> void:
	var hud: AsterHUD = game.hud
	var kind := AsterBug.Kind.GROUND
	var count: int = game.balance.kill_bonus_interval
	var reward: Vector2i = game.balance.kill_reward(kind) * count * 9 / 4
	for index in range(count):
		game.assault.bug_defeated.emit(Vector3.ZERO, kind, player)
	game.notify("Уведомление о погоде")
	await _frames(7)
	_expect(hud._kill_line.visible and "×%d" % count in hud._kill_line.text
		and "+%d БО" % reward.x in hud._kill_line.text
		and "+%d БО" % game.balance.kill_bonus_combat_points in hud._bonus_line.text
		and "+%d КО" % game.balance.kill_bonus_command_points in hud._bonus_line.text
		and game.command_points == reward.y + game.balance.kill_bonus_command_points
		and game.combat_points == reward.x + game.balance.kill_bonus_combat_points, "kill bursts and the ten-kill bonus appear as separate HUD lines with the actual points")
	game.assault.bug_defeated.emit(Vector3.ZERO, kind, game.turrets[0])
	_expect(hud._kill_rows.size() == 5 and hud._kill_feed.get_parent() == hud
		and hud._kill_rows[0].text == "Т-1 / 1 Молотилка → Обычный жук" and hud._kill_rows[1].text == "Игрок → Обычный жук"
		and hud._kill_count == count, "the unboxed five-row log uses text arrows and keeps turret kills out of the reticle feed")
	_expect(hud._feed.offset_top > 0.0 and hud._feed.anchor_top == 0.5 and hud._feed.get_parent() == hud
		and hud._event_lines[0].visible, "the unboxed feed is below the crosshair and can show another event alongside kill rewards")
	player.damage(player.max_hp * 0.80, INF)
	await _frames(7)
	_expect(hud._health.get_parent().get_parent() == hud._rifle.get_parent()
		and is_equal_approx(hud._health_bar.value, player.hp) and hud._health_fill.bg_color == AsterHUD.DANGER
		and "×%d" % game.points in hud._respawns.text, "low health updates the bar by the ammo count while respawns have their own counter")
	var settled := player.reticle_gap()
	await _press(&"fire", 2)
	var firing := player.reticle_gap()
	await _frames(30)
	Input.action_press(&"forward")
	await _frames(14)
	var moving := player.reticle_gap()
	Input.action_release(&"forward")
	await _frames(18)
	Input.action_press(&"crouch")
	await _frames(12)
	_expect(firing > settled and moving > settled and player.reticle_gap() < settled,
		"the dynamic rifle reticle expands under fire and movement and tightens on a crouch")
	Input.action_release(&"crouch")
	await _frames(220)
	_expect(not hud._kill_line.visible and not hud._bonus_line.visible and not hud._event_lines[0].visible,
		"the combat feed clears expired events")

func _binoculars() -> void:
	var binding := InputMap.action_get_events(&"binoculars")
	_expect(binding[0].physical_keycode == KEY_5, "binoculars are bound to 5")
	await _press(&"binoculars", 2)
	var fov_ratio := tan(deg_to_rad(game.balance.hip_fov * 0.5)) / tan(deg_to_rad(player.eye.fov * 0.5))
	_expect(player.tool == AsterPlayer.BINOCULAR_SLOT and is_equal_approx(fov_ratio, 1.0) and not game.hud._binocular_mask.visible
		and player._binoculars.is_visible_in_tree() and not (player._rifle.visible or player._repair_tool.visible),
		"binoculars start in the operator's hands without zoom, mask or other tools")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	for magnification in [2, 4, 8, 16, 1, 2, 4]:
		click.pressed = true
		Input.parse_input_event(click)
		Input.flush_buffered_events()
		await _frames(8)
		var ratio := tan(deg_to_rad(game.balance.hip_fov * .5)) / tan(deg_to_rad(player.eye.fov * .5))
		_expect(player.binocular_magnification() == magnification and is_equal_approx(ratio, float(magnification)),
			"each new left click cycles zoom once, including a held press")
		_expect(game.hud._binocular_mask.visible == (magnification > 1) and player._binoculars.is_visible_in_tree() == (magnification == 1)
			and player.tool == AsterPlayer.BINOCULAR_SLOT, "only the selected optics or the lowered binoculars are visible")
		var yaw := player.rotation.y
		player.look(Vector2(50, 0))
		_expect(is_equal_approx(yaw - player.rotation.y, player.sensitivity * 50 / magnification), "mouse sensitivity tracks magnification")
		player.rotation.y = yaw
		click.pressed = false
		Input.parse_input_event(click)
		Input.flush_buffered_events()
		await _frames(2)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	Input.parse_input_event(wheel)
	Input.flush_buffered_events()
	await _frames(2)
	_expect(player.binocular_magnification() == 4, "scrolling no longer changes the binocular zoom")
	var rounds := player.magazine
	Input.action_press(&"fire")
	await _frames(6)
	await _press(&"binoculars", 2)
	await _frames(6)
	_expect(player.tool == 1 and player.magazine == rounds and is_equal_approx(player.eye.fov, game.balance.hip_fov),
		"binoculars cannot fire and a held click cannot cause a shot when switching back")
	Input.action_release(&"fire")
	await _frames(3)
	await _press(&"fire", 3)
	_expect(player.magazine == rounds - 1, "the rifle can fire as usual after lowering the binoculars")
	await _press(&"binoculars", 2)
	_expect(player.binocular_magnification() == 1 and player._binoculars.visible, "equipping binoculars again starts with the optics lowered")

func _player_flashlight() -> void:
	var binding := InputMap.action_get_events(&"flashlight")[0] as InputEventKey
	var lamp := player.flashlight
	_expect(binding.physical_keycode == KEY_L and not lamp.visible and lamp.get_parent() == player.eye
		and lamp.shadow_enabled, "the flashlight starts off, points with the camera and is bound to L")
	await _press(&"flashlight", 8)
	_expect(lamp.visible, "holding L toggles the flashlight on once")
	await _press(&"binoculars", 2)
	_expect(lamp.visible and player.tool == AsterPlayer.BINOCULAR_SLOT, "the beam stays on when switching to binoculars")
	await _press(&"flashlight", 2)
	_expect(not lamp.visible, "a new press of L switches the flashlight off")
	await _press(&"flashlight", 2)
	player.damage(INF, INF)
	_expect(not player.alive and not lamp.visible, "the flashlight switches off when the operator dies")

func _movement() -> void:
	_expect(player.magazine == 100 and player.reserve == 500, "rifle begins with a 100-round magazine and 500 reserve")
	var controls := InputMap.action_get_events(&"crouch")
	var shift := InputMap.action_get_events(&"sprint")
	_expect(controls[0].physical_keycode == KEY_CTRL and shift[0].physical_keycode == KEY_SHIFT, "Ctrl and Shift are bound to the new movement controls")
	Input.action_press(&"sprint")
	Input.action_press(&"forward")
	await _frames(28)
	var stride := AsterArt.horizontal(player.velocity).length()
	_expect(player.sprinting and stride > game.balance.player_speed * 1.4, "forward sprint accelerates the physical player")
	Input.action_press(&"aim")
	await _frames(12)
	_expect(not player.sprinting and player.aim_amount > 0.9, "aiming cancels sprint")
	Input.action_release(&"aim")
	Input.action_release(&"sprint")
	Input.action_release(&"forward")
	await _warp(game.SPAWN + Vector3(0.0, .04, -1.60))
	Input.action_press(&"crouch")
	await _frames(17)
	var body: CollisionShape3D = player.get("_body_collision")
	var shape: CapsuleShape3D = body.shape
	_expect(player.crouching and is_equal_approx(player.eye.position.y, AsterPlayer.CROUCH_EYE) and is_equal_approx(shape.height, AsterPlayer.CROUCH_HEIGHT), "holding Ctrl lowers both camera and collision capsule")
	_expect(is_equal_approx(player.move_speed(), game.balance.player_speed * game.balance.crouch_speed_factor), "crouch reduces walking speed")
	var magazine := player.magazine
	await _press(&"fire", 3)
	_expect(player.crouching and player.aim_amount == 0.0 and player.magazine == magazine - 1, "left-click shoots with Ctrl held without raising the sights")
	var ceiling := AsterArt.collider(game, Vector3(2.3, 0.21, 2.3), player.global_position + Vector3.UP * 1.42, AsterArt.SOLID)
	await _frames(4)
	Input.action_release(&"crouch")
	await _frames(18)
	_expect(player.crouching, "player cannot stand up inside a low ceiling")
	ceiling.queue_free()
	await _frames(18)
	_expect(not player.crouching and is_equal_approx(player.eye.position.y, AsterPlayer.STAND_EYE), "clearing the ceiling restores standing")

func _expanded_base() -> void:
	_hold_fire()
	var world := player.get_world_3d()
	var fortress := game.get_node("RedCanyonFortress")
	_expect(fortress.has_node("BridgeConsoles") and fortress.has_node("FreightStructures")
		and not game.has_node("FortressBuildings"), "authored fortress, command room and service district use one layout")
	var loft := AsterCommandLift.FLOOR_Y
	await _warp(AsterCommandLift.COURTYARD)
	await _aim(player.interaction.anchor(game.command_lift.lower_door))
	await _press(&"interact", 5)
	await _frames(112)
	_expect(absf(player.global_position.y - loft) < .15 and player.input_enabled
		and player.global_position.distance_to(AsterCommandLift.LANDING) < .17
		and player.interaction.can_reach(game.command_lift.upper_door), "the lift ascends to the upper landing at the authored shaft")
	_expect(await _go(Vector3(16.74, loft, -3.15)) and await _go(Vector3(16.74, loft, .92))
		and AsterCommandLift.INTERIOR.has_point(player.global_position) and not player.crouching,
		"the elevated gallery connects the upper lift to the command room at standing height")
	_expect(game.command_lift.window_bodies.size() == 2 and game.command_lift.window_bodies[0].is_valid()
		and game.command_lift.window_bodies[1].is_valid(), "both authored window bodies are registered for spawn visibility")
	_expect(await _go(Vector3(13.45, loft, 1.66)) and await _go(Vector3(13.45, loft, 7.12))
		and await _go(Vector3(13.04, loft, 9.16)) and await _go(Vector3(13.36, loft, 7.26)),
		"west aisle passes the plotter and reaches the observation window")
	for page in [AsterTuningPanel.Page.BASE, AsterTuningPanel.Page.COMMANDER, AsterTuningPanel.Page.ARMORY]:
		var station: Node3D = game.terminals[page]
		var reached_station := await _go(Vector3(station.global_position.x, loft, 7.36))
		await _aim(player.interaction.anchor(station))
		await _press(&"interact", 5)
		_expect(reached_station and game.tuning_open and game.terminal_page == page,
			"the operator can walk to and open " + station.name)
		game.set_tuning(false)
	_expect(await _go(Vector3(20.37, loft, 6.43)) and await _go(Vector3(24.35, loft, 6.43))
		and await _go(Vector3(24.35, loft, 4.381)) and await _go(Vector3(27.1, loft, 4.381))
		and await _go(Vector3(24.35, loft, 4.381)) and await _go(Vector3(24.35, loft, 6.43))
		and await _go(Vector3(20.37, loft, 6.43)) and not player.crouching,
		"the operator can walk from the consoles to the drone deck and back at standing height")
	_expect(await _go(Vector3(20.37, loft, 7.15)) and await _go(Vector3(20.37, loft, 9.16))
		and await _go(Vector3(20.37, loft, 1.66)) and await _go(Vector3(16.87, loft, .92))
		and await _go(Vector3(16.85, loft, -4.29)) and await _go(AsterCommandLift.LANDING),
		"east aisle connects the window to the lift around the other side of the plotter")
	var loft_door: Node3D = game.command_lift.upper_door
	await _aim(player.interaction.anchor(loft_door))
	await _press(&"interact", 5)
	await _frames(112)
	_expect(player.global_position.distance_to(AsterCommandLift.COURTYARD) < .18 and player.input_enabled,
		"the command lift returns the player to the courtyard")

	var court_walkable := true
	for x: float in [-2.7144, 2.7144]:
		await _warp(Vector3(x, 7.07, 1.56))
		var climbed := await _go(Vector3(x, 9.64, 6.52))
		var reached_roof := absf(player.global_position.y - 9.64) < .13
		var descended := await _go(Vector3(x, 7.02, 1.47))
		court_walkable = court_walkable and climbed and reached_roof and descended
	_expect(court_walkable, "both courtyard flights can be walked in both directions without jumping")
	await _warp(Vector3(-2.715, 7.08, .82))
	var west_walkable := true
	for waypoint: Vector3 in [Vector3(-2.715, 7.02, 2.085), Vector3(-2.715, 9.633, 6.37),
			Vector3(-2.715, 9.633, 7.42), Vector3(-4.39, 9.633, 7.42), Vector3(-4.39, 9.639, 6.61),
			Vector3(-4.79, 9.646, 5.29), Vector3(-4.79, 9.66, 2.085), Vector3(-5.11, 9.67, .87),
			Vector3(-5.11, 9.68, -2.99), Vector3(-6.15, 9.68, -2.99), Vector3(-11.25, 12.324, -2.99),
			Vector3(-12.31, 12.324, -2.99), Vector3(-12.31, 12.324, 4.33), Vector3(-18.34, 12.324, 4.33)]:
		var reached := await _go(waypoint)
		west_walkable = west_walkable and reached and absf(player.global_position.y - waypoint.y) < .19
	_expect(west_walkable, "the western flights lead to the suspended gallery over a guarded connection")

	await _warp(Vector3(12.95, 7.08, -2.83))
	_expect(await _go(AsterCommandLift.COURTYARD) and not player.crouching, "unobstructed lower approach to lift")
	for trip in range(2):
		await _aim(player.interaction.anchor(game.command_lift.lower_door))
		await _press(&"interact", 5)
		await _frames(112)
		_expect(player.input_enabled and not player.crouching and player.global_position.distance_to(AsterCommandLift.LANDING) < .17
			and await _go(Vector3(16.74, loft, -3.15)) and await _go(Vector3(16.74, loft, .92))
			and await _go(Vector3(16.74, loft, -3.15)) and await _go(AsterCommandLift.LANDING),
			"standing passage from lift to bridge and back, trip %d" % trip)
		await _aim(player.interaction.anchor(loft_door))
		await _press(&"interact", 5)
		await _frames(112)
		_expect(player.input_enabled and not player.crouching and player.global_position.distance_to(AsterCommandLift.COURTYARD) < .18
			and player.interaction.can_reach(game.command_lift.lower_door), "lift ready again in the yard")

	var road := AsterRedCanyon.authored(Vector3(10, 3.10, -70))
	var before := road + Vector3.BACK * 4.0
	var after := road + Vector3.FORWARD * 4.0
	var closed := AsterArt.ray(world, before, after, AsterArt.SOLID)
	game.bug_blast(road, 10000.0, 2.4, false, INF)
	await _frames(2)
	var still_closed := AsterArt.ray(world, before, after, AsterArt.SOLID)
	_expect(not closed.is_empty() and not still_closed.is_empty() and closed.collider == still_closed.collider,
		"the physical rear freight portal stays closed after taking a blast")

func _reach_tuning(from_screen := true) -> void:
	await _reach_station(AsterTuningPanel.Page.ARMORY, from_screen)

func _reach_station(page: AsterTuningPanel.Page, from_screen := true) -> void:
	game.set_tuning(false)
	if page == AsterTuningPanel.Page.MAP:
		await _warp(Vector3(16.64, AsterCommandLift.FLOOR_Y + .08, 2.4))
		await _aim(game.command_lift.room.table.global_position)
		await _press(&"interact", 5)
		return
	var station: Node3D = game.terminals[page]
	var point := station.global_position
	var approach := station.global_basis.z * (1.85 if from_screen else 1.40)
	if not from_screen:
		approach.x -= 0.94
	await _warp(Vector3(point.x, AsterCommandLift.FLOOR_Y + .08, point.z) + approach)
	await _aim(player.interaction.anchor(station))
	await _press(&"interact", 5)

func _terminal_layout() -> void:
	_hold_fire()
	game.combat_points = 20000
	game.command_points = 20000
	var vacant: AsterTurretSite = game.get_node("DRAGONFLY_04")
	var point := vacant.service_point
	await _warp(point + Vector3.FORWARD * 1.8 + Vector3.UP * 0.08)
	player.set_tool(2)
	await _aim(point + Vector3.UP * 0.30)
	await _press(&"interact", 6)
	_expect(not game.tuning_open and player.interaction.aimed == vacant and vacant.get_node("ServicePoint") is Area3D,
		"an invisible service point still accepts repair and never opens a terminal")
	await _reach_tuning(false)
	var panel: AsterTuningPanel = game.hud._tuning
	_expect(game.tuning_open and panel._armory_tabs[0].is_visible_in_tree() and not panel._base_tabs[0].is_visible_in_tree()
		and not paused and panel._funds.text.ends_with("БО"), "E opens the left station in combat mode on the command deck")
	_expect(not game.purchase_site(vacant.slot) and not game.purchase_engineer()
		and not game.purchase_ammo(AsterSupply.Ammo.RIFLE, 1), "command orders are excluded from the Armory page")
	await _reach_base()
	_expect(game.tuning_open and panel._base_tabs[0].is_visible_in_tree() and not panel._armory_tabs[0].is_visible_in_tree()
		and panel.base_tab == AsterTuningPanel.BaseTab.BUILD and panel._funds.text.ends_with("КО"), "the right station handles command purchases")
	_expect(not game.purchase_tuning(game.turret_tuning, AsterTurretTuning.Path.RATE),
		"combat purchases are excluded from the Base page")
	panel.select_base(AsterTuningPanel.BaseTab.FORTIFICATIONS)
	_expect(panel._cards.size() == 8 and game.fortification_tuning.path_count() == 8,
		"the base terminal offers eight independently priced fortification branches")
	panel.select_base(AsterTuningPanel.BaseTab.DRONES)
	_expect(panel._drone_tabs.size() == 3 and panel._fleet_buy.visible
		and panel.card_for(game.drone_tuning, AsterDroneTuning.Path.PAYLOAD) != null,
		"the drones pane opens on the reload fleet with an order button")
	_expect(panel.find_children("*", "OptionButton", true, false).is_empty(),
		"the base uses explicit tabs and construction position buttons")
	panel.select_base(AsterTuningPanel.BaseTab.BUILD)
	_expect(panel._engineering_panel.is_visible_in_tree() and not panel._engineering_panel._site_orders[vacant.type].disabled,
		"new turrets are ordered in Base construction")
	game.assault.set_physics_process(true)
	var time: float = game.assault.elapsed
	var at := player.global_position
	Input.action_press(&"forward")
	Input.action_press(&"fire")
	await _frames(20)
	_expect(game.assault.elapsed > time + 0.2 and AsterArt.horizontal(at - player.global_position).length() < 0.06
		and not paused, "the ongoing siege advances while terminal controls block movement and shooting")
	Input.action_release(&"forward")
	Input.action_release(&"fire")
	game.set_tuning(false)
	await _reach_tuning()
	_expect(game.tuning_open and panel._armory_tabs[0].button_pressed and not panel._base_tabs[0].is_visible_in_tree(),
		"the combat station returns to its first tab when reopened")
	player.damage(player.hp, INF)
	_expect(not game.tuning_open and not player.alive and game.respawn_left > 0.0 and not panel.visible,
		"player death closes the live terminal and starts respawn")

func _commander_operations() -> void:
	_hold_fire()
	const Page = AsterTuningPanel.Page
	const Tab = AsterCommandPanel.Tab
	var engineer: AsterEngineer = game.engineering.robots[0]
	var drone: AsterAmmoDrone = game.ammo_fleet.drones[0]
	game.combat_points = 10000
	var site: AsterTurretSite = game.get_node("THRESHER_07")
	site.begin()
	var work: float = game.balance.construction_work[site.type]
	var treasury: int = game.command_points
	_expect(game.engineering.work(site, work * 0.5, false) and game.command_points == treasury,
		"robot construction earns no command points")
	_expect(game.engineering.work(site, work * 0.5, true) and game.command_points == treasury + 4,
		"manual construction earns proportional points on the same project")
	_hold_fire()
	var near: AsterBug = game.assault.spawn_enemy(_sand_point(-15.86, 43))
	var hidden: AsterBug = game.assault.spawn_enemy(Vector3(90, .06, 190))
	var flyer: AsterBug = game.assault.spawn_enemy(Vector3(2, 14, 40), AsterBug.Kind.FLYER)
	for enemy in [near, hidden, flyer]:
		enemy.set_physics_process(false)
	await _reach_station(Page.ARMORY)
	_expect(not game.purchase_orbital(Vector2.ZERO), "the armory cannot call the fleet")
	await _reach_station(Page.COMMANDER)
	var panel: AsterCommandPanel = game.hud._command_panel
	_expect(game.commander_open() and panel.visible and panel.current_tab == Tab.STATUS and not panel._map.is_visible_in_tree()
		and panel._tabs.size() == 2 and not game.purchase_orbital(Vector2.ZERO),
		"the middle console has only status and stock and cannot call support")
	_expect(panel._status_page.visible and panel.status_tab == AsterCommandPanel.Status.FORTIFICATIONS and panel._walls.size() == 3,
		"base status opens on the three independent defensive tables")
	panel.select_status(AsterCommandPanel.Status.TURRETS)
	_expect(panel._turrets[site.type]._rows.size() > 0, "the turret table includes each construction position")
	panel.select_status(AsterCommandPanel.Status.RELOAD)
	_expect(panel._parks[0]._rows[0].get_child(0).text == drone.title, "the reload drone table shows the live drone")
	panel.select_status(AsterCommandPanel.Status.TECHNICAL)
	_expect(panel._parks[1]._rows[0].get_child(0).text == engineer.title, "the technical drone table shows the live engineer")
	game.set_tuning(false)
	await _frames(10)
	var plotter: AsterTacticalMap = game.command_lift.room.plotter
	_expect(not game.tuning_open and near in plotter.contacts and hidden not in plotter.contacts,
		"the physical plotter tracks detected contacts while closed")
	await _reach_station(Page.MAP)
	_expect(game.map_open() and panel._map.is_visible_in_tree() and not panel._tabs[0].is_visible_in_tree(),
		"interacting at the central relief table opens only the tactical map")
	var contacts := panel._map.contacts
	_expect(near in contacts and hidden not in contacts, "the map only plots contacts detected by the turrets")
	_expect(not game.purchase_orbital(Vector2.INF) and game.combat_points == 10000,
		"fire support requires a valid selection before confirming")
	panel._strike.action.pressed.emit()
	_expect(panel._strike.action.disabled and panel._map.targeting, "the confirmation is disabled until a point is chosen")
	await _frames(4)
	panel._map.step_zoom(true)
	var plot := panel._map._plot()
	var cursor := InputEventMouseButton.new()
	cursor.button_index = MOUSE_BUTTON_LEFT
	cursor.pressed = true
	cursor.position = panel._map._pixel(Vector2(0, -30), plot)
	panel._map._gui_input(cursor)
	cursor.pressed = false
	panel._map._gui_input(cursor)
	_expect(panel._selection.distance_to(Vector2(0, -30)) < .01 and not panel._strike.action.disabled,
		"a release without a drag selects the correct world position at a changed zoom")
	var integrity: float = game.core.hp
	var personal_hp := player.hp
	var robot_hp := engineer.hp
	panel._strike.action.pressed.emit()
	_expect(game.combat_points == 0 and game.orbital.cooldown == 60.0 and near.hp > 0.0 and not game.tuning_open,
		"confirmed orbital support charges 10000 BO and starts its one-minute cooldown before impact")
	await _frames(205)
	_expect((not is_instance_valid(near) or near.hp == 0.0) and (not is_instance_valid(flyer) or flyer.hp == 0.0) and hidden.hp > 0.0 and game.core.hp == integrity
		and player.hp == personal_hp and engineer.hp == robot_hp and game.orbital.cooldown > 55.0,
		"the orbital impact kills ground and airborne bugs inside 200 meters while sparing the base and player")
	await _reach_station(Page.MAP)
	var funds: int = game.combat_points
	_expect(not game.purchase_orbital(Vector2.ZERO) and game.combat_points == funds,
		"an orbital strike on cooldown cannot debit the player")
	game.set_tuning(false)

func _buy_and_finish(tuning: AsterTuning, path: int) -> bool:
	if not game.purchase_tuning(tuning, path):
		return false
	tuning.advance_upgrades(tuning.upgrade_time(path))
	return true

func _tuning_and_points() -> void:
	var left: AsterTurret = game.turrets[0]
	var right: AsterTurret = game.turrets[1]
	var tuning: AsterTurretTuning = game.turret_tuning
	var all_stock := true
	for turret: AsterTurret in game.turrets:
		all_stock = all_stock and turret.tuning == game.turret_tunings[turret.tuning.type]
	for path in range(AsterTuningPanel.TURRET_FIELDS.size()):
		all_stock = all_stock and tuning.upgrade_level(path) == 0
	all_stock = all_stock and is_equal_approx(tuning.stat(AsterTurretTuning.Path.RATE), 7.2)
	_expect(all_stock, "automatic turrets start with their shared type profile and an individual drone")
	_expect(not game.purchase_tuning(tuning, AsterTurretTuning.Path.RATE), "purchases are unavailable away from tuning terminal")
	_hold_fire()
	var rifle_target: AsterBug = game.assault.spawn_enemy(game.SPAWN + Vector3.FORWARD * 4.50)
	rifle_target.set_physics_process(false)
	await _aim(rifle_target.hit_point())
	await _press(&"fire", 65)
	_expect(game.combat_points == 33 and game.command_points == 9 and game.kills == 1, "a rifle kill pays one and a half times the base combat and command points")
	right.rounds = 26
	var at := right.wall.global_position + right.wall.outward * 16.0
	var turret_target: AsterBug = game.assault.spawn_enemy(_sand_point(at.x, at.z))
	turret_target.set_physics_process(false)
	await _frames(240)
	_expect(game.combat_points == 56 and game.command_points == 15 and game.kills == 2 and game.points == game.balance.respawn_points, "a turret kill pays the base bounty without affecting respawns")
	_expect(game.hud._score.text == str(game.combat_points) and game.hud._command_score.text == str(game.command_points), "both currencies are shown on the HUD")
	await _reach_tuning()
	_expect(game.tuning_open and not paused and game.hud._tuning.visible, "E opens the combat terminal during live play")
	var before: int = game.combat_points
	_expect(not game.purchase_tuning(tuning, AsterTurretTuning.Path.RATE) and game.combat_points == before, "unaffordable upgrades neither debit nor change level")

	game.combat_points = 20000
	var panel: AsterTuningPanel = game.hud._tuning
	var rate := AsterTurretTuning.Path.RATE
	var stability := AsterTurretTuning.Path.STABILITY
	var special_ammo := AsterTurretTuning.Path.SPECIAL_AMMO
	_expect(_thresher_rank_visible(left, rate, 1, false) and panel.card_for(tuning, special_ammo) != null
		and panel._cards.size() == AsterTurretTuning.Path.size()
		and "включая будущие" in panel._status.text,
		"terminal explains that the combat paths and special ammo apply to the entire turret family")
	var price := tuning.upgrade_price(rate)
	var stability_price := tuning.upgrade_price(stability)
	_expect(price == 100 and panel.card_for(tuning, rate).button.text == "Улучшить · 100 БО" and panel.card_for(tuning, rate)._time.text.ends_with("2 с"), "the terminal shows price, currency and duration")
	_expect(not game.purchase_tuning(right, rate), "the terminal accepts only the shared turret tuning target")
	panel.card_for(tuning, rate).button.pressed.emit()
	_expect(tuning.upgrade_level(rate) == 0 and tuning.remaining(rate) == 2.0 and game.combat_points == 20000 - price
		and _thresher_rank_visible(left, rate, 1, false) and "00:02" in panel.card_for(tuning, rate).button.text,
		"a paid upgrade is pending and keeps the old stat and module")
	_expect(not game.purchase_tuning(tuning, rate) and game.combat_points == 20000 - price, "repeat purchase cannot debit an active direction")
	_expect(game.purchase_tuning(tuning, stability), "independent directions can be queued on the same terminal visit")
	await _frames(6)
	_expect(tuning.remaining(rate) < 1.95 and is_equal_approx(tuning.remaining(rate), tuning.remaining(stability)), "upgrades advance together with the menu open")
	game.set_tuning(false)
	await _frames(60)
	_expect(tuning.upgrade_level(rate) == 0 and tuning.remaining(rate) < 1.1 and is_equal_approx(tuning.remaining(rate), tuning.remaining(stability)), "the live game advances both upgrades in parallel")
	_expect(tuning.visual_rank(rate) > 0.5 and _thresher_rank_visible(left, rate, 1, false)
		and is_equal_approx(tuning.stat(rate), game.balance.turret_rate), "the turret retains its installed geometry and combat stat while an upgrade is pending")
	await _frames(62)
	var all_installed := true
	for turret: AsterTurret in game.turrets.slice(0, 5):
		all_installed = all_installed and _thresher_rank_visible(turret, rate, 1)
	_expect(tuning.upgrade_level(rate) == 1 and tuning.upgrade_level(stability) == 1 and all_installed
		and game.combat_points == 20000 - price - stability_price, "completion upgrades every matching turret without a second debit")
	await _reach_tuning()
	_expect(tuning.upgrade_price(rate) == 250, "the next upgrade uses the second price tier")
	for path: int in [AsterTurretTuning.Path.RANGE, AsterTurretTuning.Path.CAPACITY, AsterTurretTuning.Path.STABILITY]:
		var base := tuning.stat(path)
		_expect(_buy_and_finish(tuning, path) and tuning.stat(path) > base, "completed tuning increases " + AsterTuningPanel.TURRET_FIELDS[path])
	var capacity := AsterTurretTuning.Path.CAPACITY
	_expect(left.capacity() == right.capacity() and left.capacity() > 1000 and left.rounds == 0, "shared capacity upgrades do not create rounds")
	_expect(_thresher_rank_visible(left, capacity, 1) and _thresher_rank_visible(left, capacity, 2, false),
		"capacity rank one adds the feed rim and leaves the reserve containers concealed")
	for index in range(2):
		_buy_and_finish(tuning, capacity)
	_expect(_thresher_rank_visible(left, capacity, 1) and _thresher_rank_visible(left, capacity, 2)
		and _thresher_rank_visible(left, capacity, 3) and _thresher_rank_visible(left, capacity, 4, false),
		"the third capacity upgrade retains the lower ranks and adds the rear reserve casing")

	left.has_box = false
	left.rounds = 0
	game.set_tuning(false)
	await _reach_base()
	panel.select_base(AsterTuningPanel.BaseTab.DRONES)
	var drone_tuning: AsterDroneTuning = game.drone_tuning
	const DronePath = AsterDroneTuning.Path
	_expect(not game.purchase_tuning(drone_tuning, DronePath.PAYLOAD), "combat funds cannot buy logistics upgrades")
	game.command_points = 500
	var combat_before: int = game.combat_points
	var base_rocket_load := drone_tuning.payload_for(AsterTurretTuning.Type.BULBA)
	_expect(_buy_and_finish(drone_tuning, DronePath.PAYLOAD) and game.command_points == 400 and game.combat_points == combat_before, "the shared drone upgrade debits only command points")
	_expect(drone_tuning.payload_for(AsterTurretTuning.Type.BULBA) > base_rocket_load and drone_tuning.payload_for(AsterTurretTuning.Type.DREADNOUGHT) == 2,
		"the same payload purchase increases delivery amounts across different calibers")
	var drone_stops := {}
	for drone: AsterAmmoDrone in game.ammo_fleet.drones:
		drone_stops[drone._pickup()] = true
	_expect(drone_stops.size() == 2, "two shared drones have distinct pickup positions")
	var speed_one := drone_tuning.stat(DronePath.SPEED)
	var payload_one := drone_tuning.stat(DronePath.PAYLOAD)
	_expect(_buy_and_finish(drone_tuning, DronePath.SPEED) and drone_tuning.stat(DronePath.PAYLOAD) == payload_one and drone_tuning.stat(DronePath.SPEED) > speed_one, "speed and payload are independent upgrades")
	_expect(drone_tuning.reload_time(1.0) == 4.0 and _buy_and_finish(drone_tuning, DronePath.RELOAD) and drone_tuning.reload_time(1.0) < 4.0, "reload upgrades independently shorten full-crate downtime")
	var damaged_drone: AsterAmmoDrone = game.ammo_fleet.drones[0]
	var other_drone: AsterAmmoDrone = game.ammo_fleet.drones[1]
	damaged_drone.damage(20.0, INF)
	var old_max := damaged_drone.max_hp
	_expect(_buy_and_finish(drone_tuning, DronePath.HP) and damaged_drone.max_hp > old_max
		and damaged_drone.max_hp == other_drone.max_hp and is_equal_approx(damaged_drone.max_hp - damaged_drone.hp, 20.0),
		"one fleet durability purchase affects both drones and preserves damage")
	var old_armor := drone_tuning.stat(DronePath.ARMOR)
	_expect(_buy_and_finish(drone_tuning, DronePath.ARMOR) and drone_tuning.stat(DronePath.ARMOR) > old_armor,
		"fleet armor upgrades separately from durability")
	game.set_tuning(false)
	await _reach_tuning()
	panel.select_armory(AsterTurretTuning.Type.THRESHER)
	for index in range(AsterTurretTuning.MAX_LEVEL):
		_buy_and_finish(tuning, AsterTurretTuning.Path.RATE)
	_expect(tuning.upgrade_level(AsterTurretTuning.Path.RATE) == AsterTurretTuning.MAX_LEVEL and tuning.upgrade_price(AsterTurretTuning.Path.RATE) == 0, "tuning levels stop at the cap")
	_expect(AsterTurretTuning.MAX_LEVEL == 5 and _thresher_rank_visible(left, rate, 1)
		and _thresher_rank_visible(left, rate, 5) and is_equal_approx(tuning.stat(rate), 18.0),
		"rank five adds shoulder armor and caps Thresher cadence at 18 rounds per second")
	var maximum := [18.0, 68.0, 5000.0, 0.48]
	for path in range(maximum.size()):
		_expect(is_equal_approx(tuning.stat(path, AsterTurretTuning.MAX_LEVEL), maximum[path]), "maximum stat for " + AsterTuningPanel.TURRET_FIELDS[path])
	_expect(is_equal_approx(drone_tuning.stat(DronePath.SPEED, AsterTurretTuning.MAX_LEVEL), 46.0), "maximum drone speed doubles")
	panel._close.pressed.emit()
	_expect(not game.tuning_open and not paused, "closing the terminal returns to live play")
	left.has_box = false
	for other: AsterTurret in game.turrets:
		if other != left:
			other.rounds = other.capacity()
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_INHERIT
	await _frames(15)
	var drone := left.delivery_drone
	_expect(drone != null, "an empty turret claims one fleet drone")
	if drone == null:
		return
	var entered_supply := false
	for index in range(470):
		await physics_frame
		if drone.flight == AsterAmmoDrone.Flight.LOADING:
			entered_supply = drone.global_position.distance_to(drone._pickup()) < 0.25
			break
	_expect(entered_supply and left.rounds == 0, "drone flies from the shared roof to the real supply rack before filling")
	for frame in range(540):
		await physics_frame
		if left.rounds > 0:
			break
	_expect(left.has_box and left.rounds == roundi(drone_tuning.stat(DronePath.PAYLOAD)) and drone.flights_completed == 1, "return flight installs ammunition on an empty turret")
	var full := left.capacity()
	left.rounds = full - 4
	_expect(left.start_drone_reload(80) == 4 and left.rounds == full - 4 and not left.ready_to_fire(), "an arriving crate is clipped and interrupts firing")
	left._advance_reload(left.reload_left)
	_expect(left.rounds == full, "ammunition is added only after reloading")
	for frame in range(570):
		if drone.flight == AsterAmmoDrone.Flight.PARKED:
			break
		await physics_frame
	_expect(drone.flight == AsterAmmoDrone.Flight.PARKED and drone.global_position.is_equal_approx(drone._dock())
		and drone.global_position.distance_to(AsterTerrain.DRONE_STRIP) < 4.3, "the drone returns to its own slot on the common roof")


func _economy() -> void:
	_hold_fire()
	var point := Vector3(0, 4, 50)
	_expect(game.combat_points == 0 and game.command_points == 0, "each session starts with empty wallets")
	for kind: AsterBug.Kind in [AsterBug.Kind.FLYER, AsterBug.Kind.KAMIKAZE, AsterBug.Kind.SHOOTER, AsterBug.Kind.RAM, AsterBug.Kind.CATAPULT, AsterBug.Kind.TRANSPORTER, AsterBug.Kind.TANK]:
		var bug: AsterBug = game.assault.spawn_enemy(point, kind)
		bug.damage(10000.0)
		bug.died.emit(bug)
	_expect(game.combat_points == 465 and game.command_points == 97 and game.kills == 7, "the seven enemy bounties use their own rewards and never pay twice")
	await _reach_base()
	var panel: AsterTuningPanel = game.hud._tuning
	panel.select_base(AsterTuningPanel.BaseTab.ECONOMY)
	var economy: AsterEconomyTuning = game.economy_tuning
	var combat := AsterTuning.Currency.COMBAT
	var command := AsterTuning.Currency.COMMAND
	game.command_points = economy.upgrade_price(command) - 1
	panel.refresh()
	_expect(panel.card_for(economy, combat).button.disabled and panel.card_for(economy, command).button.text == "Улучшить · 65 КО", "economy upgrades take command points even with ample combat funds")
	game.command_points = economy.upgrade_price(combat) + economy.upgrade_price(command)
	_expect(game.purchase_tuning(economy, combat) and game.purchase_tuning(economy, command) and game.command_points == 0 and game.combat_points == 465, "economy can upgrade both currencies without any immediate payout")
	_expect(economy.income_bonus(combat) == 0 and economy.income_bonus(command) == 0, "income bonuses activate only at completion")
	game.set_tuning(false)
	await _frames(123)
	for index in range(20):
		var bug: AsterBug = game.assault.spawn_enemy(point)
		bug.damage(bug.hp, Vector3.INF, Vector3.UP, INF)
	_expect(game.combat_points == 1137 and game.command_points == 350 and game.kills == 27, "income bonuses boost bounties while ten-kill bonuses stay fixed")
	for rank in range(4):
		economy.apply_upgrade(command)
	var treasury: int = game.command_points
	var next: AsterBug = game.assault.spawn_enemy(point)
	next.damage(next.hp, Vector3.INF, Vector3.UP, INF)
	_expect(game.command_points == treasury + 12 and economy.income_bonus(command) == 100, "a ground beetle pays 12 command points at maximum command economy")

func _reach_base() -> void:
	await _reach_station(AsterTuningPanel.Page.BASE)

func _construction_terminal() -> AsterTuningPanel:
	await _reach_base()
	var panel: AsterTuningPanel = game.hud._tuning
	panel.select_base(AsterTuningPanel.BaseTab.BUILD)
	return panel

func _engineer_construction() -> void:
	const Types = AsterTurretTuning.Type
	var service: AsterEngineering = game.engineering
	var robot := service.robots[0]
	_expect(game.turrets.size() == 7 and game.dreadnoughts.is_empty() and game.turret_sites.size() == 24
		and service.robots.size() == 1 and game.get_node("DRAGONFLY_03").turret.tuning.type == Types.DRAGONFLY,
		"new session begins with six Threshers, one Dragonfly, two free rooftop sockets and one engineer")
	_hold_fire()
	game.command_points = 12000
	var panel := await _construction_terminal()
	var construction: AsterEngineeringPanel = panel._engineering_panel
	var air_sites := 0
	var sting_sites := 0
	var live_placement := true
	var world := player.get_world_3d()
	for site: AsterTurretSite in game.turret_sites:
		var authored_mount := Vector3.INF
		if site.type == Types.STINGER:
			sting_sites += 1
			authored_mount = _mount_position(site.name)
			live_placement = live_placement and is_instance_valid(site.wall) and site.turret == null
		elif site.type == Types.DRAGONFLY:
			air_sites += 1
			authored_mount = _mount_position(site.name)
			live_placement = live_placement and (is_instance_valid(site.turret) == (site.ordinal == 3))
			live_placement = live_placement and ("Построена" in construction._site_buttons[site.slot].tooltip_text if site.ordinal == 3 else "Свободна" in construction._site_buttons[site.slot].tooltip_text)
		if authored_mount.is_finite():
			var floor_hit := AsterArt.ray(world, authored_mount + Vector3.UP * .25, authored_mount + Vector3.DOWN * .18, AsterArt.SOLID)
			live_placement = live_placement and site.position.is_equal_approx(authored_mount)
			live_placement = live_placement and not floor_hit.is_empty() and absf(floor_hit.position.y - authored_mount.y) < .02
	_expect(live_placement and air_sites == 4 and sting_sites == 4 and construction._site_orders[Types.STINGER].visible,
		"four Dragonfly and four Stinger sites use the authored tower and second-tier mounts")
	var thresher: AsterTurretSite = game.get_node("THRESHER_07")
	var choice: Button = construction._site_buttons[thresher.slot]
	choice.pressed.emit()
	await _frames(5)
	_expect(not choice is OptionButton and construction._selected[Types.THRESHER] == thresher
		and choice.button_pressed and not construction._site_orders[Types.THRESHER].disabled,
		"a free Thresher site is selected from the terminal and stays selected during refresh")
	construction._site_buttons[0].pressed.emit()
	_expect(construction._site_orders[Types.THRESHER].disabled and "Построена" in construction._states[Types.THRESHER].text,
		"an occupied site can be inspected but cannot be purchased")
	choice.pressed.emit()
	var site: AsterTurretSite = game.get_node("DRAGONFLY_04")
	var cost: int = game.balance.construction_prices[site.type]
	_expect(panel._engineering_panel.visible and not panel._engineering_panel._site_orders[Types.DRAGONFLY].disabled,
		"the terminal lists and offers a free construction site")
	var frame_health: float = AsterTurret.base_health(game.balance, site.type) * game.balance.construction_initial_hp
	_expect(game.purchase_site(site.slot) and site.building and is_equal_approx(site.hp, frame_health) and site.turret == null
		and not game.purchase_site(site.slot) and game.command_points == 12000 - cost, "a paid frame has 10 percent health and charges exactly once")
	game.set_tuning(false)
	await _frames(2)
	game.bug_blast(site.attack_position(), 400.0, 0.35, false, 0.0)
	_expect(not site.building and site.progress == 0.0 and game.command_points == 12000 - cost,
		"enemy damage destroys the frame without refunding or placing a turret")
	panel = await _construction_terminal()
	panel._engineering_panel._site_buttons[site.slot].pressed.emit()
	panel._engineering_panel._site_orders[Types.DRAGONFLY].pressed.emit()
	_expect(site.building and game.command_points == 12000 - 2 * cost, "the lost slot can be ordered again")
	var tuning: AsterTurretTuning = game.turret_tunings[Types.DRAGONFLY]
	tuning.apply_upgrade(AsterTurretTuning.Path.RATE)
	game.set_tuning(false)
	for frame in range(1350):
		if robot.working and site.progress > 0.0:
			break
		await physics_frame
	_expect(robot.assignment == site and robot.working and site.progress > 0.0 and site.turret == null,
		"the airborne engineer reaches the turret itself and builds")
	var bunker: AsterStructure = game.core
	bunker.hp = bunker.max_hp * 0.20
	service._update_orders()
	_expect(robot.assignment == bunker, "a critically damaged bunker takes priority over turret construction")
	bunker.repair(bunker.max_hp)
	service._update_orders()
	var held := site.progress
	robot.damage(38.0, INF)
	await _frames(25)
	_expect(robot.assignment == site and site.progress > held, "taking damage does not interrupt the engineer's construction task")
	player.set_tool(2)
	var console: Area3D = site.get_node("ServicePoint")
	for direction: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
		await _warp(site.service_point + direction * 1.67 + Vector3.UP * 0.04)
		await _aim(console.global_position)
		player.interaction.refresh()
		if player.interaction.aimed == site:
			break
	var progress_before := site.progress
	var reported_progress := false
	for frame in range(60):
		player.repair_target(1.0 / 60.0)
		var reading: String = game.hud._work_line.text
		reported_progress = reported_progress or (game.hud._work_left > 0.0 and reading.begins_with("СТРОИТЕЛЬСТВО")
			and absf(reading.get_slice("  ", 1).to_int() - site.progress * 100.0) < 2.0)
		await physics_frame
	_expect(site.progress - progress_before > game.balance.engineer_work / game.balance.construction_work[site.type],
		"the player's repair tool adds construction work through the same ground console")
	_expect(reported_progress, "manual construction reports its actual completion percentage by the reticle")
	var stock: int = game.warehouse.stock(AsterSupply.Ammo.DRAGONFLY)
	for frame in range(1640):
		if is_instance_valid(site.turret):
			break
		await physics_frame
	_expect(is_instance_valid(site.turret) and site.turret.tuning == tuning and game.ammo_fleet.drones.size() == 2
		and site.turret.rounds == site.turret.capacity() and game.warehouse.stock(AsterSupply.Ammo.DRAGONFLY) == stock,
		"completion installs a tuned live turret with a full starter crate and leaves the shared fleet unchanged")
	if not is_instance_valid(site.turret):
		return
	var built := site.turret
	built.destroy()
	var hp_before := built.hp
	service.work(site, 20.0, true)
	_expect(built.hp > hp_before and built.hp < 20.0 and built.rebuilding and built.rounds == 0,
		"restoring a previously built unit is free, slower, and leaves an empty magazine")
	var waiting_site: AsterTurretSite = game.get_node("THRESHER_08")
	var foundation := waiting_site.wall
	waiting_site.begin()
	foundation.damage(foundation.max_hp * 0.53, INF)
	service._update_orders()
	_expect(not waiting_site.can_build() and robot.assignment == foundation,
		"engineers reinforce a blocked foundation before restoring a less urgent turret")
	foundation.repair(foundation.max_hp * 0.15)
	service._update_orders()
	_expect(waiting_site.can_build() and robot.assignment == waiting_site,
		"the queued site takes over once the foundation can carry a turret")
	panel = await _construction_terminal()
	construction = panel._engineering_panel
	construction._site_buttons[thresher.slot].pressed.emit()
	var before_thresher: int = game.command_points
	construction._site_orders[Types.THRESHER].pressed.emit()
	_expect(thresher.building and game.command_points == before_thresher - game.balance.construction_prices[Types.THRESHER]
		and construction._selected[Types.THRESHER] != thresher and not thresher.can_order(),
		"the Thresher order charges once, starts the chosen site, and moves selection away from that site")

func _stinger_platforms() -> void:
	const Type = AsterTurretTuning.Type
	const Path = AsterTurretTuning.Path
	_hold_fire()
	game.command_points = 2400
	var panel := await _construction_terminal()
	var construction: AsterEngineeringPanel = panel._engineering_panel
	var left: AsterTurretSite = game.get_node("STINGER_02")
	var right: AsterTurretSite = game.get_node("STINGER_03")
	var tuning: AsterTurretTuning = game.turret_tunings[Type.STINGER]
	tuning.apply_upgrade(Path.SPECIAL_AMMO)
	for site: AsterTurretSite in [left, right]:
		construction._site_buttons[site.slot].pressed.emit()
		construction._site_orders[Type.STINGER].pressed.emit()
	_expect(left.building and right.building and game.command_points == 2400 - 2 * game.balance.construction_prices[Type.STINGER],
		"both new Stinger slots can be selected and purchased separately")
	game.set_tuning(false)
	left.repair(game.balance.construction_work[Type.STINGER] - 12.0)
	await _warp(left.service_point + Vector3.FORWARD * 1.0 + Vector3.UP * .06)
	await _aim(left.service_point + Vector3.UP * .26)
	player.set_tool(2)
	await _press(&"fire", 48)
	_expect(is_instance_valid(left.turret), "the player can finish the side Stinger from the walkway")
	for frame in range(1960):
		if is_instance_valid(right.turret):
			break
		await physics_frame
	var constructed := is_instance_valid(left.turret) and is_instance_valid(right.turret)
	_expect(constructed and left.turret.tuning == tuning and right.turret.tuning == tuning
		and game.ammo_fleet.drones.size() == 2, "the flying engineer completes the other Stinger and both inherit upgrades and share the fleet")
	if not constructed:
		return
	for site: AsterTurretSite in [left, right]:
		var at := Vector3(site.position.x, 0.05, 40.0)
		at.y += AsterTerrain.surface_height(at.x, at.z)
		var bug: AsterBug = game.assault.spawn_enemy(at)
		bug.hp = 10000.0
		bug.set_physics_process(false)
	await _frames(30)
	_expect(left.turret.shots_fired > 0 and right.turret.shots_fired > 0, "both side Stingers fire over their platform armor")

func _stinger_visual_progression() -> void:
	const Type = AsterTurretTuning.Type
	const Ammo = AsterTurretTuning.Path.SPECIAL_AMMO
	var site: AsterTurretSite = game.get_node("STINGER_01")
	_expect(site.begin() and site._frame.has_node("fixed_base") and site._assembly.name == &"fixed_head",
		"Stinger construction uses the new base and yaw shell")
	if not site.repair(game.balance.construction_work[Type.STINGER]):
		_expect(false, "Stinger construction completes on the main outpost")
		return
	var stinger := site.turret
	var tuning := stinger.tuning
	var shell := stinger._base_model
	var muzzle := stinger._stinger_muzzle
	_expect(shell != null and shell.name == &"fixed_base" and muzzle != null and shell.mesh == AsterTurretMeshes.get_mesh(Type.STINGER, &"fixed_base"),
		"unupgraded Stinger uses the approved Blender assembly")
	if shell == null or muzzle == null:
		return
	var finish := shell.mesh.surface_get_material(0) as StandardMaterial3D
	_expect(finish != null and finish.metallic > 0.0 and finish.roughness > 0.0,
		"Stinger uses the imported metal and roughness material")
	for level in range(1, AsterTuning.MAX_LEVEL + 1):
		var pieces := stinger.find_children("up_*_%d_*" % level, "MeshInstance3D", true, false)
		var ok := not pieces.is_empty()
		for piece: MeshInstance3D in pieces:
			ok = not piece.is_visible_in_tree() and ok
		for path in range(AsterTurretTuning.StingerPath.size()):
			ok = tuning.apply_upgrade(path) and ok
		for piece: MeshInstance3D in pieces:
			ok = piece.is_visible_in_tree() and ok
		_expect(ok and stinger._base_model == shell and shell.is_visible_in_tree() and stinger._stinger_muzzle == muzzle,
			"Stinger installs new geometry for level %d on the early chassis" % level)
	var standard := stinger._stinger_magazine.get_node(^"rank_ap_0_magazine") as MeshInstance3D
	var ap := stinger._stinger_magazine.get_node(^"rank_ap_1_magazine") as MeshInstance3D
	_expect(tuning.apply_upgrade(Ammo) and not standard.is_visible_in_tree() and ap.is_visible_in_tree()
		and stinger._base_model == shell and (shell.get_node(^"up_base_5_base") as MeshInstance3D).is_visible_in_tree(),
		"completing every branch fits the fully modernized Stinger reference")
	shell = stinger._base_model
	muzzle = stinger._stinger_muzzle
	stinger._head.rotation.y += .29
	stinger._elevation.rotation.x = .18
	stinger._record_shot(1.0, .058)
	_expect(muzzle.global_position.is_equal_approx(stinger._carriage.to_global(stinger._muzzle(1.0))),
		"Stinger muzzle stays aligned during aiming and recoil")
	stinger.destroy()
	_expect(not shell.is_visible_in_tree() and stinger._wreck.visible, "destroyed Stinger hides the Blender assembly")
	stinger.repair(stinger.max_hp)
	stinger._refresh_visual()
	_expect(shell.is_visible_in_tree() and not stinger._stinger_magazine.is_visible_in_tree(),
		"restored Stinger reuses the same Blender assembly and starts empty")
	var accepted := stinger.start_drone_reload(10)
	stinger._advance_reload(20.0)
	stinger._refresh_visual()
	_expect(accepted == 10 and stinger.rounds == 10 and stinger._stinger_magazine.is_visible_in_tree(),
		"Stinger reload restores the Blender magazine")

func _engineer_production() -> void:
	var service: AsterEngineering = game.engineering
	var first := service.robots[0]
	var cost: int = game.balance.engineer_price
	game.command_points = 25000
	_hold_fire()
	await _reach_base()
	var panel: AsterTuningPanel = game.hud._tuning
	panel.select_base(AsterTuningPanel.BaseTab.DRONES)
	panel.select_drone(AsterTuningPanel.DroneTab.TECHNICAL)
	panel._fleet_buy.pressed.emit()
	_expect(service.orders.size() == 1 and service.production_left == 15.0 and game.command_points == 25000 - cost,
		"the terminal charges once and starts physical production")
	for index in range(4):
		_expect(game.purchase_engineer(), "engineering production accepts a paid slot")
	_expect(not game.purchase_engineer() and service.population() == 6 and service.orders.size() == 5
		and game.command_points == 25000 - 5 * cost, "the six-unit limit includes queued and active production")
	first.damage(40.0, INF)
	var hp_before := first.hp
	_expect(_buy_and_finish(service.robot_tuning, AsterEngineeringTuning.Robot.HP) and first.hp > hp_before and first.hp < first.max_hp,
		"a robot health upgrade applies to the current crew without erasing its damage")
	var before_auto: int = game.command_points
	_expect(_buy_and_finish(game.fleet_tuning, 0) and game.command_points == before_auto - 2000,
		"fleet replenishment unlocks for both parks for 2000 command points")
	var downed := game.turret_sites[2].wall as AsterStructure
	downed.damage(downed.hp, INF)
	var intact := game.walls[2] as AsterStructure
	const Fort = preload("res://scripts/fortification_tuning.gd")
	var structures: Array[AsterStructure] = [intact, game.gate, game.core]
	for structure in structures:
		structure.damage(34.0, INF)
	var old_max := downed.max_hp
	var fortified_turret: AsterTurret = game.turrets[0]
	var old_turret_max := fortified_turret.max_hp
	fortified_turret.damage(34.0, INF)
	panel.select_base(AsterTuningPanel.BaseTab.FORTIFICATIONS)
	var upgrade: AsterFortificationTuning = game.fortification_tuning
	var hp_path := Fort.branch(Fort.Kind.WALL, Fort.Path.HP)
	var price := upgrade.upgrade_price(hp_path)
	var initial_funds: int = game.command_points
	var bought := _buy_and_finish(upgrade, hp_path)
	_expect(bought and game.command_points == initial_funds - price and downed.hp == 0.0 and downed.max_hp > old_max
		and game.gate.max_hp == game.balance.wall_hp and game.core.max_hp == game.balance.core_hp and fortified_turret.max_hp == old_turret_max,
		"the wall HP purchase preserves destruction and leaves other groups unchanged")
	var armor := true
	for kind in range(structures.size()):
		var structure := structures[kind]
		if kind != Fort.Kind.WALL:
			bought = _buy_and_finish(upgrade, Fort.branch(kind, Fort.Path.HP)) and bought
		bought = bought and is_equal_approx(structure.max_hp, upgrade.stat_for(kind, Fort.Path.HP)) and is_equal_approx(structure.max_hp - structure.hp, 34.0)
		var hp := structure.hp
		armor = _buy_and_finish(upgrade, Fort.branch(kind, Fort.Path.ARMOR)) and armor
		structure.damage(30.0)
		armor = armor and is_equal_approx(hp - structure.hp, AsterDamage.after_armor(30.0, upgrade.stat_for(kind, Fort.Path.ARMOR), 0.0))
	_expect(bought and armor, "all structural health and armor branches work independently and preserve existing damage")
	_expect(_buy_and_finish(upgrade, Fort.branch(Fort.Kind.TURRET, Fort.Path.HP)) and fortified_turret.max_hp > old_turret_max
		and is_equal_approx(fortified_turret.max_hp - fortified_turret.hp, 34.0), "turret fortification strengthens a surviving turret")
	_expect(_buy_and_finish(upgrade, Fort.branch(Fort.Kind.TURRET, Fort.Path.ARMOR)), "turret armor is the eighth branch")
	var turret_hp := fortified_turret.hp
	fortified_turret.damage(30.0)
	_expect(is_equal_approx(turret_hp - fortified_turret.hp, AsterDamage.after_armor(30.0, upgrade.turret_armor(), 0.0)),
		"turret fortification armor mitigates damage on a turret")
	var balance_before: int = game.command_points
	game.set_tuning(false)
	first.damage(first.hp, INF)
	await _frames(35)
	_expect(service.robots.is_empty() and service.orders.size() == 6
		and game.ammo_fleet.orders.size() == 2 and game.command_points == balance_before - cost - 2 * game.balance.drone_price,
		"shared automation orders ordinary paid replacements for both fleets")
	await _frames(870)
	_expect(service.robots.size() == 1 and service.orders.size() == 5 and not is_instance_valid(first),
		"one newly assembled technical drone has left the station and the next is in production")

func _engineer_support() -> void:
	var service: AsterEngineering = game.engineering
	var robot := service.robots[0]
	var accessible := true
	for site: AsterTurretSite in game.turret_sites:
		var work_point := service._service_point(site)
		var route := service._path(robot.global_position, work_point)
		if route.is_empty() or route[-1].distance_to(work_point) > .25:
			accessible = false
			printerr("INACCESSIBLE SITE ", site.title, "  ", work_point, "  ", route)
	_expect(accessible, "every build slot has an unobstructed flight route to its actual installation")
	var outer_site: AsterTurretSite = game.turret_sites[2]
	outer_site.begin()
	for frame in range(2700):
		if outer_site.progress >= .01:
			break
		await physics_frame
	_expect(outer_site.progress >= .01 and robot.assignment == outer_site,
		"a flying engineer reaches the compact front wall and builds the Thresher")
	var initial_progress := outer_site.progress
	var original_player_position := player.global_position
	await _warp(outer_site.position + Vector3(0, .06, -.87))
	player.set_tool(2)
	await _aim(outer_site.attack_position())
	var assisted := false
	for frame in range(14):
		player.repair_target(1.0 / 60.0)
		assisted = assisted or game.hud._work_line.text.begins_with("СТРОИТЕЛЬСТВО")
		await physics_frame
	_expect(outer_site.progress > initial_progress and assisted, "the operator can help build the Thresher by aiming at its live frame on the low deck")
	outer_site.repair(game.balance.construction_work[outer_site.type])
	await _warp(original_player_position)
	player.set_tool(1)
	var dock_spot := service._parking_spot(robot.parking_slot)
	robot.global_position = Vector3(0, 7.07, -2.0)
	for frame in range(2100):
		if not robot.is_traveling() and robot.global_position.distance_to(dock_spot) < .10:
			break
		await physics_frame
	_expect(not robot.is_traveling() and robot.global_position.distance_to(dock_spot) < .10
		and dock_spot.distance_to(game.ammo_fleet.drones[0]._dock()) > 1.5,
		"an idle engineer returns from the marked yard spot and lands apart from the ammo drones")
	robot.damage(50.0, INF)
	var damaged := robot.hp
	await _frames(92)
	_expect(robot.hp > damaged and robot.servicing, "an idle engineer repairs itself at the depot")
	await _frames(150)
	robot.global_position = Vector3(-2.3, 7.28, -2.65)
	service._plan_left = 3.0
	robot.set_task(null, false, PackedVector3Array())
	player.alive = false
	var ground: AsterBug = game.assault.spawn_enemy(robot.global_position + Vector3.BACK * 1.16)
	ground.state = &"inside"
	var attacked := false
	for frame in range(120):
		await physics_frame
		if robot.hp < robot.max_hp:
			attacked = true
			break
	_expect(attacked, "a ground beetle inside the base deliberately attacks an engineer")
	player.alive = true
	robot.set_physics_process(false)
	await _warp(Vector3(1.0, 7.08, -1.65))
	robot.global_position = Vector3(-2.3, 7.08, -2.65)
	var flyer := game.assault.spawn_enemy(robot.global_position + Vector3.UP * 1.8 + Vector3.BACK * 0.9, AsterBug.Kind.FLYER) as AsterFlyingBug
	await _frames(2)
	flyer._update_player_sight(1.0)
	_expect(flyer._choose_victim() == player, "a flyer prefers the visible player over an engineer")
	player.alive = false
	_expect(flyer._choose_victim() == robot, "a flyer can target a nearby engineer in the courtyard")
	player.alive = true
	var section: AsterStructure = game.gate
	for index in range(3):
		section.damage(180.0, INF)
		service.work(section, 180.0, true)
	var maximum_reward := floori(section.max_hp / game.balance.repair_hp_per_command_point)
	_expect(game.command_points == maximum_reward, "effective manual repair pays once up to the target's health budget")

func _warehouse_orders() -> void:
	const Rifle = AsterSupply.Ammo.RIFLE
	const Rocket = AsterSupply.Ammo.BULBA
	const Shell = AsterSupply.Ammo.DREADNOUGHT
	var warehouse: AsterSupply = game.warehouse
	_expect(warehouse.stock(Rifle) == 10000 and warehouse.stock(Rocket) == 1000
		and warehouse.stock(Shell) == 360 and game.turrets[0].rounds == game.turrets[0].capacity(),
		"the warehouse and turret magazines are stocked on a fresh session")
	_hold_fire()
	warehouse.take(Rifle, 120)
	warehouse.take(Rocket, 10)
	var near := Vector3(1.56, 7.11, -8.0)
	player.reserve -= 4
	await _warp(near)
	_expect(player.reserve == game.balance.rifle_reserve and warehouse.stock(Rifle) == 9876 and warehouse.stock(Rocket) == 990,
		"rifle refills debit only rifle stock")
	game.command_points = 40
	_expect(not game.purchase_ammo(Rifle, 80), "manual orders must start at the supply terminal")
	await _reach_station(AsterTuningPanel.Page.COMMANDER)
	var commander: AsterCommandPanel = game.hud._command_panel
	commander.select_tab(AsterCommandPanel.Tab.STOCK)
	var purchase := commander._stock
	purchase._type.item_selected.emit(Rifle)
	_expect(purchase._type.selected == Rifle and purchase._quantity.max_value == warehouse.capacity(Rifle),
		"the ammo selector chooses the caliber and capacity for arbitrary quantities")
	purchase._quantity.value = 80
	_expect(purchase.visible and not purchase._buy.disabled and warehouse.price(Rifle, 80) == 4, "a custom amount previews its rounded cost")
	purchase._buy.pressed.emit()
	_expect(game.command_points == 36 and warehouse.stock(Rifle) == 9876 and warehouse.reserved(Rifle) == 80 and warehouse.free_space(Rifle) == 44,
		"ordering debits command points and reserves space without producing ammunition early")
	_expect(not game.purchase_ammo(Rifle, 45) and not game.purchase_ammo(-1, 1) and game.command_points == 36,
		"invalid orders and orders exceeding reserved space never charge")
	_expect(game.purchase_ammo(Rifle, 44) and warehouse.reserved(Rifle) == 124 and warehouse.free_space(Rifle) == 0,
		"two orders share the same capacity and can land together")
	game.set_tuning(false)
	await _frames(301)
	var logistics: AsterCargoDrops = game.cargo_drops
	_expect(logistics._courier.visible and logistics._crate.visible and logistics._courier.position.y > logistics._landing.y + 9.0 and warehouse.stock(Rifle) == 9876,
		"the orbital drone carries the cargo before landing")
	await _frames(266)
	_expect(logistics._touchdown and logistics._courier.global_position.is_equal_approx(logistics._landing)
		and logistics._crate.visible and warehouse.stock(Rifle) == 9876, "a drone touches down on the warehouse and unloads before stock is credited")
	await _frames(35)
	_expect(warehouse.stock(Rifle) == 10000 and warehouse.reserved(Rifle) == 0 and not logistics._crate.visible
		and warehouse.return_left() > 0.0, "stock is credited once after unloading and the drone departs empty")
	await _frames(260)
	_expect(warehouse.stock(Rifle) == 10000 and not logistics._courier.visible
		and logistics._courier.global_position.is_equal_approx(logistics._release), "the empty drone returns to the ship without duplicating the delivery")
	var bookings := AsterSupply.new(game.balance)
	bookings.take(Rifle, 5)
	bookings.take(Rocket, 1)
	bookings.order(Rifle, 5, 20)
	bookings.order(Rocket, 1, 20)
	_expect(is_equal_approx(bookings.next_shipment(Rocket).departure, bookings.next_shipment(Rifle).arrival + game.balance.orbital_return_time),
		"the next shipment waits for the single orbital drone to return")

	await _reach_base()
	game.hud._tuning.select_base(AsterTuningPanel.BaseTab.STOCK)
	game.command_points = 4100
	_expect(_buy_and_finish(warehouse, AsterSupply.Path.CAPACITY) and warehouse.capacity(Rifle) == 11000
		and warehouse.stock(Rifle) == 10000, "a warehouse extension adds capacity without supplying free rounds")
	_expect(_buy_and_finish(warehouse, AsterSupply.Path.AUTOMATION) and game.command_points == 2000, "auto ordering unlocks for 2000 command points")
	warehouse.take(Rocket, 900)
	var refill := warehouse.free_space(Rocket)
	var cost := warehouse.price(Rocket, refill)
	game.set_tuning(false)
	await _frames(45)
	_expect(warehouse.reserved(Rocket) == refill and warehouse.reserved(Rifle) == 0 and game.command_points == 2000 - cost,
		"the warehouse orders the lowest fill ratio by itself and charges the normal price")
	_expect(game.hud._event_lines[0].visible and "Автозакупка" in game.hud._event_lines[0].text
		and "−%d КО" % cost in game.hud._event_lines[0].text, "the HUD reports a successful automatic order and the command points spent")
	await _frames(65)
	_expect(warehouse.reserved(Rocket) == refill and game.command_points == 2000 - cost,
		"automatic orders wait for the pending flight instead of reserving more stock")
	_expect(warehouse.automatic_order(0) == Vector2i(-1, 0), "automatic supply does not place orders without command points")

func _competing_drones() -> void:
	var warehouse: AsterSupply = game.warehouse
	var fleet: AsterAmmoFleet = game.ammo_fleet
	const Thresher = AsterSupply.Ammo.THRESHER
	var first: AsterTurret = game.turrets[0]
	var second: AsterTurret = game.turrets[1]
	var spare: AsterTurret = game.turrets[2]
	first.rounds = 0
	second.rounds = 0
	spare.rounds = 500
	warehouse.take(Thresher, warehouse.stock(Thresher) - 130)
	await _frames(25)
	var left := first.delivery_drone
	var right := second.delivery_drone
	_expect(left != null and right != null and left != right and spare.delivery_drone == null,
		"the two drones each reserve a different empty turret before a partially stocked one")
	if left == null or right == null:
		return
	for frame in range(800):
		if left.payload + right.payload == 130:
			break
		await physics_frame
	_expect(mini(left.payload, right.payload) == 30 and maxi(left.payload, right.payload) == 100
		and warehouse.stock(Thresher) == 0, "the two drones take one full and one partial load from the same stock")
	var flying_load := left.payload
	var destroyed_load := right.payload
	game.bug_blast(right.attack_position(), INF, .24, false, INF)
	_expect(fleet.drones.size() == 1 and second.delivery_drone == null and warehouse.stock(Thresher) == 0,
		"a destroyed drone releases its target and loses its cargo")
	await _frames(900)
	_expect(first.rounds == flying_load and second.rounds == 0 and flying_load + destroyed_load == 130,
		"the surviving flight delivers its own cargo without duplicating the lost load")
	warehouse.return_rounds(Thresher, 30)
	for frame in range(1420):
		if second.rounds > 0:
			break
		await physics_frame
	_expect(second.rounds > 0, "the surviving drone changes target and services the other turret")
	await _reach_base()
	game.hud._tuning.select_base(AsterTuningPanel.BaseTab.DRONES)
	game.command_points = 2000
	var funds: int = game.command_points
	for index in range(9):
		game.hud._tuning._fleet_buy.pressed.emit()
	_expect(fleet.drones.size() == 1 and fleet.population() == 10 and fleet.orders.size() == 9
		and game.command_points == funds - 9 * game.balance.drone_price and not game.purchase_drone(),
		"reload orders reserve up to ten slots without granting instant drones")
	await _frames(905)
	_expect(fleet.drones.size() == 2 and fleet.orders.size() == 8, "a reload drone joins the active fleet only after finishing production")

func _turret_specialists() -> void:
	const Type = AsterTurretTuning.Type
	const Path = AsterTurretTuning.Path
	var counts := [0, 0, 0, 0]
	for turret: AsterTurret in game.turrets:
		counts[turret.tuning.type] += 1
	_expect(counts == [6, 1, 2, 4], "the fort fits six Threshers, one Stinger, two Dragonflies and four Bulbas")
	var rocket_sites: Array[Vector3] = []
	var rear_mounts: Array[Vector3] = []
	for index in range(1, 5):
		rear_mounts.append(_mount_position("BULBA_%02d" % index))
	for site: AsterTurretSite in game.turret_sites:
		if site.type == Type.BULBA:
			rocket_sites.append(site.position)
	_expect(rocket_sites == rear_mounts, "the four Bulba sites are spread along the rear wall")
	_hold_fire()
	var stinger: AsterTurret = game.turrets[6]
	var dragonfly: AsterTurret = game.turrets[7]
	var bulba: AsterTurret = game.turrets[9]
	var world := player.get_world_3d()
	var elevated := true
	for turret: AsterTurret in game.turrets.slice(6):
		var position := turret.global_position
		var deck := AsterArt.ray(world, position + Vector3.UP, position - Vector3.UP, AsterArt.SOLID)
		var lowest_roof: float = AsterStructure.WALL_HEIGHT + game.gate.global_position.y
		elevated = elevated and position.y > lowest_roof - 0.02 and not deck.is_empty() and position.distance_to(deck.position) < 0.02
	_expect(elevated, "all specialist fixtures and live sites sit on their physical roofs or platforms")
	var at := Vector3(stinger.position.x + .35, 0.06, 41)
	var near: AsterBug = game.assault.spawn_enemy(at + Vector3(0, 0, -2))
	var farther: AsterBug = game.assault.spawn_enemy(at + Vector3(1.7, 0, 2))
	near.max_hp = 320
	farther.max_hp = 200
	farther.hp = 12
	farther._zone_armor = game.balance.ram_zone_armor
	for bug in [near, farther]:
		bug.set_physics_process(false)
	var pivot := stinger._head.global_position
	_expect(stinger._find_enemy([near, farther], pivot) == farther, "Stinger prioritizes body armor over distance, maximum and remaining health")
	farther._zone_armor = near._zone_armor
	_expect(stinger._find_enemy([farther, near], pivot) == near, "Stinger breaks armor ties by distance")
	var flyer: AsterBug = game.assault.spawn_enemy(at + Vector3(0, 9, 0), AsterBug.Kind.FLYER)
	flyer.set_physics_process(false)
	var director: AsterAssault = game.assault
	var clusters := director.ground_clusters(director.enemies, 25.0)
	var narrow := director.ground_clusters([near, farther, flyer], 1.0)
	_expect(clusters.size() == 2 and clusters[near] == 2 and clusters[farther] == 2 and not clusters.has(flyer)
		and narrow[near] == 1 and narrow[farther] == 1, "Bulba cluster counts include close ground targets only and respect the requested roster and reach")
	_expect(dragonfly._find_enemy([near, farther], dragonfly._head.global_position) == null and dragonfly._find_enemy([near, flyer], dragonfly._head.global_position) == flyer, "Dragonfly tracks flying targets only")
	_expect(stinger._find_enemy([flyer], pivot) == null, "Stinger ignores airborne targets")
	farther._zone_armor = game.balance.ram_zone_armor
	stinger.rounds = 1
	dragonfly.rounds = 4
	var near_health := near.hp
	var flyer_health := flyer.hp
	await _frames(180)
	_expect(stinger.shots_fired == 1 and not is_instance_valid(farther) and near.hp == near_health, "Stinger fires on the better armored target")
	_expect(stinger.tuning.firing_rate() < 0.60, "Stinger fires slowly")
	_expect(dragonfly.shots_fired > 0 and flyer.hp < flyer_health, "Dragonfly fires on the airborne target")
	near.hp = 275
	var aim: Vector3 = near.hit_point()
	var solid_cover := AsterArt.collider(game, Vector3(30, 3.8, 0.65), Vector3(0, 1.9, aim.z - 3.2), AsterArt.SOLID)
	await _frames(3)
	_expect(not AsterArt.ray(bulba.get_world_3d(), bulba._head.global_position, aim, AsterArt.SOLID).is_empty(), "line to the rocket target is blocked")
	bulba.rounds = 1
	await _frames(255)
	_expect(bulba.shots_fired == 1 and is_instance_valid(near) and near.hp < 275, "Bulba arcs a rocket over cover and damages the target")
	var first_scorch: MeshInstance3D = game.effects._scorches.front() if not game.effects._scorches.is_empty() else null
	_expect(game.effects._next_blast > 0 and is_instance_valid(first_scorch) and first_scorch.mesh.get_surface_count() == 1, "a Bulba impact creates a dedicated blast and a ground-conforming scorch")
	near.hp = 2500
	var next_bulba: AsterTurret = game.turrets[10]
	var last_bulba: AsterTurret = game.turrets[11]
	next_bulba.rounds = 3
	last_bulba.rounds = 2
	var launch_at: Array[int] = []
	var shots := 0
	for frame in range(240):
		await physics_frame
		var launched := next_bulba.shots_fired + last_bulba.shots_fired
		while shots < launched:
			launch_at.append(frame)
			shots += 1
		if shots == 5:
			break
	var sequential := launch_at.size() == 5
	for index in range(1, launch_at.size()):
		sequential = sequential and launch_at[index] - launch_at[index - 1] >= 16
	_expect(sequential and next_bulba.rounds == 0 and last_bulba.rounds == 0, "Bulba launches full and partial salvos one rocket at a time across the battery")
	_expect(is_instance_valid(first_scorch), "the scorch stays after the initial smoke clears")

	solid_cover.queue_free()
	bulba.rounds = 0
	game.ammo_fleet.drones[0].dispatch(bulba)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_INHERIT
	await _frames(1040)
	_expect(game.ammo_fleet.drones[0].flights_completed > 0, "a roof battery still receives ammunition from the shared fleet")
	await _frames(230)
	_expect(not is_instance_valid(first_scorch), "the scorch mark fades and frees its mesh")

	await _reach_tuning()
	game.combat_points = 5000
	var panel: AsterTuningPanel = game.hud._tuning
	panel.select_armory(Type.STINGER)
	var range_before_stinger := stinger.tuning.stat(Path.RANGE)
	_expect(_buy_and_finish(stinger.tuning, Path.RANGE) and stinger.tuning.stat(Path.RANGE) > range_before_stinger
		and dragonfly.tuning.upgrade_level(Path.RANGE) == 0 and game.turret_tuning.upgrade_level(Path.RANGE) == 0,
		"upgrades are isolated by turret type")
	panel.select_armory(Type.DREADNOUGHT)
	var artillery: AsterTurretTuning = game.turret_tunings[Type.DREADNOUGHT]
	var support_range := AsterTurretTuning.SupportPath.RANGE
	var range_before := artillery.stat(support_range)
	_expect(panel.card_for(artillery, support_range) != null and _buy_and_finish(artillery, support_range)
		and artillery.stat(support_range) > range_before and game.dreadnoughts.is_empty(),
		"the Dreadnought tab upgrades the future battery independently of automatic turrets")
	game.set_tuning(false)

func _specialist_upgrade_paths() -> void:
	const Type = AsterTurretTuning.Type
	const Stinger = AsterTurretTuning.StingerPath
	const Bulba = AsterTurretTuning.BulbaPath
	_hold_fire()
	await _reach_tuning()
	game.combat_points = 50000
	var panel: AsterTuningPanel = game.hud._tuning
	var stinger: AsterTurretTuning = game.turret_tunings[Type.STINGER]
	panel.select_armory(Type.STINGER)
	_expect(panel.card_for(stinger, Stinger.PENETRATION).caption.text == "Бронепробитие"
		and panel.card_for(stinger, AsterTurretTuning.Path.STABILITY) == null and panel._cards.size() == 4,
		"Stinger offers three upgrade branches and special ammo with fixed accuracy")
	var original_rate := stinger.firing_rate()
	var original_penetration := stinger.penetration()
	var stinger_upgraded := _buy_and_finish(stinger, Stinger.PENETRATION)
	var base_penetration := stinger.penetration()
	var gauss_turret: AsterTurret = game.turrets[6]
	var plating := gauss_turret._head.get_node(^"up_penetration_1_head") as MeshInstance3D
	_expect(stinger_upgraded and stinger.firing_rate() == original_rate and base_penetration > original_penetration
		and is_equal_approx(game.balance.stinger_spread, 0.004 * (1.0 - 0.81))
		and plating.is_visible_in_tree(),
		"the fixed spread uses the former high accuracy and penetration still installs its visual module")
	var shot := Vector3(0, 40, 30)
	game.fire_round(shot, Vector3.BACK, 20.0, 83.0, true, shot, Vector3.RIGHT, Type.STINGER)
	var gauss: AsterBallistics.Round = game.ballistics._rounds.back()
	_expect(is_equal_approx(gauss.penetration, base_penetration), "the Stinger penetration branch reaches the actual Gauss projectile")
	_expect(_buy_and_finish(stinger, AsterTurretTuning.Path.SPECIAL_AMMO)
		and is_equal_approx(stinger.penetration(), base_penetration + game.balance.piercing_penetration_bonus),
		"the armor-piercing ammunition bonus stacks with Stinger tuning")

	panel.select_armory(Type.BULBA)
	var bulba: AsterTurret = game.turrets[9]
	var rockets := bulba.tuning
	var salvo_card := panel.card_for(rockets, Bulba.SALVO_SIZE)
	var values := salvo_card.readout
	var cards_correct := panel.card_for(rockets, Bulba.SALVO_PAUSE).caption.text == "Пауза между залпами (с)"
	cards_correct = cards_correct and panel.card_for(rockets, Bulba.BLAST_RADIUS).caption.text == "Радиус взрыва (м)"
	_expect(cards_correct and values[0].text == "3" and values[1].text == "4"
		and values[2].text == "5" and salvo_card.caption.text == "Ракет в залпе (шт.)" and panel.card_for(rockets, Bulba.SPECIAL_AMMO).get_index() > salvo_card.get_index(),
		"the Bulba panel shows five tuning paths with current, next and max figures followed by cluster ammunition")
	var salvo_progresses := _buy_and_finish(rockets, Bulba.SALVO_SIZE)
	var left_block := bulba._visual_carriage.get_node(^"up_salvo_1_carriage") as MeshInstance3D
	var right_block := bulba._visual_carriage.get_node(^"up_salvo_2_carriage") as MeshInstance3D
	salvo_progresses = salvo_progresses and left_block.visible and not right_block.visible
	salvo_progresses = salvo_progresses and _buy_and_finish(rockets, Bulba.SALVO_SIZE)
	panel.refresh()
	_expect(salvo_progresses and right_block.visible and salvo_card.button.disabled and values[1].text == "—"
		and values[0].text == "5", "each Bulba rack rank adds one rocket, with a cap of five")
	var default_pause := rockets.stat(Bulba.SALVO_PAUSE)
	var default_radius := rockets.rocket_radius()
	for path in [Bulba.SALVO_PAUSE, Bulba.BLAST_RADIUS]:
		for level in range(rockets.level_cap(path)):
			_buy_and_finish(rockets, path)
	var pause := rockets.stat(Bulba.SALVO_PAUSE)
	var radius := rockets.rocket_radius()
	var base_rank := bulba._base_model.get_node(^"up_radius_5_base") as MeshInstance3D
	_expect(pause < default_pause and radius > default_radius and base_rank.visible,
		"Bulba cooldown and blast upgrades improve their own stats and install visible components")
	panel.select_armory(Type.DREADNOUGHT)
	_expect(panel._cards.size() == 5, "the Dreadnought offers reload, range, blast radius, capacity and HE shells")
	game.set_tuning(false)

	var target: AsterBug = game.assault.spawn_enemy(Vector3(bulba.global_position.x, 0.1, 33.0))
	target.hp = 10000
	target.set_physics_process(false)
	bulba.rounds = 7
	for frame in range(185):
		await physics_frame
		if bulba.shots_fired == 5:
			break
	var last: AsterBallistics.Round = game.ballistics._rounds.back() if not game.ballistics._rounds.is_empty() else null
	_expect(bulba.shots_fired == 5 and bulba.rounds == 2 and is_equal_approx(bulba._shot_timer, pause)
		and last != null and is_equal_approx(last.blast_radius, radius), "an upgraded Bulba launches five enlarged blasts and starts its pause after the last one")
	await _frames(floori(pause * 60.0) - 12)
	_expect(bulba.shots_fired == 5, "a Bulba cannot start its next salvo while the full post-launch pause is active")
	await _frames(80)
	_expect(bulba.shots_fired == 7 and bulba.rounds == 0, "a tuned Bulba still fires a partial salvo when ammunition runs low")


func _oversized_drone_delivery() -> void:
	var turret: AsterTurret = game.turrets[0]
	_hold_fire(turret)
	var drone: AsterAmmoDrone = game.ammo_fleet.drones[0]
	for other: AsterTurret in game.turrets:
		other.rounds = other.capacity()
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_INHERIT
	for rank in range(AsterTuning.MAX_LEVEL):
		drone.upgrades.apply_upgrade(AsterDroneTuning.Path.PAYLOAD)
		drone.upgrades.apply_upgrade(AsterDroneTuning.Path.SPEED)
	var stock: int = game.warehouse.stock(AsterSupply.Ammo.THRESHER)
	turret.rounds = 150
	await _frames(15)
	_expect(drone.flight == AsterAmmoDrone.Flight.PARKED, "an oversize crate waits until its usable load fits")
	turret.rounds = 0
	var carried_full_load := false
	var reload_started := false
	for frame in range(540):
		await physics_frame
		carried_full_load = carried_full_load or drone.payload == 1000
		reload_started = reload_started or (turret.reload_left > 0.0 and turret.rounds == 0 and not turret.ready_to_fire())
		if turret.rounds == 1000 and drone.flight == AsterAmmoDrone.Flight.PARKED:
			break
	_expect(carried_full_load and reload_started and drone.flights_completed == 1 and turret.rounds == 1000 and drone.payload == 0,
		"a 1300-round drone fills a 1000-round turret after a full reload")
	_expect(game.warehouse.stock(AsterSupply.Ammo.THRESHER) == stock - 1000, "the oversized shipment draws only the usable quantity")
	await _frames(15)
	_expect(drone.flight == AsterAmmoDrone.Flight.PARKED, "the drone parks once the ammunition crate is full")

func _rank_visible(path: int, rank: int) -> bool:
	for layer: AsterCarbineModel.Layer in player._carbine._branches[path]:
		if layer.first == rank and layer.mesh.visible:
			return true
	return false

func _rifle_tuning_tab() -> void:
	const Path = AsterRifleTuning.Path
	_hold_fire()
	var tuning := player.rifle_tuning
	await _reach_tuning()
	var panel: AsterTuningPanel = game.hud._tuning
	panel.select_armory(5)
	_expect(game.tuning_open and panel.armory_tab == 5 and not paused and panel.card_for(tuning, Path.RESERVE).visible
		and panel.card_for(tuning, Path.RANGE).visible and is_equal_approx(tuning.stat(Path.RANGE), 90.0),
		"the rifle tab shows six upgrades including reserve capacity and range")
	_expect(not game.purchase_tuning(tuning, Path.ACCURACY), "rifle tuning respects available funds")
	_expect(tuning.upgrade_price(Path.ACCURACY) == 90 and panel.card_for(tuning, Path.ACCURACY)._time.text.ends_with("2 с"),
		"rifle upgrades use the same duration and price tiers")
	game.combat_points = 40000
	_expect(not game.purchase_tuning(game.turret_tuning, AsterTurretTuning.Path.RATE), "the rifle tab cannot purchase turret ranks")
	player.magazine -= 1
	player.reload_rifle()
	var starting_duration := player.reload_left
	for path in range(Path.size()):
		if path in [Path.RATE, Path.DAMAGE]:
			_expect(panel.card_for(tuning, path) == null and not game.purchase_tuning(tuning, path)
				and tuning.stat(path, 5) == tuning.stat(path, 0), "fixed rifle stats cannot be bought")
			continue
		var base := tuning.stat(path)
		var prior: int = game.combat_points
		var price := tuning.upgrade_price(path)
		panel.card_for(tuning, path).button.pressed.emit()
		tuning.advance_upgrades(tuning.upgrade_time(path))
		var model_installed: bool = _rank_visible(path, 1) and not _rank_visible(path, 2)
		_expect(tuning.upgrade_level(path) == 1 and tuning.stat(path) > base and game.combat_points == prior - price and model_installed,
			"rifle buy applies rank one to path %d" % path)
		for index in range(4):
			_buy_and_finish(tuning, path)
		_expect(tuning.upgrade_level(path) == 5 and _rank_visible(path, 5)
			and not game.purchase_tuning(tuning, path), "rifle path %d reaches the fifth rank and caps spending" % path)
	_expect(is_equal_approx(tuning.stat(Path.RANGE), 150.0), "fully tuned rifle reaches 150 metres")
	_expect(player.reserve == game.balance.rifle_reserve and player.reserve_capacity() == 1000, "a larger reserve does not hand out ammunition")
	game.set_tuning(false)
	_expect(player.magazine_capacity() == 200 and player.magazine == 99 and player.reload_left == starting_duration and tuning.magazine_draw_extension() > 0.0
		and _rank_visible(Path.MAGAZINE, 5) and player._rifle_magazine.scale == Vector3.ONE,
		"an upgraded magazine can hold 200 without creating ammunition or changing an active reload")
	player._advance_reload(starting_duration)
	_expect(player.magazine == game.balance.rifle_magazine and player.reserve == game.balance.rifle_reserve - 1,
		"the active reload completes with its original capacity")
	var reserve_before := player.reserve
	player.reload_rifle()
	_expect(is_equal_approx(player.reload_left, game.balance.rifle_reload), "the next reload keeps its original duration")
	await _frames(79)
	_expect(player.magazine == 200 and player.reserve == reserve_before - 100 and is_zero_approx(player.reload_left)
		and player._rifle_magazine.position.is_equal_approx(AsterPlayer.MAGAZINE_SEAT),
		"an upgraded reload draws the extra rounds from reserve and seats the taller magazine")
	var start_reserve := player.reserve
	var start_magazine := player.magazine
	var at := Vector3(0, 0.07, 3.4)
	await _warp(Vector3(0, 0.07, 7.5))
	var target: AsterBug = game.assault.spawn_enemy(at)
	target.set_physics_process(false)
	var hp := target.hp
	await _aim(target.hit_point())
	await _press(&"fire", 1)
	_expect(target.hp < hp and target.hp >= hp - tuning.stat(AsterRifleTuning.Path.DAMAGE) and player.magazine == start_magazine - 1 and player.reserve == start_reserve, "fixed damage is used by the real rifle projectile")
	_expect(player._recoil < 0.04 and player._shot_timer <= 1.0 / 11.5 + 0.0001, "upgraded recoil and fixed cadence affect the live shot")
	await _frames(24)
	await _warp(Vector3(0, 0.07, 15.0))
	await _aim(Vector3(0, 1.4, 39.0))
	player.fire_rifle()
	var projectile: AsterBallistics.Round = game.ballistics._rounds.back()
	_expect(is_equal_approx(projectile.penetration, 2.0 * game.balance.rifle_penetration),
		"the rifle projectile carries the weapon's upgraded penetration")

func _operator_tuning() -> void:
	const Path = AsterPlayerTuning.Path
	_hold_fire()
	var gate: AsterStructure = game.gate
	await _warp(AsterRedCanyon.authored(Vector3(-8.0, 1.18, 12.82)))
	await _aim(gate.global_position + Vector3.UP)
	player.interaction.start()
	var stock_access := player.interaction.access_left
	_expect(not gate.gate_open and is_equal_approx(stock_access, game.balance.gate_access_time),
		"the stock gate action has a timed confirmation")
	await _warp(game.tuning_terminal.global_position + Vector3.FORWARD * 1.85 + Vector3.UP * 0.08)
	_expect(not gate.gate_open and player.interaction.access_left == 0.0, "walking out of reach cancels the pending gate command")
	player.hp = 72.0
	var stock_speed := player.move_speed()
	var tuning := player.operator_tuning
	game.combat_points = 20000
	await _reach_tuning()
	var panel: AsterTuningPanel = game.hud._tuning
	panel.select_armory(6)
	_expect(panel.armory_tab == 6 and panel._cards.size() == 7 and tuning.path_count() == 4,
		"the equipment tab shows health, armor, three repair paths, thermal vision and sealing")
	var fitted := true
	for path in [Path.HEALTH, Path.ARMOR]:
		for level in range(AsterTuning.MAX_LEVEL):
			fitted = _buy_and_finish(tuning, path) and fitted
		fitted = fitted and tuning._repair_modules[path].visible and tuning._rifle_modules[path].visible
	_expect(fitted and is_equal_approx(player.move_speed(), stock_speed),
		"operator gear fits both tools and keeps the existing movement speed")
	_expect(player.max_hp == 150.0 and player.hp == 122.0, "max health increases while retaining prior injury")
	game.set_tuning(false)
	player.damage(20.0)
	_expect(player.hp == 112.0, "upgraded operator armor uses the normal damage calculation")
	await _warp(AsterRedCanyon.authored(Vector3(-8.0, 1.18, 12.82)))
	await _aim(gate.global_position + Vector3.UP)
	player.interaction.start()
	_expect(is_equal_approx(player.interaction.access_left, stock_access), "equipment upgrades keep the existing command delay")
	await _frames(9)
	_expect(gate._gate_motion > 0.0, "the gate command starts the motor animation")
	await _frames(68)
	_expect(gate.gate_open, "the command opens the gate fully")
	await _warp(game.field_hospital.global_position + Vector3.UP * 0.05)
	await _frames(160)
	_expect(player.hp == player.max_hp, "the hospital heals to the improved health maximum")
	player.damage(10000.0, INF)
	await _frames(310)
	_expect(player.alive and player.hp == player.max_hp and player.max_hp == 150.0 and tuning.upgrade_level(Path.ARMOR) == 5,
		"respawning keeps operator upgrades during the same session")

func _repair_tuning() -> void:
	const Path = AsterRepairTuning.Path
	_hold_fire()
	var tuning := player.repair_tuning
	var wall: AsterStructure = game.walls[4]
	var gate: AsterStructure = game.gate
	wall.damage(100.0, INF)
	gate.damage(100.0, INF)
	var outside := gate.global_position + Vector3(0, 0.08, 4.83)
	var outer: AsterStructure = game.outer_gate
	outer.toggle_gate()
	await _frames(70)
	await _warp(outside)
	await _aim(gate.global_position + Vector3.UP * 1.55)
	player.set_tool(2)
	var before := gate.hp
	await _press(&"fire", 6)
	_expect(gate.hp == before, "the stock repair ray cannot reach the distant gate")
	await _reach_tuning()
	var panel: AsterTuningPanel = game.hud._tuning
	panel.select_armory(6)
	game.combat_points = 20000
	panel.refresh()
	_expect(panel.card_for(tuning, Path.AREA).button.text == "Приобрести · 10 000 БО" and panel.card_for(tuning, Path.AREA)._time.text.ends_with("15 с"),
		"the repair tab exposes the area technology before other repairs are upgraded")
	panel.card_for(tuning, Path.AREA).button.pressed.emit()
	_expect(game.combat_points == 10000 and tuning.stat(Path.AREA) == 0.0 and not game.purchase_tuning(tuning, Path.AREA),
		"area repair charges once and has no combat effect while pending")
	for level in range(AsterTuning.MAX_LEVEL):
		tuning.apply_upgrade(Path.RANGE)
	tuning.apply_upgrade(Path.RATE)
	game.set_tuning(false)
	if not outer.gate_open:
		await _frames(70)
		outer.toggle_gate()
		await _frames(70)
	await _warp(outside)
	player.set_tool(2)
	await _aim(gate.global_position + Vector3.UP * 1.55)
	var wall_before := wall.hp
	await _press(&"fire", 9)
	_expect(gate.hp - before > game.balance.repair_rate * 9.0 / 60.0 and wall.hp == wall_before,
		"range and work-rate upgrades work through the normal tool before area repair unlocks")
	_expect(game.hud._work_line.visible and game.hud._work_line.text == "РЕМОНТ  %d%%" % floori(gate.hp / gate.max_hp * 100.0),
		"manual repair reports the actual restored health percentage")
	tuning.advance_upgrades(15.0)
	_expect(tuning._modules[Path.AREA].visible and tuning._modules[Path.RANGE].visible and tuning._modules[Path.RATE].visible,
		"all three repair upgrades add modules to the held tool")
	outer.damage(100.0, INF)
	if outer.gate_open:
		outer.toggle_gate()
		await _frames(70)
	await _warp(gate.global_position.lerp(outer.global_position, .5) + Vector3.UP * .08)
	await _aim(gate.global_position + Vector3.UP * 1.55)
	var outer_before := outer.hp
	before = gate.hp
	await _press(&"fire", 12)
	var repaired := gate.hp - before
	_expect(repaired > 0.0 and is_equal_approx(outer.hp - outer_before, repaired * game.balance.area_repair_fraction),
		"area repair delivers full work to the inner gate and a weaker beam to the outer gate")
	gate.repair(gate.max_hp)
	await _press(&"fire", 5)
	_expect(game.hud._work_line.visible and game.hud._work_line.text.begins_with("ПЛОЩАДНОЙ РЕМОНТ"),
		"secondary-only work is reported when an aimed gate is already fully repaired")
	gate.damage(24.0, INF)
	var shield_contact := outer.closest_point(player.eye.global_position)
	var shield_point := player.eye.global_position.lerp(shield_contact, 0.55)
	var shield := AsterArt.collider(game, Vector3(.84, .80, .22), shield_point, AsterArt.SOLID)
	await _frames(3)
	outer_before = outer.hp
	before = gate.hp
	await _press(&"fire", 9)
	_expect(gate.hp > before and outer.hp == outer_before, "secondary beam stops at cover in the lock")
	shield.queue_free()
	outer.damage(outer.hp, INF)
	gate.damage(24.0, INF)
	await _frames(3)
	before = gate.hp
	await _press(&"fire", 9)
	_expect(gate.hp > before and outer.hp == 0.0, "area repair leaves a destroyed gate for direct restoration")

func _daylight_support_and_hospital() -> void:
	_hold_fire()
	var world := player.get_world_3d()
	var authored: bool = game.dreadnoughts.is_empty()
	var supports := true
	for index in range(1, 3):
		var id := "DREADNOUGHT_%02d" % index
		var site := game.get_node_or_null(NodePath(id)) as AsterTurretSite
		if site == null:
			authored = false
			continue
		var at := site.global_position
		var deck := AsterArt.ray(world, at + Vector3.UP, at + Vector3.DOWN, AsterArt.SOLID)
		supports = supports and not deck.is_empty() and absf(deck.position.y - at.y) < 0.16
		authored = authored and at.is_equal_approx(_mount_position(id)) and site.can_order()
	_expect(authored and supports, "both command roof sockets are empty and buildable")
	var cycle: AsterDaylight = game.daylight
	_expect(cycle.elapsed < 1.0 and not cycle.dark and cycle.phase_title() == "СВЕТЛАЯ НОЧЬ"
		and AsterDaylight.LIGHT_NIGHT_LENGTH == 150.0 and AsterDaylight.DARK_NIGHT_LENGTH == 450.0,
		"the match starts in the shorter moonlit phase")
	cycle.set_clock(AsterDaylight.LIGHT_NIGHT_LENGTH * 0.5)
	var light_power := 0.0
	var light_fixtures := 0
	for light in cycle._fixtures:
		light_fixtures += int(light.visible)
		light_power += light.light_energy if light.visible else 0.0
	cycle.set_clock(380.0)
	var dark_power := 0.0
	var dark_fixtures := 0
	for light in cycle._fixtures:
		dark_fixtures += int(light.visible)
		dark_power += light.light_energy if light.visible else 0.0
	_expect(light_fixtures == dark_fixtures and dark_fixtures == cycle._fixtures.size() and dark_fixtures >= 24
		and light_power > 0.0 and dark_power > light_power,
		"outpost fixtures stay on in both phases and shine brighter in dark night")
	player.damage(45.0, INF)
	var hurt := player.hp
	var approach: Vector3 = game.field_hospital.global_position + Vector3(0, .05, 2.67)
	await _warp(approach)
	await _frames(45)
	_expect(player.hp == hurt, "standing outside the hospital does not heal")
	var treatment: Vector3 = game.field_hospital.global_position + Vector3.UP * .05
	_expect(await _go(treatment) and not player.crouching
		and game.HOSPITAL_INTERIOR.has_point(game.field_hospital.to_local(player.global_position)),
		"the player walks into the covered treatment area standing")
	await _frames(55)
	_expect(player.hp > hurt + 12.0 and player.hp <= game.balance.player_hp, "the hospital heals the player after entering")
	var floor := player.global_position
	var ceiling := AsterArt.ray(player.get_world_3d(), floor + Vector3.UP, floor + Vector3.UP * 3.0, AsterArt.SOLID)
	_expect(not ceiling.is_empty() and ceiling.position.y > floor.y + 1.92
		and await _go(Vector3(-7.03, 7.02, -13.58)) and not player.crouching,
		"the clinic aisle has standing clearance to the rear beds")
	var at_beds := player.hp
	await _frames(12)
	_expect(player.hp > at_beds, "healing continues beside the rear treatment bays")
	_expect(await _go(treatment) and await _go(approach) and not player.crouching,
		"the operator can walk out through the clinic portal")
	player.damage(5.0, INF)
	var outside := player.hp
	await _frames(20)
	_expect(player.hp == outside, "healing stops outside the ward")


func _autonomous_artillery() -> void:
	const Kind = AsterBug.Kind
	const Type = AsterTurretTuning.Type
	const Shell = AsterSupply.Ammo.DREADNOUGHT
	const Support = AsterTurretTuning.SupportPath
	_hold_fire()
	var battery: AsterDreadnoughtBattery = game.barrage
	var warehouse: AsterSupply = game.warehouse
	var sites: Array[AsterTurretSite] = []
	for site: AsterTurretSite in game.turret_sites:
		if site.type == Type.DREADNOUGHT:
			sites.append(site)
	_expect(sites.size() == 2 and game.dreadnoughts.is_empty() and not battery.can_engage()
		and not game.has_method("purchase_support"),
		"both T-5 positions start empty and the battery has no activation purchase")
	if sites.size() != 2:
		return
	game.command_points = 1499
	await _construction_terminal()
	_expect(not game.purchase_site(sites[0].slot) and game.command_points == 1499 and sites[0].can_order(),
		"a T-5 site needs its full 1,500 command points before work begins")
	game.command_points = 3000
	game.combat_points = 0
	for site in sites:
		var remaining: int = game.command_points
		_expect(game.purchase_site(site.slot) and site.building and site.dreadnought == null
			and game.command_points == remaining - 1500 and not game.purchase_site(site.slot),
			String(site.name) + " paid frame charges 1,500 command points once")
		_expect(site.repair(450.0) and is_equal_approx(site.progress, .5) and site.dreadnought == null,
			String(site.name) + " requires the full 900 construction work")
		_expect(site.repair(450.0) and is_instance_valid(site.dreadnought) and not site.can_order(),
			String(site.name) + " mounts a T-5 when construction completes")
	game.set_tuning(false)
	_expect(game.dreadnoughts.size() == 2 and warehouse.stock(Shell) == warehouse.capacity(Shell) - 12
		and game.command_points == 0 and game.combat_points == 0, "two installed T-5s receive six shells each from stock")
	if game.dreadnoughts.size() != 2:
		return
	var first: AsterDreadnought = game.dreadnoughts[0]
	var second: AsterDreadnought = game.dreadnoughts[1]
	var director: AsterAssault = game.assault
	var targets: Array[AsterBug] = []
	await _frames(65)
	_expect(not first.aim_point.is_finite() and not second.aim_point.is_finite() and first.shots_fired == 0 and second.shots_fired == 0,
		"the automatic battery remains idle without targets")
	for x: float in [-12.0, -10.8, -9.6, 22.0, 23.2, 24.4]:
		targets.append(_artillery_target(director, Kind.GROUND, x, 72.0))
	var initial_stock := warehouse.physical_stock(Shell)
	var withdrawn := warehouse.take(Shell, initial_stock)
	battery._assign(targets)
	_expect(battery.can_engage() and first.aim_point.is_finite() and second.aim_point.is_finite()
		and minf(first.aim_point.x, second.aim_point.x) < -6.0 and maxf(first.aim_point.x, second.aim_point.x) > 6.0,
		"loaded guns split dense groups even when the warehouse is empty")
	_expect(first.rounds == 6 and second.rounds == 6 and game.combat_points == 0 and game.command_points == 0,
		"tracking spends neither shells nor currency")
	var panel: AsterCommandPanel = game.hud._command_panel
	panel._refresh_turrets()
	panel._stock.refresh()
	_expect(panel._turrets[Type.DREADNOUGHT]._rows.size() == sites.size()
		and panel._turrets[Type.DREADNOUGHT]._rows[0].get_child(3).text == "6 / 6"
		and not panel._stock._inventory._rows[Shell].get_child(6).text.contains("резерв"),
		"T-5 positions show actual magazine contents without a reserve message")
	var warning := false
	for frame in 200:
		warning = warning or first._red_glow.visible or second._red_glow.visible
		if first.shots_fired != 0 and second.shots_fired != 0:
			break
		await physics_frame
	_expect(warning, "T5 warning lights operate while aiming")
	_expect(first.shots_fired == 1 and second.shots_fired == 1 and first.rounds == 5 and second.rounds == 5
		and warehouse.stock(Shell) == 0, "two single shots spend one loaded shell per gun")
	_expect(first.cooldown > 28.0 and second.cooldown > 28.0 and not battery.can_engage(),
		"each stock gun starts its own thirty-second cooldown")
	await _frames(300)
	_expect(first.shots_fired == 1 and second.shots_fired == 1 and targets.any(func(target: AsterBug) -> bool: return target.hp < 90000.0),
		"both single shots reach the field without follow-up salvos")
	_expect(not game.hud._events.any(func(event) -> bool: return event.text.begins_with("Дредноуты")),
		"automatic T-5 fire and reload do not post a battery notice")
	for target in targets:
		target.damage(target.hp, Vector3.INF, Vector3.UP, INF)
	await process_frame
	warehouse.return_rounds(Shell, withdrawn)
	battery.tick(minf(first.cooldown, second.cooldown) - .01, [])
	_expect(not battery.can_engage(), "the battery cannot engage early during the cooldown")
	battery.tick(maxf(first.cooldown, second.cooldown) + .01, [])
	_expect(first.ready_to_fire() and second.ready_to_fire(), "both guns ready after their own cooldowns")
	for kind: AsterBug.Kind in [Kind.TANK, Kind.SUPER_TANK]:
		var heavy := _artillery_target(director, kind, 22.0, 72.0)
		for lane: Vector2 in [Vector2(22, 72), Vector2(-12, 72), Vector2(18, 54), Vector2(14, 44), Vector2(0, 38)]:
			heavy.global_position = _sand_point(lane.x, lane.y)
			var target := heavy.hit_point()
			var floor_height := AsterTerrain.surface_height(target.x, target.z)
			target.y = floor_height + clampf(target.y - floor_height, .40, 1.8)
			if first.can_hit(target) or second.can_hit(target):
				break
		battery._assign([heavy])
		var contact := heavy.hit_point()
		var aimed := minf(AsterArt.horizontal(first.aim_point - contact).length(),
			AsterArt.horizontal(second.aim_point - contact).length())
		_expect(aimed < 2.0, "an isolated heavy qualifies, kind %s, error %.3f" % [kind, aimed])
		heavy.damage(heavy.hp, Vector3.INF, Vector3.UP, INF)
		await _frames(20)
		_expect(first.ready_to_fire() and second.ready_to_fire() and first.shots_fired == 1 and second.shots_fired == 1
			and first.rounds == 5 and second.rounds == 5 and not first.aim_point.is_finite() and not second.aim_point.is_finite(),
			"lost targets cost no ammunition or cooldown")
	var tuning := first.tuning
	_expect(tuning.apply_upgrade(Support.CAPACITY) and first.capacity() == 7 and second.capacity() == 7
		and first.rounds == 5 and second.rounds == 5 and second.tuning == tuning and is_equal_approx(tuning.damage(), 440.0),
		"the shared magazine upgrade creates space without adding shells or changing damage")

func _artillery_target(director: AsterAssault, kind: AsterBug.Kind, x: float, z: float) -> AsterBug:
	var beetle := director.spawn_enemy(_sand_point(x, z), kind)
	beetle.set_physics_process(false)
	beetle.hp = 90000.0
	return beetle


func _emergency_recovery() -> void:
	_hold_fire()
	game.command_points = 10000
	await _reach_station(AsterTuningPanel.Page.MAP)
	var panel: AsterCommandPanel = game.hud._command_panel
	_expect(panel._recovery.action.disabled and not game.purchase_recovery() and game.command_points == 10000,
		"the recovery action is disabled with nothing to repair")
	var core: AsterStructure = game.core
	var wall: AsterStructure = game.walls[2]
	var broken: AsterStructure = game.walls[4]
	var live: AsterTurret = game.turrets[0]
	var wreck: AsterTurret = game.turrets[1]
	core.damage(core.max_hp * 0.72, INF)
	wall.damage(wall.max_hp * 0.12, INF)
	broken.damage(broken.hp, INF)
	broken.repair(20.0)
	live.damage(live.max_hp * 0.85, INF)
	wreck.destroy()
	live.rounds = 71
	var core_hp := core.hp
	var turret_hp := live.hp
	var shells: int = game.warehouse.stock(AsterSupply.Ammo.DREADNOUGHT)
	panel._refresh_support()
	_expect(not panel._recovery.action.disabled, "the commander map shows emergency repair when affordable")
	_expect("5 000 КО" in panel._recovery.details.text, "emergency repair costs 5000 command points")
	panel._recovery.action.pressed.emit()
	_expect(game.recovery_left == 120.0 and game.command_points == 5000 and is_equal_approx(core.hp, core_hp + core.max_hp * 0.5)
		and wall.hp == wall.max_hp and is_equal_approx(live.hp, turret_hp + live.max_hp * 0.5),
		"one payment adds half of max health to each live target and clamps to max")
	_expect(live.rounds == 71 and wreck.hp == 0.0 and broken.hp == 20.0 and game.warehouse.stock(AsterSupply.Ammo.DREADNOUGHT) == shells,
		"emergency repair does not resurrect wrecks, finish prior restoration or generate ammunition")
	_expect(panel._recovery.action.disabled and not game.purchase_recovery() and game.command_points == 5000,
		"recovery cannot be charged twice during the cooldown")
	game.set_tuning(false)
	await _frames(62)
	_expect(game.recovery_left < 119.1 and game.recovery_left > 118.8, "emergency recovery cooldown advances with game time")

func _night_assault_and_storm() -> void:
	_hold_fire()
	var director: AsterAssault = game.assault
	var cycle: AsterDaylight = game.daylight
	var moonlit_midpoint := AsterDaylight.LIGHT_NIGHT_LENGTH * 0.5
	cycle.set_clock(AsterDaylight.LIGHT_NIGHT_LENGTH - 0.1)
	cycle.advance(0.15)
	_expect(cycle.dark, "dark night begins on schedule without waiting for a lighting update")
	cycle.set_clock(380.0)
	var lit := 0
	for light in cycle._fixtures:
		lit += int(light.visible and light.light_energy > 0.0)
	var dark_lunar: float = cycle._sky.get_shader_parameter(&"moonlight")
	_expect(not cycle._sun.visible and dark_lunar < .02 and cycle._environment.ambient_light_energy > 0.0 and lit > 0,
		"dark night cuts global moonlight while preserving faint silhouettes and fixtures")
	cycle.set_clock(moonlit_midpoint)
	director.elapsed = 840.0
	director._timer = 0.0
	director._special_rng.seed = 7753
	var light_kinds := true
	var light_shooters := 0
	for attempt in range(400):
		var kind := director._wave_kind(false)
		light_kinds = light_kinds and kind in [AsterBug.Kind.GROUND, AsterBug.Kind.SHOOTER] and director._wave_kind(true) == AsterBug.Kind.FLYER
		light_shooters += int(kind == AsterBug.Kind.SHOOTER)
	_expect(light_kinds and absf(float(light_shooters) / 400.0 - .40) < .07, "light night uses the standard wave and forty-percent shooter share")
	await _frames(100)
	var moving := false
	for bug in director.enemies:
		moving = moving or bug.velocity.length_squared() > 1.0
	_expect(director.enemies.size() > 6 and moving, "ordinary enemies spawn and advance in light night")
	cycle.set_clock(AsterDaylight.CYCLE_LENGTH - 0.1)
	cycle.advance(0.15)
	_expect(not cycle.dark, "light night resumes at the end of each cycle")
	cycle.set_clock(AsterDaylight.CYCLE_LENGTH + moonlit_midpoint)
	_expect(cycle._sun.visible and float(cycle._sky.get_shader_parameter(&"moonlight")) > dark_lunar + .5,
		"light night restores the directional moonlight and lit sky")
	cycle.set_clock(380.0)
	director._special_rng.seed = 7781
	var specials := 0
	for attempt in range(160):
		specials += int(director._wave_kind(false) in [AsterBug.Kind.RAM, AsterBug.Kind.CATAPULT, AsterBug.Kind.TANK])
	_expect(specials > 10 and director.spawn_interval() <= 0.73, "dark night admits heavy specials at the increased siege cadence")
	cycle.set_clock(moonlit_midpoint)
	director.set_physics_process(false)
	var constant_stats := true
	for kind in AsterBug.Kind.values():
		director.elapsed = 0.0
		var early: AsterBug = director.spawn_enemy(Vector3(0, 0.05, 25), kind)
		director.elapsed = 840.0
		var late: AsterBug = director.spawn_enemy(Vector3(0, 0.05, 26), kind)
		constant_stats = constant_stats and early.max_hp == late.max_hp and early._power == late._power and early._speed == late._speed
		early.set_physics_process(false)
		late.set_physics_process(false)
	_expect(constant_stats, "all beetle types have the same health, damage and speed throughout the siege")

	const Path = AsterTurretTuning.Path
	var tuned: AsterTurret = game.turrets[0]
	for level in range(tuned.tuning.level_cap(Path.RANGE)):
		tuned.tuning.apply_upgrade(Path.RANGE)
	var nominal := tuned.detection_range()
	# Keep the range probe alive through the storm, independently of the air casualties.
	var far := director.spawn_enemy(Vector3(tuned.global_position.x, 14.0, tuned.global_position.z + 55.0))
	far.set_physics_process(false)
	var pivot := tuned._head.global_position
	var safe_line := tuned._find_enemy([far], pivot) == far
	var battery: AsterDreadnoughtBattery = game.barrage
	var clear_artillery := battery.detection_range() > 61.0
	var storm_flyer := director.spawn_enemy(Vector3(3, 12, 49), AsterBug.Kind.FLYER) as AsterFlyingBug
	var kills_before: int = game.kills
	cycle._storm_wait = 0.02
	var clear_range := cycle._environment.fog_depth_end
	await _frames(360)
	_expect(cycle.storm_strength > 0.99 and cycle._environment.fog_depth_end < clear_range
		and is_equal_approx(cycle._environment.fog_depth_end, game.balance.storm_visibility), "a sandstorm rolls in and shortens the view")
	_expect(float(cycle._sky.get_shader_parameter(&"dust_storm")) > .99, "a full sandstorm obscures the authored skyline")
	var moonlit_dust := cycle._environment.fog_light_color.get_luminance()
	cycle.set_clock(420.0)
	_expect(cycle.dark and cycle._environment.fog_light_color.get_luminance() < moonlit_dust,
		"storm dust is darker when moonlight fades")
	_expect(_top_center_clear(), "a storm leaves the top center of the HUD clear")
	_expect(cycle.storm_active() and not is_instance_valid(storm_flyer) and director.flyer_count == 0
		and game.kills == kills_before, "storm onset clears all flyers without awarding kills")
	for kind: AsterBug.Kind in [AsterBug.Kind.FLYER, AsterBug.Kind.KAMIKAZE, AsterBug.Kind.TRANSPORTER]:
		_expect(director.spawn_enemy(Vector3(-5, 10, 30), kind) == null, "storm blocks new flyers of type %d" % kind)
	var in_storm := true
	for turret: AsterTurret in game.turrets:
		in_storm = in_storm and is_equal_approx(turret.detection_range(), minf(turret.tuning.stat(Path.RANGE), 50.0))
	_expect(in_storm and clear_artillery and is_equal_approx(battery.detection_range(), 50.0),
		"every turret family including the Dreadnought caps detection at 50 metres during the storm")
	_expect(safe_line and nominal > 50.0 and tuned._find_enemy([far], pivot) == null,
		"a clear target outside 50 metres is acquired in clear weather and lost in the storm")
	cycle._storm_left = 0.03
	await _frames(25)
	_expect(cycle.storm_strength == 0.0 and is_equal_approx(cycle._environment.fog_depth_end, clear_range)
		and cycle._storm_wait > 100.0
		and tuned.detection_range() == nominal and tuned._find_enemy([far], pivot) == far,
		"the storm fades, restores turret detection and rolls a fresh clear interval")
	_expect(is_zero_approx(float(cycle._sky.get_shader_parameter(&"dust_storm"))), "the distant skyline clears with the storm")
	_expect(director.spawn_enemy(Vector3(5, 12, 70), AsterBug.Kind.FLYER) != null, "flyer reinforcements resume after the storm")

func _turret_sustained_fire() -> void:
	var turret: AsterTurret = game.turrets[0]
	var tuning: AsterTurretTuning = game.turret_tuning
	_hold_fire(turret)
	var target: AsterBug = game.assault.spawn_enemy(turret.wall.global_position + Vector3.BACK * 19.0 + Vector3.UP * 0.08)
	target.hp = 90000.0
	target.set_physics_process(false)
	var stock_rounds := 100
	var first_second := Engine.physics_ticks_per_second
	var frame_margin := 18
	turret.rounds = stock_rounds
	await _frames(first_second)
	_expect(turret.shots_fired >= 6 and turret.shots_fired <= 8, "stock turret fires sustained automatic bursts")
	var stock_duration := ceili((stock_rounds - 1) * first_second / tuning.stat(AsterTurretTuning.Path.RATE))
	await _frames(stock_duration + frame_margin - first_second)
	_expect(turret.shots_fired == stock_rounds and turret.rounds == 0 and not turret.ready_to_fire(), "stock turret maintains its cadence until the crate is empty")
	_expect(not turret._kit._round_layers[0].get_child(0).visible, "empty mounted crate shows no cartridge layers")
	await _reach_tuning()
	game.combat_points = 5000
	for index in range(AsterTurretTuning.MAX_LEVEL):
		_buy_and_finish(tuning, AsterTurretTuning.Path.RATE)
	var tuned_rounds := 180
	turret.start_drone_reload(tuned_rounds)
	turret._advance_reload(turret.reload_left)
	var last := turret.shots_fired
	game.set_tuning(false)
	await _frames(first_second)
	_expect(turret.shots_fired - last >= 17 and turret.shots_fired - last <= 19, "a max-rate Thresher resumes at 18 rounds per second after a crate change")
	var tuned_duration := ceili((tuned_rounds - 1) * first_second / tuning.stat(AsterTurretTuning.Path.RATE))
	await _frames(tuned_duration + frame_margin - first_second)
	_expect(turret.shots_fired - last == tuned_rounds and turret.rounds == 0 and not turret.ready_to_fire(), "fully tuned turret maintains its cadence until the crate is empty")

func _threshers_against_tank() -> void:
	var tuning: AsterTurretTuning = game.turret_tuning
	for path in range(tuning.path_count()):
		for rank in range(tuning.level_cap(path)):
			tuning.apply_upgrade(path)
	_hold_fire()
	var mounts: Array[AsterTurret] = []
	mounts.assign(game.turrets.slice(0, 5))
	var tank: AsterBug = game.assault.spawn_enemy(Vector3(0, 0.06, 42), AsterBug.Kind.TANK)
	_expect(tank.kind == AsterBug.Kind.TANK and tank.max_hp == game.balance.tank_hp,
		"the overlapping fire lane uses a regular Tank at its actual health")
	tank.set_physics_process(false)
	var firing := 0
	var best_position := tank.global_position
	for z: float in [37.0, 42.0, 47.0, 52.0]:
		for x: float in [0.0, -6.0, 6.0, -12.0, 12.0]:
			tank.global_position = Vector3(x, AsterTerrain.surface_height(x, z) + .06, z)
			var clear := 0
			for turret in mounts:
				clear += int(turret._find_enemy([tank], turret._head.global_position) == tank)
			if clear > firing:
				best_position = tank.global_position
				firing = clear
	tank.global_position = best_position
	for turret in mounts:
		turret.rounds = turret.capacity()
	await _frames(240)
	var attackers := 0
	for turret in mounts:
		attackers += int(turret.shots_fired > 32)
	if not is_instance_valid(tank) or tank.hp <= 0.0:
		print("TANK AT ", best_position, " defeated after rounds per turret ", mounts.map(func(turret): return turret.shots_fired))
	_expect(is_instance_valid(tank) and tank.hp > 0.0 and tank.hp < tank.max_hp and firing >= 3 and attackers == firing,
		"a front-facing Tank withstands four seconds from the %d upgraded Threshers with an overlapping fire lane" % firing)

func _ballistics() -> void:
	_hold_fire()
	await _warp(_sand_point(0.0, 27.0))
	var target: AsterBug = game.assault.spawn_enemy(_sand_point(0.0, 49.0))
	target.set_physics_process(false)
	await _aim(target.hit_point())
	var hp := target.hp
	var pitch := player.eye.rotation.x
	player.fire_rifle()
	var ballistics: AsterBallistics = game.ballistics
	_expect(target.hp == hp and ballistics._rounds.size() == 1 and ballistics._cases.size() == 1, "rifle launches a traveling round and ejects a case")
	_expect(player.eye.rotation.x > pitch and player._recoil > 0.0, "rifle firing kicks the camera and the view model")
	var shot := ballistics._rounds[0]
	var muzzle := shot.position
	ballistics._process(0.0)
	_expect(ballistics._round_mesh.visible_instance_count == 0, "a fresh shot displays no tracer behind its muzzle")
	var short_shot := AsterBallistics.Round.new()
	short_shot.position = muzzle + shot.direction * .18
	short_shot.direction = shot.direction
	short_shot.traveled = .18
	var trail := AsterBallistics._tracer_pose(short_shot, Basis.looking_at(shot.direction), Vector3.ONE * 2.0, AsterBallistics.TRACER_LENGTH)
	_expect((trail * (Vector3.BACK * (AsterBallistics.TRACER_LENGTH * .5))).distance_to(muzzle) < .001,
		"a widening tracer keeps its rear end at the physical muzzle on departure")
	await _frames(3)
	_expect(player._bolt.position.z > AsterPlayer.BOLT_SEAT.z, "the rifle bolt cycles with the shot")
	_expect(target.hp == hp and not ballistics._rounds.is_empty() and ballistics._rounds[0].position.distance_to(muzzle) > 2.0, "projectile advances before striking a distant target")
	await _frames(12)
	_expect(player._bolt.position.is_equal_approx(AsterPlayer.BOLT_SEAT), "the rifle bolt returns to its seat")
	_expect(target.hp < hp and target.hp >= hp - game.balance.rifle_damage and player.hit_flash > 0.0, "projectile collision applies damage and confirms a hit")
	_expect(ballistics._cases.size() == 1, "casings remain briefly after their rounds impact")
	await _frames(180)
	_expect(ballistics._cases.is_empty() and ballistics._rounds.is_empty(), "expired casings and bullets are recycled")
	var turret: AsterTurret = game.turrets[0]
	var shield := AsterArt.collider(game, Vector3(2.0, 2.0, 0.42), player.eye.global_position.lerp(target.hit_point(), 0.5), AsterArt.SOLID)
	turret.rounds = 0
	var shield_hp := target.hp
	await _aim(target.hit_point())
	player.fire_rifle()
	await _frames(16)
	_expect(target.hp == shield_hp and ballistics._rounds.is_empty(), "solid cover stops a flying projectile")
	shield.queue_free()
	await _frames(3)
	turret.rounds = 50
	var exhausted := AsterBallistics.MAX_CASES
	for index in range(exhausted + 20):
		ballistics.fire(player.eye.global_position, Vector3.UP, 2.0, 0.0, false, player.eye.global_position, Vector3.RIGHT)
	_expect(ballistics._cases.size() == exhausted and ballistics._rounds.size() <= AsterBallistics.MAX_ROUNDS, "the firing effects enforce finite budgets")
	for index in range(20):
		await physics_frame
		if turret.shots_fired > 0:
			break
	_expect(turret.shots_fired > 0 and turret._kick > 0.0 and turret._carriage.position.z > 0.0, "turret barrel assembly recoils during automatic fire")
	_expect((turret._barrels[0].position.z > 0.0) != (turret._barrels[1].position.z > 0.0),
		"only the Thresher barrel that fired recoils independently")

func _creature_combat() -> void:
	_hold_fire()
	var wall: AsterStructure = game.outer_gate
	var bug: AsterBug = game.assault.spawn_enemy(wall.global_position + wall.outward * 1.02)
	bug.wall = wall
	bug.state = &"approach"
	var hp := wall.hp
	for frame in range(24):
		await physics_frame
		if bug._windup_left > 0.0:
			break
	_expect(bug._windup_left > 0.0 and wall.hp == hp, "claws wind up before the strike deals damage")
	for frame in range(24):
		await physics_frame
		if wall.hp < hp:
			break
	_expect(wall.hp < hp and bug._strike_left > 0.0, "impact applies damage alongside the attack follow-through")
	var patient: AsterBug = game.assault.spawn_enemy(_sand_point(0.0, 29.8))
	patient.set_physics_process(false)
	await _warp(_sand_point(0.0, 25.0))
	await _aim(patient.hit_point())
	var fumes: int = game.effects._next_fume
	player.fire_rifle()
	_expect(player._gun_flash.visible and game.effects._next_fume != fumes, "firing the rifle shows a muzzle flash and emits gas from the muzzle")
	await _frames(14)
	_expect(patient.hp < game.balance.ground_hp and patient._wounds.size() == 1 and patient._bleed_time > 0.0 and game.bug_fx._next_chip > 0, "projectiles leave a point-local wound and throw chitin fragments")
	var drops: int = game.bug_fx._next_drop
	patient._bleed(0.08)
	_expect(game.bug_fx._next_drop != drops, "a fresh wound continues to drip")
	patient.damage(patient.hp, Vector3.INF, Vector3.UP, INF)
	_expect(patient._death_left > 0.0 and patient not in game.assault.enemies, "death removes the enemy from play and begins its fall")
	await _frames(33)
	_expect(not is_instance_valid(patient), "fallen enemies are released after their animation")

func _player_aggro() -> void:
	_hold_fire()
	await _warp(Vector3(0, 0.05, 25.0))
	var incoming: AsterBug = game.assault.spawn_enemy(player.global_position + Vector3.BACK * 2.7)
	incoming.set_entry_path(PackedVector3Array([incoming.global_position + Vector3.RIGHT * 6.0]))
	var hp := player.hp
	var hud: AsterHUD = game.hud
	var feedback := false
	for frame in range(65):
		await physics_frame
		feedback = feedback or (hud._damage_vignette.visible and hud._damage_vignette.modulate.a > 0.1)
	_expect(player.hp < hp and feedback, "enemy damage lights the HUD vignette")
	_expect(player.hp < hp and incoming.state == &"incoming", "an incoming bug leaves its route to chase and hit a nearby player outside the walls")
	await _frames(50)
	hp = player.hp
	await _frames(60)
	_expect(player.hp < hp and player.alive, "an incoming bug keeps attacking a player who stays within reach")
	await _warp(Vector3(0, 0.05, 7.9))
	var x := incoming.global_position.x
	await _frames(105)
	_expect(not incoming._player_visible and incoming._player_search_left == 0.0
		and incoming.global_position.x > x + 0.8, "after losing the player and checking their last known position, a bug resumes its entry route")
	incoming.damage(incoming.hp, Vector3.INF, Vector3.UP, INF)

	await _warp(Vector3(0, 0.05, 25.0))
	var marching: AsterBug = game.assault.spawn_enemy(player.global_position + Vector3.FORWARD * 0.95)
	hp = player.hp
	await _frames(40)
	_expect(player.hp < hp and marching.global_position.distance_to(player.global_position) < 1.3,
		"a bug marching to the front turns and strikes a player at point-blank range")
	marching.damage(marching.hp, Vector3.INF, Vector3.UP, INF)

	var door: Vector3 = game.gate.global_position
	await _warp(door + Vector3(0, 0.05, -0.76))
	var screened: AsterBug = game.assault.spawn_enemy(door + Vector3(0, 0.05, 0.98))
	var start := screened.global_position
	screened.set_entry_path(PackedVector3Array([start + Vector3.BACK * 6.0]))
	hp = player.hp
	await _frames(45)
	_expect(player.hp == hp and screened.global_position.z > start.z + 1.4, "a closed gate screens the player from a nearby bug")

func _flying_bugs() -> void:
	_hold_fire()
	var director: AsterAssault = game.assault
	game.balance.active_limit = 12
	for index in range(director.ground_cap()):
		var ground := director.spawn_enemy(Vector3(index * 2.0 - 11.0, 0.05, 30.0))
		ground.set_physics_process(false)
	director.set_physics_process(true)
	var flyer: AsterFlyingBug
	for index in range(150):
		await physics_frame
		for bug in director.enemies:
			if bug is AsterFlyingBug:
				flyer = bug
				break
		if flyer != null:
			break
	_expect(flyer != null and director.enemies.size() - director.flyer_count == director.ground_cap(),
		"the opening siege launches flyers even when all ground slots are taken")
	if flyer == null:
		return
	_expect(game.nests.size() == 13 and flyer.state == &"launch" and flyer.global_position in game.nests,
		"the flying bug starts on one of thirteen mountain nests before taking off")
	await _frames(180)
	_expect(director.flyer_count >= 3 and director.elapsed < 6.0, "airborne waves keep arriving at the opening siege cadence")
	director.set_physics_process(false)
	for bug in director.enemies:
		if bug != flyer:
			bug.set_physics_process(false)
	var wing := flyer._wings[0].rotation.z
	await _frames(8)
	_expect(not is_equal_approx(flyer._wings[0].rotation.z, wing) and flyer._tail.has_node("flyer_tail"),
		"the airborne model animates separate wings and a hanging tail")
	var flight_start := flyer.global_position
	await _frames(90)
	_expect(flyer.global_position.z < flight_start.z - 3.0, "a nest flyer advances toward the base before seeing the player")
	flyer.global_position = Vector3(0.30, 5.0, 35.5)
	flyer.velocity = Vector3.ZERO
	flyer.state = &"cruise"
	await _warp(Vector3(0, 0.06, 30.8))
	var hp := player.hp
	for index in range(240):
		if player.hp < hp:
			break
		await physics_frame
	_expect(player.hp < hp and flyer._victim == player,
		"a flyer leaves its approach when it sees the player and dives at them")
	if player.hp >= hp:
		return
	flyer.set_physics_process(false)
	var start := flyer.global_position.y
	var origin := player.eye.global_position
	game.fire_round(origin, origin.direction_to(flyer.hit_point()), 20.0, flyer.hp + 1.0, false, origin, Vector3.RIGHT)
	await _frames(22)
	_expect(flyer.hp == 0.0 and flyer not in director.enemies and flyer.global_position.y < start,
		"a rifle round kills a flyer and drops it from the air")

	var turret: AsterTurret = game.turrets[0]
	await _warp(Vector3(0, 0.05, 72.0))
	var raider := director.spawn_enemy(turret.global_position + Vector3(0, 3.1, 5.0), AsterBug.Kind.FLYER) as AsterFlyingBug
	raider._update_player_sight(1.0)
	_expect(raider._choose_victim() == turret, "a flyer keeps its base target when it cannot see the live player")
	await _warp(raider.global_position + Vector3.BACK * 5.2)
	raider._update_player_sight(1.0)
	_expect(raider._choose_victim() == player, "flyers choose the player upon seeing them")
	player.alive = false
	_expect(raider._choose_victim() == turret, "flyers switch to the nearest live turret while the player is down")
	await _frames(160)
	_expect(turret.hp < turret.max_hp, "a flying bug damages the turret it chose")
	for mount: AsterTurret in game.turrets:
		mount.destroy()
	# Approach from the open west end of the bunker aisle, clear of the stair supports.
	raider.global_position = game.core.global_position + Vector3(-4.2, 1.65, 1.35)
	_expect(raider._choose_victim() == game.core, "a flying bug falls back to buildings after the turrets are gone")
	await _frames(135)
	_expect(game.core.hp < game.core.max_hp, "a flying bug can damage the bunker gate")

func _wall_stages() -> void:
	var wall: AsterStructure = game.walls[4]
	_expect(wall.damage_stage == 0 and not wall._damage_visual.visible, "intact wall has a clean exterior")
	wall.damage(wall.max_hp * 0.22, INF)
	_expect(wall.damage_stage == 1 and wall._damage_stages[0].visible and not wall._damage_stages[1].visible, "lightly damaged wall shows individual cracks")
	wall.damage(wall.max_hp * 0.28, INF)
	_expect(wall.damage_stage == 2 and wall._damage_stages[1].visible and not wall._damage_stages[2].visible, "moderate damage exposes chipped concrete")
	wall.damage(wall.max_hp * 0.28, INF)
	_expect(wall.damage_stage == 3 and wall._damage_stages[2].visible and wall.blocking, "critical damage exposes the reinforcement while the section still blocks")
	wall.repair(wall.max_hp * 0.6)
	_expect(wall.damage_stage == 1 and not wall._damage_stages[2].visible, "partial repair clears critical damage visuals as health recovers")
	wall.repair(wall.max_hp)
	_expect(wall.damage_stage == 0 and not wall._damage_visual.visible, "complete repair restores the clean exterior")

func _gate_and_mountain() -> void:
	var gate: AsterStructure = game.gate
	var door := gate.global_position
	var from := door + Vector3.UP
	var outside := door + Vector3.BACK * 2.25
	var inside := AsterRedCanyon.authored(Vector3(-8.0, 1.03, 12.82))
	var outer: AsterStructure = game.outer_gate
	var apron := AsterRedCanyon.authored(Vector3(-8.0, .22, 27.1))
	var world := player.get_world_3d()
	var yard: Vector3 = game.SPAWN
	var eye := yard + Vector3.UP
	var left_rock := AsterArt.ray(world, eye, eye + Vector3.LEFT * 68.0, AsterArt.SOLID)
	var right_rock := AsterArt.ray(world, eye, eye + Vector3.RIGHT * 68.0, AsterArt.SOLID)
	var rear_rock := AsterArt.ray(world, eye, eye + Vector3.FORWARD * 36.0, AsterArt.SOLID)
	_expect(not left_rock.is_empty() and not right_rock.is_empty() and not rear_rock.is_empty(), "authored enclosure is solid on both flanks and to the rear")
	var core: AsterStructure = game.core
	var seal := core.global_position + Vector3.UP
	# The new stair plinth covers the old approach. Walk through the service aisle.
	await _warp(Vector3(5.58, 7.08, -1.7))
	_expect(await _go(Vector3(5.58, 7.02, -6.39)) and await _go(Vector3(10.34, 7.02, -6.39)),
		"the bunker service aisle is accessible between the stair plinth and the rear wall")
	var bunker := AsterArt.ray(world, player.eye.global_position, seal + Vector3.FORWARD, AsterArt.SOLID)
	_expect(not bunker.is_empty() and AsterArt.hit_target(bunker.collider) == core,
		"the rear cliff opens into a recessed, damageable bunker gate")
	core.damage(1.0, INF)
	player.set_tool(2)
	await _aim(seal)
	await _press(&"fire", 12)
	_expect(player.interaction.aimed == core and core.hp == core.max_hp,
		"the repair tool can restore the bunker seal from the aisle")
	player.set_tool(1)
	var frontline := true
	for section: AsterStructure in game.walls:
		frontline = frontline and section.outward.dot(Vector3.BACK) > .75
	_expect(frontline and outer.global_position.z > gate.global_position.z, "all defenses face the desert, with the outer gate ahead of the inner gate")
	_expect(gate.blocking and outer.blocking and game.entry_gates == [outer, gate], "both independently registered perimeter gates start closed")
	await _warp(inside + Vector3.UP * 0.08)
	await _aim(from)
	await _press(&"interact", 6)
	await _frames(16)
	_expect(gate._gate_fraction > 0.0 and gate._gate_fraction < 1.0 and gate._gate_leaves[0].position.x < -0.10
		and gate._gate_leaves[1].position.x > 0.10, "both gate leaves slide progressively into the jambs")
	await _frames(64)
	_expect(gate.gate_open and not gate.blocking and outer.blocking and AsterArt.ray(world, inside + Vector3.UP, outside + Vector3.UP, AsterArt.SOLID).is_empty(), "E removes the inner gate collision without opening the outer gate")
	_expect(await _go(outside), "player walks out through the open gate")
	await _aim(from)
	await _press(&"interact", 6)
	await _frames(68)
	_expect(not gate.gate_open and gate.blocking, "E closes the gate from outside")
	await _press(&"forward", 42)
	_expect(player.global_position.z > door.z + 0.22, "closed gate physically stops a player")
	await _press(&"interact", 6)
	await _frames(68)
	_expect(gate.gate_open, "E opens gate from outside while standing by closed panels")
	await _warp(door + Vector3.UP * 0.08)
	await _press(&"interact", 6)
	_expect(gate.gate_open and not gate.blocking, "gate refuses to close on a player in the opening")
	_expect(await _go(inside), "player walks in through the open gate")
	await _aim(from)
	await _press(&"interact", 6)
	_expect(gate.blocking, "player can close the gate after stepping clear")
	await _frames(70)
	_expect(gate.toggle_gate(), "the gate can be reopened after a manual close")
	await _frames(70)
	await _warp(door + Vector3.UP * 0.08)
	gate.tick(game.balance.gate_auto_close_delay)
	_expect(gate.gate_open and gate._auto_close_left == 0.0, "the 15-second auto-close waits while the opening is occupied")
	await _warp(inside + Vector3.UP * 0.08)
	await _frames(70)
	_expect(gate.blocking and not gate.gate_open and gate._gate_fraction == 0.0, "the gate automatically closes once the opening clears")
	await _warp(apron + Vector3.UP * .08)
	await _aim(outer.global_position + Vector3.UP)
	await _press(&"interact", 6)
	await _frames(74)
	_expect(outer.gate_open and gate.blocking, "E from the sand opens only the outside pair")
	_expect(await _go(outside), "player walks through the outer gate to the buffer")
	await _aim(from)
	await _press(&"interact", 6)
	await _frames(74)
	_expect(gate.gate_open and outer.gate_open and await _go(inside),
		"player opens the inner gate from the buffer and reaches the ramp")
	_expect(await _go(yard, 600) and absf(player.global_position.y - yard.y) < .11 and not player.crouching,
		"player climbs through the passage into the courtyard at standing height")
	_expect(await _go(inside, 600) and await _go(outside) and await _go(apron),
		"player returns down the grade and through the same two gates")
	await _warp(yard)

	_hold_fire()
	player.alive = false
	var bug: AsterBug = game.assault.spawn_enemy(Vector3(0, AsterTerrain.surface_height(0, 22.0) + .06, 22.0))
	var health := gate.hp
	await _frames(960)
	_expect(is_instance_valid(bug) and bug.state == &"inside" and bug.global_position.z < door.z - 0.4 and gate.hp == health and core.hp < core.max_hp,
		"ground bugs cross both open perimeter gates and attack the bunker gate")
	if is_instance_valid(bug):
		bug.damage(bug.hp, Vector3.INF, Vector3.UP, INF)
	for entry: AsterStructure in game.entry_gates:
		entry.damage(entry.hp, INF)
		_expect(not entry.gate_open and not entry.blocking, "destroyed gate leaves its own opening passable")
		entry.repair(entry.max_hp)
		await _frames(6)
		_expect(entry.blocking and not entry.gate_open, "repair independently restores each gate in the closed position")

func _continuous_siege() -> void:
	var director: AsterAssault = game.assault
	var population := director.target_population(director.ground_cap())
	var interval := director.spawn_interval()
	var observed := {}
	var hidden := true
	var min_x := INF
	var max_x := -INF
	for index in range(1500):
		await physics_frame
		for bug: AsterBug in director.enemies:
			var id := bug.get_instance_id()
			if observed.has(id):
				continue
			observed[id] = true
			if not bug is AsterFlyingBug:
				min_x = minf(min_x, bug.global_position.x)
				max_x = maxf(max_x, bug.global_position.x)
				var entry_distance := INF
				for route: PackedVector3Array in director._cave_routes:
					entry_distance = minf(entry_distance, bug.global_position.distance_squared_to(route[0]))
				hidden = hidden and entry_distance < 2.0 and director._is_screened(
					player.get_world_3d(), player.eye.global_position, bug.global_position)
	_expect(observed.size() >= 7 and director.elapsed > 11.0, "an untouched match continuously deploys attackers automatically")
	_expect(hidden and max_x - min_x > 32.0, "initial ground attackers emerge from several distant caves")
	_expect(director.target_population(director.ground_cap()) > population and director.spawn_interval() < interval, "spawn population rises and delay falls with survived time")
	_expect(_top_center_clear(), "the active siege leaves the top center of the HUD clear")
	for index in range(CANYON_ROUTE_TEST_TICKS):
		if game.kills > 0:
			break
		await physics_frame
	_expect(game.kills > 0 and not game.lost, "stock turrets earn points in a real automatic siege")

func _mountain_routes() -> void:
	_hold_fire()
	var director: AsterAssault = game.assault
	director._scatter(6)
	_expect(director._cave_routes.size() == 12 and game.nests.size() == 13, "all twelve caves have walkable exits and the colony has thirteen nests")
	var actors: Array[AsterBug] = []
	var spread_routes := 0
	for index in range(director._cave_routes.size()):
		var branches: Array[PackedVector3Array] = director._cave_branches[index]
		spread_routes += int(branches.size() >= 3)
		var route := branches.back() as PackedVector3Array
		var bug := director.spawn_enemy(route[0])
		bug.set_entry_path(route.slice(1), director._cave_throat_points(route))
		actors.append(bug)
	_expect(spread_routes >= 8, "most canyon exits offer multiple walkable paths with separate arrival points")
	var reached_apron := false
	for frame in range(CANYON_ROUTE_TEST_TICKS):
		reached_apron = actors.all(func(bug: AsterBug) -> bool: return bug.state != &"incoming" and bug.global_position.z < 39.0)
		if reached_apron:
			break
		await physics_frame
	_expect(not actors.is_empty() and reached_apron, "ground bugs leave every cave and reach the main approach under real movement physics")

func _rocks_on_the_approach() -> void:
	_hold_fire()
	var cliffs: Node3D = game.get_node("RedCanyon/Cliffs")
	var screens := cliffs.find_children("Rock*Wind-cut screen*", "MeshInstance3D", true, false)
	_expect(screens.size() == 6, "six authored wind-cut screens participate in the terrain")
	var actors: Array[AsterBug] = []
	var exits := PackedFloat32Array()
	var world := player.get_world_3d()
	for screen: MeshInstance3D in screens:
		var bounds := screen.global_transform * screen.get_aabb()
		var x := bounds.get_center().x
		var contact_start := Vector3(x, AsterTerrain.surface_height(x, bounds.end.z + .80) + 1.0, bounds.end.z + .80)
		var contact_end := Vector3(x, AsterTerrain.surface_height(x, bounds.position.z - .80) + 1.0, bounds.position.z - .80)
		var hit := AsterArt.ray(world, contact_start, contact_end, AsterArt.SOLID)
		_expect(not hit.is_empty() and hit.collider.name == StringName("Contact_" + String(screen.name)),
			"%s obstructs its direct approach with authored collision" % screen.name)
		var start := Vector3(x, AsterTerrain.surface_height(x, bounds.end.z + 7.0) + .06, bounds.end.z + 7.0)
		var finish := Vector3(x, AsterTerrain.surface_height(x, bounds.position.z - 5.0) + .06, bounds.position.z - 5.0)
		var bug: AsterBug = game.assault.spawn_enemy(start)
		bug.set_entry_path(PackedVector3Array([finish]))
		actors.append(bug)
		exits.append(finish.z + .36)
	await _frames(1300)
	for index in range(actors.size()):
		var bug := actors[index]
		_expect(is_instance_valid(bug) and bug.state != &"incoming" and not bug._detour.is_empty()
			and bug.global_position.z <= exits[index], "ordinary beetle physically detours %s" % screens[index].name)

func _cap_and_replacements() -> void:
	_hold_fire()
	game.balance.special_peak_chance = 0.0
	game.balance.shooter_share = 0.0
	game.balance.air_special_chance = 0.0
	var director: AsterAssault = game.assault
	# Jumping the siege clock to peak pressure can otherwise land in the horde's approach.
	director.horde.schedule(INF, 723)
	var ground_cap := 80
	game.balance.active_limit = ground_cap
	var flyer_cap := 40
	var cap := ground_cap + flyer_cap
	_expect(director.ground_cap() == ground_cap and director.flyer_cap() == flyer_cap and director.active_cap() == cap,
		"the siege caps at 120 bugs with 80 ground bugs and 40 flyers")
	player.hp = 100000.0
	game.core.max_hp = 100000.0
	game.core.hp = game.core.max_hp
	for section: AsterStructure in game.walls:
		section.max_hp = 100000.0
		section.hp = section.max_hp
	director.elapsed = game.balance.assault_ramp_time + 1.0
	var highest := 0
	for index in range(2400):
		await physics_frame
		highest = maxi(highest, director.enemies.size())
		if highest >= cap:
			break
	_expect(highest == cap and director.enemies.size() == cap and director.flyer_count == flyer_cap,
		"maximum-pressure siege fills both independent caps")
	var point := Vector3(0, 0, 65)
	_expect(director.spawn_enemy(point) == null and director.spawn_enemy(point, AsterBug.Kind.FLYER) == null,
		"direct spawning enforces both caps")
	var command := 0.
	for index in range(7):
		var bug: AsterBug = director.enemies[0]
		command += game.balance.kill_reward(bug.kind).y * 1.5
		bug.damage(bug.hp, Vector3.INF, Vector3.UP, INF)
	for index in range(650):
		if director.enemies.size() == cap:
			break
		await physics_frame
	_expect(director.enemies.size() == cap and director.flyer_count == flyer_cap and game.kills == 7,
		"continuous replacements refill freed ground and air slots")
	_expect(game.combat_points == 157, "seven kills award only the base reward")
	for index in range(2):
		var bug: AsterBug = director.enemies[0]
		command += game.balance.kill_reward(bug.kind).y * 1.5
		bug.damage(bug.hp, Vector3.INF, Vector3.UP, INF)
	_expect(game.kills == 9 and game.combat_points == 202, "ninth kill has no milestone bonus")
	# Flyers and ground bugs pay different command bounties in a mixed wave.
	command += game.balance.kill_reward(director.enemies[0].kind).y * 1.5
	director.enemies[0].damage(director.enemies[0].hp, Vector3.INF, Vector3.UP, INF)
	_expect(game.kills == 10 and game.combat_points == 325 and game.command_points == floori(command) + 100, "tenth kill adds 100 of each currency to its base reward")
	for index in range(10):
		var bug: AsterBug = director.enemies[0]
		command += game.balance.kill_reward(bug.kind).y * 1.5
		bug.damage(bug.hp, Vector3.INF, Vector3.UP, INF)
	_expect(game.kills == 20 and game.combat_points == 650 and game.command_points == floori(command) + 200, "another ten kills award the same bonus in both currencies")

	for index in range(650):
		if director.enemies.size() == cap:
			break
		await physics_frame
	_expect(director.enemies.size() == cap, "all 120 slots refill before the full clear")
	for bug: AsterBug in director.enemies.duplicate():
		bug.damage(bug.hp, Vector3.INF, Vector3.UP, INF)
	var empty_frames := 0
	while director.enemies.is_empty() and empty_frames < 150:
		await physics_frame
		empty_frames += 1
	var next_count := director.enemies.size()
	_expect(empty_frames >= 119 and next_count > 0 and next_count < cap, "a full clear gives two seconds before the next group")
	var first_air := director.flyer_count
	# Air refills independently after 0.72 s. Inspect it before then.
	await _frames(36)
	var first_ground := director.enemies.size() - director.flyer_count
	_expect(director.flyer_count == first_air and first_ground > 0 and first_ground <= 3,
		"only the first staggered ground subgroup joins before the next air packet")
	# Wait for the rest of the packet, allowing for the randomized gaps.
	for tick in range(144):
		if first_ground >= game.balance.assault_ground_group:
			break
		await physics_frame
		first_ground = director.enemies.size() - director.flyer_count
	_expect(first_ground == game.balance.assault_ground_group and director.flyer_count > first_air,
		"all ground members arrive while independent air replacements continue")
	await _frames(60)
	_expect(director.enemies.size() - director.flyer_count == first_ground,
		"successive ground groups remain separated at peak pressure")


func _spacing() -> void:
	_hold_fire()
	var director: AsterAssault = game.assault
	game.balance.active_limit = 12
	var actors: Array[AsterBug] = []
	for index in range(12):
		actors.append(director.spawn_enemy(Vector3(0.0, 0.055, 32.0 + index * 0.73)))
	director._rebuild_grid()
	var shove := director.spacing_velocity(actors[1], Vector3.FORWARD)
	_expect(absf(shove.x) > 0.10 and shove.length() > 0.35, "neighbors ahead steer staggered columns sideways and preserve forward motion")
	var close_before := _close_pairs(actors)
	await _frames(190)
	var low := INF
	var high := -INF
	for actor in actors:
		low = minf(low, actor.global_position.x)
		high = maxf(high, actor.global_position.x)
	_expect(_close_pairs(actors) < close_before and high - low > 1.45, "live attackers spread apart while approaching the wall")

func _close_pairs(actors: Array[AsterBug]) -> int:
	var close := 0
	for i in range(actors.size()):
		for j in range(i):
			if actors[i].global_position.distance_squared_to(actors[j].global_position) < 1.65:
				close += 1
	return close

func _screen_when_scouting() -> void:
	_hold_fire()
	player.hp = 100000.0
	await _warp(Vector3(10.0, 0.10, 70.0))
	var observed := {}
	var seen_flyers := false
	var truly_hidden := true
	for index in range(920):
		await physics_frame
		for bug: AsterBug in game.assault.enemies:
			var id := bug.get_instance_id()
			if observed.has(id):
				continue
			observed[id] = true
			seen_flyers = seen_flyers or bug is AsterFlyingBug
			if not bug is AsterFlyingBug:
				var ray := AsterArt.ray(player.get_world_3d(), player.eye.global_position,
					bug.hit_point(), AsterArt.SOLID | AsterArt.SPAWN_SCREEN)
				truly_hidden = truly_hidden and not ray.is_empty() and bug.global_position.distance_to(player.global_position) >= AsterAssault.MIN_SPAWN_DISTANCE - 0.1
	_expect(observed.size() >= 7, "the siege finds alternative hidden positions while the player scouts beyond the ridges")
	_expect(seen_flyers, "flyers can spawn while the player scouts beyond their usual side of the ridges")
	_expect(truly_hidden, "scouting never reveals the ground spawns in direct sight")

func _turret_visibility() -> void:
	var left: AsterTurret = game.turrets[0]
	_hold_fire(left)
	game.balance.turret_range = 175.0
	var director: AsterAssault = game.assault
	var cave := PackedVector3Array()
	var world := player.get_world_3d()
	for attempt in range(25):
		for route in director._scatter(6):
			var screened := true
			for turret: AsterTurret in game.turrets:
				var ray := AsterArt.ray(world, turret.attack_position(), route[0] + Vector3.UP * 0.64, AsterArt.SOLID)
				screened = screened and not ray.is_empty()
			if screened:
				cave = route
				break
		if not cave.is_empty():
			break
	_expect(not cave.is_empty(), "automatic siege uses a real cave passage recessed behind rock")
	if cave.is_empty():
		return
	var enemy := director.spawn_enemy(cave[0])
	enemy.set_physics_process(false)
	enemy.hp = 1000
	var screened := true
	for turret: AsterTurret in game.turrets:
		screened = screened and not AsterArt.ray(player.get_world_3d(), turret.attack_position(), enemy.hit_point(), AsterArt.SOLID).is_empty()
	await _frames(100)
	_expect(screened and left.shots_fired == 0 and enemy.hp == 1000, "rock blocks fire from the turrets into the cave spawn")
	enemy.global_position = left.wall.global_position + left.wall.outward * 19.0 + Vector3.UP * 0.04
	await _frames(95)
	_expect(left.shots_fired > 0 and enemy.hp < 1000, "same target becomes eligible after entering clear range")
	_hold_fire()
	enemy.global_position = cave[0]
	enemy.set_entry_path(cave.slice(1), director._cave_throat_points(cave))
	enemy.set_physics_process(true)
	for frame in range(CANYON_ROUTE_TEST_TICKS):
		if enemy.state != &"incoming" and enemy.global_position.z < 39.0:
			break
		await physics_frame
	_expect(enemy.state != &"incoming" and enemy.global_position.z < 39.0, "a cave attacker rounds the bend and crosses the screening ridges")

func _bastion_flanks() -> void:
	_hold_fire()
	var attackers: Array[AsterBug] = []
	for index in [2, 3]:
		var section: AsterStructure = game.turret_sites[index].wall
		var at := section.global_position + section.outward * 3.2
		at.y = AsterTerrain.surface_height(at.x, at.z) + .05
		attackers.append(game.assault.spawn_enemy(at, AsterBug.Kind.GROUND))
	await _frames(300)
	for index in range(attackers.size()):
		var section: AsterStructure = game.turret_sites[index + 2].wall
		_expect(attackers[index].wall == section and section.hp < section.max_hp,
			"a live ground attacker reaches the real outer bay %s" % section.name)
		attackers[index].set_physics_process(false)
	var targets: Array[AsterBug] = []
	for index in range(2):
		var mount: AsterTurret = game.turrets[index]
		# The flush R4 sockets put the old 16 m fixture below the parapet.
		var blind := mount.global_position + mount.facing * 7.0
		blind.y = AsterTerrain.surface_height(blind.x, blind.z) + .62
		_expect(not AsterArt.ray(player.get_world_3d(), mount._head.global_position, blind, AsterArt.SOLID).is_empty(),
			"the original parapet masks a close, low target in bay %d" % (index + 1))
		var at := mount.global_position + mount.facing * 22.0
		at.y = AsterTerrain.surface_height(at.x, at.z) + .05
		var target: AsterBug = game.assault.spawn_enemy(at)
		target.set_physics_process(false)
		targets.append(target)
		mount.rounds = 120
	await _frames(240)
	_expect(game.turrets[0].shots_fired > 0 and game.turrets[1].shots_fired > 0,
		"the first two Threshers fire automatically down unobstructed lanes")
	for target in targets:
		_expect(not is_instance_valid(target) or target.hp < target.max_hp, "the physical rounds reach the exposed ground targets")

func _turret_barrel_visibility() -> void:
	_hold_fire()
	var mount: AsterTurret = game.turrets[0]
	var pivot := mount._head.global_position
	var at := mount.global_position + mount.facing * 22.0
	at.y = AsterTerrain.surface_height(at.x, at.z) + .05
	var distant := mount.global_position + mount.facing.rotated(Vector3.UP, .24) * 28.0
	distant.y = AsterTerrain.surface_height(distant.x, distant.z) + .05
	var near: AsterBug = game.assault.spawn_enemy(at)
	var farther: AsterBug = game.assault.spawn_enemy(distant)
	for bug in [near, farther]:
		bug.set_physics_process(false)
	var heading := pivot.direction_to(near.hit_point())
	var aimed := Basis(Vector3.UP, atan2(-heading.x, -heading.z)) * Basis(Vector3.RIGHT, asin(heading.y))
	var barriers: Array[CollisionObject3D] = []
	for side: float in [1.0, -1.0]:
		var muzzle := pivot + aimed * mount._muzzle(side)
		var center := muzzle.lerp(near.hit_point(), 0.15)
		barriers.append(AsterArt.collider(game, Vector3(0.18, 1.0, 0.36), center, AsterArt.SOLID))
	await _frames(3)
	var world := player.get_world_3d()
	_expect(AsterArt.ray(world, pivot, near.hit_point(), AsterArt.SOLID).is_empty()
		and mount._find_enemy([near, farther], pivot) == farther,
		"a nearer target with both barrels obstructed does not prevent tracking a clear target")
	barriers[1].queue_free()
	await _frames(3)
	_expect(mount._find_enemy([near, farther], pivot) == near, "a Thresher can track through its clear second barrel")
	mount.rounds = 1
	var hp := near.hp
	await _frames(60)
	_expect(mount.shots_fired == 1 and near.hp < hp, "the shot comes from the clear barrel and reaches the target")

func _navigation() -> void:
	var left: AsterTurret = game.turrets[0]
	var right: AsterTurret = game.turrets[1]
	_hold_fire()
	var side: AsterStructure = game.turrets[2].wall
	var inner: AsterStructure = game.walls[0]
	var at := side.global_position + side.outward * 7.0
	at.y = AsterTerrain.surface_height(at.x, at.z) + .05
	var ground: AsterBug = game.assault.spawn_enemy(at)
	var turret_hp: float = game.turrets[2].hp
	player.alive = false
	await _frames(300)
	_expect(ground.wall == side and side.hp < side.max_hp and inner.hp == inner.max_hp
		and ground.global_position.y < side.ceiling and game.turrets[2].hp == turret_hp,
		"ground bug attacks the low wall from below and leaves its turret intact")
	side.damage(side.hp, INF)
	await _frames(270)
	_expect(ground.wall == inner and inner.hp < inner.max_hp and ground.global_position.z > AsterTerrain.FRONT_Z,
		"after breaching the first line the beetle attacks the main wall")
	inner.damage(inner.hp, INF)
	for entry: AsterStructure in game.entry_gates:
		var health := entry.hp
		for frame in range(1500):
			await physics_frame
			if entry.hp < health:
				break
		_expect(ground.wall == entry and entry.hp < health,
			"beetle follows the unobstructed route from the wing breach and attacks " + entry.name)
		entry.damage(entry.hp, INF)
	for frame in range(1300):
		await physics_frame
		if game.core.hp < game.core.max_hp:
			break
	_expect(ground.state == &"inside" and ground.global_position.y > game.core.global_position.y - .30
		and game.core.hp < game.core.max_hp, "ground bug crosses both gates and attacks the bunker from the actual courtyard")
	ground.damage(ground.hp, Vector3.INF, Vector3.UP, INF)
	_expect(not right.direct_ramp and not game.has_node("OutworkAccess"),
		"the low wall has no service ramp for ground units")
	left.wall.damage(left.wall.hp, INF)
	_expect(left.rebuilding and left.hp == 0 and left.rounds == 0 and not left.has_box, "support wall destruction wipes turret and ammunition")
	_expect(not left.repair(40.0), "turret repair is blocked while the supporting wall is down")
	player.alive = true
	await _warp(left.wall.global_position + Vector3.UP * 0.04)
	var foundation: float = left.wall.max_hp * game.balance.turret_foundation_fraction
	left.wall.repair(foundation - 1.0)
	await _frames(8)
	_expect(not left.wall.blocking, "repair waits to restore wall collision if occupied")
	await _warp(game.SPAWN)
	await _frames(8)
	_expect(left.wall.blocking and not left.repair(40.0), "collision returns before the wall can support turret repairs")
	left.wall.repair(1.0)
	_expect(left._mount_ready() and left.wall.hp < left.wall.max_hp, "a secure, damaged wall can support turret repairs")
	left.repair(90)
	left.damage(40, INF)
	_expect(is_equal_approx(left.hp, 50) and left.rebuilding, "incoming damage still applies while structure is rebuilt")
	left.repair(left.max_hp)
	_expect(not left.rebuilding and not left.has_box and left.rounds == 0, "rebuilt turret remains empty")
	var visible: AsterBug = game.assault.spawn_enemy(right.wall.global_position + right.wall.outward * 6 + Vector3.UP * 0.04)
	var initial: float = visible.hp
	await _frames(24)
	_expect(not right.ready_to_fire() and right.shots_fired == 0 and visible.hp == initial, "empty installed box disables turret fire")

func _respawn() -> void:
	game.points = 1
	player.damage(player.hp, INF)
	_expect(game.points == 1 and not player.alive and game.respawn_left > 0.0, "death starts countdown without debiting")
	await _frames(306)
	_expect(game.points == 0 and player.alive and player.hp == game.balance.player_hp and player.magazine == game.balance.rifle_magazine, "respawn restores player and debits once")
	await _frames(20)
	_expect(not game.lost and game.points == 0, "a living player can continue with zero points")
	player.damage(player.hp, INF)
	_expect(game.lost and "возрождения" in game.loss_reason, "next death at zero points ends run")
	await _fresh()
	player.damage(player.hp, INF)
	game.core.damage(game.core.hp, INF)
	await _frames(320)
	_expect(game.lost and not player.alive and game.points == game.balance.respawn_points and "Ворота бункера" in game.loss_reason,
		"destruction of the bunker gate ends the match during respawn")
	game.combat_points = 345
	game.command_points = 12
	game.turret_tuning.apply_upgrade(AsterTurretTuning.Path.STABILITY)
	game.economy_tuning.queue_upgrade(AsterTuning.Currency.COMBAT)
	game.restart()
	await process_frame
	await process_frame
	game = current_scene
	_expect(is_instance_valid(game) and game.assault.elapsed < 1.0 and game.kills == 0 and game.player.alive
		and game.points == game.balance.respawn_points and game.core.hp == game.core.max_hp
		and game.combat_points == 0 and game.command_points == 0
		and game.turret_tuning.upgrade_level(AsterTurretTuning.Path.STABILITY) == 0
		and game.economy_tuning.remaining(AsterTuning.Currency.COMBAT) == 0.0, "restart resets wallets, installed ranks and pending upgrades")


func _main_menu_flow() -> void:
	var home_scene := "res://scenes/main_menu.tscn"
	var loading_scene := "res://scenes/loading.tscn"
	_expect(ProjectSettings.get_setting("application/run/main_scene") == loading_scene and ProjectSettings.get_setting("application/boot_splash/image") == "res://assets/aster.png", "application starts with the Aster splash and loading screen")
	change_scene_to_file(loading_scene)
	await scene_changed
	_expect(current_scene.target_scene == home_scene and current_scene._progress.indeterminate, "startup loading screen prepares the main menu")
	await scene_changed
	var menu := current_scene
	_expect(menu._home.visible and not menu._settings.visible and [menu._start.text, menu._map_review.text, menu._options.text, menu._exit.text] == ["Начать игру", "Разметка карты", "Настройки", "Выход"], "startup offers the game, map review, settings, and exit")
	var orbit := menu.get_node("Orbit")
	_expect(orbit._camera.current and orbit._ships.size() == 4, "the menu mounts a camera and the four orbital ships")
	var flagship = orbit._ships[0]
	var old_position: Vector3 = flagship.mesh.position
	var old_angle: float = orbit._planet_angle
	await process_frame
	await process_frame
	_expect(flagship.mesh.position != old_position and orbit._planet_angle > old_angle,
		"the orbit backdrop rotates the terrain and moves the flagship")
	var original_sensitivity := AsterSettings.sensitivity
	var original_view_distance := AsterSettings.view_distance
	var original_graphics := AsterSettings.graphics_quality
	var menu_view_distance := AsterSettings.MIN_VIEW_DISTANCE if original_view_distance > AsterSettings.MIN_VIEW_DISTANCE else AsterSettings.MIN_VIEW_DISTANCE + AsterSettings.VIEW_DISTANCE_STEP
	menu._options.pressed.emit()
	menu._settings.sensitivity.value = 0.0042
	menu._settings.graphics.view_distance_slider.value = menu_view_distance
	const Quality := AsterGraphics.Quality
	const Discrete := RenderingDevice.DEVICE_TYPE_DISCRETE_GPU
	_expect(AsterGraphics.recommend_for("NVIDIA GeForce GT 1030", Discrete, 4, 6 * AsterGraphics.GIB) == Quality.LOW
		and AsterGraphics.recommend_for("Apple M4 (Apple9)", RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU, 10, 16 * AsterGraphics.GIB) == Quality.HIGH,
		"automatic graphics selects Low on the reported PC and High on a 16 GiB M4")
	var menu_graphics := menu._settings.graphics.get_child(1) as Container
	(menu_graphics.get_child(Quality.LOW + 1) as Button).pressed.emit()
	AsterSettings.graphics_quality = AsterGraphics.AUTO
	AsterSettings.load_from_disk()
	_expect(AsterSettings.graphics_quality == Quality.LOW, "a manual graphics selection overrides Auto and survives reload")
	_expect(menu._settings.visible and is_equal_approx(AsterSettings.sensitivity, 0.0042), "settings open and the sensitivity slider updates the input setting")
	menu._settings.sensitivity.value = original_sensitivity
	menu._settings._back.pressed.emit()
	_expect(menu._home.visible and not menu._settings.visible, "settings return to the main menu")
	AsterSettings.view_distance = AsterSettings.MAX_VIEW_DISTANCE
	AsterSettings.load_from_disk()
	_expect(AsterSettings.view_distance == menu_view_distance, "view distance is saved and loaded from the display settings")
	menu._start.pressed.emit()
	await scene_changed
	_expect(current_scene.scene_file_path == loading_scene and current_scene.target_scene == "res://scenes/outpost.tscn", "start shows the outpost loading screen")
	await scene_changed
	game = current_scene
	_expect(is_equal_approx(game.daylight._view_distance, float(menu_view_distance))
		and game.daylight._environment.fog_depth_end >= float(menu_view_distance), "a new game uses the configured view distance")
	_expect(not game.daylight._sun.shadow_enabled and not game.daylight._environment.ssao_enabled
		and game.dust.quality == Quality.LOW and game.assault.active_cap() == 165,
		"Low removes costly visual effects while retaining the full siege population")
	await _frames(58)
	_expect(game.assault.elapsed > 0.8 and not game.assault.enemies.is_empty(), "start opens the actual outpost and activates continuous siege")
	game.set_paused(true)
	game.hud._options.pressed.emit()
	var pause_graphics := game.hud._settings.graphics.get_child(1) as Container
	(pause_graphics.get_child(Quality.ULTRA + 1) as Button).pressed.emit()
	_expect(game.paused and game.daylight._sun.shadow_enabled and game.daylight._environment.ssao_enabled
		and game.dust.quality == Quality.ULTRA and AsterSettings.graphics_quality == Quality.ULTRA,
		"graphics changes take effect on the current paused map without a restart")
	(pause_graphics.get_child(0) as Button).pressed.emit()
	_expect(AsterSettings.graphics_quality == AsterGraphics.AUTO
		and AsterGraphics.effective_quality(AsterSettings.graphics_quality) == AsterGraphics.recommended_quality(),
		"Auto can be selected again after using a manual preset")
	var shake_slider: HSlider = game.hud._settings.general.find_children("*", "HSlider", true, false)[0]
	var shake := AsterSettings.barrage_shake
	shake_slider.value = 0.21
	game.set_paused(false)
	AsterSettings.barrage_shake = 0.0
	AsterSettings.load_from_disk()
	_expect(is_equal_approx(AsterSettings.barrage_shake, 0.21), "artillery shake persists across settings reload")
	game.set_paused(true)
	shake_slider.value = shake
	var fog_before: float = game.daylight._environment.fog_depth_end
	game.hud._settings.graphics.view_distance_slider.value = AsterSettings.MAX_VIEW_DISTANCE
	_expect(is_equal_approx(game.daylight._view_distance, float(AsterSettings.MAX_VIEW_DISTANCE))
		and game.daylight._environment.fog_depth_end > fog_before
		and game.player.eye.far > game.cargo_drops._release.length(), "the pause slider updates terrain visibility while keeping the fleet within the camera range")
	game.hud._settings.graphics.view_distance_slider.value = original_view_distance
	AsterSettings.graphics_quality = original_graphics
	game.hud._main_menu.pressed.emit()
	_expect(game.hud._confirm.visible and paused, "leaving an active game requests confirmation")
	game.hud._confirm.confirmed.emit()
	await scene_changed
	_expect(current_scene.scene_file_path == home_scene and not paused, "pause returns to the main menu and clears the session pause")
