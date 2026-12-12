class_name AsterTurretAudio
extends Node3D

const VOICE_LIMIT := 48
const LAST_VARIANT := &"aster_turret_last_variant"
const LAST_PLAYED := &"aster_turret_last_played"
const BUS := &"Turrets"
const REMOTE_REPEAT_DISTANCE := 26.0
const STEAL_RATIO := 0.62

# Indexed by AsterTurretTuning.Type.
const SHOTS := [
	[
		preload("res://assets/audio/turrets/T1/t1_molotilka_01.wav"),
		preload("res://assets/audio/turrets/T1/t1_molotilka_02.wav"),
		preload("res://assets/audio/turrets/T1/t1_molotilka_03.wav"),
		preload("res://assets/audio/turrets/T1/t1_molotilka_04.wav"),
	],
	[
		preload("res://assets/audio/turrets/T2/t2_zhalo_01.wav"),
		preload("res://assets/audio/turrets/T2/t2_zhalo_02.wav"),
		preload("res://assets/audio/turrets/T2/t2_zhalo_03.wav"),
	],
	[
		preload("res://assets/audio/turrets/T3/t3_strekoza_01.wav"),
		preload("res://assets/audio/turrets/T3/t3_strekoza_02.wav"),
		preload("res://assets/audio/turrets/T3/t3_strekoza_03.wav"),
		preload("res://assets/audio/turrets/T3/t3_strekoza_04.wav"),
	],
	[
		preload("res://assets/audio/turrets/T4/t4_bulba_01.wav"),
		preload("res://assets/audio/turrets/T4/t4_bulba_02.wav"),
		preload("res://assets/audio/turrets/T4/t4_bulba_03.wav"),
	],
	[
		preload("res://assets/audio/turrets/T5/t5_dreadnought_01.wav"),
		preload("res://assets/audio/turrets/T5/t5_dreadnought_02.wav"),
	],
]
const LEVEL_DB := [-17.0, -18.0, -16.0, -16.0, -16.0]
const UNIT_DISTANCE := [18.0, 27.0, 21.0, 24.0, 33.0]
const MAX_DISTANCE := [110.0, 160.0, 135.0, 170.0, 230.0]
const REMOTE_INTERVAL_MS := [120, 0, 90, 0, 0]
# Measured maximum 50 ms RMS per family, used for voice ranking only.
const REPORT_RMS_DB := [-17.8, -12.3, -20.9, -15.3, -11.9]
const ATTACK_SECONDS := [0.045, 0.11, 0.034, 0.11, 0.21]
const CUES := [&"t1_shot", &"t2_shot", &"t3_shot", &"t4_launch", &"t5_salvo"]
const STINGER_TAIL_DB := 3.0
const DREADNOUGHT_TAIL_DB := 5.0

class Voice extends AudioStreamPlayer3D:
	var family: int
	var tail_fade: Tween

	func set_level(level: float) -> void:
		volume_db = level
		max_db = level

	func clear() -> void:
		if tail_fade != null:
			tail_fade.kill()
			tail_fade = null
		stop()

var metrics := AsterAudioMetrics.new()
var _voices: Array[Voice] = []
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	for index in range(VOICE_LIMIT):
		var voice := Voice.new()
		voice.name = "TurretVoice%d" % index
		voice.top_level = true
		voice.bus = BUS
		voice.attenuation_filter_db = 0.0
		add_child(voice)
		_voices.append(voice)

func play_shot(type: int, source: Node3D, at: Vector3) -> void:
	metrics.count(&"events")
	if not can_process():
		return
	metrics.count(&"requests")
	if not is_instance_valid(source) or type < 0 or type >= SHOTS.size():
		metrics.count(&"missing")
		return
	var listener: Node3D = get_viewport().get_audio_listener_3d()
	if listener == null:
		listener = get_viewport().get_camera_3d()
	if listener == null:
		metrics.count(&"distance")
		return
	var ear := listener.global_position
	var distance := ear.distance_to(at)
	if distance >= MAX_DISTANCE[type]:
		metrics.count(&"distance")
		return
	var now := Time.get_ticks_msec()
	var interval: int = REMOTE_INTERVAL_MS[type]
	if interval > 0 and distance > REMOTE_REPEAT_DISTANCE \
			and now - int(source.get_meta(LAST_PLAYED, -interval)) < interval:
		metrics.count(&"rate")
		return
	var voice := _available_voice(ear, _priority(type, distance, LEVEL_DB[type]))
	if voice == null:
		metrics.count(&"pool")
		return
	var variants: Array = SHOTS[type]
	var previous: int = source.get_meta(LAST_VARIANT, -1)
	var variant: int
	if previous >= 0 and previous < variants.size():
		variant = _rng.randi_range(0, variants.size() - 2)
		if variant >= previous:
			variant += 1
	else:
		variant = _rng.randi_range(0, variants.size() - 1)
	var clip := variants[variant] as AudioStreamWAV
	if clip == null:
		metrics.count(&"missing")
		return
	source.set_meta(LAST_VARIANT, variant)
	source.set_meta(LAST_PLAYED, now)
	if voice.playing:
		metrics.count(&"stolen")
	voice.clear()
	voice.family = type
	voice.global_position = at
	voice.stream = clip
	var level: float = LEVEL_DB[type]
	voice.set_level(level)
	voice.unit_size = UNIT_DISTANCE[type]
	voice.max_distance = MAX_DISTANCE[type]
	voice.play()
	var tail_db := _tail_reduction(type)
	if tail_db > 0.0:
		# Retain the report and taper the long decay before the next burst.
		var attack: float = ATTACK_SECONDS[type]
		voice.tail_fade = voice.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
		voice.tail_fade.tween_method(voice.set_level, level, level - tail_db, clip.get_length() * 0.5).set_delay(attack)
	metrics.count(&"started")
	metrics.count_cue(CUES[type])

func _available_voice(ear: Vector3, priority: float) -> Voice:
	for voice in _voices:
		if not voice.playing:
			return voice
	var quietest: Voice
	priority *= STEAL_RATIO
	for voice in _voices:
		var type := voice.family
		var progress := voice.get_playback_position()
		var attack: float = ATTACK_SECONDS[type]
		if progress < attack:
			continue
		var decay := maxf(0.01, voice.stream.get_length() - attack)
		var remaining := 1.0 - smoothstep(0.0, decay, progress - attack)
		# A tail at the same distance no longer competes as a fresh report.
		var current := _priority(type, ear.distance_to(voice.global_position), voice.volume_db) * lerpf(0.04, 0.60, remaining)
		if current < priority:
			quietest = voice
			priority = current
	return quietest

static func _priority(type: int, distance: float, level: float) -> float:
	var unit: float = UNIT_DISTANCE[type]
	var falloff := unit / maxf(distance, unit)
	var range_fade := maxf(0.0, 1.0 - distance / MAX_DISTANCE[type])
	return db_to_linear(level + REPORT_RMS_DB[type]) * falloff * range_fade

static func _tail_reduction(type: int) -> float:
	match type:
		AsterTurretTuning.Type.STINGER: return STINGER_TAIL_DB
		AsterTurretTuning.Type.DREADNOUGHT: return DREADNOUGHT_TAIL_DB
	return 0.0

func stop_all() -> void:
	for voice in _voices:
		voice.clear()
