extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")
const MIB := 1048576.0
const PROFILE_SIZE := Vector2i(3440, 1440)
const Kind = AsterBug.Kind
const MIXED_GROUND := [Kind.GROUND, Kind.SHOOTER, Kind.GROUND, Kind.RAM, Kind.GROUND,
	Kind.SHOOTER, Kind.GROUND, Kind.TANK, Kind.GROUND, Kind.SHOOTER, Kind.GROUND, Kind.CATAPULT]
const MIXED_AIR := [Kind.FLYER, Kind.FLYER, Kind.KAMIKAZE, Kind.FLYER, Kind.TRANSPORTER]

var game: Node
var directory: String

var args := OS.get_cmdline_user_args()
var run_index := 0
var map_ms := 0.0
var spawn_ms := []
var build_ms := 0.0

func option(flag: String, fallback: String) -> String:
	var index := args.find(flag)
	return args[index+1] if index >= 0 and index+1 < args.size() else fallback

var focus_losses := 0

func _initialize() -> void:
	root.focus_exited.connect(func(): focus_losses += 1)
	call_deferred(&"_repeat")

func _repeat() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-probe-%d.cfg" % OS.get_process_id())
	Engine.max_fps = 0
	for index in maxi(1, int(option("--repeat", "1"))):
		run_index = index
		await _measure()
		if game != null and is_instance_valid(game):
			game.queue_free()
			await process_frame
			await process_frame
	quit()

func _measure() -> void:
	spawn_ms = []
	var arguments := args
	var natural := "--natural" in args
	var siege := natural and "--fx-siege" in args
	var march := "--march" in args and natural
	var empty := "--empty" in args
	var key := int(option("--seed","723"))
	var warmup := maxf(0, float(option("--warmup","2.7")))
	var seconds := maxf(.1, float(option("--seconds","10")))
	var clock := float(option("--clock","384" if "--night" in args else "45"))
	seed(key)
	spawn_ms.clear()
	if "--hd" in args:
		await AsterDisplay.apply(root, AsterDisplay.Mode.WINDOWED,Vector2i(1920,1080))
		root.content_scale_size = Vector2i(1920,1080)
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	elif "--target-viewport" in args:
		if "--compact" in args:
			await create_timer(.8).timeout
			await AsterDisplay.apply(root, AsterDisplay.Mode.WINDOWED, Vector2i(1152, 648))
			root.borderless = true
			root.position = DisplayServer.screen_get_usable_rect(AsterDisplay.screen_id(root)).position
		else:
			await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, PROFILE_SIZE)
		root.content_scale_size = PROFILE_SIZE
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		print("ASTER DISPLAY mode=", root.mode, " size=", root.size, " screen=", AsterDisplay.screen_pixels(AsterDisplay.screen_id(root)))
	var mixed := "--mixed-beetles" in args
	directory = option("--capture-dir",OS.get_temp_dir())
	if "--capture-dir" in args:
		DirAccess.make_dir_recursive_absolute(directory)
	AsterSettings.graphics_quality = int(option("--graphics","2"))
	var overrides := {}
	for prop in ["scale","upscale","aa","ao","reflections","lighting","shadows","texture","effects","particles","models"]:
		var flag: String = "--render-scale" if prop == "scale" else "--"+prop
		if flag in args:
			overrides[StringName(prop)] = int(option(flag,"0"))
	AsterSettings.graphics_overrides = AsterGraphics.valid_overrides(overrides)
	var requested := int(option("--stress-count","-1"))
	var setup_start := Time.get_ticks_usec()
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	if mixed and not natural:
		game.balance.drone_initial_count = game.balance.drone_limit
		game.balance.engineer_initial_count = game.balance.engineer_limit
	if not natural:
		game.balance.first_storm_delay = Vector2(3600.0, 3600.0)
	if "--stress-count" in args:
		# This is a ground quota, never the total population. Check the
		# director's effective cap below, including when using an old PCK.
		game.balance.active_limit = requested
	var max_all := "--all-turret-upgrades" in arguments
	if max_all or "--max-turrets" in arguments:
		var mounts := [13, 4, 7, 4]
		if "--legacy-garrison" in args or "--peak24" in args:
			mounts = [10, 3 if "--legacy-garrison" in args else 4, 4, 4]
		game.balance.initial_turrets = PackedInt32Array(mounts)
	if empty and not max_all and "--max-turrets" not in args:
		game.balance.initial_turrets = PackedInt32Array([0,0,0,0])
	root.add_child(game)
	var audio_profile: RefCounted
	if "--audio-profile" in args:
		audio_profile = load(option("--audio-profile", "")).new()
		audio_profile.setup(game, key, true)
	# Isolate the observer from keyboard and mouse events in this test process.
	# Keep player physics, weapons, damage, HUD and focus notifications live.
	if "--swarm" in args or siege:
		for action in [&"forward", &"left", &"back", &"right", &"crouch", &"jump", &"sprint", &"fire", &"aim"]:
			InputMap.action_erase_events(action)
		game.set_process_unhandled_input(false)
	map_ms = (Time.get_ticks_usec()-setup_start)/1000.0
	var build_start := Time.get_ticks_usec()
	if "--barrage" in arguments:
		for site: AsterTurretSite in game.turret_sites:
			if site.type == AsterTurretTuning.Type.DREADNOUGHT:
				site.begin()
				site.repair(game.balance.construction_work[site.type])
	if max_all or "--max-turrets" in arguments:
		var families: Array = game.turret_tunings if max_all else [game.turret_tuning]
		for tuning: AsterTurretTuning in families:
			for path in range(tuning.path_count()):
				if path == AsterTurretTuning.Path.SPECIAL_AMMO:
					continue
				for level in range(tuning.level_cap(path)):
					tuning.apply_upgrade(path)
		for mount: AsterTurret in game.turrets:
			mount.rounds = mount.capacity()
	if max_all or "--special-ammo" in arguments:
		for tuning: AsterTurretTuning in game.turret_tunings:
			tuning.apply_upgrade(AsterTurretTuning.Path.SPECIAL_AMMO)
	if "--equipment" in arguments:
		if "enhanced" in game.player.rifle_tuning:
			game.player.weapons.enhance(game.player.weapons.primary)
		for tuning: AsterTuning in [game.player.rifle_tuning, game.player.repair_tuning]:
			for path in range(tuning.path_count()):
				for level in range(tuning.level_cap(path)):
					tuning.apply_upgrade(path)
	var assault: AsterAssault = game.assault
	var ground_count := assault.ground_cap()
	if "--stress-count" in args and (requested < 1 or requested != ground_count):
		printerr("FAIL requested ground ", requested, ", got ", ground_count)
		return
	build_ms = (Time.get_ticks_usec()-build_start)/1000.0
	seed(key)
	assault._rng.seed = key
	assault._flyer_rng.seed = key+1
	assault._special_rng.seed = key+2
	assault._next_super_tank = assault._special_rng.randf_range(game.balance.super_tank_first.x,game.balance.super_tank_first.y)
	game.daylight._weather_rng.seed = key+3
	game.dust._rng.seed = key+4
	game.bug_movement_audio._rng.seed = key+5
	game.machine_audio._rng.seed = key+6
	current_scene = game
	assault.set_physics_process(false)
	game.daylight.set_clock(clock)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
	if "--target-viewport" in args and not root.has_focus():
		root.grab_focus()
	await create_timer(0.8).timeout
	if "--target-viewport" in arguments and "--hd" not in args:
		var buffers: Dictionary = game.daylight.render_sample.last
		if buffers.get("viewport") != PROFILE_SIZE:
			printerr("ASTER RENDER expected GPU viewport ", PROFILE_SIZE, ", actual ", buffers)
			quit(1)
			return
		print("ASTER GPU BUFFERS ", buffers)
	if ("--swarm" in args or siege) and not root.has_focus():
		# Never refocus a measured window. Allow activation before building the formation.
		root.grab_focus()
		for attempt in 30:
			await RenderingServer.frame_post_draw
			if root.has_focus():
				break
	if "--no-capture" not in arguments:
		await _capture("aster-preparation")
	if not natural:
		if "horde" in game.assault:
			game.assault.get("horde").schedule(INF,key)
		game.assault.elapsed = game.balance.assault_ramp_time
		game.core.hp = 30000
		game.core.max_hp = 30000
		for section: AsterStructure in game.walls:
			section.hp = 30000
			section.max_hp = 30000
	var player: AsterPlayer = game.player
	if not game.turrets.is_empty():
		var turret: AsterTurret = game.turrets[0]
		player.global_position = turret.global_position - turret.facing * 1.60 + Vector3(1.05, 0.05, 0)
	player.rotation.y = PI + 0.25
	player.eye.rotation.x = -0.19
	if march:
		# Stand on the front platform. No extra mounts, invulnerability or clock ramp.
		player.global_position = Vector3(-14.59697,2.4,17.30684)
		player.rotation.y = PI + .028
		player.eye.rotation.x = .015
		# setup_weather draws once before the harness installs its seed.
		var delay: Vector2 = game.balance.first_storm_delay
		game.daylight._storm_wait = game.daylight._weather_rng.randf_range(delay.x,delay.y)
		game.daylight._clear_duration = game.daylight._storm_wait
		_march_units.clear()
		_march_events.clear()
		_march_shots = 0
	if "--start-view" in args:
		player.global_position = game.SPAWN
		player.rotation.y = 0.0
		player.eye.rotation.x = 0.0
	if "--binocular-cycle" in args:
		await _binocular_cycle()
		return
	if "--binocular" in args:
		_set_binoculars(player, int(option("--magnification","4")))
	if "--command-room" in args:
		player.global_position = AsterCommandLift.CENTER + Vector3(0, .06, 2.9)
		player.rotation.y = PI
		player.eye.rotation.x = -.028
	if "--camera" in args:
		var v := option("--camera","").split_floats(",")
		if v.size() != 5:
			quit(2)
			return
		player.global_position = Vector3(v[0],v[1],v[2])
		player.rotation.y = v[3]
		player.eye.rotation.x = v[4]
	if "--still" in args or "--placement" in args:
		seed(key)
	var count_by_kind := PackedInt32Array()
	count_by_kind.resize(AsterBug.KIND_SLOTS)
	const LANES := 18
	for index in range(0 if natural or empty else assault.active_cap()):
		var flying := index >= ground_count
		var slot := index - ground_count if flying else index
		var lane := slot % LANES
		var row := floori(float(slot) / LANES)
		var angle := lerpf(-0.99, 0.99, (lane + 0.5) / LANES)
		var radius := 15.8 + row * 4.1 + randf_range(-0.62, 0.62)
		var at := Vector3(
			sin(angle) * radius + randf_range(-0.40, 0.40),
			5.6 + row * 0.9 if flying else 0.06,
			AsterTerrain.FRONT_Z + cos(angle) * radius * 0.84 + 4.35)
		var kind := AsterBug.Kind.FLYER if flying else AsterBug.Kind.GROUND
		if mixed:
			if flying:
				kind = MIXED_AIR[slot % MIXED_AIR.size()]
			elif slot == ground_count - 1:
				kind = Kind.SUPER_TANK
			else:
				kind = MIXED_GROUND[slot % MIXED_GROUND.size()]
		# The close FX grid sits below the rear AA positions. Keep the
		# same 40 fliers, with one on each flank at cruise height.
		if "--fx-arsenal" in args and kind == Kind.FLYER and slot in [0,1]:
			at = Vector3(-32. if slot==0 else 34.,game.balance.flyer_cruise_height,38.)
		if "--two-groups" in args and kind == Kind.TANK and count_by_kind[kind] < 2:
			# Put two of the existing tanks into distinct sectors reachable
			# from the command roof. They move and take damage normally.
			at.x = -12.0 if count_by_kind[kind] == 0 else 22.0
			at.z = 72.0
			at.y = AsterTerrain.surface_height(at.x, at.z) + .06
		var spawn_start := Time.get_ticks_usec()
		var bug := assault.spawn_enemy(at, kind)
		if not bug or bug.kind != kind:
			printerr("FAIL missing or wrong species at slot ", index)
			return
		if count_by_kind[kind] == 0:
			spawn_ms.append([kind,(Time.get_ticks_usec()-spawn_start)/1000.0])
		# Decouple the synthetic animation phase from allocation IDs.
		bug._phase = float((key+index*17)%37)
		bug._stride_phase = fmod(bug._phase*.27,1.0)
		bug._sight_left = fmod(bug._phase,7.0)*.018
		if bug is AsterFlyingBug:
			bug._turn_side = -1.0 if index%2 == 0 else 1.0
		bug.hp = maxf(100000.0, bug.hp) if mixed else 10000.0
		count_by_kind[bug.kind] += 1
	var fixture := {}
	if "--swarm" in args or siege:
		var actual := PackedInt32Array()
		actual.resize(AsterBug.KIND_SLOTS)
		var airborne := 0
		for live: AsterBug in assault.enemies:
			if live.hp >= 100000.0:
				actual[live.kind] += 1
				airborne += int(live is AsterFlyingBug)
		var ground := assault.enemies.size() - airborne
		var mounts := [0,0,0,0]
		for mount: AsterTurret in game.turrets:
			mounts[mount.tuning.type] += 1
		fixture = {"units":Array(actual), "ground":ground, "air":airborne, "mounts":mounts,
			"t5":game.dreadnoughts.size(), "drones":game.ammo_fleet.drones.size(),
			"engineers":game.engineering.robots.size(), "cap":[ground_count,assault.flyer_cap()],
			"arch":Engine.get_architecture_name(), "version":Engine.get_version_info().string,
			"driver":RenderingServer.get_current_rendering_driver_name(),
			"renderer":RenderingServer.get_current_rendering_method(),
			"gpu":RenderingServer.get_video_adapter_name(), "quality":AsterSettings.graphics_quality,
			"audio":AudioServer.call("get_driver_name") if AudioServer.has_method("get_driver_name") else "",
			"time_scale":Engine.time_scale, "hz":Engine.physics_ticks_per_second}
		# This historical mix intentionally spawns nine types. Check
		# every included type and still compare the complete roster.
		var complete := true
		for species in MIXED_GROUND + MIXED_AIR + [Kind.SUPER_TANK]:
			complete = complete and actual[species] > 0
		if not siege and (not mixed or actual != count_by_kind or not complete or ground != requested or airborne != 40 or assault.flyer_count != airborne or assault.flyer_cap() != airborne):
			printerr("FAIL swarm composition ",fixture)
			return
	if mixed:
		print("ASTER MIXED ", count_by_kind)
		print("ASTER CAPACITY starting_enemies=", assault.enemies.size(),
			" | turrets=", game.turrets.size(), " | artillery=", game.dreadnoughts.size(),
			" | drone_slots=", game.balance.drone_initial_count, " | engineer_slots=", game.balance.engineer_initial_count,
			" | vsync=", DisplayServer.window_get_vsync_mode())
	if not natural:
		game.player.hp = 30000
	if "--engage-logistics" in arguments:
		for index in mini(game.ammo_fleet.drones.size(), game.turrets.size()):
			var mount: AsterTurret = game.turrets[index]
			mount.rounds = mini(mount.rounds, roundi(mount.capacity() * 0.25))
			game.ammo_fleet.drones[index].dispatch(mount)
		for index in game.engineering.robots.size():
			var wall: AsterStructure = game.walls[index]
			wall.hp *= 0.75
	assault.set_physics_process(not empty)
	game.daylight.set_clock(clock)
	if "--storm" in args:
		game.daylight._storm_wait = 0.0
		game.balance.storm_duration = Vector2(50,50)
	if "--front-matrix" in args:
		# Stop immediately before the same next physics step for all lenses.
		var stop := Engine.get_physics_frames()+int(option("--stop-tick","95"))
		while Engine.get_physics_frames() < stop:
			await physics_frame
		game.process_mode = Node.PROCESS_MODE_DISABLED
		for emitter in game.find_children("*","GPUParticles3D",true,false):
			emitter.speed_scale = 0.0
		var hud_mode: int = game.hud.process_mode
		for power in option("--front-zooms","1,4,16").split(","):
			var zoom := int(power)
			game.hud.process_mode = hud_mode
			if zoom > 1:
				_set_binoculars(player,zoom)
			for draw in 10:
				await RenderingServer.frame_post_draw
			game.hud.process_mode = Node.PROCESS_MODE_DISABLED
			var state := _state()
			print("ASTER FRONT ",JSON.stringify({"zoom":zoom,"fov":player.eye.fov,"eye":state.eye,
				"look":str(-player.eye.global_basis.z),"units":state.units,"near":state.near,
				"shots":_shots(),"clock":state.clock,"mask":game.hud._binocular_mask.visible,
				"buffers":game.daylight.render_sample.last,"center":state.center}))
			var factors := option("--isolate","base,mask,base")
			await _isolate(factors,float(option("--slice","1.65")),zoom)
		return
	if "--still" in args:
		# Timed rendering-only comparison from the same unadvanced formation.
		game.process_mode = Node.PROCESS_MODE_DISABLED
	if "--scale-gallery" in args and "--still" in args:
		await _scale_gallery()
		return
	if "--capture-set" not in args:
		if march:
			physics_frame.connect(_march_tick)
		else:
			await create_timer(warmup).timeout
	if "--no-capture" not in args:
		await _capture("aster-sandstorm" if "--storm" in args else "aster-combat")

	if "--first-use" in args:
		await _first_use()
		return
	if "--isolate" in args:
		await _isolate(option("--isolate","base"),float(option("--slice","1.65")))
		return
	if "--frozen" in args:
		game.process_mode = Node.PROCESS_MODE_DISABLED
	if "--capture-set" in args:
		await _gallery()
		return
	if "--shelter" in args:
		await _shelter()
	var arsenal: RefCounted
	if "--fx-arsenal" in args:
		arsenal = load(option("--fx-arsenal", "")).new()
		arsenal.start(game)
	if audio_profile:
		audio_profile.start()
	var firing_test := "--fx-fire" in args
	if firing_test:
		Input.action_press("fire")
	var starting_ammo: int = player.magazine + player.reserve
	focus_losses = 0
	var focused := root.has_focus()
	var installed := _mount_totals()
	var before := _shots()
	var samples := [_state()]
	var next_sample := 1.0
	var ticks := Engine.get_physics_frames()
	var tick_counts := PackedInt32Array()
	var last_tick := ticks
	var times := PackedFloat64Array()
	var metrics := Vector3.ZERO
	var work := "--works" in args
	var events := []
	var work_site: AsterTurretSite
	if work:
		for candidate: AsterTurretSite in game.turret_sites:
			if candidate.can_order() and is_instance_valid(candidate.wall) and not candidate.wall.is_gate:
				work_site = candidate
				break
		if not work_site:
			printerr("FAIL no supported construction work_site")
			quit(2)
			return
	var burst := "--attrition" in args
	var since := Time.get_ticks_usec()
	var previous := since
	while previous - since < seconds * 1e6:
		await RenderingServer.frame_post_draw
		var current := Time.get_ticks_usec()
		times.append((current - previous) / 1000.0)
		previous = current
		metrics += _render_counts()
		var tick := Engine.get_physics_frames()
		if firing_test and current - since >= 4000000 and not Input.is_action_pressed("aim"):
			Input.action_press("aim")
		tick_counts.append(tick-last_tick)
		last_tick = tick
		if work and events.size() < 5 and current - since >= (2 + 10 * events.size()) * 1000000:
			var start := Time.get_ticks_usec()
			var ok := true
			match events.size():
				0: ok = work_site.begin()
				1:
					if work_site.building:
						work_site.repair(game.balance.construction_work[work_site.type])
					ok = is_instance_valid(work_site.turret)
				2:
					work_site.wall.damage(work_site.wall.max_hp, INF)
					ok = work_site.turret.rebuilding
				3:
					work_site.wall.repair(work_site.wall.max_hp)
					ok = work_site.wall.hp == work_site.wall.max_hp and not work_site.wall.restoring
				4:
					work_site.turret.repair(work_site.turret.max_hp)
					ok = work_site.wall.blocking and work_site.turret.visible and not work_site.turret.rebuilding
			events.append([events.size(),times.size(),(Time.get_ticks_usec()-start)/1000.0,ok])
			if not ok:
				printerr("FAIL construction cycle ",events)
				quit(2)
				return
		if burst and current - since >= 1000000:
			burst = false
			# One controlled pulse. All subsequent spawns use the director.
			for victim: AsterBug in assault.enemies.duplicate():
				if is_instance_valid(victim) and victim.hp > 0.0:
					victim.damage(1e8, victim.hit_point(), Vector3.UP, 1e6, -1, true)
		if current - since >= next_sample * 1e6:
			samples.append(_state())
			next_sample += 1.0
		if game.lost:
			break
	var total := (previous - since) / 1e6
	var shots := _shots()
	for i in shots.size():
		shots[i] -= before[i]
	var per_mount := _mount_totals()
	for id in per_mount:
		per_mount[id] -= installed.get(id, 0)
	var frame_count := times.size()
	for event in events:
		var frame: int = event[1]
		event.append(times[frame])
	if march:
		physics_frame.disconnect(_march_tick)
	var frame_ms := times.duplicate()
	times.sort()
	var result := _summary(times, total, metrics/frame_count)
	if not fixture.is_empty():
		result["fixture"] = fixture
	if firing_test:
		result["operator_rounds"] = starting_ammo - player.magazine - player.reserve
		Input.action_release("fire")
		Input.action_release("aim")
	if arsenal:
		result["operator_events"] = arsenal.finish()
	result["focused"] = focused and root.has_focus() and focus_losses == 0
	result["window_mode"] = root.mode
	result["screen"] = AsterDisplay.screen_pixels(AsterDisplay.screen_id(root))
	result["frame_ms"] = frame_ms
	result["tick_counts"] = tick_counts
	if march:
		result["march"] = _march_events
	if work:
		result["events"] = events
	result.merge({"shots":shots, "per_mount":per_mount, "seed":key, "run":run_index, "samples":samples,
		"ticks":Engine.get_physics_frames()-ticks, "start":before, "end":_state(),
		"warmup":warmup, "args":Array(args), "display":str(root.size), "gpu_buffers":game.daylight.render_sample.last,
		"map_ms":map_ms, "spawn_ms":spawn_ms, "build_ms":build_ms, "lost":game.lost,
		"vsync":DisplayServer.window_get_vsync_mode(), "max_fps":Engine.max_fps})
	if audio_profile:
		audio_profile.finish()
	print("ASTER RESULT ",JSON.stringify(result))
	if "--capture-tuning" in args:
		for page in AsterTuningPanel.Page.values():
			_open_page(page)
			await _capture("terminal-%d" % page)
			game.set_tuning(false)
	if "--sweep" in args:
		await _sweep()
	if "--lod" in args:
		await _measure_lod()

func _first_use() -> void:
	# Synchronous construction call and first frames are different costs.
	# Start without any installed families. Never fold this into steady FPS.
	var seen := {}
	var records := []
	var player: AsterPlayer = game.player
	player.global_position = Vector3(0, .3, 35)
	player.rotation.y = PI
	player.eye.rotation.x = -.10
	await create_timer(.5).timeout
	for site: AsterTurretSite in game.turret_sites:
		if seen.has(site.type) or not site.can_order():
			continue
		seen[site.type] = true
		await RenderingServer.frame_post_draw
		var t := Time.get_ticks_usec()
		var ordered := site.begin()
		if "--assembly" in args:
			records.append(await _cost("order%d" % (site.type + 1), t))
			t = Time.get_ticks_usec()
		var built := ordered and site.repair(game.balance.construction_work[site.type])
		if not built:
			printerr("FAIL construction ",site.type)
		records.append(await _cost("T%d" % (site.type + 1), t))
	if seen.size() != 5:
		printerr("FAIL first-use requires --empty without prebuilt turrets")
	var point := Vector3(0,AsterTerrain.surface_height(0, 43),43)
	for effect in ["rocket","barrage","kamikaze"]:
		await RenderingServer.frame_post_draw
		var t := Time.get_ticks_usec()
		match effect:
			"rocket": game.effects.rocket_impact(point,Vector3.UP,3.0)
			"barrage": game.effects.barrage_impact(point,Vector3.UP,5.0)
			"kamikaze": game.effects.kamikaze_impact(point,3.0)
		records.append(await _cost(effect, t))
	print("ASTER FIRST ",JSON.stringify(records))

func _cost(label: String, start: int) -> Dictionary:
	var call_ms := (Time.get_ticks_usec() - start) / 1000.0
	var worst := 0.0
	for frame in 36:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		worst = maxf(worst,(now-start)/1000.0)
		start = now
	return {"event":label, "call_ms":call_ms, "max_ms":worst}

func _open_page(page: int) -> void:
	var player: AsterPlayer = game.player
	var target: Vector3
	if page == AsterTuningPanel.Page.MAP:
		player.global_position = Vector3(16.64, 16.19, 2.4)
		target = game.command_lift.room.table.global_position
	else:
		var station: Node3D = game.terminals[page]
		player.global_position = Vector3(station.global_position.x, AsterCommandLift.FLOOR_Y + .06,
			station.global_position.z) + station.global_basis.z * 1.85
		target = station.to_global(Vector3(0, 1.05, .32))
	var direction := player.eye.global_position.direction_to(target)
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(direction.y)
	game.set_tuning(true, page)
	if not game.tuning_open:
		printerr("FAIL terminal ",page)

func _shelter() -> void:
	var player: AsterPlayer = game.player
	for inside in [false,true,false]:
		player.global_position = AsterCommandLift.CENTER + Vector3(0,.06,2.9) if inside else Vector3(0,1.8,53)
		player.rotation.y = PI
		player.eye.rotation.x = -.028
		await create_timer(.8).timeout
		var cycle: AsterDaylight = game.daylight
		print("ASTER SHELTER ",player.eye.global_position, " protected=", cycle.sheltered,
			" blend=",cycle._shelter_blend," strength=",cycle.storm_strength)
		if cycle.sheltered != inside or cycle.storm_strength < .99 or absf(cycle._shelter_blend - float(inside)) > .01:
			printerr("FAIL shelter ",inside)
		await _capture("shelter" if inside else "outside")

func _set_binoculars(player: AsterPlayer, magnification := 4) -> void:
	# Use the same angle on both packs, independently of the equip state.
	player.set_tool(AsterPlayer.BINOCULAR_SLOT)
	player._binocular_step = AsterPlayer.BINOCULAR_ZOOMS.find(magnification)
	assert(player._binocular_step >= 0)
	player._update_binocular_fov()

func _binocular_cycle() -> void:
	var player: AsterPlayer = game.player
	player.set_physics_process(false)
	player.global_position = Vector3(0, AsterTerrain.surface_height(0, 61) + .08, 61)
	player.rotation.y = PI
	player.eye.rotation.x = .082
	for index in AsterPlayer.BINOCULAR_ZOOMS.size():
		var zoom: int = AsterPlayer.BINOCULAR_ZOOMS[index]
		_set_binoculars(player, zoom)
		await create_timer(.30).timeout
		var ratio := tan(deg_to_rad(player.resting_fov() * .5)) / tan(deg_to_rad(player.eye.fov * .5))
		if not is_equal_approx(ratio, float(zoom)) or game.hud._binocular_mask.visible != (zoom > 1):
			printerr("FAIL binoculars ", zoom)
		print("ASTER OPTICS ", zoom, " ", player.eye.fov, " ", game.hud._weapon.text)
		await _capture("optics-%d" % zoom)

func _scale_gallery() -> void:
	# Time the same frozen encounter for every scaler. Capture images outside the window.
	var player: AsterPlayer = game.player
	var position := player.global_position
	var rotation := player.rotation
	var tilt := player.eye.rotation
	var folder := directory
	game.hud.hide()
	var selected := int(option("--only-scale","0"))
	for scale in [100,90,85,80,75,70]:
		if selected != 0 and scale != selected:
			continue
		var modes := AsterGraphics.upscalers(scale)
		for mode in [0,4,5,2,3]:
			if mode not in modes:
				continue
			directory = folder.path_join("%d-%d" % [scale,mode])
			DirAccess.make_dir_recursive_absolute(directory)
			AsterSettings.graphics_overrides = AsterGraphics.valid_overrides({&"scale":scale, &"upscale":mode})
			game.apply_graphics()
			player.set_tool(1)
			player.global_position = position
			player.rotation = rotation
			player.eye.rotation = tilt
			for i in 32:
				await RenderingServer.frame_post_draw
			var buffers: Dictionary = game.daylight.render_sample.last
			print("ASTER SCALE ",scale," ",mode," ",buffers)
			if buffers.upscale != mode or buffers.internal != Vector2i(3440*scale/100,1440*scale/100):
				printerr("FAIL unexpected internal buffers ",buffers)
				return
			var times := PackedFloat64Array()
			var counts := Vector3.ZERO
			var start := Time.get_ticks_usec()
			var before := start
			for i in 120:
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				times.append((now-before)/1000.0)
				counts += _render_counts()
				before = now
			times.sort()
			var stats := _summary(times,(before-start)/1e6,counts/times.size())
			stats.merge({"scale":scale, "mode":mode, "active":game.assault.enemies.size(),
				"internal":str(buffers.internal), "viewport":str(buffers.viewport), "aa":buffers.aa})
			print("ASTER STILL SCALE ",JSON.stringify(stats))
			await _capture("assault")
			player.global_position = Vector3(0, AsterTerrain.surface_height(0,61)+.08, 61)
			player.eye.rotation.x = .035
			for i in 32:
				player.rotation.y = PI - .31 + i*.01
				await RenderingServer.frame_post_draw
				if i in [19,20]:
					await _capture("pan-%d" % i)
			_set_binoculars(player)
			for i in 32:
				await RenderingServer.frame_post_draw
			await _capture("zoom")

func _sweep() -> void:
	# Captures are deliberately taken outside the timing window.
	var player: AsterPlayer = game.player
	# Clear the parapet before inspecting distant edges through binoculars.
	player.global_position = Vector3(0, AsterTerrain.surface_height(0, 61) + .08, 61)
	player.rotation.y = PI - .378
	player.eye.rotation.x = .035
	await create_timer(.5).timeout
	var start := player.rotation.y
	for i in 64:
		player.rotation.y = start + i * .006
		await RenderingServer.frame_post_draw
		if i in [24,26,63]:
			await _capture("pan-%d" % i)
	_set_binoculars(player)
	await create_timer(.5).timeout
	await _capture("zoom")

func _render_counts() -> Vector3:
	return Vector3(
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))


func _mount_totals() -> Dictionary:
	var counts := {}
	for mount in game.turrets + game.dreadnoughts:
		counts[String(mount.name)] = mount.shots_fired
	return counts

func _shots() -> Array:
	var shots := [0,0,0,0,0]
	for mount: AsterTurret in game.turrets:
		shots[mount.tuning.type] += mount.shots_fired
	for gun: AsterDreadnought in game.dreadnoughts:
		shots[4] += gun.shots_fired
	return shots

func _state() -> Dictionary:
	var drones := 0
	var workers := 0
	var units := PackedInt32Array()
	units.resize(AsterBug.KIND_SLOTS)
	var states := {}
	var ranges := [0,0,0,0]
	var near := 0
	var center := Vector3.ZERO
	for bug: AsterBug in game.assault.enemies:
		units[bug.kind] += 1
		states[bug.state] = states.get(bug.state,0)+1
		var distance := bug.global_position.distance_squared_to(game.player.global_position)
		ranges[0 if distance < 3600 else 1 if distance < 22500 else 2 if distance < 90000 else 3] += 1
		center += bug.global_position
		if bug.global_position.distance_squared_to(game.player.global_position) < 60*60:
			near += 1
	for drone: AsterAmmoDrone in game.ammo_fleet.drones:
		drones += int(drone.flight != AsterAmmoDrone.Flight.PARKED)
	for robot: AsterEngineer in game.engineering.robots:
		workers += int(robot.assignment != null)
	var view := root.get_viewport_rid()
	return {"at":Time.get_ticks_msec(), "active":game.assault.enemies.size(),"near":near, "units":Array(units),
		"states":states,"ranges":ranges,"look":str(-game.player.eye.global_basis.z),"fov":game.player.eye.fov,
		"yaw":game.player.rotation.y, "pitch":game.player.eye.rotation.x - game.player._view_kick,
		"kick":game.player._view_kick,
		"center":str(center/maxi(1,game.assault.enemies.size())), "eye":str(game.player.eye.global_position),
		"turrets":game.turrets.size(), "battery":game.dreadnoughts.size(),
		"drones":drones,"engineers":workers,"fill":game.warehouse.fill_fraction(),"stock":Array(game.warehouse._stock),
		"clock":game.daylight.elapsed,"storm":game.daylight.storm_strength,"kills":game.kills,
		"physics_ms":1000*Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS),
		"process_ms":1000*Performance.get_monitor(Performance.TIME_PROCESS),
		"setup_ms":RenderingServer.get_frame_setup_time_cpu(),
		"view_cpu":RenderingServer.viewport_get_measured_render_time_cpu(view),
		"view_gpu":RenderingServer.viewport_get_measured_render_time_gpu(view),
		"objects":Performance.get_monitor(Performance.OBJECT_COUNT),
		"nodes":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"orphans":Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		"static_mib":Performance.get_monitor(Performance.MEMORY_STATIC) / MIB,
		"renderer_mib":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / MIB,
		"texture_mib":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / MIB,
		"buffer_mib":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / MIB,
		"audio_latency":Performance.get_monitor(Performance.AUDIO_OUTPUT_LATENCY)}

func _summary(times: PackedFloat64Array, total: float, counts: Vector3) -> Dictionary:
	var n := times.size()
	var k := ceili(n * .01)
	var slow := 0.0
	for index in range(n-k,n):
		slow += times[index]
	var r := {"frames":n,"seconds":total,"fps":n/total,"ms":1000*total/n,
		"median":(times[(n-1)>>1]+times[n>>1])*.5,"p95":times[ceili(.95*n)-1],
		"p99":times[ceili(.99*n)-1],"low":1000*k/slow,"max":times[n-1],
		"draws":counts.x,"primitives":counts.y,"rendered":counts.z}
	for threshold in [16.67,33.33,50.0]:
		r["over_"+str(threshold)] = 100.0 * (n-times.bsearch(threshold,false)) / n
	return r

func _measure_lod() -> void:
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.far = game.player.eye.far
	camera.fov = game.player.eye.fov
	camera.position = Vector3(35.0, 24.0, 57.0)
	camera.look_at(Vector3(0, 2.8, 1.0))
	camera.make_current()
	await _lod_sample("normal")
	root.debug_draw = Viewport.DEBUG_DRAW_DISABLE_LOD
	await _lod_sample("disabled")
	root.debug_draw = Viewport.DEBUG_DRAW_DISABLED
	camera.queue_free()

func _lod_sample(mode: String) -> void:
	for index in range(45):
		await RenderingServer.frame_post_draw
	var counts := Vector3.ZERO
	var since := Time.get_ticks_usec()
	const FRAMES := 70
	for index in range(FRAMES):
		await RenderingServer.frame_post_draw
		counts += _render_counts()
	counts /= FRAMES
	var frame_ms := (Time.get_ticks_usec() - since) / (1000.0 * FRAMES)
	print("ASTER LOD %s | avg_ms=%.3f | draw_calls=%.1f | primitives=%.0f" % [mode, frame_ms, counts.x, counts.y])

func _capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var graphic := root.get_texture().get_image()
	var path := directory.path_join(label + ".png")
	var status := graphic.save_png(path)
	print("ASTER CAPTURE ", path, " ", graphic.get_size(), " ", status)

# The paused comparison never contributes frames to the live benchmark.
func _isolate(names: String, seconds: float, zoom := 0) -> void:
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var sky: AsterDaylight = game.daylight
	var env := sky._environment
	var groups := {}
	for name in ["Ground", "Cliffs", "Scree", "MotherHive", "RedCanyonFortress"]:
		var part := game.find_child(name, true, false) as Node3D
		if part:
			groups[name] = [part]
	groups.bugs = game.assault.enemies
	groups.mounts = game.turrets + game.dreadnoughts
	groups.effects = [game.dust, game.bug_fx, game.effects, game.ballistics]
	groups.hud = [game.hud]
	groups.mask = [game.hud._binocular_mask]
	groups.dynamic = []
	groups.fixtures = sky._fixtures
	for lamp in game.find_children("*","Light3D",true,false):
		if lamp not in sky._fixtures and not lamp is DirectionalLight3D and lamp.is_visible_in_tree():
			groups.dynamic.append(lamp)
	groups.residue = []
	for child in game.effects.get_children():
		if child is MeshInstance3D and child.material_override == game.effects._residue:
			groups.residue.append(child)
	groups.dust = [game.dust]
	groups.particles = [game.bug_fx]
	groups.tracers = [game.ballistics]
	groups.flashes = game.effects._gun_lights + game.effects._muzzles + game.effects._gun_jets
	groups.fumes = []
	for puff in game.effects._fumes:
		groups.fumes.append(puff.sprite)
	groups.blasts = []
	for blast in game.effects._blasts:
		groups.blasts.append_array([blast.plate, blast.plume, blast.embers, blast.light, blast.wave])
	groups.sun = [sky._sun]
	groups.bounce = [sky._moon_bounce]
	groups.beams = []
	groups.lamps = []
	groups.floods = []
	groups.wings = []
	groups.bug_shadows = []
	for lamp in sky._fixtures:
		if lamp.has_meta(&"red_canyon_shaft"):
			groups.beams.append(lamp.get_meta(&"red_canyon_shaft"))
			groups.floods.append(lamp)
		else:
			groups.lamps.append(lamp)
	groups.backfaces = []
	groups.frustum = []
	var frustum: Array[Plane] = game.player.eye.get_frustum()
	for lamp in sky._fixtures:
		if lamp is SpotLight3D and not lamp.has_meta(&"red_canyon_shaft"):
			for plane in frustum:
				var cosine := clampf(plane.normal.dot(lamp.global_basis.z),-1.,1.)
				var extent: float = lamp.spot_range*maxf(0,cos(maxf(0,acos(cosine)-deg_to_rad(lamp.spot_angle))))
				if plane.distance_to(lamp.global_position) > extent+.01:
					groups.frustum.append(lamp)
					break
	for bug in game.assault.enemies:
		for part in bug.find_children("*","MeshInstance3D",true,false):
			var mat: StandardMaterial3D = part.mesh.surface_get_material(0) if part.mesh != null else null
			if mat and mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and mat.cull_mode == BaseMaterial3D.CULL_DISABLED and mat not in groups.backfaces:
				groups.backfaces.append(mat)
			if "wing" in part.name.to_lower():
				groups.wings.append(part)
			if part.cast_shadow:
				groups.bug_shadows.append(part)
	var switches := {
		"ssr":[env,"ssr_enabled",false],
		"ssao":[env,"ssao_enabled",false], "glow":[env,"glow_enabled",false],
		"fog":[env,"fog_enabled",false], "sky":[env,"background_mode",Environment.BG_COLOR],
		"scatter":[env,"fog_sun_scatter",0.0], "cascades":[sky._sun,"shadow_enabled",false],
		"single":[sky._sun,"directional_shadow_mode",DirectionalLight3D.SHADOW_ORTHOGONAL],
		"smaa":[root,"screen_space_aa",Viewport.SCREEN_SPACE_AA_DISABLED],
		"lod":[root,"debug_draw",Viewport.DEBUG_DRAW_DISABLE_LOD],
	}
	var records := []
	var trial = null
	if "--material-test" in args:
		trial = load(option("--material-test","")).new()
		trial.prepare(game.effects._residue)
	# Live sources can re-show a pooled sprite every tick. Silence their
	# rendering at frame_pre_draw, after all updates, and preserve simulation.
	var saved := {}
	var active_layer := [""]
	var suppress := func() -> void:
		var layer: String = active_layer[0]
		if layer.is_empty():
			return
		for item in groups.get(layer, []):
			if is_instance_valid(item) and item.visible:
				saved[item] = true
				item.visible = false
	var restore_live := func() -> void:
		for item in saved:
			if is_instance_valid(item):
				item.visible = true
		saved.clear()
	RenderingServer.frame_pre_draw.connect(suppress)
	RenderingServer.frame_post_draw.connect(restore_live)
	focus_losses = 0
	var isolate_focus := root.has_focus()
	for label in names.split(",",false):
		var restore := []
		if label.begins_with("mark_") and trial != null:
			trial.apply(label)
		elif switches.has(label):
			var op: Array = switches[label]
			restore.append([op[0],op[1],op[0].get(op[1])])
			op[0].set(op[1],op[2])
		elif label == "backfaces":
			for mat: StandardMaterial3D in groups.backfaces:
				restore.append([mat,"cull_mode",mat.cull_mode])
				mat.cull_mode = BaseMaterial3D.CULL_BACK
		elif label == "local":
			for light in sky._fixtures:
				if light.shadow_enabled:
					restore.append([light, "shadow_enabled", true])
					light.shadow_enabled = false
		elif label in ["effects", "flashes", "fumes", "tracers", "blasts", "particles", "dust"]:
			active_layer[0] = label
			if label == "effects":
				for actor in groups.mounts + [game.player]:
					if actor.has_method("set_fire_fx_visible"):
						actor.set_fire_fx_visible(false)
		elif groups.has(label):
			for item in groups[label]:
				if item == null:
					continue
				var prop := "cast_shadow" if label == "bug_shadows" else "visible"
				restore.append([item,prop,item.get(prop)])
				item.set(prop,0 if label == "bug_shadows" else false)
		elif label != "base":
			push_error("Unknown isolation: " + label)
			quit(2)
			return
		if label == "mask" and game.hud._binocular_mask.visible:
			push_error("Mask still active")
		for i in (10 if zoom else 20):
			await RenderingServer.frame_post_draw
		var since := Time.get_ticks_usec()
		var count := 0
		var counts := Vector3.ZERO
		while Time.get_ticks_usec()-since < seconds * 1e6:
			await RenderingServer.frame_post_draw
			count += 1
			counts += _render_counts()
		var ms := (Time.get_ticks_usec()-since) / (1000.0*count)
		records.append([label, restore.size(), ms, counts.x/count, counts.y/count, counts.z/count])
		if trial != null:
			print("ASTER MATERIAL ",JSON.stringify(records.back()))
			await _capture("%02d-%s" % [records.size(),label])
			trial.restore()
		active_layer[0] = ""
		if label == "effects":
			for actor in groups.mounts + [game.player]:
				if actor.has_method("set_fire_fx_visible"):
					actor.set_fire_fx_visible(true)
		for change in restore:
			change[0].set(change[1],change[2])
	RenderingServer.frame_pre_draw.disconnect(suppress)
	RenderingServer.frame_post_draw.disconnect(restore_live)
	print("ASTER FOCUS ",isolate_focus and root.has_focus() and focus_losses == 0)
	print("ASTER ISOLATE ",JSON.stringify(records))
	if zoom and "--coverage-script" in args:
		var coverage = load(option("--coverage-script","")).new()
		await coverage.capture(game,groups,directory,zoom)

func _gallery() -> void:
	# Poses, time and camera are fixed for comparisons, including close views.
	game.process_mode = Node.PROCESS_MODE_DISABLED
	game.hud.hide()
	game.player.visible = false
	var view := Camera3D.new()
	root.add_child(view)
	view.far = game.player.eye.far
	view.make_current()
	for i in game.assault.enemies.size():
		var bug: AsterBug = game.assault.enemies[i]
		bug._phase = float(i%11)
		bug._stride_phase = (i%9)/9.0
		bug._update_pose(1./60)
	var views := [
		["front", Vector3(-14.59697,3.978656,17.30684), Vector3(-9,2,43), 72],
		["lamps",Vector3(2.2,12.3,53),Vector3(3.25,8,12.1),54],
		["court",Vector3(0,8.57,.196),Vector3(-10,9,-3),65],
		["bridge",Vector3(14.03,17.73,2.50),Vector3(19,17.30,8.35),70],
		["glass",Vector3(13.02,17.39,10.48),Vector3(13,13.50,30),61],
		["valley",Vector3(-3.2,2.2,61),Vector3(0,17,561),64],
		["zoom",Vector3(-3.2,2.2,61),Vector3(0,23,685),11],
	]
	for phase in ["light","dark","storm"]:
		game.daylight.storm_strength = 1.0 if phase=="storm" else 0.0
		game.daylight.set_clock(384.0 if phase=="dark" else 75.0)
		for shot in views:
			view.position = shot[1]
			view.look_at(shot[2])
			view.fov = shot[3]
			if phase == "storm":
				game.daylight.sheltered = game.dust._covered(AABB(view.position, Vector3(.3,.3,.3)))
				game.daylight._shelter_blend = float(game.daylight.sheltered)
				game.daylight._update_fog_start()
			for i in 12:
				await RenderingServer.frame_post_draw
			await _capture(phase+"-"+shot[0])
	game.daylight.storm_strength = 0.0
	game.daylight.set_clock(75.0)
	# The formation above stays intact in the overview. For close-ups keep
	# neighbouring bodies out of the optical path, including the super tank.
	for actor: AsterBug in game.assault.enemies:
		actor.hide()
	var done := {}
	for bug: AsterBug in game.assault.enemies:
		if done.has(bug.kind):
			continue
		done[bug.kind] = true
		bug.global_position = Vector3(0, AsterTerrain.surface_height(0,42) + (2.5 if bug.is_airborne() else .04), 42)
		bug.rotation.y = 0
		bug.show()
		view.fov = 43
		view.position = bug.hit_point() + Vector3(.84,.55,-1)
		view.look_at(bug.hit_point())
		var bounds := AABB(view.to_local(bug.hit_point()), Vector3.ZERO)
		var inverse := view.global_transform.affine_inverse()
		for part: MeshInstance3D in bug.find_children("*","MeshInstance3D",true,false):
			if part.is_visible_in_tree() and part.mesh:
				bounds = bounds.merge((inverse * part.global_transform) * part.get_aabb())
		var radius := maxf(bounds.size.y, bounds.size.x * root.size.y / root.size.x) * .59
		var distance := bounds.size.z * .5 + radius / tan(deg_to_rad(view.fov) * .5)
		view.position = view.to_global(bounds.get_center() + Vector3.BACK * distance)
		for i in 5:
			await RenderingServer.frame_post_draw
		await _capture("kind-%d" % bug.kind)
		bug.hide()
	if "--full-gallery" in args:
		for actor: AsterBug in game.assault.enemies:
			actor.show()
		view.fov = 64
		view.position = Vector3(1,11,39)
		view.look_at(Vector3(0,7,9))
		await _capture("base")
		for i in 5:
			var mount: Node3D
			if i == 4:
				mount = game.dreadnoughts[0]
			else:
				for unit: AsterTurret in game.turrets:
					if unit.tuning.type == i:
						mount = unit
						break
			view.position = mount.global_position + Vector3(2.6,2.1,2.5) * (2.7 if i == 4 else 1.0)
			view.look_at(mount.global_position + Vector3.UP * (1.3 if i == 4 else .9))
			await _capture("upgrade-%d" % (i+1))
		view.position = Vector3(1,4,30)
		view.look_at(Vector3(0,2,43))
		game.effects._blast_rng.seed = 723
		game.effects._blast_at(Vector3(0,.35,43),Vector3.UP,3.0,true)
		var blast = game.effects._blasts[0]
		for age in [.05,.18,.3,1.8,4.7]:
			blast.age = age
			game.effects._update_blast(blast,view)
			await _capture("impact-%d" % roundi(age*100))
		view.position = Vector3(0,12,31)
		for index in 32:
			view.rotation = Vector3(-.2,index*TAU/32,0)
			await RenderingServer.frame_post_draw
			if index % 4 == 0:
				await _capture("turn-%02d" % index)
	view.queue_free()


# Record exact director steps at state boundaries. No game decisions use this table.
var _march_units := {}
var _march_events := []
var _march_shots := 0

func _march_tick() -> void:
	var elapsed: float = game.assault.elapsed
	for bug: AsterBug in game.assault.enemies:
		var id := bug.get_instance_id()
		var entry: Array = _march_units.get(id,[])
		if entry.is_empty():
			entry = [_march_units.size(),&"",elapsed,false,bug.hp]
			_march_units[id] = entry
		var z := bug.global_position.z
		if entry[1] != bug.state:
			entry[1] = bug.state
			_march_events.append([elapsed,entry[0],bug.kind,bug.state,z,elapsed-entry[2]])
		if not entry[3] and z <= 39.0:
			entry[3] = true
			_march_events.append([elapsed,entry[0],bug.kind,"z39",z,elapsed-entry[2]])
		if entry[4] > 0.0 and bug.hp < entry[4]:
			entry[4] = -1.0
			_march_events.append([elapsed,entry[0],bug.kind,"damage",z,elapsed-entry[2]])
	if not _march_shots:
		for mount: AsterTurret in game.turrets:
			if mount.shots_fired:
				_march_shots = 1
				_march_events.append([elapsed,-1,-1,"first_shot",0,elapsed])
				break
