class_name AsterWeaponAudio
extends Node3D

const SHOT_VOICES := 8
const WET_VOICES := 4
# A single long simulation step can cross all three shell inserts and the final pump.
const MECHANICAL_VOICES := 4
const CASE_VOICES := 4
const CASE_DISTANCE := 10.0
const CASE_GAP := 0.075
const BLADE_DISTANCE := 8.0
const FAMILY := {
	&"rifle": &"Aster02", &"sniper": &"S12", &"launcher": &"RG4", &"lmg": &"M75", &"shotgun": &"DK12",
}
# Fractions of the actual animations in AsterPlayer._pose_reload and WeaponView.
# The DK-12 hand makes three full strokes between the grip transitions.
const RELOAD := {
	&"rifle": [[.24, &"reload_out"], [.72, &"reload_in"], [.86, &"reload_end"]],
	&"sniper": [[.24, &"reload_out"], [.72, &"reload_in"], [.80, &"bolt"]],
	&"launcher": [[.229, &"reload_out"], [.68, &"reload_in"], [.77, &"reload_end"]],
	&"lmg": [[.24, &"reload_out"], [.72, &"reload_in"], [.80, &"reload_end"]],
	&"shotgun": [[.25, &"shell"], [5./12., &"shell"], [7./12., &"shell"], [.77, &"pump"]],
}
const LEVEL_DB := {
	&"shot": -9.0, &"empty": -6.0, &"reload_out": -5.0, &"reload_in": -6.0, &"reload_end": -5.0,
	&"case": -9.0, &"bolt": -6.0, &"pump": -6.0, &"shell": -5.0, &"throw": -5.0,
	&"slash": -5.0, &"stab": -5.0, &"cut_hit": -5.0, &"stab_hit": -5.0,
}
const REPLIES := {&"canyon": &"wet_canyon", &"deck": &"wet_deck", &"hall": &"wet_hall"}

class Voice extends AudioStreamPlayer:
	var cue: StringName
	var family: StringName
	var fade: Tween

	func clear() -> void:
		if fade != null:
			fade.kill()
			fade = null
		stop()

	func cancel() -> void:
		if playing and fade == null:
			fade = create_tween()
			fade.tween_property(self, "volume_db", -60.0, .035)
			fade.tween_callback(stop)

var metrics := AsterAudioMetrics.new()
var shot_stats: Dictionary[StringName, Dictionary] = {}
var acoustics: AsterAcoustics
var _shots: Array[Voice] = []
var _wet: Array[Voice] = []
var _mechanics: Array[Voice] = []
var _casings: Array[AudioStreamPlayer3D] = []
var _blade: AudioStreamPlayer3D
var _previous: Dictionary[StringName, int] = {}
var _rng := RandomNumberGenerator.new()
var _eye: Camera3D
var _dry_trigger := false
var _pending_cycle: StringName = &""
var _case_left := 0.0

func setup(eye: Camera3D) -> void:
	_eye = eye
	_rng.randomize()
	for id in FAMILY:
		shot_stats[id] = {"events": 0, "requests": 0, "started": 0, "stolen": 0, "pool": 0, "peak": 0, "layers": 0}
	for index in SHOT_VOICES:
		_shots.append(_local("RifleShot%d" % index))
	for index in WET_VOICES:
		_wet.append(_local("WeaponReflection%d" % index))
	for index in MECHANICAL_VOICES:
		_mechanics.append(_local("RifleMechanism%d" % index))
	for index in CASE_VOICES:
		_casings.append(_world("RifleCase%d" % index, CASE_DISTANCE))
	_blade = _world("BladeHit", BLADE_DISTANCE)

func _local(label: String) -> Voice:
	var voice := Voice.new()
	voice.name = label
	voice.bus = &"Weapon"
	add_child(voice)
	return voice

func _world(label: String, limit: float) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.name = label
	voice.bus = &"Weapon"
	voice.top_level = true
	voice.attenuation_filter_db = 0.0
	voice.unit_size = 2.0
	voice.max_distance = limit
	add_child(voice)
	return voice

func _physics_process(delta: float) -> void:
	_case_left = maxf(0.0, _case_left - delta)

func shot(id: StringName = &"rifle") -> void:
	var stats := shot_stats[id]
	stats.events += 1
	metrics.count(&"events")
	if not can_process():
		return
	_pending_cycle = id if id in [&"sniper", &"shotgun"] else &""
	stats.requests += 1
	metrics.count(&"requests")
	var chosen: Voice
	var active := 0
	var oldest := .10
	# Only a tail may be replaced when a slow frame overlaps a previous burst.
	for voice in _shots:
		if voice.playing:
			active += 1
			if chosen == null or chosen.playing:
				var age := voice.get_playback_position()
				if age > oldest:
					oldest = age
					chosen = voice
		else:
			chosen = voice
	if not chosen:
		stats.pool += 1
		metrics.count(&"pool")
		return
	if chosen.playing:
		stats.stolen += 1
		metrics.count(&"stolen")
	var family: StringName = FAMILY[id]
	var variants: Array = AsterAudio05Bank.PROFILES[family][&"near"]
	var index := _variant(family, variants.size())
	_start(chosen, family, &"shot", variants[index], LEVEL_DB[&"shot"])
	_started(&"shot")
	stats.started += 1
	stats.peak = maxi(stats.peak, mini(active + 1, SHOT_VOICES))
	# Start the dry signal first. Room classification and capacity never gate it.
	if acoustics != null:
		_reflection(stats, family, index, active)

func _reflection(stats: Dictionary, family: StringName, index: int, active: int) -> void:
	for voice in _wet:
		if not voice.playing:
			var zone := acoustics.zone(_eye.global_position, _eye)
			var clip: AudioStreamWAV = AsterAudio05Bank.PROFILES[family][REPLIES[zone]][index]
			var level := float(LEVEL_DB[&"shot"]) - minf(6., active * 1.5)
			_start(voice, family, zone, clip, level)
			metrics.count(&"layers")
			stats.layers += 1
			return
	metrics.count(&"wet_pool")

func release_trigger() -> void:
	_dry_trigger = false

func empty() -> void:
	if _dry_trigger:
		metrics.count(&"rate")
		return
	_dry_trigger = true
	_action(&"Operator", &"empty")

func reload_progress(previous: float, current: float, id: StringName = &"rifle") -> void:
	for marker: Array in RELOAD[id]:
		if previous < marker[0] and current >= marker[0]:
			_action(FAMILY[id], marker[1])

# The view resets its age on fire and sets it to INF on weapon changes.
func cycle(id: StringName, previous: float, current: float) -> void:
	if id == _pending_cycle and previous < .09 and current >= .09:
		_pending_cycle = &""
		_action(FAMILY[id], &"bolt" if id == &"sniper" else &"pump")

func swing(stab: bool) -> void:
	_action(&"K9", &"stab" if stab else &"slash")

func throw_grenade() -> void:
	_action(&"Grenade", &"throw")

func blade_hit(stab: bool, at: Vector3) -> void:
	if not _nearby(at, BLADE_DISTANCE):
		return
	_world_action(_blade, &"K9", &"stab_hit" if stab else &"cut_hit", at)

func case_hit(at: Vector3, hard_support: bool, id: StringName = &"rifle") -> void:
	if not hard_support:
		metrics.count(&"events")
		metrics.count(&"surface")
		return
	if not _nearby(at, CASE_DISTANCE):
		return
	if _case_left > 0.0:
		metrics.count(&"rate")
		return
	for voice in _casings:
		if not voice.playing:
			_case_left = CASE_GAP
			_world_action(voice, &"DK12" if id == &"shotgun" else &"Operator", &"case", at)
			return
	metrics.count(&"pool")

func _nearby(at: Vector3, limit: float) -> bool:
	metrics.count(&"events")
	if not can_process() or not is_instance_valid(_eye):
		return false
	metrics.count(&"requests")
	if _eye.global_position.distance_squared_to(at) >= limit * limit:
		metrics.count(&"distance")
		return false
	return true

func cancel_reload() -> void:
	_pending_cycle = &""
	for voice in _mechanics:
		if voice.cue in [&"reload_out", &"reload_in", &"reload_end", &"bolt", &"pump", &"shell"]:
			voice.cancel()

func stop_all() -> void:
	_pending_cycle = &""
	release_trigger()
	_case_left = 0.0
	for group in [_shots, _wet, _mechanics]:
		for voice: Voice in group:
			voice.clear()
	for voice in _casings:
		voice.stop()
	_blade.stop()

func _action(family: StringName, cue: StringName) -> void:
	metrics.count(&"events")
	if not can_process():
		return
	metrics.count(&"requests")
	var chosen: Voice
	for voice in _mechanics:
		if not voice.playing:
			chosen = voice
			break
		if voice.fade != null:
			chosen = voice
	if chosen == null:
		metrics.count(&"pool")
		return
	_start(chosen, family, cue, _clip(family, cue), LEVEL_DB[cue])
	_started(cue)

func _start(voice: Voice, family: StringName, cue: StringName, clip: AudioStreamWAV, level: float) -> void:
	voice.clear()
	voice.family = family
	voice.cue = cue
	voice.volume_db = level
	voice.pitch_scale = 1.0
	voice.stream = clip
	voice.play()

func _world_action(voice: AudioStreamPlayer3D, family: StringName, cue: StringName, at: Vector3) -> void:
	voice.stop()
	voice.global_position = at
	voice.stream = _clip(family, cue)
	voice.pitch_scale = 1.0
	voice.volume_db = LEVEL_DB[cue]
	voice.max_db = LEVEL_DB[cue]
	voice.attenuation_filter_db = 0.0
	if voice == _blade and acoustics != null:
		acoustics.bind_voice(voice, null, LEVEL_DB[cue])
	voice.play()
	_started(cue)

func _clip(family: StringName, cue: StringName) -> AudioStreamWAV:
	var variants: Array = AsterAudio03Bank.ASTER[cue] if family == &"Operator" else AsterAudio05Bank.ACTIONS[family][cue]
	var key := StringName(family + "/" + cue)
	return variants[_variant(key, variants.size())]

func _variant(key: StringName, size: int) -> int:
	var previous: int = _previous.get(key, -1)
	var index := _rng.randi_range(0, size - (1 if previous < 0 else 2))
	if previous >= 0 and index >= previous:
		index += 1
	_previous[key] = index
	return index

func _started(cue: StringName) -> void:
	metrics.count(&"started")
	metrics.count_cue(cue)
