class_name AsterBugMovementAudio
extends Node3D

const Kind = AsterBug.Kind
const STEP_LIMIT := 12
const NEAR_STEP_VOICES := 2
const NEAR_STEP_RADIUS := 10.0
const FLIGHT_LIMIT := 6
const FLIGHT_CROWD_DB_PER_VOICE := -0.9
const FLIGHT_CROWD_DB_PER_SECOND := 9.0
const GROUND_NEIGHBOR_LIMIT := 8
const PRIORITY_INTERVAL := 0.12
const FADE_IN := 0.14
const FADE_OUT := 0.085
const MIN_STEP_SPEED := 0.18
const FLOOR_ROUTE := [&"ramp", &"ledge"]
const SILENT_STATES := [&"carried", &"transport_fall", &"transport_stun", &"drop", &"burrowing"]
# Ground profiles give level in dB, reference distance and audible radius.
const STEP_PROFILE := {
	&"scuttle": Vector3(-13.5, 7.0, 44.0),
	&"carapace": Vector3(-13.0, 9.0, 47.0),
	&"tank": Vector3(-14.0, 12.0, 51.0),
	&"titan": Vector3(-14.0, 16.0, 58.0),
}
const STEP_SPACING := {&"scuttle": 0.68, &"carapace": 0.88, &"tank": 1.17, &"titan": 1.60}
const FLIGHT_PROFILE := {
	&"flyer": Vector3(-16.0, 13.0, 54.0),
	&"kamikaze": Vector3(-14.0, 12.0, 53.0),
	&"carrier": Vector3(-16.0, 17.0, 64.0),
}

class GroundTrack:
	var position: Vector3
	var frame := -2
	var half_stride := 0
	var distance := 0.0
	var tripod := false
	var previous_variant := -1

class Candidate:
	var bug: AsterBug
	var priority: float

	func _init(actor: AsterBug, score: float) -> void:
		bug = actor
		priority = score

class FlightVoice:
	var player: AudioStreamPlayer3D
	var bug: AsterFlyingBug
	var bug_id := 0
	var last_bug_id := 0
	var gain := 0.0
	var level := -80.0

var acoustics: AsterAcoustics
var metrics := AsterAudioMetrics.new()
var _assault: AsterAssault
var _listener: Camera3D
var _step_voices: Array[AudioStreamPlayer3D] = []
var _flight_voices: Array[FlightVoice] = []
var _ground_tracks: Dictionary[int, GroundTrack] = {}
var _ground_neighbors: Array[AsterBug] = []
var _flight_assignments: Dictionary[int, FlightVoice] = {}
var _observed: Dictionary[int, bool] = {}
var _frame := 0
var _priority_left := 0.0
var _flight_crowd_db := 0.0
var _rng := RandomNumberGenerator.new()


func setup(assault: AsterAssault, listener: Camera3D) -> void:
	_assault = assault
	_listener = listener
	# Read world motion after the enemies and the player have moved.
	process_physics_priority = 20
	_rng.randomize()
	for index in range(STEP_LIMIT):
		_step_voices.append(_make_player(&"BugStep"))
	for index in range(FLIGHT_LIMIT):
		var voice := FlightVoice.new()
		voice.player = _make_player(&"BugFlight")
		_flight_voices.append(voice)


func _make_player(label: StringName) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.name = label
	voice.top_level = true
	voice.bus = &"Bugs"
	voice.attenuation_filter_db = 0.0
	add_child(voice, true)
	return voice


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_assault) or not is_instance_valid(_listener):
		return
	_frame += 1
	if _assault.battle_trial != null and _assault.battle_trial.full_native:
		var pool: AsterSwarmMarch = _assault.battle_trial.pool
		var radius: float = STEP_PROFILE[&"titan" if _assault.battle_trial.mixed else &"scuttle"].z
		var steps := pool.footsteps(_listener.global_position, radius, GROUND_NEIGHBOR_LIMIT)
		for index in range(0, steps.size(), 2):
			var id := pool.handle(int(steps[index + 1].x))
			if not _ground_tracks.has(id):
				_ground_tracks[id] = GroundTrack.new()
			_play_step(_ground_tracks[id], steps[index], steps[index + 1].y, step_group(int(steps[index + 1].z)), _listener.global_position, null)
		if _assault.battle_trial.mixed and _assault.battle_trial.ground.air.active:
			_update_flight(delta, pool)
			_priority_left -= delta
			if _priority_left <= 0.:
				_priority_left = PRIORITY_INTERVAL
				var wanted := pool.air_sounds(_listener.global_position, PackedInt64Array(_flight_assignments.keys()), FLIGHT_LIMIT)
				for voice in _flight_voices:
					if voice.bug_id and not wanted.has(voice.bug_id):
						_release(voice)
				for handle in wanted:
					if not _flight_assignments.has(handle):
						_start_flight(null, pool, handle)
		return
	_update_flight(delta)
	_priority_left -= delta
	var ear := _listener.global_position
	if _priority_left <= 0.0:
		_priority_left = PRIORITY_INTERVAL
		_refresh_priority(ear)
	for bug in _ground_neighbors:
		if is_instance_valid(bug) and _can_step(bug):
			_step(bug, delta, ear)


func _refresh_priority(ear: Vector3) -> void:
	if _assault.battle_trial != null:
		_assault.battle_trial.audible(ear, STEP_PROFILE[&"titan"].z, GROUND_NEIGHBOR_LIMIT)
	var ground: Array[Candidate] = []
	var air: Array[Candidate] = []
	var distant_ground := 0
	var distant_flight := 0
	for bug in _assault.enemies:
		if not is_instance_valid(bug) or not _mobile(bug):
			continue
		var id := bug.get_instance_id()
		var distance := ear.distance_squared_to(bug.global_position)
		if _can_fly(bug):
			var profile: Vector3 = FLIGHT_PROFILE[flight_group(bug.kind)]
			var assigned := _flight_assignments.has(id)
			var radius := profile.z * (0.99 if assigned else 0.86)
			if distance >= radius * radius:
				distant_flight += 1
				continue
			# Retain a playing loop through small changes in distance. A diving
			# kamikaze briefly gets priority when equally close to the operator.
			var priority := distance * (0.72 if assigned else 1.0)
			if bug.kind == Kind.KAMIKAZE and bug.state == &"dive":
				priority *= 0.72
			air.append(Candidate.new(bug, priority))
		elif _can_step(bug):
			var profile: Vector3 = STEP_PROFILE[step_group(bug.kind)]
			if distance >= profile.z * profile.z:
				distant_ground += 1
				continue
			var moving := AsterArt.horizontal(bug.get_real_velocity()).length_squared() > MIN_STEP_SPEED * MIN_STEP_SPEED
			if moving or bug.state in FLOOR_ROUTE:
				ground.append(Candidate.new(bug, distance))
	metrics.count(&"ground_outside_range", distant_ground)
	metrics.count(&"flight_outside_range", distant_flight)
	metrics.count(&"ground_sources_limited", maxi(0, ground.size() - GROUND_NEIGHBOR_LIMIT))
	metrics.count(&"flight_sources_limited", maxi(0, air.size() - FLIGHT_LIMIT))
	ground.sort_custom(_nearest_first)
	air.sort_custom(_nearest_first)
	_ground_neighbors.clear()
	for index in range(mini(ground.size(), GROUND_NEIGHBOR_LIMIT)):
		_ground_neighbors.append(ground[index].bug)
	var wanted: Dictionary[int, bool] = {}
	for index in range(mini(air.size(), FLIGHT_LIMIT)):
		wanted[air[index].bug.get_instance_id()] = true
	for voice in _flight_voices:
		if voice.bug_id != 0 and not wanted.has(voice.bug_id):
			_release(voice)
	for index in range(mini(air.size(), FLIGHT_LIMIT)):
		var bug := air[index].bug as AsterFlyingBug
		if not _flight_assignments.has(bug.get_instance_id()):
			_start_flight(bug)


static func _nearest_first(a: Candidate, b: Candidate) -> bool:
	return a.priority < b.priority


static func _mobile(bug: AsterBug) -> bool:
	return is_instance_valid(bug) and not bug.is_queued_for_deletion() and bug.hp > 0.0 and bug.state not in SILENT_STATES


static func _can_step(bug: AsterBug) -> bool:
	return _mobile(bug) and not bug.is_airborne() and (bug.is_on_floor() or bug.state in FLOOR_ROUTE)


static func _can_fly(bug: AsterBug) -> bool:
	var flyer := bug as AsterFlyingBug
	return _mobile(flyer) and (flyer.state != &"launch" or flyer._launch_wait <= 0.0)


static func step_group(kind: int) -> StringName:
	match kind:
		Kind.GROUND, Kind.SHOOTER: return &"scuttle"
		Kind.RAM, Kind.CATAPULT, Kind.REAPER, Kind.STORMCALLER: return &"carapace"
		Kind.TANK, Kind.STARBREAKER: return &"tank"
		Kind.SUPER_TANK: return &"titan"
	return &""


static func flight_group(kind: int) -> StringName:
	match kind:
		Kind.FLYER: return &"flyer"
		Kind.KAMIKAZE: return &"kamikaze"
		Kind.TRANSPORTER, Kind.THUNDERWING: return &"carrier"
	return &""


func _step(bug: AsterBug, delta: float, ear: Vector3) -> void:
	var id := bug.get_instance_id()
	var track := _ground_tracks.get(id) as GroundTrack
	if track == null:
		track = GroundTrack.new()
		_ground_tracks[id] = track
		_observe(bug)
	var at := bug.global_position
	var traveled := AsterArt.horizontal(at - track.position).length()
	var half_stride := floori(bug._stride_phase * 2.0)
	var tripod := bug.kind == Kind.GROUND and bug.state not in FLOOR_ROUTE
	var consecutive := track.frame == _frame - 1 and track.tripod == tripod
	var tripod_contact := half_stride != track.half_stride
	track.position = at
	track.frame = _frame
	track.half_stride = half_stride
	track.tripod = tripod
	if not consecutive or traveled > maxf(0.35, delta * 13.0):
		track.distance = 0.0
		return
	var speed := traveled / delta
	if speed < MIN_STEP_SPEED:
		return
	var family := step_group(bug.kind)
	if tripod:
		if not tripod_contact:
			return
	else:
		var spacing := maxf(STEP_SPACING[family], speed * 0.11)
		track.distance += traveled
		if track.distance < spacing:
			return
		track.distance = fmod(track.distance, spacing)
	_play_step(track, at, speed, family, ear, bug)


func _play_step(track: GroundTrack, at: Vector3, speed: float, family: StringName, ear: Vector3, bug: AsterBug) -> void:
	metrics.count(&"events")
	metrics.count(&"requests")
	var profile: Vector3 = STEP_PROFILE[family]
	var distance := ear.distance_squared_to(at)
	if distance >= profile.z * profile.z:
		metrics.count(&"distance")
		return
	var voice := _open_step_voice(distance < NEAR_STEP_RADIUS * NEAR_STEP_RADIUS)
	if voice == null:
		metrics.count(&"pool")
		return
	var variants: Array = AsterMovementBank.BUGS[family]
	if variants.is_empty():
		metrics.count(&"missing")
		return
	var index := _variant_index(variants.size(), track.previous_variant)
	voice.stream = variants[index]
	if voice.stream == null:
		metrics.count(&"missing")
		return
	track.previous_variant = index
	voice.global_position = at + Vector3.UP * 0.16
	_set_profile(voice, profile)
	_set_level(voice, profile.x + lerpf(-3.0, 0.0, smoothstep(MIN_STEP_SPEED, 2.4, speed)), bug)
	voice.play()
	metrics.count(&"started")
	metrics.count_cue(family)


func _open_step_voice(near: bool) -> AudioStreamPlayer3D:
	# Leave two existing voices for immediate nearby contacts, without interrupting
	# any footfall that is already playing.
	var general := STEP_LIMIT - NEAR_STEP_VOICES
	var count := STEP_LIMIT if near else general
	for offset in range(count):
		var index := (general + offset) % STEP_LIMIT if near else offset
		if not _step_voices[index].playing:
			return _step_voices[index]
	return null


func _variant_index(count: int, previous: int) -> int:
	if previous < 0:
		return _rng.randi_range(0, count - 1)
	var index := _rng.randi_range(0, count - 2)
	return index if index < previous else index + 1


func _start_flight(bug: AsterFlyingBug, pool: AsterSwarmMarch = null, handle := 0) -> void:
	metrics.count(&"loop_requests")
	for voice in _flight_voices:
		if voice.bug_id != 0 or voice.gain > 0.0:
			continue
		var family := flight_group(pool.kind_of(handle) if pool else bug.kind)
		var clip := AsterMovementBank.FLIGHT[family] as AudioStreamWAV
		if clip == null:
			metrics.count(&"loop_missing")
			return
		var profile: Vector3 = FLIGHT_PROFILE[family]
		voice.bug = bug
		voice.bug_id = handle if pool else bug.get_instance_id()
		if voice.last_bug_id != 0 and voice.last_bug_id != voice.bug_id:
			metrics.count(&"loop_owner_changes")
		voice.last_bug_id = voice.bug_id
		voice.level = profile.x
		_flight_assignments[voice.bug_id] = voice
		if bug:
			_observe(bug)
		voice.player.stream = clip
		voice.player.global_position = pool.track(handle)[0] if pool else bug.hit_point()
		_set_profile(voice.player, profile)
		_set_level(voice.player, -80.0, voice.player if pool else bug)
		voice.player.play(_rng.randf_range(0.0, clip.get_length() * 0.95))
		metrics.count(&"loop_started")
		metrics.count_cue(family)
		metrics.totals[&"loop_peak_active"] = maxi(metrics.totals.get(&"loop_peak_active", 0), _flight_assignments.size())
		return
	metrics.count(&"loop_pool")


func _update_flight(delta: float, pool: AsterSwarmMarch = null) -> void:
	var crowd_target := FLIGHT_CROWD_DB_PER_VOICE * maxi(0, _flight_assignments.size() - 2)
	var previous_crowd := _flight_crowd_db
	_flight_crowd_db = move_toward(_flight_crowd_db, crowd_target, FLIGHT_CROWD_DB_PER_SECOND * delta)
	for voice in _flight_voices:
		var target := pool.track(voice.bug_id) if pool and voice.bug_id else PackedVector3Array()
		if voice.bug_id != 0 and (target.is_empty() if pool else not is_instance_valid(voice.bug) or not _can_fly(voice.bug)):
			_release(voice)
			_priority_left = 0.0
		var active := voice.bug_id != 0
		if not active and voice.gain == 0.0:
			continue
		if active:
			voice.player.global_position = target[0] if pool else voice.bug.hit_point()
		var next_gain := move_toward(voice.gain, 1.0 if active else 0.0, delta / (FADE_IN if active else FADE_OUT))
		if next_gain == voice.gain and _flight_crowd_db == previous_crowd:
			continue
		voice.gain = next_gain
		_set_level(voice.player, voice.level + _flight_crowd_db + linear_to_db(maxf(voice.gain, 0.0001)))
		if voice.gain == 0.0:
			_stop_flight(voice)
			_priority_left = 0.0


static func _set_profile(voice: AudioStreamPlayer3D, profile: Vector3) -> void:
	voice.unit_size = profile.y
	voice.max_distance = profile.z


func _set_level(voice: AudioStreamPlayer3D, level: float, source: Node3D = null) -> void:
	if acoustics == null:
		voice.volume_db = level
		voice.max_db = level
	elif source != null:
		acoustics.bind_voice(voice, source, level)
	else:
		acoustics.set_level(voice, level)


func _release(voice: FlightVoice) -> void:
	_flight_assignments.erase(voice.bug_id)
	voice.bug = null
	voice.bug_id = 0
	# A loop made virtual before its first update never reached an audible gain.
	if voice.gain == 0.0:
		_stop_flight(voice)


func _stop_flight(voice: FlightVoice) -> void:
	if voice.player.playing:
		voice.player.stop()
		metrics.count(&"loop_stopped")


func _observe(bug: AsterBug) -> void:
	var id := bug.get_instance_id()
	if not _observed.has(id):
		_observed[id] = true
		bug.tree_exiting.connect(_forget.bind(id), CONNECT_ONE_SHOT)


func _forget(id: int) -> void:
	_ground_tracks.erase(id)
	_observed.erase(id)
	for index in range(_ground_neighbors.size() - 1, -1, -1):
		var neighbor := _ground_neighbors[index]
		if not is_instance_valid(neighbor) or neighbor.get_instance_id() == id:
			_ground_neighbors.remove_at(index)
	if _flight_assignments.has(id):
		_release(_flight_assignments[id])


func stop_all() -> void:
	set_physics_process(false)
	for voice in _flight_voices:
		_release(voice)
		voice.gain = 0.0
		_stop_flight(voice)
	for voice in _step_voices:
		voice.stop()
