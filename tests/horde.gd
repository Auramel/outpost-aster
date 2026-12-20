extends SceneTree

# --headless --fixed-fps 60 --script tests/horde.gd -- --automated
# Add --march for the complete approach from the hive without defenders.
# Add --air for a gate observer and two airborne waves at a 14-minute contact.
# Add --cost instead to time audio selection, blast submission and a single mass kill.
# Use --siren with stereo CoreAudio, real time (omit --fixed-fps) and the headless display driver.
const GAME := preload("res://scenes/outpost.tscn")
const Kind := AsterBug.Kind
const SEED := 723
const CONTACT := 150.0

var game: Node
var assault: AsterAssault
var failures := 0
var checks := 0
var last_release := -1.0
var staggered := true
var screened := true
var allowed := true
var origins := {}
var last_ground := 0.0
var first_air := INF
var air_lanes := Vector2.ZERO

func _initialize() -> void:
	_run.call_deferred()

func _expect(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", label)
	else:
		print("PASS ", label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or Engine.physics_ticks_per_second != 60:
		quit(1)
		return
	var cli := OS.get_cmdline_args()
	var pos := cli.find("--user-data-dir")
	var scratch := cli[pos + 1] if pos >= 0 and pos + 1 < cli.size() else OS.get_temp_dir()
	var config := scratch.path_join("aster-horde-%d-%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()])
	AsterSettings.config_path = config
	if "--march" in args:
		await _march()
	elif "--air" in args:
		await _air()
	elif "--cost" in args:
		await _cost()
	elif "--siren" in args:
		await _siren()
	else:
		await _lifecycle()
		await _weather()
		await _partial_strike()
		await _awards()
	game.free()
	if FileAccess.file_exists(config):
		DirAccess.remove_absolute(config)
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER HORDE checks=", checks, " failures=", failures)
	quit(1 if failures else 0)

func _fresh() -> void:
	if is_instance_valid(game):
		game.free()
	seed(SEED)
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([0, 0, 0, 0])
	root.add_child(game)
	current_scene = game
	assault = game.assault
	game.player.global_position = Vector3(-14.59697, 2.4, 17.30684)
	game.player.rotation.y = PI + .028
	game.player.eye.rotation.x = .015
	game.daylight._storm_wait = 9999.
	game.daylight._clear_duration = 9999.
	assault._timer = INF
	assault._ground_timer = INF
	_expect(assault.horde.contact >= 600. and assault.horde.contact <= 900. and not assault.horde.active,
		"normal first contact scheduled 10–15 minutes from match start")
	assault.horde.schedule(CONTACT, SEED)
	assault.horde.released.connect(_track)
	await _frames(42)

func _frames(count: int) -> void:
	for frame in count:
		await physics_frame

func _air() -> void:
	for existing in [0, 40]:
		await _fresh()
		var horde := assault.horde
		game.player.global_position = Vector3(0, 9.68, 13.18)
		game.player.rotation.y = PI
		game.player.eye.rotation.x = -.24
		horde.schedule(840., SEED)
		await _frames(18)
		for i in existing:
			var survivor := assault.spawn_enemy(Vector3(i * 3. - 60., 25., 300.), Kind.FLYER)
			survivor.set_physics_process(false)
		_expect(assault.flyer_cap() == 40 and assault.flyer_count == existing, "ordinary air quota before the horde")
		last_release = -1.
		first_air = INF
		staggered = true
		screened = true
		allowed = true
		assault.elapsed = horde._air_start
		await _frames(2)
		if existing == 0:
			if assault.enemies.is_empty():
				_expect(false, "first flyer available for the exit sweep")
			else:
				_check_exits(assault.enemies[0] as AsterFlyingBug)
		await _frames(ceili(game.balance.horde_air_window * 60.))
		print("HORDE air eye=", game.player.eye.global_position, " existing=", existing, " live=", assault.flyer_count,
			" launches=", horde.launched.z, " first=", first_air, " last=", last_release)
		_expect(horde.launched.z == 100 - existing and assault.flyer_count == 100,
			"the horde fills only unoccupied air slots")
		_expect(staggered and screened and allowed and last_release < horde._air_start + game.balance.horde_air_window,
			"staggered departures stay hidden from the observer above the gate")
		await _frames(240)
		_expect(assault.enemies.all(func(bug: AsterBug) -> bool: return bug.state != &"launch"),
			"every launch clears the nest")
		assault.elapsed = horde.contact + game.balance.horde_duration
		await _frames(4)
		_expect(assault.flyer_cap() == 40 and assault.flyer_count == 100 \
			and assault.spawn_enemy(Vector3(0, 25, 300), Kind.FLYER) == null,
			"survivors remain above the restored air cap and prevent fresh launches")

func _check_exits(flyer: AsterFlyingBug) -> void:
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	var sweep := PhysicsShapeQueryParameters3D.new()
	sweep.shape = flyer._body_hitbox.shape
	sweep.collision_mask = flyer.collision_mask
	var climb := flyer._nest_top - flyer.global_position
	var clear := 0
	for point: Vector3 in game.nests:
		var inside := point - Vector3.UP * assault.horde.NEST_DEPTH
		sweep.transform = Transform3D(flyer.global_basis, inside) * flyer._body_hitbox.transform
		sweep.motion = Vector3.ZERO
		if not space.intersect_shape(sweep, 1).is_empty():
			continue
		sweep.motion = climb
		var fractions := space.cast_motion(sweep)
		if fractions.size() == 2 and fractions[0] == 1.:
			clear += 1
	print("HORDE nest exits clear=", clear, "/", game.nests.size(), " motion=", climb)
	_expect(clear == 13 and clear == game.nests.size(), "the actual flyer capsule clears every nest exit")

func _siren() -> void:
	await _fresh()
	var rate := int(AudioServer.get_mix_rate())
	print("HORDE audio driver=", AudioServer.get_driver_name(), " mix_rate=", rate)
	if AudioServer.get_driver_name() != "CoreAudio" or AudioServer.get_speaker_mode() != AudioServer.SPEAKER_MODE_STEREO:
		_expect(false, "stereo CoreAudio required")
		return
	var ear: Vector3 = game.outer_gate.global_position + Vector3(0, 1.65, -3.0)
	game.player.set_physics_process(false)
	game.player.eye.make_current()
	game.player.global_position += ear - game.player.eye.global_position
	var audio: AsterEnvironmentAudio = game.environment_audio
	# Isolate the siren without changing the measured source, bus or listener.
	for bed: AsterEnvironmentAudio.Bed in audio._beds.values():
		bed.player.bus = &"Master"
	audio._gust.bus = &"Master"
	var bus := AudioServer.get_bus_index(&"Environment")
	var tap := AudioEffectCapture.new()
	tap.buffer_length = 9.
	AudioServer.add_bus_effect(bus, tap)
	assault.horde._begin()
	assault.horde._register(assault.spawn_enemy(Vector3(0, 0, 400)))
	assault.elapsed = CONTACT - game.balance.horde_warning
	await create_timer(.6).timeout
	print("HORDE gate ear=", ear, " metres=", ear.distance_to(audio._siren.global_position))
	audio._siren.seek(41.0)
	await create_timer(.1).timeout
	_expect(audio._siren.get_playback_position() > 40.0, "capture starts before the recording's loop point")
	var loop := await _signal(tap, 6.15, "gate")
	_expect(loop.x > -60. and loop.y < 0. and audio._siren.get_playback_position() < 7.0,
		"audible gate signal across the loop point, no clipping")
	game.set_paused(true)
	await create_timer(.2).timeout
	var silence := await _signal(tap, .3, "pause")
	_expect(silence.y < -80., "silent while paused")
	game.set_paused(false)
	await create_timer(.2).timeout
	var resumed := await _signal(tap, .3, "resume")
	_expect(resumed.x > -60., "audible again on resume")
	assault.elapsed = CONTACT + game.balance.horde_duration
	await create_timer(.6).timeout
	var end := await _signal(tap, .3, "end")
	_expect(end.y < -80. and tap.get_discarded_frames() == 0, "silent after the horde, capture intact")
	AudioServer.remove_bus_effect(bus, AudioServer.get_bus_effect_count(bus) - 1)

func _signal(tap: AudioEffectCapture, seconds: float, label: String) -> Vector2:
	tap.clear_buffer()
	await create_timer(seconds).timeout
	var samples := tap.get_buffer(tap.get_frames_available())
	_expect(samples.size() > seconds * AudioServer.get_mix_rate() * .95, "complete " + label + " capture")
	var power := 0.
	var peak := 0.
	var quiet := 0
	var longest := 0
	for frame in samples:
		power += frame.length_squared()
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
		quiet = quiet + 1 if frame.length_squared() < 1e-8 else 0
		longest = maxi(longest, quiet)
	if label == "gate":
		_expect(samples.size() > 6. * AudioServer.get_mix_rate() and longest < .01 * AudioServer.get_mix_rate(),
			"no silent gaps of 10 ms or longer across the loop boundary")
	var rms_db := linear_to_db(sqrt(power / (2. * maxi(1, samples.size()))))
	var peak_db := linear_to_db(peak)
	print("HORDE ", label, " frames=", samples.size(), " RMS dBFS=", rms_db, " peak dBFS=", peak_db)
	return Vector2(rms_db, peak_db)

func _track(bug: AsterBug) -> void:
	staggered = staggered and assault.elapsed > last_release
	last_release = assault.elapsed
	screened = screened and assault.screened_from_camera(game.get_world_3d(), game.player.eye.global_position, bug.global_position)
	allowed = allowed and bug.kind in [Kind.GROUND, Kind.SHOOTER, Kind.FLYER]
	if bug is AsterFlyingBug:
		first_air = minf(first_air, assault.elapsed)
		air_lanes.x = minf(air_lanes.x, bug.horde_lane)
		air_lanes.y = maxf(air_lanes.y, bug.horde_lane)
		allowed = allowed and bug.state == &"launch" and not game.daylight.storm_active()
	else:
		last_ground = assault.elapsed
		origins[bug.global_position] = true
		allowed = allowed and bug.state == &"incoming" and bug._confined_entry_points > 0 \
			and bug.march_scale >= AsterBalance.MARCH_SLOW and bug.march_scale <= AsterBalance.MARCH_FAST

func _lifecycle() -> void:
	await _fresh()
	var horde := assault.horde
	_expect(assault.ground_cap() == 125 and assault.flyer_cap() == 40 and assault.active_cap() == 165,
		"ordinary quotas before contact")
	var tank := assault.spawn_enemy(Vector3(0, 0, 100), Kind.TANK)
	tank.set_physics_process(false)
	var blockers: Array[AsterBug] = []
	for path in assault._cave_routes:
		var bug := assault.spawn_enemy(path[0])
		bug.set_physics_process(false)
		blockers.append(bug)
	assault.elapsed = horde._ground_start - 1.
	_expect(not assault._spawn_wave(false), "ground lull suppresses regular departures")
	await _frames(600)
	_expect(horde.active and horde.launched == Vector3i.ZERO and assault.enemies.size() == 13,
		"occupied mouths do not create visible or overlapping spawns")
	_expect(assault.ground_cap() == 400 and assault.flyer_cap() == 100 and assault.active_cap() == 500,
		"temporary event quotas")
	_expect(not game.environment_audio._alert and horde._alarm_at == INF, "blocked exits never start the siren timer")
	var opened := blockers.pop_back() as AsterBug
	var exit := opened.global_position
	opened.damage(1e6)
	game.player.damage(1e6, INF)
	_expect(not horde._available(game.player.eye.global_position + Vector3.BACK * 4.0),
		"the camera still excludes exposed departures during respawn")
	await _frames(120)
	_expect(not game.player.alive and horde.launched.x + horde.launched.y > 0 and origins.size() == 1 and origins.has(exit),
		"available exit continues operating during respawn")
	_expect(not game.environment_audio._alert and horde._alarm_at > assault.elapsed,
		"no siren before two seconds from the first released bug")
	for frame in 120:
		if game.environment_audio._alert:
			break
		await _frames(1)
	_expect(game.environment_audio._alert and absf(assault.elapsed - horde._alarm_at) <= .017,
		"siren starts at first live departure plus two seconds")
	for blocker in blockers:
		blocker.damage(1e6)
	await _frames(840)
	_expect(game.player.alive and horde.launched.x + horde.launched.y <= 387 and assault.enemies.has(tank) and tank.kind == Kind.TANK,
		"the reservation counts existing enemies, does not replace dead blockers and preserves the tank")
	var audio: AsterEnvironmentAudio = game.environment_audio
	var siren := audio._siren
	var clip := siren.stream as AudioStreamWAV
	var pcm := clip.data
	_expect(siren.bus == &"Environment" and siren.global_position == AsterCommandLift.CENTER + Vector3.UP * 4.0 \
		and clip.loop_mode == AudioStreamWAV.LOOP_FORWARD and clip.mix_rate == 48000 and not clip.stereo \
		and clip.loop_begin == 76800 and clip.loop_end == 2121600 and pcm.size() == clip.loop_end * 2 \
		and pcm.decode_s16(pcm.size() - 2) == pcm.decode_s16(clip.loop_begin * 2 - 2),
		"horde recording loops into its original rising tone")
	_expect(siren.playing and audio._alert, "alarm precedes the final HUD countdown")
	assault.elapsed = CONTACT - 30.05
	await _frames(24)
	var warnings := 0
	for event in game.hud._events:
		warnings += int("Орда" in event.text)
	_expect(warnings == 1, "one existing HUD notice 30 seconds before impact")
	_expect(siren.playing and audio._alert and audio._siren_gain == 1.0, "the notice keeps the existing siren")
	var warning_clock := assault.elapsed
	game.set_paused(true)
	for frame in 4:
		await process_frame
	_expect(assault.elapsed == warning_clock and siren.stream_paused, "pause suspends the alarm and the horde")
	game.set_paused(false)
	await _frames(4)
	_expect(siren.playing and not siren.stream_paused and audio.metrics.cues.get(&"horde_siren", 0) == 1,
		"resuming continues the same voice")
	assault.elapsed = CONTACT + 1.
	await _frames(4)
	_expect(siren.playing and audio._alert, "impact keeps the warning active")
	var issued := horde.launched
	var alive := assault.enemies.size()
	assault.elapsed = CONTACT + game.balance.horde_duration
	await _frames(4)
	_expect(not horde.active and horde.number == 1 and horde.contact >= CONTACT + 600. and horde.contact <= CONTACT + 900.,
		"next attack is timed from contact, not from end of cleanup")
	_expect(assault.active_cap() == 165 and assault.enemies.size() == alive and horde.launched == issued \
		and assault.spawn_enemy(Vector3(10, 0, 200)) == null, "survivors above restored cap remain, without extra spawns")
	_expect(not audio._alert and siren.playing and audio._siren_gain < 1., "the end starts a short fade")
	await _frames(20)
	_expect(not siren.playing, "the siren stops even when stragglers remain")
	assault.elapsed = CONTACT + game.balance.horde_duration * 1.5
	var rate := horde.reinforcement_factor(false)
	_expect(rate > .45 and rate < .55, "ordinary quota ramps gradually after impact")
	assault.elapsed = horde._ground_start
	await _frames(10)
	_expect(horde.active and horde.number == 2 and horde.launched.x + horde.launched.y < 10,
		"repeat creates a new finite manifest")
	assault.elapsed = horde.contact - game.balance.horde_warning
	await _frames(24)
	_expect(siren.playing and audio.metrics.cues.get(&"horde_siren", 0) == 2, "next horde reuses the siren")
	game.defeat("Контроль завершения партии")
	_expect(not siren.playing and audio.active_loops == 0, "defeat stops the siren immediately")
	var frozen := assault.elapsed
	var frozen_issue := horde.launched
	await _frames(120)
	_expect(assault.elapsed == frozen and horde.launched == frozen_issue, "defeat stops the director")
	game.restart()
	await process_frame
	await process_frame
	game = current_scene
	assault = game.assault
	_expect(assault.horde.number == 0 and not assault.horde.active and assault.horde.launched == Vector3i.ZERO \
		and assault.elapsed < 1.0 and assault.active_cap() == 165 and not game.environment_audio._siren.playing,
		"restart forgets the previous wave and alarm")

func _weather() -> void:
	await _fresh()
	var horde := assault.horde
	_expect(assault.spawn_enemy(Vector3(0, 25, 300), Kind.FLYER) != null, "one active flyer before the storm")
	assault.elapsed = horde._air_start
	game.daylight._storm_wait = .01
	await _frames(3)
	game.daylight._storm_left = 2.
	await _frames(90)
	_expect(game.daylight.storm_active() and horde.launched.z == 0 and assault.flyer_count == 0 and game.kills == 0 \
		and assault.spawn_enemy(Vector3(8, 25, 300), Kind.FLYER) == null,
		"storm kills the flyer without credit and forbids horde and manual launches")
	await _frames(60)
	_expect(not game.daylight.storm_active() and horde.launched.z > 0 and horde.launched.z <= 6,
		"storm clearance does not release a backlog")
	await _frames(1200)
	_expect(horde.launched.z >= 79 and horde.launched.z <= 81, "missed slots expire")
	var launched := horde.launched
	for bug: AsterBug in assault.enemies.duplicate():
		bug.damage(1e6, Vector3.INF, Vector3.UP, INF)
	await _frames(60)
	_expect(horde.launched == launched and assault.enemies.is_empty(), "mass losses cannot replenish the horde")
	assault.elapsed = CONTACT - game.balance.horde_warning
	await _frames(3)
	_expect(horde._warned and game.hud._events.all(func(event) -> bool: return not "Орда" in event.text) \
		and not game.environment_audio._alert, "no false alert after a complete wipe")

func _partial_strike() -> void:
	await _fresh()
	var horde := assault.horde
	var siren: AudioStreamPlayer3D = game.environment_audio._siren
	var regular := assault.spawn_enemy(Vector3(0, 0, 400))
	horde._begin()
	horde._register(assault.spawn_enemy(Vector3(0, 0, 50)))
	var last := assault.spawn_enemy(Vector3(0, 0, 350))
	horde._register(last)
	assault.elapsed = CONTACT - game.balance.horde_warning
	await _frames(24)
	_expect(game.orbital.start(Vector2(0, 50)), "orbital launch during the alarm")
	game.orbital.tick(AsterOrbitalStrike.FLIGHT_TIME)
	await _frames(24)
	_expect(horde._alive == 1 and siren.playing, "partial strike keeps the alarm active")
	# Reproduce the bank where a second obstruction blocked the very first
	# waypoint of a replacement route during the unopposed march.
	last.global_position = Vector3(-44.91909, 5.497509, 226.2507)
	var route := horde.rejoin(last.global_position, last._rock_clearance(), Vector3.INF)
	_expect(not route.is_empty(), "reachable recovery lane on the west bank")
	if not route.is_empty():
		last.set_entry_path(route)
		last._detour = PackedVector3Array([route[0]])
		last._replan_around_rock(route[0], last.global_position.direction_to(route[0]))
		_expect(last._detour.is_empty() or last._detour[0].distance_squared_to(route[0]) >= 1.,
			"a blocked first waypoint can be replanned without repeating it")
	last.damage(1e6)
	await _frames(24)
	_expect(assault.enemies.size() == 1 and assault.enemies.has(regular) and not siren.playing,
		"last horde casualty clears the alarm independently of regular survivors")

func _awards() -> void:
	await _fresh()
	for i in 9:
		assault.bug_defeated.emit(Vector3.ZERO, Kind.GROUND, null)
	assault.elapsed = assault.horde._ground_start
	await _frames(2)
	assault.bug_defeated.emit(Vector3.ZERO, Kind.GROUND, null)
	_expect(assault.horde.active and game.kills == 10 and game.combat_points == 325 and game.command_points == 160,
		"the tenth award carries over into the horde")
	for i in 9:
		assault.bug_defeated.emit(Vector3.ZERO, Kind.GROUND, null)
	assault.elapsed = CONTACT + game.balance.horde_duration
	await _frames(2)
	assault.bug_defeated.emit(Vector3.ZERO, Kind.GROUND, null)
	_expect(not assault.horde.active and game.kills == 20 and game.combat_points == 650 and game.command_points == 320,
		"the twentieth award carries over into the regular siege")

func _cost() -> void:
	await _fresh()
	assault.horde._begin()
	# Synthetic stationary roster, outside the measured interval.
	for i in 500:
		var kind := Kind.GROUND if i < 308 else (Kind.SHOOTER if i < 400 else Kind.FLYER)
		var at := Vector3((i % 20 - 9.5) * 1.8, 10.0 if i >= 400 else 0.0, 33.0 + (i / 20) * 1.6)
		var bug := assault.spawn_enemy(at, kind)
		bug.set_physics_process(false)
		assault.horde._register(bug)
	assault.elapsed = CONTACT - game.balance.horde_warning
	await _frames(24)
	_expect(assault.enemies.size() == 500 and game.environment_audio._siren.playing, "cost fixture at capacity with alarm")
	var priorities := PackedInt64Array()
	var blasts := PackedInt64Array()
	var ear: Vector3 = game.player.eye.global_position
	for i in 88:
		var start := Time.get_ticks_usec()
		game.bug_movement_audio._refresh_priority(ear)
		var sound := Time.get_ticks_usec()
		game.effects.barrage_impact(Vector3(0, .5, 50), Vector3.UP, 24.0)
		var end := Time.get_ticks_usec()
		if i >= 8:
			priorities.append(sound - start)
			blasts.append(end - sound)
	priorities.sort()
	blasts.sort()
	_expect(game.orbital.start(Vector2(0, 50)), "orbital launch with full roster")
	var begin := Time.get_ticks_usec()
	game.orbital.tick(AsterOrbitalStrike.FLIGHT_TIME)
	var elapsed := Time.get_ticks_usec() - begin
	_expect(assault.enemies.is_empty() and game.kills == 500 and game.combat_points == 17630 and game.command_points == 8426,
		"mass defeat, HUD and actual reward signals on the impact tick")
	print("HORDE CPU us median/p95 audio=", priorities[39], "/", priorities[75],
		" effect=", blasts[39], "/", blasts[75], " orbital=", elapsed)
	await _frames(24)
	_expect(assault.horde._alive == 0 and not game.environment_audio._siren.playing,
		"orbital wipe stops the alarm before the scheduled end")

func _march() -> void:
	await _fresh()
	var seen := {}
	var crossings: Array[float] = []
	var first_wall := INF
	var peak := 0
	var first_full := INF
	while assault.elapsed < CONTACT + game.balance.horde_duration and not game.lost:
		await physics_frame
		peak = maxi(peak, assault.enemies.size())
		if peak == 500 and first_full == INF:
			first_full = assault.elapsed
			print("HORDE full t=", first_full, " ground last=", last_ground, " air first=", first_air,
				" live=", assault.enemies.size(), " launched=", assault.horde.launched)
		if assault.elapsed < CONTACT - 40.:
			continue
		for bug in assault.enemies:
			if bug is AsterFlyingBug:
				continue
			if bug.global_position.z <= 60. and not seen.has(bug):
				crossings.append(assault.elapsed)
				seen[bug] = true
			if bug.global_position.z <= 27.:
				first_wall = minf(first_wall, assault.elapsed)
	for bug in assault.enemies:
		if not bug is AsterFlyingBug and not seen.has(bug):
			print("Late ", bug.state, " at ", bug.global_position, " route ", bug._entry_index, " / ", bug._entry.size())
	var burst := 0
	var left := 0
	for i in crossings.size():
		while crossings[i] - crossings[left] >= 10.:
			left += 1
		burst = maxi(burst, i - left + 1)
	print("HORDE march peak=", peak, " crossings=", crossings.size(), " in10=", burst, " Z27=", first_wall)
	_expect(peak == 500 and assault.horde.launched == Vector3i(308, 92, 100), "finite unopposed roster")
	_expect(air_lanes.y - air_lanes.x > game.balance.horde_flight_spread, "flight paths span both sides of the approach")
	_expect(crossings.size() == 400, "all walkers clear the rocks before the event ends")
	_expect(staggered and screened and allowed and origins.size() == 12 and first_air > last_ground,
		"hidden real routes from twelve mouths followed by ordinary nest launches")
	_expect(burst > 200 and absf(first_wall - CONTACT) <= 6., "majority reaches Z60 together, vanguard reaches the wall on time")
