extends RefCounted

const Config := preload("res://scripts/operator_config.gd")
const HAND_LAYER := 1 << 17
const MASK := AsterArt.SOLID | AsterArt.ACCESS | AsterArt.OPERATOR_BARRIER | AsterArt.TANK
const WORLD_GRIP := Transform3D(Basis(Vector3(.515,0,0), Vector3(0,.515,0), Vector3(0,0,.515)), Vector3(-.018, -.023, .074))

enum Mode { FIRST, FOLLOW, FREE }

var chase := Camera3D.new()
var body := preload("res://scripts/operator_body.gd").new()
var third := false
var mode := Mode.FIRST
var requested: bool:
	get: return mode != Mode.FIRST
var inspecting: bool:
	get: return mode == Mode.FREE
var orbiting: bool:
	get: return inspecting and third
var _yaw := 0.
var _pitch := Config.ORBIT_PITCH
var remote := false
var carry := Node3D.new()
var _sweep := PhysicsShapeQueryParameters3D.new()
var _reach := 0.
var _player: CharacterBody3D


func setup(player: CharacterBody3D) -> void:
	_player = player
	chase.name = "Shoulder"
	chase.near = .055
	chase.cull_mask &= ~HAND_LAYER
	player.add_child(chase)
	var sphere := SphereShape3D.new()
	sphere.radius = Config.CHASE_RADIUS
	_sweep.shape = sphere
	_sweep.collision_mask = MASK
	_sweep.margin = .012


func set_remote(enabled: bool) -> void:
	remote = enabled
	if enabled:
		_player.bipod.release(true)
		_player.suppress_held_fire()
		_change(false)
	_player._weapon_slot.visible = not enabled and _player.alive and _player.mounted == null
	if body.model:
		body.model.visible = enabled and _player.alive
	if not enabled:
		_player.suppress_held_fire()


func toggle() -> void:
	select(Mode.FIRST if requested else Mode.FOLLOW)


func select(next: Mode) -> void:
	if next == mode or remote or _player.mounted:
		return
	if next == Mode.FREE:
		_yaw = _player.global_rotation.y
		_pitch = Config.ORBIT_PITCH
		_player.interaction.cancel()
		_player._binocular_step = 0
		_player.clear_aim()
	_player.bipod.release(true)
	mode = next
	tick(0.)


func handle_input(firing: bool, aiming: bool) -> void:
	var was_inspecting := inspecting
	if Input.is_action_just_pressed(&"view_first"):
		select(Mode.FIRST)
	elif Input.is_action_just_pressed(&"view_follow"):
		select(Mode.FOLLOW)
	elif Input.is_action_just_pressed(&"view_free"):
		select(Mode.FREE)
	elif Input.is_action_just_pressed(&"view"):
		toggle()
	if (was_inspecting or inspecting) and (firing or aiming):
		# Also guard against a click and a view key arriving on the same tick.
		_player.suppress_held_fire()
		if inspecting:
			select(Mode.FOLLOW)


func orbit(relative: Vector2, sensitivity: float) -> void:
	_yaw = wrapf(_yaw - relative.x * sensitivity, -PI, PI)
	_pitch = clampf(_pitch - relative.y * sensitivity, Config.ORBIT_PITCH_MIN, Config.ORBIT_PITCH_MAX)


func set_hand_layer(hand: MeshInstance3D) -> void:
	hand.layers = HAND_LAYER if third else AsterModels.VIEWMODEL_LAYER
	for part: MeshInstance3D in hand.find_children("*", "MeshInstance3D", true, false):
		part.layers = hand.layers


func _change(show: bool) -> void:
	if show == third:
		if not show and not remote and not _player.mounted and chase.current:
			_player.eye.make_current()
		return
	third = show
	carry.transform = WORLD_GRIP if show else Transform3D.IDENTITY
	for hand: MeshInstance3D in _player.gloves:
		set_hand_layer(hand)
	if _player.mounted == null and not remote:
		if show:
			chase.make_current()
		else:
			_player.eye.make_current()


func reset() -> void:
	remote = false
	if inspecting:
		mode = Mode.FOLLOW
	_change(false)
	if body.model:
		body.model.hide()
	_reach = 0.


func tick(delta: float) -> void:
	if not _player.alive or _player._game.lost:
		reset()
		return
	# A raised optic uses the original eye, as does a passage narrower
	# than the camera. No extra shot or interaction ray starts at the boom.
	var present: bool = requested and not remote and not _player.mounted and not _player.binoculars_raised()
	if present and not _player.scoped():
		present = _boom(delta)
	else:
		present = false
	_change(present)
	if not present and not remote and not _player.mounted:
		if body.model:
			body.model.hide()
		return
	if body.model == null:
		body.setup(_player)
	body.model.show()
	var right := Vector3.INF
	var left := Vector3.INF
	if _player.mounted:
		right = _player.mounted.gun.to_global(Vector3(.169, 1.053, .906))
		left = _player.mounted.gun.to_global(Vector3(-.169, 1.053, .906))
	elif not remote:
		if _player.tool == _player.BINOCULAR_SLOT:
			right = _player._binoculars.to_global(Vector3(.122, -.018, -.054))
			left = _player._binoculars.to_global(Vector3(-.122, -.018, -.054))
		elif _player.weapons.item(_player.tool) > 0:
			right = _player.weapon_view._grip.global_position
			if _player.weapon_view._support.visible:
				left = _player.weapon_view._support.global_position
		elif _player.tool == 2:
			right = _player._repair_tool.to_global(_player.FIRING_GRIP)
		else:
			right = _player._rifle_visual.to_global(_player.FIRING_GRIP)
			left = _player._support_hand.global_position
	body.update(_player, delta, right, left)


func _boom(delta: float) -> bool:
	var eye: Camera3D = _player.eye
	var space := _player.get_world_3d().direct_space_state
	_sweep.transform = Transform3D(Basis.IDENTITY, eye.global_position)
	var motion := eye.global_basis * Config.CHASE_ARM.lerp(Config.AIM_ARM, _player.aim_amount)
	var focus := _player.global_position.lerp(eye.global_position, Config.ORBIT_FOCUS)
	if inspecting:
		var arm := Basis.from_euler(Vector3(_pitch, _yaw, 0.)).z * Config.ORBIT_DISTANCE
		motion = focus + arm - eye.global_position
	_sweep.motion = motion
	var safe := space.cast_motion(_sweep)
	var reach := safe[0] * motion.length() if not safe.is_empty() else 0.
	if reach < Config.CHASE_CLEARANCE + (.0 if third else .16):
		_reach = 0.
		return false
	_reach = minf(reach, _reach + delta * 6.8) if third else reach
	var point := eye.global_position + motion.normalized() * _reach
	_sweep.transform.origin = point
	_sweep.motion = Vector3.ZERO
	if not space.intersect_shape(_sweep, 1).is_empty():
		return false
	chase.far = eye.far
	if inspecting:
		chase.global_transform = Transform3D(Basis.looking_at(point.direction_to(focus), Vector3.UP), point)
		chase.fov = Config.ORBIT_FOV
		return true
	# Collimate on the eye's target. Keep the world-space muzzle and the
	# near-cover safety test on the player even when aiming past a corner.
	var target := eye.global_position - eye.global_basis.z * 120.
	var hit := AsterBallistics.trace(_player.get_world_3d(), eye.global_position, target,
		_player.WEAPON_COVER | AsterArt.ENEMY)
	if not hit.is_empty():
		target = hit.position
	chase.global_transform = Transform3D(Basis.looking_at(point.direction_to(target), eye.global_basis.y), point)
	chase.fov = eye.fov
	return true
