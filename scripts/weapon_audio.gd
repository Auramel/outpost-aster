class_name AsterWeaponAudio
extends Node3D

const SHOT_VOICES := 8
const MECHANICAL_VOICES := 3
const CASE_VOICES := 4
const CASE_DISTANCE := 10.0
const CASE_GAP := 0.075
const RELOAD_MARKS := [0.24, 0.72, 0.86]
const RELOAD_CUES := [&"reload_out", &"reload_in", &"reload_end"]
const LEVEL_DB := {
	&"shot": -9.0, &"empty": -6.0, &"reload_out": -5.0,
	&"reload_in": -6.0, &"reload_end": -5.0, &"case": -9.0,
}

var metrics := AsterAudioMetrics.new()
var _shots: Array[AudioStreamPlayer] = []
var _mechanics: Array[AudioStreamPlayer] = []
var _casings: Array[AudioStreamPlayer3D] = []
var _previous: Dictionary[StringName, int] = {}
var _rng := RandomNumberGenerator.new()
var _eye: Camera3D
var _dry_trigger := false
var _case_left := 0.0

func setup(eye: Camera3D) -> void:
	_eye = eye
	_rng.randomize()
	for index in range(SHOT_VOICES):
		_shots.append(_local("RifleShot%d" % index))
	for index in range(MECHANICAL_VOICES):
		_mechanics.append(_local("RifleMechanism%d" % index))
	for index in range(CASE_VOICES):
		var voice := AudioStreamPlayer3D.new()
		voice.name = "RifleCase%d" % index
		voice.bus = &"Weapon"
		voice.top_level = true
		voice.attenuation_filter_db = 0.0
		voice.unit_size = 2.0
		voice.max_distance = CASE_DISTANCE
		voice.volume_db = LEVEL_DB[&"case"]
		voice.max_db = LEVEL_DB[&"case"]
		add_child(voice)
		_casings.append(voice)

func _local(label: String) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.name = label
	voice.bus = &"Weapon"
	add_child(voice)
	return voice

func _physics_process(delta: float) -> void:
	_case_left = maxf(0.0, _case_left - delta)

func shot(pitch := 1.0) -> void:
	_play_local(&"shot", _shots, pitch)

func release_trigger() -> void:
	_dry_trigger = false

func empty() -> void:
	if _dry_trigger:
		metrics.count(&"rate")
		return
	_dry_trigger = true
	_play_local(&"empty", _mechanics)

func reload_progress(previous: float, current: float) -> void:
	for index in range(RELOAD_MARKS.size()):
		if previous < RELOAD_MARKS[index] and current >= RELOAD_MARKS[index]:
			_play_local(RELOAD_CUES[index], _mechanics)

func case_hit(at: Vector3, hard_support: bool) -> void:
	metrics.count(&"events")
	if not hard_support:
		metrics.count(&"surface")
		return
	if not can_process() or not is_instance_valid(_eye):
		return
	metrics.count(&"requests")
	if _eye.global_position.distance_squared_to(at) >= CASE_DISTANCE * CASE_DISTANCE:
		metrics.count(&"distance")
		return
	if _case_left > 0.0:
		metrics.count(&"rate")
		return
	for voice in _casings:
		if voice.playing:
			continue
		var clip := _pick(&"case")
		if clip == null:
			return
		_case_left = CASE_GAP
		voice.global_position = at
		voice.stream = clip
		voice.play()
		_started(&"case")
		return
	metrics.count(&"pool")

func cancel_reload() -> void:
	for voice in _mechanics:
		if voice.playing and voice.get_meta(&"cue", &"") in RELOAD_CUES:
			voice.stop()

func stop_all() -> void:
	release_trigger()
	_case_left = 0.0
	for voice in _shots:
		voice.stop()
	for voice in _mechanics:
		voice.stop()
	for voice in _casings:
		voice.stop()

func _play_local(cue: StringName, voices: Array[AudioStreamPlayer], pitch := 1.0) -> void:
	metrics.count(&"events")
	if not can_process():
		return
	metrics.count(&"requests")
	for voice in voices:
		if voice.playing:
			continue
		var clip := _pick(cue)
		if clip == null:
			return
		voice.set_meta(&"cue", cue)
		voice.volume_db = LEVEL_DB[cue]
		voice.pitch_scale = pitch
		voice.stream = clip
		voice.play()
		_started(cue)
		return
	metrics.count(&"pool")

func _pick(cue: StringName) -> AudioStreamWAV:
	var variants: Array = AsterAudio03Bank.ASTER[cue]
	var previous: int = _previous.get(cue, -1)
	var index := _rng.randi_range(0, variants.size() - (1 if previous < 0 else 2))
	if previous >= 0 and index >= previous:
		index += 1
	var clip := variants[index] as AudioStreamWAV
	if clip == null:
		metrics.count(&"missing")
	else:
		_previous[cue] = index
	return clip

func _started(cue: StringName) -> void:
	metrics.count(&"started")
	metrics.count_cue(cue)
