extends RefCounted

# Aster-Sand is posed in skeleton space. Metal follows a single bone, cloth
# and glove seams blend over adjacent joints in the exported skin.
const Config := preload("res://scripts/operator_config.gd")
const MODEL := preload("res://assets/art/models/canyon23/operator/operator.glb")
const Path := AsterPlayerTuning.Path
const LEGS_LAYER := 1 << 14
const SLEEVE_LAYER := 1 << 13
const DIGITS := ["Index", "Middle", "Ring", "Little"]

var model: Node3D
var skeleton: Skeleton3D
# Normalised animation inputs. Their clocks, interruptions and effects belong
# to the controller. Sampling repeatedly at one time never advances a clip.
var wipe_progress := 0.
var prone_amount := 0.
var jam_progress := 0.
var jam_severity := 1
var _bones := {}
var _rest := {}
var _breath := 0.0
var _stride := Vector3.ZERO
var _airborne := 0.0
var _impact := 0.
var _descent := 0.
var _yaw := INF
var _turn := 0.
var _step := 0.
var _ground := [Vector4(0,1,0,0), Vector4(0,1,0,0)]
# Movement is driven by travel relative to the deck. During stance each boot
# keeps its world contact. Only the free leg anticipates the next footfall.
class Foot:
	var anchor := Vector3.INF
	var heading := 0.
	var swinging := false
	var ankle := Vector3.ZERO
	var rotation := Basis.IDENTITY
	var pad := 0.

var _feet: Array[Foot] = [Foot.new(), Foot.new()]
var _position := Vector3.INF
var _drift := Vector3.ZERO
var _pace := 0.
var _sprint := 0.
var _brake := Vector3.ZERO
var _travel := Vector3.ZERO
var _cycle := 2.45
var _deck: Node3D
var _deck_at := Vector3.ZERO
var _takeoff := 0.
var _kick := 0.
var _last_recoil := 0.
var _slide := 0.
var _leg_length := .865
var _load := 0.
var _kit := Vector4i(-1, -1, -1, -1)


static func preview(parent: Node3D, armor_rank: int, sealed: bool, medical := 0, thermal := false) -> Node3D:
	var figure := MODEL.instantiate() as Node3D
	figure.scale = Vector3.ONE * Config.BODY_SCALE
	parent.add_child(figure)
	preload("res://scripts/factory_marks.gd").helmet(figure.find_children("*", "Skeleton3D", true, false)[0])
	fit(figure, armor_rank, sealed, medical, thermal)
	return figure


static func fit(figure: Node3D, rank: int, sealed: bool, medical := 0, thermal := false) -> void:
	for i in range(1, 6):
		figure.find_child("Rank%d" % i, true, false).visible = rank >= i
		figure.find_child("Medical%d" % i, true, false).visible = medical >= i
	figure.find_child("LeftGuard", true, false).visible = rank >= 4
	figure.find_child("Seal", true, false).visible = sealed
	figure.find_child("Balaclava", true, false).visible = not sealed
	figure.find_child("ThighGuard", true, false).visible = rank >= 5
	figure.find_child("WristSeal", true, false).visible = sealed
	figure.find_child("Thermal", true, false).visible = thermal


func setup(player: CharacterBody3D) -> void:
	model = preview(player, 0, false)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.name in [&"Lowerbody", &"ThighGuard"] or String(mesh.name).begins_with("Medical"):
			mesh.layers = LEGS_LAYER
		elif mesh.name in [&"LeftSleeve", &"LeftGuard"]:
			mesh.layers = SLEEVE_LAYER
		else:
			mesh.layers = Config.BODY_LAYER
	for i in skeleton.get_bone_count():
		var key := String(skeleton.get_bone_name(i))
		_bones[key] = i
		_rest[key] = skeleton.get_bone_global_rest(i).orthonormalized()
	_leg_length = _rest.ThighL.origin.distance_to(_rest.ShinL.origin) + _rest.ShinL.origin.distance_to(_rest.FootL.origin) - .002


func reset() -> void:
	wipe_progress = 0.
	prone_amount = 0.
	jam_progress = 0.
	_stride = Vector3.ZERO
	_airborne = 0.
	_descent = 0.
	_impact = 0.
	_yaw = INF
	_turn = 0.
	_step = 0.
	_position = Vector3.INF
	_drift = Vector3.ZERO
	_pace = 0.
	_sprint = 0.
	_brake = Vector3.ZERO
	_travel = Vector3.ZERO
	_deck = null
	_takeoff = 0.
	_kick = 0.
	_last_recoil = 0.
	_slide = 0.
	for foot in _feet:
		foot.anchor = Vector3.INF
		foot.swinging = false
		foot.pad = 0.
	_load = 0.
	_ground.fill(Vector4(0,1,0,0))


func _advance(player: CharacterBody3D, delta: float) -> void:
	var tuning: AsterPlayerTuning = player.operator_tuning
	var kit := Vector4i(tuning.upgrade_level(Path.ARMOR), tuning.upgrade_level(Path.STORM),
		tuning.upgrade_level(Path.HEALTH), tuning.upgrade_level(Path.THERMAL))
	if _kit != kit:
		_kit = kit
		fit(model, kit.x, kit.y > 0, kit.z, kit.w > 0)
	if delta <= 0.:
		return
	_breath = fmod(_breath + delta * lerpf(2.45, 4.1, player.effort.breath), TAU)
	var yaw := player.global_rotation.y
	var turn := angle_difference(_yaw, yaw) if is_finite(_yaw) else 0.
	_yaw = yaw
	var platform: Node3D = player._rider._deck
	_drift = player.get_platform_velocity() * delta
	if is_instance_valid(platform):
		_drift = platform.global_position - _deck_at if platform == _deck else Vector3.ZERO
		_deck_at = platform.global_position
	_deck = platform
	var now := player.global_position
	var travel := AsterArt.horizontal(now - _position - _drift) if _position.is_finite() else Vector3.ZERO
	_position = now
	if travel.length() > maxf(.55, delta * 14.) or absf(turn) > 1.15:
		travel = Vector3.ZERO
		turn = 0.
		_turn = 0.
		for foot in _feet:
			foot.anchor = Vector3.INF
	_turn = clampf((_turn + turn) * exp(-delta * 7.5), -.45, .45)
	var airborne: bool = not player.is_on_floor() and not player.mounted
	_airborne = move_toward(_airborne, 1. if airborne else 0., delta * 8.)
	_impact = move_toward(_impact, 0., delta * 3.8)
	_takeoff = move_toward(_takeoff, smoothstep(.5, 5., player.velocity.y) if airborne else 0., delta * 10.)
	if airborne:
		_descent = maxf(_descent, -player.velocity.y)
	else:
		if _descent > 2.2:
			_load = smoothstep(2.2, 8., _descent)
			_impact = 1.
		_descent = 0.
	var gait: StringName = player.gait
	var moving := not airborne and gait in [&"walk", &"sprint", &"crouch", &"crawl"]
	var velocity := AsterArt.horizontal(player.get_real_velocity() - player.get_platform_velocity()) if moving else Vector3.ZERO
	var local := player.global_basis.inverse() * velocity
	var response := 1. - exp(-delta * 15.)
	_brake = _brake.lerp((local - _travel).limit_length(3.) / 3., response)
	_travel = _travel.lerp(local, response)
	_stride = _stride.lerp(local.limit_length(1.), response)
	_sprint = move_toward(_sprint, 1. if gait == &"sprint" else 0., 6. * delta)
	_pace = move_toward(_pace, maxf(_stride.length(), minf(1., absf(_turn)*4.)), 10.*delta)
	_cycle = lerpf(2.48, 3.49, _sprint)
	if player.crouching:
		_cycle = 1.56
	elif player.prone:
		_cycle = 1.08
	if not airborne and _pace > .001:
		# Finish the open step while braking. Stance must not freeze mid-air.
		var distance := (travel.length() if moving else 0.) + absf(turn) * .63
		_step = fmod(_step + TAU * maxf(distance / _cycle, delta * 1.18), TAU)
	var recoil: float = player._recoil
	_kick = clampf(_kick + maxf(recoil - _last_recoil, 0.) * 13., 0., 1.)
	_last_recoil = recoil
	_slide = lerpf(_slide, _kick, 1. - exp(-delta*24.))
	_kick *= exp(-delta*16.)


func _land() -> float:
	return _load * smoothstep(0., .52, _impact) * (1. - smoothstep(.58, 1., _impact))


func _boot(player: CharacterBody3D, index: int, delta: float, crouch: float, prone: float) -> void:
	var state := _feet[index]
	var side := -1. if index == 0 else 1.
	var rest: Vector3 = _rest.FootL.origin if index == 0 else _rest.FootR.origin
	var neutral := rest + Vector3(side*crouch*.08, 0., -.14*side*crouch)
	# Cross-steps pass on opposite sides in depth, including a reversal.
	neutral.z -= side * .107 * absf(_stride.x) * (1. - crouch)
	var phase := fposmod(_step / TAU + index * .5, 1.)
	var contact := minf(.43, lerpf(.67, .78, _sprint) / _cycle)
	var swing := smoothstep(contact, 1., phase)
	var lift := sin(PI*swing) * _pace * (1. - _airborne)
	var grounded := player.is_on_floor() and prone < .02 and _pace > .001
	var yaw := player.global_rotation.y
	var target := neutral
	var swivel := 0.
	if grounded:
		if delta > 0. and state.anchor.is_finite():
			state.anchor += _drift
		var reached := neutral + _stride * (_cycle * contact * .5 / Config.BODY_SCALE)
		if not state.anchor.is_finite():
			state.anchor = skeleton.to_global(neutral)
			state.heading = yaw
		elif phase < contact and state.swinging:
			# Put the heel where the contact interval actually began, even
			# when a long frame has skipped over that instant.
			state.anchor = skeleton.to_global(reached - _stride * (phase*_cycle/Config.BODY_SCALE))
			state.heading = yaw
		var planted := skeleton.to_local(state.anchor)
		planted.y = neutral.y
		var forward := _stride * (_cycle * (1. - phase) / Config.BODY_SCALE)
		target = planted.lerp(reached + forward, swing)
		target = neutral + (target - neutral).limit_length(.46)
		target = neutral.lerp(target, smoothstep(0., .48, _pace))
		swivel = clampf(angle_difference(yaw, state.heading), -.55, .55) * (1. - swing)
		state.swinging = phase >= contact
	else:
		state.anchor = Vector3.INF
		state.swinging = false
	var falling := smoothstep(0., 7., _descent)
	target.z += (.045 - side*.16) * _airborne
	target.y += (.15 + side*.063 - .09*falling) * _airborne
	target.y += (.132 + .146*_sprint - .038*crouch)*lift
	if index == 1 and jam_severity == 3 and not player.mounted and not player.crouching and prone < .1:
		var brace := smoothstep(.34, .52, jam_progress) * (1. - smoothstep(.65, .82, jam_progress))
		target.y += .39*brace
		target.z -= .32*brace
	var gate := smoothstep(.28 + .12*index, .93 + .07*index, prone_amount)
	var pull := sin(PI*swing) * _pace
	var trail := Vector3(side*(.295 + .185*pull), .212 + .065*pull, 1.344 - .237*pull)
	trail += Vector3(_stride.x*.13*side*cos(_step), 0., _stride.z*.023*lift)
	target = target.lerp(trail, gate)
	var support := _support(player, target, index, delta)
	target.y += support.w
	var up := Vector3(support.x, support.y, support.z).normalized()
	var roll := lerpf(-.48, .24, swing) * lift - .25*_airborne
	var foot := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, swivel) * Basis(Vector3.RIGHT, roll)
	state.ankle = target
	state.rotation = foot.slerp(Basis(Vector3.UP, -.24*side) * Basis(Vector3.RIGHT, -1.46), gate)
	var knee := Vector3(side * (.22 + .105*pull), 0., .927 - .149*pull)
	state.pad = support.w + ((target.x - knee.x)*up.x + (target.z - knee.z)*up.z)/maxf(.65, up.y)


func update(player: CharacterBody3D, delta: float, right: Vector3, left: Vector3) -> void:
	_advance(player, delta)
	var prone := smoothstep(.09, .95, prone_amount)
	var walking := _stride.length() * (1. - _airborne)
	var crouch: float = clampf((player.STAND_EYE - player.eye.position.y) / (player.STAND_EYE - player.CROUCH_EYE), 0., 1.)
	var lean: float = -.22 * crouch - .19 * _sprint + .28 * clampf(player.eye.rotation.x, -.85, .85)
	var sight := smoothstep(0., 1., player.aim_amount)
	var draw := smoothstep(0., .24, player._draw_left)
	var shoulder_work := sin(PI*draw)
	var cut := 0.
	if player.mounted:
		lean = clampf((right.y + left.y) * .5 - player.global_position.y - 1.28, -.39, -.06)
	elif player.tool == player.KNIFE_SLOT:
		var age: float = player.weapon_view._age
		var lead := smoothstep(.0,.06,age) * (1. - smoothstep(.06,.14,age))
		var drive := smoothstep(.045,.15,age) * (1. - smoothstep(.19,.36,age))
		cut = drive - .55*lead
		lean -= .13*drive
	lean += .087*_brake.z - .09*sight + .067*_slide
	var sway := -cos(_step - .75) * _pace * (1. - _airborne)
	var bob := (.5 + .5*cos(2.*_step - 1.4)) * walking
	var land := _land()
	var pelvis := Vector3(.039*sway + .045*_brake.x,
		.982 - .54*crouch - (.047 + .026*_sprint)*bob - .078*_airborne - .121*land,
		.148*crouch + .056*land + .038*_brake.z)
	# Keep the belt behind the sight line when looking down through the visor.
	var down := 0.
	if player.eye.current and not player.mounted and not player.view.remote:
		down = smoothstep(.49, 1.31, -player.eye.rotation.x)
		pelvis.z += down * lerpf(.38 - .11 * bob, .26, crouch)
		pelvis.y -= .076 * down * down * (1. - crouch)
		lean -= .47 * down
	var fold := smoothstep(.19, .94, prone_amount)
	pelvis = pelvis.lerp(Vector3(.059*sway, .218 + .027*bob, .563 + .04*bob), fold)
	var twist := sin(_step)*_pace*lerpf(.091,.18,prone) - _turn + .09*cut
	var hip_basis := Basis(Vector3.UP, twist) * Basis(Vector3.RIGHT, lerpf(.24 * down, -1.49, fold))
	for i in 2:
		_boot(player, i, delta, crouch, prone)
		if prone_amount < .08 and down < .01 and _airborne < .01:
			var hip: Vector3 = hip_basis * ((_rest.ThighL.origin if i == 0 else _rest.ThighR.origin) - _rest.Pelvis.origin)
			var span := AsterArt.horizontal(_feet[i].ankle - pelvis - hip).length_squared()
			# Reach from the source thigh and shin, not from capsule height.
			var limit := _feet[i].ankle.y + sqrt(maxf(.32, _leg_length*_leg_length - span))
			pelvis.y = minf(pelvis.y, limit - hip.y)
	_pose("Pelvis", pelvis, hip_basis)
	var spine := pelvis + hip_basis * Vector3.UP * (.105 + .0045 * sin(_breath))
	var twist_back := -.088*sin(_step)*_pace - .2*_turn + .19*cut - .14*shoulder_work
	var bank := -.092*_brake.x - .042*sway - .092*shoulder_work + .04*_slide
	var chest := Basis.from_euler(Vector3(lerpf(lean - .13*land + .05*_takeoff, -1.34, prone), twist_back, bank))
	_pose("Spine", spine, chest)
	var neck := spine + chest * Vector3.UP * .493
	neck += Vector3(.051, -.026, -.031) * sight + Vector3(0., 0., .017*_slide)
	_pose("Head", neck, Basis.from_euler(Vector3(clampf(player.eye.rotation.x - .035*crouch, -.8, .83), .09*_turn, -.085*sight)))
	for i in 2:
		var side := -1. if i == 0 else 1.
		var suffix := "L" if i == 0 else "R"
		var hip: Vector3 = pelvis + hip_basis * (_rest["Thigh" + suffix].origin - _rest.Pelvis.origin)
		var pole := Vector3(.29*side, 0, -1).lerp(Vector3(side, -.28, -.22), smoothstep(.24, .85, prone_amount))
		var foot := _feet[i]
		_chain("Thigh" + suffix, "Shin" + suffix, "Foot" + suffix, hip, foot.ankle, pole,
			foot.rotation, smoothstep(.44 + .084*i, .83 + .087*i, prone_amount), foot.pad + .111)
		var shoulder: Vector3 = spine + chest * (_rest["Upper" + suffix].origin - _rest.Spine.origin)
		shoulder.z += .029*_slide - .047*cut*side + .053*side*sight
		shoulder.y += .034*sight - .032*draw + .02*player.bipod.grip
		_arm(player, suffix, side, shoulder, chest, right if i == 1 else left, side*cos(_step)*walking)


# A sole is supported by its toe or heel at a stair lip. On ramps use the
# actual plane rather than tilting a boot across two unrelated stair treads.
func _support(player: CharacterBody3D, at: Vector3, index: int, delta: float) -> Vector4:
	var current: Vector4 = _ground[index]
	if delta <= 0.:
		return current
	var target := Vector4(0, 1, 0, 0)
	if player.is_on_floor():
		var highest := -.28
		for offset: float in [-.05, .15]:
			var point := skeleton.to_global(Vector3(at.x, 0., at.z - offset))
			var hit := AsterArt.ray(player.get_world_3d(), point + Vector3.UP*.28,
				point - Vector3.UP*.26, player.collision_mask, false, [player.get_rid()])
			if hit.is_empty() or hit.normal.y < .65:
				continue
			var normal: Vector3 = player.global_basis.inverse() * hit.normal
			var height: float = skeleton.to_local(hit.position).y - offset*normal.z/normal.y
			if height > highest:
				highest = height
				target = Vector4(normal.x, normal.y, normal.z, height)
	_ground[index] = current.lerp(target, 1. - exp(-delta*29.))
	return _ground[index]


func _arm(player: CharacterBody3D, suffix: String, sign_side: float, shoulder: Vector3,
		chest: Basis, grip: Vector3, wave: float) -> void:
	var wrist: Vector3
	var palm: Basis
	var inward := Vector3(-.7468*sign_side, 0, .665).normalized()
	var left := sign_side < 0
	var wiping: bool = left and wipe_progress > 0. and wipe_progress < 1. and not player.mounted
	var curl := 0.
	if grip.is_finite():
		var handle := skeleton.to_local(grip)
		var under: bool = left and not player.mounted and player.tool == 1
		var pointing := (handle - shoulder).normalized()
		if pointing.is_zero_approx():
			pointing = Vector3.FORWARD
		var face := Vector3.UP if under else Vector3.LEFT * sign_side
		if not player.mounted:
			face = (player.global_basis.inverse() * player._weapon_slot.global_basis).orthonormalized() * face
		var normal := face.slide(pointing).normalized()
		if normal.is_zero_approx():
			normal = Vector3.FORWARD.slide(pointing).normalized() if absf(pointing.z) < .9 else Vector3.UP.slide(pointing).normalized()
		wrist = handle - pointing * .078 - normal * .024
		palm = Basis.looking_at(pointing, normal) * Basis.looking_at(Vector3.DOWN, inward).inverse()
		curl = 1.
		if player.tool in [3, 4] and not player.mounted:
			curl = 1. - smoothstep(.12, .19, player.weapon_view._age) * (1. - smoothstep(.29, .48, player.weapon_view._age))
	else:
		wrist = shoulder + chest * Vector3(.12 * sign_side, -.475, -.12 + .14 * wave)
		palm = chest
	if wiping:
		var contact := smoothstep(.0, .2, wipe_progress) * (1. - smoothstep(.8, 1., wipe_progress))
		var t := smoothstep(.2, .8, wipe_progress)
		var uv := Vector2(.22 + .56*t, .55 - .14*sin(PI*t))
		var eye: Camera3D = player.eye
		var distance := .185 if player.eye.current else .108
		var point := eye.project_position(eye.get_viewport().get_visible_rect().size*uv, distance)
		var aim := skeleton.global_basis.orthonormalized().inverse() * eye.global_basis
		var fingers := Vector3(.22 + .48*t, 1., -.095*sin(PI*t)).normalized()
		var flat := aim * Basis.looking_at(fingers, Vector3.BACK) * Basis.looking_at(Vector3.DOWN, inward).inverse()
		wrist = wrist.lerp(skeleton.to_local(point) - aim*fingers*.105, contact)
		palm = palm.slerp(flat, contact)
		curl = lerpf(curl, -.22, contact)
	# Allow the shoulder to roll forward as the support hand reaches
	# along a long barrel. The IK solver still limits both bone lengths.
	var prone := smoothstep(.44, .98, prone_amount)
	var pole := Vector3(sign_side * .69, -1, .56)
	var elbow_pad := .091
	var press := prone
	if left:
		var action := maxf(jam_progress, wipe_progress)
		if player.reload_left > 0.:
			action = 1. - player.reload_left / player._reload_duration
		var grasp := smoothstep(.0,.17,action) * (1. - smoothstep(.80,1.,action))
		pole.x -= .46*grasp
		pole.z -= .32*grasp
		press *= 1. - grasp
		curl *= 1. - .43*sin(PI*grasp)
	var push := smoothstep(-.45, .85, wave) * prone * _pace
	shoulder.z -= .081 * push
	elbow_pad += .081 * push
	var reach := clampf(shoulder.distance_to(wrist) - .51, 0., .117)
	shoulder += shoulder.direction_to(wrist) * reach
	if press > 0. and player.is_on_floor():
		var floor_normal := player.global_basis.inverse() * player.get_floor_normal()
		if floor_normal.y > .65:
			var support := shoulder.lerp(wrist, .46)
			elbow_pad -= (support.x*floor_normal.x + support.z*floor_normal.z) / floor_normal.y
	_chain("Upper" + suffix, "Lower" + suffix, "Hand" + suffix, shoulder, wrist,
		pole, palm, press, elbow_pad)
	var axis := Vector3(.665 * sign_side, 0, .7468).normalized()
	for i in DIGITS.size():
		var digit: String = DIGITS[i] + suffix
		var bend := sign_side * curl * (.83 + i*.075)
		if not left and i == 0 and player.tool == 1:
			bend *= .57 + .27*smoothstep(0., .02, player._recoil)
		_curl(digit, axis, -.61*bend)
		_curl("Pip" + digit, axis, -.99*bend)
		_curl("Tip" + digit, axis, -.56*bend)
	_curl("Thumb" + suffix, Vector3.UP, -.43*sign_side*curl)
	_curl("TipThumb" + suffix, axis, -.35*sign_side*curl)


func _curl(key: String, axis: Vector3, angle: float) -> void:
	var index: int = _bones[key]
	var bind: Transform3D = _rest[key]
	var local_axis := bind.basis.transposed() * axis
	var rest := skeleton.get_bone_rest(index).basis.get_rotation_quaternion()
	skeleton.set_bone_pose_rotation(index, rest * Quaternion(local_axis.normalized(), angle))


func _pose(key: String, origin: Vector3, rot: Basis) -> void:
	var bind: Transform3D = _rest[key]
	skeleton.set_bone_global_pose(_bones[key], Transform3D(rot * bind.basis, origin))


func _chain(upper: String, lower: String, tip: String, base: Vector3, target: Vector3,
		pole: Vector3, tip_rotation: Basis, press := 0., pad := 0.) -> void:
	var u: Transform3D = _rest[upper]
	var l: Transform3D = _rest[lower]
	var t: Transform3D = _rest[tip]
	var first := l.origin - u.origin
	var second := t.origin - l.origin
	var a := first.length()
	var b := second.length()
	var distance := clampf(base.distance_to(target), absf(a - b) + .001, a + b - .001)
	var axis := base.direction_to(target)
	if axis.is_zero_approx():
		axis = Vector3.DOWN
	var across := pole.slide(axis).normalized()
	if across.is_zero_approx():
		across = axis.cross(Vector3.RIGHT).normalized()
	var along := (distance * distance + a * a - b * b) / (2. * distance)
	var radius := sqrt(maxf(0., a * a - along * along))
	var center := base + axis * along
	if press > 0. and radius > .001:
		# The bend lies on a circle normal to the bone-to-bone axis.
		# Pick the lateral solution at pad height, preserving both lengths.
		var up := Vector3.UP.slide(axis)
		var vertical := radius * up.length()
		if vertical > .001:
			var height := clampf((pad - center.y) / vertical, -.995, .995)
			up = up.normalized()
			var tangent := axis.cross(up)
			if tangent.dot(pole) < 0.:
				tangent = -tangent
			var contact := up*height + tangent*sqrt(1. - height*height)
			across = across.slerp(contact, press).normalized()
	var joint := center + across * radius
	var end := base + axis * distance
	_pose(upper, base, Basis(Quaternion(first.normalized(), base.direction_to(joint))))
	_pose(lower, joint, Basis(Quaternion(second.normalized(), joint.direction_to(end))))
	_pose(tip, end, tip_rotation)
