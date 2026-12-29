extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")
const Kinds := AsterBug.Kind
const Zones := AsterDamage.Zone

var game: Node
var failures := 0

func _initialize() -> void:
	call_deferred(&"_run")

func _run() -> void:
	await _fresh()
	_check_waves()
	await _fresh()
	await _armor_and_wings()
	await _fresh()
	await _wingless_on_slopes()
	await _fresh()
	_check_organs()
	await _fresh()
	await _tank()
	await _fresh()
	await _tank_caves()
	await _fresh()
	await _super_tank()
	await _fresh()
	await _kamikaze()
	await _fresh()
	await _transporter()
	await _fresh()
	await _ram()
	await _fresh()
	await _shooter()
	await _fresh()
	await _catapult()
	await _fresh()
	await _catapult_cover()
	await _fresh()
	await _catapult_player()
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER SPECIAL BEETLES failures=", failures)
	quit(1 if failures > 0 else 0)

func _fresh() -> void:
	if is_instance_valid(game):
		game.free()
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([6, 1, 2, 4])
	game.balance.engineer_initial_count = 0
	root.add_child(game)
	game.environment_audio.set_process(false)
	game.assault.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	for turret: AsterTurret in game.turrets:
		turret.rounds = 0
	await _frames(3)

func _frames(count: int) -> void:
	for index in range(count):
		await physics_frame

func _expect(result: bool, description: String) -> void:
	if result:
		print("PASS ", description)
	else:
		failures += 1
		printerr("FAIL ", description)

func _spawn(kind: AsterBug.Kind, at: Vector3) -> AsterBug:
	return game.assault.spawn_enemy(at, kind)

func _check_waves() -> void:
	var assault: AsterAssault = game.assault
	var start_clock: float = game.daylight.elapsed
	game.daylight.set_clock(380.0)
	assault._special_rng.seed = 567
	var early := 0
	var late := 0
	var kinds := {}
	var tank_start: float = game.balance.tank_start
	var full_weight := tank_start + 105.
	for time: float in [120.0, tank_start, full_weight, 730.0]:
		assault.elapsed = time
		for round in range(2000):
			for flying in [false, true]:
				var kind := assault._wave_kind(flying)
				if kind not in [Kinds.FLYER, Kinds.GROUND]:
					if time == 120.0 and kind != Kinds.SHOOTER:
						early += 1
					if time == 730.0 and kind != Kinds.SHOOTER:
						late += 1
					if not kinds.has(kind):
						kinds[kind] = time
	_expect(early > 0 and late > early * 3 and kinds.size() == 6 and kinds.get(Kinds.TANK) == full_weight,
		"specials become more frequent and the tank appears during its ramp")
	assault.elapsed = game.balance.air_special_ramp_time
	var dive_bombers := 0
	var shooters := 0
	var common := 0
	for roll in range(2000):
		dive_bombers += int(assault._wave_kind(true) == Kinds.KAMIKAZE)
		var kind := assault._wave_kind(false)
		shooters += int(kind == Kinds.SHOOTER)
		common += int(kind == Kinds.GROUND)
	_expect(absf(float(shooters) / maxi(1, common + shooters) - 0.40) < 0.035, "needle shooters are about 40% of common dark-night ground reinforcements")
	var bomber_rate: float = game.balance.air_special_chance * game.balance.kamikaze_share
	_expect(absf(dive_bombers / 2000. - bomber_rate) < .035, "dark-night kamikaze share at full air pressure")
	game.daylight.set_clock(start_clock)
	game.balance.active_limit = 2
	_spawn(Kinds.KAMIKAZE, Vector3(1, 8, 30))
	_spawn(Kinds.TANK, Vector3(1, 0.04, 27))
	_spawn(Kinds.RAM, Vector3(6, 0.04, 29))
	_expect(assault.flyer_count == 1 and assault.enemies.size() == 3 and _spawn(Kinds.TRANSPORTER, Vector3(5, 8, 30)) == null
		and _spawn(Kinds.SHOOTER, Vector3(7, 0.04, 28)) == null, "normal and special units use the same air and ground caps")

func _armor_and_wings() -> void:
	_expect(AsterDamage.after_armor(50.0, 30.0, 20.0) == 40.0 and AsterDamage.after_armor(0.0, 300.0, 0.0) == 0.0
		and AsterDamage.after_armor(20.0, 300.0, 0.0) == 1.0 and AsterDamage.after_armor(20.0, 30.0, 40.0) == 20.0,
		"flat armor subtracts penetration with a five percent damage floor")
	var wall: AsterStructure = game.walls[0]
	var mounted: AsterTurret = game.turrets[0]
	var player: AsterPlayer = game.player
	var hp := player.hp
	player.damage(10.0, 1.0)
	wall.damage(10.0, 1.0)
	mounted.damage(10.0, 1.0)
	_expect(player.hp == hp - AsterDamage.after_armor(10., game.balance.player_armor, 1.)
		and wall.hp == wall.max_hp - AsterDamage.after_armor(10., wall.armor_rating(), 1.)
		and mounted.hp == mounted.max_hp - AsterDamage.after_armor(10., game.fortification_tuning.turret_armor(), 1.),
		"player, wall and turret use the common damage calculation")
	var tank := _spawn(Kinds.TANK, Vector3(0, 10.0, 46.0))
	tank.set_physics_process(false)
	await _frames(3)
	var center := tank.hit_point()
	var dorsal := AsterBallistics.trace(tank.get_world_3d(), center + Vector3.UP * 3.0, center, AsterArt.ENEMY)
	var belly := AsterBallistics.trace(tank.get_world_3d(), center + Vector3.DOWN * 3.0, center, AsterArt.ENEMY)
	var front := AsterBallistics.trace(tank.get_world_3d(), center + Vector3.FORWARD * 3.0, center, AsterArt.ENEMY)
	_expect(not dorsal.is_empty() and not belly.is_empty() and not front.is_empty()
		and tank.hit_zone(dorsal.position, dorsal.normal) == Zones.BACK
		and tank.hit_zone(belly.position, belly.normal) == Zones.BELLY
		and tank.hit_zone(front.position, front.normal) == Zones.HEAD, "real body rays resolve back, belly and head separately")
	if not dorsal.is_empty() and not belly.is_empty():
		var drops: int = game.bug_fx._next_drop
		var start := tank.hp
		var glance := tank.damage(20.0, dorsal.position, dorsal.normal, 5.0)
		_expect(glance and tank.hp == start - 1.0 and game.bug_fx._next_drop == drops, "a glancing shell hit sparks without bleeding")
		var weak := tank.hp
		tank.damage(20.0, belly.position, belly.normal, 5.0)
		_expect(tank.hp == weak - 18.0 and game.bug_fx._next_drop != drops, "the same projectile penetrates the softer belly")
		var heavy := tank.hp
		tank.damage(20.0, dorsal.position, dorsal.normal, 65.0)
		_expect(tank.hp == heavy - 20.0 and tank._zone_armor[Zones.BACK] == 55.0, "high penetration defeats armor without degrading its value")

	var flyer := _spawn(Kinds.FLYER, Vector3(8.0, 12.0, 46.0)) as AsterFlyingBug
	flyer.set_physics_process(false)
	var wing := flyer._organs[1]
	var pane := wing.visuals[0]
	await _frames(2)
	var point := pane.to_global(pane.get_aabb().get_center())
	var ray := AsterBallistics.trace(flyer.get_world_3d(), point + Vector3.UP * 3.0, point - Vector3.UP, AsterArt.SOLID | AsterArt.ENEMY)
	_expect(not ray.is_empty() and ray.collider == flyer and ray.organ == 1 and ray.surface == pane, "the moving wing mesh has a separate projectile hitbox")
	var ballistics: AsterBallistics = game.ballistics
	ballistics.fire(point + Vector3.UP * 3.0, Vector3.DOWN, 5.0, 12.0, true, Vector3.ZERO, Vector3.ZERO, 0.0, true, 5.0)
	await _frames(3)
	_expect(flyer.hp == flyer.max_hp - 12.0 and wing.hp == wing.max_hp - 12.0 and flyer._wing_speed_factor < 1.0
		and flyer.is_airborne(), "a projectile damages the wing and body once, slowing flight")
	ballistics.fire(point + Vector3.UP * 3.0, Vector3.DOWN, 5.0, 22.0, true, Vector3.ZERO, Vector3.ZERO, 0.0, true, 5.0)
	await _frames(3)
	_expect(flyer.hp == 0.0 and not wing.visuals[0].visible and flyer not in game.assault.enemies
		and game.assault.flyer_count == 0 and game.kills == 1, "a severed wing kills and frees the air slot immediately")
	var height := flyer.global_position.y
	await _frames(40)
	_expect(flyer.global_position.y < height - 4.0 and flyer._look.rotation.z < -1.0, "the corpse drops and rolls")
	var body := AsterBallistics.trace(flyer.get_world_3d(), flyer.hit_point() + Vector3.UP, flyer.hit_point(), AsterArt.ENEMY)
	_expect(body.is_empty() and not flyer.is_ground_target(), "the falling body cannot be shot or selected")
	await _frames(65)
	_expect(not is_instance_valid(flyer), "the body disappears after the death animation")

func _wingless_on_slopes() -> void:
	game.player.alive = false
	var locations := [Vector2(-59.23, 111.41), Vector2(31.78, 117.27), Vector2(47.65, 117.33)]
	var bodies: Array[AsterFlyingBug] = []
	for site: Vector2 in locations:
		var floor := AsterTerrain.surface_height(site.x, site.y)
		var flyer := _spawn(Kinds.FLYER, Vector3(site.x, floor + 4.0, site.y)) as AsterFlyingBug
		flyer.damage(flyer.hp, Vector3.INF, Vector3.UP, INF, 0)
		flyer.damage(flyer.max_hp)
		flyer.ground_in_storm()
		_expect(flyer.hp == 0.0 and flyer._organs[0].hp == 0.0 and not flyer._organs[0].visuals[0].visible,
			"one lethal shot also detaches the struck wing")
		bodies.append(flyer)
	var paid: int = game.combat_points
	_expect(game.kills == bodies.size() and paid == 30 * bodies.size()
		and game.assault.flyer_count == 0, "simultaneous wing and body loss pays only once")
	await _frames(60)
	var landed: Array[Vector3] = []
	for flyer in bodies:
		var at := flyer.global_position
		landed.append(at)
		_expect(flyer.is_on_floor() and absf(at.y - AsterTerrain.surface_height(at.x, at.z)) < 0.2,
			"body rests on the canyon slope")
	await _frames(25)
	for index in bodies.size():
		_expect(bodies[index].global_position.is_equal_approx(landed[index]), "no ground movement after impact")

func _strike_organ(bug: AsterBug, zone: int) -> bool:
	for index in range(bug._organs.size()):
		var organ := bug._organs[index]
		if organ.zone != zone:
			continue
		bug.damage(organ.max_hp, organ.visuals[0].to_global(organ.visuals[0].get_aabb().get_center()), Vector3.UP, INF, index)
		return organ.hp == 0.0 and not organ.visuals[0].visible
	return false

func _check_organs() -> void:
	var ground := _spawn(Kinds.GROUND, Vector3(0, 2, 46))
	_expect(_strike_organ(ground, Zones.LEG) and ground._leg_speed_factor() < 1.0, "one destroyed leg slows ground movement")
	_expect(_strike_organ(ground, Zones.TAIL) and ground._tail_disabled, "ground beetle loses its tail strike")
	var catapult := _spawn(Kinds.CATAPULT, Vector3(3, 2, 46)) as AsterSpecialBug
	catapult.state = &"catapult_dig"
	catapult._rock.show()
	_expect(_strike_organ(catapult, Zones.TAIL) and catapult.state == &"front" and not catapult._rock.visible,
		"Catapult loses its ranged attack when the tail is destroyed")
	var shooter := _spawn(Kinds.SHOOTER, Vector3(6, 2, 46)) as AsterSpecialBug
	shooter.state = &"shooter_aim"
	shooter._action_left = 0.16
	_expect(_strike_organ(shooter, Zones.QUILL) and shooter._quills_disabled and shooter.state == &"front" and shooter._action_left == 0.0,
		"Shooter loses its ranged attack without a duplicate damage event")
	var carrier := _spawn(Kinds.TRANSPORTER, Vector3(9, 9, 46)) as AsterSpecialFlyer
	carrier._passenger = ground
	ground.transport = carrier
	ground.begin_carry()
	_expect(_strike_organ(carrier, Zones.GRIP) and carrier._grips_disabled and carrier._passenger == null
		and carrier.is_airborne() and ground.state == &"transport_fall" and ground._landing_stun == 1.2,
		"destroying a Transporter grip drops its passenger")
	var kamikaze := _spawn(Kinds.KAMIKAZE, Vector3(12, 7, 46))
	var kills: int = game.kills
	_expect(_strike_organ(kamikaze, Zones.SAC) and kamikaze not in game.assault.enemies and game.kills == kills + 1,
		"destroying the sac detonates a Kamikaze once and awards the kill")

func _tank() -> void:
	var tank := _spawn(Kinds.TANK, Vector3(0, 0.055, 29))
	tank.set_physics_process(false)
	var soldier := _spawn(Kinds.GROUND, Vector3(0, 0.055, 25))
	soldier.set_physics_process(false)
	await _frames(4)
	var impact := AsterArt.ray(tank.get_world_3d(), Vector3(0, 0.8, 33), soldier.hit_point(), AsterArt.ENEMY)
	_expect(not impact.is_empty() and impact.collider == tank, "the physical Tank hitbox intercepts fire aimed at a smaller beetle")
	var step := KinematicCollision3D.new()
	_expect(soldier.test_move(soldier.global_transform, Vector3.BACK * 8.0, step) and step.get_collider() == tank,
		"ground beetles cannot walk under the Tank")
	tank.damage(100.0)
	_expect(is_equal_approx(tank.max_hp - tank.hp, 54.0), "Tank armor reduces incoming damage")
	tank.damage(10000.0)
	await _frames(3)
	impact = AsterArt.ray(soldier.get_world_3d(), Vector3(0, 0.8, 33), soldier.hit_point(), AsterArt.ENEMY)
	_expect(not impact.is_empty() and impact.collider == soldier, "a dead Tank clears the line of fire")

func _tank_caves() -> void:
	var assault: AsterAssault = game.assault
	assault._scatter(1)
	var tanks: Array[AsterSpecialBug] = []
	for route in assault._cave_routes:
		var tank := _spawn(Kinds.TANK, route[0]) as AsterSpecialBug
		tank.set_entry_path(route.slice(1), route.size() - AsterAssault.OPEN_ROUTE_POINTS - 1)
		tanks.append(tank)
	await _frames(1350)
	var exited := 0
	for tank in tanks:
		var capsule := tank._tank_body.shape as CapsuleShape3D
		if tank.global_position.z < tank._tank_cave_exit_z and not tank._tank_in_cave \
				and is_equal_approx(capsule.radius, AsterSpecialBug.TANK_RADIUS) \
				and is_equal_approx(capsule.height, AsterSpecialBug.TANK_LENGTH):
			exited += 1
	_expect(exited == 12, "Tanks use all twelve cave exits and recover their full hitboxes outside")

func _super_tank() -> void:
	var assault: AsterAssault = game.assault
	_expect(assault._next_super_tank >= game.balance.super_tank_first.x and not assault._try_super_tank(),
		"the giant is absent at the start of an ordinary siege")
	assault.elapsed = assault._next_super_tank
	game.daylight.set_clock(AsterDaylight.LIGHT_NIGHT_LENGTH * 0.5)
	_expect(not assault._try_super_tank(), "the giant waits for dark night like other special beetles")
	game.daylight.set_clock(380.0)
	var spawned := assault._try_super_tank()
	_expect(spawned, "the giant emerges from a screened route during dark night")
	if not spawned:
		return
	var giant := assault.enemies.back() as AsterSpecialBug
	_expect(giant.kind == Kinds.SUPER_TANK and giant._look.scale == Vector3.ONE * 2.0 and giant.max_hp > game.balance.tank_hp * 15.0
		and assault._next_super_tank >= assault.elapsed + game.balance.super_tank_interval.x and not assault._try_super_tank(),
		"the giant uses a double-sized tank model with heavy armor and a long spawn interval")
	var start := giant.global_position
	await _frames(720)
	_expect(giant.global_position.z < start.z - 8.0, "the giant walks out of its full-width route without getting stuck")
	for mount: AsterTurret in game.turrets:
		for path in range(mount.tuning.path_count()):
			for level in range(mount.tuning.level_cap(path)):
				mount.tuning.apply_upgrade(path)
		mount.rounds = mount.capacity()
	game.player.alive = false
	giant.global_position = Vector3(0, AsterTerrain.surface_height(0.0, 36.0) + 0.04, 36.0)
	giant.set_physics_process(false)
	await _frames(1200)
	_expect(is_instance_valid(giant) and giant.hp > 0.0 and giant.hp < giant.max_hp,
		"the giant survives 20 seconds under fully upgraded automatic defenses")

func _kamikaze() -> void:
	var section: AsterStructure = game.gate
	game.player.global_position = Vector3(0, 0.08, 13.8)
	var neighbor := _spawn(Kinds.GROUND, Vector3(0.7, 0.04, 14.5))
	neighbor.set_physics_process(false)
	var attacker := _spawn(Kinds.KAMIKAZE, Vector3(0, 1.65, 14.25))
	var starting_wall := section.hp
	var starting_player: float = game.player.hp
	_expect(_strike_organ(attacker, Zones.WING) and attacker.hp == 0.0 and not attacker._look.visible
		and game.kills == 1, "a wing hit detonates a Kamikaze immediately")
	attacker.damage(1000.0)
	_expect(game.player.hp < starting_player and section.hp < starting_wall and neighbor.hp == neighbor.max_hp,
		"shooting down a Kamikaze immediately damages only the player and buildings")
	var remaining: float = game.player.hp
	await _frames(95)
	_expect(game.player.hp == remaining, "the visible Kamikaze residue has no damage ticks")
	attacker = _spawn(Kinds.KAMIKAZE, Vector3(0, 1.4, 21))
	for frame in range(300):
		if attacker not in game.assault.enemies:
			break
		await physics_frame
	_expect(attacker not in game.assault.enemies and game.player.hp < remaining and game.kills == 1, "contact also detonates without awarding the player a kill")

func _transporter() -> void:
	var passenger := _spawn(Kinds.GROUND, Vector3(0, 0.04, 23.0))
	passenger.set_physics_process(false)
	var carrier := _spawn(Kinds.TRANSPORTER, Vector3(0, 4.0, 25.0))
	for frame in range(300):
		if passenger.state == &"carried":
			break
		await physics_frame
	_expect(passenger.state == &"carried" and game.assault.enemies.size() == 2, "a Transporter picks up an existing beetle")
	if passenger.state != &"carried":
		return
	passenger.set_physics_process(true)
	await _frames(18)
	var hit := AsterArt.ray(carrier.get_world_3d(), passenger.hit_point() + Vector3.RIGHT * 4.0, passenger.hit_point(), AsterArt.ENEMY)
	_expect(not hit.is_empty() and hit.collider == passenger, "the carried beetle remains a valid bullet target")
	_expect(_strike_organ(carrier, Zones.WING) and carrier.hp == 0.0 and carrier not in game.assault.enemies
		and passenger.transport == null and game.kills == 1, "one wing hit kills only the carrier")
	_expect(passenger.state == &"transport_fall" and passenger.hp == passenger.max_hp, "a downed Transporter drops its living passenger")
	for frame in range(180):
		if passenger.state == &"transport_stun":
			break
		await physics_frame
	_expect(passenger.state == &"transport_stun" and passenger._landing_stun >= 1.0 and passenger._landing_stun <= 2.0,
		"a crash landing stuns the passenger for one to two seconds")
	await _frames(130)
	_expect(passenger.state not in [&"transport_stun", &"transport_fall", &"carried"], "the passenger resumes the assault after the stun")
	await _fresh()
	passenger = _spawn(Kinds.GROUND, Vector3(-1.0, 0.04, 36))
	passenger.set_entry_path(PackedVector3Array([Vector3(-1.0, 0.0, 19.0)]))
	carrier = _spawn(Kinds.TRANSPORTER, Vector3(-1.0, 5.0, 38))
	for frame in range(600):
		if passenger.state == &"transport_fall":
			break
		await physics_frame
	var court_floor := AsterRedCanyon.authored(Vector3(0.0, 13.5, 0.0)).y
	var dropped_at := passenger.global_position
	var landing := AsterArt.ray(passenger.get_world_3d(), dropped_at, dropped_at + Vector3.DOWN * 8.0, AsterArt.SOLID)
	_expect(passenger.state == &"transport_fall" and passenger.transport == null
		and dropped_at.z < 0.0 and not landing.is_empty() and absf(landing.position.y - court_floor) < .16,
		"a successful delivery releases the same passenger over the courtyard")

func _ram() -> void:
	game.player.alive = false
	var door: AsterStructure = game.outer_gate
	door.toggle_gate()
	await _frames(72)
	door.hp = 70.0
	var next: AsterStructure = game.gate
	var before := next.hp
	var warrior := _spawn(Kinds.RAM, Vector3(0.85, AsterTerrain.surface_height(0.85, 18.2) + .05, 18.2))
	for frame in range(720):
		if door.hp <= 0.0 and next.hp < before:
			break
		await physics_frame
	_expect(door.hp == 0.0, "the Ram charges and destroys an open gate")
	_expect(next.hp < before and warrior.hp > 0.0, "the Ram retargets the closed inner pair after breaking the outer pair")

func _shooter() -> void:
	game.player.global_position = Vector3(0, 0.08, 29)
	var shooter := _spawn(Kinds.SHOOTER, Vector3(0, 0.04, 40))
	for frame in range(240):
		if game.player.hp < game.balance.player_hp:
			break
		await physics_frame
	await _frames(28)
	var total_damage: float = game.balance.player_hp - game.player.hp
	_expect(total_damage >= game.balance.shooter_damage * 2.0
		and game.player.global_position.distance_to(shooter.global_position) > 5.0,
		"the Shooter launches several physical quills in a ranged burst")
	shooter.global_position = game.player.global_position + Vector3.BACK * 0.95
	shooter._cooldown = 100.0
	var before: float = game.player.hp
	await _frames(85)
	_expect(game.player.hp < before, "the Shooter still attacks at close range using the normal ground beetle behavior")

func _catapult() -> void:
	var target: AsterStructure = game.outer_gate
	for section: AsterStructure in game.walls:
		if section != target:
			section.damage(section.hp, INF)
	for turret: AsterTurret in game.turrets:
		turret.destroy()
	await _frames(3)
	var catapult := _spawn(Kinds.CATAPULT, target.global_position + Vector3(0.2, 0.05, 18.0))
	var starting := target.hp
	var wound := _spawn(Kinds.GROUND, target.global_position + Vector3(0.65, 0.02, 1.20))
	wound.set_physics_process(false)
	game.player.global_position = target.global_position + Vector3(-.72, .03, 1.15)
	for frame in range(930):
		if target.hp < starting and wound.hp < wound.max_hp:
			break
		await physics_frame
	_expect(target.hp < starting and wound.hp < wound.max_hp and game.player.hp < game.balance.player_hp and catapult.hp > 0.0,
		"a Catapult rock targets the base and damages the structure, player and allied beetles")

func _catapult_cover() -> void:
	# A live battery takes priority over the outwork screened by this obstacle.
	for turret: AsterTurret in game.turrets:
		turret.hp = 0.0
	var catapult := _spawn(Kinds.CATAPULT, Vector3(0.0, 0.05, 35.0)) as AsterSpecialBug
	var ground := AsterTerrain.surface_height(0.0, 31.3)
	AsterArt.collider(game, Vector3(2.4, 2.65, 1.0), Vector3(0.0, ground + 1.27, 31.3), AsterArt.SOLID)
	var peeking := false
	var retreated := false
	for frame in range(700):
		if not is_instance_valid(catapult):
			break
		if catapult.state == &"catapult_throw" and catapult._cover.is_finite():
			peeking = catapult._firing_position.distance_to(catapult._cover) > 1.0
		if peeking and catapult.state == &"catapult_retreat" and catapult._cover.distance_to(catapult.global_position) < 0.65:
			retreated = true
			break
		await physics_frame
	_expect(peeking and retreated, "the Catapult leaves available cover to fire and returns to it afterward")

func _catapult_player() -> void:
	for structure: AsterStructure in game.walls:
		structure.damage(structure.hp, INF)
	for turret: AsterTurret in game.turrets:
		turret.destroy()
	game.player.global_position = Vector3(0.2, 0.04, 28.0)
	var catapult := _spawn(Kinds.CATAPULT, Vector3(0, 0.04, 38.0)) as AsterSpecialBug
	for frame in range(600):
		if game.player.hp < game.balance.player_hp:
			break
		await physics_frame
	_expect(catapult._target == game.player and game.player.hp < game.balance.player_hp,
		"the Catapult switches to the player once the defenses are destroyed")
