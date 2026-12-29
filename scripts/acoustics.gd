class_name AsterAcoustics
extends Node

## One scheduler per match. A muzzle, its distance pair and echo share a path.
## The gain envelope belongs to the audio pool, the obstruction belongs here.
const RAY_BUDGET := 18
const NEAR_INTERVAL := .10
const FAR_INTERVAL := .20
const FADE := .16
const BLOCK_DB := 6.0
const SHELF_DB := 12.0
const OPEN_HZ := 20500.0
const CLOSED_HZ := 2200.0
const CACHE_LIFE := 1.25
const PROBE_HEIGHT := 10.0

class PathState:
	var at := Vector3.ZERO
	var ear := Vector3.INF
	var sampled := Vector3.INF
	var checked := -INF
	var used := 0.0
	var cover := 0.0
	var target := 0.0
	var priority := 0.0
	var marked := -1
	var excluded: Array[RID] = []

class Binding:
	var voice: AudioStreamPlayer3D
	var path: PathState
	var level := 0.0
	var applied := -1.0

class Room:
	var at := Vector3.INF
	var checked := -INF
	var current := &"canyon"
	var pending := &""

var enabled := true:
	set(value):
		if value == enabled:
			return
		enabled = value
		for path: PathState in _paths.values():
			path.checked = -INF
			path.cover = 0.
			path.target = 0.
		for slot in _voices.values():
			if is_instance_valid(slot.voice):
				_apply(slot)

var dense_horde := false
var _assault: AsterAssault
var _eye: Camera3D
var _windows: Array[RID] = []
var _ignored: Array[RID] = []
var _query := PhysicsRayQueryParameters3D.new()
var _paths := {}
var _rooms := {}
var _voices: Dictionary[int, Binding] = {}
var _due: Array[PathState] = []
var _expired: Array[int] = []
var _changed: Array[Binding] = []
var _clock := 0.
var _purge := 0.
var _frame := -1
var _spent := 0
var _rays := 0
var _checks := 0
var _hits := 0
var _misses := 0
var _blocked := 0
var _skips := 0
var _peak := 0
var _usec := 0

func setup(eye: Camera3D, assault: AsterAssault = null) -> void:
	_assault = assault
	_eye = eye
	process_physics_priority = 30
	_query.collision_mask = AsterArt.SOLID
	_query.collide_with_areas = false
	var map := get_parent() as AsterOutpost
	if map != null:
		_windows = map.command_lift.window_bodies
		var bounds := map.get_node_or_null("CanyonBoundary")
		if bounds != null:
			for child in bounds.get_children():
				if child is CollisionObject3D:
					_ignored.append(child.get_rid())

func stats() -> Dictionary:
	return {"rays": _rays, "checks": _checks, "hits": _hits, "misses": _misses,
		"peak_rays": _peak, "active": _voices.size(), "blocked": _blocked, "budget_skips": _skips, "usec": _usec}

func _listener() -> Vector3:
	var viewport := get_viewport()
	var ear: Node3D = viewport.get_audio_listener_3d()
	if ear == null:
		ear = viewport.get_camera_3d()
	return ear.global_position if ear != null else _eye.global_position

func _path(at: Vector3, source: Node3D) -> PathState:
	# Detached impacts are keyed by actual world position, never by the firing
	# player. A launcher and its detonation can have very different acoustics.
	var key: Variant = at
	if is_instance_valid(source):
		key = source.get_instance_id()
	var path := _paths.get(key) as PathState
	if path == null:
		path = PathState.new()
		path.excluded = _ignored.duplicate()
		if is_instance_valid(source):
			if source is CollisionObject3D:
				path.excluded.append(source.get_rid())
			for child in source.get_children():
				if child is CollisionObject3D and child.collision_layer & AsterArt.SOLID:
					path.excluded.append(child.get_rid())
		_paths[key] = path
	path.at = at
	path.used = _clock
	return path

## Optional warm-up for a known audible source. No physics queries outside a physics tick.
func prime(at: Vector3, source: Node3D = null) -> float:
	if not enabled or not is_instance_valid(_eye):
		return 0.
	var start := Time.get_ticks_usec()
	var path := _path(at, source)
	_refresh(path)
	_usec += Time.get_ticks_usec() - start
	return path.cover

func _refresh(path: PathState) -> void:
	var ear := _listener()
	if _due_in(path, ear) <= 0.:
		_misses += 1
		if _reserve():
			_sample(path, ear)
	else:
		_hits += 1

## Call once for each accepted player in a spatial voice pool, just before play().
func bind_voice(voice: AudioStreamPlayer3D, source: Node3D, level_db: float) -> void:
	var start := Time.get_ticks_usec()
	var id := voice.get_instance_id()
	var slot := _voices.get(id) as Binding
	if slot == null:
		slot = Binding.new()
		slot.voice = voice
		_voices[id] = slot
	slot.path = _path(voice.global_position, source)
	slot.level = level_db
	slot.applied = -1.
	if enabled and is_instance_valid(_eye):
		_refresh(slot.path)
	_apply(slot)
	_usec += Time.get_ticks_usec() - start

func set_level(voice: AudioStreamPlayer3D, level_db: float) -> void:
	var slot := _voices.get(voice.get_instance_id()) as Binding
	if slot == null:
		voice.volume_db = level_db
		voice.max_db = level_db
	else:
		slot.level = level_db
		_apply(slot)

func _apply(slot: Binding) -> void:
	var v := slot.voice
	var cover := slot.path.cover if enabled else 0.
	var level := slot.level - BLOCK_DB * cover
	if not is_equal_approx(v.volume_db, level) or not is_equal_approx(v.max_db, level):
		v.volume_db = level
		v.max_db = level
	if slot.applied != cover:
		slot.applied = cover
		v.attenuation_filter_cutoff_hz = lerpf(4200., CLOSED_HZ, cover) if cover > 0. else OPEN_HZ
		if cover == 0.:
			v.attenuation_filter_db = 0.
	if cover > 0.:
		# Godot scales the high shelf by (1 - spatial gain). Compensate only
		# the shelf so it stays audible up close, never apply a second falloff.
		var distance := slot.path.sampled.distance_to(slot.path.ear)
		var gain := db_to_linear(level) * minf(1., v.unit_size / maxf(.001, distance))
		if v.max_distance > 0.:
			gain *= maxf(0., 1. - distance / v.max_distance)
		var depth := -SHELF_DB * cover / maxf(.25, 1. - gain)
		if not is_equal_approx(v.attenuation_filter_db, depth):
			v.attenuation_filter_db = depth

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_eye):
		return
	var started := Time.get_ticks_usec()
	_clock += delta
	dense_horde = false
	if _assault != null and _assault.horde.active:
		var count := _assault.enemies.size()
		if _assault.battle_trial != null and _assault.battle_trial.full_native:
			count += _assault.battle_trial.pending
		dense_horde = count > _assault._regular_ground_cap() + _assault._regular_flyer_cap()
	var ear := _listener()
	var frame := Engine.get_physics_frames()
	_due.clear()
	_expired.clear()
	_changed.clear()
	for id in _voices:
		var slot := _voices[id]
		if not is_instance_valid(slot.voice):
			_expired.append(id)
			continue
		var voice := slot.voice
		if not voice.playing:
			voice.attenuation_filter_cutoff_hz = OPEN_HZ
			voice.attenuation_filter_db = 0.
			voice.pitch_scale = 1.
			voice.volume_db = slot.level
			voice.max_db = slot.level
			_expired.append(id)
			continue
		var path := slot.path
		path.used = _clock
		if not enabled:
			continue
		if path.marked == frame:
			if slot.applied != path.cover or path.priority > 0.:
				_changed.append(slot)
			continue
		path.priority = 0.
		path.marked = frame
		path.at = voice.global_position
		var distance := path.at.distance_squared_to(ear)
		if voice.max_distance > 0. and distance >= voice.max_distance * voice.max_distance:
			continue
		var due := _due_in(path, ear)
		if due <= 0.:
			# Overdue work eventually outranks the nearby-source bonus.
			path.priority = -due + .11 / (1. + distance / 225.)
			_due.append(path)
		path.cover = move_toward(path.cover, path.target, delta / FADE)
		# Only changing paths or newly sampled shelf depths need an update.
		if slot.applied != path.cover or due <= 0.:
			_changed.append(slot)
	for id in _expired:
		_voices.erase(id)
	if _due.size() > 1:
		_due.sort_custom(_urgent)
	for path in _due:
		if _reserve():
			_sample(path, ear)
	for slot in _changed:
		if slot.applied != slot.path.cover or (slot.path.cover > 0. and slot.path.checked == _clock):
			_apply(slot)
	# Keep the operator's room ready before the first trigger press.
	zone(_eye.global_position, _eye)
	if _clock >= _purge:
		_purge = _clock + .5
		for key in _paths.keys():
			if _clock - _paths[key].used > CACHE_LIFE:
				_paths.erase(key)
		for key in _rooms.keys():
			if key is int and key == 0:
				continue
			if _clock - _rooms[key].checked > (CACHE_LIFE if key is Vector3 else 4.):
				_rooms.erase(key)
	_usec += Time.get_ticks_usec() - started

static func _urgent(a: PathState, b: PathState) -> bool:
	return a.priority > b.priority

func _due_in(path: PathState, ear: Vector3) -> float:
	if path.checked == -INF or ear.distance_squared_to(path.ear) > 4.:
		return -1.
	var near := path.at.distance_squared_to(ear) < 24. * 24.
	var moved := ear.distance_squared_to(path.ear) > .16 or path.at.distance_squared_to(path.sampled) > .16
	# At horde density keep moving threats at full rate. Stationary
	# sources still respond to a gate at least five times a second.
	return path.checked + (NEAR_INTERVAL if moved or (near and not dense_horde) else FAR_INTERVAL) - _clock

func _reserve() -> bool:
	if not Engine.is_in_physics_frame():
		return false
	var frame := Engine.get_physics_frames()
	if _frame != frame:
		_frame = frame
		_spent = 0
	if _spent + 3 <= RAY_BUDGET:
		return true
	_skips += 1
	return false

func _ray(start: Vector3, end: Vector3) -> Dictionary:
	_spent += 1
	_rays += 1
	_peak = maxi(_peak, _spent)
	_query.from = start
	_query.to = end
	return _eye.get_world_3d().direct_space_state.intersect_ray(_query)

func _sample(path: PathState, ear: Vector3) -> void:
	var cold := path.checked == -INF or path.marked < Engine.get_physics_frames() - 1 or path.ear.distance_squared_to(ear) > 4.
	_checks += 1
	path.checked = _clock
	path.ear = ear
	path.sampled = path.at
	_query.exclude = path.excluded
	path.target = _obstruction(ear, path.at)
	if path.target > 0.:
		_blocked += 1
	if cold:
		path.cover = path.target

func _obstruction(ear: Vector3, at: Vector3) -> float:
	var distance := ear.distance_to(at)
	if distance < .12:
		return 0.
	var axis := (at - ear) / distance
	# Stay just clear of the impact surface. A clear centre is an open portal.
	var end := at - axis * .025
	var hit := _ray(ear, end)
	if hit.is_empty():
		return 0.
	var side := axis.cross(Vector3.UP if absf(axis.y) < .96 else Vector3.RIGHT).normalized()
	var offset := side * .20 + side.cross(axis) * .10
	var broad := 0
	for sign_: float in [-1., 1.]:
		var shift := offset * sign_
		if not _ray(ear + shift, end + shift).is_empty():
			broad += 1
	if broad == 0:
		return 0. # An isolated rail or post.
	var amount := 1. if broad == 2 else .58
	if hit.rid in _windows and AsterCommandLift.INTERIOR.has_point(ear) != AsterCommandLift.INTERIOR.has_point(at):
		amount *= .74 # One glazed barrier, no extra room penalty.
	return amount

## Choose a single baked wet take at the source. Never reroute a sounding tail.
func zone(at: Vector3, source: Node3D = null) -> StringName:
	var id: Variant = at
	if is_instance_valid(source):
		id = 0 if source == _eye or source is AsterPlayer else source.get_instance_id()
	var room := _rooms.get(id) as Room
	if room == null:
		room = Room.new()
		_rooms[id] = room
	var motion := room.at.distance_squared_to(at)
	if _clock - room.checked < (.10 if (id is int and id == 0) or room.pending != &"" else .5) and motion < .36:
		return room.current
	if not _reserve():
		return room.current
	_query.exclude = _ignored
	var next := _room_at(at)
	if next == room.current or motion >= 4. or room.pending == next:
		room.pending = &""
		room.current = next
	else:
		room.pending = next
	room.at = at
	room.checked = _clock
	return room.current

func _room_at(at: Vector3) -> StringName:
	if AsterCommandLift.INTERIOR.has_point(at):
		return &"hall"
	var above := Vector3.UP * PROBE_HEIGHT
	var roof := _ray(at, at + above)
	if roof.is_empty():
		return &"canyon"
	var width := Vector3(.38, 0, .24)
	if _ray(at + width, at + width + above).is_empty() and _ray(at - width, at - width + above).is_empty():
		return &"canyon"
	var depot := AsterRedCanyonDepot.ISSUE_ZONE
	if depot.has_point(Vector3(at.x, depot.position.y + .1, at.z)) and at.y >= depot.position.y and at.y < 10.2:
		return &"hall"
	var map := get_parent() as AsterOutpost
	if map != null and AsterOutpost.HOSPITAL_INTERIOR.has_point(map.field_hospital.to_local(at)):
		return &"hall"
	return &"deck"
