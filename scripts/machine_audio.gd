class_name AsterMachineAudio
extends Node3D

const Fleet := preload("res://scripts/fleet_config.gd")
const SCOUT_LOOP := preload("res://assets/audio/scout/scout-engine.wav")
const BUS := &"Machines"
const EVENT_VOICES := 12
const LOOP_VOICES := 8
const SELECT_INTERVAL := 0.12
const DAMAGE_GAP := 0.32
const FADE_IN := 0.19
const FADE_OUT := 0.14
const EVENT_PROFILES := {
	&"launch": Vector3(-6.0, 6.0, 32.0),
	&"dock": Vector3(-7.0, 6.0, 32.0),
	&"pickup": Vector3(-6.0, 6.0, 32.0),
	&"handoff": Vector3(-5.0, 6.0, 32.0),
	&"touchdown": Vector3(-8.0, 10.0, 75.0),
	&"unload": Vector3(-8.0, 10.0, 75.0),
	&"depart": Vector3(-7.0, 10.0, 75.0),
	&"damage": Vector3(-9.0, 5.0, 27.0),
	&"destroy": Vector3(-7.0, 8.0, 56.0),
}
const DRONE_ENGINE := Vector3(-8.0, 6.0, 45.0)
const KSM_ENGINE := Vector3(-7.0, 6.0, 45.0)
const KSM_BUILD := Vector3(-8.0, 6.0, 33.0)
const KSM_REPAIR := Vector3(-6.0, 6.0, 33.0)
const CARGO_ENGINE := Vector3(-9.0, 12.0, 95.0)
const EVENT_MEMORY := &"machine_sound_variants"
const HOME_STATE := &"machine_sound_off_home"
const DAMAGE_TIME := &"machine_sound_damage_ready"

class LoopVoice:
	var player: AudioStreamPlayer3D
	var source: Node3D
	var key: int
	var previous_key: int
	var level: float
	var gain := 0.0

class Cue:
	var key: int
	var source: Node3D
	var clip: AudioStreamWAV
	var profile: Vector3
	var level: float
	var score: float

var acoustics: AsterAcoustics
var metrics := AsterAudioMetrics.new()
var _events: Array[AudioStreamPlayer3D] = []
var _loops: Array[LoopVoice] = []
var _live: Dictionary[int, LoopVoice] = {}
var _rng := RandomNumberGenerator.new()
var _clock := 0.0
var _select_left := 0.0
var _game: Node
var _eye: Camera3D

func setup(game: Node, eye: Camera3D) -> void:
	_game = game
	_eye = eye
	process_physics_priority = 20
	_rng.randomize()
	for index in range(EVENT_VOICES):
		_events.append(_make_voice("MachineEvent%d" % index))
	for index in range(LOOP_VOICES):
		var voice := LoopVoice.new()
		voice.player = _make_voice("MachineLoop%d" % index)
		_loops.append(voice)

func _make_voice(label: String) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.name = label
	voice.bus = BUS
	voice.top_level = true
	voice.attenuation_filter_db = 0.0
	add_child(voice)
	return voice

func _listener() -> Vector3:
	var viewport := get_viewport()
	var ear: Node3D = viewport.get_audio_listener_3d()
	if ear == null:
		ear = viewport.get_camera_3d()
	return ear.global_position if ear else _eye.global_position

func play_event(source: Node3D, bank: Dictionary, cue: StringName) -> void:
	metrics.count(&"events")
	if not can_process() or not is_instance_valid(_eye):
		return
	metrics.count(&"requests")
	var at := source.global_position
	var profile: Vector3 = EVENT_PROFILES[cue]
	if _listener().distance_squared_to(at) >= profile.z * profile.z:
		metrics.count(&"distance")
		return
	var voice := _event_voice(cue, at)
	if voice == null:
		metrics.count(&"pool")
		return
	var variants: Array = bank[cue]
	var previous: Dictionary = source.get_meta(EVENT_MEMORY, {})
	var last: int = previous.get(cue, -1)
	var index := 0
	if variants.size() > 1:
		index = _rng.randi_range(0, variants.size() - (1 if last < 0 else 2))
		if last >= 0 and index >= last:
			index += 1
	var clip := variants[index] as AudioStreamWAV
	if clip == null:
		metrics.count(&"missing")
		return
	previous[cue] = index
	source.set_meta(EVENT_MEMORY, previous)
	if voice.playing:
		voice.stop()
		metrics.count(&"stolen")
	voice.stream = clip
	voice.global_position = at
	voice.unit_size = profile.y
	voice.max_distance = profile.z
	voice.set_meta(&"machine_priority", cue == &"destroy" or cue == &"touchdown")
	voice.set_meta(&"machine_start", _clock)
	_set_level(voice, profile.x, source)
	voice.play()
	metrics.count(&"started")
	metrics.count_cue(cue)

func _event_voice(cue: StringName, at: Vector3) -> AudioStreamPlayer3D:
	var quiet: AudioStreamPlayer3D
	var distance := _eye.global_position.distance_squared_to(at)
	for voice in _events:
		if not voice.playing:
			return voice
		if cue != &"destroy" and cue != &"touchdown":
			continue
		if voice.get_meta(&"machine_priority", false) or _clock - float(voice.get_meta(&"machine_start", 0.0)) < 0.22:
			continue
		var candidate := _eye.global_position.distance_squared_to(voice.global_position)
		if candidate > distance:
			distance = candidate
			quiet = voice
	return quiet

func damage(source: Node3D, destroyed: bool) -> void:
	if destroyed:
		_release_source(source)
		play_event(source, AsterAudio03Bank.SHARED, &"destroy")
	elif _clock >= float(source.get_meta(DAMAGE_TIME, 0.0)):
		source.set_meta(DAMAGE_TIME, _clock + DAMAGE_GAP)
		play_event(source, AsterAudio03Bank.SHARED, &"damage")
	else:
		metrics.count(&"events")
		metrics.count(&"rate")

func _physics_process(delta: float) -> void:
	_clock += delta
	for worker: AsterEngineer in _game.engineering.robots:
		_update_worker_transition(worker)
	_select_left -= delta
	if _select_left <= 0.0:
		_select_left = SELECT_INTERVAL
		_select_loops()
	for voice in _loops:
		if voice.key != 0 and not is_instance_valid(voice.source):
			_release(voice)
		if voice.key != 0:
			if voice.player.stream == SCOUT_LOOP:
				# This is the live equivalent of the approach and recession in the approved fly-by.
				var direction := _listener().direction_to(voice.source.global_position)
				var radial: float = voice.source.motion.dot(direction)
				var pitch := Fleet.SOUND_SPEED / (Fleet.SOUND_SPEED + radial)
				voice.player.pitch_scale = move_toward(voice.player.pitch_scale, pitch, delta * .78)
			voice.player.global_position = voice.source.global_position
		var fade := FADE_IN if voice.key != 0 else FADE_OUT
		voice.gain = move_toward(voice.gain, float(voice.key != 0), delta / fade)
		if voice.gain > 0.0:
			_set_level(voice.player, voice.level + linear_to_db(voice.gain))
		elif voice.player.playing:
			voice.player.stop()
			metrics.count(&"loop_stopped")
			_select_left = 0.0

func _update_worker_transition(worker: AsterEngineer) -> void:
	var position_error := worker.global_position.distance_squared_to(_game.engineering._parking_spot(worker.parking_slot))
	var off_home := position_error > 0.10 or (worker.working and position_error > 0.05)
	if off_home == bool(worker.get_meta(HOME_STATE, false)):
		return
	worker.set_meta(HOME_STATE, off_home)
	play_event(worker, AsterAudio03Bank.KSM, &"launch" if off_home else &"dock")

func _select_loops() -> void:
	var ear := _listener()
	var candidates: Array[Cue] = []
	for worker: AsterEngineer in _game.engineering.robots:
		if worker.hp <= 0.0:
			continue
		var off_home: bool = worker.get_meta(HOME_STATE, false)
		if not worker.working and not off_home and not worker.is_traveling():
			continue
		_add_candidate(candidates, ear, worker, 0, AsterAudio03Bank.KSM[&"flight_loop"][0],
			KSM_ENGINE, -5.0 if worker.working else 0.0)
		if worker.working:
			var building := worker.assignment is AsterTurretSite or worker.mine_slot >= 0
			var key := &"build_loop" if building else &"repair_loop"
			_add_candidate(candidates, ear, worker, 1 if building else 2,
				AsterAudio03Bank.KSM[key][0], KSM_BUILD if building else KSM_REPAIR, 0.0)
	for drone: AsterAmmoDrone in _game.ammo_fleet.drones:
		if drone.hp > 0.0 and drone.flight != AsterAmmoDrone.Flight.PARKED:
			_add_candidate(candidates, ear, drone, 0, AsterAudio03Bank.DRONE[&"flight_loop"][0], DRONE_ENGINE,
				-3.0 if drone.flight == AsterAmmoDrone.Flight.LOADING else 0.0)
	if _game.cargo_drops.audio_in_flight:
		_add_candidate(candidates, ear, _game.cargo_drops._courier, 0,
			AsterAudio03Bank.CARGO[&"engine_loop"][0], CARGO_ENGINE, 0.0)
	if _game.garrison and _game.garrison.transport.audio_in_flight:
		_add_candidate(candidates, ear, _game.garrison.transport, 0,
			AsterAudio03Bank.CARGO[&"engine_loop"][0], CARGO_ENGINE, 0.0)
	if _game.recon and _game.recon.flight.engine_running():
		var trim := Fleet.ONBOARD_TRIM if _game.recon.active and _game.recon.scouting else 0.0
		_add_candidate(candidates, ear, _game.recon.flight, 0, SCOUT_LOOP, Fleet.ENGINE_PROFILE, trim)
	candidates.sort_custom(func(a: Cue, b: Cue) -> bool: return a.score < b.score)
	var selected: Dictionary[int, bool] = {}
	var active := mini(candidates.size(), LOOP_VOICES)
	if active < candidates.size():
		metrics.count(&"loop_pool_scans", candidates.size() - active)
	for index in range(active):
		selected[candidates[index].key] = true
	for voice in _loops:
		if voice.key != 0 and not selected.has(voice.key):
			_release(voice)
	var crowd_trim := -minf(float(maxi(0, active - 2)) * 0.8, 4.8)
	for index in range(active):
		var candidate := candidates[index]
		if _live.has(candidate.key):
			_live[candidate.key].level = candidate.level + crowd_trim
		else:
			_start_loop(candidate, crowd_trim)

func _add_candidate(candidates: Array[Cue], ear: Vector3, source: Node3D, layer: int,
		clip: AudioStreamWAV, profile: Vector3, adjustment: float) -> void:
	var key := source.get_instance_id() * 4 + layer
	var assigned := _live.has(key)
	var distance := ear.distance_squared_to(source.global_position)
	var radius := profile.z * (0.98 if assigned else 0.84)
	if distance >= radius * radius:
		metrics.count(&"loop_distance_scans")
		return
	var candidate := Cue.new()
	candidate.key = key
	candidate.source = source
	candidate.clip = clip
	candidate.profile = profile
	candidate.level = profile.x + adjustment
	candidate.score = distance / profile.y * (0.66 if assigned else 1.0)
	candidates.append(candidate)

func _start_loop(candidate: Cue, crowd_trim: float) -> void:
	for voice in _loops:
		if voice.key != 0 or voice.player.playing:
			continue
		if candidate.clip == null:
			metrics.count(&"missing")
			return
		voice.source = candidate.source
		voice.key = candidate.key
		voice.level = candidate.level + crowd_trim
		voice.player.unit_size = candidate.profile.y
		voice.player.max_distance = candidate.profile.z
		voice.player.global_position = candidate.source.global_position
		voice.player.pitch_scale = 1.0
		voice.player.stream = candidate.clip
		_set_level(voice.player, -80.0, candidate.source)
		voice.player.play(_rng.randf_range(0.0, candidate.clip.get_length() * 0.95))
		_live[voice.key] = voice
		if voice.previous_key != 0 and voice.key != voice.previous_key:
			metrics.count(&"loop_owner_changes")
		metrics.count(&"loop_started")
		return
	metrics.count(&"loop_waiting_fade")

func _release_source(source: Node3D) -> void:
	for voice in _loops:
		if voice.source == source:
			_release(voice)

func _release(voice: LoopVoice) -> void:
	_live.erase(voice.key)
	voice.previous_key = voice.key
	voice.key = 0
	voice.source = null

func _set_level(voice: AudioStreamPlayer3D, level: float, source: Node3D = null) -> void:
	if acoustics == null:
		voice.volume_db = level
		voice.max_db = level
	elif source != null:
		acoustics.bind_voice(voice, source, level)
	else:
		acoustics.set_level(voice, level)

func stop_all() -> void:
	set_physics_process(false)
	for voice in _events:
		voice.stop()
	for voice in _loops:
		if voice.key != 0:
			_release(voice)
		if voice.player.playing:
			metrics.count(&"loop_stopped")
		voice.player.stop()
		voice.gain = 0.0
