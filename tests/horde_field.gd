extends SceneTree

# --headless --fixed-fps 60 --script tests/horde_field.gd -- --automated --mode mixed --defense empty --seconds 220 --out res://.tools/tmp/hq7-measure/mixed.json
# Optional --sample 1 --key 71 --limit 500 --background 12 --breach --exact
# --hold is a separate simultaneous-capacity control, never a combat run.
# --native uses --seconds as the measured duration (default 16 s) and
# --native-offset relative to contact (default -9 s). No --fixed-fps.
# Use tests/run_probe.py for process RSS. Give --out a different filename.
const NATIVE_SIZE := Vector2i(3440, 1440)
const HZ := 60
const SKIP := 12
const Kind = AsterBug.Kind
const COVER := AsterArt.SOLID | AsterArt.ACCESS | AsterArt.ENEMY
const EYE := Vector3(0, 9.617962 + AsterPlayer.STAND_EYE, 13.18)
const CUTS := [-24., -8., 8., 24.]
var lines := [400., 200., 100., 60., 27.]
var args := OS.get_cmdline_user_args()
var low := "--native-swarm" in args and "--battle-low" in args
var game: Node
var assault: AsterAssault
var event
var eye: Camera3D
var out := ""
var defense := ""
var mode := ""
var hold := false
var exact := false
var limit := 1500
var wave_size := 1500
var key := 71
var start := 65.
var contact := 240.
var step := 0
var errors := []
var releases := []
var samples := []
var transitions := []
var live := {}
var seen := {}
var state := {}
var peak := 0
var issued := Vector2i.ZERO
var losses := Vector2i.ZERO
var first_number := 0
var observed_bg := {}
var bg_seeded := []
var held := 0
var max_real := 0
var first_full := -1.
var forbidden := []
var events := {}
var locks := {}
var acquisitions := 0
var switches := 0
var wrong_kind := 0
var hmg
var hmg_shots := 0
var intervention := false
var drifts := 0.
var tick_ms := PackedFloat32Array()
var survey_usec := 0
var started := 0
var meta := {}
var sim: Node
var _native := "--native" in OS.get_cmdline_user_args()
var _native_result := {}
var _native_interval := 60
var _focus_losses := 0
var _service := {"assigned_ticks":0, "working_ticks":0, "flight_ticks":0, "deliveries":0}
var _delivered := {}
var _faulted: AsterTurret
var _stranded: AsterAmmoDrone

func _arg(flag: String, fallback: String) -> String:
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	out = _arg("--out", "")
	defense = _arg("--defense", "empty")
	mode = _arg("--mode", "storm" if defense == "heavy" else "mixed")
	key = int(_arg("--key", "71"))
	limit = int(_arg("--limit", "1500"))
	hold = "--hold" in args
	exact = "--exact" in args
	var seconds := float(_arg("--seconds", "16" if _native else "220"))
	var interval := maxi(1, roundi(float(_arg("--sample", "1")) * 60.))
	var extra := int(_arg("--background", "0"))
	if out.is_empty() or "--automated" not in args or Engine.physics_ticks_per_second != 60 or seconds <= 0. or extra < 0 \
			or mode not in ["storm", "mixed"] or defense not in ["empty", "start", "full", "heavy"] or limit not in [500, 1500] \
			or (hold and (defense != "empty" or extra > 0 or "--breach" in args)) or (defense == "heavy" and mode != "storm"):
		printerr("invalid horde_field parameters")
		quit(2)
		return
	if _native:
		var fixed := false
		for arg in OS.get_cmdline_args():
			fixed = fixed or arg.begins_with("--fixed-fps")
		if hold or fixed or DisplayServer.get_name() == "headless" or Engine.time_scale != 1. or not is_finite(seconds):
			printerr("Native frame timing requires a graphics window at 60 Hz without --hold or --fixed-fps")
			quit(2)
			return
	if not out.is_absolute_path():
		out = "res://" + out
	out = ProjectSettings.globalize_path(out)
	var workspace := ProjectSettings.globalize_path("res://.tools/tmp/").trim_suffix("/") + "/"
	if not out.simplify_path().begins_with(workspace) or not out.ends_with(".json"):
		printerr("Choose a JSON destination inside res://.tools/tmp/")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	AsterSettings.config_path = out.get_basename() + ".cfg"
	AsterSettings.graphics_quality = AsterGraphics.Quality.LOW if low else AsterGraphics.Quality.HIGH
	wave_size = preload("res://scripts/swarm_air.gd").trial_size(args) if limit == 1500 else limit
	AsterSettings.horde_size = wave_size
	if _native:
		await _native_setup()
	else:
		root.size = Vector2i(3440, 1440)
		root.content_scale_size = root.size
	seed(key)
	game = preload("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	game.balance.horde_limit = limit
	if defense == "empty":
		game.balance.initial_turrets = PackedInt32Array([0, 0, 0, 0, 0])
		game.balance.engineer_initial_count = 0
	root.add_child(game)
	current_scene = game
	if _native:
		# Preserve programmatic HMG input while ignoring physical key presses.
		for action in [&"forward", &"left", &"back", &"right", &"crouch", &"jump", &"sprint", &"fire", &"aim"]:
			InputMap.action_erase_events(action)
		game.set_process_unhandled_input(false)
		game.dust._rng.seed = key + 5
		game.bug_movement_audio._rng.seed = key + 6
		game.machine_audio._rng.seed = key + 7
	assault = game.assault
	sim = assault.native_match
	if "--native-swarm" in args and (not sim or not sim.active or hold):
		printerr("Live swarm required. Use an unmodified battle clock.")
		quit(2)
		return
	if sim:
		sim._phase.seed = key
		node_added.connect(sim._audit)
		sim.loss.connect(_loss)
	assault.regular_enabled = false
	event = assault.horde
	event.schedule(INF, key)
	assault._rng.seed = key
	assault._flyer_rng.seed = key + 1
	assault._special_rng.seed = key + 2
	game.daylight._weather_rng.seed = key + 3
	game.daylight._storm_wait = 1000.
	game.daylight._clear_duration = 1000.
	eye = Camera3D.new()
	game.add_child(eye)
	eye.global_position = EYE
	eye.rotation = Vector3(-.24, PI, 0)
	eye.fov = game.player.eye.fov
	eye.far = game.player.eye.far
	eye.make_current()
	for i in 180:
		await physics_frame
		if i >= 41 and assault._cave_cursor >= AsterRedCanyon.ground_size():
			break
	if assault._cave_cursor < AsterRedCanyon.ground_size():
		errors.append("cave routes incomplete")
	var warmup := assault.elapsed
	if defense in ["full", "heavy"]:
		game.set_test_funds()
		game.set_test_base()
	if mode == "storm" and defense != "heavy":
		game.player.global_position = Vector3(1.13, 7.02, -9.56)
	if defense == "heavy":
		start = 355.
		contact = 530.
		game.tuning_open = true
		game.terminal_page = AsterTuningPanel.Page.MAP
		if not preload("res://tests/perimeter_fixture.gd").populate(game):
			errors.append("perimeter setup failed")
		game.set_tuning(false)
		hmg = game.player.emplacements[0]
		game.player.global_position = hmg.to_global(Vector3(0, .014, 1.65))
		if not hmg.board():
			errors.append("HMG boarding failed")
		hmg.fault.rng.seed = key + 4
		_background(Kind.SUPER_TANK, Vector3(10, .1, 299))
	# Keep the operator independent of the fixed observation camera.
	eye.make_current()
	for i in extra:
		_background(Kind.GROUND, Vector3(i % 12 * 3. - 16., .1, 610. + floori(i / 12.) * 3.))
	var sequence := 0
	for gun in game.turrets + game.dreadnoughts:
		sequence += 1
		gun.fault.rng.seed = key + 100 + sequence
	for bot in game.engineering.robots + game.ammo_fleet.drones:
		sequence += 1
		bot.sand._rng.seed = key + 200 + sequence
	assault.elapsed = start
	game.daylight._storm_wait = 1000.
	game.daylight._storm_duration = 400.
	game.daylight._storm_left = 400. if mode == "storm" else 0.
	game.daylight.set_clock(start, true)
	lines.append(game.outer_gate.global_position.z)
	if sim:
		event.native_released.connect(_arrival)
	else:
		event.released.connect(_release)
	event.schedule(contact, key)
	meta = {"mode":mode, "defense":defense, "hold":hold, "limit":limit, "wave_size":AsterSettings.horde_size, "key":key, "seconds":seconds,
		"operator":str(game.player.global_position), "operator_hp":game.player.hp, "operator_armor":game.balance.player_armor,
		"warmup":warmup, "jump":start-warmup, "start":start, "contact":contact, "sample":interval / 60.,
		"gates_z":lines, "cuts_x":CUTS, "exact":exact, "camera":str(eye.global_transform), "fov":eye.fov, "far":eye.far,
		"viewport":str(root.get_visible_rect().size), "renderer":DisplayServer.get_name(), "version":Engine.get_version_info().string,
		"debug":OS.is_debug_build(), "cpu":OS.get_processor_name(), "os":OS.get_name(), "profile":AsterSettings.graphics_quality,
		"fps_cap":Engine.max_fps, "audio":AudioServer.get_driver_name(), "pid":OS.get_process_id(), "args":Array(args),
		"sha":_arg("--sha","unknown"), "dirty":_arg("--dirty","unknown"), "initial":_garrison(), "seeded":bg_seeded}
	started = Time.get_ticks_usec()
	if _native:
		await _native_run(seconds, interval)
		# physics_frame runs before the gameplay callbacks. Always close
		# the live ledger after frame_post_draw, even on a survey tick.
		if sim and not samples.is_empty() and samples[-1].step == step:
			samples.pop_back()
		if samples.is_empty() or samples[-1].step != step:
			_sample()
		_finish()
		current_scene = null
		game.queue_free()
		for frame in 6:
			await process_frame
			OS.delay_msec(20)
		quit(int(not errors.is_empty()))
		return
	var prev := started
	var frames := ceili(seconds * 60.)
	while step < frames and not game.lost:
		await physics_frame
		step += 1
		var now := Time.get_ticks_usec()
		tick_ms.append((now - prev) * .001)
		prev = now
		drifts = maxf(drifts, absf(game.daylight.elapsed - assault.elapsed))
		_drive()
		_transition()
		if step % interval == 0:
			_sample()
		if step % 600 == 0:
			print("FIELD ", step, " clock=", assault.elapsed, " issued=", issued, " peak=", peak, " live=", live.size())
		if hold and peak == wave_size:
			break
	if samples.is_empty() or samples[-1].step != step:
		_sample()
	_finish()
	current_scene = null
	game.free()
	for i in 10:
		await process_frame
		OS.delay_msec(20)
	quit(int(not errors.is_empty()))

func _background(kind: AsterBug.Kind, point: Vector3) -> void:
	if sim:
		var path := PackedVector3Array([point, Vector3(point.x, 0, AsterTerrain.FLANK_PASS_Z)])
		if not sim.send_ground(kind, path, 0, Vector2.ZERO, 1.):
			errors.append("native background spawn failed")
		else:
			bg_seeded.append([sim.pool.admissions()[0], Kind.keys()[kind]])
		return
	var actor := assault.spawn_enemy(point, kind)
	if actor == null:
		errors.append("background spawn failed")
		return
	bg_seeded.append([actor.get_instance_id(), Kind.keys()[kind]])

func _pair(v: Vector2i) -> Array:
	return [v.x, v.y]

# Check generation-aware locks in the long fixture only. A round fired on
# the previous step may already have killed its target.
func _check_locks() -> void:
	for gun: AsterTurret in game.turrets:
		var id := gun._swarm_id
		if not id or id == locks.get(gun, 0) or sim.pool.resolve(id) < 0:
			continue
		acquisitions += 1
		switches += int(locks.has(gun))
		locks[gun] = id
		var air: bool = sim.pool.slot_kind(int(id & 0xffffffff) - 1) in sim.ground.air.FLYING
		if gun.tuning.type == AsterTurretTuning.Type.DRAGONFLY and not air:
			wrong_kind += 1
		if gun.tuning.type in [AsterTurretTuning.Type.STINGER, AsterTurretTuning.Type.BULBA] and air:
			wrong_kind += 1

func _drive() -> void:
	if sim and not _native:
		_check_locks()
	if not intervention and assault.elapsed >= contact - 20.:
		intervention = true
		if defense == "heavy":
			for gun: AsterTurret in game.turrets:
				if not gun.rebuilding and gun.hp > 0.:
					gun.fault.attempt(1., 1.)
					gun.fault.feed(0., gun.tuning.type)
					gun.rounds = 0
					events.fault = gun.name
					if _native:
						_faulted = gun
						events.jam_at = assault.elapsed
					break
			if not game.ammo_fleet.drones.is_empty():
				var drone: AsterAmmoDrone = game.ammo_fleet.drones[0]
				drone.sand.force_landing(drone)
				events.down = drone.title
				if _native:
					_stranded = drone
					events.down_at = assault.elapsed
		if "--breach" in args:
			for gun: AsterTurret in game.turrets:
				if is_instance_valid(gun.wall) and not gun.wall.is_gate and gun.wall.blocking:
					gun.wall.damage(1e6, INF)
					events.breach = [gun.wall.title, gun.name, gun.wall.hp, gun.hp]
					break
	if hmg and hmg.occupied and assault.elapsed >= contact - 45.:
		if hmg.fault.severity and hmg.fault.remaining <= 0.:
			hmg.load_from_stock()
		elif hmg.trigger(true):
			hmg_shots += 1

func _transition() -> void:
	var audio: AsterEnvironmentAudio = game.environment_audio
	var next := {"alert":audio._alert, "siren":audio._siren.playing, "intrusion":audio._intrusion,
		"breach":audio._breach.playing, "active":event.active, "finished":event.finished,
		"warning":event.get("_warned"), "alive":game.player.alive, "storm":game.daylight.storm_active()}
	if state != next:
		state = next
		transitions.append([assault.elapsed, next])

func _release(bug: AsterBug) -> void:
	_record(bug.get_instance_id(), bug.kind, bug.global_position, bug is AsterFlyingBug, bug)
	bug.died.connect(_death, CONNECT_ONE_SHOT)

func _arrival(id: int, kind: int) -> void:
	_record(id, kind, sim.pool.role_info(id).home, kind in sim.ground.air.FLYING, null)
	if kind == Kind.GROUND and sim.pool.flight_info(id).held:
		live[id].row.carried = true

func _record(id: int, kind: int, pos: Vector3, air: bool, bug: AsterBug) -> void:
	if seen.has(id):
		errors.append("duplicate event actor")
		return
	if first_number == 0:
		first_number = event.number
		observed_bg = _population()
	if event.number != first_number:
		errors.append("another event entered sample")
	if kind in [Kind.SUPER_TANK, Kind.REAPER, Kind.STARBREAKER]:
		forbidden.append(id)
	issued += Vector2i(0,1) if air else Vector2i(1,0)
	var row := {"id":id, "kind":Kind.keys()[kind], "air":air, "time":assault.elapsed, "step":Engine.get_physics_frames(),
		"origin":[pos.x,pos.y,pos.z], "cross":[], "held":false, "stuck":[], "longest_stop":0., "carried":false}
	live[id] = {"row":row, "last":pos, "since":assault.elapsed, "index":0, "stall":false, "actor":bug}
	seen[id] = true
	releases.append(row)
	peak = maxi(peak, live.size())
	if live.size() == wave_size and first_full < 0.:
		first_full = assault.elapsed

func _death(bug: AsterBug) -> void:
	_loss(bug.get_instance_id(), bug.global_position, bug.killed_by, bug.lethal_area)

func _loss(id: int, point: Vector3, source: Node3D, area: bool) -> void:
	if sim and not event._members.has(id):
		return
	var record: Dictionary = live[id]
	var row: Dictionary = record.row
	_cross(record, point)
	row.death = assault.elapsed
	row.death_x = point.x
	row.area = area
	row.source = str(source.name) if is_instance_valid(source) else ""
	losses += Vector2i(0,1) if row.air else Vector2i(1,0)
	live.erase(id)

func _active() -> int:
	return sim.pending if sim else assault.enemies.size()

func _population() -> Dictionary:
	var counts := {}
	if sim:
		var all: Array = sim.pool.contacts()
		for i in all[0].size():
			if event._members.has(all[0][i]):
				continue
			var key_name: String = Kind.keys()[all[3][i]]
			counts[key_name] = int(counts.get(key_name,0)) + 1
		return counts
	for actor in assault.enemies:
		if actor.horde_number == first_number and first_number > 0:
			continue
		var label: String = Kind.keys()[actor.kind]
		counts[label] = int(counts.get(label, 0)) + 1
	return counts

func _cross(record: Dictionary, pos: Vector3) -> void:
	while record.index < lines.size() and pos.z <= lines[record.index]:
		record.row.cross.append([assault.elapsed, pos.x])
		record.index += 1

func _garrison() -> Dictionary:
	var shots := {}
	var jammed := 0
	var jobs := 0
	var enroute := 0
	var down := 0
	var deliveries := 0
	for gun in game.turrets + game.dreadnoughts:
		shots[str(gun.name)] = gun.shots_fired
		jammed += int(gun.fault.severity != 0)
	for robot: AsterEngineer in game.engineering.robots:
		jobs += int(robot.assignment != null)
		down += int(robot.sand.down)
	for drone: AsterAmmoDrone in game.ammo_fleet.drones:
		enroute += int(drone.flight != AsterAmmoDrone.Flight.PARKED)
		deliveries += drone.flights_completed
		down += int(drone.sand.down)
	return {"shots":shots, "jammed":jammed, "jobs":jobs, "flights":enroute, "down":down,
		"deliveries":deliveries, "mines":game.support.mine_count(), "hmg":hmg_shots, "mounted":game.player.mounted != null}

func _sample() -> void:
	var begin := Time.get_ticks_usec()
	var sectors := []
	for i in CUTS.size() + 1:
		sectors.append({"n":0, "frustum":0, "los":0, "weather":0, "front":0, "min":null, "max":null})
	var distance: float = game.daylight.visual_range(AsterSettings.view_distance, false)
	var world := eye.get_world_3d()
	var width := Vector2(INF, -INF)
	var carry := 0
	var kinds := {}
	var physical := 0
	var snapshot := {}
	var wounded := 0.
	if sim:
		var all: Array = sim.pool.contacts(false, true)
		for i in all[0].size():
			var handle: int = all[0][i]
			wounded += all[4][i] - all[2][i]
			if event._members.has(handle):
				physical += 1
				snapshot[handle] = [all[7][i], all[1][i], all[5][i], all[8][i]]
		if not assault.enemies.is_empty() or sim.actors or sim.bodies or sim.areas or sim.pending != all[0].size() or sim.pending + sim.casualties != sim.departures:
			errors.append("native population or actor leak")
	if first_number > 0:
		for actor in assault.enemies:
			if actor.horde_number == first_number and actor.hp > 0.:
				physical += 1
		max_real = maxi(max_real, physical)
		if physical != live.size() and "roster mismatch" not in errors:
			errors.append("roster mismatch")
	for id in live:
		var record: Dictionary = live[id]
		var actor: AsterBug = record.actor
		var row: Dictionary = record.row
		var pos: Vector3 = snapshot[id][0] if sim else actor.global_position
		var stage: StringName = snapshot[id][3] if sim else actor.state
		if sim and not _native:
			if not row.has("trail"):
				row.trail = []
			# One XZ sample per survey, in centimetres. Keep these out
			# of the frame-timing driver. Include final approach queues.
			row.trail.append([step, roundi(pos.x*100.), roundi(pos.z*100.), stage])
		var sector: Dictionary = sectors[CUTS.bsearch(pos.x, false)]
		sector.n += 1
		kinds[row.kind] = int(kinds.get(row.kind,0)) + 1
		_cross(record, pos)
		if stage == &"carried":
			row.carried = true
			carry += 1
		if hold and not row.held and pos.z < 300.:
			actor.set_physics_process(false)
			row.held = true
			held += 1
		if not row.held and stage in [&"formation", &"incoming", &"front", &"approach", &"launch", &"cruise", &"transport_delivery", &"ram_approach"] and pos.z > 27.:
			if pos.distance_squared_to(record.last) >= 1.:
				record.since = assault.elapsed
				record.last = pos
				record.stall = false
			else:
				row.longest_stop = maxf(row.longest_stop, assault.elapsed - record.since)
				if not record.stall and assault.elapsed - record.since >= 10.:
					record.stall = true
					row.stuck.append([assault.elapsed, stage, pos.x, pos.z])
		else:
			record.since = assault.elapsed
			record.last = pos
			record.stall = false
		if pos.z <= 100. and pos.z >= 27.:
			sector.front += 1
			sector.min = pos.x if sector.min == null else minf(sector.min, pos.x)
			sector.max = pos.x if sector.max == null else maxf(sector.max, pos.x)
			width.x = minf(width.x, pos.x)
			width.y = maxf(width.y, pos.x)
		var aim: Vector3 = snapshot[id][1] if sim else actor.hit_point()
		if not eye.is_position_in_frustum(aim):
			continue
		sector.frustum += 1
		if stage == &"burrowing" or (snapshot[id][2] if sim else not actor._look.is_visible_in_tree()):
			continue
		var hit := AsterBallistics.trace(world, EYE, aim, COVER) if exact else AsterArt.ray(world, EYE, aim, COVER)
		if (hit.is_empty() and not exact) or (hit.get("swarm_id") == id if sim else hit.get("collider") == actor):
			sector.los += 1
			if EYE.distance_squared_to(aim) <= distance * distance:
				sector.weather += 1
	samples.append({"step":step, "time":assault.elapsed, "daylight":game.daylight.elapsed, "dark":game.daylight.dark,
		"storm":game.daylight.storm_strength, "bg":_population(), "plan":_pair(event.plan), "background":_pair(event.background),
		"issued":_pair(event.issued), "living":_pair(event.living), "losses":_pair(event.losses), "number":event.number,
		"real_live":physical, "kinds":kinds, "carried":carry, "held":held, "sectors":sectors, "range":distance,
		"width":width.y-width.x if width.is_finite() else 0., "base":_garrison(), "caps":[assault.ground_cap(),assault.flyer_cap()],
		"physics_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.,
		"objects":Performance.get_monitor(Performance.OBJECT_COUNT), "orphans":Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)})
	if sim:
		samples[-1].merge({"flight":sim.pool.flight_totals(), "view":sim.pool.view_metrics(), "core":game.core.hp, "gate":game.outer_gate.hp,
			"locks":acquisitions, "switches":switches, "wrong_kind":wrong_kind,
			"hp_lost":sim.ground.lost_hp + wounded, "shots_hit":sim.native_hits,"kills":game.kills, "losses_total":sim.casualties,
			"active_total":sim.pending,"unawarded":sim.ground.air.casualties, "inside":sim.pool.population()[2]})
	survey_usec += Time.get_ticks_usec() - begin

func _finish() -> void:
	if sim:
		var contacts: Array = sim.pool.contacts(false, true)
		for i in contacts[0].size():
			var handle: int = contacts[0][i]
			if live.has(handle):
				var mode_name: String = contacts[8][i]
				live[handle].row.end = [mode_name,contacts[7][i].x,contacts[7][i].z]
		node_added.disconnect(sim._audit)
	for id in live:
		if sim:
			continue
		var actor: AsterBug = live[id].actor
		live[id].row.end = [actor.state,actor.global_position.x,actor.global_position.z]
	if wrong_kind:
		errors.append("invalid target class")
	if drifts > .02:
		errors.append("assault/daylight clock drift")
	if limit == 1500 and first_number:
		var size := wave_size
		var air := 0 if mode == "storm" else roundi(size / 3.)
		var expected := Vector2i(size - air, air)
		if event.plan != expected or event.issued != issued or event.losses != losses or event.living != issued-losses:
			errors.append("event ledger mismatch")
		if issued.x > expected.x or issued.y > expected.y or ((event.finished or hold) and issued != expected):
			errors.append("wrong release count")
	if limit == 1500 and not _native and not hold and not game.lost and assault.elapsed >= contact + game.balance.horde_duration:
		if not event.finished or issued != event.plan:
			errors.append("incomplete event after release deadline")
	if not forbidden.is_empty():
		errors.append("excluded species issued")
	if limit == 1500 and assault.elapsed >= contact and first_number == 0:
		errors.append("no event at contact")
	if hold and (peak != wave_size or max_real != wave_size or losses != Vector2i.ZERO):
		errors.append("no full live roster")
	if _native:
		var atlas: Image = game.dust.history._image
		if atlas != null:
			var pixels := atlas.get_data()
			events.history = {"bytes":pixels.size(), "nonzero_bytes":pixels.size()-pixels.count(0), "sand":game.dust.history.deposited}
	var data := {"reason":game.loss_reason, "meta":meta, "peak":peak, "peak_sampled":max_real, "first_full":first_full, "forbidden":forbidden, "observed_background":observed_bg, "losses":_pair(losses), "issued":_pair(issued),
		"steps":step, "wall_s":(Time.get_ticks_usec()-started)*1e-6, "survey_s":survey_usec*1e-6, "max_drift":drifts,
		"events":events, "lost":game.lost, "finished":event.finished, "eta":event.last_eta if is_finite(event.last_eta) else null,
		"samples":samples, "tick_ms":Array(tick_ms), "releases":releases, "transitions":transitions, "errors":errors}
	if _native:
		data.native = _native_result
	var file := FileAccess.open(out,FileAccess.WRITE)
	if not file:
		errors.append("cannot open JSON")
		return
	file.store_string(JSON.stringify(data))
	file.close()
	print("FIELD DONE ", out, " peak=", peak, " issued=", issued, " errors=", errors)

# Native clocks are read after the draw. Keep the physics observer on the
# 60 Hz simulation, including every skipped-render tick of the approach.
func _native_setup() -> void:
	await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, NATIVE_SIZE)
	if "--native-swarm" in args:
		AsterSettings.vsync = false
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.content_scale_size = NATIVE_SIZE
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	AsterSettings.graphics_overrides = AsterGraphics.valid_overrides({&"scale":55 if low else 100})
	Engine.max_fps = 0
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	root.focus_exited.connect(func(): _focus_losses += 1)

func _native_display() -> Dictionary:
	var buffers: Dictionary = game.daylight.render_sample.last if game.daylight.render_sample else {}
	var size := Vector2i(root.get_texture().get_size())
	var target: Vector2i = buffers.get("viewport", Vector2i.ZERO)
	var internal: Vector2i = buffers.get("internal", Vector2i.ZERO)
	var expected := Vector2i(1892, 792) if low else NATIVE_SIZE
	var quality := AsterGraphics.Quality.LOW if low else AsterGraphics.Quality.HIGH
	var valid := size == NATIVE_SIZE and target == NATIVE_SIZE and internal == expected \
		and is_equal_approx(root.scaling_3d_scale, .55 if low else 1.) and AsterSettings.graphics_quality == quality \
		and root.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN] and root.size == NATIVE_SIZE \
		and root.get_camera_3d() == eye and eye.global_position.is_equal_approx(EYE)
	return {"valid":valid, "screen":_pair(AsterDisplay.screen_pixels(AsterDisplay.screen_id(root))),
		"window":_pair(root.size), "mode":root.mode, "texture":_pair(size), "scale":root.scaling_3d_scale,
		"viewport":_pair(target), "internal":_pair(internal), "upscale":buffers.get("upscale"), "aa":buffers.get("aa"),
		"vsync":DisplayServer.window_get_vsync_mode(), "cap":Engine.max_fps, "camera":str(eye.global_transform),
		"hz":Engine.physics_ticks_per_second, "time_scale":Engine.time_scale,
		"max_steps":Engine.max_physics_steps_per_frame, "render_loop":RenderingServer.render_loop_enabled}

func _native_tick() -> void:
	step += 1
	drifts = maxf(drifts, absf(game.daylight.elapsed - assault.elapsed))
	_drive()
	_transition()
	if step % _native_interval == 0:
		_sample()
	if step % 1200 == 0:
		print("FIELD warmup/measurement ", step, " clock=", assault.elapsed, " issued=", issued, " live=", live.size())
	if is_instance_valid(_faulted) and _faulted.fault.severity == 0:
		events.jam_cleared_at = assault.elapsed
		_faulted = null
	if is_instance_valid(_stranded) and not _stranded.sand.down:
		events.drone_recovered_at = assault.elapsed
		_stranded = null
	# Working is the result of an actual work() call, not an assignment.
	for robot: AsterEngineer in game.engineering.robots:
		_service.assigned_ticks += int(is_instance_valid(robot.assignment))
		_service.working_ticks += int(robot.working and robot.hp > 0. and not robot.sand.down)
	for drone: AsterAmmoDrone in game.ammo_fleet.drones:
		_service.flight_ticks += int(drone.flight != AsterAmmoDrone.Flight.PARKED and not drone.sand.down)
		var id := drone.get_instance_id()
		var done := drone.flights_completed
		_service.deliveries += maxi(0, done - int(_delivered.get(id, 0)))
		_delivered[id] = done

func _native_state() -> Dictionary:
	var payloads := {}
	var groups := {}
	for gun in game.turrets + game.dreadnoughts:
		payloads[str(gun.name)] = gun.tuning.payload()
		groups[str(gun.name)] = gun.tuning.type
	return {"clock":assault.elapsed, "daylight":game.daylight.elapsed, "night":game.daylight.dark,
		"storm":game.daylight.storm_strength, "alive":game.player.alive, "hp":game.player.hp, "base":_garrison(),
		"service":_service.duplicate(), "engineers":game.engineering.robots.size(), "couriers":game.ammo_fleet.drones.size(),
		"types":groups, "payloads":payloads, "issued":_pair(issued), "event_live":live.size(),
		"active":_active(), "flyers":assault.flyer_count, "background":_population()}

func _native_monitors() -> Dictionary:
	var rid := root.get_viewport_rid()
	var cpu := RenderingServer.viewport_get_measured_render_time_cpu(rid)
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(rid)
	var memory := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
	var physics := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.
	return {"at_us":Time.get_ticks_usec(), "clock":assault.elapsed, "active":_active(),
		"cpu_ms":cpu if cpu > 0. else null, "gpu_ms":gpu if gpu > 0. else null,
		"physics_ms":physics if physics > 0. else null,
		"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"renderer_mib":memory / 1048576. if memory > 0 else null}

func _native_sensor_stats(monitors: Array) -> Dictionary:
	var stats := {}
	for key_name in ["cpu_ms", "gpu_ms", "physics_ms", "renderer_mib", "draw_calls"]:
		var values := PackedFloat64Array()
		for sensor in monitors:
			if sensor[key_name] != null:
				values.append(sensor[key_name])
		if values.is_empty():
			stats[key_name] = null
			continue
		values.sort()
		var mid := values.size() >> 1
		var median := values[mid] if values.size() % 2 else .5 * (values[mid-1] + values[mid])
		stats[key_name] = {"median":median, "max":values[-1], "n":values.size()}
	return stats

func _native_counts(before: Dictionary, after: Dictionary) -> Dictionary:
	var shots := 0
	var fired := 0
	var special := 0
	var mounts := {}
	var tiers := [0,0,0,0,0]
	for id in after.base.shots:
		var delta := int(after.base.shots[id]) - int(before.base.shots.get(id, 0))
		mounts[id] = delta
		shots += delta
		fired += int(delta > 0)
		tiers[after.types[id]] += delta
		if after.payloads[id] != AsterTurretTuning.Payload.STANDARD:
			special += delta
	var duty := {}
	for field in after.service:
		duty[field] = after.service[field] - before.service[field]
	return {"shots":shots, "fired":fired, "special":special, "by_tier":tiers, "by_mount":mounts,
		"hmg":after.base.hmg - before.base.hmg, "service":duty}

func _native_distribution(intervals: PackedFloat64Array) -> Dictionary:
	intervals.sort()
	var n := intervals.size()
	var tail := ceili(.01 * n)
	var slow_sum := 0.
	for i in tail:
		slow_sum += intervals[n - i - 1]
	var a := 0
	var b := 0
	var c := 0
	for ms in intervals:
		a += int(ms > 33.)
		b += int(ms > 50.)
		c += int(ms > 100.)
	return {"low_1pct":1000. * tail / slow_sum, "p95_ms":intervals[ceili(.95 * n) - 1],
		"p99_ms":intervals[ceili(.99 * n) - 1], "max_ms":intervals[-1], "over_33":a, "over_50":b, "over_100":c}

func _native_run(seconds: float, interval: int) -> void:
	var offset := float(_arg("--native-offset", "-9"))
	var approach := contact + offset
	_native_interval = interval
	paused = true
	if not root.has_focus():
		root.grab_focus()
	for frame in 30:
		await RenderingServer.frame_post_draw
	var setup := _native_display()
	_native_result = {"setup":setup, "planned":[approach, approach + seconds],
		"arch":Engine.get_architecture_name(), "host_memory":OS.get_memory_info(),
		"renderer":RenderingServer.get_current_rendering_method(), "driver":RenderingServer.get_current_rendering_driver_name(),
		"gpu":RenderingServer.get_video_adapter_name(), "initial":_native_state(), "skip":SKIP, "preroll_s":4.}
	if not setup.valid or approach < start + 7. or not is_finite(approach):
		errors.append("native setup requires a verified 3440x1440 viewport and at least 7 s of approach")
		paused = false
		return
	# The progress layer redraws periodically in the gap. Finish each batch before
	# switching clocks. Raising the tick rate with time_scale keeps delta 1/60.
	var gap_clock := assault.elapsed
	var gap_step := Engine.get_physics_frames()
	var gap_wall := Time.get_ticks_usec()
	var progress := preload("res://tests/probe_progress.gd").new()
	progress.begin(root, assault.elapsed, approach - 4., "Орда в буре" if mode == "storm" else "Смешанная орда")
	RenderingServer.render_loop_enabled = false
	Engine.physics_ticks_per_second = HZ * SKIP
	Engine.time_scale = SKIP
	physics_frame.connect(_native_tick)
	paused = false
	while assault.elapsed < approach - 4. and not game.lost:
		await process_frame
		progress.refresh(assault.elapsed)
	Engine.time_scale = 1.
	Engine.physics_ticks_per_second = HZ
	progress.free()
	DisplayServer.window_set_title("Форпост Астер  ·  Замер боя")
	RenderingServer.render_loop_enabled = true
	var drift := (assault.elapsed - gap_clock) * HZ - (Engine.get_physics_frames() - gap_step)
	_native_result.gap = {"start":gap_clock, "end":assault.elapsed, "tick_error":drift,
		"wall_s":(Time.get_ticks_usec() - gap_wall) * 1e-6}
	print("NATIVE GAP ", JSON.stringify(_native_result.gap))
	if absf(drift) > .01:
		errors.append("warmup physics tick drift")
	if not root.has_focus():
		root.grab_focus()
	while assault.elapsed < approach and not game.lost:
		await RenderingServer.frame_post_draw
	if game.lost:
		errors.append("defeat in native warmup")
	else:
		await _native_window(assault.elapsed + seconds - .00001 if sim else approach + seconds)
	physics_frame.disconnect(_native_tick)

# Two writes outside the measured interval for the external monotonic clock.
func _clock_edge(value: String) -> void:
	if "--clock-edges" in args and not out.is_empty():
		var marker := FileAccess.open(out + ".edge", FileAccess.WRITE)
		if marker:
			marker.store_string(value)
			marker.close()

func _native_window(until: float) -> void:
	if sim:
		sim.role_us.fill(0)
		sim.measured = true
		sim.pool.role_profile(true)
	_clock_edge("start")
	var begin := Time.get_ticks_usec()
	var last := begin
	var before := _native_state()
	var display := _native_display()
	var focused := root.has_focus()
	_focus_losses = 0
	var rows := []
	var intervals := PackedFloat64Array()
	var monitors := [_native_monitors()]
	var frame_tick := Engine.get_physics_frames()
	var first_tick := frame_tick
	var first_survey := survey_usec
	var previous_survey := survey_usec
	var worst := 0.
	var worst_at := 0.
	var peak_lag := 0.
	var peak_active := 0
	var peak_flyers := 0
	var peak_ground := 0
	var peak_live := 0
	var first_sample := samples.size()
	var saved_limit := Engine.max_physics_steps_per_frame
	while assault.elapsed < until and not game.lost:
		if sim:
			Engine.max_physics_steps_per_frame = clampi(roundi((until - assault.elapsed) * HZ), 1, saved_limit)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		var tick := Engine.get_physics_frames()
		var ms := (now - last) * .001
		var total := _active()
		var air := assault.flyer_count
		intervals.append(ms)
		rows.append([roundi(assault.elapsed * 1000.), now-last, tick-frame_tick, total-air, air, live.size(), survey_usec-previous_survey])
		previous_survey = survey_usec
		if ms > worst:
			worst = ms
			worst_at = assault.elapsed
		peak_active = maxi(peak_active, total)
		peak_flyers = maxi(peak_flyers, air)
		peak_ground = maxi(peak_ground, total-air)
		peak_live = maxi(peak_live, live.size())
		peak_lag = maxf(peak_lag, (now - begin) * 1e-6 - (assault.elapsed - float(before.clock)))
		if now - begin >= monitors.size() * 1000000:
			monitors.append(_native_monitors())
		last = now
		frame_tick = tick
	Engine.max_physics_steps_per_frame = saved_limit
	if intervals.is_empty():
		errors.append("no native frames")
		return
	_clock_edge("end")
	var wall := (last - begin) * 1e-6
	var simulated := assault.elapsed - float(before.clock)
	var after := _native_state()
	var end_display := _native_display()
	var counts := _native_counts(before, after)
	var tick_error := simulated * HZ - (frame_tick - first_tick)
	var complete: bool = not game.lost and assault.elapsed >= until
	var valid_focus := focused and root.has_focus() and _focus_losses == 0
	var result := _native_distribution(intervals)
	result.merge({"fps":rows.size() / wall, "frames":rows.size(), "seconds":wall, "sim_s":simulated,
		"begin_us":begin, "end_us":last, "start":before, "end":after, "display":display, "end_display":end_display,
		"focused":valid_focus, "focus_losses":_focus_losses, "complete":complete, "max_at":worst_at,
		"wall_minus_sim_s":wall-simulated, "max_lag_s":peak_lag, "realtime":complete and absf(wall-simulated) <= .2,
		"tick_error":tick_error, "ticks":frame_tick-first_tick, "peak_active":peak_active, "peak_ground":peak_ground,
		"peak_flyers":peak_flyers, "peak_event_live":peak_live, "sample_range":[first_sample,samples.size()],
		"monitors":monitors, "sensor_summary":_native_sensor_stats(monitors), "survey_s":(survey_usec-first_survey) * 1e-6,
		"columns":["clock_ms","dt_us","ticks","ground","air","event_live","survey_us"]})
	result.merge(counts)
	if sim:
		sim.measured = false
		result["swarm_us"] = sim.pool.role_costs()
		sim.pool.role_profile(false)
		# Wall cost of _advance in the real match, from pool decay
		# through reindex. Render and external weapon calls are separate.
		result["advance_us"] = Array(sim.role_us.slice(0, 5))
		result["spacing"] = sim.pool.spacing_counters()
		result["view"] = sim.pool.view_metrics()
		for sample in [display, end_display]:
			if sample.vsync or sample.cap or sample.aa != (0 if low else 6) or sample.upscale != int(low):
				errors.append("wrong profile, AA, render scale, sync or cap")
		if result.swarm_us.steps != result.ticks or result.ticks != roundi(float(_arg("--seconds", "16")) * HZ):
			errors.append("swarm and physics clocks differ")
	if not valid_focus or not complete or absf(tick_error) > .01:
		errors.append("native focus, timebase or window incomplete")
	if not display.valid or not end_display.valid or Engine.physics_ticks_per_second != HZ or Engine.time_scale != 1.:
		errors.append("native window changed camera, renderer or simulation rate")
	if limit == 1500 and until >= contact and issued != event.plan:
		errors.append("native event was not fully dispatched")
	if defense == "heavy" and until >= contact:
		if not before.night or not after.night or before.storm < .99 or after.storm < .99 \
				or not before.base.mounted or not after.base.mounted or counts.hmg == 0 \
				or not observed_bg.has("SUPER_TANK") or meta.initial.mines == 0 \
				or not events.has("jam_at") or not events.has("down_at") \
				or not before.alive or not after.alive or meta.operator_hp != game.balance.player_hp:
			errors.append("heavy conditions not met")
	if defense in ["full", "heavy"] and until >= contact:
		if before.types.size() != game.turret_sites.size() or AsterTurretTuning.Payload.STANDARD in before.payloads.values():
			errors.append("incomplete garrison or missing special ammunition")
	if mode == "mixed" and (before.storm > 0. or after.storm > 0.):
		errors.append("unexpected weather in mixed window")
	print("ASTER RESULT ", JSON.stringify(result))
	_native_result.window = result
	_native_result.frames = rows
