class_name AsterTurretAudio
extends Node3D

const VOICE_LIMIT := 48
const LAST_VARIANT := &"aster_turret_last_variant"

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
const LEVEL_DB := [-20.0, -14.0, -20.0, -16.0, -12.0]
const UNIT_DISTANCE := [18.0, 30.0, 18.0, 24.0, 38.0]
const MAX_DISTANCE := [110.0, 160.0, 135.0, 170.0, 230.0]
# Preserve isolated heavy reports and battery tails when rapid fire fills the pool.
const PRIORITY_DB := [0.0, 7.0, 0.0, 0.0, 7.0]

class Voice extends AudioStreamPlayer3D:
	var family: int

var _voices: Array[Voice] = []
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	for index in range(VOICE_LIMIT):
		var voice := Voice.new()
		voice.name = "TurretVoice%d" % index
		voice.top_level = true
		voice.attenuation_filter_db = 0.0
		add_child(voice)
		_voices.append(voice)

func play_shot(type: int, source: Node3D, at: Vector3) -> void:
	if not can_process():
		return
	var listener: Node3D = get_viewport().get_audio_listener_3d()
	if listener == null:
		listener = get_viewport().get_camera_3d()
	if listener == null:
		return
	var ear := listener.global_position
	var distance := ear.distance_to(at)
	if distance >= MAX_DISTANCE[type]:
		return
	var voice := _available_voice(ear, _priority(type, distance))
	if voice == null:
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
	source.set_meta(LAST_VARIANT, variant)

	voice.stop()
	voice.family = type
	voice.global_position = at
	voice.stream = variants[variant]
	voice.volume_db = LEVEL_DB[type]
	voice.max_db = LEVEL_DB[type]
	voice.unit_size = UNIT_DISTANCE[type]
	voice.max_distance = MAX_DISTANCE[type]
	voice.play()

func _available_voice(ear: Vector3, priority: float) -> Voice:
	var quietest: Voice
	for voice in _voices:
		if not voice.playing:
			return voice
		var current := _priority(voice.family, ear.distance_to(voice.global_position))
		if current < priority:
			quietest = voice
			priority = current
	return quietest

static func _priority(type: int, distance: float) -> float:
	var unit: float = UNIT_DISTANCE[type]
	var falloff := unit / maxf(distance, unit)
	var range_fade := maxf(0.0, 1.0 - distance / MAX_DISTANCE[type])
	return db_to_linear(LEVEL_DB[type] + PRIORITY_DB[type]) * falloff * range_fade

func stop_all() -> void:
	for voice in _voices:
		voice.stop()
