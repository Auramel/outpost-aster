class_name AsterSpatialReports
extends Node3D
## One dry report per event. Distance pairs, shell contacts and echoes can
## occupy spare seats only. The pool size includes every extra voice.
const Bank = preload("res://scripts/audio_05_bank.gd")
const VIEWS := [&"near", &"mid", &"far"]
const REPLIES := {&"canyon": &"wet_canyon", &"deck": &"wet_deck", &"hall": &"wet_hall"}
const LAST_VARIANT := &"aster_turret_last_variant"
const STEAL_RATIO := .62

class Voice extends AudioStreamPlayer3D:
	var family: StringName
	var layer: StringName
	var attack := 0.
	var rms := 0.
	var level := 0.
	var acoustics: AsterAcoustics
	var tail_fade: Tween
	var companion: Voice
	var full_level := 0.
	var onset := 0.

	func fade(reduction: float) -> void:
		set_level(onset - reduction)

	func detach() -> void:
		if companion:
			companion.companion = null
			companion = null

	func reclaim() -> void:
		if layer == &"pair" and companion and companion.playing:
			# Preserve the fade and occlusion if we lose a perspective mid-tail.
			var reduction := companion.onset - companion.level
			companion.onset = companion.full_level
			companion.fade(reduction)
		detach()

	func set_level(db: float) -> void:
		level = db
		if acoustics:
			acoustics.set_level(self, db)
		else:
			volume_db = db
			max_db = db

	func clear() -> void:
		detach()
		if tail_fade:
			tail_fade.kill()
			tail_fade = null
		stop()

var acoustics: AsterAcoustics
var metrics := AsterAudioMetrics.new()
var _voices: Array[Voice] = []
var _rng := RandomNumberGenerator.new()
var _previous: Dictionary[StringName, int] = {}
var _reserve := 0
var _extra_limit := 0
var _idle: Array[Voice] = []
var _extras := 0

func _allocate(limit: int, spare: int, extras: int) -> void:
	_rng.randomize()
	_reserve = spare
	_extra_limit = extras
	for i in limit:
		var v := Voice.new()
		v.name = "Report%d" % i
		v.top_level = true
		v.attenuation_filter_db = 0.
		add_child(v)
		_voices.append(v)
		_idle.append(v)
		v.finished.connect(_release.bind(v))

func _release(v: Voice) -> void:
	v.detach()
	if v.layer != &"dry":
		_extras -= 1
	_idle.append(v)

func _listener() -> Node3D:
	var ear: Node3D = get_viewport().get_audio_listener_3d()
	return ear if ear else get_viewport().get_camera_3d()

func _index(id: StringName, size: int, source: Node3D) -> int:
	var prev: int = int(source.get_meta(LAST_VARIANT, -1)) if source else _previous.get(id, -1)
	var skip := prev >= 0 and prev < size and size > 1
	var index := _rng.randi_range(0, size - (2 if skip else 1))
	if skip and index >= prev:
		index += 1
	if source:
		source.set_meta(LAST_VARIANT, index)
	else:
		_previous[id] = index
	return index

# Continuous position on the three microphone perspectives. Anchor values 0/1/2
# play one voice. Intermediate values are linear-amplitude weights, frozen on onset.
static func perspective(metres: float, anchors: Vector4) -> float:
	if metres <= anchors.y:
		return smoothstep(anchors.x, anchors.y, metres)
	return 1. + smoothstep(anchors.y, anchors.z, metres)

static func _score(metres: float, unit: float, limit: float, db: float) -> float:
	return db_to_linear(db) * unit / maxf(unit, metres) * maxf(0., 1. - metres / limit)

func _primary(ear: Vector3, priority: float) -> Voice:
	if not _idle.is_empty():
		return _idle.pop_back()
	if _extras:
		var secondary: Voice
		for v in _voices:
			if v.layer != &"dry" and (not secondary or v.volume_db < secondary.volume_db):
				secondary = v
		if secondary:
			metrics.count(&"layer_reclaimed")
			_extras -= 1
			secondary.reclaim()
			return secondary
	var quietest: Voice
	priority *= STEAL_RATIO
	for v in _voices:
		var age := v.get_playback_position()
		if age < v.attack:
			continue
		var decay := maxf(.01, v.stream.get_length() - v.attack)
		var remaining := 1. - smoothstep(0., decay, age - v.attack)
		var current := _score(ear.distance_to(v.global_position), v.unit_size, v.max_distance,
			v.volume_db + v.rms) * lerpf(.04, .60, remaining)
		if current < priority:
			quietest = v
			priority = current
	if quietest:
		metrics.count(&"stolen")
	return quietest

func _spare() -> Voice:
	# The primary seat is already reserved, including when both layers start
	# in the same tick. Only naturally finished players return via _release.
	if _extras >= _extra_limit or _idle.size() <= _reserve:
		return null
	return _idle.pop_back()

func _start(voice: Voice, layer: StringName, clip: AudioStreamWAV, id: StringName,
		source: Node3D, at: Vector3, bus: StringName, level: float, unit: float, limit: float,
		attack := 0., rms := 0., tail := 0.) -> void:
	voice.clear()
	voice.bus = bus
	voice.family = id
	voice.layer = layer
	voice.attack = attack
	voice.rms = rms
	voice.stream = clip
	voice.pitch_scale = 1.
	voice.global_position = at
	voice.unit_size = unit
	voice.max_distance = limit
	voice.acoustics = acoustics
	voice.onset = level
	voice.full_level = level
	voice.level = level
	if acoustics:
		acoustics.bind_voice(voice, source, level)
	else:
		voice.set_level(level)
	voice.play()
	if layer != &"dry":
		_extras += 1
		metrics.count(&"layers")
		metrics.count(layer)
	if tail > 0.:
		voice.tail_fade = voice.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
		voice.tail_fade.tween_method(voice.fade, 0., tail, clip.get_length() * .5).set_delay(attack)

func _report(id: StringName, cue: StringName, source: Node3D, at: Vector3, ear: Vector3,
		bus: StringName, level: float, unit: float, attack: float, rms: float, tail := 0.) -> bool:
	var metres := ear.distance_to(at)
	var anchors: Vector4 = Bank.ANCHORS[id]
	if metres >= anchors.w:
		metrics.count(&"distance")
		return false
	var voice := _primary(ear, _score(metres, unit, anchors.w, level + rms))
	if not voice:
		metrics.count(&"pool")
		return false
	var clips: Dictionary = Bank.PROFILES[id]
	var index := _index(id, clips.near.size(), source)
	var blend := perspective(metres, anchors)
	var dominant := roundi(blend)
	var weight := absf(blend - dominant)
	# Reserve a second seat before setting the dominant gain. With one seat
	# the dominant perspective retains the full report level.
	var second: Voice
	if weight > .001:
		second = _spare()
		if not second:
			metrics.count(&"simplified")
	var primary_db := level + linear_to_db(1. - weight) if second else level
	_start(voice, &"dry", clips[VIEWS[dominant]][index], id, source, at, bus, primary_db,
		unit, anchors.w, attack, rms, tail)
	metrics.count(&"started")
	metrics.count_cue(cue)
	if second:
		var other := dominant + (1 if blend > dominant else -1)
		_start(second, &"pair", clips[VIEWS[other]][index], id, source, at, bus,
			level + linear_to_db(weight), unit, anchors.w, attack, rms, tail)
		voice.full_level = level
		voice.companion = second
		second.companion = voice
	if metres < anchors.x * 2. and clips.has(&"mech"):
		var mech := _spare()
		if mech:
			var gain := 1. - smoothstep(anchors.x, anchors.x * 2., metres)
			_start(mech, &"mech", clips.mech[index], id, source, at, bus,
				level + linear_to_db(maxf(.0001, gain)), unit, anchors.w)
		else:
			metrics.count(&"mech_dropped")
	if metres < anchors.y and acoustics:
		var wet := _spare()
		if wet:
			var zone := acoustics.zone(at, source)
			var gain := 1. - smoothstep(anchors.x, anchors.y, metres)
			var density := smoothstep(.2, .8, float(_voices.size() - _idle.size() - 1) / _voices.size())
			_start(wet, &"wet", clips[REPLIES[zone]][index], id, source, at, bus,
				level + linear_to_db(maxf(.0001, gain)) - 7. * density, unit, anchors.w)
		else:
			metrics.count(&"wet_dropped")
	return true

func stop_all() -> void:
	_idle.clear()
	_extras = 0
	for v in _voices:
		v.clear()
		_idle.append(v)
