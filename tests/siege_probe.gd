extends SceneTree

# Normal match by default. Separate --garrison fixture installs all 21 mounts and both T-5s.
# No upgrades, warmup, manual actions, enemy overrides or pre-filled mobs in either case.
# Run with --fixed-fps 60 --script ... -- --automated --seed 723 --seconds 300
const GAME := preload("res://scenes/outpost.tscn")
const SIZE := Vector2i(3440,1440)
const EYE := Vector3(-14.59697,3.978513,17.30684)
const SHOTS := [165,170,175,180,185,190,195,200,210,220,240]
const GARRISON := [10,3,4,4]
const HZ := 60
const STRIDE := 15

var game: Node
var assault: AsterAssault
var view := (Basis(Vector3.UP,PI+.028) * Basis(Vector3.RIGHT,.015)).transposed()
var units := {}
var step := 0
var storm := false
var breaches := 0
var first_shot := -1
var args := OS.get_cmdline_user_args()
var garrison := "--garrison" in args

func option(flag: String, fallback: String) -> String:
	return args[args.find(flag)+1] if flag in args else fallback

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var key := int(option("--seed","723"))
	var duration := int(option("--seconds","300"))
	var directory := option("--capture-dir","")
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
	if garrison:
		game.balance = game.balance.duplicate()
		game.balance.initial_turrets = PackedInt32Array(GARRISON)
	root.add_child(game)
	if garrison:
		for site: AsterTurretSite in game.turret_sites:
			if site.type == AsterTurretTuning.Type.DREADNOUGHT:
				site.begin()
				site.repair(game.balance.construction_work[site.type])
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
	for wall: AsterStructure in game.walls:
		wall.destroyed.connect(func(_wall: AsterStructure) -> void: breaches += 1)
	var mounts := [0,0,0,0]
	for mount: AsterTurret in game.turrets:
		mounts[mount.tuning.type] += 1
	print("SIEGE setup ", JSON.stringify({"seed":key,"seconds":duration,"mounts":mounts,"t5":game.dreadnoughts.size(),
		"garrison":garrison,"cap":[assault.ground_cap(),assault.flyer_cap()],"fov":game.player.eye.fov,"capture":directory,"hz":HZ,"stride":STRIDE}))
	var expected := GARRISON if garrison else [6,0,1,0]
	if mounts != expected or game.dreadnoughts.size() != (2 if garrison else 0) or assault.ground_cap()!=80 or assault.flyer_cap()!=40:
		quit(1)
		return
	while true:
		await physics_frame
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
		if directory and step % HZ == 0 and step/HZ in SHOTS:
			# After a breach the player may fall or respawn. Render only this
			# snapshot from the original observation point, then restore the
			# live camera before advancing physics. Never move the player.
			var camera: Camera3D = game.player.eye
			var saved := camera.transform
			camera.global_transform = Transform3D(view.transposed(), EYE)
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
		"reason":game.loss_reason,"first_shot":first_shot,"units":units.size()}))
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
		entry.threshold = p.z - AsterRedCanyon.CAVE_THROAT_DEPTH
		units[id] = entry
		bug.died.connect(_death.bind(entry))
	if entry.hit < 0 and bug.hp < entry.hp:
		if onset and entry.air:
			entry.weather = step
		elif bug.hp > 0. or bug.awards_kill:
			entry.hit = step
		entry.hp = bug.hp
	if entry.exit < 0 and not entry.air and p.z <= entry.threshold:
		entry.exit = step
		entry.x_exit = p.x
	if entry.mid < 0 and p.z <= 300.:
		entry.mid = step
		entry.x_mid = p.x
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

func _in_band(bug: AsterBug) -> bool:
	var p := bug.global_position
	return p.z >= 25. and p.z <= 77. and absf(p.x) <= 55. and bug.state not in [&"carried",&"transport_fall"]

func _visible(target: Vector3) -> bool:
	var local := view * (target - EYE)
	var height := -local.z * tan(deg_to_rad(game.balance.hip_fov * .5))
	var limit := minf(game.player.eye.far,game.daylight._environment.fog_depth_end)
	return absf(local.y) <= height and absf(local.x) <= height * SIZE.aspect() and local.length() <= limit \
		and AsterArt.ray(game.get_world_3d(),EYE,target,AsterArt.SOLID).is_empty()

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
	for bug in assault.enemies:
		var air := bug is AsterFlyingBug
		if bug.global_position.distance_squared_to(game.player.global_position) <= 3600.:
			near[int(air)] += 1
		if air:
			continue
		var entry: Dictionary = units[bug.get_instance_id()]
		if entry.cave >= 0 and entry.exit < 0:
			mouths[entry.cave] = mouths.get(entry.cave,0) + 1
		if _in_band(bug):
			band.append(bug.global_position.x)
			if _visible(bug.hit_point()):
				seen.append(bug.global_position.x)
	var shots := [0,0,0,0]
	var rounds := [0,0,0,0]
	var turret_loss := 0.
	for mount: AsterTurret in game.turrets:
		shots[mount.tuning.type] += mount.shots_fired
		rounds[mount.tuning.type] += mount.rounds
		turret_loss += mount.max_hp - mount.hp
	if garrison:
		var salvos := 0
		for gun: AsterDreadnought in game.dreadnoughts:
			salvos += gun.shots_fired
		shots.append(salvos)
	var wall_loss := 0.
	var down := 0
	for wall: AsterStructure in game.walls:
		wall_loss += wall.max_hp - wall.hp
		down += int(wall.hp <= 0.)
	var air := assault.flyer_count
	return {"t":step,"storm":storm,"dark":game.daylight.dark,"ground":assault.enemies.size()-air,"air":air,
		"goal_g":assault.target_population(80),"goal_a":assault.target_population(40,true),
		"near_g":near[0],"near_a":near[1],"band":band.size(),"visible":seen.size(),"raw":_group(band),"group":_group(seen),
		"mouth":mouths.values().max() if mouths else 0,"breaches":breaches,"down":down,"wall":wall_loss,"turret":turret_loss,
		"core":game.core.hp,"points":game.points,"kills":game.kills,"bo":game.combat_points,"ko":game.command_points,
		"shots":shots,"rounds":rounds,"stock":Array(game.warehouse._stock)}
