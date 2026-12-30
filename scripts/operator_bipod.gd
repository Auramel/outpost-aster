extends RefCounted

const Config := preload("res://scripts/operator_config.gd")
const Kind := preload("res://scripts/weapon_tuning.gd").Kind
const MASK := AsterArt.SOLID | AsterArt.OPERATOR_BARRIER
const SEATS := {Kind.RIFLE: -.62, Kind.SNIPER: -.75, Kind.LMG: -.655}
const TOUCHDOWN := .77
const RUBBER := Color("#21242a")
const STEEL := Color("#545b60")
const COLLAR := Color("#393e42")

var offset := Vector3.ZERO
var tilt := Vector3.ZERO
var grip := 0.
var _tracking := false
var _present := false
var _lift_from := 0.
var _recover := 0.
var _mount: Array[Node3D] = []
var _trusses: Array[Node3D] = []
var _folded: Array[Transform3D] = []
var _hinges: Array[Vector3] = []
var _rests: Array[Vector3] = []
var _targets := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var active := false
var feet := PackedVector3Array()
var root := Node3D.new()
var _legs: Array[Node3D] = []
var _shoes: Array[Node3D] = []
var _yaw := 0.
var _pitch := 0.
var _anchor := Vector3.ZERO
var _delay := 0.
var _blend := 0.
var hint := ""
var _hint_time := 0.
var _near_timer := 0.
var _held := false
var _kind := -1
var _height := 0.


func setup(slot: Node3D) -> void:
	root.name = "Bipod"
	slot.add_child(root)
	_mount.append(AsterArt.box(root, Vector3(.104, .03, .061), Vector3.ZERO, RUBBER))
	for side: float in [-1., 1.]:
		var leg := Node3D.new()
		root.add_child(leg)
		_legs.append(leg)
		AsterArt.primitive(leg, "cylinder", Vector3(.023, .99, .023), Vector3.DOWN * .5, STEEL)
		AsterArt.primitive(leg, "cylinder", Vector3(.032, .53, .032), Vector3.DOWN * .285, RUBBER)
		AsterArt.primitive(leg, "cylinder", Vector3(.036, .064, .036), Vector3.DOWN * .554, COLLAR)
		var pin := AsterArt.primitive(root, "cylinder", Vector3(.039, .026, .039), Vector3(.048 * side, 0, 0), COLLAR)
		pin.rotation.z = PI / 2
		_mount.append(pin)
		_shoes.append(AsterArt.box(root, Vector3(.057, .025, .058), Vector3.ZERO, RUBBER))
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = AsterModels.VIEWMODEL_LAYER
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.hide()


func release(wait_for_trigger := false) -> void:
	if _tracking:
		_lift_from = _blend
	_tracking = false
	active = false
	_held = wait_for_trigger
	_delay = 0.


func reset() -> void:
	release(true)
	_blend = 0.
	_lift_from = 0.
	_recover = 0.
	_present = false
	offset = Vector3.ZERO
	tilt = Vector3.ZERO
	grip = 0.
	_fold_trusses()
	root.hide()


func constrain(player: CharacterBody3D) -> void:
	if active:
		var limit := deg_to_rad(Config.BIPOD_YAW)
		player.rotation.y = _yaw + clampf(angle_difference(_yaw, player.rotation.y), -limit, limit)
		player.eye.rotation.x = clampf(player.eye.rotation.x, _pitch - deg_to_rad(Config.BIPOD_DOWN),
			_pitch + deg_to_rad(Config.BIPOD_UP))


# Follow the pads through the approach. Only the M-75 can stay on its
# feet off sights, and only after both legs have finished extending.
func prepare(player: CharacterBody3D, delta: float, aiming: bool, moving: bool, aim: float) -> void:
	var kind: int = player.weapons.primary
	_hint_time -= delta
	_near_timer -= delta
	if _hint_time <= 0. or moving or player.tool != 1 or not SEATS.has(kind):
		hint = ""
	if not aiming:
		_held = false
	if player.tool != 1 or not SEATS.has(kind):
		if _blend > 0. or _tracking:
			reset()
		return
	var belt := kind == Kind.LMG
	var height: float = player.PRONE_EYE if player.prone else player.CROUCH_EYE if player.crouching else player.STAND_EYE
	if not moving and player.is_on_floor() and _near_timer <= 0. and not _tracking and not _held:
		_near_timer = .28
		if not aiming and player.prone:
			_probe(player, false)
		elif not belt and not player.prone and aiming:
			var start: Vector3 = player.global_position + Vector3.UP * .5
			var edge := start - player.global_basis.z * .91
			var h := AsterArt.ray(player.get_world_3d(), edge, edge + Vector3.DOWN * .48, MASK)
			if not h.is_empty() and h.normal.y > .91 and player._legs_clear(player.global_transform):
				_probe(player, false)
	var keep := belt and active
	var unseated: bool = belt and _tracking and (height != _height or player.fault.severity == 3)
	if moving or unseated or not player.is_on_floor() or (not belt and not player.prone) or (
			not aiming and not keep) or (player.reload_left > 0. and not active):
		release(aiming and (moving or _held or active or unseated))
	elif absf(player.eye.position.y - height) > .035 or (belt and player.fault.severity == 3):
		_delay = 0.
	elif not _tracking and not _held:
		_delay -= delta
		if _delay <= 0.:
			_delay = .18
			_find_support(player)
			# Don't pull a settled sight off target if a ledge comes into
			# reach while the operator is already looking through the glass.
			if _tracking:
				_height = height
				_present = _present or player.aim_amount < .65
	_blend = move_toward(_blend, 1. if _tracking else 0., delta / (Config.BIPOD_SET if _tracking else Config.BIPOD_LIFT))
	if _tracking and not active and aim > .65 and (not belt or _blend >= TOUCHDOWN):
		player._recoil = 0.
		player._set_view_kick(0.)
		_yaw = player.rotation.y
		_pitch = player.eye.rotation.x
		active = true
	if _blend == 0.:
		_present = false
		_recover = 0.
		tilt = Vector3.ZERO
		offset = Vector3.ZERO
		grip = 0.
		return
	if not _tracking and not aiming:
		_present = true
	# On a sidestep keep looking down the sights while the legs retract.
	_recover = move_toward(_recover, 1. if not _tracking and aiming and not player.reload_left else 0., delta * 8.)
	_pose(player.reload_left > 0.)
	if belt:
		# Take the cheek off the stock without dropping the receiver into
		# the parapet. Retract this support as the operator walks away.
		offset += Vector3(-.205, .103, -.04) * smoothstep(.3, TOUCHDOWN, _blend) * (1. - smoothstep(0., 1., player.aim_amount))


func _pose(reloading: bool) -> void:
	# Roll the fore-end out to work the catch, drive it forward, then
	# load the springs against the pads and let the stock settle once.
	var load_up := smoothstep(.08, .45, _blend) * (1. - smoothstep(.49, .85, _blend))
	var settle := smoothstep(.73, .85, _blend) * (1. - smoothstep(.85, 1., _blend))
	var draw := smoothstep(.04, .34, _blend) * (1. - smoothstep(.40, .79, _blend))
	var reach := smoothstep(.12, .39, _blend) * (1. - smoothstep(.55, .81, _blend))
	# Lift off the rest before drawing the stock back. An interrupted
	# deployment starts its pickup at the current phase, without a jump.
	var lift := smoothstep(0., .20, _lift_from - _blend) * smoothstep(.19, .67, _blend) if not _tracking else 0.
	if not _tracking and _kind == Kind.LMG and _lift_from >= TOUCHDOWN:
		load_up = 0.
		settle = 0.
		draw = 0.
		reach = 0.
	grip = 0. if reloading else maxf(reach, lift * .55)
	var weight := 1. - _recover if _present else 0.
	offset = Vector3(.047 * load_up, .042 * load_up - .012 * settle + .052 * lift,
		.055 * draw - .038 * reach + .072 * lift) * weight
	tilt = Vector3(.068 * load_up - .016 * settle + .045 * lift,
		-.032 * draw, -.22 * load_up + .085 * lift) * weight
	if _kind == Kind.LMG:
		# Clear the near lip first, then let the support elbow come down
		# before the sight crosses the centre of the helmet.
		var clear := load_up * (1. - smoothstep(.34, .57, _blend))
		offset += Vector3(.024 * load_up, .08 * clear - .025 * load_up - .026 * settle, -.034 * reach) * weight
		tilt += Vector3(.104 * clear - .052 * load_up - .028 * settle, 0., .045 * load_up) * weight


func sight(aim: float) -> float:
	if not _present or (_kind == Kind.LMG and not _tracking and _lift_from >= TOUCHDOWN):
		return aim
	# Keep the muzzle and hand in view until the cheek meets the stock.
	var raised := smoothstep(.07, .88, _blend)
	if _kind == Kind.LMG and active:
		raised = minf(raised, aim)
	return lerpf(raised, aim, _recover)


func guide(hand: MeshInstance3D) -> void:
	if grip > 0.:
		hand.position += grip * Vector3(-.037, .025, -.104)
		hand.rotation += grip * Vector3(-.24, -.1, .34)


func _fold_trusses() -> void:
	for i in _trusses.size():
		_trusses[i].transform = _folded[i]
	_trusses.clear()
	_folded.clear()
	_hinges.clear()
	_rests.clear()


func _bind_trusses(model: Node3D, kind: int) -> void:
	_fold_trusses()
	for side in ["L", "R"]:
		var leg := model.get_node("Leg" + side) as MeshInstance3D
		_trusses.append(leg)
		_folded.append(leg.transform)
		# SV-12 origins are the hinge pins, with the feet at the forward
		# mesh bounds. The M-75 exports separate sockets in chassis space.
		var hinge := leg.position
		var foot := hinge + Vector3.RIGHT * leg.get_aabb().position.x
		if kind == Kind.LMG:
			hinge = (model.get_node("Hinge" + side) as Node3D).position
			foot = (model.get_node("Foot" + side) as Node3D).position
		_hinges.append(model.transform * hinge)
		_rests.append(model.basis * (foot - hinge))
	root.position = (_hinges[0] + _hinges[1]) * .5
	for i in 2:
		_hinges[i] -= root.position


func solve(player: CharacterBody3D) -> void:
	var kind: int = player.weapons.primary
	var strut := kind == Kind.LMG or kind == Kind.SNIPER
	root.visible = player.tool == 1 and SEATS.has(kind) and not player.scoped() and _blend > 0.
	if not _tracking and _blend <= 0.:
		if not _trusses.is_empty():
			_fold_trusses()
		return
	if player.tool != 1 or not SEATS.has(kind):
		reset()
		return
	if strut:
		var model: Node3D = player.weapon_view._model
		if _trusses.is_empty() or _trusses[0].get_parent() != model:
			_bind_trusses(model, kind)
	else:
		if not _trusses.is_empty():
			_fold_trusses()
		root.position = Vector3(0, -.048 + player._rifle_visual.position.y, SEATS[kind])
	for part in _mount:
		part.visible = not strut
	if active and (player.global_position.distance_to(_anchor) > .05 or kind != _kind or not _intact(player)):
		release(true)
	var flat := root.global_basis.orthonormalized().inverse() * Basis(Vector3.UP, player.rotation.y)
	for i in 2:
		var side := -1. if i == 0 else 1.
		var hinge := _hinges[i] if strut else Vector3(side * .043, 0, 0)
		var rest := _rests[i] if strut else Vector3(hinge.x * .21, -.029, -.295)
		if _tracking:
			_targets[i] = root.to_local(feet[i] + Vector3.UP * .0125) - hinge
		var axis := rest
		var swing := smoothstep(.16 + .025 * i, .67 + .025 * i, _blend)
		if swing > 0.:
			# Swing through an arc while short. Extend only after clearing
			# the handguard. Keep the last local direction when walking away.
			var target: Vector3 = _targets[i]
			var extension := smoothstep(.43, TOUCHDOWN, _blend)
			var length := lerpf(minf(rest.length(), target.length()), target.length(), extension)
			length = lerpf(rest.length(), length, swing)
			axis = rest.normalized().slerp(target.normalized(), swing) * length
		var shoe := hinge + axis
		var start := hinge
		if strut:
			start = _swing_truss(player.weapon_view._model, i, hinge, rest, axis)
		var leg := _legs[i]
		var distance := start.distance_to(shoe)
		leg.visible = distance > .001
		if leg.visible:
			leg.transform = Transform3D(Basis(Quaternion(Vector3.DOWN, start.direction_to(shoe)))
				* Basis.from_scale(Vector3(1, distance, 1)), start)
		var pad := _shoes[i]
		pad.position = shoe
		pad.visible = not strut or swing > 0.
		pad.basis = Basis.IDENTITY.slerp(flat, swing)


func _swing_truss(model: Node3D, i: int, hinge: Vector3, rest: Vector3, axis: Vector3) -> Vector3:
	var truss := _trusses[i]
	if _blend <= .16:
		truss.transform = _folded[i]
		return hinge + rest
	var mount := model.transform.affine_inverse() * (root.position + hinge)
	var from := model.basis.inverse() * rest
	var to := model.basis.inverse() * axis
	var turn := Basis(Quaternion(from.normalized(), to.normalized()))
	# Slide the inner section into the jacket on shallow rests.
	var ratio := minf(1., to.length() / from.length())
	var frame := Basis.looking_at(from.normalized())
	var basis := turn * frame * Basis.from_scale(Vector3(1, 1, ratio)) * frame.transposed()
	truss.transform = Transform3D(basis, mount - basis * mount) * _folded[i]
	return hinge + axis.normalized() * minf(rest.length(), axis.length())


func _notice(reason: String) -> void:
	hint = reason
	_hint_time = .36

func _find_support(player: CharacterBody3D) -> void:
	_probe(player, true)

func _clear(player: CharacterBody3D, eye: Vector3) -> bool:
	var tip: Vector3 = player.MUZZLE if player.weapons.primary == Kind.RIFLE else player.weapon_view.tip
	var aim: Vector3 = player.AIM_POSITION if player.weapons.primary == Kind.RIFLE else player.weapon_view.ads
	var end: Vector3 = eye + player.eye.global_basis * (aim + tip + Vector3.DOWN * .025)
	var world := player.get_world_3d()
	return AsterArt.ray(world, eye, end, player.WEAPON_COVER).is_empty() and AsterArt.ray(
		world, eye, eye - player.eye.global_basis.z * 1.85, player.WEAPON_COVER).is_empty()

func _probe(player: CharacterBody3D, engage: bool) -> void:
	var eye: Vector3 = player.eye.global_position if player.prone or player.weapons.primary == Kind.LMG else player.global_position + Vector3.UP * player.PRONE_EYE
	if not _clear(player, eye):
		if player.prone:
			_notice("Ствол закрыт")
		return
	var world := player.get_world_3d()
	var forward := -player.global_basis.z
	var step := player.global_basis.x * Config.BIPOD_HALF_WIDTH
	var kind: int = player.weapons.primary
	var reach := .96 if kind == Kind.RIFLE else 1.02 if kind == Kind.SNIPER else .93
	var single := false
	for distance: float in [reach, reach - .135, reach - .265, reach + .08]:
		var pads := PackedVector3Array()
		for side: float in [-1.,1.]:
			var top := eye + forward * distance + step * side
			var hit := AsterArt.ray(world, top, top + Vector3.DOWN * .68, MASK)
			if hit.is_empty() or hit.normal.y < .91 or eye.y - hit.position.y < .18:
				continue
			var point: Vector3 = hit.position
			if not _contact(world, point + forward * .035) or not _contact(world, point - forward * .035):
				continue
			if not AsterArt.ray(world, eye, point + Vector3.UP * .04, MASK).is_empty():
				continue
			pads.append(point)
		single = single or pads.size() == 1
		if pads.size() != 2 or absf(pads[0].y - pads[1].y) > .16:
			continue
		if not engage:
			_notice("Упор доступен" if player.prone else "Лечь для упора")
			return
		feet = pads
		_anchor = player.global_position
		_kind = kind
		_tracking = true
		_held = false
		hint = ""
		return
	if player.prone and engage:
		_notice("Нет второй опоры" if single else "Ближе к краю")

func _intact(player: CharacterBody3D) -> bool:
	var world := player.get_world_3d()
	if not _clear(player, player.eye.global_position):
		_notice("Ствол закрыт")
		return false
	# Test the same physical hinge on both cameras. The eye differs only
	# by the offset needed to keep the optical axis on the reticle.
	var frame: Transform3D = root.global_transform
	if not player.view.third:
		frame.origin += player.eye.global_basis * player.view.WORLD_GRIP.origin
	for i in 2:
		var foot := feet[i]
		var side := -1. if i == 0 else 1.
		var joint := frame * (_hinges[i] if not _hinges.is_empty() else Vector3(side * .043, 0, 0))
		if not _contact(world, foot) or joint.distance_to(foot) > Config.BIPOD_MAX_LENGTH or joint.y <= foot.y + .065:
			return false
	return true

func _contact(world: World3D, at: Vector3) -> bool:
	var hit := AsterArt.ray(world, at + Vector3.UP * .046, at + Vector3.DOWN * .046, MASK)
	return not hit.is_empty() and hit.normal.y > .9 and absf(hit.position.y - at.y) < .02
