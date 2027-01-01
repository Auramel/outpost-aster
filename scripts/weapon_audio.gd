class_name AsterWeaponAudio
extends Node3D

const SHOT_VOICES := 8
const WET_VOICES := 4
# A long simulation step may cross several reload markers.
const MECHANICAL_VOICES := 4
const CASE_VOICES := 4
const CASE_DISTANCE := 10.0
const CASE_GAP := 0.075
const BLADE_DISTANCE := 8.0
const Personal = preload("res://scripts/stcs_audio.gd")
# Contact fraction, seconds to the matching transient, clip.
# Only the hand-held weapons use this animation clock.
const RELOAD := {
	&"rifle": [[.227, .065, &"out"], [.72, .627, &"in"], [.94, .421, &"end"]],
	&"sniper": [[.227, .130, &"out"], [.72, .066, &"in"], [.925, .248, &"close"]],
	&"launcher": [[.229, .130, &"out"], [.636, .331, &"in"], [.68, .202, &"end"]],
	&"lmg": [[.206, .190, &"lift"], [.227, .082, &"out"], [.746, .561, &"feed"],
		[.72, .114, &"in"], [.83, .087, &"end"], [.95, .242, &"charge"]],
	# Leave 139 ms of decay and one physics tick after the bolt returns.
	&"shotgun": [[.227, .088, &"out"], [.72, .415, &"in"], [.928, .454, &"end"]],
}
# The guard uses the procedural exchange above. Player contacts follow
# the two STCS takes, in source frames at 30 Hz, with the same WAV leads.
const LMG_EMPTY := [
	[25./331., .190, &"lift"], [73./331., .082, &"out"], [160./331., .114, &"in"],
	[218./331., .561, &"feed"], [240./331., .087, &"end"], [274./331., .242, &"charge"],
]
const LMG_RETAINED := [
	[25./270., .190, &"lift"], [76./270., .082, &"out"], [135./270., .114, &"in"],
	[193./270., .561, &"feed"], [215./270., .087, &"end"],
]
# The T-1 feed recording contains only the mechanism, never a second report.
const MOUNTED_FEED := AsterAudio05Bank.PROFILES[&"T1"][&"mech"]
const MountedReport := preload("res://scripts/mounted_report.gd")
const MOUNTED_PITCH := MountedReport.PITCH
const MOUNTED := [[.24, &"reload_out"], [.72, &"reload_in"], [.80, &"reload_end"]]
const Catalog := preload("res://scripts/weapon_tuning.gd")
const BOLT_START := Catalog.SNIPER_LIFT
const BOLT_RETURN := Catalog.SNIPER_FEED
const EMPTY_LIFT := .12  # reload_empty has its own timeline
const CUES := {
	&"out": &"reload_out", &"in": &"reload_in", &"end": &"reload_end",
	&"lift": &"cover_lift", &"feed": &"belt", &"charge": &"charge",
	&"open": &"bolt_open", &"close": &"bolt",
}
const LEVEL_DB := {
	&"shot": -9.0, &"empty": -6.0, &"reload_out": -12., &"reload_in": -11., &"reload_end": -11.,
	&"case": -9.0, &"bolt": -11., &"bolt_open": -11., &"pouch": -6.0, &"throw": -5.0,
	&"feed": -6., &"cover_lift": -12., &"belt": -12., &"charge": -11.,
	&"slash": -5.0, &"stab": -5.0, &"cut_hit": -5.0, &"stab_hit": -5.0,
}
const SHOT_TRIM_DB := {&"shotgun": -2.5, &"sniper": -2.5, &"launcher": -2.5}
const MOUNTED_DB := {&"reload_out": -5., &"reload_in": -6., &"reload_end": -5.}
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
var _takes: Dictionary[StringName, Array] = {}
var _rng := RandomNumberGenerator.new()
var _eye: Camera3D
var _dry_trigger := false
var _pending_cycle: StringName = &""
var _case_left := 0.0

func setup(eye: Camera3D) -> void:
	_eye = eye
	MountedReport.prepare()
	_rng.randomize()
	for id in Personal.PROFILES:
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

func shot(id: StringName = &"rifle", mounted := false) -> void:
	var stats := shot_stats[id]
	stats.events += 1
	metrics.count(&"events")
	if not can_process():
		return
	_pending_cycle = id if id == &"sniper" else &""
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
	var family: StringName = &"M75" if mounted else id
	var variants: Array = MountedReport.takes() if mounted else Personal.PROFILES[id][&"fire"]
	var index := _variant(family, variants.size())
	var pitch := MOUNTED_PITCH + _rng.randf_range(-.018, .018) if mounted else 1.
	var level := float(LEVEL_DB[&"shot"]) + float(SHOT_TRIM_DB.get(family, 0.))
	if family == &"lmg":
		level -= minf(3.2, active * .8)
	elif mounted:
		level += 1.5 - minf(2.4, active * .6)
	_start(chosen, family, &"shot", variants[index], level, pitch)
	_started(&"shot")
	stats.started += 1
	stats.peak = maxi(stats.peak, mini(active + 1, SHOT_VOICES))
	# Start the dry signal first. Room classification and capacity never gate it.
	if acoustics != null:
		_reflection(stats, family, index, active, level, pitch)
	if mounted:
		var feed := _variant(&"KP12/feed", MOUNTED_FEED.size())
		_action(&"KP12", &"feed", MOUNTED_FEED[feed], .94)

func _reflection(stats: Dictionary, family: StringName, index: int, active: int, dry_level: float, pitch: float) -> void:
	for voice in _wet:
		if not voice.playing:
			var zone := acoustics.zone(_eye.global_position, _eye)
			var clip: AudioStreamWAV = (AsterAudio05Bank.PROFILES[family][REPLIES[zone]][index] if family == &"M75"
				else Personal.PROFILES[family][zone][index])
			var level := dry_level - minf(6., active * 1.5)
			_start(voice, family, zone, clip, level, pitch)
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

func mounted_reload(previous: float, current: float) -> void:
	for event: Array in MOUNTED:
		if previous < event[0] and current >= event[0]:
			_action(&"M75", event[1])

func reload_progress(previous: float, current: float, id: StringName, retained: bool, duration: float) -> void:
	if id == &"sniper":
		# Both reload clips replace "shots". Only the empty one lifts the bolt.
		_pending_cycle = &""
		if not retained and previous * duration < EMPTY_LIFT and current * duration >= EMPTY_LIFT:
			_open_bolt()
	# Drop a stale fabric cue rather than burst a whole reach in one frame.
	var draw := .50 if id == &"launcher" else .505
	var events: Array = RELOAD[id]
	if id == &"lmg":
		draw = 99./270. if retained else 128./331.
		events = LMG_RETAINED if retained else LMG_EMPTY
	if previous < draw and current >= draw and current < .645:
		var gear: Array = AsterMovementBank.GEAR[&"crouch" if retained else &"stand"]
		_action(&"Gear", &"pouch", gear[_variant(&"pouch", gear.size())], 1., 0., -5. if retained else 0.)
	for event: Array in events:
		var part: StringName = event[2]
		# The retaining catch is already in the magazine's insertion sound.
		if retained and (part in [&"close", &"charge"] or (part == &"end" and id in [&"rifle", &"shotgun"])):
			continue
		var start: float = event[0] - event[1] / duration
		if previous < start and current >= start:
			var clip: AudioStreamWAV = Personal.ACTIONS[id][part]
			if part in [&"lift", &"feed"] and (current - start) * duration >= clip.get_length():
				continue
			_action(id, CUES[part], clip)

func _open_bolt() -> void:
	# Cue the actual slide. The source also contains an earlier hand tap.
	_action(&"sniper", &"bolt_open", Personal.ACTIONS[&"sniper"][&"open"], 1.08, .206)

# The view resets its age on fire and sets it to INF on weapon changes.
func cycle(id: StringName, previous: float, current: float) -> void:
	if id != &"sniper" or id != _pending_cycle:
		return
	if previous < BOLT_START and current >= BOLT_START:
		_open_bolt()
	if previous < BOLT_RETURN and current >= BOLT_RETURN:
		_pending_cycle = &""
		_action(id, &"bolt", Personal.ACTIONS[id][&"close"], 1.09, .052)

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
		if voice.cue == &"pouch" or CUES.values().has(voice.cue):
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

func _action(family: StringName, cue: StringName, clip: AudioStreamWAV = null, pitch := 1., offset := 0., trim := 0.) -> void:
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
	if clip == null:
		clip = _clip(family, cue)
	var level: float = MOUNTED_DB[cue] if family == &"M75" else LEVEL_DB[cue]
	_start(chosen, family, cue, clip, level + trim, pitch, offset)
	_started(cue)

func _start(voice: Voice, family: StringName, cue: StringName, clip: AudioStreamWAV, level: float, pitch := 1., offset := 0.) -> void:
	voice.clear()
	voice.family = family
	voice.cue = cue
	voice.volume_db = level
	voice.pitch_scale = pitch
	voice.stream = clip
	voice.play(offset)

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
	# Exhaust the takes in random order. Avoid a repeat at the boundary
	# without perturbing the game's global random sequence.
	var takes: Array = _takes.get(key, [])
	var count := takes.size()
	if count == 0:
		takes = range(size)
		_takes[key] = takes
		count = size
		if size > 1 and _previous.has(key):
			var last: int = _previous[key]
			takes[last] = takes.back()
			takes[-1] = last
			count -= 1
	var pick := _rng.randi_range(0, count - 1)
	var index: int = takes[pick]
	takes.remove_at(pick)
	_previous[key] = index
	return index

func _started(cue: StringName) -> void:
	metrics.count(&"started")
	metrics.count_cue(cue)
