extends RefCounted

# The skin is driven in skeleton space. Metal components follow one bone each.
# The cloth bridges at the elbows, knees and waist blend adjacent transforms.
const Config := preload("res://scripts/operator_config.gd")
const MODEL := preload("res://assets/art/models/canyon23/operator/operator.glb")
const Path := AsterPlayerTuning.Path

var model: Node3D
var skeleton: Skeleton3D
var _bones := {}
var _rest := {}
var _breath := 0.0
var _stride := Vector3.ZERO
var _airborne := 0.0
var _rank := -1
var _seal := false


static func preview(parent: Node3D, armor_rank: int, sealed: bool) -> Node3D:
	var figure := MODEL.instantiate() as Node3D
	figure.scale = Vector3.ONE * Config.BODY_SCALE
	parent.add_child(figure)
	preload("res://scripts/factory_marks.gd").helmet(figure.find_children("*", "Skeleton3D", true, false)[0])
	fit(figure, armor_rank, sealed)
	return figure


static func fit(figure: Node3D, rank: int, sealed: bool) -> void:
	for i in range(1, 6):
		figure.find_child("Rank%d" % i, true, false).visible = rank >= i
	figure.find_child("Seal", true, false).visible = sealed


func setup(player: CharacterBody3D) -> void:
	model = preview(player, 0, false)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = Config.BODY_LAYER
	for i in skeleton.get_bone_count():
		var key := String(skeleton.get_bone_name(i))
		_bones[key] = i
		_rest[key] = skeleton.get_bone_global_rest(i).orthonormalized()


func update(player: CharacterBody3D, delta: float, right: Vector3, left: Vector3) -> void:
	var armor: int = player.operator_tuning.upgrade_level(Path.ARMOR)
	var seal: bool = player.operator_tuning.upgrade_level(Path.STORM) != 0
	if _rank != armor or _seal != seal:
		_rank = armor
		_seal = seal
		fit(model, armor, seal)
	_breath = fmod(_breath + delta * 2.45, TAU)
	var local := player.global_basis.inverse() * AsterArt.horizontal(player.velocity)
	_stride = _stride.lerp(local.limit_length(1.), 1. - exp(-delta * 16.))
	_airborne = move_toward(_airborne, 0.0 if player.is_on_floor() or player.mounted else 1.0, delta * 8.)
	var gait: float = player._walk_phase * 3.25
	var walking: float = _stride.length() * (1. - _airborne)
	var crouch: float = clampf((player.STAND_EYE - player.eye.position.y) / (player.STAND_EYE - player.CROUCH_EYE), 0., 1.)
	var lean: float = -.22 * crouch - .13 * player._sprint_blend + .28 * clampf(player.eye.rotation.x, -.85, .85)
	if player.mounted:
		lean = clampf((right.y + left.y) * .5 - player.global_position.y - 1.28, -.39, -.06)
	var pelvis := Vector3(.026 * sin(gait) * walking,
		1. - .605 * crouch - .042 * walking * absf(cos(gait)) - .085 * _airborne, .148 * crouch)
	var twist := sin(gait) * .063 * walking
	_pose("Pelvis", pelvis, Basis(Vector3.UP, twist))
	var spine := pelvis + Vector3.UP * (.105 + .0045 * sin(_breath))
	var chest := Basis(Vector3.UP, -twist) * Basis(Vector3.RIGHT, lean)
	_pose("Spine", spine, chest)
	var neck := spine + chest * Vector3.UP * .493
	_pose("Head", neck, Basis(Vector3.RIGHT, clampf(player.eye.rotation.x - .035 * crouch, -.8, .83)))
	for sign_side: float in [-1., 1.]:
		var suffix := "R" if sign_side > 0 else "L"
		var wave := sign_side * cos(gait)
		var swing := maxf(0., sin(gait) * sign_side) * walking
		var knee_lift := .143 * swing + (.12 + sign_side * .053) * _airborne
		# Pivot the limbs at the authored hip/shoulder positions. Using the
		# rest offsets keeps the same proportions in motion and in preview.
		var ankle: Vector3 = _rest["Foot" + suffix].origin
		ankle += Vector3(sign_side * crouch * .08, knee_lift, -.14 * sign_side * crouch)
		ankle += _stride * wave * lerpf(.26, .109, crouch) * (1. - _airborne)
		var hip: Vector3 = pelvis + (_rest["Thigh" + suffix].origin - _rest.Pelvis.origin)
		_chain("Thigh" + suffix, "Shin" + suffix, "Foot" + suffix, hip, ankle,
			Vector3(.29 * sign_side, 0, -1), Basis(Vector3.RIGHT, -.23 * swing))
		var shoulder: Vector3 = spine + chest * (_rest["Upper" + suffix].origin - _rest.Spine.origin)
		var grip := right if sign_side > 0 else left
		var wrist: Vector3
		var palm: Basis
		if grip.is_finite():
			var handle := skeleton.to_local(grip)
			var under: bool = sign_side < 0 and not player.mounted and player.tool == 1
			var pointing := (handle - shoulder).normalized()
			var inward := Vector3.UP if under else Vector3.LEFT * sign_side
			var normal := inward.slide(pointing).normalized()
			var reference := Vector3(-.69 * sign_side, 0, .725).normalized()
			wrist = handle - pointing * .078 - normal * .024
			palm = Basis.looking_at(pointing, normal) * Basis.looking_at(Vector3.DOWN, reference).inverse()
		else:
			wrist = shoulder + chest * Vector3(.12 * sign_side, -.475, -.12 + .14 * wave * walking)
			palm = chest
		_chain("Upper" + suffix, "Lower" + suffix, "Hand" + suffix, shoulder, wrist,
			Vector3(sign_side * .69, -1, .56), palm)
		# Close the two rows of phalanges around a present grip. The four
		# digits retain their individual stagger and the thumb stays opposed.
		var axis := Vector3(.725 * sign_side, 0, .69).normalized()
		var bend := sign_side if grip.is_finite() else 0.
		_curl("Fingers" + suffix, axis, -.91 * bend)
		_curl("Tips" + suffix, axis, -.87 * bend)


func _curl(key: String, axis: Vector3, angle: float) -> void:
	var index: int = _bones[key]
	var parent := skeleton.get_bone_parent(index)
	var pose := skeleton.get_bone_global_pose(parent) * skeleton.get_bone_rest(index)
	var bind: Transform3D = _rest[key]
	pose.basis = pose.basis * bind.basis.inverse() * Basis(axis, angle) * bind.basis
	skeleton.set_bone_global_pose(_bones[key], pose)


func _pose(key: String, origin: Vector3, rot: Basis) -> void:
	var bind: Transform3D = _rest[key]
	skeleton.set_bone_global_pose(_bones[key], Transform3D(rot * bind.basis, origin))


func _chain(upper: String, lower: String, tip: String, base: Vector3, target: Vector3,
		pole: Vector3, tip_rotation: Basis) -> void:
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
	var joint := base + axis * along + across * sqrt(maxf(0., a * a - along * along))
	var end := base + axis * distance
	_pose(upper, base, Basis(Quaternion(first.normalized(), base.direction_to(joint))))
	_pose(lower, joint, Basis(Quaternion(second.normalized(), joint.direction_to(end))))
	_pose(tip, end, tip_rotation)
