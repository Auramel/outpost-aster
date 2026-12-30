extends "res://tests/swarm_fixture.gd"

const Zone := AsterDamage.Zone

func exercise() -> void:
	_burst()
	_ram()
	_hive()
	_reserve()
	_all()

func _burst() -> void:
	game.player.global_position = at(0, 38)
	game.player.velocity = Vector3.RIGHT * 3.
	if not spawn([K.SHOOTER], [at(0, 50)]):
		return
	var shooter := id(K.SHOOTER)
	var releases := PackedVector3Array()
	for step in 155:
		var count := event_log.size()
		var muzzle: Vector3 = info(K.SHOOTER).release
		tick()
		if event_log.size() > count and event_log[-1].type == "quill":
			var shot := event_log[-1]
			var origin: Vector3 = shot.from
			releases.append(origin)
			check(origin.distance_to(muzzle) < .35 and shot.to.x > 0.1 and shot.target == game.player.get_instance_id(), "R2 socket and target lead")
			if releases.size() == 3:
				break
	check(releases.size() == 3 and releases[0].distance_to(releases[1]) > .01, "three separate launches")
	tick(40)
	check(ground.events.get("quill", 0) == 3, "cooldown")
	check(pool.track(shooter)[0].distance_to(game.player.global_position) > 10., "holds firing lane during cooldown")
	for i in 200:
		tick()
		if ground.events.get("quill", 0) == 4:
			break
	check(info(K.SHOOTER).quills_left == 2, "second burst in progress")
	cut(shooter, ground.stats[K.SHOOTER].dmg_zones.find(Zone.QUILL))
	game.player.velocity = Vector3.ZERO
	var before := pool.track(shooter)[0]
	tick(90)
	check(info(K.SHOOTER).quills_disabled and ground.events.get("quill", 0) == 4
		and pool.track(shooter)[0].z < before.z - .5, "burst interrupted, closing for melee")
	var wound: float = game.player.hp
	tick(125)
	check(game.player.hp < wound and ground.events.get("quill", 0) == 4, "melee after loss of launcher")
	game.player.global_position = at(0, 38)
	if not spawn([K.SHOOTER], [at(0, 50)]):
		return
	for i in 60:
		tick()
		if info(K.SHOOTER).state == "shooter_aim":
			break
	var old := id(K.SHOOTER)
	var kills: int = game.kills
	check(info(K.SHOOTER).state == "shooter_aim", "windup before kill")
	for i in 2:
		damage.hit(old, -1, 1e6, Vector3.INF, Vector3.UP, INF, game.player)
	tick(120)
	check(game.kills == kills + 1 and not ground.events.has("quill") and pool.resolve(old) < 0
		and pool.role_info(old).is_empty() and not pool.falling_count(), "death cancels windup, one reward, fall complete")

func _ram() -> void:
	game.player.alive = false
	var gate: AsterStructure = game.outer_gate
	var hp := gate.hp
	if not spawn([K.RAM], [at(0, 43)]):
		return
	var ram := id(K.RAM)
	damage.ignite(ram, pool.track(ram)[0], Vector3.UP)
	for i in 160:
		tick()
		if info(K.RAM).buried:
			break
	var p := pool.track(ram)[0]
	var before: float = pool.health(ram)
	check(info(K.RAM).buried and not pool.mine_contact(p, 2.) and not pool.role_visible(ram)
		and pool.trace(p + Vector3.UP * 3., p - Vector3.UP * 3.).is_empty(), "underground mask")
	trial.splash(p, Vector3.UP, 1000., 2., INF, game.support)
	check(pool.health(ram) == before, "mine cannot hit submerged ram")
	tick(24)
	check(info(K.RAM).buried and pool.health(ram) < before, "burn survives burrowing")
	var charges := 0
	var last := ""
	var first_hit := -1
	for step in 750:
		tick()
		var state: String = info(K.RAM).state
		if last != state and state == "ram_charge":
			charges += 1
		last = state
		if first_hit < 0 and ground.events.has("ram"):
			first_hit = step
			check(gate.hp < hp and ground.events.ram == 1, "single impact on closed gate")
		if ground.events.get("ram", 0) == 2:
			break
	check(ground.events.get("dig", 0) == 2 and info(K.RAM).burrow_spent and not info(K.RAM).buried, "single tunnel and emergence")
	check(charges >= 2 and ground.events.get("ram", 0) == 2, "retreat and renewed charge")
	if not spawn([K.RAM], [at(0, gate.global_position.z + 4.)]):
		return
	check(gate.toggle_gate(), "opening")
	gate.tick(AsterStructure.GATE_TRAVEL_TIME + DT)
	for i in 300:
		tick()
		if ground.events.has("ram"):
			break
	check(gate.gate_open and ground.events.has("ram") and absf(event_log[-1].to.x) > 1., "open gate leaf, no imaginary panel")
	gate.damage(1e6, INF)
	tick(3)
	check(not gate.blocking and info(K.RAM).target != gate.get_instance_id(), "destroyed wall discarded")
	if not spawn([K.RAM], [at(0, gate.global_position.z)]):
		return
	gate.repair(gate.max_hp)
	gate.tick(DT)
	check(not gate.blocking, "occupied repair volume")
	damage.hit(id(K.RAM), -1, 1e6, Vector3.INF, Vector3.UP, INF)
	gate.tick(DT)
	check(gate.blocking, "restored wall after removal")

func _hive() -> void:
	var director: AsterAssault = game.assault
	game.player.alive = true
	game.player.global_position = at(0, 25)
	if not spawn([K.REAPER, K.STARBREAKER], [at(0, 38), at(4, 38)], true):
		return
	director._watch_hive()
	check(trial.pending == 0 and director.guard_count == 0, "hive waits for operator")
	var route := AsterRedCanyon.route(5)
	var post := route[mini(director._cave_throat_points(route) + 2, route.size() - 1)]
	game.player.global_position = at(post.x, post.z - 20.)
	director._watch_hive()
	director._watch_hive()
	check(director.guard_count == 2 and not director.ground_count(), "guard quota separate")
	var old := id(K.REAPER)
	if old:
		damage.hit(old, -1, 1e6, Vector3.INF, Vector3.UP, INF)
		director.elapsed += game.balance.guard_restore - .1
		director._watch_hive()
		check(not id(K.REAPER) and director.guard_count == 1, "guard cooldown")
		tick(80)
		director.elapsed += .2
		director._watch_hive()
		check(id(K.REAPER) != 0 and id(K.REAPER) != old and director.guard_count == 2, "guard returns with new generation")
	game.player.global_position = at(0, 22)
	if not spawn([K.SUPER_TANK], [at(0, 55)], true):
		return
	director.elapsed = director._next_super_tank
	game.daylight.set_clock(116., true)
	check(not director._try_super_tank() and not trial.pending, "night admission gate")
	game.daylight.set_clock(180., true)
	check(director._try_super_tank() and trial.pending == 1, "authored heavy route")
	director.elapsed = director._next_super_tank
	check(not director._try_super_tank() and trial.pending == 1, "giant quota")
	if id(K.SUPER_TANK):
		var start := pool.track(id(K.SUPER_TANK))[0]
		tick(240)
		check(start.distance_to(pool.track(id(K.SUPER_TANK))[0]) > 1., "heavy route moves")

func _reserve() -> void:
	if not spawn([K.SHOOTER, K.RAM], [at(0, 43), at(4, 43)]):
		return
	var old := id(K.SHOOTER)
	damage.hit(old, -1, 1e6, Vector3.INF, Vector3.UP, INF)
	tick(120)
	var starts := PackedVector3Array([at(0, 45)])
	var goals := PackedVector3Array([at(0, 25)])
	var data := PackedVector3Array([Vector3(0, 0, 1)])
	var lanes := PackedVector2Array([Vector2.ZERO])
	check(not pool.reinforce(starts, goals, data, lanes, 1., PackedInt32Array([K.RAM])), "reject excess kind")
	check(pool.reinforce(starts, goals, data, lanes, 1., PackedInt32Array([K.SHOOTER])), "reuse slot")
	var fresh := id(K.SHOOTER)
	pool.reindex()
	damage.hit(old, -1, 1e6, Vector3.INF, Vector3.UP, INF)
	check(fresh != old and (fresh & 0xffffffff) == (old & 0xffffffff) and pool.resolve(old) < 0
		and pool.health(fresh) == pool.recon(fresh).max_hp and not info(K.SHOOTER).quills_disabled, "stale hit ignored")

func _all() -> void:
	game.player.global_position = at(0, 38)
	var all := [K.GROUND, K.SHOOTER, K.RAM, K.TANK, K.CATAPULT, K.STORMCALLER, K.SUPER_TANK, K.REAPER, K.STARBREAKER]
	if not spawn(all, [at(-6, 48), at(0, 50), at(5, 65), at(-4, 60), at(11, 72), at(-5, 47), at(-14, 53), at(-1, 38), at(16, 44)]):
		return
	var original := []
	for surface in view._surfaces:
		original.append(surface.shader)
	game.assault.set_thermal(ShaderMaterial.new())
	view.render_parts(null)
	var heated := not original.is_empty()
	for surface in view._surfaces:
		if surface.shader == view.FAN:
			heated = heated and bool(surface.get_shader_parameter("thermal"))
		else:
			heated = heated and surface.shader in [view.HOT_JOINT, view.HOT_SHELL]
	check(heated, "thermal materials on all species")
	game.assault.set_thermal(null)
	var restored := true
	for i in original.size():
		var surface := view._surfaces[i]
		restored = restored and surface.shader == original[i]
		if surface.shader == view.FAN:
			restored = restored and not surface.get_shader_parameter("thermal")
	check(restored, "thermal off restores original materials")
	tick(100)
	check(ground.events.has("quill") and ground.events.has("dig") and ground.events.has("charging")
		and info(K.STORMCALLER).veil_radius > 0., "concurrent abilities")
	var kills: int = game.kills
	trial.orbital(at(0, 50), 70., game.player)
	trial.orbital(at(0, 50), 70., game.player)
	tick(100)
	check(game.kills == kills + 9 and not trial.pending and not pool.falling_count()
		and not game.assault.guard_count and not pool.role_jammed(), "orbital releases all roles once")
