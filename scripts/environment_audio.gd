class_name AsterEnvironmentAudio
extends Node

const BUS := &"Environment"
const SILENT_DB := -80.0
const ROOM_FADE_SECONDS := 0.72
const BED_FADE_SECONDS := 0.46
const INDOOR_OUTSIDE_GAIN := 0.13
const SIREN := preload("res://assets/audio/base/horde_siren.res")
const SIREN_LEVEL := -12.5
const SIREN_FADE := 0.28
const BREACH := preload("res://assets/audio/base/breach_siren.res")
const BREACH_LEVEL := -11.5
const BREACH_ATTACK := 0.045
const HORDE_DUCK_DB := 6.0
const BED_LEVELS := {
	&"canyon_loop": -10.0,
	&"storm_loop": -12.0,
	&"sand_loop": -15.0,
	&"room_loop": -10.0,
}

class Bed:
	var player: AudioStreamPlayer
	var gain := 0.0

var metrics := AsterAudioMetrics.new()
var active_loops := 0
var peak_voices := 0
var room_mix := 0.0
var weather_mix := 0.0

var _daylight: AsterDaylight
var _player: AsterPlayer
var _beds: Dictionary[StringName, Bed] = {}
var _siren: AudioStreamPlayer3D
var _siren_gain := 0.0
var _alert := false
var _breach: AudioStreamPlayer3D
var _breach_gain := 0.0
var _intrusion := false
var _gust: AudioStreamPlayer
var _gust_wait := 0.0
var _gust_index := -1
var _rng := RandomNumberGenerator.new()


func setup(daylight: AsterDaylight, player: AsterPlayer) -> void:
	_daylight = daylight
	_player = player
	_rng.randomize()
	for key: StringName in BED_LEVELS:
		var bed := Bed.new()
		bed.player = _make_player(String(key).to_pascal_case())
		bed.player.stream = AsterAudio03Bank.ENVIRONMENT[key][0]
		_beds[key] = bed
	_siren = _alarm("HordeSiren", SIREN, AsterCommandLift.CENTER + Vector3.UP * 4.0)
	_breach = _alarm("BreachSiren", BREACH, AsterCanyonEntry.anchor(false) + Vector3(0, 9.5, -1.0))
	_gust = _make_player("Gust")
	_gust_wait = _rng.randf_range(12.0, 22.0)
	set_process(true)


func _alarm(label: String, clip: AudioStreamWAV, point: Vector3) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.name = label
	voice.bus = BUS
	voice.stream = clip
	voice.position = point
	voice.unit_size = 44.0
	voice.max_distance = 240.0
	voice.volume_db = SILENT_DB
	voice.max_db = SILENT_DB
	add_child(voice)
	return voice


func _make_player(label: String) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.name = label
	voice.bus = BUS
	voice.volume_db = SILENT_DB
	add_child(voice)
	return voice


func _process(delta: float) -> void:
	if not is_instance_valid(_daylight) or not is_instance_valid(_player):
		return
	var inside := AsterCommandLift.INTERIOR.has_point(_player.eye.global_position)
	room_mix = move_toward(room_mix, 1.0 if inside else 0.0, delta / ROOM_FADE_SECONDS)
	var outside := lerpf(1.0, INDOOR_OUTSIDE_GAIN, room_mix)
	var strength := _daylight.storm_strength
	weather_mix = smoothstep(0.06, 0.92, strength)
	_set_bed(&"canyon_loop", outside * (1.0 - weather_mix), delta)
	_set_bed(&"storm_loop", outside * weather_mix, delta)
	_set_bed(&"sand_loop", outside * 0.66 * smoothstep(0.34, 0.99, strength), delta)
	_set_bed(&"room_loop", room_mix, delta)
	_tick_gust(delta, outside)
	if _intrusion or _breach_gain > 0.0:
		_breach_gain = _fade_alarm(_breach, _breach_gain, _intrusion, BREACH_LEVEL, delta)
	if _alert or _siren_gain > 0.0:
		# Keep the horde steady between the breach recording's closely spaced pulses.
		var duck := HORDE_DUCK_DB * _breach_gain
		_siren_gain = _fade_alarm(_siren, _siren_gain, _alert, SIREN_LEVEL - duck, delta)
	peak_voices = maxi(peak_voices, active_loops + int(_gust.playing))


func set_horde_alert(enabled: bool) -> void:
	if _alert == enabled or not is_processing():
		return
	_alert = enabled
	_set_alarm(_siren, &"horde_siren", enabled, _siren_gain)


func set_breach_alert(enabled: bool) -> void:
	if _intrusion == enabled or not is_processing():
		return
	_intrusion = enabled
	_set_alarm(_breach, &"breach_siren", enabled, _breach_gain)


func _set_alarm(voice: AudioStreamPlayer3D, cue: StringName, enabled: bool, gain: float) -> void:
	if enabled and not voice.playing:
		metrics.count(&"loop_requests")
		voice.play()
		metrics.count(&"loop_started")
		metrics.count_cue(cue)
		active_loops += 1
	elif not enabled and gain == 0.0:
		_stop_alarm(voice)


func _fade_alarm(voice: AudioStreamPlayer3D, gain: float, active: bool, db: float, delta: float) -> float:
	var fade := BREACH_ATTACK if active and voice == _breach else SIREN_FADE
	gain = move_toward(gain, 1.0 if active else 0.0, delta / fade)
	if gain == 0.0:
		_stop_alarm(voice)
		return 0.0
	var level := db + linear_to_db(gain)
	if not is_equal_approx(voice.volume_db, level):
		voice.volume_db = level
		voice.max_db = level
	return gain


func _stop_alarm(voice: AudioStreamPlayer3D) -> void:
	if voice.playing:
		voice.stop()
		voice.volume_db = SILENT_DB
		voice.max_db = SILENT_DB
		metrics.count(&"loop_stopped")
		active_loops -= 1


func _set_bed(key: StringName, target_gain: float, delta: float) -> void:
	var bed: Bed = _beds[key]
	if target_gain > 0.001 and not bed.player.playing:
		metrics.count(&"loop_requests")
		if bed.player.stream == null:
			metrics.count(&"missing")
			return
		bed.player.volume_db = SILENT_DB
		bed.player.play()
		metrics.count(&"loop_started")
		active_loops += 1
		metrics.count_cue(key)
	var next_gain := move_toward(bed.gain, target_gain, delta / BED_FADE_SECONDS)
	if next_gain == bed.gain:
		return
	bed.gain = next_gain
	if bed.gain <= 0.001 and target_gain <= 0.001:
		_stop_bed(bed)
	else:
		bed.player.volume_db = float(BED_LEVELS[key]) + linear_to_db(maxf(bed.gain, 0.0001))


func _tick_gust(delta: float, outside: float) -> void:
	var gain := outside * (1.0 - weather_mix)
	if _gust.playing:
		_gust.volume_db = -14.0 + linear_to_db(maxf(gain, 0.0001))
		return
	_gust_wait -= delta
	if _gust_wait > 0.0:
		return
	_gust_wait = _rng.randf_range(15.0, 28.0)
	metrics.count(&"events")
	metrics.count(&"requests")
	if room_mix > 0.25 or weather_mix > 0.24:
		metrics.count(&"rate")
		return
	var clips: Array = AsterAudio03Bank.ENVIRONMENT[&"gust"]
	var index := _rng.randi_range(0, clips.size() - (1 if _gust_index < 0 else 2))
	if _gust_index >= 0 and index >= _gust_index:
		index += 1
	var stream := clips[index] as AudioStreamWAV
	if stream == null:
		metrics.count(&"missing")
		return
	_gust_index = index
	_gust.stream = stream
	_gust.volume_db = -14.0 + linear_to_db(maxf(gain, 0.0001))
	_gust.play()
	metrics.count(&"started")
	metrics.count_cue(&"gust")


func _stop_bed(bed: Bed) -> void:
	bed.gain = 0.0
	if bed.player.playing:
		bed.player.stop()
		metrics.count(&"loop_stopped")
		active_loops -= 1


func stop_all() -> void:
	set_process(false)
	_alert = false
	_intrusion = false
	_siren_gain = 0.0
	_breach_gain = 0.0
	_stop_alarm(_siren)
	_stop_alarm(_breach)
	for bed: Bed in _beds.values():
		_stop_bed(bed)
	if is_instance_valid(_gust):
		_gust.stop()
