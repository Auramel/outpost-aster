class_name AsterPlayerMovementAudio
extends Node

const VOICE_LIMIT := 6
const AIR_TIME_MIN := 0.12
const LAND_SPEED_MIN := 2.2
const TELEPORT_DISTANCE := 0.10
const LEVEL_DB := {
	&"walk": -7.0, &"run": -9.0, &"sneak": -6.0,
	&"jump": -7.0, &"land": -9.0, &"crouch": -4.0, &"stand": -2.0,
}
const SURFACE_TRIM_DB := {&"sand": 2.5, &"metal": 0.5}

var metrics := AsterAudioMetrics.new()
var _voices: Array[AudioStreamPlayer] = []
var _last_variant: Dictionary[StringName, int] = {}
var _rng := RandomNumberGenerator.new()
var _last_position := Vector3.INF
var _contact_phase := -1.
var _air_time := 0.0
var _left_support := false

func _ready() -> void:
	_rng.randomize()
	for index in range(VOICE_LIMIT):
		var voice := AudioStreamPlayer.new()
		voice.name = "MovementVoice%d" % index
		voice.bus = &"PlayerMovement"
		add_child(voice)
		_voices.append(voice)

func reset() -> void:
	_last_position = Vector3.INF
	_contact_phase = -1.
	_air_time = 0.0
	_left_support = false
	for voice in _voices:
		if voice.playing:
			voice.stop()

func continuous_from(at: Vector3) -> bool:
	if not _last_position.is_finite():
		return false
	if at.distance_squared_to(_last_position) <= TELEPORT_DISTANCE * TELEPORT_DISTANCE:
		return true
	reset()
	return false

func update_contact(body: CharacterBody3D, delta: float, continuous: bool,
		was_on_floor: bool, fall_speed: float, stride_phase: float, gait: StringName, launch_surface: StringName) -> void:
	_last_position = body.global_position
	# Both feet share the rendered stride. At the start of each half-cycle
	# one boot plants. Sample that edge once on the next physics tick.
	var previous := _contact_phase
	_contact_phase = fposmod(stride_phase, PI)
	if not continuous:
		return
	if not body.is_on_floor():
		if was_on_floor:
			_left_support = true
			_air_time = delta
			if launch_surface != &"" and body.get_position_delta().dot(body.up_direction) > 0.004:
				_foot(launch_surface, &"jump")
		elif _left_support:
			_air_time += delta
		return
	if not was_on_floor:
		if _left_support and _air_time >= AIR_TIME_MIN and fall_speed >= LAND_SPEED_MIN:
			var impact := smoothstep(LAND_SPEED_MIN, 11.0, fall_speed)
			_foot(support_surface(body), &"land", lerpf(-5.0, 0.0, impact))
		_left_support = false
		_air_time = 0.0
		return
	if gait != &"" and previous > _contact_phase:
		_foot(support_surface(body), gait)

func stance(crouching: bool) -> void:
	var action := &"crouch" if crouching else &"stand"
	_play(AsterMovementBank.GEAR[action], action, LEVEL_DB[action])

func _foot(surface: StringName, action: StringName, adjustment := 0.0) -> void:
	var key := StringName("%s/%s" % [surface, action])
	var level: float = LEVEL_DB[action] + SURFACE_TRIM_DB.get(surface, 0.0) + adjustment
	_play(AsterMovementBank.PLAYER[surface][action], key, level)

func _play(variants: Array, key: StringName, level: float) -> void:
	metrics.count(&"events")
	if not can_process():
		return
	metrics.count(&"requests")
	if variants.is_empty():
		metrics.count(&"missing")
		return
	for voice in _voices:
		if voice.playing:
			continue
		var last: int = _last_variant.get(key, -1)
		var index := _rng.randi_range(0, variants.size() - (1 if last < 0 else 2))
		if last >= 0 and index >= last:
			index += 1
		_last_variant[key] = index
		voice.stream = variants[index]
		if voice.stream == null:
			metrics.count(&"missing")
			return
		voice.volume_db = level
		voice.play()
		metrics.count(&"started")
		metrics.count_cue(key)
		return
	metrics.count(&"pool")

static func support_surface(body: CharacterBody3D) -> StringName:
	# Resolve only for audible contacts. Prefer the actual support at a ledge;
	# a downward ray there could see a different floor below.
	var at := body.global_position
	var up := body.up_direction
	var floor_cosine := cos(body.floor_max_angle) - 0.001
	var supporting_body: Object
	var supporting_point := Vector3.ZERO
	var nearest := INF
	for index in range(body.get_slide_collision_count()):
		var contact := body.get_slide_collision(index)
		for hit in range(contact.get_collision_count()):
			if contact.get_normal(hit).dot(up) < floor_cosine:
				continue
			var point := contact.get_position(hit)
			var distance := point.distance_squared_to(at)
			if distance < nearest:
				nearest = distance
				supporting_body = contact.get_collider(hit)
				supporting_point = point
	if is_instance_valid(supporting_body):
		return _surface_at(supporting_body, supporting_point)
	var result := AsterArt.ray(body.get_world_3d(), at + up * 0.16,
		at - up * (body.floor_snap_length + 0.06), body.collision_mask, false, [body.get_rid()])
	if not result.is_empty() and result.normal.dot(up) >= floor_cosine:
		return _surface_at(result.collider, result.position)
	return &"concrete"

static func _surface_at(collider: Object, contact: Vector3) -> StringName:
	if not is_instance_valid(collider):
		return &"concrete"
	if collider.has_meta(AsterArt.FOOTSTEP_METAL_FROM):
		var join: Plane = collider.get_meta(AsterArt.FOOTSTEP_METAL_FROM)
		if join.distance_to(contact) >= 0.0:
			return &"metal"
	# Cliff landings use the same hard footfall as concrete. The terrain
	# retains its own stone tag for collision and navigation.
	var surface: StringName = collider.get_meta(AsterArt.FOOTSTEP_SURFACE, &"concrete")
	return surface if AsterMovementBank.PLAYER.has(surface) else &"concrete"
