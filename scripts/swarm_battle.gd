extends Node

const FIGHTER := preload("res://scripts/swarm_ripper.gd")
const VIEW := preload("res://scripts/swarm_march_view.gd")
const COUNT := 1000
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
var native := "--swarm-battle" in args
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
	process_priority = 80
	_setup.call_deferred()

func _setup() -> void:
	if native == ("--hq14-battle" in args) or Engine.physics_ticks_per_second != 60:
		_fail("choose one battle at 60 Hz")
		return
	AsterSettings.load_from_disk()
	AsterSettings.config_path = "user://swarm_trial.cfg"
	AsterSettings.graphics_quality = AsterGraphics.Quality.LOW if OS.get_processor_name().contains("Apple M1") else AsterGraphics.Quality.HIGH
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
	space = game.get_world_3d()
	game.daylight._storm_wait = 1000.
	game.daylight._clear_duration = 1000.
	game.daylight.set_clock(116.)
	game.environment_audio._rng.seed = KEY
	game.dust._rng.seed = KEY + 5
	game.bug_movement_audio._rng.seed = KEY + 6
	game.machine_audio._rng.seed = KEY + 7
	game.player.global_position = Vector3(0, 9.64, 13.18)
	game.player.rotation.y = PI
	game.player.eye.rotation.x = -.26
	game.hud._fps.visible = true
	assault = game.assault
	assault.regular_enabled = false
	assault._cave_cursor = AsterRedCanyon.ground_size()
	assault.horde.schedule(INF, KEY)
	assault.horde.active = true
	assault.horde.ground_cap = COUNT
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
	var rng := RandomNumberGenerator.new()
	rng.seed = KEY
	for i in COUNT:
		var col := i % 5 + (i / 40 % 5) * 5
		var row := i / 5 % 8 + i / 200 * 8
		var x := (col - 12) * 1.75 + rng.randf_range(-.16, .16)
		var z := 32. + row * 1.66 + rng.randf_range(-.16, .16)
		starts.append(Vector3(x, AsterTerrain.surface_height(x, z) + .025, z))
		goals.append(Vector3(x, 0, AsterTerrain.FLANK_PASS_Z))
		phases.append(fmod((i % 37) * .27, 1.))
		offsets.append(Vector2(rng.randf_range(-.90, .90), rng.randf_range(-.06, .16)))
		rates.append(rng.randf_range(AsterBalance.MARCH_SLOW, AsterBalance.MARCH_FAST))
	if not native:
		for i in COUNT:
			if not _spawn(i, starts[i], rates[i]):
				return false
		return true
	var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
	var spacing := Vector3(AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
	if not pool.setup(sand.faces, starts, goals, phases, game.balance.ground_speed, spacing):
		return false
	if not pool.battle(space, sand._clearance, rates, AsterRedCanyon.CAVE_THROAT_DEPTH, AsterBalance.MARCH_COMBAT_RADIUS):
		return false
	pending = COUNT
	assault.battle_trial = self
	space.set_meta(&"swarm_battle", self)
	view = VIEW.new()
	add_child(view)
	view.setup(game, COUNT, true)
	var front := _front()
	for i in COUNT:
		if starts[i].z <= front or starts[i].distance_to(game.player.global_position) <= 21.:
			_open(i)
	view.update_instances(pool.instances())
	return pending + assault.enemies.size() == COUNT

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
	var bug := assault.spawn_enemy(point, AsterBug.Kind.GROUND, offsets[i])
	if not bug:
		return null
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

func _open(i: int) -> AsterBug:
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
	for i in COUNT:
		if pending == 0:
			break
		_open(i)

func orbital(center: Vector3, radius: float, source: Node3D) -> void:
	if not pending:
		return
	var before := Time.get_ticks_usec()
	var points := pool.positions()
	for i in pool.orbital(center, radius, AsterBug.FALL_TIME):
		pending -= 1
		orbital_falls += 1
		_death(null, i)
		assault.bug_defeated.emit(points[i], AsterBug.Kind.GROUND, source)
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
	if step == 90:
		game.orbital.start(Vector2(0, game.balance.orbital_radius + 67.))
	if (pending > 0 or pool.falling_count() > 0) and not game.lost:
		dirty = true
		var observer: Vector3 = game.player.global_position if game.player.alive else Vector3(0, 10000, 0)
		for i in pool.approach(delta, observer, _front()):
			if i < 0:
				_fail("invalid approach")
				return
			_open(i)

func finish_step() -> void:
	if not active:
		return
	if measured:
		cpu += Time.get_ticks_usec() - clock + query_cost
	query_cost = 0
	step += 1
	if bench and (step - WARM) % 240 == 0:
		var shots := 0
		for gun: AsterTurret in game.turrets:
			shots += gun.shots_fired
		var wounded := 0
		var inside := 0
		for enemy in assault.enemies:
			wounded += int(enemy.hp < enemy.max_hp)
			inside += int(enemy.state == &"inside")
		var sample := {"orbital_falls":orbital_falls, "wounded":wounded, "inside":inside, "step":step - WARM, "pool":pending, "detailed":assault.enemies.size(),
			"killed":sources.size(), "awards":game.kills, "shots":shots, "wall":game.outer_gate.hp, "mines":game.support.detonated}
		samples.append(sample)
		print("BATTLE SAMPLE ", JSON.stringify(sample))
		if pending + assault.enemies.size() + sources.size() != COUNT:
			_fail("population mismatch")
	if bench and headless and (step == WARM or step == WARM + WINDOW):
		_drawn()

func _process(_dt: float) -> void:
	if not active:
		return
	if bench and not headless:
		Engine.max_physics_steps_per_frame = clampi((WARM + WINDOW if measured else WARM) - step, 1, 8)
	frame_clock = Time.get_ticks_usec()
	if pending > 0 or dirty:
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
		began = Time.get_ticks_usec()
		previous_frame = began
		measured = true
		Engine.max_physics_steps_per_frame = 8
		return
	var now := Time.get_ticks_usec()
	frame_times.append(now - previous_frame)
	previous_frame = now
	frames += 1
	if step < WARM + WINDOW:
		return
	var elapsed := (now - began) * .000001
	frame_times.sort()
	var worst := ceili(frames * .01)
	var duration := 0
	for i in worst:
		duration += frame_times[-1 - i]
	active = false
	print("BATTLE RESULT ", JSON.stringify({"native":native, "cpu":OS.get_processor_name(), "release":OS.has_feature("release"),
		"display":game.daylight.render_sample.last if game.daylight.render_sample else {}, "lost_focus":focus_losses,
		"steps":step - WARM, "seconds":elapsed, "fps":frames / elapsed if not headless else null, "frames":frames,
		"low_fps":1e6 * worst / duration if not headless else null, "vsync":DisplayServer.window_get_vsync_mode() if not headless else -1,
		"cpu_ms":(cpu + frame_cpu) * .001 / WINDOW, "tick_ms":cpu * .001 / WINDOW, "samples":samples}))
	_shutdown.call_deferred()

func _shutdown() -> void:
	active = false
	game.environment_audio.stop_all()
	game.bug_movement_audio.stop_all()
	game.queue_free()
	for i in 30:
		await get_tree().process_frame
	get_tree().quit()

func _exit_tree() -> void:
	AsterSettings.config_path = prior_config
	if space and space.has_meta(&"swarm_battle") and space.get_meta(&"swarm_battle") == self:
		space.remove_meta(&"swarm_battle")

func _fail(reason: String) -> void:
	active = false
	printerr("BATTLE FAILED ", reason)
	get_tree().quit(1)
