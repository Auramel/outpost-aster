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
	figure.find_child("WristSeal", true, false).visible = sealed
	figure.find_child("Thermal", true, false).visible = thermal


func setup(player: CharacterBody3D) -> void:
	model = preview(player, 0, false)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.name == &"Lowerbody" or String(mesh.name).begins_with("Medical"):
			mesh.layers = LEGS_LAYER
		elif mesh.name in [&"LeftSleeve", &"LeftGuard"]:
			mesh.layers = SLEEVE_LAYER
		else:
			mesh.layers = Config.BODY_LAYER
	for i in skeleton.get_bone_count():
		var key := String(skeleton.get_bone_name(i))
		_bones[key] = i
		_rest[key] = skeleton.get_bone_global_rest(i).orthonormalized()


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
	var local := player.global_basis.inverse() * AsterArt.horizontal(player.velocity)
	_stride = _stride.lerp(local.limit_length(1.), 1. - exp(-delta * 16.))
	var yaw := player.global_rotation.y
	var turn := angle_difference(_yaw, yaw) if is_finite(_yaw) else 0.
	_yaw = yaw
	_turn = clampf((_turn + turn) * exp(-delta * 7.5), -.45, .45)
	var airborne: bool = not player.is_on_floor() and not player.mounted
	_airborne = move_toward(_airborne, 1. if airborne else 0., delta * 8.)
	_impact = move_toward(_impact, 0., delta * 3.8)
	if airborne:
		_descent = maxf(_descent, -player.velocity.y)
	else:
		_impact = maxf(_impact, smoothstep(2.2, 10., _descent))
		_descent = 0.
		_step = fmod(_step + absf(turn) * 4.2 + local.length() * delta * lerpf(4.5, 3.3, player._sprint_blend), TAU)


func update(player: CharacterBody3D, delta: float, right: Vector3, left: Vector3) -> void:
	_advance(player, delta)
	var prone := smoothstep(0., 1., prone_amount)
	var sprint: float = player._sprint_blend
	var walking := _stride.length() * (1. - _airborne)
	var turning := minf(1., absf(_turn)*4.) * (1. - _airborne)
	var crouch: float = clampf((player.STAND_EYE - player.eye.position.y) / (player.STAND_EYE - player.CROUCH_EYE), 0., 1.)
	var lean: float = -.22 * crouch - .13 * sprint + .28 * clampf(player.eye.rotation.x, -.85, .85)
	if player.mounted:
		lean = clampf((right.y + left.y) * .5 - player.global_position.y - 1.28, -.39, -.06)
	var sway := sin(_step) * maxf(walking, turning)
	var bob := absf(cos(_step)) * walking
	var land := sin(PI * _impact * .85)
	var pelvis := Vector3(.026 * sway, .982 - .59 * crouch - (.042 + .026*sprint) * bob
		- .085 * _airborne - .109 * land, .148 * crouch + .039 * land)
	# The camera is directly above the capsule axis. When looking down in
	# the helmet, hinge at the hips and shift the belt behind the sight line.
	# Keep both boot targets planted. Ease off at full stride for leg reach.
	var down := 0.
	if player.eye.current and not player.mounted and not player.view.remote:
		down = smoothstep(.49, 1.31, -player.eye.rotation.x)
		pelvis.z += down * lerpf(.38 - .11 * bob, .26, crouch)
		pelvis.y -= .076 * down * down * (1. - crouch)
		lean -= .47 * down
	pelvis = pelvis.lerp(Vector3(.047 * sway, .216 + .012*bob, .57 + .046*bob), prone)
	var twist := sway * lerpf(.067, .17, prone) - _turn
	var hip_basis := Basis(Vector3.UP, twist) * Basis(Vector3.RIGHT, lerpf(.24 * down, -1.49, prone))
	_pose("Pelvis", pelvis, hip_basis)
	var spine := pelvis + hip_basis * Vector3.UP * (.105 + .0045 * sin(_breath))
	var chest := Basis(Vector3.UP, -.076*sway - .2*_turn) * Basis(Vector3.RIGHT, lerpf(lean - .1*land, -1.34, prone))
	_pose("Spine", spine, chest)
	var neck := spine + chest * Vector3.UP * .493
	_pose("Head", neck, Basis(Vector3.RIGHT, clampf(player.eye.rotation.x - .035 * crouch, -.8, .83)))
	for sign_side: float in [-1., 1.]:
		var suffix := "R" if sign_side > 0 else "L"
		var wave := sign_side * cos(_step)
		var swing := maxf(0., -sin(_step)*sign_side) * maxf(walking, turning)
		var hip: Vector3 = pelvis + hip_basis * (_rest["Thigh" + suffix].origin - _rest.Pelvis.origin)
		var ankle: Vector3 = _rest["Foot" + suffix].origin
		ankle += Vector3(sign_side*crouch*.08, 0., -.14*sign_side*crouch + sign_side*_turn*.21)
		ankle += _stride * wave * lerpf(.232 + sprint*.075, .109, crouch) * (1. - _airborne)
		var support := _support(player, ankle, int(sign_side > 0.), delta)
		var lift := (.126 + sprint*.093) * swing
		var falling := smoothstep(0., 7., _descent)
		lift += (.15 + sign_side*.063 - .09*falling) * _airborne
		if sign_side > 0 and jam_severity == 3 and not player.mounted and not player.crouching and prone < .1:
			var brace := smoothstep(.34, .52, jam_progress) * (1. - smoothstep(.65, .82, jam_progress))
			lift += .39*brace
			ankle.z -= .32*brace
		ankle.y += support.w + lift
		ankle.z += (.045 - sign_side*.16) * _airborne
		var crawl := Vector3(sign_side*(.29 + .057*swing), .131 + .067*swing, pelvis.z + .8 - .185*swing)
		ankle = ankle.lerp(crawl, prone)
		var up := Vector3(support.x, support.y, support.z).normalized()
		var foot := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.RIGHT, -.32*swing - .19*_airborne)
		foot = foot.slerp(Basis(Vector3.RIGHT, -1.46), prone)
		var pole := Vector3(.29*sign_side, 0, -1).lerp(Vector3(sign_side, -.12, -.23), prone)
		_chain("Thigh" + suffix, "Shin" + suffix, "Foot" + suffix, hip, ankle, pole, foot)
		var shoulder: Vector3 = spine + chest * (_rest["Upper" + suffix].origin - _rest.Spine.origin)
		_arm(player, suffix, sign_side, shoulder, chest, right if sign_side > 0 else left, wave*walking)


# A sole is supported by its toe or heel at a stair lip. On ramps use the
# actual plane rather than tilting a boot across two unrelated stair treads.
func _support(player: CharacterBody3D, at: Vector3, index: int, delta: float) -> Vector4:
	var current: Vector4 = _ground[index]
	if delta <= 0.:
		return current
	var target := Vector4(0, 1, 0, 0)
	if player.is_on_floor() and prone_amount < 1.:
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
		var normal := (Vector3.UP if under else Vector3.LEFT * sign_side).slide(pointing).normalized()
		if normal.is_zero_approx():
			normal = Vector3.FORWARD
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
		var point := eye.project_position(eye.get_viewport().get_visible_rect().size*uv, .182)
		var aim := skeleton.global_basis.orthonormalized().inverse() * eye.global_basis
		var fingers := Vector3(.25 + .48*t, 1., 0.).normalized()
		var flat := aim * Basis.looking_at(fingers, Vector3.BACK) * Basis.looking_at(Vector3.DOWN, inward).inverse()
		wrist = wrist.lerp(skeleton.to_local(point) - aim*fingers*.105, contact)
		palm = palm.slerp(flat, contact)
		curl = lerpf(curl, -.22, contact)
	# Allow the shoulder to roll forward as the support hand reaches
	# along a long barrel. The IK solver still limits both bone lengths.
	var reach := clampf(shoulder.distance_to(wrist) - .53, 0., .095)
	shoulder += shoulder.direction_to(wrist) * reach
	_chain("Upper" + suffix, "Lower" + suffix, "Hand" + suffix, shoulder, wrist,
		Vector3(sign_side * .69, -1, .56), palm)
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
