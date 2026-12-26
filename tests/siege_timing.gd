extends SceneTree

# Two real-time windows in the same match. Run with -- --automated --seed 723
# and no --fixed-fps. Only the gap skips drawing and schedules ticks faster.
const GAME := preload("res://scenes/outpost.tscn")
const SIZE := Vector2i(3440,1440)
const HZ := 60
const SKIP := 12
const APPROACH := 162.

var game: Node
var assault: AsterAssault
var args := OS.get_cmdline_user_args()
var key := int(args[args.find("--seed")+1]) if "--seed" in args else 723
var approach := float(args[args.find("--approach")+1]) if "--approach" in args else APPROACH
var swarm := "--swarm" in args
var horde_limit := int(args[args.find("--horde")+1]) if "--horde" in args else 0
var contact := float(args[args.find("--contact")+1]) if "--contact" in args else 150.
var orbital := "--orbital" in args
var strike_count := 0
var impact_time := 0.0
var strike_reward := 0
var failed := false

var focus_losses := 0
var audio_profile: RefCounted

func _initialize() -> void:
	root.focus_exited.connect(func(): focus_losses += 1)
	_run.call_deferred()

func _run() -> void:
	var garrison := "--garrison" in args
	var legacy := "--legacy-start" in args
	var requested := int(args[args.find("--ground-limit")+1]) if "--ground-limit" in args else 80
	if (legacy and garrison) or approach < 13. or requested < 1:
		printerr("FAIL contradictory start or invalid window/quota")
		quit(1)
		return
	if DisplayServer.get_name() == "headless" or "--fixed-fps" in OS.get_cmdline_args() or "--automated" not in args or Engine.physics_ticks_per_second != HZ:
		printerr("Needs graphics, --automated and real time with 60 Hz physics")
		quit(1)
		return
	await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, SIZE)
	root.content_scale_size = SIZE
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	Engine.max_fps = 0
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-siege-timing-%d.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	AsterSettings.graphics_overrides = AsterGraphics.valid_overrides({&"scale":100})
	# Same initial state and random streams as siege_probe.gd.
	seed(key)
	game = GAME.instantiate()
	if legacy or garrison or "--ground-limit" in args or horde_limit or "--clear" in args:
		game.balance = game.balance.duplicate()
		if horde_limit:
			game.balance.horde_limit = horde_limit
			if horde_limit == 500:
				game.balance.anubis_enabled = false
		if "--clear" in args:
			game.balance.first_storm_delay = Vector2(10000,10000)
		if "--ground-limit" in args:
			game.balance.active_limit = requested
		if legacy:
			game.balance.initial_turrets = PackedInt32Array([2])
		elif garrison:
			game.balance.initial_turrets = PackedInt32Array([10,4,4,4])
	root.add_child(game)
	if "--audio-profile" in args:
		audio_profile = load(args[args.find("--audio-profile") + 1]).new()
		audio_profile.setup(game, key, false)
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
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
	assault = game.assault
	if "horde" in assault:
		assault.get("horde").schedule(contact if horde_limit else INF, key)
	if "--isolated" in args:
		assault._ground_timer = INF
		assault._timer = INF
	if orbital:
		assault.bug_defeated.connect(_credit_strike)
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
	paused = true
	if not root.has_focus():
		root.grab_focus()
	for frame in 30:
		await RenderingServer.frame_post_draw
	var mounts := [0,0,0,0]
	for turret: AsterTurret in game.turrets:
		mounts[turret.tuning.type] += 1
	var expected := [10,4,4,4] if garrison else ([2,0,1,0] if legacy else [6,0,1,0])
	print("SIEGE TIMING setup ",JSON.stringify({"size":root.get_texture().get_size(),
		"buffers":game.daylight.render_sample.last,"screen":AsterDisplay.screen_pixels(AsterDisplay.screen_id(root)),
		"mode":root.mode,"window":root.size,"arch":Engine.get_architecture_name(),"seed":key,"mounts":mounts,
		"cap":[assault.ground_cap(),assault.flyer_cap()],"t5":game.dreadnoughts.size(),
		"approach":approach,"horde":horde_limit,"contact":contact,"version":Engine.get_version_info().string,"quality":AsterSettings.graphics_quality,
		"driver":RenderingServer.get_current_rendering_driver_name(),"gpu":RenderingServer.get_video_adapter_name(),
		"renderer":RenderingServer.get_current_rendering_method(),"time_scale":Engine.time_scale,"hz":Engine.physics_ticks_per_second,
		"audio":AudioServer.call("get_driver_name") if AudioServer.has_method("get_driver_name") else "",
		"vsync":DisplayServer.window_get_vsync_mode(),"max_fps":Engine.max_fps,"scale":root.scaling_3d_scale}))
	if ("--ground-limit" in args and requested != assault.ground_cap()) or (swarm and assault.flyer_cap() != 40):
		printerr("FAIL effective quota ",[assault.ground_cap(),assault.flyer_cap()])
		quit(1)
		return
	if mounts != expected or game.dreadnoughts.size() != (2 if garrison else 0) or assault.elapsed != 0. or not assault.enemies.is_empty() or Vector2i(root.get_texture().get_size()) != SIZE:
		printerr("Expected the starting garrison, empty field and native viewport")
		quit(1)
		return
	await RenderingServer.frame_post_draw
	paused = false
	if "--isolated" not in args:
		await _window("release",8.)
	await _advance()
	await _window("approach",approach+16.)
	if orbital:
		print("SIEGE STRIKE ",JSON.stringify({"at":impact_time,"count":strike_count,"bo":strike_reward,
			"cost":game.balance.orbital_price,"radius":game.balance.orbital_radius}))
		if not strike_count:
			failed = true
	game.queue_free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	quit(int(failed))

func _credit_strike(_point: Vector3, _kind: AsterBug.Kind, source: Node3D) -> void:
	if source != game.orbital:
		return
	# Connected after the match wallet. Include both independent remainders and fixed bonuses.
	impact_time = assault.elapsed
	strike_count += 1
	strike_reward += game.last_kill_income

func _advance() -> void:
	var start := assault.elapsed
	var tick := Engine.get_physics_frames()
	var progress := preload("res://tests/probe_progress.gd").new()
	progress.begin(root, assault.elapsed, approach - 4., "Контроль 500" if horde_limit else "Обычный подход")
	RenderingServer.render_loop_enabled = false
	Engine.physics_ticks_per_second = HZ * SKIP
	Engine.time_scale = SKIP
	while assault.elapsed < approach-4. and not game.lost:
		await process_frame
		progress.refresh(assault.elapsed)
	Engine.time_scale = 1.
	Engine.physics_ticks_per_second = HZ
	progress.free()
	DisplayServer.window_set_title("Форпост Астер  ·  Замер боя")
	RenderingServer.render_loop_enabled = true
	# Restore the full-screen test window before the four discarded seconds.
	# A subsequent focus loss still invalidates the entire measured window.
	if not root.has_focus():
		root.grab_focus()
	var drift := (assault.elapsed-start)*HZ - (Engine.get_physics_frames()-tick)
	print("SIEGE TIMING gap ",JSON.stringify({"start":start,"end":assault.elapsed,"tick_error":drift}))
	if absf(drift) > .01 or game.lost:
		failed = true
	# Discard the renderer restart and the following four seconds.
	while assault.elapsed < approach and not game.lost:
		await RenderingServer.frame_post_draw

func _mount_totals() -> Dictionary:
	var counts := {}
	for mount in game.turrets + game.dreadnoughts:
		counts[String(mount.name)] = mount.shots_fired
	return counts

func _sample() -> Dictionary:
	var units := []
	units.resize(AsterBug.Kind.size())
	units.fill(0)
	var near := 0
	var drones := 0
	var workers := 0
	for bug: AsterBug in assault.enemies:
		units[bug.kind] += 1
		near += int(bug.global_position.distance_squared_to(game.player.global_position) < 60*60)
	for drone: AsterAmmoDrone in game.ammo_fleet.drones:
		drones += int(drone.flight != AsterAmmoDrone.Flight.PARKED)
	for robot: AsterEngineer in game.engineering.robots:
		workers += int(robot.assignment != null)
	return {"at":Time.get_ticks_msec(),"clock":assault.elapsed,"active":assault.enemies.size(),"near":near,
		"units":units,"drones":drones,"engineers":workers,"storm":game.daylight.storm_strength,
		"eye":str(game.player.eye.global_position),"look":str(-game.player.eye.global_basis.z),"fov":game.player.eye.fov,
		"kills":game.kills,"bo":game.combat_points,
		"physics_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0,
		"cpu_ms":RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid()),
		"gpu_ms":RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()),
		"renderer_mib":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)/1048576.}

func _window(label: String, until: float) -> void:
	if audio_profile and label == "approach":
		audio_profile.start()
	focus_losses = 0
	var focused := root.has_focus()
	var start := assault.elapsed
	var intervals := PackedFloat64Array()
	var rows := []
	var slow := 0
	var stalls := 0
	var peak_band := 0
	var peak_group := 0
	var peak_ground := 0
	var burst := 0
	var burst_ms := 0.
	var slowest_at := 0.
	var slowest := 0.
	var order := orbital and label == "approach"
	var previous := assault.enemies.size()-assault.flyer_count
	var installed := _mount_totals() if swarm else {}
	var samples := [_sample()] if swarm else []
	var tick := Engine.get_physics_frames()
	var begin := Time.get_ticks_usec()
	var last := begin
	while assault.elapsed < until and not game.lost:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if order and assault.elapsed >= approach + 5.0:
			# Model purchase from the map without moving the observer's camera.
			game.combat_points += game.balance.orbital_price
			game.tuning_open = true
			game.terminal_page = AsterTuningPanel.Page.MAP
			if not game.purchase_orbital(Vector2(0,60)):
				printerr("FAIL orbital order")
				failed = true
			order = false
		var current := Engine.get_physics_frames()
		var ms := (now-last)*.001
		var ground := assault.enemies.size()-assault.flyer_count
		var band := []
		for bug in assault.enemies:
			if bug is AsterFlyingBug or bug.state in [&"carried",&"transport_fall"]:
				continue
			var p := bug.global_position
			if p.z >= 25. and p.z <= 77. and absf(p.x) <= 55.:
				band.append(p.x)
		band.sort()
		var left := 0
		var group := 0
		for i in band.size():
			while band[i]-band[left] > 20.:
				left += 1
			group = maxi(group,i-left+1)
		if ground > previous:
			burst = maxi(burst,ground-previous)
			burst_ms = maxf(burst_ms,ms)
		if ms > slowest:
			slowest = ms
			slowest_at = assault.elapsed
		peak_band = maxi(peak_band,band.size())
		peak_group = maxi(peak_group,group)
		peak_ground = maxi(peak_ground,ground)
		slow += int(ms > 50.)
		stalls += int(ms > 100.)
		intervals.append(ms)
		rows.append([roundi(assault.elapsed*1000),now-last,current-tick,ground,assault.flyer_count,band.size(),group])
		if swarm and now-begin >= samples.size()*1000000:
			samples.append(_sample())
		previous = ground
		tick = current
		last = now
	if intervals.is_empty():
		failed = true
		return
	var seconds := (last-begin)*.000001
	var n := intervals.size()
	intervals.sort()
	if game.lost or absf(assault.elapsed-start-seconds) > .2 or Engine.time_scale != 1. or Engine.physics_ticks_per_second != HZ:
		failed = true
	if (label == "release" and burst == 0) or (label == "approach" and peak_band == 0):
		failed = true
	var per_mount := _mount_totals() if swarm else {}
	for id in per_mount:
		per_mount[id] -= installed.get(id, 0)
	print("SIEGE TIMING ",label," ",JSON.stringify({"start":start,"end":assault.elapsed,"seconds":seconds,"frames":n,
		"per_mount":per_mount,"samples":samples,
		"fps":n/seconds,"p95_ms":intervals[ceili(.95*n)-1],"p99_ms":intervals[ceili(.99*n)-1],
		"max_ms":slowest,"max_at":slowest_at,"over_50":slow,"over_100":stalls,"max_ground":peak_ground,
		"max_gain":burst,"gain_frame_max_ms":burst_ms,"max_band":peak_band,"max_group":peak_group,"failed":failed,
		"focused":focused and root.has_focus() and focus_losses == 0,"buffers":game.daylight.render_sample.last}))
	# clock ms, frame us, physics steps, ground, air, ground in band, raw 20 m group.
	print("SIEGE FRAMES ",label," ",JSON.stringify(rows))
	if audio_profile and label == "approach":
		audio_profile.finish()
