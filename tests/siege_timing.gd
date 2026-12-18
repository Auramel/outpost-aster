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
var failed := false

var focus_losses := 0

func _initialize() -> void:
	root.focus_exited.connect(func(): focus_losses += 1)
	_run.call_deferred()

func _run() -> void:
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
	root.add_child(game)
	current_scene = game
	assault = game.assault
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
	game.daylight.set_clock(0.,true)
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
	print("SIEGE TIMING setup ",JSON.stringify({"size":root.get_texture().get_size(),
		"buffers":game.daylight.render_sample.last,"screen":AsterDisplay.screen_pixels(AsterDisplay.screen_id(root)),
		"mode":root.mode,"window":root.size,"arch":Engine.get_architecture_name(),"seed":key,"mounts":mounts,
		"vsync":DisplayServer.window_get_vsync_mode(),"max_fps":Engine.max_fps,"scale":root.scaling_3d_scale}))
	if mounts != [6,0,1,0] or assault.elapsed != 0. or not assault.enemies.is_empty() or Vector2i(root.get_texture().get_size()) != SIZE:
		printerr("Expected the starting garrison, empty field and native viewport")
		quit(1)
		return
	await RenderingServer.frame_post_draw
	paused = false
	await _window("release",8.)
	await _advance()
	await _window("approach",APPROACH+16.)
	game.queue_free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	quit(int(failed))

func _advance() -> void:
	var start := assault.elapsed
	var tick := Engine.get_physics_frames()
	var limit := Engine.max_physics_steps_per_frame
	RenderingServer.render_loop_enabled = false
	Engine.max_physics_steps_per_frame = limit * SKIP
	Engine.physics_ticks_per_second = HZ * SKIP
	Engine.time_scale = SKIP
	while assault.elapsed < APPROACH-4. and not game.lost:
		await process_frame
	Engine.time_scale = 1.
	Engine.physics_ticks_per_second = HZ
	Engine.max_physics_steps_per_frame = limit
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
	while assault.elapsed < APPROACH and not game.lost:
		await RenderingServer.frame_post_draw

func _window(label: String, until: float) -> void:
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
	var previous := assault.enemies.size()-assault.flyer_count
	var tick := Engine.get_physics_frames()
	var begin := Time.get_ticks_usec()
	var last := begin
	while assault.elapsed < until and not game.lost:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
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
	print("SIEGE TIMING ",label," ",JSON.stringify({"start":start,"end":assault.elapsed,"seconds":seconds,"frames":n,
		"fps":n/seconds,"p95_ms":intervals[ceili(.95*n)-1],"p99_ms":intervals[ceili(.99*n)-1],
		"max_ms":slowest,"max_at":slowest_at,"over_50":slow,"over_100":stalls,"max_ground":peak_ground,
		"max_gain":burst,"gain_frame_max_ms":burst_ms,"max_band":peak_band,"max_group":peak_group,"failed":failed,
		"focused":focused and root.has_focus() and focus_losses == 0,"buffers":game.daylight.render_sample.last}))
	# clock ms, frame us, physics steps, ground, air, ground in band, raw 20 m group.
	print("SIEGE FRAMES ",label," ",JSON.stringify(rows))
