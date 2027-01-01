extends SceneTree

var checks := 0
var failures := 0
var scene: Node
const K := AsterBug.Kind

func _initialize() -> void:
	_run.call_deferred()

func _check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	if not "--native-swarm" in OS.get_cmdline_user_args() or not "--automated" in OS.get_cmdline_user_args():
		quit(2)
		return
	var dir := ProjectSettings.globalize_path("res://.tools/tmp/swarm7/ui/match")
	DirAccess.make_dir_recursive_absolute(dir)
	AsterSettings.config_path = dir.path_join("test-%d.cfg" % OS.get_process_id())
	seed(71)
	for cycle in 2:
		scene = preload("res://scenes/outpost.tscn").instantiate()
		root.add_child(scene)
		current_scene = scene
		var a: AsterAssault = scene.assault
		var sim := a.native_match
		if sim == null or not sim.active:
			printerr("FAIL missing native match")
			quit(1)
			return
		var pool: AsterSwarmMarch = sim.pool
		var wave := a.horde
		a._rng.seed = 71
		a._special_rng.seed = 71
		a._flyer_rng.seed = 71
		sim._phase.seed = 71
		_check(pool.population()[0] == 0 and not sim.pending and a.enemies.is_empty(), "empty at setup")
		node_added.connect(sim._audit)
		wave.schedule(360., 71)
		scene.daylight._storm_left = 0.
		scene.daylight._storm_wait = 2000.
		var visited := {}
		var peak_gap := 0.
		var last_ground := 0.
		var previous := 0
		for step in (3000 if cycle else 480):
			await physics_frame
			if a.ground_count() > previous:
				visited[a._next_cave] = true
				peak_gap = maxf(peak_gap, a.elapsed - last_ground)
				last_ground = a.elapsed
				previous = a.ground_count()
		if cycle:
			_check(a.ground_count() > 180 and a.flyer_count > 40, "both streams continue beyond legacy population caps")
			_check(visited.size() == a._cave_routes.size() and visited.size() == 12, "all twelve cave exits feed the march")
			_check(peak_gap < .8 and a.elapsed - last_ground < .8, "no idle ground windows before contact")
		print("MATCH warm ", pool.composition(), " ", pool.flight_totals())
		_check(a.ground_count() > 0 and a.flyer_count > 0 and a.enemies.is_empty(), "ordinary cave and nest departures")
		a.regular_enabled = false
		scene.daylight._storm_duration = 30.
		scene.daylight._storm_left = 30.
		a.ground_flyers_in_storm()
		_check(not a.flyer_count and not a._spawn_wave(true), "storm interruption")
		for step in 60:
			await physics_frame
		scene.daylight._storm_left = 0.
		# Projectiles can run between the director's admission and the
		# priority-80 simulation. The old targets must still be hittable.
		var old: int = pool.role_handles(K.GROUND)[0]
		var at: Vector3 = pool.track(old)[0]
		var axis := Vector3.RIGHT * 1.25
		var hit := pool.trace(at - axis, at + axis)
		var pose := pool.part_transform(old, 0)
		var hp := pool.health(old)
		_check(a._spawn_wave(true) and a.flyer_count > 0, "flights resume")
		if not cycle:
			_check(not hit.is_empty() and pool.trace(at - axis, at + axis) == hit, "same-tick projectile after launch")
		var splash := pool.area_hits(at, Vector3.UP, 5., .25, 1000., true, AsterArt.SOLID)
		_check(not splash[0].is_empty() and pool.health(old) < hp, "same-tick explosion after launch")
		_check(pool.mine_contact(at, .5) and pool.part_transform(old, 0) == pose, "contacts preserve animation phase")
		var before: int = sim.step
		scene.set_paused(true)
		for frame in 5:
			await process_frame
		_check(before == sim.step, "pause")
		scene.set_paused(false)
		scene.player.damage(1e6, INF)
		scene.respawn_left = .05
		for frame in 6:
			await physics_frame
		_check(scene.player.alive and sim.step > before, "respawn")
		if not cycle:
			for k in [K.REAPER, K.STARBREAKER]:
				var route := AsterRedCanyon.route(5 if k == K.REAPER else 6)
				var post := mini(a._cave_throat_points(route) + 2, route.size() - 1)
				scene.player.global_position = route[post]
				a._watch_hive()
				_check(pool.role_handles(k).size() == 1, "hive guard")
			for i in 30:
				await physics_frame
		_check(not sim.actors and not sim.bodies and not sim.areas, "no actor nodes")
		_check(sim.departures == sim.pending + sim.casualties and sim.pending == pool.population()[0], "balanced roster")
		var background := Vector2i(a.ground_count(), a.flyer_count)
		AsterSettings.horde_size = 3000
		wave._freeze(a.elapsed)
		_check(wave.background == background and wave.guards_at_start == a.guard_count, "existing combatants retained separately")
		_check(wave.plan == Vector2i(2000,1000) and wave.issued == Vector2i.ZERO and wave._members.is_empty(), "new event excludes background")
		if cycle:
			await _stream_through_front(a)
		AsterSettings.horde_size = 1500
		node_added.disconnect(sim._audit)
		var world: World3D = scene.get_world_3d()
		failures += await preload("res://tests/match_teardown.gd").finish(self, scene)
		_check(not world.has_meta(&"swarm_battle") and not world.has_meta(&"swarm_routes"), "world unbound")
	print("ASTER MATCH checks=",checks," failures=",failures)
	quit(int(failures > 0))

# Keep the ordinary roster on the field. Move only the director's clock
# to cover the former lull, the full release and the return to open flow.
func _stream_through_front(a: AsterAssault) -> void:
	var sim := a.native_match
	var wave := a.horde
	var before: int = sim.departures
	for i in 12:
		await physics_frame
	_check(sim.departures == before, "regular_enabled=false stays quiet")
	AsterSettings.horde_size = 30
	a.regular_enabled = true
	wave._freeze(a.elapsed)
	a.elapsed = wave.contact - 132.
	for i in 120:
		await physics_frame
	_check(sim.departures - before - wave.issued.x - wave.issued.y >= 10, "regulars cover gaps before the front")
	a.elapsed = wave.contact + scene.balance.horde_duration + 1.
	for i in 360:
		await physics_frame
		if wave.finished:
			break
	_check(wave.finished and wave.plan == Vector2i(20, 10) and wave.issued == wave.plan, "ordinary stream does not block scheduled tickets")
	var last = wave._air.starts[-1]
	_check(wave.shaft_busy(wave._air.shafts[last.nest]), "regular flyers respect the last scheduled climb")
	before = sim.departures
	for i in 120:
		await physics_frame
	_check(sim.departures - before >= 9, "regular departures continue immediately after front")
	_check(wave.issued == wave.plan and wave.issued == wave.living + wave.losses, "background never consumes tickets")
	_check(sim.departures == sim.pending + sim.casualties and sim.pending == sim.pool.population()[0], "balanced stream and front")
