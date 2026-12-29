extends Node

const FIGHTER := preload("res://scripts/swarm_ripper.gd")
const VIEW := preload("res://scripts/swarm_march_view.gd")
const SIZE := Vector2i(3440, 1440)
const WARM := 60
const WINDOW := 960
const KEY := 71

class End extends Node:
	var trial: Node

	func _physics_process(_dt: float) -> void:
		trial.finish_step()

	func _process(_dt: float) -> void:
		trial.finish_frame()

var args := OS.get_cmdline_user_args()
var full_native := "--swarm-battle" in args
var count := 1500 if "--battle-1500" in args else 1000
var maintained := full_native and count == 1500 and "--battle-measure" in args
var reserves := 0
var ground := preload("res://scripts/swarm_ground.gd").new()
var mixed := false
var close_gallery := false
var role_us := PackedInt64Array([0, 0, 0, 0, 0, 0])
var breach_step := -1
var casualty_hp := 0.
var reserve_rng := RandomNumberGenerator.new()
var native := full_native or "--hybrid-battle" in args
var routes := preload("res://scripts/swarm_routes.gd").new()
var damage := preload("res://scripts/swarm_damage.gd").new()
var bodies := 0
var areas := 0
var actors := 0
var native_kills := 0
var native_hits := 0
var full_clock := 0
var physics_us := 0
var physics_times := PackedInt64Array()
var bench := "--battle-measure" in args
var headless := DisplayServer.get_name() == "headless"
var game: Node
var assault: AsterAssault
var pool := AsterSwarmMarch.new()
var view: VIEW
var offsets := PackedVector2Array()
var goals := PackedVector3Array()
var phases := PackedFloat32Array()
var active := false
var pending := 0
var clock := 0
var frame_clock := 0
var cpu := 0
var frame_cpu := 0
var query_cost := 0
var measured := false
var step := 0
var began := 0
var contact_us := 0
var contact_frames := 0
var frames := 0
var frame_times := PackedInt64Array()
var previous_frame := 0
var focus_losses := 0
var samples := []
var sources := {}
var orbital_falls := 0
var prior_config := AsterSettings.config_path
var space: World3D
var dirty := false
var order := AsterTargetOrder.new()
var recent: Array[AsterBug] = []

func _ready() -> void:
	process_physics_priority = 80
	get_tree().physics_frame.connect(_begin_step)
	process_priority = 80
	_setup.call_deferred()

func _setup() -> void:
	if native == ("--hq14-battle" in args) or Engine.physics_ticks_per_second != 60:
		_fail("choose one battle at 60 Hz")
		return
	AsterSettings.load_from_disk()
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
		root.focus_exited.connect(func():
			if measured:
				focus_losses += 1)
	Engine.max_fps = 0
	seed(KEY)
	AsterEffects.prepare_fire()
	game = load("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	add_child(game)
	if not ground.configure(args, game.balance, KEY):
		_fail("ground roster")
		return
	mixed = not ground.kinds.is_empty()
	if mixed:
		if native and not full_native:
			_fail("ground roster requires HQ-14 or native")
			return
		count = ground.kinds.size()
		maintained = full_native and bench and count == 1500 and "--ground-natural" not in args and not ground.breach
	if root.close_requested.is_connected(game._close_match):
		root.close_requested.disconnect(game._close_match)
		root.close_requested.connect(_shutdown, CONNECT_ONE_SHOT)
	space = game.get_world_3d()
	game.daylight._storm_wait = 1000.
	game.daylight._clear_duration = 1000.
	if ground.storm:
		game.daylight._storm_duration = 400.
		game.daylight._storm_left = 394.
		game.daylight.storm_strength = 1.
	game.daylight.set_clock(180. if ground.storm or ground.capacities[AsterBug.Kind.SUPER_TANK] else 116., mixed)
	game.environment_audio._rng.seed = KEY
	game.dust._rng.seed = KEY + 5
	game.bug_movement_audio._rng.seed = KEY + 6
	game.machine_audio._rng.seed = KEY + 7
	game.player.global_position = Vector3(0, 9.64, 13.18)
	game.player.rotation.y = PI
	game.player.eye.rotation.x = -.26
	if not bench and "--battle-close" in args:
		close_gallery = mixed and not ground.storm and not ground.posts and not ground.arrival
		var distance := (89. if count > 1 else 94.) if close_gallery else 27.
		game.player.global_position = Vector3(0, AsterTerrain.surface_height(0, distance) + .04, distance)
		game.player.eye.rotation.x = -.15
	if ground.posts:
		var mouth := AsterRedCanyon.route(5)
		var post := mouth[mini(game.assault._cave_throat_points(mouth) + 2, mouth.size() - 1)]
		var z := post.z - 22.
		game.player.global_position = Vector3(post.x, AsterTerrain.surface_height(post.x, z) + .04, z)
	game.hud._fps.visible = true
	assault = game.assault
	assault.regular_enabled = false
	assault._cave_cursor = AsterRedCanyon.ground_size()
	assault.horde.schedule(INF, KEY)
	assault.horde.active = true
	assault.horde.ground_cap = count
	if ground.arrival:
		assault.elapsed = assault._next_super_tank
	assault.process_physics_priority = 81
	for i in game.turrets.size():
		game.turrets[i].fault.rng.seed = KEY + 100 + i
	if bench:
		var camera := Camera3D.new()
		add_child(camera)
		camera.position = Vector3(0, 9.617962 + AsterPlayer.STAND_EYE, 13.18)
		camera.rotation = Vector3(-.26, PI, 0)
		camera.far = game.player.eye.far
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
	seed(KEY)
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
	for i in 75:
		await get_tree().physics_frame
	await RenderingServer.frame_post_draw
	var path := OS.get_environment("ASTER_MARCH_DIR")
	if path != "":
		get_window().get_texture().get_image().save_png(path.path_join("battle.png"))
	_shutdown.call_deferred()

func _populate() -> bool:
	var starts := PackedVector3Array()
	var rates := PackedFloat32Array()
	reserve_rng.seed = KEY + 1
	var rng := RandomNumberGenerator.new()
	rng.seed = KEY
	for i in count:
		var col := i % 5 + (i / 40 % 5) * 5
		var row := i / 5 % 8 + i / 200 * 8
		var x := (col - 12) * 1.75 + rng.randf_range(-.16, .16)
		var z := 32. + row * 1.66 + rng.randf_range(-.16, .16)
		if mixed and (not ground.storm or i >= 1500):
			x = float(i - 1501) * 5. if ground.storm else (float(i) - (count - 1) * .5) * 3.4
			z = 26. if ground.storm else (101. if close_gallery else 33.)
		elif ground.breach:
			z = 20.5 + row * 1.32 + rng.randf_range(-.1, .1)
		starts.append(Vector3(x, AsterTerrain.surface_height(x, z) + .025, z))
		goals.append(Vector3(x, 0, AsterTerrain.FLANK_PASS_Z))
		phases.append(fmod((i % 37) * .27, 1.))
		offsets.append(Vector2(rng.randf_range(-.90, .90), rng.randf_range(-.06, .16)))
		rates.append(rng.randf_range(AsterBalance.MARCH_SLOW, AsterBalance.MARCH_FAST))
	if not native:
		if ground.posts or ground.arrival:
			return true
		for i in count:
			if not _spawn(i, starts[i], rates[i]):
				return false
		return true
	if not install_native(starts, rates):
		return false
	if mixed:
		for id in pool.role_handles(AsterBug.Kind.TANK):
			if not pool.role_entry(id, PackedVector3Array([goals[pool.resolve(id)]]), 0):
				return false
	return true

func install_native(starts: PackedVector3Array, rates: PackedFloat32Array) -> bool:
	var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
	var spacing := Vector3(AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
	if not pool.setup(sand.faces, starts, goals, phases, game.balance.ground_speed, spacing):
		return false
	if not pool.battle(space, sand._clearance, rates, AsterRedCanyon.CAVE_THROAT_DEPTH, AsterBalance.MARCH_COMBAT_RADIUS):
		return false
	pending = count
	assault.battle_trial = self
	space.set_meta(&"swarm_battle", self)
	view = VIEW.new()
	add_child(view)
	if full_native:
		if mixed:
			if not ground.prepare(game, pool, view, damage, maintained):
				return false
			ground.start(game, pool)
			pending -= ground.reserve_slots
		elif not view.setup(game, count + (count if maintained else 0), true, pool):
			return false
		routes.setup(game, pool, offsets)
		damage.setup(game, pool)
		damage.died.connect(_award)
		pool.reindex()
		view.render_parts(null)
		return pool.population()[0] == pending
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
		var col := reserves % 25
		var row := reserves / 25
		var x := (col - 12) * 1.75 + reserve_rng.randf_range(-.16, .16)
		var z := 32. + (64 + row) * 1.66 + reserve_rng.randf_range(-.16, .16)
		starts.append(Vector3(x, 0, z))
		destinations.append(Vector3(x, 0, AsterTerrain.FLANK_PASS_Z))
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

func role_event(event: Dictionary) -> void:
	ground.dispatch(game, pool, event)

func _begin_step() -> void:
	full_clock = Time.get_ticks_usec()

func _audit(node: Node) -> void:
	if node is AsterBug:
		actors += 1
	if node is Area3D or node is CharacterBody3D:
		var parent := node
		var enemy: bool = (node.collision_layer & (AsterArt.ENEMY | AsterArt.BUG_ORGAN)) != 0
		while parent != null and parent != game:
			if enemy or parent is AsterBug:
				areas += int(node is Area3D)
				bodies += int(node is CharacterBody3D)
				break
			parent = parent.get_parent()

func _award(id: int, source: Node3D, _area: bool, at: Vector3) -> void:
	_death(null, id)
	pending -= 1
	if source is AsterTurret:
		native_kills += 1
	var k := AsterBug.Kind.GROUND
	if mixed:
		k = pool.slot_kind(int(id & 0xffffffff) - 1)
		ground.defeated(game, id, k, maintained)
	assault.bug_defeated.emit(at, k, source)

func bullet(hit: Dictionary, amount: float, penetration: float, source: Node3D) -> bool:
	var before := Time.get_ticks_usec()
	if source is AsterTurret and pool.resolve(hit.swarm_id) >= 0:
		native_hits += 1
	var glanced := damage.hit(hit.swarm_id, hit.part, amount, hit.position, hit.normal, penetration, source)
	query_cost += Time.get_ticks_usec() - before
	return glanced

func splash(point: Vector3, normal: Vector3, amount: float, radius: float, penetration: float, source: Node3D, blast := false) -> void:
	if not full_native:
		nearby(point, radius)
		return
	var before := Time.get_ticks_usec()
	var batch := pool.area_hits(point, normal, amount, radius, penetration, blast, AsterArt.SOLID, source == game.support)
	var contacts: PackedVector3Array = batch[0]
	var kills: PackedInt64Array = batch[1]
	for i in kills.size():
		var outward := point.direction_to(contacts[i]) if blast else contacts[i].direction_to(point)
		game.bug_fx.spray(contacts[i] + outward * .036, outward, kills[i] != 0)
		if kills[i]:
			_award(kills[i], source, true, batch[2][i])
	if not contacts.is_empty() and source == game.player and game.player.alive:
		game.player.hit_armored = false
		game.player.hit_flash = .16
	query_cost += Time.get_ticks_usec() - before

func select_target(gun: AsterTurret, pivot: Vector3, reach: float) -> int:
	if not pending or gun.tuning.type == AsterTurretTuning.Type.DRAGONFLY:
		return 0
	var before := Time.get_ticks_usec()
	var indirect := gun.tuning.type == AsterTurretTuning.Type.BULBA
	var radius := gun.tuning.rocket_radius() if indirect else 0.
	var impacts: PackedVector3Array = game.ballistics.rocket_impacts() if indirect else PackedVector3Array()
	var ids := pool.rank_gun(pivot, reach, radius, AsterTerrain.FRONT_APPROACH_Z, game.balance.bulba_group_minimum,
		game.balance.bulba_overlap_penalty, impacts, gun.tuning.type)
	var side := 1. if gun.shots_fired % 2 == 0 else -1.
	var result := 0
	for id in ids:
		var pair := pool.track(id)
		var muzzle := gun._muzzle(side)
		var point := gun._intercept(pivot, pair[0], pair[1], muzzle.z)
		var direction := AsterBallistics.rocket_velocity(pivot, point).normalized() if indirect else pivot.direction_to(point)
		var aim := Basis(Vector3.UP, atan2(-direction.x, -direction.z)) * Basis(Vector3.RIGHT, asin(direction.y))
		var tip := pivot + aim * muzzle
		if indirect:
			if game.daylight.storm_strength > 0. and pivot.distance_squared_to(point) > reach * reach:
				continue
			if gun._clear_arc(space, tip, point):
				result = id
				break
		else:
			if gun._clear_shot_path(space, pivot, tip, gun._intercept(tip, pair[0], pair[1], 0.)):
				result = id
				break
			if gun.tuning.type != AsterTurretTuning.Type.STINGER:
				tip = pivot + aim * gun._muzzle(-side)
				if gun._clear_shot_path(space, pivot, tip, gun._intercept(tip, pair[0], pair[1], 0.)):
					result = id
					break
	query_cost += Time.get_ticks_usec() - before
	return result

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
	if k not in ground.GUARDS:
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

func orbital(center: Vector3, radius: float, source: Node3D) -> void:
	if not pending:
		return
	var before := Time.get_ticks_usec()
	var points := pool.positions()
	var victims := pool.along(center, center, radius, true)
	var handles := PackedInt64Array()
	for slot in victims:
		handles.append(pool.handle(slot))
	var index := 0
	for i in pool.orbital(center, radius, AsterBug.FALL_TIME):
		orbital_falls += 1
		if full_native:
			_award(handles[index], source, true, points[i])
		else:
			pending -= 1
			_death(null, i)
			assault.bug_defeated.emit(points[i], AsterBug.Kind.GROUND, source)
		index += 1
	query_cost += Time.get_ticks_usec() - before

func nearby(point: Vector3, radius: float) -> void:
	if pending == 0:
		return
	var before := Time.get_ticks_usec()
	for i in pool.along(point, point, radius + .01, true):
		_open(i)
	query_cost += Time.get_ticks_usec() - before

func trace(from: Vector3, to: Vector3) -> Dictionary:
	if pending == 0 and recent.is_empty():
		return {}
	var before := Time.get_ticks_usec()
	if full_native:
		var precise := pool.trace(from, to)
		query_cost += Time.get_ticks_usec() - before
		return precise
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
	if step == 90 and count == 1000:
		game.orbital.start(Vector2(0, game.balance.orbital_radius + 67.))
	if (pending > 0 or pool.falling_count() > 0) and not game.lost:
		dirty = true
		if full_native:
			pool.decay(delta)
			damage.advance(delta)
			if maintained and pending < count:
				_replenish()
			if mixed:
				var previous := _mark(0, clock)
				ground.roles.before_step()
				previous = _mark(1, previous)
				routes.advance(delta)
				previous = _mark(2, previous)
				ground.roles.after_step()
				previous = _mark(3, previous)
				pool.reindex()
				_mark(4, previous)
			else:
				routes.advance(delta)
				pool.reindex()
			return
		var observer: Vector3 = game.player.global_position if game.player.alive else Vector3(0, 10000, 0)
		for i in pool.approach(delta, observer, _front()):
			if i < 0:
				_fail("invalid approach")
				return
			_open(i)

func _mark(index: int, start: int) -> int:
	var now := Time.get_ticks_usec()
	if measured:
		role_us[index] += now - start
	return now

func finish_step() -> void:
	if not active:
		return
	if full_native and (actors or areas or bodies or not assault.enemies.is_empty()
			or pending != pool.population()[0] or pending + sources.size() + ground.reserve_slots != count + reserves + ground.post_returns
			or maintained and pending != count or game.kills != sources.size()):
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
			sample["events"] = ground.events.duplicate()
			sample["storm"] = game.daylight.storm_strength
			sample["breach_step"] = breach_step
		_pressure(sample)
		samples.append(sample)
		print("BATTLE SAMPLE ", JSON.stringify(sample))
		if pending + assault.enemies.size() + sources.size() != count + reserves:
			_fail("population mismatch")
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
	frame_clock = Time.get_ticks_usec()
	if pending > 0 or dirty:
		var camera := get_viewport().get_camera_3d()
		if full_native:
			# A station preview draws the same world from another angle.
			# Leave frustum and LOD selection to each viewport on that frame.
			for preview in game.recon.station.previews:
				if preview.render_target_update_mode != SubViewport.UPDATE_DISABLED:
					camera = null
					break
			view.render_parts(camera)
		else:
			view.update_instances(pool.instances())
		dirty = false
		if pending == 0 and pool.falling_count() == 0:
			view.hide()

func finish_frame() -> void:
	if active and measured:
		frame_cpu += Time.get_ticks_usec() - frame_clock

func _drawn() -> void:
	if not active or step < WARM:
		return
	if not measured:
		if "--battle-trace" in args and OS.has_environment("ASTER_MARCH_DIR"):
			var marker := FileAccess.open(OS.get_environment("ASTER_MARCH_DIR").path_join("begin"), FileAccess.WRITE)
			if marker:
				marker.close()
		began = Time.get_ticks_usec()
		previous_frame = began
		if mixed and full_native:
			pool.role_profile(true)
		measured = true
		Engine.max_physics_steps_per_frame = 8
		return
	var now := Time.get_ticks_usec()
	# Last quarter of the same window, when the crowd reaches the wall.
	if step > WARM + WINDOW * 3 / 4:
		contact_us += now - previous_frame
		contact_frames += 1
	frame_times.append(now - previous_frame)
	previous_frame = now
	frames += 1
	if step < WARM + WINDOW:
		return
	if step != WARM + WINDOW or full_native and (native_hits == 0 or native_kills == 0):
		_fail("incomplete combat window")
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
	for i in 30:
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
	if full_native and space and space.has_meta(&"swarm_routes"):
		space.remove_meta(&"swarm_routes")
	if space and space.has_meta(&"swarm_battle") and space.get_meta(&"swarm_battle") == self:
		space.remove_meta(&"swarm_battle")

func _fail(reason: String) -> void:
	active = false
	printerr("BATTLE FAILED ", reason)
	get_tree().quit(1)
