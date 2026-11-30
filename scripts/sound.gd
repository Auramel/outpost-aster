class_name AsterSound
extends Node

enum BugCue { CALL, HURT, DEATH, WINDUP, STRUCTURE_HIT, PLAYER_HIT, ARMOR_HIT }

const BUG_PROFILE := [
	[0.58, 141.0, -13.0, 0.61],
	[0.23, 225.0, -12.0, 0.11],
	[0.63, 176.0, -11.0, 0.13],
	[0.24, 163.0, -14.0, 0.29],
	[0.31, 95.0, -8.0, 0.10],
	[0.24, 69.0, -8.0, 0.09],
	[0.09, 0.0, -10.0, 0.075],
]
const BUG_DISTANCE := 34.0
const BUG_STEP_DISTANCE := 19.0

const COMBAT_BUS := &"Combat Ambience"
const SAMPLE_RATE := 22050
const PROFILES := {
	&"hit": [0.085, 370.0, 112.0, 0.42, -17.0],
	&"ricochet": [0.09, 2570.0, 920.0, 0.18, -13.0],
	&"supply_radio": [0.19, 950.0, 1380.0, 0.34, -16.0],
	&"empty": [0.052, 320.0, 153.0, 0.58, -18.0],
	&"repair": [0.097, 601.0, 780.0, 0.14, -23.0],
	&"lock": [0.24, 277.0, 528.0, 0.24, -14.0],
	&"barrage_alarm": [1.32, 575.0, 335.0, 0.065, -15.0],
	&"barrage_ringing": [0.93, 2370.0, 2110.0, 0.02, -25.0],
}
const MECHANICAL := {
	&"barrage_drive": [0.83, -19.0, [Vector3(0.0, 105.0, 0.75), Vector3(0.26, 215.0, 0.40), Vector3(0.47, 90.0, 0.67)]],
	&"turret_seat": [0.42, -8.0, [Vector3(0.0, 132.0, 1.0), Vector3(0.077, 482.0, 0.75), Vector3(0.21, 204.0, 0.42)]],
	&"incendiary_impact": [0.31, -17.0, [Vector3(0.0, 300.0, 0.4), Vector3(0.039, 1050.0, 0.76), Vector3(0.112, 800.0, 0.59)]],
	&"piercing_impact": [0.23, -13.0, [Vector3(0.0, 198.0, 0.87), Vector3(0.023, 1640.0, 0.66)]],
	&"fragmentation_impact": [0.35, -12.0, [Vector3(0.0, 330.0, 0.92), Vector3(0.027, 1370.0, 0.44), Vector3(0.067, 2140.0, 0.71)]],
	&"cluster_impact": [0.57, -10.0, [Vector3(0.0, 92.0, 1.0), Vector3(0.041, 142.0, 0.78), Vector3(0.126, 107.0, 0.91), Vector3(0.203, 122.0, 0.72)]],
}
const RELOAD_FOLEY := [
	preload("res://assets/audio/reload/catch.wav"),
	preload("res://assets/audio/reload/mag_out.wav"),
	preload("res://assets/audio/reload/mag_in.wav"),
	preload("res://assets/audio/reload/action.wav"),
]
const STORM_WIND := preload("res://assets/audio/weather/sandstorm.wav")
enum ReloadCue { CATCH, MAG_OUT, MAG_IN, ACTION }
const PAYLOAD_IMPACTS := [&"", &"incendiary_impact", &"piercing_impact", &"fragmentation_impact", &"cluster_impact"]
var _clips: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _sand_steps: Array[AudioStreamWAV] = [
	preload("res://assets/audio/steps/sand_01.wav"),
	preload("res://assets/audio/steps/sand_02.wav"),
	preload("res://assets/audio/steps/sand_03.wav"),
	preload("res://assets/audio/steps/sand_04.wav"),
	preload("res://assets/audio/steps/sand_05.wav"),
	preload("res://assets/audio/steps/sand_06.wav"),
]
var _deck_steps: Array[AudioStreamWAV] = [
	preload("res://assets/audio/steps/deck_01.wav"),
	preload("res://assets/audio/steps/deck_02.wav"),
	preload("res://assets/audio/steps/deck_03.wav"),
	preload("res://assets/audio/steps/deck_04.wav"),
	preload("res://assets/audio/steps/deck_05.wav"),
	preload("res://assets/audio/steps/deck_06.wav"),
]
var _service_voices: Array[AudioStreamPlayer3D] = []
var _bug_voices: Array[AudioStreamPlayer3D] = []
var _bug_clips: Array = []
var _last_bug_cue: Array[float] = []
var _next_bug := 0
var _last_footstep := Vector2i(-1, -1)
var _bug_sand_steps: Array[AudioStreamWAV] = []
var _bug_hard_steps: Array[AudioStreamWAV] = []
var _bug_step_voices: Array[AudioStreamPlayer3D] = []
var _next_bug_step := 0
var _bug_step_wait: Array[float] = [0.0, 0.0]
var _next_service := 0
var _rifle_clips: Array[AudioStreamWAV] = []
var _turret_clips: Array[AudioStreamWAV] = []
var _turret_voices: Array[AudioStreamPlayer3D] = []
var _rifle_voices: Array[AudioStreamPlayer] = []
var _next_turret := 0
var _last_payload_impact := PackedFloat32Array([-100.0, -100.0, -100.0, -100.0, -100.0])
var _next_rifle := 0
var _combat_bus := -1
var _barrage_voice := AudioStreamPlayer.new()
var _storm_voice := AudioStreamPlayer.new()
var _damage_voice := AudioStreamPlayer.new()
var _quill_wave: AudioStreamWAV
var _damage_sound_left := 0.0
var _duck := 0.0

static var _artillery_wave: AudioStreamWAV
static var _gauss_wave: AudioStreamWAV

func _ready() -> void:
	_combat_bus = AudioServer.get_bus_index(COMBAT_BUS)
	if _combat_bus < 0:
		AudioServer.add_bus()
		_combat_bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_combat_bus, COMBAT_BUS)
		AudioServer.set_bus_send(_combat_bus, &"Master")
	add_child(_barrage_voice)
	_damage_voice.stream = _impact_foley(false)
	add_child(_damage_voice)
	_quill_wave = _impact_foley(true)
	var wind := STORM_WIND.duplicate() as AudioStreamWAV
	wind.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wind.loop_end = roundi(wind.get_length() * wind.mix_rate)
	_storm_voice.stream = wind
	add_child(_storm_voice)
	_last_bug_cue.resize(BUG_PROFILE.size())
	_last_bug_cue.fill(-100.0)
	for kind: StringName in PROFILES:
		_clips[kind] = _make_clip(kind)
	for kind: StringName in MECHANICAL:
		_clips[kind] = _mechanical_clip(MECHANICAL[kind])
	for index in range(10):
		var voice := AudioStreamPlayer.new()
		_players.append(voice)
		voice.bus = COMBAT_BUS
		add_child(voice)
	for variant in range(4):
		_bug_sand_steps.append(_bug_step_clip(false, variant))
		_bug_hard_steps.append(_bug_step_clip(true, variant))
		_rifle_clips.append(_shot_clip(false, variant))
		_turret_clips.append(_shot_clip(true, variant))
	for index in range(26):
		var voice := AudioStreamPlayer3D.new()
		voice.unit_size = 11.0
		voice.max_distance = 72.0
		voice.volume_db = -13.0
		voice.attenuation_filter_cutoff_hz = 3900.0
		_turret_voices.append(voice)
		voice.bus = COMBAT_BUS
		add_child(voice)
	for index in range(8):
		var voice := AudioStreamPlayer3D.new()
		voice.unit_size = 5.5
		voice.max_distance = 27.0
		_service_voices.append(voice)
		voice.bus = COMBAT_BUS
		add_child(voice)
	for cue in range(BUG_PROFILE.size()):
		var bank: Array[AudioStreamWAV] = []
		for variant in range(3):
			match cue:
				BugCue.ARMOR_HIT: bank.append(_clips[&"ricochet"])
				BugCue.STRUCTURE_HIT: bank.append(_wall_strike_clip(variant))
				_: bank.append(_bug_clip(cue, variant))
		_bug_clips.append(bank)
	for index in range(12):
		var voice := AudioStreamPlayer3D.new()
		voice.unit_size = 8.0
		voice.max_distance = BUG_DISTANCE
		voice.attenuation_filter_cutoff_hz = 4800.0
		_bug_voices.append(voice)
		voice.bus = COMBAT_BUS
		add_child(voice)
	for index in range(8):
		var voice := AudioStreamPlayer3D.new()
		voice.unit_size = 4.0
		voice.max_distance = BUG_STEP_DISTANCE
		voice.attenuation_filter_cutoff_hz = 3100.0
		_bug_step_voices.append(voice)
		voice.bus = COMBAT_BUS
		add_child(voice)
	for index in range(5):
		var voice := AudioStreamPlayer.new()
		voice.volume_db = -7.5
		_rifle_voices.append(voice)
		voice.bus = COMBAT_BUS
		add_child(voice)

func _exit_tree() -> void:
	if _combat_bus >= 0:
		AudioServer.set_bus_volume_db(_combat_bus, 0.0)
	_barrage_voice.stop()
	for voice in _players:
		voice.stop()
	for voice in _rifle_voices:
		voice.stop()
	for voice in _turret_voices:
		voice.stop()
	for voice in _service_voices:
		voice.stop()
	for voice in _bug_voices:
		voice.stop()
	for voice in _bug_step_voices:
		voice.stop()

func _physics_process(delta: float) -> void:
	_damage_sound_left = maxf(0.0, _damage_sound_left - delta)
	if _duck > 0.0:
		_duck = move_toward(_duck, 0.0, delta * 1.7)
		AudioServer.set_bus_volume_db(_combat_bus, -18.0 * _duck)
	for band in range(_bug_step_wait.size()):
		_bug_step_wait[band] = maxf(0.0, _bug_step_wait[band] - delta)

func play(kind: StringName) -> void:
	if not _clips.has(kind):
		return
	var profile: Array = MECHANICAL[kind] if MECHANICAL.has(kind) else PROFILES[kind]
	_play_local(_clips[kind], profile[1] if MECHANICAL.has(kind) else profile[4])

func reload_foley(cue: ReloadCue) -> void:
	const LEVELS := [-17.0, -13.0, -10.0, -13.0]
	_play_local(RELOAD_FOLEY[cue], LEVELS[cue], randf_range(0.97, 1.04))

func set_storm(strength: float) -> void:
	if strength <= 0.01:
		if _storm_voice.playing:
			_storm_voice.stop()
		return
	_storm_voice.volume_db = -20.0 + linear_to_db(strength)
	if not _storm_voice.playing:
		_storm_voice.play()

func step(on_deck: bool, gain_db: float) -> void:
	var bank := _deck_steps if on_deck else _sand_steps
	var surface := int(on_deck)
	var previous := _last_footstep[surface]
	var index := randi_range(0, bank.size() - (2 if previous >= 0 else 1))
	if previous >= 0 and index >= previous:
		index += 1
	_last_footstep[surface] = index
	_play_local(bank[index], (-15.0 if on_deck else -16.0) + gain_db, randf_range(0.97, 1.03))

func play_service(kind: StringName, at: Vector3) -> void:
	var voice := _service_voices[_next_service]
	_next_service = (_next_service + 1) % _service_voices.size()
	voice.global_position = at
	voice.stream = _clips[kind]
	voice.volume_db = MECHANICAL[kind][1]
	voice.play()

func _play_local(clip: AudioStreamWAV, volume_db: float, pitch := 1.0) -> void:
	var voice := _players[_next]
	_next = (_next + 1) % _players.size()
	voice.stream = clip
	voice.volume_db = volume_db
	voice.pitch_scale = pitch
	voice.play()

func barrage_warning() -> void:
	if AsterSettings.barrage_audio <= 0.0:
		return
	_barrage_voice.stream = _clips[&"barrage_alarm"]
	_barrage_voice.volume_db = -15.0 + linear_to_db(AsterSettings.barrage_audio)
	_barrage_voice.play()
	_play_local(_clips[&"barrage_drive"], -19.0 + linear_to_db(AsterSettings.barrage_audio))

func barrage_pulse(strength: float) -> void:
	strength *= AsterSettings.barrage_audio
	if strength < 0.06:
		return
	_duck = maxf(_duck, strength)
	AudioServer.set_bus_volume_db(_combat_bus, -18.0 * _duck)
	_barrage_voice.stream = _clips[&"barrage_ringing"]
	_barrage_voice.volume_db = -23.0 + linear_to_db(strength)
	_barrage_voice.play()

func artillery(origin: Vector3, pitch := 1.0, superheavy := false) -> void:
	if _turret_voices.is_empty() or (superheavy and AsterSettings.barrage_audio <= 0.0):
		return
	var voice := _turret_voices[_next_turret]
	_next_turret = (_next_turret + 1) % _turret_voices.size()
	if _artillery_wave == null:
		var samples := PackedByteArray()
		samples.resize(24000 * 2)
		var rng := RandomNumberGenerator.new()
		rng.seed = 160175
		var filtered := 0.0
		for index in range(24000):
			var time := float(index) / SAMPLE_RATE
			filtered = lerpf(filtered, rng.randf_range(-1.0, 1.0), 0.087)
			var thump := sin(TAU * (55.0 * time + 3.3 * (1.0 - exp(-12.0 * time)))) * exp(-7.8 * time)
			var blast := filtered * exp(-4.35 * time) * 2.4 + rng.randf_range(-1.0, 1.0) * exp(-38.0 * time) * 0.58
			samples.encode_s16(index * 2, roundi(clampf(thump * 0.63 + blast, -1.0, 1.0) * 30000.0))
		_artillery_wave = _wave(samples)
	voice.global_position = origin
	voice.pitch_scale = pitch
	voice.bus = &"Master" if superheavy else COMBAT_BUS
	voice.volume_db = -13.0 + linear_to_db(AsterSettings.barrage_audio) if superheavy else -13.0
	voice.stream = _artillery_wave
	voice.play()

func gauss(origin: Vector3, pitch := 1.0) -> void:
	if _gauss_wave == null:
		_gauss_wave = _gauss_clip()
	var voice := _turret_voices[_next_turret]
	_next_turret = (_next_turret + 1) % _turret_voices.size()
	voice.global_position = origin
	voice.pitch_scale = pitch
	voice.bus = COMBAT_BUS
	voice.volume_db = -8.0
	voice.stream = _gauss_wave
	voice.play()

func _gauss_clip() -> AudioStreamWAV:
	var count := roundi(SAMPLE_RATE * 1.10)
	var samples := PackedByteArray()
	samples.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2317
	var low := 0.0
	var mids := 0.0
	for index in range(count):
		var t := float(index) / SAMPLE_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.032)
		mids = lerpf(mids, noise, 0.17)
		var snap := (noise - mids) * 0.85 * exp(-t * 106.0)
		var crush := (mids * 1.8 + low * 2.6) * exp(-t * 11.0)
		var boom := sin(TAU * (42.0 * t + 2.15 * (1.0 - exp(-29.0 * t)))) * 0.94 * exp(-t * 8.3)
		var arc := sin(TAU * (86.0 * t + 5.7 * (1.0 - exp(-37.0 * t)))) * 0.17 * exp(-t * 21.0)
		var echo := (mids - low) * (exp(-absf(t - 0.15) * 23.0) * 0.21 + exp(-absf(t - 0.34) * 15.0) * 0.10)
		var envelope := smoothstep(0.0, 0.0015, t) * smoothstep(0.0, 0.10, 1.10 - t)
		samples.encode_s16(index * 2, roundi(tanh((snap + crush + boom + arc + echo) * envelope) * 29900.0))
	return _wave(samples)

func player_damage(amount: float) -> void:
	if _damage_sound_left > 0.0:
		return
	_damage_sound_left = 0.10
	_damage_voice.pitch_scale = randf_range(0.94, 1.04)
	_damage_voice.volume_db = lerpf(-7.0, -2.0, clampf(amount / 30.0, 0.0, 1.0))
	_damage_voice.play()

func quill_shot(point: Vector3) -> void:
	var voice := _bug_voices[_next_bug]
	_next_bug = (_next_bug + 1) % _bug_voices.size()
	voice.global_position = point
	voice.stream = _quill_wave
	voice.pitch_scale = randf_range(0.94, 1.07)
	voice.volume_db = -6.0
	voice.play()

func _impact_foley(quill: bool) -> AudioStreamWAV:
	var count := roundi(SAMPLE_RATE * 0.24)
	var samples := PackedByteArray()
	samples.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 34975 if quill else 94975
	var low := 0.0
	var mids := 0.0
	for index in range(count):
		var t := float(index) / SAMPLE_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.048)
		mids = lerpf(mids, noise, 0.37)
		var snap := (noise - mids) * (0.76 if quill else 0.30) * exp(-t * 92.0)
		var thump := (low * 1.9 + sin(TAU * (73.0 * t + 0.68 * (1.0 - exp(-52.0 * t)))) * 0.83) * exp(-t * 21.0)
		var sweep := sin(TAU * (340.0 * t + 3.7 * (1.0 - exp(-80.0 * t)))) * exp(-t * 28.0)
		var grit := (mids - low) * exp(-t * (18.0 if quill else 32.0))
		var signal_value := snap + thump + (sweep * 0.39 if quill else 0.0) + grit
		var envelope := smoothstep(0.0, 0.002, t) * smoothstep(0.0, 0.042, 0.24 - t)
		samples.encode_s16(index * 2, roundi(tanh(signal_value * envelope) * 29400.0))
	return _wave(samples)

func fire_at(heavy: bool, origin: Vector3, pitch := 1.0) -> void:
	if _rifle_voices.is_empty():
		return
	if heavy:
		var voice := _turret_voices[_next_turret]
		_next_turret = (_next_turret + 1) % _turret_voices.size()
		voice.global_position = origin
		voice.pitch_scale = pitch
		voice.bus = COMBAT_BUS
		voice.volume_db = -13.0
		voice.stream = _turret_clips[randi() % _turret_clips.size()]
		voice.play()
	else:
		var voice := _rifle_voices[_next_rifle]
		_next_rifle = (_next_rifle + 1) % _rifle_voices.size()
		voice.stream = _rifle_clips[randi() % _rifle_clips.size()]
		voice.play()

func special_impact(payload: AsterTurretTuning.Payload, point: Vector3) -> void:
	var listener := get_viewport().get_camera_3d()
	if listener == null or listener.global_position.distance_squared_to(point) > 72.0 * 72.0:
		return
	var now := Time.get_ticks_msec() * 0.001
	if now - _last_payload_impact[payload] < 0.12:
		return
	_last_payload_impact[payload] = now
	var clip: StringName = PAYLOAD_IMPACTS[payload]
	var voice := _turret_voices[_next_turret]
	_next_turret = (_next_turret + 1) % _turret_voices.size()
	voice.global_position = point
	voice.pitch_scale = randf_range(0.93, 1.07)
	voice.bus = COMBAT_BUS
	voice.volume_db = MECHANICAL[clip][1]
	voice.stream = _clips[clip]
	voice.play()

func bug_cue(cue: BugCue, point: Vector3) -> void:
	var listener := get_viewport().get_camera_3d()
	if listener == null or point.distance_squared_to(listener.global_position) > BUG_DISTANCE * BUG_DISTANCE:
		return
	var now := Time.get_ticks_msec() * 0.001
	var profile: Array = BUG_PROFILE[cue]
	if now - _last_bug_cue[cue] < float(profile[3]):
		return
	_last_bug_cue[cue] = now
	var voice := _bug_voices[_next_bug]
	_next_bug = (_next_bug + 1) % _bug_voices.size()
	var bank: Array = _bug_clips[cue]
	voice.stream = bank[randi() % bank.size()]
	voice.global_position = point
	voice.pitch_scale = randf_range(0.90, 1.11)
	voice.volume_db = profile[2]
	voice.play()

func bug_step(point: Vector3, hard_surface: bool, light: bool) -> void:
	var listener := get_viewport().get_camera_3d()
	if listener == null:
		return
	var distance_squared := point.distance_squared_to(listener.global_position)
	if distance_squared > BUG_STEP_DISTANCE * BUG_STEP_DISTANCE:
		return
	var band := 0 if distance_squared < 64.0 else 1
	if _bug_step_wait[band] > 0.0:
		return
	_bug_step_wait[band] = 0.047 if band == 0 else 0.10
	var bank := _bug_hard_steps if hard_surface else _bug_sand_steps
	var voice := _bug_step_voices[_next_bug_step]
	_next_bug_step = (_next_bug_step + 1) % _bug_step_voices.size()
	voice.stream = bank[randi() % bank.size()]
	voice.global_position = point
	voice.pitch_scale = randf_range(0.93, 1.07) * (1.13 if light else 1.0)
	voice.volume_db = (-12.0 if hard_surface else -10.0) - (2.0 if light else 0.0)
	voice.play()

func _bug_step_clip(hard_surface: bool, variant: int) -> AudioStreamWAV:
	var count := roundi(SAMPLE_RATE * (0.15 if hard_surface else 0.19))
	var data := PackedByteArray()
	data.resize(count * 2)
	var random := RandomNumberGenerator.new()
	random.seed = 31881 + variant * 163 + int(hard_surface) * 21
	var lag := random.randf_range(0.023, 0.047)
	var pitch := random.randf_range(82.0, 122.0)
	var bass := 0.0
	var grit := 0.0
	for index in range(count):
		var t := float(index) / SAMPLE_RATE
		var noise := random.randf_range(-1.0, 1.0)
		bass = lerpf(bass, noise, 0.061)
		grit = lerpf(grit, noise, 0.41)
		var second := maxf(0.0, t - lag)
		var taps := exp(-t * 45.0) * minf(t * 790.0, 1.0)
		taps += 0.65 * exp(-second * 82.0) * minf(second * 1040.0, 1.0)
		var thud := (bass * 2.1 + sin(TAU * pitch * t) * exp(-t * 52.0) * 0.31) * taps
		var scrape := (grit - bass) * (0.74 * taps + exp(-absf(t - lag - 0.032) * 35.0) * 0.36)
		var claw := (noise - grit) * taps * (0.92 if hard_surface else 0.28)
		var knock := sin(TAU * pitch * 7.18 * t) * exp(-t * 93.0) * taps * 0.27 if hard_surface else 0.0
		var fade := smoothstep(0.0, 0.026, float(count - index) / SAMPLE_RATE)
		data.encode_s16(index * 2, roundi(tanh((thud + scrape + claw + knock) * fade) * 29000.0))
	return _wave(data)

func _wall_strike_clip(variant: int) -> AudioStreamWAV:
	var count := roundi(SAMPLE_RATE * float(BUG_PROFILE[BugCue.STRUCTURE_HIT][0]))
	var data := PackedByteArray()
	data.resize(count * 2)
	var random := RandomNumberGenerator.new()
	random.seed = 38194 + variant * 79
	var weight := random.randf_range(71.0, 87.0)
	var recoil := random.randf_range(0.044, 0.079)
	var low := 0.0
	var grain := 0.0
	for index in range(count):
		var t := float(index) / SAMPLE_RATE
		var noise := random.randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.049)
		grain = lerpf(grain, noise, 0.27)
		var thud := (sin(TAU * weight * t) * 0.66 + sin(TAU * weight * 1.63 * t) * 0.25 + low * 1.8) * exp(-t * 28.0)
		var crack := (noise - grain * 0.67) * exp(-t * 181.0) * 1.28
		var scrape := (grain - low) * exp(-absf(t - recoil) * 51.0) * 0.58
		var crumbs := (noise - grain) * exp(-absf(t - recoil * 1.81) * 65.0) * 0.15
		var envelope := minf(t * 1700.0, 1.0) * smoothstep(0.0, 0.041, float(count - index) / SAMPLE_RATE)
		data.encode_s16(index * 2, roundi(tanh((thud + crack + scrape + crumbs) * envelope) * 31200.0))
	return _wave(data)

func _bug_clip(cue: int, variant: int) -> AudioStreamWAV:
	var profile: Array = BUG_PROFILE[cue]
	var count := roundi(SAMPLE_RATE * float(profile[0]))
	var data := PackedByteArray()
	data.resize(count * 2)
	var random := RandomNumberGenerator.new()
	random.seed = 6149 + cue * 421 + variant * 29
	var pitch := float(profile[1]) * random.randf_range(0.87, 1.17)
	var chatter := random.randf_range(10.0, 18.0)
	var phase := 0.0
	var throat := 0.0
	var grit := 0.0
	var impact := cue == BugCue.PLAYER_HIT
	for index in range(count):
		var t := float(index) / SAMPLE_RATE
		var progress := float(index) / count
		var noise := random.randf_range(-1.0, 1.0)
		throat = lerpf(throat, noise, 0.077)
		grit = lerpf(grit, noise, 0.36)
		var sweep := lerpf(1.58, 0.57 if cue == BugCue.DEATH else 0.95, progress)
		phase += TAU * pitch * sweep / SAMPLE_RATE
		var sound := 0.0
		if impact:
			var snap := (noise - grit * 0.62) * exp(-t * 144.0)
			var body := (sin(phase) * 0.85 + throat * 2.1) * exp(-t * 24.0)
			var ring := sin(phase * 4.73) * exp(-t * 34.0) * 0.04
			sound = (body + snap * 0.8 + ring) * minf(t * 1250.0, 1.0)
		else:
			var voice := sin(phase + sin(phase * 1.46) * 1.3) * 0.37 + sin(phase * 2.03) * 0.19
			var rasp := (grit - throat * 0.5) * 0.64 + throat * 0.93
			var pulse := 0.58 + 0.42 * pow((sin(TAU * t * chatter + sin(TAU * t * 4.1)) + 1.0) * 0.5, 2.0)
			var fade_in := smoothstep(0.0, 0.035 if cue == BugCue.CALL else 0.016, t)
			sound = (voice + rasp) * pulse * fade_in * pow(1.0 - progress, 1.5)
		var fade := smoothstep(0.0, 0.029, float(count - index) / SAMPLE_RATE)
		data.encode_s16(index * 2, roundi(tanh(sound * fade) * 30000.0))
	return _wave(data)

func _mechanical_clip(profile: Array) -> AudioStreamWAV:
	var count := roundi(float(profile[0]) * SAMPLE_RATE)
	var strokes: Array = profile[2]
	var data := PackedByteArray()
	data.resize(count * 2)
	var random := RandomNumberGenerator.new()
	random.seed = 8384 + count
	var tail := 0.0
	for index in range(count):
		var t := float(index) / SAMPLE_RATE
		var noise := random.randf_range(-1.0, 1.0)
		tail = lerpf(tail, noise, 0.27)
		var signal_value := 0.0
		for stroke: Vector3 in strokes:
			var age := t - stroke.x
			if age < 0.0 or age > 0.18:
				continue
			var phase := TAU * stroke.y * age
			var body := (sin(phase) * 0.48 + sin(phase * 2.53) * 0.17) * exp(-age * 47.0)
			var rattle := (noise * 0.25 + tail * 0.65) * exp(-age * 34.0)
			signal_value += stroke.z * (body + rattle) * minf(age * 1900.0, 1.0)
		var fade := smoothstep(0.0, 0.020, float(count - index) / SAMPLE_RATE)
		data.encode_s16(index * 2, roundi(tanh(signal_value * fade) * 30000.0))
	return _wave(data)

func _shot_clip(heavy: bool, variant: int) -> AudioStreamWAV:
	if heavy:
		return _turret_clip(variant)
	var count := roundi(SAMPLE_RATE * 0.19)
	var data := PackedByteArray()
	data.resize(count * 2)
	var random := RandomNumberGenerator.new()
	random.seed = 56537 + variant * 131
	var resonance := 108.0 + random.randf_range(-5.0, 5.0)
	var phase := 0.0
	var low := 0.0
	var mid := 0.0
	for i in range(count):
		var seconds := float(i) / SAMPLE_RATE
		var noise := random.randf_range(-1.0, 1.0)
		phase += TAU * (resonance + 96.0 * exp(-seconds * 63.0)) / SAMPLE_RATE
		low = lerpf(low, noise, 0.083)
		mid = lerpf(mid, noise, 0.26)
		var crack := (noise - mid * 0.71) * exp(-seconds * 92.0)
		var body := (sin(phase) * 0.75 + sin(phase * 1.87) * 0.20 + low * 1.08) * exp(-seconds * 37.0)
		var trail := (mid - low * 0.52) * (exp(-seconds * 19.0) + 0.26 * exp(-absf(seconds - 0.071) * 88.0))
		var envelope := minf(seconds * 1500.0, 1.0) * smoothstep(0.0, 0.035, float(count - i) / SAMPLE_RATE)
		var signal_value := (crack * 0.82 + body * 0.52 + trail * 0.46) * envelope
		data.encode_s16(i * 2, roundi(tanh(signal_value * 1.56) * 32000.0))
	return _wave(data)

func _turret_clip(variant: int) -> AudioStreamWAV:
	var count := roundi(SAMPLE_RATE * 0.32)
	var data := PackedByteArray()
	data.resize(count * 2)
	var random := RandomNumberGenerator.new()
	random.seed = 42809 + variant * 131
	var resonance := 49.0 + random.randf_range(-3.0, 3.0)
	var phase := 0.0
	var bass_noise := 0.0
	var thump_noise := 0.0
	var crack_noise := 0.0
	for i in range(count):
		var seconds := float(i) / SAMPLE_RATE
		var noise := random.randf_range(-1.0, 1.0)
		bass_noise = lerpf(bass_noise, noise, 0.029)
		thump_noise = lerpf(thump_noise, noise, 0.15)
		crack_noise = lerpf(crack_noise, noise, 0.31)
		phase += TAU * (resonance + 38.0 * exp(-seconds * 55.0)) / SAMPLE_RATE
		var body := (0.83 * sin(phase) + 0.32 * sin(phase * 2.03) + 1.95 * bass_noise) * exp(-seconds * 16.0)
		var mechanism := (thump_noise - bass_noise) * (exp(-seconds * 42.0) + 0.30 * exp(-absf(seconds - 0.043) * 68.0))
		var crack := (crack_noise + noise * 0.11) * exp(-seconds * 148.0)
		var envelope := minf(seconds * 1250.0, 1.0) * smoothstep(0.0, 0.042, float(count - i) / SAMPLE_RATE)
		data.encode_s16(i * 2, roundi(tanh((body * 0.98 + mechanism * 0.68 + crack * 0.49) * envelope) * 30200.0))
	return _wave(data)

func _make_clip(kind: StringName) -> AudioStreamWAV:
	var profile: Array = PROFILES[kind]
	var data := PackedByteArray()
	var count := roundi(float(profile[0]) * SAMPLE_RATE)
	data.resize(count * 2)
	var random := RandomNumberGenerator.new()
	random.seed = 4592 + count
	var phase := 0.0
	var filtered := 0.0
	for i in range(count):
		var progress := float(i) / count
		var pitch := lerpf(profile[1], profile[2], progress)
		phase += TAU * pitch / SAMPLE_RATE
		filtered = lerpf(filtered, random.randf_range(-1, 1), 0.52)
		var signal_value := lerpf(sin(phase) * 0.67 + sin(phase * 1.5) * 0.23, filtered, profile[3])
		var envelope := minf(float(i) / 95.0, 1.0) * pow(1.0 - progress, 2.1)
		data.encode_s16(i * 2, roundi(signal_value * envelope * 30700))
	return _wave(data)

func _wave(data: PackedByteArray) -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = SAMPLE_RATE
	clip.data = data
	return clip
