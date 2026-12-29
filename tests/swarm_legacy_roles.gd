extends "res://tests/swarm_fixture.gd"

# Ground counterparts to legacy_roles.gd. Exercise live R2 slots and the
# sensor/weapon interfaces. No actor is spawned to perform a native attack.
const Gun = AsterTurretTuning.Type
const Zone = AsterDamage.Zone
const Roles := preload("res://scripts/legacy_roles.gd")

func exercise() -> void:
	game.player.alive = false
	game.daylight.set_clock(150., true)
	_priorities()
	_screen()
	_duel()
	_crusher()
	_claws()
	_step_ranges()
	_battery_and_burn()
	_interrupt()

func _order(gun: int) -> PackedInt64Array:
	return pool.rank_gun(Vector3(0, 3, 18), 150., 4. if gun == Gun.BULBA else 0.,
		AsterTerrain.FRONT_APPROACH_Z, game.balance.bulba_group_minimum,
		game.balance.bulba_overlap_penalty, PackedVector3Array(), gun)

func _priorities() -> void:
	var kinds := [K.GROUND, K.SHOOTER, K.RAM, K.TANK, K.CATAPULT, K.SUPER_TANK]
	if not spawn(kinds, [at(0, 43), at(1, 44), at(-1, 44), at(-12, 56), at(8, 63), at(12, 70)]):
		return
	var ripper := id(K.GROUND)
	var shooter := id(K.SHOOTER)
	var crusher := id(K.SUPER_TANK)
	var cat := id(K.CATAPULT)
	var direct := _order(Gun.THRESHER)
	var gauss := _order(Gun.STINGER)
	var rockets := _order(Gun.BULBA)
	check(direct.size() == kinds.size() and direct[0] == shooter and direct[1] == ripper, "T1 prioritizes shooters then rippers")
	check(gauss.size() == kinds.size() and gauss[0] == crusher and gauss[1] == id(K.TANK), "T2 uses hull armor")
	check(_order(Gun.DRAGONFLY).is_empty(), "T3 rejects ground targets")
	check(not rockets.is_empty() and rockets[0] == cat and rockets.has(ripper), "T4 lone launcher outranks cluster")
	var battery := pool.artillery(AsterDreadnoughtBattery.MIN_TARGET_Z, 140.)
	check(battery[0].size() == kinds.size() and battery[2][5] == 2 and battery[2][3] == 1
		and battery[2][0] == 0 and battery[3][5] == game.balance.super_tank_zone_armor[Zone.BODY], "T5 threat classes and hull armor")
	for kind: int in kinds:
		var handle := id(kind)
		var hp := pool.health(handle)
		var data := pool.recon(handle)
		var armor: PackedFloat32Array = game.balance.bug_armor(kind)
		check(data.kind == kind and data.max_hp == hp and data.armor == armor[Zone.BODY], "recon profile %d" % kind)
		pool.damage_hit(handle, -1, 25., Vector3.INF, Vector3.UP, 2., true)
		check(is_equal_approx(pool.health(handle), hp - AsterDamage.after_armor(25., armor[Zone.BODY], 2.)), "splash armor %d" % kind)
		var shell: int = ground.stats[kind].dmg_shell
		var pose: Transform3D = pool.part_transform(handle, shell)
		var normal: Vector3 = (pose.basis * Vector3.FORWARD).normalized()
		hp = pool.health(handle)
		pool.damage_hit(handle, shell, 36., pose * Vector3(0, .7, -.5), normal, 3., false)
		var zone := Zone.SIDE if kind in [K.TANK, K.SUPER_TANK] else Zone.HEAD
		check(is_equal_approx(pool.health(handle), hp - AsterDamage.after_armor(36., armor[zone], 3.)), "local head threshold %d" % kind)
	cut(cat, ground.stats[K.CATAPULT].dmg_zones.find(Zone.TAIL))
	rockets = _order(Gun.BULBA)
	check(not rockets.is_empty() and rockets[0] == ripper, "T4 returns to cluster after the scoop breaks")
	var center := pool.track(ripper)[0]
	var before := pool.health(ripper)
	pool.area_hits(center, Vector3.ZERO, game.balance.catapult_damage, game.balance.catapult_radius,
		game.balance.rock_penetration, true, AsterArt.SOLID)
	check(pool.health(ripper) < before, "friendly rock blast")

func _block(kind: int) -> void:
	var handle := id(kind)
	var point := pool.positions()[pool.resolve(handle)]
	var body: Vector4 = info(kind).capsule
	var prone := Transform3D(Basis(Vector3.RIGHT, PI * .5), point + Vector3.UP * .318)
	check(not pool.stance_clear(prone, .232, 1.38, Vector3.ZERO), "prone legs blocked %d" % kind)
	for height: float in [AsterPlayer.STAND_HEIGHT, AsterPlayer.CROUCH_HEIGHT, AsterPlayer.PRONE_HEIGHT]:
		var radius := AsterPlayer.BODY_RADIUS
		var offset: float = game.player._capsule_center(height)
		var start := point + Vector3.LEFT * 5.
		var end := point + Vector3.RIGHT * 5.
		var stop: Vector3 = pool.block_player(start, end, radius, height, offset)
		check(stop.x < point.x - body.x * .5, "continuous capsule collision %d/%s" % [kind, height])
		var up := Vector3.UP * 8.
		check(pool.block_player(start + up, end + up, radius, height, offset) == end + up, "clear above tank %d" % kind)

func _screen() -> void:
	if not spawn([K.TANK, K.GROUND], [at(0, 42), at(.3, 45)]):
		return
	_block(K.TANK)
	var shield := id(K.TANK)
	var rear := id(K.GROUND)
	tick()
	var state := info(K.TANK)
	check(state.guard == rear and state.gun != 0, "Bastion guards infantry against direct fire")
	var contact := pool.track(rear)[0]
	var from := contact + Vector3.FORWARD * 9.
	var hit := pool.trace(from, contact + Vector3.BACK)
	check(hit.get("swarm_id") == shield, "real shell blocks the firing line")
	var health := pool.health(rear)
	if not hit.is_empty():
		damage.hit(hit.swarm_id, hit.part, 10., hit.position, hit.normal, INF)
	check(pool.health(rear) == health, "shielded walker takes no transferred damage")
	var leg: int = ground.stats[K.TANK].dmg_zones.find(Zone.LEG)
	_check_part(shield, leg, &"Fore")
	cut(shield, leg)
	check(is_equal_approx(info(K.TANK).leg_factor, 1. - game.balance.leg_speed_loss / 6.), "damaged shield slows")
	damage.hit(shield, -1, 1e6, Vector3.INF, Vector3.UP, INF)
	check(pool.trace(from, contact + Vector3.BACK).get("swarm_id") == rear, "dead shield releases firing line")
	check(pool.block_player(from, contact, .33, 1.69, .86) == contact, "dead shield releases operator")

func _duel() -> void:
	var gun: AsterTurret
	for turret: AsterTurret in game.turrets:
		if turret.tuning.type == Gun.BULBA:
			gun = turret
			break
	check(gun != null, "T4 battery installed")
	if not gun or not spawn([K.CATAPULT], [at(gun.global_position.x, gun.global_position.z + 64.)]):
		return
	var cat := id(K.CATAPULT)
	tick(2)
	var state := info(K.CATAPULT)
	var target: AsterTurret = instance_from_id(state.target) as AsterTurret if state.target != 0 else null
	check(target != null and target.tuning.type == Gun.BULBA and
		target.global_position.distance_to(pool.track(cat)[0]) > game.balance.catapult_range, "battery duel outside ordinary range")
	for frame in 600:
		state = info(K.CATAPULT)
		if state.state == "catapult_throw":
			break
		tick()
	check(state.state == "catapult_throw" and state.firing_position.is_finite() and state.release.is_finite(), "scoop windup at firing position")
	_check_part(cat, ground.stats[K.CATAPULT].dmg_zones.find(Zone.TAIL), &"Scoop")
	var before: int = ground.events.get("rock", 0)
	tick(32)
	check(ground.events.get("rock", 0) == before + 1 and info(K.CATAPULT).cooldown > 0., "physical catapult stone and reload")
	for frame in 1000:
		state = info(K.CATAPULT)
		if state.state == "catapult_throw":
			break
		tick()
	check(state.state == "catapult_throw", "returns to firing position for second throw")
	before = ground.events.get("rock", 0)
	cut(cat, ground.stats[K.CATAPULT].dmg_zones.find(Zone.TAIL))
	tick(40)
	state = info(K.CATAPULT)
	check(state.throw_disabled and not state.state.begins_with("catapult_") and
		ground.events.get("rock", 0) == before, "scoop loss interrupts launch")

func _crusher() -> void:
	if not spawn([K.SUPER_TANK, K.GROUND], [at(12, 49), at(13.95, 47.35)]):
		return
	_block(K.SUPER_TANK)
	var giant := id(K.SUPER_TANK)
	var neighbor := pool.resolve(id(K.GROUND))
	var origin := pool.positions()[neighbor]
	tick()
	check(pool.positions()[neighbor].x > origin.x and info(K.SUPER_TANK).state == "crusher_throw", "crusher clears lane and lifts rock")
	var before: int = ground.events.get("rock", 0)
	tick(ceili(Roles.THROW_WINDUP / DT) + 2)
	check(ground.events.get("rock", 0) == before + 1, "one physical stone after windup")
	var limb: int = ground.stats[K.SUPER_TANK].dmg_zones.find(Zone.LEG)
	_check_part(giant, limb, &"Hammer")
	cut(giant, limb)
	var parts: PackedInt32Array = ground.stats[K.SUPER_TANK].organs
	check(not pool.part_transform(giant, parts.find(limb)).origin.is_finite()
		and not pool.part_transform(giant, parts.rfind(limb)).origin.is_finite(), "foreleg and hammer lost together")
	check(info(K.SUPER_TANK).throw_disabled, "broken hammer disables stones")
	damage.hit(giant, -1, pool.health(giant) - game.balance.super_tank_hp * Roles.RAGE_HP, Vector3.INF, Vector3.UP, INF)
	tick(3)
	var state := info(K.SUPER_TANK)
	check(state.enraged and is_equal_approx(state.speed, game.balance.super_tank_speed * Roles.RAGE_SPEED)
		and is_equal_approx(state.power, game.balance.super_tank_damage * Roles.RAGE_POWER), "rage applied once")

func _claws() -> void:
	if not spawn([K.GROUND], [at(0., 45.)]):
		return
	var robot: Node3D = game.engineering.robots[0]
	var home := robot.global_position
	var fighter := id(K.GROUND)
	var point := Vector3(0, 7.12, -1)
	robot.global_position = point + Vector3.RIGHT * .9
	var hp: float = robot.hp
	pool.route_resume(fighter, point, -1)
	tick(15)
	var full: float = hp - robot.hp
	cut(fighter, ground.stats[K.GROUND].dmg_zones.find(Zone.TAIL))
	pool.route_resume(fighter, point, -1)
	hp = robot.hp
	tick(15)
	check(robot.hp < hp and hp - robot.hp < full, "tail loss weakens melee against KSM")
	robot.global_position = home

func _check_part(handle: int, organ: int, module: StringName) -> void:
	var kind: int = pool.kind_of(handle)
	var parts: PackedInt32Array = ground.stats[kind].organs
	var part := parts.rfind(organ)
	var mesh: Mesh = AsterFaunaModels.parts(kind)[module]
	check(part >= 0 and _probe(handle, part, mesh, pool.part_transform(handle, part)), "R2 triangle " + String(module))

func _step_ranges() -> void:
	if not spawn([K.TANK, K.SHOOTER], [at(0, 170), at(8, 170)]):
		return
	var count := 0
	var foreign := 0
	var family := AsterBugMovementAudio.STEP_PROFILE
	for frame in 75:
		tick()
		var listener: Vector3 = pool.positions()[1] + Vector3.FORWARD * (family[&"scuttle"].z + .5)
		var contacts := pool.footsteps(listener, family[&"titan"].z, AsterBugMovementAudio.GROUND_NEIGHBOR_LIMIT)
		for j in range(1, contacts.size(), 2):
			if contacts[j].z == K.TANK:
				count += 1
			else:
				foreign += 1
	check(count > 0 and foreign == 0, "tank footsteps beyond scuttle range")

func _battery_and_burn() -> void:
	var site := game.get_node("DREADNOUGHT_01") as AsterTurretSite
	site.begin()
	site.repair(game.balance.construction_work[site.type])
	var gun: AsterDreadnought = site.dreadnought
	if not spawn([K.GROUND, K.GROUND, K.SHOOTER, K.SUPER_TANK], [at(-12, 72), at(-10, 72), at(-8, 72), at(-10, 83)]):
		return
	var giant := id(K.SUPER_TANK)
	var still_alive := id(K.GROUND)
	var shooter := id(K.SHOOTER)
	var kills: int = game.kills
	game.barrage._assign(game.assault.enemies)
	check(gun.aim_point.is_equal_approx(gun.predict(pool.track(giant)[0], Vector3.ZERO)), "T5 picks crusher above infantry group")
	var hp := pool.health(still_alive)
	var handles := PackedInt64Array([giant, shooter, still_alive])
	for handle in handles:
		if handle != still_alive:
			damage.hit(handle, -1, pool.health(handle) - 1., Vector3.INF, Vector3.UP, INF)
		damage.ignite(handle, pool.track(handle)[0], Vector3.UP, gun)
	var period: float = game.balance.incendiary_tick_period
	damage.advance(period * .5)
	damage.ignite(still_alive, pool.track(still_alive)[0], Vector3.UP, gun)
	var fire := pool.embers(handles)
	check(fire[1].y > .99 and fire[4].y > .99 and fire[7].y > .99 and pool.health(giant) == 1., "three simultaneous fires before first tick")
	damage.advance(period * .5)
	fire = pool.embers(handles)
	check(fire[1].is_zero_approx() and fire[4].is_zero_approx() and fire[7].y > .99 and
		pool.health(still_alive) == hp - game.balance.incendiary_tick_damage, "independent fire deaths and unchanged refresh phase")
	game.barrage._assign(game.assault.enemies)
	check(not gun.aim_point.is_finite(), "T5 rejects two surviving light units")
	damage.advance(period)
	check(game.kills == kills + 2 and trial.pending == 2, "fire pays out exactly once per victim")

func _interrupt() -> void:
	game.player.respawn(at(0, 38), true)
	if not spawn([K.SHOOTER], [at(0, 50)]):
		return
	var shooter := id(K.SHOOTER)
	for frame in 90:
		tick()
		if ground.events.has("quill"):
			break
	check(ground.events.get("quill", 0) == 1 and info(K.SHOOTER).quills_left > 0, "first physical shot in burst")
	var organ: int = ground.stats[K.SHOOTER].dmg_zones.find(Zone.QUILL)
	_check_part(shooter, organ, &"Quills")
	cut(shooter, organ)
	tick(60)
	var shots := 0
	for child in game.get_children():
		if child is AsterBugProjectile and child._swarm_source == shooter:
			shots += 1
			var start: Vector3 = child.global_position
			child._physics_process(DT)
			check(child.global_position.distance_to(start) > .5, "launched quill survives interruption")
	check(shots == 1 and ground.events.get("quill", 0) == 1 and info(K.SHOOTER).quills_disabled
		and info(K.SHOOTER).quills_left == 0, "organ loss suppresses remaining shots")
