extends "res://scripts/swarm_runtime.gd"

const FRONTAGE := preload("res://scripts/swarm_frontage.gd")

const FIGHTER := preload("res://scripts/swarm_ripper.gd")
const SIZE := Vector2i(3440, 1440)
const WARM := 60
const WINDOW := 960
const KEY := 71
var trial_key := KEY
var gpu_sum := 0.
var gpu_samples := 0
var trial_size := 1500

class End extends Node:
	var trial: Node

	func _physics_process(_dt: float) -> void:
		trial.finish_step()

	func _process(_dt: float) -> void:
		trial.finish_frame()

var args := OS.get_cmdline_user_args()
var reserves := 0
var close_gallery := false
var breach_step := -1
var casualty_hp := 0.
var reserve_rng := RandomNumberGenerator.new()
var full_clock := 0
var physics_us := 0
var physics_times := PackedInt64Array()
var bench := "--battle-measure" in args
var headless := DisplayServer.get_name() == "headless"
var cpu := 0
var frame_cpu := 0
var began := 0
var contact_us := 0
var contact_frames := 0
var frames := 0
var frame_times := PackedInt64Array()
var previous_frame := 0
var focus_losses := 0
var samples := []
var sources := {}
var prior_config := AsterSettings.config_path
var order := AsterTargetOrder.new()
var recent: Array[AsterBug] = []

func _init() -> void:
	full_native = "--swarm-battle" in args
	trial_size = ground.air.trial_size(args)
	if "--key" in args and args.find("--key") + 1 < args.size():
		trial_key = int(args[args.find("--key") + 1])
	count = trial_size if "--battle-1500" in args else 1000
	maintained = full_native and count == trial_size and "--battle-measure" in args
	native = full_native or "--hybrid-battle" in args

func _ready() -> void:
	process_physics_priority = 80
	get_tree().physics_frame.connect(_begin_step)
	process_priority = 80
	_setup.call_deferred()

func _setup() -> void:
	if native == ("--hq14-battle" in args) or Engine.physics_ticks_per_second != 60:
		_fail("choose one battle at 60 Hz")
		return
	# Paired probes must not inherit view distance or camera shake from
	# the player's settings. Each probe owns a fresh directory.
	var trial_dir := OS.get_environment("ASTER_MARCH_DIR")
	if not trial_dir.is_empty():
		AsterSettings.config_path = trial_dir.path_join("swarm_trial.cfg")
	AsterSettings.load_from_disk()
	if trial_dir.is_empty():
		AsterSettings.config_path = "user://swarm_trial.cfg"
	AsterSettings.graphics_quality = AsterGraphics.Quality.LOW if OS.get_processor_name().contains("Apple M1") or "--battle-low" in args else AsterGraphics.Quality.HIGH
	AsterSettings.graphics_overrides.clear()
	var root := get_window()
	if not headless:
		await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, SIZE)
		root.content_scale_size = SIZE
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
		root.focus_exited.connect(func():
			if measured:
				focus_losses += 1)
	Engine.max_fps = 0
	seed(trial_key)
	AsterEffects.prepare_fire()
	game = load("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	if "--air-500" in args or "--air-all" in args or "--air-steady" in args or "--air-mixed" in args or "--air-storm" in args or "--air-breach" in args:
		game.balance.initial_turrets = PackedInt32Array([13,4,7,4])
	add_child(game)
	if not ground.configure(args, game.balance, trial_key):
		_fail("ground roster")
		return
	mixed = not ground.kinds.is_empty()
	if mixed:
		if native and not full_native:
			_fail("ground roster requires HQ-14 or native")
			return
		count = ground.kinds.size()
		maintained = full_native and bench and count == trial_size and "--ground-natural" not in args and not ground.breach
		if ground.air.active:
			maintained = full_native and bench and ground.air.steady
	if root.close_requested.is_connected(game._close_match):
		root.close_requested.disconnect(game._close_match)
		root.close_requested.connect(_shutdown, CONNECT_ONE_SHOT)
	space = game.get_world_3d()
	game.daylight._storm_wait = 8. if ground.air.weather else 1000.
	game.daylight._clear_duration = 1000.
	if ground.storm:
		game.daylight._storm_duration = 400.
		game.daylight._storm_left = 394.
		game.daylight.storm_strength = 1.
	game.daylight.set_clock(180. if ground.storm or ground.capacities[AsterBug.Kind.SUPER_TANK] else 116., mixed)
	game.environment_audio._rng.seed = trial_key
	game.dust._rng.seed = trial_key + 5
	game.bug_movement_audio._rng.seed = trial_key + 6
	game.machine_audio._rng.seed = trial_key + 7
	game.player.global_position = Vector3(0, 9.64, 13.18)
	game.player.rotation.y = PI
	game.player.eye.rotation.x = -.26
	if not bench and "--battle-close" in args:
		close_gallery = mixed and not ground.storm and not ground.posts and not ground.arrival
		var distance := (89. if count > 1 and not ground.air.active else 94.) if close_gallery else 27.
		game.player.global_position = Vector3(0, AsterTerrain.surface_height(0, distance) + .04, distance)
		game.player.eye.rotation.x = .27 if ground.air.active else -.15
	if ground.posts:
		var mouth := AsterRedCanyon.route(5)
		var post := mouth[mini(game.assault._cave_throat_points(mouth) + 2, mouth.size() - 1)]
		var z := post.z - 22.
		game.player.global_position = Vector3(post.x, AsterTerrain.surface_height(post.x, z) + .04, z)
	game.hud._fps.visible = true
	assault = game.assault
	assault.regular_enabled = false
	assault._cave_cursor = AsterRedCanyon.ground_size()
	assault.horde.schedule(INF, trial_key)
	assault.horde.active = true
	assault.horde.ground_cap = count
	if ground.air.active:
		for k in ground.air.FLYING:
			assault.horde.flyer_cap += ground.capacities[k]
		assault.horde.ground_cap -= assault.horde.flyer_cap
	if ground.arrival:
		assault.elapsed = assault._next_super_tank
	assault.process_physics_priority = 81
	for i in game.turrets.size():
		game.turrets[i].fault.rng.seed = trial_key + 100 + i
	if bench:
		var camera := Camera3D.new()
		add_child(camera)
		camera.position = Vector3(0, 9.617962 + AsterPlayer.STAND_EYE, 13.18)
		camera.rotation = Vector3(-.26, PI, 0)
		camera.far = game.player.eye.far
		if "--battle-operator-eye" in args:
			camera.cull_mask = game.player.eye.cull_mask
		camera.make_current()
		game.set_process_unhandled_input(false)
		for action in InputMap.get_actions():
			if not action.begins_with("ui_"):
				InputMap.action_erase_events(action)
	# Prepared perimeter. Use the actual mine meshes, trigger and fragments.
	game.support.tick(0.)
	for i in game.support.sites.size():
		if absf(game.support.sites[i].origin.x) > 14.:
			continue
		game.support.pending[i] = 1
		var charge: MeshInstance3D = game.support.pickup(i, 1)
		if not game.support.install(i, 1, charge):
			_fail("mine installation")
			return
	if full_native:
		get_tree().node_added.connect(_audit)
	if not _populate():
		_fail("could not create all fighters")
		return
	seed(trial_key)
	var end := End.new()
	end.trial = self
	end.process_priority = 82
	end.process_physics_priority = 82
	add_child(end)
	if not headless:
		if bench:
			RenderingServer.frame_post_draw.connect(_drawn)
		elif "--battle-shot" in args:
			_preview()
	active = true
	print("BATTLE READY ", native, " pool=", pending, " detailed=", assault.enemies.size())

func _preview() -> void:
	if "--trial-near" in args:
		var close_view := Camera3D.new()
		add_child(close_view)
		close_view.position = Vector3(0, AsterTerrain.surface_height(0, 27.) + 1.45, 27.)
		close_view.rotation = Vector3(-.12, PI, 0)
		close_view.make_current()
	elif "--trial-above" in args or "--trial-far" in args:
		var camera := Camera3D.new()
		add_child(camera)
		camera.position = Vector3(0, 115, 91) if "--trial-above" in args else Vector3(5, 28, -50)
		camera.look_at(Vector3(0, 0, 95), Vector3.FORWARD if "--trial-above" in args else Vector3.UP)
		camera.make_current()
	for i in (12 if ground.air.active else 75):
		await get_tree().physics_frame
	await RenderingServer.frame_post_draw
	var path := OS.get_environment("ASTER_MARCH_DIR")
	if path != "":
		get_window().get_texture().get_image().save_png(path.path_join("battle.png"))
	_shutdown.call_deferred()

func _populate() -> bool:
	var starts := PackedVector3Array()
	var rates := PackedFloat32Array()
	reserve_rng.seed = trial_key + 1
	var rng := RandomNumberGenerator.new()
	rng.seed = trial_key
	# Keep the separate breach fixture packed at the broken gates.
	var wide := (ground.storm or ground.air.heavy or not mixed) and not ground.breach and not ground.air.landing and not ground.posts and not ground.arrival
	for i in count:
		var col := i % 5 + (i / 40 % 5) * 5
		var row := i / FRONTAGE.FILES if wide else i / 5 % 8 + i / 200 * 8
		var jitter := rng.randf_range(-1., 1.) if wide else rng.randf_range(-.16, .16)
		var z := 32. + row * 1.66 + (rng.randf_range(-.38, .38) if wide else rng.randf_range(-.16, .16))
		var x := FRONTAGE.lane(i, z, jitter) if wide else (col - 12) * 1.75 + jitter
		if mixed and not ground.air.active and (not ground.storm or i >= trial_size):
			x = float(i - trial_size - 1) * 5. if ground.storm else (float(i) - (count - 1) * .5) * 3.4
			z = 26. if ground.storm else (101. if close_gallery else 33.)
		elif ground.breach or ground.air.landing:
			z = 20.5 + row * 1.32 + rng.randf_range(-.1, .1)
		starts.append(Vector3(x, AsterTerrain.surface_height(x, z) + .025, z))
		goals.append(Vector3(FRONTAGE.approach(x, z, AsterTerrain.FLANK_PASS_Z) if wide else x, 0, AsterTerrain.FLANK_PASS_Z))
		phases.append(fmod((i % 37) * .27, 1.))
		offsets.append(Vector2(rng.randf_range(-.90, .90), rng.randf_range(-.06, .16)))
		rates.append(rng.randf_range(AsterBalance.MARCH_SLOW, AsterBalance.MARCH_FAST))
	if ground.air.active:
		ground.air.place(game, ground.kinds, starts, close_gallery, trial_key)
		for i in ground.air.approach_lanes.size():
			if ground.kinds[i] in ground.air.FLYING:
				goals[i].x = ground.air.approach_lanes[i]
	if not native:
		if ground.posts or ground.arrival:
			return true
		for i in count:
			if not _spawn(i, starts[i], rates[i]):
				return false
		if ground.air.active:
			ground.air.classic(assault.enemies)
		return true
	if not install_native(starts, rates):
		return false
	if mixed:
		for id in pool.role_handles(AsterBug.Kind.TANK):
			if not pool.role_entry(id, PackedVector3Array([goals[pool.resolve(id)]]), 0):
				return false
	return true

func install_native(starts: PackedVector3Array, rates: PackedFloat32Array) -> bool:
	if full_native:
		return super(starts, rates)
	if not _bind_pool(starts, rates):
		return false
	view.setup(game, count, true)
	var front := _front()
	for i in count:
		if starts[i].z <= front or starts[i].distance_to(game.player.global_position) <= 21.:
			_open(i)
	view.update_instances(pool.instances())
	return pending + assault.enemies.size() == count

func _replenish() -> void:
	var starts := PackedVector3Array()
	var destinations := PackedVector3Array()
	var attributes := PackedVector3Array()
	var lanes := PackedVector2Array()
	for i in count - pending:
		var row := reserves / FRONTAGE.FILES
		var jitter := reserve_rng.randf_range(-1., 1.)
		var z := 32. + (maxi(64, ceili(count / 200.) * 8 + 4) + row) * 1.66 + reserve_rng.randf_range(-.38, .38)
		var y := 0.
		var flying := ground.air.active and ground.replacements[i] in ground.air.FLYING
		var x := FRONTAGE.lane(reserves, z, jitter, flying)
		if flying:
			var k := ground.replacements[i]
			y = maxf(ground.stats[k].altitude, AsterTerrain.surface_height(x,z) + 2.)
			assault.flyer_count += 1
		starts.append(Vector3(x, y, z))
		var approach := AsterAssault.MEETING_Z if flying else AsterTerrain.FLANK_PASS_Z
		destinations.append(Vector3(FRONTAGE.approach(x, z, approach), 0, AsterTerrain.FLANK_PASS_Z))
		attributes.append(Vector3(fmod((reserves % 37) * .27, 1.), reserves % 37,
			reserve_rng.randf_range(AsterBalance.MARCH_SLOW, AsterBalance.MARCH_FAST)))
		lanes.append(Vector2(reserve_rng.randf_range(-.90, .90), reserve_rng.randf_range(-.06, .16)))
		reserves += 1
	if not pool.reinforce(starts, destinations, attributes, lanes, AsterRedCanyon.CAVE_THROAT_DEPTH, ground.replacements):
		_fail("reinforcement failed")
		return
	pending += starts.size()
	ground.replacements.clear()

func admit(k: int, path: PackedVector3Array, confined: int) -> bool:
	if not mixed or not ground.capacities[k] or not pool.role_handles(k).is_empty() or path.size() < 2:
		return false
	if not pool.along(path[0], path[0], sqrt(4.4), false).is_empty():
		return false
	if not pool.reinforce(PackedVector3Array([path[0]]), PackedVector3Array([path[1]]),
			PackedVector3Array([Vector3(0, 0, 1)]), PackedVector2Array([Vector2.ZERO]),
			AsterRedCanyon.CAVE_THROAT_DEPTH, PackedInt32Array([k])):
		return false
	var id := pool.role_handles(k)[0]
	if not pool.role_entry(id, path.slice(1), confined):
		_fail("invalid entry")
		return false
	pool.reindex()
	if k in ground.GUARDS:
		assault.guard_count += 1
	ground.admitted()
	pending += 1
	dirty = true
	view.show()
	return true

func _begin_step() -> void:
	full_clock = Time.get_ticks_usec()

func _record_loss(id: int) -> void:
	_death(null, id)

func splash(point: Vector3, normal: Vector3, amount: float, radius: float, penetration: float, source: Node3D, blast := false, fragments := false, direct := 0) -> void:
	if full_native:
		super(point,normal,amount,radius,penetration,source,blast,fragments,direct)
	else:
		nearby(point, radius)

func _front() -> float:
	var line := AsterTerrain.FLANK_PASS_Z + 1.
	for gun: AsterTurret in game.turrets:
		if gun.hp > 0. and gun.tuning.type == AsterTurretTuning.Type.BULBA:
			line = maxf(line, gun.global_position.z + gun.detection_range() + 3.)
	return line

# Direct turrets use equal priority for every ripper. Only promote the
# closest clear candidate if it beats the best already detailed target.
func direct_target(gun: AsterTurret, pivot: Vector3, reach: float, chosen: AsterBug, scan) -> AsterBug:
	if not pending:
		return chosen
	var before := Time.get_ticks_usec()
	var limit := chosen.hit_point().distance_squared_to(pivot) if chosen else pow(gun.detection_range() if reach < 0 else reach, 2.)
	var ids := pool.along(pivot, pivot, sqrt(limit) + 1., false)
	var points := PackedVector3Array()
	var speeds := PackedVector3Array()
	var masks := PackedByteArray()
	var ranks := PackedFloat32Array()
	for id in ids:
		var pair := pool.aim(id)
		points.append(pair[0])
		speeds.append(pair[1])
		masks.append(1)
		ranks.append(0.)
	var side := 1. if gun.shots_fired % 2 == 0 else -1.
	var world := gun.get_world_3d()
	for i in order.rank_direct(points, masks, ranks, 1, pivot, limit):
		for barrel in [side, -side]:
			var muzzle := gun._muzzle(barrel)
			var direction := pivot.direction_to(gun._intercept(pivot, points[i], speeds[i], muzzle.z))
			var aim := Basis(Vector3.UP, atan2(-direction.x, -direction.z)) * Basis(Vector3.RIGHT, asin(direction.y))
			var tip := pivot + aim * muzzle
			if gun._clear_shot_path(world, pivot, tip, gun._intercept(tip, points[i], speeds[i], 0.)):
				var target := _open(ids[i])
				if scan:
					scan.prepared = false
				query_cost += Time.get_ticks_usec() - before
				return target
			if gun.tuning.type == AsterTurretTuning.Type.STINGER:
				break
	query_cost += Time.get_ticks_usec() - before
	return chosen

func audible(ear: Vector3, radius: float, count: int) -> void:
	if not pending:
		return
	var before := Time.get_ticks_usec()
	var close := PackedFloat32Array()
	for bug in assault.enemies:
		if AsterBugMovementAudio._can_step(bug) and AsterArt.horizontal(bug.get_real_velocity()).length_squared() > .18 * .18:
			close.append(ear.distance_squared_to(bug.global_position))
	if close.size() >= count:
		close.sort()
		radius = minf(radius, sqrt(close[count - 1]))
	var candidates := pool.along(ear, ear, radius, false)
	var nearest: Array[Vector2] = []
	for i in candidates:
		var distance := ear.distance_squared_to(pool.aim(i)[0] - Vector3.UP * .64)
		nearest.append(Vector2(distance, i))
	nearest.sort()
	for j in mini(nearest.size(), count):
		_open(int(nearest[j].y))
	query_cost += Time.get_ticks_usec() - before

func fighter() -> AsterBug:
	var bug := FIGHTER.new()
	bug.pool = pool
	return bug

func _spawn(i: int, point: Vector3, rate: float) -> AsterBug:
	var k := ground.kinds[i] if mixed else AsterBug.Kind.GROUND
	var bug := assault.spawn_enemy(point, k, offsets[i])
	if not bug:
		return null
	if k not in ground.GUARDS and k not in ground.air.FLYING:
		bug.set_entry_path(PackedVector3Array([goals[i]]))
	bug.march_scale = rate
	bug._phase = float(i % 37)
	bug._stride_phase = phases[i]
	bug._sight_left = fmod(bug._phase, 7.) * .018
	bug.process_priority = 81
	bug.process_physics_priority = 81
	bug.died.connect(_death.bind(i))
	return bug

func _death(_bug: AsterBug, id: int) -> void:
	if sources.has(id):
		_fail("duplicate kill")
	sources[id] = true
	if _bug != null:
		casualty_hp += _bug.max_hp

func _open(i: int) -> AsterBug:
	if full_native:
		_fail("native fighter transfer")
		return null
	var data := pool.transfer(i)
	if data.is_empty():
		return null
	var bug := _spawn(i, data[0], data[3].y) as FIGHTER
	if not bug:
		_fail("lost fighter %d" % i)
		return null
	pending -= 1
	dirty = true
	bug.slot = i
	recent.append(bug)
	if step > 0:
		bug.global_position = data[0]
		bug._sand_normal = data[1]
		bug._ground_tilt = Vector2(data[2].x, data[2].z)
		bug.rotation.y = data[2].y
		bug._march_exit_z = data[3].z
		bug._run_cycle = floori(data[3].x) % 10
		bug._stride_phase = fmod(data[3].x, 1.)
		bug._stride_weight = 1.
		bug._phase += step * 15.2 / 60.
		bug._attack = maxf(0., .25 - step / 60.)
		bug.velocity = data[4]
		bug._pose_clip = bug._run_clip
		bug._pose_time = fposmod((data[3].x - .27) * .34, bug._run_clip.length)
		bug._apply_support()
		bug._write_support()
	return bug

func detail_all() -> void:
	for i in count:
		if pending == 0:
			break
		_open(i)

func _orbital_loss(id: int, slot: int, source: Node3D, at: Vector3) -> void:
	if full_native:
		super(id, slot, source, at)
	else:
		pending -= 1
		_death(null, slot)
		assault.bug_defeated.emit(at, AsterBug.Kind.GROUND, source)

func nearby(point: Vector3, radius: float) -> void:
	if pending == 0:
		return
	var before := Time.get_ticks_usec()
	for i in pool.along(point, point, radius + .01, true):
		_open(i)
	query_cost += Time.get_ticks_usec() - before

func trace(from: Vector3, to: Vector3) -> Dictionary:
	if full_native:
		return super(from, to)
	if pending == 0 and recent.is_empty():
		return {}
	var before := Time.get_ticks_usec()
	var result := {}
	if pending > 0:
		for i in pool.along(from, to, 4., false):
			_open(i)
	for bug in recent:
		if is_instance_valid(bug) and bug.hp > 0. and bug.global_position.distance_squared_to(to) < pow(from.distance_to(to) + 4., 2.):
			var hit := bug.direct_contact(from, to)
			if not hit.is_empty():
				result = hit
				to = hit.position
	query_cost += Time.get_ticks_usec() - before
	return result

func _physics_process(delta: float) -> void:
	if not active:
		return
	clock = Time.get_ticks_usec()
	recent.clear()
	if ground.arrival and step % 60 == 0:
		assault._try_super_tank()
	if step == 90 and count == 1000 and not mixed:
		game.orbital.start(Vector2(0, game.balance.orbital_radius + 67.))
	if (pending > 0 or pool.falling_count() > 0) and not game.lost:
		dirty = true
		if full_native:
			_advance(delta)
			return
		var observer: Vector3 = game.player.global_position if game.player.alive else Vector3(0, 10000, 0)
		for i in pool.approach(delta, observer, _front()):
			if i < 0:
				_fail("invalid approach")
				return
			_open(i)

func finish_step() -> void:
	if not active:
		return
	if full_native and (actors or areas or bodies or not assault.enemies.is_empty()
			or pending != pool.population()[0] or pending + sources.size() + ground.reserve_slots != count + reserves + ground.post_returns
			or maintained and pending != count or game.kills + ground.air.casualties != sources.size()):
		_fail("native lifecycle invariant")
		return
	if measured:
		var elapsed := Time.get_ticks_usec() - full_clock
		physics_us += elapsed
		physics_times.append(elapsed)
		cpu += Time.get_ticks_usec() - clock + query_cost
		role_us[5] += query_cost
	query_cost = 0
	step += 1
	if mixed and breach_step < 0 and game.outer_gate.hp <= 0.:
		breach_step = step
	if bench and (step - WARM) % 240 == 0:
		var shots := 0
		for gun: AsterTurret in game.turrets:
			shots += gun.shots_fired
		var wounded := 0
		var inside := 0
		for enemy in assault.enemies:
			wounded += int(enemy.hp < enemy.max_hp)
			inside += int(enemy.state == &"inside")
		if full_native:
			var totals := pool.population()
			wounded = totals[1]
			inside = totals[2]
		var sample := {"bodies":bodies, "areas":areas, "actors":actors, "gun_hits":native_hits, "gun_kills":native_kills, "orbital_falls":orbital_falls, "wounded":wounded, "inside":inside, "step":step - WARM, "pool":pending, "detailed":assault.enemies.size(),
			"killed":sources.size(), "awards":game.kills, "shots":shots, "wall":game.outer_gate.hp, "mines":game.support.detonated}
		if mixed and full_native:
			sample["composition"] = pool.composition()
			sample["view"] = pool.view_metrics()
			sample["events"] = ground.events.duplicate()
			sample["storm"] = game.daylight.storm_strength
			sample["breach_step"] = breach_step
			if ground.air.active:
				sample["flight"] = pool.flight_totals()
				sample["unawarded"] = ground.air.casualties
				sample["flyers"] = assault.flyer_count
				sample["core"] = game.core.hp
				sample["loss"] = game.loss_reason if game.lost else ""
				sample["falling"] = pool.falling_count()
				sample["storm_active"] = game.daylight.storm_active()
		_pressure(sample)
		samples.append(sample)
		print("BATTLE SAMPLE ", JSON.stringify(sample))
		if pending + assault.enemies.size() + sources.size() != count + reserves:
			_fail("population mismatch")
	if bench and step == WARM and mixed and full_native:
		pool.role_profile(true)
	if bench and not headless and (step == WARM or step == WARM + WINDOW):
		# A skipped draw must not advance the match while the renderer
		# is finishing the boundary frame. Pause only the automated clock.
		get_tree().paused = true
	if bench and headless and (step == WARM or step == WARM + WINDOW):
		_drawn()

func _pressure(sample: Dictionary) -> void:
	var positions := PackedVector3Array()
	var lost := 0.
	if native:
		var data := pool.contacts()
		var centers: PackedVector3Array = data[1]
		var hp: PackedFloat32Array = data[2]
		for i in centers.size():
			positions.append(centers[i] - Vector3.UP * (ground.stats[data[3][i]].aim_y if mixed else .64))
			if full_native:
				lost += data[4][i] - hp[i]
	for bug in assault.enemies:
		positions.append(bug.global_position)
		lost += bug.max_hp - bug.hp
		if not full_native:
			sample.actors += 1
			sample.bodies += int(bug.is_inside_tree())
			sample.areas += int(bug._direct_area.is_inside_tree())
	var bins := {}
	var depth := 0.
	var contact := 0
	for p in positions:
		depth += p.z
		contact += int(p.z <= AsterTerrain.FLANK_PASS_Z + .5)
		var key := Vector2i(floori(p.x / 8.), floori(p.z / 8.))
		bins[key] = bins.get(key, 0) + 1
	var damage_done := 0.
	for wall: AsterStructure in game.walls:
		damage_done += wall.max_hp - wall.hp
	sample["mean_z"] = depth / maxi(1, positions.size())
	sample["peak_8m"] = bins.values().max() if not bins.is_empty() else 0
	sample["at_line"] = contact
	sample["wall_loss"] = damage_done
	sample["hp_loss"] = lost + ((ground.lost_hp if full_native else casualty_hp) if mixed else sources.size() * game.balance.ground_hp)
	sample["reserves"] = reserves
	if not headless:
		var viewport := get_viewport()
		sample["visible_draws"] = viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		sample["visible_primitives"] = viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		sample["shadow_draws"] = viewport.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		sample["shadow_primitives"] = viewport.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	sample["static_bytes"] = OS.get_static_memory_usage()
	sample["physics_monitor_ms"] = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.
	sample["triangles"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	sample["draws"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)

func _process(_dt: float) -> void:
	if not active:
		return
	if bench and not headless:
		Engine.max_physics_steps_per_frame = clampi((WARM + WINDOW if measured else WARM) - step, 1, 8)
	_render()

func finish_frame() -> void:
	if active and measured:
		frame_cpu += Time.get_ticks_usec() - frame_clock

func _drawn() -> void:
	if not active or step < WARM:
		return
	if bench and not headless:
		get_tree().paused = false
	if not measured:
		if "--battle-trace" in args and OS.has_environment("ASTER_MARCH_DIR"):
			var marker := FileAccess.open(OS.get_environment("ASTER_MARCH_DIR").path_join("begin"), FileAccess.WRITE)
			if marker:
				marker.close()
		began = Time.get_ticks_usec()
		previous_frame = began
		measured = true
		Engine.max_physics_steps_per_frame = 8
		return
	var now := Time.get_ticks_usec()
	# Last quarter of the same window, when the crowd reaches the wall.
	if step > WARM + WINDOW * 3 / 4:
		contact_us += now - previous_frame
		contact_frames += 1
	if not headless:
		var gpu := RenderingServer.viewport_get_measured_render_time_gpu(get_window().get_viewport_rid())
		if gpu > 0.:
			gpu_sum += gpu
			gpu_samples += 1
	frame_times.append(now - previous_frame)
	previous_frame = now
	frames += 1
	if step < WARM + WINDOW:
		return
	if step != WARM + WINDOW or full_native and (native_hits == 0 or native_kills == 0):
		_fail("incomplete combat window at %d, hits %d, kills %d" % [step, native_hits, native_kills])
		return
	var elapsed := (now - began) * .000001
	frame_times.sort()
	physics_times.sort()
	var worst := ceili(frames * .01)
	var duration := 0
	for i in worst:
		duration += frame_times[-1 - i]
	active = false
	print("BATTLE RESULT ", JSON.stringify({"native":native, "full_native":full_native, "count":count,
		"key":trial_key, "gpu_ms":gpu_sum / gpu_samples if gpu_samples else null, "cap":Engine.max_fps,
		"driver":RenderingServer.get_current_rendering_driver_name(), "renderer":RenderingServer.get_current_rendering_method(),
		"roster":ground.capacities, "maintained":maintained, "role_us":role_us, "view_us":frame_cpu,
		"native_us":pool.role_costs() if mixed and full_native else {},
		"physics_ms":physics_us * .001 / WINDOW, "physics_p99":physics_times[ceili(.99 * physics_times.size()) - 1] * .001,
		"max_ms":frame_times[-1] * .001, "contact_fps":1e6 * contact_frames / maxi(1, contact_us),
		"p95":frame_times[ceili(.95 * frames) - 1] * .001, "p99":frame_times[ceili(.99 * frames) - 1] * .001, "cpu":OS.get_processor_name(), "release":OS.has_feature("release"),
		"display":game.daylight.render_sample.last if game.daylight.render_sample else {}, "lost_focus":focus_losses,
		"steps":step - WARM, "seconds":elapsed, "fps":frames / elapsed if not headless else null, "frames":frames,
		"low_fps":1e6 * worst / duration if not headless else null, "vsync":DisplayServer.window_get_vsync_mode() if not headless else -1,
		"cpu_ms":(cpu + frame_cpu) * .001 / WINDOW, "tick_ms":cpu * .001 / WINDOW, "samples":samples}))
	_shutdown.call_deferred()

func _shutdown() -> void:
	active = false
	if not is_instance_valid(game) or game.is_queued_for_deletion():
		return
	var tree := get_tree()
	var voices := PackedInt64Array()
	for kind in ["AudioStreamPlayer", "AudioStreamPlayer3D"]:
		for voice in game.find_children("*", kind, true, false):
			if voice.has_stream_playback():
				voices.append(voice.get_stream_playback().get_instance_id())
				voice.stop()
	if mixed and full_native:
		ground.roles.close()
	game._stop_audio()
	game.queue_free()
	# The dummy mixer uses real time even under --fixed-fps. At high
	# polyphony it can still own retired playbacks from an earlier shot,
	# which are no longer reachable through the player's latest ID.
	var drained := Time.get_ticks_msec() + 180
	for i in 30:
		await tree.process_frame
	while Time.get_ticks_msec() < drained:
		OS.delay_msec(4)
		await tree.process_frame
	var deadline := Time.get_ticks_msec() + 1000
	for playback in voices:
		while is_instance_id_valid(playback):
			if Time.get_ticks_msec() >= deadline:
				_fail("audio playback still active on exit")
				return
			await tree.process_frame
	tree.quit()

func _exit_tree() -> void:
	AsterSettings.config_path = prior_config
	super()

func _fail(reason: String) -> void:
	active = false
	printerr("BATTLE FAILED ", reason)
	get_tree().quit(1)
