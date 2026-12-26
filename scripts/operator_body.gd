extends RefCounted

# Aster-Sand is posed in skeleton space. Metal follows a single bone, cloth
# and glove seams blend over adjacent joints in the exported skin.
const Config := preload("res://scripts/operator_config.gd")
const MODEL := preload("res://assets/art/models/canyon23/operator/operator.glb")
const Stroke := preload("res://scripts/visor_stroke.gd")
const Kind := preload("res://scripts/weapon_tuning.gd").Kind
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
var _head := Transform3D.IDENTITY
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
		elif mesh.name in [&"Arms", &"LeftSleeve", &"Rank4", &"LeftGuard", &"WristSeal"]:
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
	var neutral := rest + Vector3(side*(.016 + crouch*.061), 0., lerpf(-.037 + side*.016, -.14*side, crouch))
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
	var foot := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, swivel - side*(.11+.13*crouch)) * Basis(Vector3.RIGHT, roll)
	state.ankle = target
	state.rotation = foot.slerp(Basis(Vector3.UP, -.24*side) * Basis(Vector3.RIGHT, -1.46), gate)
	var knee := Vector3(side * (.22 + .105*pull), 0., .927 - .149*pull)
	state.pad = support.w + ((target.x - knee.x)*up.x + (target.z - knee.z)*up.z)/maxf(.65, up.y)


func update(player: CharacterBody3D, delta: float, right: Vector3, left: Vector3) -> void:
	_advance(player, delta)
	var prone := smoothstep(.09, .95, prone_amount)
	var walking := _stride.length() * (1. - _airborne)
	var crouch: float = clampf((player.STAND_EYE - player.eye.position.y) / (player.STAND_EYE - player.CROUCH_EYE), 0., 1.)
	var burden := 0.
	if player.tool == 1 and not player.mounted:
		match player.weapons.primary:
			Kind.LMG: burden = 1.
			Kind.LAUNCHER: burden = .8
			Kind.SNIPER: burden = .41
	var lean: float = -.22 * crouch - .19 * _sprint + .28 * clampf(player.eye.rotation.x, -.85, .85)
	var sight := smoothstep(0., 1., player.aim_amount)
	var pocket := 0.
	if player.tool == 1 and not player.mounted and not player.view.remote:
		pocket = (1. - prone) * (1. - .65*_sprint) * (1. - smoothstep(.49, 1.31, -player.eye.rotation.x))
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
	lean += .087*_brake.z - .09*sight + .067*_slide - .067*burden
	var sway := -cos(_step - .75) * _pace * (1. - _airborne)
	var bob := (.5 + .5*cos(2.*_step - 1.4)) * walking
	var land := _land()
	var pelvis := Vector3(.039*sway + .045*_brake.x - .024*burden,
		.97 - .53*crouch - (.047 + .026*_sprint)*bob - .078*_airborne - .121*land,
		.148*crouch + .056*land + .038*_brake.z)
	# Keep the belt behind the sight line when looking down through the visor.
	var down := 0.
	if player.eye.current and not player.mounted and not player.view.remote:
		down = smoothstep(.49, 1.31, -player.eye.rotation.x)
		pelvis.z += down * lerpf(.35 - .085 * bob, .26, crouch)
		pelvis.y -= .076 * down * down * (1. - crouch)
		lean -= .47 * down
	var fold := smoothstep(.19, .94, prone_amount)
	pelvis = pelvis.lerp(Vector3(.059*sway, .218 + .027*bob, .563 + .04*bob), fold)
	var twist := sin(_step)*_pace*lerpf(.091,.18,prone) - _turn + .09*cut
	var hip_basis := Basis(Vector3.UP, twist) * Basis(Vector3.RIGHT, lerpf(.24 * down, -1.49, fold))
	for i in 2:
		_boot(player, i, delta, crouch, prone)
		if prone_amount < .08 and _airborne < .01:
			var hip: Vector3 = hip_basis * ((_rest.ThighL.origin if i == 0 else _rest.ThighR.origin) - _rest.Pelvis.origin)
			var span := AsterArt.horizontal(_feet[i].ankle - pelvis - hip).length_squared()
			# Reach from the source thigh and shin, not from capsule height.
			var limit := _feet[i].ankle.y + sqrt(maxf(.32, _leg_length*_leg_length - span))
			pelvis.y = minf(pelvis.y, limit - hip.y)
	_pose("Pelvis", pelvis, hip_basis)
	var spine := pelvis + hip_basis * Vector3.UP * (.105 + .0045 * sin(_breath))
	var twist_back := -.137*(1. - prone) - .088*sin(_step)*_pace - .2*_turn + .19*cut - .14*shoulder_work
	var bank := -.037*burden - .092*_brake.x - .042*sway - .092*shoulder_work + .04*_slide
	var chest := Basis.from_euler(Vector3(lerpf(lean - .13*land + .05*_takeoff, -1.34, prone), twist_back, bank))
	_pose("Spine", spine, chest)
	var neck := spine + chest * Vector3.UP * .493
	neck += Vector3(.033,-.027,-.045)*pocket
	neck += Vector3(.017, .001, -.018) * sight + Vector3(0., 0., .017*_slide)
	_head = Transform3D(Basis.from_euler(Vector3(clampf(player.eye.rotation.x - .035*crouch - .114*pocket*(1. - sight), -.8, .83), .09*_turn, -.085*sight - .068*pocket)), neck)
	_pose("Head", neck, _head.basis)
	for i in 2:
		var side := -1. if i == 0 else 1.
		var suffix := "L" if i == 0 else "R"
		var hip: Vector3 = pelvis + hip_basis * (_rest["Thigh" + suffix].origin - _rest.Pelvis.origin)
		var pole := Vector3((.20 + .29*crouch)*side, 0, -1).lerp(Vector3(side, -.28, -.22), smoothstep(.24, .85, prone_amount))
		var foot := _feet[i]
		_chain("Thigh" + suffix, "Shin" + suffix, "Foot" + suffix, hip, foot.ankle, pole,
			foot.rotation, smoothstep(.44 + .084*i, .83 + .087*i, prone_amount), foot.pad + .111)
		var shoulder: Vector3 = spine + chest * (_rest["Upper" + suffix].origin - _rest.Spine.origin)
		shoulder.z += .029*_slide - .047*cut*side + .053*side*sight
		if i == 1:
			shoulder += Vector3(-.052, .044, -.028)*pocket
			if player.view.third:
				shoulder += Vector3(-.015,-.018,.046)*pocket
		else:
			shoulder.y -= .044*pocket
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


# Palm frame in the glove pattern. Four independent finger chains share
# this plane. The thumb has its own opposition and distal joint.
func _hand_basis(direction: Vector3, normal: Vector3, inward: Vector3) -> Basis:
	return Basis.looking_at(direction, normal) * Basis.looking_at(Vector3.DOWN, inward).transposed()


func _arm(player: CharacterBody3D, suffix: String, sign_side: float, shoulder: Vector3,
		chest: Basis, grip: Vector3, wave: float) -> void:
	var left := sign_side < 0.
	var inward := Vector3(-.7468*sign_side, 0, .665).normalized()
	var axis := Vector3(.665*sign_side, 0, .7468).normalized()
	var wrist := shoulder + chest * Vector3(.082 * sign_side, -.489, -.125 + .14*wave)
	var palm := chest
	var fingers := Vector4(.21,.32,.38,.43)
	var thumb := .26
	var opposition := 0.
	var spread := 0.
	var pole := Vector3(sign_side*.69, -1., .56)
	var action := 0.
	var trigger: Node3D
	var aim := skeleton.global_basis.orthonormalized().transposed()
	var kind: int = player.weapons.item(player.tool)
	if grip.is_finite():
		var frame: Node3D = player._weapon_slot
		if player.mounted:
			frame = player.mounted.gun
		elif kind > Kind.RIFLE:
			frame = player.weapon_view
		var weapon := aim * frame.global_basis.orthonormalized()
		var handle := skeleton.to_local(grip)
		var direction := Vector3.FORWARD
		var face := Vector3.LEFT * sign_side
		var depth := .07
		var gap := .02
		fingers = Vector4(.73,.88,.94,1.)
		thumb = .88
		if player.mounted:
			gap = .041
			pole.x *= 1.35
			if left and player.mounted.reload_left > 0.:
				var reload_phase: float = 1. - player.mounted.reload_left / Config.HMG_RELOAD
				action = smoothstep(.02,.24,reload_phase)*(1. - smoothstep(.72,.94,reload_phase))
				fingers = fingers.lerp(Vector4(.47,.59,.65,.69), action)
				pole.x -= action*.38
		elif player.tool == player.BINOCULAR_SLOT:
			direction = Vector3(-.36*sign_side,.79,-.56)
			face = Vector3(-sign_side,.24,0.)
			depth = .062
			fingers = Vector4(.44,.49,.59,.65)
			thumb = .46
		elif left:
			# Fore-end seats are offset to the near lower edge. Aim the
			# metacarpals across it and oppose the thumb on the near wall.
			direction = Vector3(.84,.03,-.54)
			face = Vector3(.32,1.,.04)
			fingers = Vector4(.55,.65,.69,.74)
			gap = .024
			thumb = .72
			match kind:
				Kind.RIFLE:
					direction = Vector3(.95,.13,-.29)
					face = Vector3.UP
					fingers = Vector4(.63,.78,.79,.64)
					gap = .015
					opposition = 1.
				Kind.LMG:
					direction = Vector3(.21,.08,-1.)
					face = Vector3.RIGHT
					fingers = Vector4(.79,.91,.94,.98)
					pole.x -= .31
				Kind.SHOTGUN:
					direction = Vector3(.95,.11,-.34)
					fingers = Vector4(.46,.59,.62,.68)
					gap = .032
				Kind.SNIPER:
					direction = Vector3(.72,.12,-.68)
					pole.x += .17
					fingers = Vector4(.51,.63,.69,.72)
				Kind.LAUNCHER:
					direction = Vector3(.53,.24,-.82)
					face = Vector3(.79,.62,0.)
					gap = .034
					fingers = Vector4(.38,.47,.51,.55)
					pole.x -= .22
			var box: float = player.carbine_grasp if kind == Kind.RIFLE else player.weapon_view.magazine_grasp
			var bolt: float = player.weapon_view.bolt_grasp if kind != Kind.RIFLE else 0.
			if kind == Kind.RIFLE and player.reload_left > 0.:
				var phase: float = 1. - player.reload_left / player._reload_duration
				bolt = smoothstep(.72,.80,phase) * (1. - smoothstep(.914,.995,phase))
			if jam_progress > 0.:
				bolt = maxf(bolt, player.view.jam_motion().x)
			var guide: float = player.bipod.grip
			action = maxf(maxf(box, bolt), guide)
			opposition *= 1. - action
			var seat: Node3D = player._support_hand if kind == Kind.RIFLE else player.weapon_view._support
			var transfer := seat.basis.orthonormalized() * Basis.from_euler(Vector3(-.20,-.42,.49)).transposed()
			var hold := _hand_basis(direction, face, inward)
			hold = hold.slerp(transfer * _hand_basis(Vector3(.08,-.13,-1.), Vector3.RIGHT, inward), box)
			hold = hold.slerp(_hand_basis(Vector3(.18,.48,-1.), Vector3.RIGHT, inward), bolt)
			hold = hold.slerp(_hand_basis(Vector3(.47,.4,-1.), Vector3(.94,.33,0.), inward), guide)
			direction = hold * Vector3.DOWN
			face = hold * inward
			var box_curl := Vector4(.32,.44,.47,.52) if kind == Kind.LMG else Vector4(.48,.58,.64,.65)
			fingers = fingers.lerp(box_curl, box).lerp(Vector4(.87,.86,.55,.49), bolt)
			fingers *= 1. - .31*sin(PI*action)
			thumb = lerpf(thumb, 1.08, bolt)
			gap = lerpf(gap, .012, maxf(box,bolt))
			depth = lerpf(depth, .093, bolt)
		elif kind == Kind.KNIFE:
			direction = Vector3(.08,-.35,-1.)
			fingers = Vector4(.81,.96,1.02,1.03)
			pole.x += .38
		elif kind in [Kind.FRAG, Kind.PULSE]:
			var age: float = player.weapon_view._age
			var release := smoothstep(.10,.19,age)*(1. - smoothstep(.31,.52,age))
			fingers = Vector4(.52,.63,.68,.74).lerp(Vector4(.06,.08,.14,.22), release)
			thumb = .72 - .62*release
			gap = .034 if kind == Kind.FRAG else .027
			direction = Vector3(.06,.19,-1.)
		else:
			trigger = player.trigger_pad()
			match kind:
				Kind.RIFLE:
					direction = Vector3(-.08,.09,-1.)
					fingers = Vector4(.14,.86,.94,1.)
				Kind.LMG:
					direction = Vector3(-.09,.16,-1.)
					fingers = Vector4(.13,.75,.81,.89)
					pole.x += .24
				Kind.SHOTGUN:
					direction = Vector3(-.08,.25,-1.)
					fingers = Vector4(.13,.82,.89,.92)
				Kind.SNIPER:
					direction = Vector3(-.11,.12,-1.)
					fingers = Vector4(.12,.78,.88,.93)
					pole.x -= .16
				Kind.LAUNCHER:
					direction = Vector3(-.14,.28,-1.)
					face = Vector3(-.88,.47,0.)
					fingers = Vector4(.12,.75,.82,.87)
					pole.x += .29
				_:
					fingers = Vector4(.42,.79,.87,.94)
		palm = weapon * _hand_basis(direction, face, inward)
		wrist = handle - palm * (Vector3.DOWN*depth + inward*gap)
	var wipe := wipe_progress
	var gesture: float = player.gesture_progress
	if left and not player.mounted and (wipe > 0. or gesture > 0.):
		var eye: Camera3D = player.eye
		var lift := smoothstep(.0,.2,wipe)*(1. - smoothstep(.8,1.,wipe))
		var target: Vector3
		var turn: Basis
		if wipe > 0.:
			var uv := Stroke.center(wipe)
			var arc := (uv.x - .5) / .28
			var tilt := Vector3(.42 + .22*arc,1.,-.08).normalized()
			if eye.current:
				var point := eye.project_position(eye.get_viewport().get_visible_rect().size*uv, .19)
				turn = aim * eye.global_basis * _hand_basis(tilt, Vector3.BACK, inward)
				target = skeleton.to_local(point)
			else:
				# Elliptical goggle rim, relative to Head in barkhan.cover().
				var angle := .83*arc
				var around := Basis(Vector3.UP, -angle)
				turn = _head.basis * around * _hand_basis(tilt, Vector3.BACK, inward)
				target = _head * Vector3(.123*sin(angle), .148 + (.50-uv.y)*.108, -.007-.148*cos(angle))
			fingers = fingers.lerp(Vector4(-.05,.01,.04,.08), lift)
			thumb = lerpf(thumb, .18, lift)
		else:
			lift = smoothstep(.0,.29,gesture)*(1. - smoothstep(.69,1.,gesture))
			var roll := .24*sin(TAU*smoothstep(.22,.76,gesture))
			spread = smoothstep(.09,.35,gesture)*(1. - smoothstep(.66,.93,gesture))
			var fan := Basis.from_euler(Vector3(.08,.31+roll,-.53+roll*.66))
			turn = aim * eye.global_basis * fan * _hand_basis(Vector3.UP,Vector3.BACK,inward)
			target = skeleton.to_local(eye.to_global(Vector3(-.177,-.038,-.32)))
			fingers = fingers.lerp(Vector4(1.13,1.18,1.15,-.12), spread)
			thumb = lerpf(thumb, .79, spread)
		action = lift
		opposition *= 1. - lift
		wrist = wrist.lerp(target - turn*Vector3.DOWN*.099, lift)
		wrist += aim * eye.global_basis * Vector3(-.069,-.067,-.067)*sin(PI*lift)
		palm = palm.slerp(turn, lift)
	var prone := smoothstep(.44, .98, prone_amount)
	var push := smoothstep(-.45, .85, wave) * prone * _pace
	var elbow_pad := .091 + .081 * push
	var press := prone * (1. - action)
	if left:
		pole += Vector3(-.46,.17,-.32)*action
	shoulder.z -= .081 * push
	# Clavicle travel absorbs long reaches before the fixed-length IK.
	var reach := clampf(shoulder.distance_to(wrist) - (.469 if left else .504), 0., .177)
	shoulder += shoulder.direction_to(wrist) * reach
	if press > 0. and player.is_on_floor():
		var floor_normal := player.global_basis.inverse() * player.get_floor_normal()
		if floor_normal.y > .65:
			var support := shoulder.lerp(wrist, .46)
			elbow_pad -= (support.x*floor_normal.x + support.z*floor_normal.z) / floor_normal.y
	_chain("Upper" + suffix, "Lower" + suffix, "Hand" + suffix, shoulder, wrist,
		pole, palm, press, elbow_pad)
	for i in DIGITS.size():
		var digit: String = DIGITS[i] + suffix
		var bend := sign_side*fingers[i]
		_curl(digit, axis, -.76*bend, -.43*spread if i == 3 else 0.)
		_curl("Pip" + digit, axis, -1.12*bend)
		_curl("Tip" + digit, axis, -.62*bend)
	_curl("Thumb" + suffix, Vector3.UP, -.64*sign_side*lerpf(thumb, -.09, opposition), .85*spread)
	_curl("TipThumb" + suffix, axis, -.66*sign_side*lerpf(thumb,-.08,spread))
	if trigger:
		_trigger(trigger, palm, inward, player.trigger_pull, kind == Kind.LAUNCHER)


# Solve from the knuckle to the distal pad. Keep the end joint gently
# hooked and use the actual trigger transform after the shot was accepted.
func _trigger(marker: Node3D, palm: Basis, inward: Vector3, pull: float, top: bool) -> void:
	var hand := skeleton.get_bone_global_pose(_bones.HandR)
	var base: Vector3 = hand.origin + palm * (_rest.IndexR.origin - _rest.HandR.origin)
	var first: Vector3 = _rest.PipIndexR.origin - _rest.IndexR.origin
	var second: Vector3 = _rest.TipIndexR.origin - _rest.PipIndexR.origin
	var normal := palm * Vector3.DOWN
	if top:
		normal = skeleton.global_basis.orthonormalized().transposed() * marker.global_basis.y.normalized()
	var target := skeleton.to_local(marker.global_position) + normal * .009
	var axis := base.direction_to(target)
	var outward := -(palm*inward).slide(axis)
	if axis.is_zero_approx() or outward.is_zero_approx():
		return
	var a := first.length()
	var b := second.length() + .017
	var span := clampf(base.distance_to(target), .036, a+b-.0005)
	var along := (span*span+a*a-b*b)/(2.*span)
	var joint := axis*along + outward.normalized()*sqrt(maxf(0.,a*a-along*along))
	var proximal := Basis(Quaternion(palm*first.normalized(), joint.normalized())) * palm
	var distal := Basis(Quaternion(proximal*second.normalized(), (axis*span-joint).normalized())) * proximal
	_pose("IndexR", base, proximal)
	_pose("PipIndexR", base + joint, distal)
	_curl("TipIndexR", Vector3(.665,0.,.7468).normalized(), -.14 - .18*pull)


func _curl(key: String, axis: Vector3, angle: float, spread := 0.) -> void:
	var index: int = _bones[key]
	var bind: Transform3D = _rest[key]
	var local_axis := bind.basis.transposed() * axis
	var rest := skeleton.get_bone_rest(index).basis.get_rotation_quaternion()
	# Abduct the left thumb and little finger in the plane of the palm.
	if spread != 0.:
		var normal := bind.basis.transposed() * Vector3(.7468,0.,.665)
		rest = rest * Quaternion(normal.normalized(), spread)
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
