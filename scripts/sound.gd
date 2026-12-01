class_name AsterSound
extends Node

const Catalog = preload("res://scripts/audio_catalog.gd")
const Mix = preload("res://scripts/audio_mix.gd")
const Review = preload("res://scripts/audio_review_catalog.gd")
const Diagnostics = preload("res://scripts/audio_diagnostics.gd")
const WORLD_VOICES := 26
const LOCAL_VOICES := 8
const LOOP_VOICES := 8
const OCCLUSION_RAYS := 4
const OCCLUSION_PERIOD := 0.064
const LOOP_PERIOD := 0.067
const MIN_VOLUME_DB := -70.0
const WEATHER := Catalog.WEATHER
enum BugCue { CALL, HURT, DEATH, WINDUP, STRUCTURE_HIT, PLAYER_HIT, ARMOR_HIT }
enum ReloadCue { CATCH, MAG_OUT, MAG_IN, ACTION }
enum Surface { SAND, CONCRETE, METAL }

class Voice:
	var world: AudioStreamPlayer3D
	var local: AudioStreamPlayer
	var id: StringName
	var cue: Catalog.Cue
	var until := 0.0
	var rank := 0.0
	var gain_db := 0.0
	var weight := 1.0
	var occlusion := 0.0
	var blocked := 0.0
	var point := Vector3.ZERO
	var facing := Vector3.ZERO
	var band := -1
	var emitter := 0
	var origin_id := 0
	var fixed_band := false

class Emitter:
	var id: StringName
	var point: Vector3
	var speed: Vector3
	var gain: float
	var pitch: float
	var expiry: float

class Announcement:
	var id: StringName
	var priority: int
	var expires: float

class Audition:
	var cue: Catalog.Cue
	var variant: int
	# -1 follows the listener, -2 sum of the layers, 0-2 isolates one layer.
	var band: int
	var duration := 0.0

var catalog := Catalog.build()
var score: AsterAudioScore
var diagnostics: Diagnostics
var audition_only := false
var audition_open_air := false
var _review_aux := {}
var _world: Array[Voice] = []
var _local: Array[Voice] = []
var _loops: Array[Voice] = []
var _weather: Array[AudioStreamPlayer] = []
var _command := AudioStreamPlayer.new()
var _command_queue: Array[Announcement] = []
var _command_current: Announcement
var _command_recent := {}
var _command_resume := 0.0
var _last_variant := {}
var _recent := {}
var _families := {}
var _received := {}
var _emitters := {}
var _occlusion_cache := {}
var _rng := RandomNumberGenerator.new()
var _clock := 0.0
var _sweep_at := 0.0
var _loops_at := 0.0
var _occlusion_at := 0.0
var _spatial_delta := 0.0
var _ray_cursor := 0
var _listener: Camera3D
var _listener_at := Vector3.ZERO
var _listener_speed := Vector3.ZERO
var _listener_valid := false
var _inside := false
var _shelter := 0.0
var _storm := 0.0
var _night := 0.0
var _duck := 0.0
var _barrage_duck := 0.0
var _debug := false
var _defeated := false
var _warm: Array = []
var last_event := {}
var event_counts := {}
var stats := {"requests": 0, "played": 0, "culled": 0, "limited": 0, "stolen": 0, "rays": 0,
	"peak_world": 0, "peak_loops": 0, "peak_local": 0, "peak_total": 0, "update_us": 0, "dispatch_us": 0, "updates": 0}
var _samples: Dictionary = {}

func _ready() -> void:
	Mix.ensure()
	AsterSettings.apply_volume()
	_rng.randomize()
	_debug = OS.get_cmdline_user_args().has("--automated") or OS.get_cmdline_user_args().has("--audio-capture")
	for index in WORLD_VOICES:
		_world.append(_spatial_voice(false))
	for index in LOOP_VOICES:
		_loops.append(_spatial_voice(true))
	for index in LOCAL_VOICES:
		var slot := Voice.new()
		slot.local = AudioStreamPlayer.new()
		slot.local.max_polyphony = 1
		add_child(slot.local)
		_local.append(slot)
	_command.bus = Mix.VOICE
	_command.volume_db = -6.0
	add_child(_command)
	_command.finished.connect(_spoken)
	for file in WEATHER:
		var player := AudioStreamPlayer.new()
		player.bus = Mix.AMBIENCE
		player.volume_db = MIN_VOLUME_DB
		player.stream = loop_stream(file)
		add_child(player)
		_weather.append(player)
	score = AsterAudioScore.new()
	add_child(score)
	if audition_only:
		return
	score.set_state(AsterAudioScore.State.CALM)
	for id in catalog:
		var cue: Catalog.Cue = catalog[id]
		if cue.looped:
			continue
		for bank in [cue.clips, cue.middle, cue.far]:
			for file in bank:
				if file not in _warm:
					_warm.append(file)

func _spatial_voice(moving: bool) -> Voice:
	var slot := Voice.new()
	slot.world = AudioStreamPlayer3D.new()
	slot.world.max_polyphony = 1
	slot.world.area_mask = 0
	slot.world.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	slot.world.panning_strength = 0.89
	add_child(slot.world)
	if moving:
		# Positions can be restored or reassigned. Estimate Doppler from gameplay velocity.
		slot.world.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	return slot

static func sample(file: String) -> AudioStream:
	return Catalog.load_sample(file)

func _sample(file: String) -> AudioStream:
	if not _samples.has(file):
		_samples[file] = sample(file)
	return _samples[file]

static func loop_stream(file: String) -> AudioStream:
	var clip := sample(file) as AudioStreamOggVorbis
	if clip:
		clip.loop = true
	return clip

static func one_pass(clip: AudioStream) -> AudioStream:
	if clip is AudioStreamOggVorbis and clip.loop:
		var playable := clip.duplicate() as AudioStreamOggVorbis
		playable.loop = false
		return playable
	if clip is AudioStreamWAV and clip.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		var playable := clip.duplicate() as AudioStreamWAV
		playable.loop_mode = AudioStreamWAV.LOOP_DISABLED
		return playable
	return clip

func _spatial_route(bus: StringName, point: Vector3) -> StringName:
	return bus if audition_open_air else Mix.route(bus, _inside and point.distance_to(_listener_at) < 14.0)

func attach_diagnostics(value: Diagnostics) -> void:
	diagnostics = value
	score.diagnostics = value

func apply_diagnostic_filters() -> void:
	if diagnostics == null:
		return
	for pool in [_world, _local, _loops]:
		for slot: Voice in pool:
			if slot.cue == null or (slot.emitter == 0 and slot.until <= _clock):
				continue
			var origin := _origin_from_id(slot.origin_id if slot.emitter == 0 else slot.emitter >> 3)
			if not diagnostics.allowed(slot.id, origin):
				_stop_slot(slot)
				_reject(slot.id, &"filter")
	for index in _weather.size():
		if _weather[index].playing and not diagnostics.allowed(Review.weather_id(index)):
			_weather[index].stop()
			_weather[index].volume_db = MIN_VOLUME_DB
	if _command_current != null and not diagnostics.allowed(Review.announcement_id(_command_current.id)):
		_reject(Review.announcement_id(_command_current.id), &"filter")
		_command.stop()
		_spoken()
	score.apply_diagnostic_filter()
	_loops_at = 0.0

func apply_review_overrides(overrides: Dictionary) -> void:
	catalog = Catalog.build()
	_review_aux.clear()
	for id: StringName in overrides:
		if catalog.has(id):
			catalog[id] = catalog[id].with_parameters(overrides[id])
		else:
			_review_aux[id] = overrides[id]
	score.review_overrides = _review_aux

func stop_audition() -> void:
	if not audition_only:
		return
	for pool in [_world, _local, _loops]:
		for slot: Voice in pool:
			_stop_slot(slot)
	_emitters.clear()
	_recent.clear()
	_families.clear()
	_command.stop()
	_command_current = null
	for player in _weather:
		player.stop()
	score.stop_audition()

func audition(entry: Review.Entry, values: Dictionary, variant: int, band: int, point: Vector3, facing: Vector3) -> float:
	if not audition_only:
		return 0.0
	stop_audition()
	if not Mix.audible(entry.cue.bus):
		return 0.0
	var cue := entry.cue.with_parameters(values)
	var variant_index := clampi(variant, 0, cue.clips.size() - 1)
	match entry.kind:
		Review.Kind.EFFECT:
			var request := Audition.new()
			request.cue = cue
			request.variant = variant_index
			request.band = band
			_update_listener(0.0)
			_emit_event(entry.id, point if cue.radius > 0.0 else Vector3.INF, 1.0, 1.0, facing, null, request)
			return request.duration
		Review.Kind.MUSIC:
			return score.audition(entry.index, variant_index, values)
		Review.Kind.ANNOUNCEMENT:
			var key := StringName(str(entry.id).get_slice("/", 1))
			var announcement := Announcement.new()
			announcement.id = key
			announcement.priority = roundi(cue.priority)
			return _play_announcement(announcement, cue.pitch, cue.gain_db)
		Review.Kind.WEATHER:
			var player := _weather[entry.index]
			var clip := _sample(cue.clips[variant_index])
			if clip == null:
				return 0.0
			player.stream = one_pass(clip)
			player.pitch_scale = cue.pitch
			player.volume_db = cue.gain_db
			player.play()
			return clip.get_length() / cue.pitch
	return 0.0

func _stop_slot(slot: Voice) -> void:
	if slot.world != null:
		slot.world.stop()
	else:
		slot.local.stop()
	slot.until = 0.0
	slot.emitter = 0

static func _origin_from_id(id: int) -> Object:
	return instance_from_id(id) if id > 0 and is_instance_id_valid(id) else null

func _process(delta: float) -> void:
	var began := Time.get_ticks_usec()
	_clock += delta
	_update_listener(delta)
	if _clock >= _loops_at:
		_loops_at = _clock + LOOP_PERIOD
		_select_loops()
	_update_loops(delta)
	if _clock >= _sweep_at:
		_sweep_at = _clock + 1.0
		_expire(_recent)
		_expire(_families)
		_expire(_received)
		_expire(_occlusion_cache, 1)
	_barrage_duck = move_toward(_barrage_duck, 0.0, delta * 0.84)
	_duck = move_toward(_duck, 1.0 if _command_current else 0.0, delta * (6.0 if _command_current else 2.0))
	if not audition_only:
		_set_weather_mix(delta)
	if score:
		score.duck_db = -5.0 * _duck - 4.0 * _barrage_duck
	if _command_current == null and _clock >= _command_resume:
		_next_announcement()
	for index in mini(4, _warm.size()):
		_sample(_warm.pop_back())
	if _debug:
		var world_count := 0
		var local_count := 0
		var loop_count := 0
		for slot in _world:
			world_count += int(slot.until > _clock)
		for slot in _local:
			local_count += int(slot.until > _clock)
		for slot in _loops:
			loop_count += int(slot.emitter != 0)
		stats.peak_world = maxi(world_count, stats.peak_world)
		stats.peak_local = maxi(local_count, stats.peak_local)
		stats.peak_loops = maxi(loop_count, stats.peak_loops)
		stats.peak_total = maxi(world_count + local_count + loop_count + int(_command.playing), stats.peak_total)
		stats.update_us += Time.get_ticks_usec() - began
		stats.updates += 1

func _update_listener(delta: float) -> void:
	_listener = get_viewport().get_camera_3d()
	if not is_instance_valid(_listener):
		_listener_valid = false
		return
	var point := _listener.global_position
	var travel := point - _listener_at
	var speed := travel / maxf(delta, 0.001) if _listener_valid and travel.length_squared() < 36.0 else Vector3.ZERO
	_listener_speed = _listener_speed.lerp(speed, minf(delta * 12.0, 1.0))
	_listener_at = point
	_listener_valid = true

func listener_position() -> Vector3:
	if _listener_valid:
		return _listener_at
	var listener := get_viewport().get_camera_3d()
	return listener.global_position if is_instance_valid(listener) else Vector3.INF

func _physics_process(delta: float) -> void:
	if not _listener_valid:
		return
	if _clock >= _occlusion_at:
		_occlusion_at = _clock + OCCLUSION_PERIOD
		_refresh_occlusion()
	_spatial_delta += delta
	if _spatial_delta < 0.031:
		return
	for slot in _world:
		if slot.until > _clock:
			_apply_spatial(slot, _spatial_delta)
	_spatial_delta = 0.0

func _refresh_occlusion() -> void:
	var count := _world.size() + _loops.size()
	var queries := 0
	for offset in count:
		var slot := _world[_ray_cursor] if _ray_cursor < _world.size() else _loops[_ray_cursor - _world.size()]
		_ray_cursor = (_ray_cursor + 1) % count
		if slot.cue == null or (slot.emitter == 0 and slot.until <= _clock):
			continue
		var distance := _listener_at.distance_to(slot.point)
		if distance < 1.2 or distance > 120.0:
			slot.blocked = 0.0
			continue
		var key := _occlusion_key(slot.point)
		var cached: Array = _occlusion_cache.get(key, [])
		if not cached.is_empty() and cached[1] > _clock:
			slot.blocked = cached[0]
			continue
		var ray := _listener_at.direction_to(slot.point)
		var hit := AsterArt.ray(_listener.get_world_3d(), _listener_at + ray * 0.18,
			slot.point - ray * 0.50, AsterArt.SOLID | AsterArt.ACCESS)
		slot.blocked = 0.0 if hit.is_empty() else 1.0
		if _occlusion_cache.size() >= 256:
			_occlusion_cache.clear()
		_occlusion_cache[key] = [slot.blocked, _clock + 0.24]
		queries += 1
		stats.rays += 1
		if queries >= OCCLUSION_RAYS:
			break

func _occlusion_key(point: Vector3) -> Vector4i:
	return Vector4i(floori(point.x / 3.0), floori(point.y / 2.3), floori(point.z / 3.0), hash((_listener_at / 1.6).floor()))

func _apply_spatial(slot: Voice, delta: float) -> void:
	var distance := slot.point.distance_to(_listener_at)
	var fraction := maxf(0.0, distance - slot.cue.near_distance) / maxf(0.1, slot.cue.radius - slot.cue.near_distance)
	var beyond := smoothstep(0.78, 1.01, fraction)
	var attenuation := (-20.0 * log(1.0 + fraction * 4.65) / log(10.0) - 25.0 * beyond) * slot.cue.attenuation
	var aim := slot.facing.dot(slot.point.direction_to(_listener_at)) if not slot.facing.is_zero_approx() else 1.0
	if slot.cue.directional:
		attenuation -= 2.6 * (1.0 - aim) * (1.0 - smoothstep(18.0, 65.0, distance))
	if slot.band >= 0 and not slot.fixed_band:
		slot.weight = _band_weights(slot.cue, distance)[slot.band]
	slot.occlusion = lerpf(slot.occlusion, slot.blocked, minf(delta * 10.0, 1.0))
	var occluded_db := -9.0 * slot.occlusion
	if slot.cue.bus == Mix.WEAPONS or slot.cue.bus == Mix.CREATURES:
		attenuation -= 4.0 * _barrage_duck
	var cutoff := lerpf(17500.0, 1750.0, slot.occlusion)
	# Godot scales the high-frequency filter with the attenuation of each voice.
	if absf(slot.world.attenuation_filter_cutoff_hz - cutoff) > 25.0 or delta == 0.0:
		slot.world.attenuation_filter_cutoff_hz = cutoff
		slot.world.attenuation_filter_db = -23.0 * slot.occlusion
	var volume_db := maxf(MIN_VOLUME_DB, slot.gain_db + linear_to_db(maxf(slot.weight, 0.001)) + attenuation + occluded_db)
	if absf(slot.world.volume_db - volume_db) > 0.18 or delta == 0.0:
		slot.world.volume_db = volume_db

func _band_weights(cue: Catalog.Cue, distance: float) -> Vector3:
	var near_edge := maxf(10.0, cue.radius * 0.12)
	var far_edge := maxf(25.0, cue.radius * 0.39)
	var middle := smoothstep(near_edge * 0.67, near_edge * 1.35, distance)
	var far := smoothstep(far_edge * 0.72, far_edge * 1.33, distance)
	return Vector3(1.0 - middle, middle * (1.0 - far), far)

func _expire(entries: Dictionary, value_index := -1) -> void:
	for key in entries.keys():
		var expiry: float = entries[key] if value_index < 0 else entries[key][value_index]
		if expiry <= _clock:
			entries.erase(key)

func play(id: StringName, gain := 1.0, pitch := 1.0) -> bool:
	return emit_event(id, Vector3.INF, gain, pitch)

func play_service(id: StringName, point: Vector3, origin: Object = null) -> void:
	emit_event(id, point, 1.0, 1.0, Vector3.ZERO, origin)

func emit_event(id: StringName, point: Vector3, gain := 1.0, pitch := 1.0, facing := Vector3.ZERO, origin: Object = null) -> bool:
	var began := Time.get_ticks_usec() if _debug else 0
	var accepted := _emit_event(id, point, gain, pitch, facing, origin)
	if _debug:
		stats.dispatch_us += Time.get_ticks_usec() - began
	return accepted

func _emit_event(id: StringName, point: Vector3, gain: float, pitch: float, facing: Vector3,
		origin: Object, review: Audition = null) -> bool:
	var cue: Catalog.Cue = catalog.get(id) if review == null else review.cue
	if cue == null:
		return _reject(id, &"resource")
	if (cue.looped and review == null) or gain <= 0.0:
		return false
	if _defeated or get_tree().paused:
		return _reject(id, &"inactive")
	if diagnostics != null and not diagnostics.allowed(id, origin):
		return _reject(id, &"filter")
	if not Mix.audible(cue.bus):
		return _reject(id, &"bus")
	stats.requests += 1
	var spatial := point.is_finite()
	var distance := point.distance_to(listener_position()) if spatial else 0.0
	if spatial and (cue.radius <= 0.0 or distance >= cue.radius):
		stats.culled += 1
		if diagnostics != null:
			diagnostics.reject(id, &"distance")
		return false
	var aggregate := spatial and cue.priority < 9.0 and distance > clampf(cue.radius * 0.24, 11.0, 27.0)
	if aggregate and float(_families.get(id, 0.0)) > _clock:
		stats.limited += 1
		if diagnostics != null:
			diagnostics.reject(id, &"aggregation")
		return false
	var cell := 6.0 if distance < 25.0 else 13.0 if distance < 65.0 else 29.0
	var key := Vector4i(floori(point.x / cell), floori(point.y / cell), floori(point.z / cell), hash(id)) if spatial else Vector4i(0, 0, 0, hash(id))
	if cue.interval > 0.0 and float(_recent.get(key, 0.0)) > _clock:
		stats.limited += 1
		if diagnostics != null:
			diagnostics.reject(id, &"interval")
		return false
	var rank := cue.priority + (1.0 - distance / cue.radius) * 2.0 if spatial else cue.priority + 2.0
	var variant := _variant(id, cue.clips.size()) if review == null else review.variant
	var layered := spatial and not cue.middle.is_empty()
	var fixed_band := layered and review != null and review.band != -1
	var weights := _band_weights(cue, distance) if layered else Vector3(1.0, 0.0, 0.0)
	if fixed_band:
		weights = Vector3.ONE if review.band == -2 else Vector3.ZERO
		if review.band >= 0:
			weights[review.band] = 1.0
	var adjusted := clampf(pitch * cue.pitch * _rng.randf_range(1.0 - cue.spread, 1.0 + cue.spread), 0.5, 2.0)
	var event_db := cue.gain_db + linear_to_db(gain) + _rng.randf_range(-0.7, 0.7)
	var banks := [cue.clips, cue.middle, cue.far]
	var started := false
	var order := [0, 1, 2]
	if weights.y > weights.x and weights.y > weights.z:
		order = [1, 0, 2]
	elif weights.z > weights.x:
		order = [2, 1, 0]
	for band in order:
		if weights[band] < 0.075:
			continue
		var file: String = banks[band][variant]
		var clip := _sample(file)
		if clip == null:
			_reject(id, &"resource")
			continue
		if review != null:
			clip = one_pass(clip)
		var limit := maxi(3, cue.limit) if fixed_band and review.band == -2 else cue.limit
		var slot := _claim(_world if spatial else _local, id, rank + weights[band] * 0.7, limit)
		if slot == null:
			continue
		_start_voice(slot, id, cue, clip, point, facing, event_db + cue.layer_db[band], adjusted, weights[band], band if layered else -1, fixed_band)
		slot.origin_id = origin.get_instance_id() if is_instance_valid(origin) else 0
		if review != null:
			review.duration = maxf(review.duration, slot.until - _clock)
		if _debug and not started:
			last_event[id] = [file, point, slot.world.bus if spatial else slot.local.bus]
		started = true
	if started:
		if aggregate:
			var minimum := 0.12 if cue.bus == Mix.WEAPONS else 0.19
			_families[id] = _clock + maxf(minimum, cue.interval * 1.6)
		if _recent.size() < 600:
			_recent[key] = _clock + cue.interval * (1.7 if distance > 55.0 else 1.0)
		if _debug:
			event_counts[id] = int(event_counts.get(id, 0)) + 1
		stats.played += 1
	else:
		stats.limited += 1
	return started

func _reject(id: StringName, reason: StringName) -> bool:
	if diagnostics != null:
		diagnostics.reject(id, reason)
	return false

func _variant(id: StringName, count: int) -> int:
	if count < 2:
		return 0
	var previous: int = _last_variant.get(id, count - 1)
	var index := _rng.randi_range(0, count - 2)
	if index >= previous:
		index += 1
	_last_variant[id] = index
	return index

func _claim(pool: Array[Voice], id: StringName, rank: float, limit: int) -> Voice:
	var free: Voice
	var least: Voice
	var least_same: Voice
	var matching := 0
	for slot in pool:
		if slot.until <= _clock:
			free = slot
			continue
		if least == null or slot.rank < least.rank:
			least = slot
		if slot.id == id:
			matching += 1
			if least_same == null or slot.rank < least_same.rank:
				least_same = slot
	if matching >= limit:
		free = null
		least = least_same
	if free == null:
		if least == null or least.rank + 0.66 >= rank:
			if diagnostics != null:
				diagnostics.reject(id, &"limit" if matching >= limit else &"priority")
			return null
		free = least
		stats.stolen += 1
		_reject(least.id, &"replaced")
	free.rank = rank
	return free

func _start_voice(slot: Voice, id: StringName, cue: Catalog.Cue, clip: AudioStream, point: Vector3,
		facing: Vector3, event_db: float, adjusted: float, weight: float, band: int, fixed_band := false) -> void:
	slot.id = id
	slot.cue = cue
	slot.until = _clock + clip.get_length() / adjusted
	slot.gain_db = event_db
	slot.weight = weight
	slot.point = point
	slot.facing = facing
	slot.band = band
	slot.fixed_band = fixed_band
	slot.occlusion = 0.0
	slot.blocked = 0.0
	if slot.world:
		var player := slot.world
		player.stop()
		player.stream = clip
		player.bus = _spatial_route(cue.bus, point)
		player.global_position = point
		player.max_distance = cue.radius
		player.pitch_scale = adjusted
		var cached: Array = _occlusion_cache.get(_occlusion_key(point), [])
		if not cached.is_empty() and cached[1] > _clock:
			slot.blocked = cached[0]
			slot.occlusion = cached[0]
		_apply_spatial(slot, 0.0)
		player.play()
	else:
		var player := slot.local
		player.stop()
		player.stream = clip
		player.bus = cue.bus
		player.pitch_scale = adjusted
		player.volume_db = slot.gain_db
		player.play()

# The simulation supplies stable entity keys and positions. The local mix chooses which to render.
static func emitter_key(actor: Object, channel := 0) -> int:
	return actor.get_instance_id() * 8 + channel

func motion(id: StringName, key: int, point: Vector3, gain: float, pitch := 1.0, speed := Vector3.ZERO, hold := 0.20) -> void:
	if key == 0 or gain <= 0.0 or _defeated or not point.is_finite():
		return
	var cue: Catalog.Cue = catalog.get(id)
	if cue == null or not cue.looped:
		return
	if listener_position().distance_squared_to(point) > cue.radius * cue.radius:
		if diagnostics != null:
			diagnostics.reject(id, &"distance")
		return
	var source: Emitter = _emitters.get(key)
	if source == null:
		source = Emitter.new()
		_emitters[key] = source
	source.id = id
	source.point = point
	source.gain = clampf(gain, 0.001, 2.0)
	source.pitch = clampf(pitch, 0.55, 1.8)
	source.speed = speed
	source.expiry = _clock + clampf(hold, 0.15, 2.0)

func end_motion(key: int) -> void:
	_emitters.erase(key)

func _select_loops() -> void:
	var ranked := []
	for key in _emitters.keys():
		var source: Emitter = _emitters[key]
		var cue: Catalog.Cue = catalog[source.id]
		var distance := source.point.distance_to(_listener_at)
		if source.expiry <= _clock or distance >= cue.radius:
			_emitters.erase(key)
		elif diagnostics != null and not diagnostics.allowed(source.id, _origin_from_id(key >> 3)):
			_reject(source.id, &"filter")
		elif Mix.audible(cue.bus):
			ranked.append([cue.priority + 3.0 * (1.0 - distance / cue.radius) + 0.65 * source.gain, key])
		else:
			_reject(source.id, &"bus")
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var selected := {}
	var by_cue := {}
	for row in ranked:
		var source: Emitter = _emitters[row[1]]
		var count: int = by_cue.get(source.id, 0)
		var cue: Catalog.Cue = catalog[source.id]
		if count >= cue.limit:
			_reject(source.id, &"limit")
			continue
		if selected.size() >= LOOP_VOICES:
			if diagnostics == null:
				break
			_reject(source.id, &"loop_limit")
			continue
		selected[row[1]] = true
		by_cue[source.id] = count + 1
	for slot in _loops:
		if selected.erase(slot.emitter):
			slot.until = INF
		elif slot.emitter != 0 and slot.until == INF:
			slot.until = _clock + 0.14
	for key in selected:
		for slot in _loops:
			if slot.emitter == 0:
				_start_loop(slot, key, _emitters[key])
				break

func _start_loop(slot: Voice, key: int, source: Emitter) -> void:
	var cue: Catalog.Cue = catalog[source.id]
	var clip := loop_stream(cue.clips[0])
	if clip == null:
		return
	slot.cue = cue
	slot.id = source.id
	slot.emitter = key
	slot.until = INF
	slot.world.bus = _spatial_route(cue.bus, source.point)
	slot.world.stream = clip
	slot.world.volume_db = MIN_VOLUME_DB
	slot.world.global_position = source.point
	slot.world.max_distance = cue.radius
	slot.occlusion = 0.0
	slot.blocked = 0.0
	slot.band = -1
	slot.fixed_band = false
	slot.point = source.point
	slot.gain_db = MIN_VOLUME_DB
	slot.world.play(fposmod(_clock + float(posmod(key, 299)) / 123.0, clip.get_length()))
	if _debug:
		event_counts[source.id] = int(event_counts.get(source.id, 0)) + 1

func _update_loops(delta: float) -> void:
	for slot in _loops:
		if slot.emitter == 0:
			continue
		if slot.until <= _clock:
			slot.world.stop()
			slot.emitter = 0
			continue
		var source: Emitter = _emitters.get(slot.emitter)
		if slot.until != INF or source == null:
			slot.gain_db = move_toward(slot.gain_db, MIN_VOLUME_DB, delta * 320.0)
			_apply_spatial(slot, delta)
			continue
		if source.id != slot.id:
			var key := slot.emitter
			slot.world.stop()
			slot.emitter = 0
			_start_loop(slot, key, source)
			if slot.emitter == 0:
				continue
		slot.point = source.point
		var bus := _spatial_route(slot.cue.bus, source.point)
		if slot.world.bus != bus:
			slot.world.bus = bus
		slot.world.global_position = source.point
		var radial := source.point.direction_to(_listener_at).dot(source.speed - _listener_speed)
		var doppler := 343.0 / (343.0 - clampf(radial, -55.0, 55.0))
		slot.world.pitch_scale = lerpf(slot.world.pitch_scale, source.pitch * slot.cue.pitch * doppler, minf(delta * 11.0, 1.0))
		slot.gain_db = move_toward(slot.gain_db, slot.cue.gain_db + linear_to_db(source.gain), delta * 215.0)
		_apply_spatial(slot, delta)

func barrage_pulse(point: Vector3, guns: int, strength: float) -> void:
	if emit_event(&"t5_salvo", point + Vector3.UP * 1.2, lerpf(0.60, 1.0, clampf(guns / 6.0, 0.0, 1.0))):
		_barrage_duck = maxf(_barrage_duck, clampf(strength + 0.22, 0.0, 0.85) * AsterSettings.barrage_audio)

func set_environment(storm: float, night: float, interior: bool, shelter: float) -> void:
	_storm = clampf(storm, 0.0, 1.0)
	_night = clampf(night, 0.0, 1.0)
	_inside = interior
	_shelter = clampf(shelter, 0.0, 1.0)

func _set_weather_mix(delta: float) -> void:
	var exposure := lerpf(1.0, 0.33, _shelter)
	var amplitude := Catalog.WEATHER_AMPLITUDE
	var gain := [amplitude[0] * exposure, (1.0 - _night) * amplitude[1] * exposure * (1.0 - _storm),
		_night * amplitude[2] * exposure * (1.0 - _storm), _storm * amplitude[3] * exposure, _storm * amplitude[4] * (0.25 + 0.75 * _shelter)]
	for index in _weather.size():
		var player := _weather[index]
		if diagnostics != null and not diagnostics.allowed(Review.weather_id(index)):
			continue
		var value: float = gain[index] if not _defeated and Mix.audible(Mix.AMBIENCE) else 0.0
		if not _review_aux.is_empty():
			var values: Dictionary = _review_aux.get(Review.weather_id(index), {})
			if values.has("gain_db"):
				value *= db_to_linear(values.gain_db) / amplitude[index]
			player.pitch_scale = values.get("pitch", 1.0)
		var target := linear_to_db(value) if value > 0.001 else MIN_VOLUME_DB
		if value > 0.001 and not player.playing and player.stream:
			player.play(fposmod(_clock, player.stream.get_length()))
		player.volume_db = move_toward(player.volume_db, target, delta * 25.0)
		if value <= 0.001 and player.volume_db <= MIN_VOLUME_DB and player.playing:
			player.stop()

func announce(id: StringName) -> void:
	if not Catalog.ALERTS.has(id) or _defeated:
		return
	var event_id := Review.announcement_id(id) if diagnostics != null or not _review_aux.is_empty() else &""
	if diagnostics != null and not diagnostics.allowed(event_id):
		_reject(event_id, &"filter")
		return
	if float(_command_recent.get(id, 0.0)) > _clock:
		_reject(event_id, &"interval")
		return
	var config: Array = Catalog.ALERTS[id]
	var values: Dictionary = _review_aux.get(event_id, {})
	_command_recent[id] = _clock + float(values.get("interval", config[1]))
	if not Mix.audible(Mix.VOICE):
		_reject(event_id, &"bus")
		return
	if _sample("voice_%s.wav" % id) == null:
		_reject(event_id, &"resource")
		return
	var entry := Announcement.new()
	entry.id = id
	entry.priority = roundi(values.get("priority", config[0]))
	entry.expires = _clock + (8.0 if entry.priority < 6 else 15.0)
	_command_queue.append(entry)
	_command_queue.sort_custom(func(a: Announcement, b: Announcement) -> bool: return a.priority > b.priority)
	if _command_queue.size() > 5:
		var removed: Announcement = _command_queue.pop_back()
		if diagnostics != null:
			_reject(Review.announcement_id(removed.id), &"announcement")
	if _command_current != null and entry.priority >= 7 and entry.priority >= _command_current.priority + 2:
		_command.stop()
		_command_current = null
		_command_resume = _clock + 0.08

func _next_announcement() -> void:
	while not _command_queue.is_empty():
		var entry: Announcement = _command_queue.pop_front()
		var id := Review.announcement_id(entry.id) if diagnostics != null or not _review_aux.is_empty() else &""
		if diagnostics != null and not diagnostics.allowed(id):
			_reject(id, &"filter")
			continue
		if entry.expires <= _clock:
			_reject(id, &"announcement")
			continue
		if not Mix.audible(Mix.VOICE):
			_reject(id, &"bus")
			continue
		var values: Dictionary = _review_aux.get(id, {})
		if _play_announcement(entry, values.get("pitch", 1.0), values.get("gain_db", -6.0)) > 0.0:
			if _debug:
				event_counts[entry.id] = int(event_counts.get(entry.id, 0)) + 1
			return

func _play_announcement(entry: Announcement, pitch: float, gain_db: float) -> float:
	var clip := _sample("voice_%s.wav" % entry.id)
	if clip == null:
		return 0.0
	_command_current = entry
	_command.stream = clip
	_command.pitch_scale = pitch
	_command.volume_db = gain_db
	_command.play()
	return clip.get_length() / pitch

func _spoken() -> void:
	_command_current = null
	_command_resume = _clock + 0.32

func defeat() -> void:
	_defeated = true
	_emitters.clear()
	_command_queue.clear()
	_command.stop()
	_command_current = null
	score.set_state(AsterAudioScore.State.DEFEAT)

func step(surface: int, gain_db := 0.0) -> void:
	play(StringName("step_" + Catalog.STEPS[surface]), db_to_linear(gain_db))

func land(surface: int, strength: float) -> void:
	play(StringName("land_" + Catalog.STEPS[surface]), lerpf(0.55, 1.40, strength), lerpf(1.07, 0.78, strength))

func reload_foley(phase: ReloadCue) -> void:
	play(StringName("reload_" + Catalog.RELOAD[phase]))

func bug_cue(cue: BugCue, point: Vector3, kind := 0, origin: Object = null) -> void:
	if cue < Catalog.BUG_ACTIONS.size():
		emit_event(StringName("bug_%s_%s" % [Catalog.BUG_KINDS[kind], Catalog.BUG_ACTIONS[cue]]), point, 1.0, 1.0, Vector3.ZERO, origin)
	else:
		var events := [&"impact_concrete", &"bug_bite", &"bug_armor"]
		emit_event(events[cue - BugCue.STRUCTURE_HIT], point, 1.0, 1.0, Vector3.ZERO, origin)

func bug_step(point: Vector3, hard_surface: bool, kind: int, origin: Object = null) -> void:
	var heavy := kind == 3 or kind == 7 or kind == 9
	var id := &"bug_step_heavy" if heavy else &"bug_step_hard" if hard_surface else &"bug_step_sand"
	var pitch := 0.76 if kind == 9 else 1.12 if kind == 7 or kind == 1 else 0.92 if kind == 4 else 1.0
	emit_event(id, point, 0.82 if kind == 1 else 1.0, pitch, Vector3.ZERO, origin)

func player_damage(amount: float) -> void:
	play(&"player_hurt", lerpf(0.55, 1.16, clampf(amount / 32.0, 0.0, 1.0)))

func special_impact(payload: int, point: Vector3) -> void:
	if payload > 0 and payload < Catalog.PAYLOAD.size():
		emit_event(Catalog.PAYLOAD[payload], point)

func mechanism(id: StringName, actor: Node3D, channel: int, point: Vector3, level: float, pitch := 1.0) -> void:
	var key := emitter_key(actor, channel)
	motion(id, key, point, level, pitch)

# Replication can call this on a local client after authenticating the sender and session.
# Late/retried transient events keep their sequence. Loops are refreshed by motion snapshots.
func receive_event(sender: int, sequence: int, id: StringName, point: Vector3,
		gain := 1.0, pitch := 1.0, facing := Vector3.ZERO) -> bool:
	if not point.is_finite() or not facing.is_finite() or not is_finite(gain) or not is_finite(pitch):
		return false
	if not catalog.has(id) or catalog[id].radius <= 0.0 or catalog[id].looped:
		return false
	var key := "%d/%d" % [sender, sequence]
	if _received.has(key) or _received.size() >= 768:
		return false
	_received[key] = _clock + 8.0
	return emit_event(id, point, clampf(gain, 0.0, 1.4), pitch, facing)

static func surface(collider: CollisionObject3D) -> int:
	if collider == null or bool(collider.get_meta(&"audio_sand", false)):
		return Surface.SAND
	if bool(collider.get_meta(&"footstep_deck", false)) or AsterArt.hit_target(collider) is AsterTurret:
		return Surface.METAL
	return Surface.CONCRETE

func _exit_tree() -> void:
	if OS.get_cmdline_user_args().has("--verify-packaged-audio"):
		print("ASTER PACKAGED AUDIO ", JSON.stringify({"stats": stats, "events": event_counts, "ready_samples": _samples.size(),
			"missing_samples": _samples.values().count(null), "output_latency_ms": AudioServer.get_output_latency() * 1000.0}))
