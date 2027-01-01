extends SceneTree

# Normal match by default. Separate --garrison fixture installs all 28 mounts and both T-5s.
# No upgrades, warmup, manual actions, enemy overrides or pre-filled mobs in either case.
# Run with --fixed-fps 60 --script ... -- --automated --seed 723 --seconds 300
const GAME := preload("res://scenes/outpost.tscn")
const SIZE := Vector2i(3440,1440)
const SHOTS := [165,170,175,180,185,190,195,200,210,220,240]
const GARRISON := [13,4,7,4]
const HZ := 60
const STRIDE := 15

var game: Node
var assault: AsterAssault
var eye := Vector3(-14.59697,3.978513,17.30684)
var view := (Basis(Vector3.UP,PI+.028) * Basis(Vector3.RIGHT,.015)).transposed()
var units := {}
var step := 0
var storm := false
var breaches := 0
var first_shot := -1
var args := OS.get_cmdline_user_args()
var garrison := "--garrison" in args
var legacy_start := "--legacy-start" in args
var swarm := "--swarm" in args
var terrain: Node
var horde_limit := int(option("--horde","0"))
var contact := float(option("--contact","150"))
var isolated := "--isolated" in args
var unarmed := "--unarmed" in args
var released := {}
var repaired := 0.0
var previous_health := {}
var peak := 0
var peak_mix := []
var repairs := 0

func option(flag: String, fallback: String) -> String:
	return args[args.find(flag)+1] if flag in args else fallback

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var key := int(option("--seed","723"))
	var duration := int(option("--seconds","300"))
	var directory := option("--capture-dir","")
	var shots := SHOTS.duplicate()
	if "--shots" in args:
		shots.clear()
		for value in option("--shots","").split(",",false):
			if not value.is_valid_int() or int(value) < 0 or int(value) > duration:
				printerr("Invalid capture second ",value)
				quit(1)
				return
			shots.append(int(value))
	if (legacy_start and garrison) or (unarmed and (garrison or legacy_start)) or (horde_limit and not swarm):
		printerr("Choose --legacy-start or --garrison")
		quit(1)
		return
	if Engine.physics_ticks_per_second != HZ or "--automated" not in args or duration < 1:
		printerr("Expected --automated, positive duration and 60 Hz")
		quit(1)
		return
	if directory:
		if DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(directory) != OK:
			quit(1)
			return
		await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, SIZE)
		root.content_scale_size = SIZE
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		RenderingServer.render_loop_enabled = false
	Engine.max_fps = 0
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-siege-%d.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	AsterSettings.graphics_overrides = AsterGraphics.valid_overrides({&"scale":100})
	seed(key)
	game = GAME.instantiate()
	var ground_limit := int(option("--ground-limit",str(game.balance.active_limit)))
	if garrison or legacy_start or unarmed or horde_limit or "--ground-limit" in args or "--clear" in args:
		game.balance = game.balance.duplicate()
	if "--clear" in args:
		game.balance.first_storm_delay = Vector2(10000,10000)
	if horde_limit:
		game.balance.horde_limit = horde_limit
	if unarmed:
		game.balance.initial_turrets = PackedInt32Array([0,0,0,0])
	elif garrison:
		game.balance.initial_turrets = PackedInt32Array(GARRISON)
	elif legacy_start:
		game.balance.initial_turrets = PackedInt32Array([2])
	if "--ground-limit" in args:
		game.balance.active_limit = ground_limit
	root.add_child(game)
	# Isolate the observer from keyboard and mouse events in this test process.
	# Keep player physics, weapons, damage, HUD and focus notifications live.
	if swarm:
		for action in [&"forward", &"left", &"back", &"right", &"crouch", &"jump", &"sprint", &"fire", &"aim"]:
			InputMap.action_erase_events(action)
		game.set_process_unhandled_input(false)
	if garrison:
		for site: AsterTurretSite in game.turret_sites:
			if site.type == AsterTurretTuning.Type.DREADNOUGHT:
				site.begin()
				site.repair(game.balance.construction_work[site.type])
	current_scene = game
	assault = game.assault
	if "horde" in assault:
		assault.get("horde").schedule(contact if horde_limit else INF, key)
		if horde_limit:
			assault.get("horde").released.connect(func(bug: AsterBug) -> void: released[bug.get_instance_id()] = true)
	if isolated:
		assault._timer = INF
		assault._ground_timer = INF
	terrain = game.get_node("RedCanyon")
	seed(key)
	assault._rng.seed = key
	assault._flyer_rng.seed = key+1
	assault._special_rng.seed = key+2
	assault._next_super_tank = assault._special_rng.randf_range(game.balance.super_tank_first.x,game.balance.super_tank_first.y)
	game.daylight._weather_rng.seed = key+3
	game.dust._rng.seed = key+4
	game.bug_movement_audio._rng.seed = key+5
	game.machine_audio._rng.seed = key+6
	var delay: Vector2 = game.balance.first_storm_delay
	game.daylight._storm_wait = game.daylight._weather_rng.randf_range(delay.x,delay.y)
	game.daylight._clear_duration = game.daylight._storm_wait
	game.daylight.set_clock(75. - contact if "--clear" in args else 0.,true)
	game.player.global_position = Vector3(-14.59697,2.4,17.30684)
	game.player.rotation.y = PI+.028
	game.player.eye.rotation.x = .015
	if "--over-gate" in args:
		game.player.global_position = Vector3(0,9.68,13.18)
		game.player.rotation.y = PI
		game.player.eye.rotation.x = -.24
		eye = Vector3(0,9.617962+AsterPlayer.STAND_EYE,13.18)
		view = (Basis(Vector3.UP,PI) * Basis(Vector3.RIGHT,-.24)).transposed()
	for wall: AsterStructure in game.walls:
		wall.destroyed.connect(func(_wall: AsterStructure) -> void: breaches += 1)
	var mounts := [0,0,0,0]
	for mount: AsterTurret in game.turrets:
		mounts[mount.tuning.type] += 1
	print("SIEGE setup ", JSON.stringify({"seed":key,"seconds":duration,"mounts":mounts,"t5":game.dreadnoughts.size(),"t5_rounds_per_shot":1,
		"garrison":garrison,"legacy_start":legacy_start,"swarm":swarm,"requested":ground_limit,
		"cap":[assault.ground_cap(),assault.flyer_cap()],"fov":game.player.eye.fov,"capture":directory,"hz":HZ,"stride":STRIDE}))
	var expected := GARRISON if garrison else [2 if legacy_start else 6,0,1,0]
	if unarmed:
		expected = [0,0,0,0]
	if mounts != expected or game.dreadnoughts.size() != (2 if garrison else 0) \
			or ground_limit < 80 or assault.ground_cap() != ground_limit or assault.flyer_cap() != 40:
		printerr("Requested siege configuration not applied")
		quit(1)
		return
	while true:
		await physics_frame
		if assault.enemies.size() > peak:
			peak = assault.enemies.size()
			peak_mix.resize(AsterBug.KIND_SLOTS)
			peak_mix.fill(0)
			for bug in assault.enemies:
				peak_mix[bug.kind] += 1
		if swarm:
			for section: AsterStructure in game.walls:
				var gain: float = section.hp - previous_health.get(section,section.hp)
				if gain > 0.0:
					repaired += gain
				previous_health[section] = section.hp
			for robot: AsterEngineer in game.engineering.robots:
				repairs += int(robot.working)
		if (horde_limit > 0 and peak > horde_limit) or (horde_limit == 0 and (assault.enemies.size()-assault.flyer_count > ground_limit or assault.flyer_count > 40)):
			printerr("Population exceeded quota at tick ",step)
			quit(1)
			return
		var active: bool = game.daylight.storm_active()
		if active != storm:
			print("SIEGE weather ",JSON.stringify([step,active]))
		for bug in assault.enemies:
			_track(bug,active and not storm)
		storm = active
		if first_shot < 0:
			for mount in game.turrets + game.dreadnoughts:
				if mount.shots_fired:
					first_shot = step
		var done: bool = step == duration*HZ or game.lost
		if step % STRIDE == 0 or done:
			print("SIEGE sample ", JSON.stringify(_sample()))
		if directory and step % HZ == 0 and step/HZ in shots:
			# After a breach the player may fall or respawn. Render only this
			# snapshot from the original observation point, then restore the
			# live camera before advancing physics. Never move the player.
			var camera: Camera3D = game.player.eye
			var saved := camera.transform
			camera.global_transform = Transform3D(view.transposed(), eye)
			RenderingServer.force_draw()
			var frame := root.get_texture().get_image()
			var path := directory.path_join("%d-%03d.png" % [key,step/HZ])
			if frame == null or frame.get_size() != SIZE or frame.save_png(path) != OK:
				printerr("Capture failed ",path)
				quit(1)
				return
			var points := []
			for bug in assault.enemies:
				if not bug is AsterFlyingBug and _in_band(bug) and _visible(bug.hit_point()):
					var pixel := camera.unproject_position(bug.hit_point())
					points.append([pixel.x,pixel.y,bug.global_position.x,bug.global_position.z])
			print("SIEGE camera ",JSON.stringify({"second":step/HZ,"eye":camera.global_position,
				"forward":-camera.global_basis.z,"points":points}))
			camera.transform = saved
		if done:
			break
		step += 1
	for entry in units.values():
		entry.erase("hp")
		print("SIEGE unit ",JSON.stringify(entry))
	print("SIEGE end ",JSON.stringify({"step":step,"clock":assault.elapsed,"lost":game.lost,
		"reason":game.loss_reason,"first_shot":first_shot,"units":units.size(),"peak":peak,"mix":peak_mix,
		"horde":released.size(),"wall_repair":repaired,"work_seconds":float(repairs)/HZ}))
	game.queue_free()
	# Let the audio mixer release active voices even in an accelerated run.
	for _frame in 6:
		await process_frame
		OS.delay_msec(20)
	quit()

func _cave(point: Vector3) -> int:
	var slot := -1
	var distance := INF
	for index in range(AsterRedCanyon.ground_size()):
		var d := AsterRedCanyon.route(index)[0].distance_squared_to(point)
		if d < distance:
			slot = index
			distance = d
	return slot

func _track(bug: AsterBug, onset: bool) -> void:
	var id := bug.get_instance_id()
	var entry: Dictionary = units.get(id,{})
	var p := bug.global_position
	if entry.is_empty():
		var air := bug is AsterFlyingBug
		entry = {"air":air,"kind":bug.kind,"spawn":step,"hp":bug.max_hp,"cave":-1 if air else _cave(p),
			"exit":-1,"band":-1,"z39":-1,"hit":-1,"death":-1,"credit":false,"weather":-1,"mid":-1,"approach":-1,"x0":p.x}
		if bug.kind == AsterBug.Kind.SUPER_TANK:
			entry.cave = -2
		if swarm:
			entry.number = units.size()
			entry.z0 = p.z
			entry.line = -1
			entry.wall = -1
			entry.horde = released.has(id)
			entry.z220 = -1
		entry.threshold = p.z - AsterRedCanyon.CAVE_THROAT_DEPTH
		units[id] = entry
		bug.died.connect(_death.bind(entry))
	if entry.hit < 0 and bug.hp < entry.hp:
		if onset and entry.air:
			entry.weather = step
		elif bug.hp > 0. or bug.awards_kill:
			entry.hit = step
			if swarm:
				entry.x_hit = p.x
				entry.z_hit = p.z
		entry.hp = bug.hp
	if entry.exit < 0 and not entry.air and p.z <= entry.threshold:
		entry.exit = step
		entry.x_exit = p.x
	if entry.mid < 0 and p.z <= 300.:
		entry.mid = step
		entry.x_mid = p.x
	if swarm and not entry.air:
		if entry.wall < 0 and ((bug._attack_contact and bug._attack_target is AsterStructure)
				or bug.state in [&"cross",&"ledge"]):
			entry.wall = step
		if entry.z220 < 0 and p.z <= 220.:
			entry.z220 = step
			entry.x220 = p.x
		# A passenger already south of the line on landing did not walk across it.
		if entry.line < 0 and p.z <= 60.:
			entry.line = step
			if entry.z0 > 60. and absf(p.x) <= 55. and bug.state not in [&"carried",&"transport_fall"]:
				entry.x_line = p.x
	if entry.approach < 0 and p.z <= 150.:
		entry.approach = step
		entry.x_approach = p.x
	if entry.band < 0 and _in_band(bug):
		entry.band = step
		entry.x_band = p.x
	if entry.z39 < 0 and p.z <= 39.:
		entry.z39 = step
		entry.x39 = p.x

func _death(bug: AsterBug, entry: Dictionary) -> void:
	_track(bug,game.daylight.storm_active() and not storm)
	entry.death = step
	entry.credit = bug.awards_kill
	if swarm:
		entry.x_death = bug.global_position.x
		entry.z_death = bug.global_position.z
		entry.storm_death = game.daylight.storm_active()

func _in_band(bug: AsterBug) -> bool:
	var p := bug.global_position
	return p.z >= 25. and p.z <= 77. and absf(p.x) <= 55. and bug.state not in [&"carried",&"transport_fall"]

func _visible(target: Vector3) -> bool:
	return _visibility(target) == 0

# Match SIEGE_02. Distinguish framing, fog range and blockers at the hit point.
func _visibility(target: Vector3) -> int:
	var local := view * (target - eye)
	var height := -local.z * tan(deg_to_rad(game.balance.hip_fov * .5))
	var limit := minf(game.player.eye.far,game.daylight._environment.fog_depth_end)
	if absf(local.y) > height or absf(local.x) > height * SIZE.aspect():
		return 1
	if local.length() > limit:
		return 2
	var hit := AsterArt.ray(game.get_world_3d(),eye,target,AsterArt.SOLID)
	if hit.is_empty():
		return 0
	return 3 if terrain != null and terrain.is_ancestor_of(hit.collider) else 4

func _group(xs: Array) -> int:
	xs.sort()
	var best := 0
	var left := 0
	for right in range(xs.size()):
		while xs[right] - xs[left] > 20.:
			left += 1
		best = maxi(best,right-left+1)
	return best

func _sample() -> Dictionary:
	var near := [0,0]
	var band := []
	var seen := []
	var mouths := {}
	var walkers := []
	var kinds := []
	if swarm:
		kinds.resize(AsterBug.KIND_SLOTS)
		kinds.fill(0)
	for bug in assault.enemies:
		var air := bug is AsterFlyingBug
		if swarm:
			kinds[bug.kind] += 1
		if bug.global_position.distance_squared_to(game.player.global_position) <= 3600.:
			near[int(air)] += 1
		if air:
			continue
		var entry: Dictionary = units[bug.get_instance_id()]
		if entry.cave >= 0 and entry.exit < 0:
			mouths[entry.cave] = mouths.get(entry.cave,0) + 1
		if _in_band(bug):
			band.append(bug.global_position.x)
			var reason := _visibility(bug.hit_point())
			if swarm:
				walkers.append([entry.number,bug.global_position.x,bug.global_position.z,reason])
			if reason == 0:
				seen.append(bug.global_position.x)
	var shots := [0,0,0,0]
	var rounds := [0,0,0,0]
	var turret_loss := 0.
	var aim := 0
	var fire := []
	for mount: AsterTurret in game.turrets:
		shots[mount.tuning.type] += mount.shots_fired
		rounds[mount.tuning.type] += mount.rounds
		turret_loss += mount.max_hp - mount.hp
		if swarm:
			fire.append(mount.shots_fired)
			if mount.hp > 0. and is_instance_valid(mount.target) and not mount.target is AsterFlyingBug and mount.target.hp > 0.:
				aim += 1
	if garrison:
		var shells := 0
		var available := 0
		for gun: AsterDreadnought in game.dreadnoughts:
			shells += gun.shots_fired
			available += gun.rounds
			if swarm:
				fire.append(gun.shots_fired)
		shots.append(shells)
		rounds.append(available)
	var wall_loss := 0.
	var down := 0
	for wall: AsterStructure in game.walls:
		wall_loss += wall.max_hp - wall.hp
		down += int(wall.hp <= 0.)
	var air := assault.flyer_count
	var result := {"t":step,"storm":storm,"dark":game.daylight.dark,"ground":assault.enemies.size()-air,"air":air,
		"goal_g":assault.target_population(assault.ground_cap()),"goal_a":assault.target_population(assault.flyer_cap(),true),
		"near_g":near[0],"near_a":near[1],"band":band.size(),"visible":seen.size(),"raw":_group(band),"group":_group(seen),
		"mouth":mouths.values().max() if mouths else 0,"breaches":breaches,"down":down,"wall":wall_loss,"turret":turret_loss,
		"core":game.core.hp,"points":game.points,"kills":game.kills,"bo":game.combat_points,
		"shots":shots,"rounds":rounds,"stock":Array(game.warehouse._stock)}
	if swarm:
		result.walkers = walkers
		result.kinds = kinds
		result.aim_g = aim
		result.fire = fire
	return result
