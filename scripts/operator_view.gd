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
var _wiping := false
var _player: CharacterBody3D


func setup(player: CharacterBody3D) -> void:
	_player = player
	chase.name = "Shoulder"
	chase.near = .055
	chase.cull_mask &= ~HAND_LAYER
	# Keep one world-space silhouette casting shadows. The helmet camera
	# sees trouser legs, boots and the weapon's own pair of detailed gloves.
	player.eye.cull_mask &= ~(Config.BODY_LAYER | body.SLEEVE_LAYER | HAND_LAYER)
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
	var support: bool = hand == _player._support_hand or hand == _player.weapon_view._support
	if hand.get_parent() == _player._binoculars and hand.position.x < 0:
		support = true
	hand.layers = HAND_LAYER if third or (_wiping and support) else AsterModels.VIEWMODEL_LAYER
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


func _set_wipe(enabled: bool) -> void:
	if enabled == _wiping:
		return
	_wiping = enabled
	if enabled:
		_player.eye.cull_mask |= body.SLEEVE_LAYER
	else:
		_player.eye.cull_mask &= ~body.SLEEVE_LAYER
	for hand: MeshInstance3D in _player.gloves:
		set_hand_layer(hand)


func reset() -> void:
	remote = false
	body.reset()
	_set_wipe(false)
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
	_set_wipe(not present and not remote and not _player.mounted and body.wipe_progress > 0. and body.wipe_progress < 1.)
	if body.model == null:
		body.setup(_player)
	body.model.show()
	var right := Vector3.INF
	var left := Vector3.INF
	if _player.mounted:
		right = _player.mounted.gun.to_global(Vector3(.169, 1.053, .906))
		var gun: Node3D = _player.mounted
		left = gun.gun.to_global(Vector3(-.169, 1.053, .906))
		if gun.reload_left > 0.:
			var p: float = 1. - gun.reload_left / Config.HMG_RELOAD
			var grasp := smoothstep(.02, .24, p) * (1. - smoothstep(.72, .94, p))
			var feed := smoothstep(.64, .75, p) * (1. - smoothstep(.81, .93, p))
			left = left.lerp(gun._cassette.to_global(Vector3(-.315, .99, .528)), grasp)
			left = left.lerp(gun.belt.to_global(Vector3(-.193, 1.091, .397)), feed)
		elif body.jam_progress > 0.:
			var motion := jam_motion()
			left = left.lerp(gun.gun.to_global(Vector3(-.175, 1.13, .47 + motion.y*.14)), motion.x)
			right += gun.gun.global_basis.y * motion.z * .065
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
		if not present:
			# F1 guns use an enlarged camera-space rig. Convert the anchors to
			# the same world pose as F2 without moving the muzzle or shot ray.
			var eye: Camera3D = _player.eye
			if right.is_finite():
				right = eye.to_global(WORLD_GRIP * eye.to_local(right))
			if left.is_finite():
				left = eye.to_global(WORLD_GRIP * eye.to_local(left))
	body.update(_player, delta, right, left)


# Add the motion before the player's single clearance sweep. Full aim,
# optics and deployed bipods retain their authored sight line.
func handling(blend: float, draw: float, inspection: float) -> Transform3D:
	if _player.mounted or remote or _player.bipod.active:
		return Transform3D.IDENTITY
	var low := (1. - blend) * (1. - inspection)
	var step := body._step
	var carry_weight := body._pace * low * (1. - body._airborne)
	var run := body._sprint * low
	var crawl := body.prone_amount * carry_weight
	var rise := 4.*blend*(1. - blend)
	var reach := 4.*draw*(1. - draw)
	var wipe := smoothstep(.0,.18,body.wipe_progress) * (1. - smoothstep(.78,1.,body.wipe_progress))
	var dip := body._land() - .45*body._takeoff
	var offset := Vector3(.025*sin(step-.46), -.018*cos(step*2. - .74), .012*sin(step*2.)) * carry_weight
	var tilt := Vector3(.019*sin(2.*step-.31), -.022*cos(step), -.035*sin(step)) * carry_weight
	# Take the stock across the chest while running and lead the muzzle
	# into the shoulder pocket on a curved draw instead of a linear lift.
	offset += Vector3(-.052,-.109,.064)*run + Vector3(.038,-.023,.051)*reach
	tilt += Vector3(-.15,.35,-.24)*run + Vector3(.11,.12,-.16)*reach
	offset += Vector3(-.013,.018,-.042)*rise + Vector3(.068,-.138,.011)*wipe
	tilt += Vector3(.026,.017,-.097)*rise + Vector3(-.16,-.077,-.21)*wipe
	offset += Vector3(.031*sin(step), .016*cos(step*2.), -.046*cos(step))*crawl
	tilt += Vector3(.017*sin(step), .047*cos(step), -.081*sin(step))*crawl
	offset += Vector3(-.026*body._brake.x, -.043*dip, .027*body._brake.z) * low
	tilt += Vector3(-.059*dip, -.16*body._turn, .061*body._brake.x) * low
	if _player.tool == 1:
		if body.jam_progress > 0. and _player.weapon_view._key == &"launcher":
			# The cassette is behind the trigger. Bring the shoulder mount
			# forward before reaching around it, clear of the helmet.
			var jam := jam_motion()
			offset += Vector3(.032, -.072, -.43) * jam.x
			tilt.y -= .44 * jam.x
		# Delayed shoulder compression and a small counter-rotation during
		# recovery. No additional impulses enter the camera or shot clock.
		tilt.x += (.024*body._kick - .013*body._slide) * low
		offset.z += .012*body._slide * low
	return Transform3D(Basis.from_euler(tilt), offset)


# The magazine and every installed extension pivot around the gripping
# fingers. Keep the grip closed until seating and switch to the catch only
# afterwards. Audio cues stay at .24, .72 and .86 of the controller clock.
func carbine_reload(progress: float) -> void:
	var hand: MeshInstance3D = _player._support_hand
	var magazine: Node3D = _player._rifle_magazine
	if progress >= 1. or progress <= 0.:
		magazine.transform = Transform3D(Basis.IDENTITY, _player.MAGAZINE_SEAT)
		hand.transform = Transform3D(Basis(Vector3.RIGHT, .40), _player.SUPPORT_GRIP)
		return
	var tactical: bool = _player.magazine > 0
	var grip := smoothstep(.05,.225,progress) * (1. - smoothstep(.755,.98,progress))
	var pivot: Vector3 = _player.RELOAD_GRIP
	var extra: float = _player.rifle_tuning.magazine_draw_extension()
	var transfer: Transform3D = _player.weapon_view.magazine_path(progress, tactical, false, extra)
	magazine.transform = Transform3D(transfer.basis, pivot + transfer.origin + transfer.basis*(_player.MAGAZINE_SEAT - pivot))
	var reach := 4.*grip*(1. - grip)
	hand.position = _player.SUPPORT_GRIP.lerp(pivot + transfer.origin, grip) + Vector3(-.059,-.046,0.)*reach
	var turn := Vector3(.40,0.,0.).lerp(Vector3(-.20,-.42,.49), grip)
	hand.basis = transfer.basis * Basis.from_euler(turn)
	var rack := smoothstep(.72,.80,progress) * (1. - smoothstep(.914,.995,progress))
	var pull := smoothstep(.80,.86,progress) * (1. - smoothstep(.87,.94,progress))
	var latch := Vector3(-.056,-.043,-.105) if tactical else Vector3(-.029,.028,.009 + .022*pull)
	hand.position = hand.position.lerp(latch, rack) + Vector3.LEFT*.21*rack*(1. - rack)
	hand.basis = hand.basis.slerp(Basis.from_euler(Vector3(-.11,-.28,1.04)), rack)


# Hold, pull and shake are sampled from progress, independently of frame rate.
func jam_motion() -> Vector3:
	var t := clampf(body.jam_progress, 0., 1.)
	var hold := smoothstep(.0, .17, t) * (1. - smoothstep(.8, 1., t))
	var tries := clampi(body.jam_severity, 1, 3)
	var phase := smoothstep(.17, .80, t)
	var stroke := fposmod(phase * tries, 1.)
	var pull := smoothstep(.0,.54,stroke) * (1. - smoothstep(.68,1.,stroke))
	var shake := sin(TAU*stroke*2.) * hold * pull if tries > 1 else 0.
	return Vector3(hold, pull, shake)


func _boom(delta: float) -> bool:
	var eye: Camera3D = _player.eye
	var space := _player.get_world_3d().direct_space_state
	_sweep.transform = Transform3D(Basis.IDENTITY, eye.global_position)
	_sweep.motion = Vector3.ZERO
	if _player.prone and not space.intersect_shape(_sweep, 1).is_empty():
		_reach = 0.
		return false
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
