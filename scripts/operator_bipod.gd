extends RefCounted

const Config := preload("res://scripts/operator_config.gd")
const Kind := preload("res://scripts/weapon_tuning.gd").Kind
const MASK := AsterArt.SOLID | AsterArt.OPERATOR_BARRIER
const SEATS := {Kind.RIFLE: -.62, Kind.SNIPER: -.75, Kind.LMG: -.655}
const TOUCHDOWN := .72
const MIN_PITCH := -.34
const MAX_PITCH := .22
const IMPULSE_TIME := .135
const PAD := .0125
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
var _pivot := Vector3.ZERO
var _stand := Basis.IDENTITY
var _seat := 0.
var _radius := 0.
var _spread := 0.
var _scale := 1.
var _recoil := Vector2.ZERO
var _age := 1.
var _shot := 0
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
var _clearance := PhysicsShapeQueryParameters3D.new()


func setup(slot: Node3D) -> void:
	root.name = "Bipod"
	slot.add_child(root)
	_mount.append(AsterArt.box(root, Vector3(.104, .03, .061), Vector3.ZERO, RUBBER))
	for side: float in [-1., 1.]:
		var leg := Node3D.new()
		root.add_child(leg)
		_legs.append(leg)
		# Pick the matching fixed-length steel lower piece once per weapon.
		for kind in [Kind.RIFLE,Kind.LMG,Kind.SNIPER]:
			var tube := Node3D.new()
			leg.add_child(tube)
			tube.name = str(kind)
			tube.hide()
			var length := Config.BIPOD_LENGTH
			if kind==Kind.LMG:
				length -= .2454713
			elif kind==Kind.SNIPER:
				length -= .3459716
			AsterArt.primitive(tube, "cylinder", Vector3(.023,length,.023), Vector3.DOWN*length*.5, STEEL)
			AsterArt.primitive(tube, "cylinder", Vector3(.032,length*.52,.032), Vector3.DOWN*length*.26, RUBBER)
			AsterArt.primitive(tube, "cylinder", Vector3(.036,.024,.036), Vector3.DOWN*length*.52, COLLAR)
		var pin := AsterArt.primitive(root, "cylinder", Vector3(.039, .026, .039), Vector3(.048 * side, 0, 0), COLLAR)
		pin.rotation.z = PI / 2
		_mount.append(pin)
		_shoes.append(AsterArt.box(root, Vector3(.057, .025/.515, .058), Vector3.ZERO, RUBBER))
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = 1 << 19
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
	_seat = 0.
	_recoil = Vector2.ZERO
	_age = 1.
	_recover = 0.
	_present = false
	offset = Vector3.ZERO
	tilt = Vector3.ZERO
	grip = 0.
	_fold_trusses()
	root.hide()


func _sector(yaw: float, pitch: float) -> Vector2:
	var limit := deg_to_rad(Config.BIPOD_YAW)
	return Vector2(_yaw + clampf(angle_difference(_yaw,yaw),-limit,limit),
		clampf(pitch,maxf(MIN_PITCH,_pitch-deg_to_rad(Config.BIPOD_DOWN)),
			minf(MAX_PITCH,_pitch+deg_to_rad(Config.BIPOD_UP))))


func constrain(player: CharacterBody3D) -> void:
	if active:
		var angles := _sector(player.rotation.y,player.eye.rotation.x)
		player.basis = Basis(Vector3.UP,angles.x)
		player.eye.basis = Basis(Vector3.RIGHT,angles.y)


static func impulse_curve(age: float) -> Vector2:
	var punch := smoothstep(0.,.019,age)*(1.-smoothstep(.019,.085,age))
	var settle := smoothstep(.042,.083,age)*(1.-smoothstep(.083,IMPULSE_TIME,age))
	return Vector2(punch, settle)


static func sight_kick(curve: Vector2) -> float:
	return .00185*curve.x - .00034*curve.y


# Follow the pads through the approach. Only the M-75 can stay on its
# feet off sights, and only after both legs have rotated into place.
func prepare(player: CharacterBody3D, delta: float, aiming: bool, moving: bool, aim: float) -> void:
	var kind: int = player.weapons.primary
	_age += delta
	_recoil = Vector2.ZERO
	if active and _age < IMPULSE_TIME:
		var curve := impulse_curve(_age)
		if kind==Kind.LMG:
			_recoil = Vector2(.0038*curve.x-.00065*curve.y,.0013*curve.x*sin(_shot*2.39))
		player._set_view_kick(sight_kick(curve))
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
	var was_tracking := _tracking
	var keep := belt and active
	var unseated: bool = belt and _tracking and (height != _height or player.fault.severity == 3)
	if moving or unseated or not player.is_on_floor() or (not belt and not player.prone) or (
			not aiming and not keep) or (player.reload_left > 0. and not active):
		release(aiming and (moving or _held or active or unseated))
	elif absf(player.eye.position.y - height) > .035 or (belt and player.fault.severity == 3):
		_delay = 0.
	elif not _tracking and not _held and (_blend<=0. or (_kind==kind and not belt)):
		_delay -= delta
		if _delay <= 0.:
			_delay = .18
			_find_support(player)
			# Don't pull a settled sight off target if a ledge comes into
			# reach while the operator is already looking through the glass.
			if _tracking:
				_height = height
				_lift_from = 0.
				_present = _present or player.aim_amount < .65
	# Verify the locked pair before touchdown as well as after it. Never
	# grant an active frame or clear the shooter's kick on a lost ledge.
	if was_tracking and _tracking and (kind != _kind or player.global_position.distance_to(_anchor) > .05 or not _intact(player)):
		release(true)
	var seconds := Config.BIPOD_SET if _tracking else Config.BIPOD_LIFT
	if not belt:
		seconds = .36 if _tracking else .32
	_blend = move_toward(_blend, 1. if _tracking else 0., delta / seconds)
	_seat = smoothstep(.42,TOUCHDOWN,_blend)
	if not _tracking and _lift_from>=TOUCHDOWN:
		_seat = smoothstep(_lift_from-.32,_lift_from,_blend)
	if _tracking and not active and aim > .65 and _blend >= TOUCHDOWN:
		player._recoil = 0.
		player._set_view_kick(0.)
		active = true
		constrain(player)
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
	if belt:
		_machine_pose(player.reload_left>0.)
	else:
		_pose(player.reload_left>0.)


func _machine_pose(reloading: bool) -> void:
	var lift := smoothstep(.01,.36,_blend)*(1.-smoothstep(.46,TOUCHDOWN,_blend))
	var reach := smoothstep(.12,.34,_blend)*(1.-smoothstep(.56,.74,_blend))
	if not _tracking and _lift_from>=TOUCHDOWN:
		var phase := _lift_from-_blend
		lift = smoothstep(0.,.32,phase)*smoothstep(0.,.52,_blend)
		reach = smoothstep(.01,.23,phase)*smoothstep(.14,.46,_blend)
	grip = 0. if reloading else reach
	offset = Vector3(.032,.068,.015)*lift
	tilt = Vector3(.149,.113,-.199)*lift


func _pose(reloading: bool) -> void:
	var load_up := smoothstep(.08, .45, _blend) * (1. - smoothstep(.49, .85, _blend))
	var settle := smoothstep(.73, .85, _blend) * (1. - smoothstep(.85, 1., _blend))
	var draw := smoothstep(.04, .34, _blend) * (1. - smoothstep(.40, .79, _blend))
	var reach := smoothstep(.12, .39, _blend) * (1. - smoothstep(.55, .81, _blend))
	# Lift off the rest before drawing the stock back. An interrupted
	# deployment starts its pickup at the current phase, without a jump.
	var lift := smoothstep(0., .20, _lift_from - _blend) * smoothstep(.19, .67, _blend) if not _tracking else 0.
	grip = 0. if reloading else maxf(reach, lift * .55)
	var weight := 1. - _recover if _present else 0.
	offset = Vector3(.047 * load_up, .042 * load_up - .012 * settle + .052 * lift,
		.055 * draw - .038 * reach + .072 * lift) * weight
	tilt = Vector3(.068 * load_up - .016 * settle + .045 * lift,
		-.032 * draw, -.22 * load_up + .085 * lift) * weight


func sight(aim: float) -> float:
	if _kind==Kind.LMG and _blend>0.:
		if not _tracking and _lift_from>=TOUCHDOWN:
			return aim*(1.-smoothstep(.06,.53,_blend)*(1.-_seat))
		return aim*smoothstep(.72,1.,_blend)
	if not _present:
		return aim
	return lerpf(smoothstep(.07,.88,_blend),aim,_recover)


func impulse() -> void:
	_age = 0.
	_shot += 1


func guide(hand: MeshInstance3D) -> void:
	if grip > 0. and _kind!=Kind.LMG:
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
	root.visible = player.tool == 1 and SEATS.has(kind) and not player.through_optic() and (strut or _blend>0.)
	if not strut and not _tracking and _blend <= 0.:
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
		part.visible = not strut or _blend>0.
	var slot: Node3D = player._weapon_slot
	# Seat the centre bearing. The camera follows the stock, while the
	# sight and receiver can pan and pitch above the stationary yoke.
	if _seat>0.:
		var joint := root.global_position
		var goal := _pivot
		if not _tracking:
			goal += player.global_position-_anchor
		player.eye.global_position += (goal-joint)*_seat
		if not _recoil.is_zero_approx():
			var centre := root.global_position
			slot.basis = Basis.from_euler(Vector3(_recoil.x,_recoil.y,0))*slot.basis
			slot.global_position += centre-root.global_position
	_place_legs(player.weapon_view,kind,strut)


func follow_eye(player: CharacterBody3D) -> void:
	# The recoil transform is already applied to the receiver this tick.
	player.eye.global_position += _pivot-root.global_position
	_place_legs(player.weapon_view,_kind,not _trusses.is_empty())


# The player and crew use the same GLB hinges, extensions and rubber feet.
func _place_legs(weapon: Node3D, kind: int, strut: bool) -> void:
	var fixed := (root.global_basis.orthonormalized().transposed()*_stand).orthonormalized()
	var swing := smoothstep(.28,.61,_blend)
	if not _tracking and _lift_from>=TOUCHDOWN:
		swing = smoothstep(.19,.62,_blend)
	var lock := Basis.IDENTITY.slerp(fixed,_seat)
	for i in _mount.size():
		var part := _mount[i]
		part.basis = lock
		if i>0:
			part.position = lock*Vector3(-.048 if i==1 else .048,0,0)
			part.basis *= Basis(Vector3.BACK,PI*.5)
	for i in 2:
		var side := -1. if i==0 else 1.
		var hinge := _hinges[i] if strut else Vector3(side*.043,0,0)
		var rest := _rests[i] if strut else Vector3(hinge.x*.21,-.029,-.295)
		var axis := Vector3(side*_spread,-_radius,-Config.BIPOD_TOE/_scale) if _blend>0. else Vector3.DOWN
		var turn := Basis(Quaternion(rest.normalized(),axis.normalized()))
		var rotation := lock * Basis.IDENTITY.slerp(turn,swing)
		var joint := lock*hinge
		var direction := rotation*rest.normalized()
		var toe := joint+direction*Config.BIPOD_LENGTH
		var start := joint
		if strut:
			var model: Node3D = weapon._model
			var mount := model.transform.affine_inverse()*(root.position+hinge)
			var moved := model.transform.affine_inverse()*(root.position+joint)
			var basis := model.basis.inverse()*rotation*model.basis
			_trusses[i].transform = Transform3D(basis,moved-basis*mount)*_folded[i]
			start += direction*rest.length()
		var leg := _legs[i]
		leg.transform = Transform3D(Basis(Quaternion(Vector3.DOWN,direction)),start)
		for tube in leg.get_children():
			tube.visible = tube.name==str(kind)
		var pad := _shoes[i]
		pad.position = toe
		pad.basis = lock * Basis(Vector3.RIGHT,PI*.5*(1.-swing))
	if kind==Kind.LMG and grip>0.:
		var hand: Node3D = weapon._support
		var catch := root.to_global((lock*_hinges[0]).lerp(_shoes[0].position,.49))
		hand.global_position = hand.global_position.lerp(catch,grip)


func _notice(reason: String) -> void:
	hint = reason
	_hint_time = .36

func _find_support(player: CharacterBody3D) -> void:
	_probe(player, true)

# Predict the settled geometry independently of the current ADS blend,
# reload, recoil and camera offset. On the A-02 the optic lift translates
# the muzzle and both hinges equally, so it cancels in their difference.
func _clear(player: CharacterBody3D, pivot: Vector3) -> bool:
	if _clearance.shape == null:
		var envelope := SphereShape3D.new()
		envelope.radius = player.WEAPON_CLEARANCE
		_clearance.shape = envelope
		_clearance.margin = .012
		_clearance.collision_mask = MASK | player.WEAPON_COVER
	var rifle: bool = player.weapons.primary == Kind.RIFLE
	var mount := Vector3(0.,-.048,SEATS[Kind.RIFLE]) if rifle else root.position
	var tip: Vector3 = player._carbine.muzzle_offset.transform * player.MUZZLE if rifle else player.weapon_view.tip
	var angles := Vector2(player.rotation.y,player.eye.rotation.x-player._view_kick)
	if _tracking:
		angles = _sector(angles.x,angles.y)
	var aim := Basis(Vector3.UP,angles.x) * Basis(Vector3.RIGHT,angles.y)
	var receiver := pivot - aim * mount * _scale
	var ads: Vector3 = player.AIM_POSITION if rifle else player.weapon_view.ads
	if rifle:
		ads.y += player._carbine.optic_lift(player.SIGHT_HEIGHT)
	var shoulder := receiver - aim * ads * _scale
	var end: Vector3 = receiver + aim * (tip + player.TOOL_TIP_MARGIN) * _scale
	var world := player.get_world_3d()
	# A beam can clear the low bearing but cover the seated sight.
	if not AsterArt.ray(world,shoulder,shoulder-aim.z*1.85,player.WEAPON_COVER).is_empty():
		return false
	if not AsterArt.ray(world,pivot,pivot-aim.z*1.85,player.WEAPON_COVER).is_empty():
		return false
	# cast_motion ignores shapes already intersecting at the start.
	var space := world.direct_space_state
	_clearance.transform = Transform3D(Basis.IDENTITY,shoulder)
	_clearance.motion = Vector3.ZERO
	if not space.intersect_shape(_clearance,1).is_empty():
		return false
	_clearance.motion = end-shoulder
	var fraction := space.cast_motion(_clearance)
	return not fraction.is_empty() and fraction[0] >= 1.


func _probe(player: CharacterBody3D, engage: bool) -> void:
	var eye: Vector3 = player.eye.global_position if player.prone or player.weapons.primary == Kind.LMG else player.global_position + Vector3.UP * player.PRONE_EYE
	var world := player.get_world_3d()
	var forward := -player.global_basis.z
	var step := player.global_basis.x * Config.BIPOD_HALF_WIDTH
	var kind: int = player.weapons.primary
	var reach := .96 if kind==Kind.RIFLE else .93 if not player.prone else .81
	var pitch: float = player.eye.rotation.x-player._view_kick
	if pitch < MIN_PITCH or pitch > MAX_PITCH:
		return
	var width := .043
	if kind != Kind.RIFLE:
		var model: Node3D = player.weapon_view._model
		if _trusses.is_empty() or _trusses[0].get_parent() != model:
			_bind_trusses(model,kind)
		width = absf(_hinges[0].x)
	_size_legs(player.view.carry.scale.x,width)
	var single := false
	var blocked := false
	for distance: float in [reach,reach-.075,reach+.075,.81,.69,1.02]:
		var pads := PackedVector3Array()
		for side: float in [-1.,1.]:
			var top := eye + forward * distance + step * side
			var hit := AsterArt.ray(world, top, top + Vector3.DOWN * .68, MASK)
			if hit.is_empty() or hit.normal.y < .91 or eye.y - hit.position.y < .18:
				continue
			var point: Vector3 = hit.position
			if not _footprint(world,point,forward):
				continue
			if not AsterArt.ray(world, eye, point + Vector3.UP * .04, MASK).is_empty():
				continue
			pads.append(point)
		single = single or pads.size() == 1
		if pads.size() != 2 or absf(pads[0].y - pads[1].y) > .003:
			continue
		var pivot := (pads[0]+pads[1])*.5-forward*Config.BIPOD_TOE+Vector3.UP*(_radius*_scale+PAD)
		if not _clear(player,pivot):
			blocked = true
			continue
		if not engage:
			_notice("Упор доступен" if player.prone else "Лечь для упора")
			return
		feet = pads
		_stand = player.global_basis.orthonormalized()
		_pivot = pivot
		_yaw = player.rotation.y
		_pitch = pitch
		_anchor = player.global_position
		_kind = kind
		_tracking = true
		_held = false
		hint = ""
		return
	if player.prone and engage:
		_notice("Ствол закрыт" if blocked else ("Нет второй опоры" if single else "Ближе к краю"))

func _size_legs(scale: float, width: float) -> void:
	_scale = scale
	_spread = Config.BIPOD_HALF_WIDTH/_scale-width
	_radius = sqrt(Config.BIPOD_LENGTH**2-_spread**2-(Config.BIPOD_TOE/_scale)**2)


func attach_rest(weapon: Node3D, kind: int, scale: float) -> void:
	setup(weapon)
	_bind_trusses(weapon._model, kind)
	_size_legs(scale,absf(_hinges[0].x))
	_stand = Basis(Vector3.UP,PI)
	_kind = kind
	for mesh: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
		mesh.layers = 1
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func on_rest(weapon: Node3D, seated: bool) -> void:
	if seated:
		root.show()
		_seat = 1.
		_blend = 1.
		_place_legs(weapon,_kind,true)
	elif root.visible:
		root.hide()
		for i in 2:
			_trusses[i].transform = _folded[i]


func _intact(player: CharacterBody3D) -> bool:
	var world := player.get_world_3d()
	if feet.size() != 2:
		return false
	if not _clear(player,_pivot):
		_notice("Ствол закрыт")
		return false
	for foot in feet:
		if not _footprint(world,foot,-_stand.z):
			return false
	return true

func _footprint(world: World3D, at: Vector3, forward: Vector3) -> bool:
	return _contact(world,at,.003) and _contact(world,at+forward*.035) and _contact(world,at-forward*.035)


func _contact(world: World3D, at: Vector3, tolerance := .02) -> bool:
	var hit := AsterArt.ray(world, at + Vector3.UP * .046, at + Vector3.DOWN * .046, MASK)
	return not hit.is_empty() and hit.normal.y >= .91 and absf(hit.position.y - at.y) < tolerance
