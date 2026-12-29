extends SceneTree
# Bake the supplied local glTF channels, without importing the inspection scenes.
const BASE := ["Creature", "Fore-1", "Mid-1", "Hind-1", "Fore1", "Mid1", "Hind1", "Jaw-1", "Jaw1"]
const EXTRA := {
	"ground": ["Lower Tail", "Forked Sting", "Fork-1", "Fork1"],
	"tank": [],
	"super_tank": ["Hammer-1", "Hammer1"],
	"catapult": ["Tail", "Scoop"],
	"ram": ["Prow"],
	"shooter": ["Lower Tail", "Forked Sting", "Quills"],
}

# Bake in local rig units. The signed, nonuniform limb scales, the crusher's
# second hinge and the actual contact ridges come from the gameplay assembly.
# Only the finished tracks are loaded by a match.
const K = AsterBug.Kind
# Cycles in the original loop, fraction in stance, clearance, shift of weight.
const GAIT := {
	K.GROUND: Vector4(10, .55, .142, .023),
	K.SHOOTER: Vector4(10, .56, .123, .021),
	K.RAM: Vector4(10, .57, .109, .020),
	K.CATAPULT: Vector4(8, .57, .121, .025),
	K.TANK: Vector4(4, .65, .148, .048),
	K.SUPER_TANK: Vector4(2, .68, .132, .055),
}
# Fore/aft centre of each foot arc, relative to its own socket.
const CENTRES := {
	K.GROUND: Vector3(-.86, -.03, .76),
	K.SHOOTER: Vector3(-.32, .03, .44),
	K.RAM: Vector3(-.075, .035, .335),
	K.CATAPULT: Vector3(-.345, .065, .495),
	K.TANK: Vector3(-.54, .02, .76),
	K.SUPER_TANK: Vector3(-1.32, .02, .76),
}

# Braced depth of the middle and rear feet under a lunge. Heavy shells
# drop almost flat on the belly, lighter creatures buckle to one side.
const BRACE := {
	K.GROUND: Vector2(-.09, .95),
	K.SHOOTER: Vector2(.04, .62),
	K.RAM: Vector2(0., .39),
	K.CATAPULT: Vector2(.33, .64),
	K.TANK: Vector2(0., .94),
	K.SUPER_TANK: Vector2(0., 1.12),
}
const FALL := {
	K.GROUND: Vector2(.42, .058),
	K.SHOOTER: Vector2(-.41, .042),
	K.RAM: Vector2(.24, .047),
	K.CATAPULT: Vector2(-.19, -.038),
	K.TANK: Vector2(.19, .035),
	K.SUPER_TANK: Vector2(-.19, .058),
}

class Reference extends Node:
	var balance := AsterBalance.new()

var bug: AsterBug
var special: AsterSpecialBug
var torso: Node3D
var hinges: Array[Node3D]
var soles: Array[MeshInstance3D]
var hulls: Dictionary[MeshInstance3D, PackedVector3Array]
var size: float
var gait: Vector4

func _rig(game: Reference, family: String) -> void:
	var kind := AsterFaunaModels.FAMILIES.find(family)
	bug = AsterAssault.make_bug(kind)
	bug.setup(game, kind, Vector2.ZERO)
	torso = bug._look
	special = bug as AsterSpecialBug
	hinges.assign([torso] + bug._legs + bug._jaws)
	match bug.kind:
		K.GROUND: hinges.append_array([bug._tail, bug._sting] + bug._forks)
		K.SHOOTER: hinges.append_array([bug._tail, bug._sting, special._launcher])
		K.CATAPULT: hinges.append_array([bug._tail, bug._sting])
		K.SUPER_TANK: hinges.append_array(special._hammers)
		K.RAM: hinges.append(special._prow)
	size = torso.scale.x
	gait = GAIT[bug.kind]
	soles.clear()
	hulls.clear()
	for i in 6:
		var joint := bug._legs[i]
		if bug.kind == K.SUPER_TANK and i % 3 == 0:
			joint = special._hammers[int(i >= 3)]
		soles.append(joint.get_child(0))
	for piece in bug._parts:
		var mesh: MeshInstance3D = piece.visual
		if mesh.visible:
			hulls[mesh] = mesh.mesh.create_convex_shape(true, false).points

# Lowest point relative to the foot's pivot, or to the body for a fall.
# Dot in mesh space, so the support plane sees the outermost spike as well.
func _low(mesh: MeshInstance3D, pivot: Node3D, basis: Basis) -> Vector3:
	var xform := mesh.transform
	var joint := mesh.get_parent_node_3d()
	while joint != pivot:
		xform = joint.transform * xform
		joint = joint.get_parent_node_3d()
	var up := (basis * xform.basis).transposed().y
	var distance := INF
	var point := Vector3.ZERO
	for v in hulls[mesh]:
		var projection := up.dot(v)
		if projection < distance:
			distance = projection
			point = v
	return basis * (xform * point)

# Solve the final roll about the socket after the sweep, including changes
# of the supporting vertex on the wider blades and hammer faces.
func _plant(i: int, height: float, lift_only := false) -> void:
	var leg := bug._legs[i]
	var body := Basis(torso.quaternion)
	var side := -1. if i < 3 else 1.
	var dy := height - torso.position.y / size - (body * leg.position).y
	var axes := body * leg.basis
	for pass_index in 3:
		var foot := _low(soles[i], leg, axes)
		if absf(foot.y - dy) < .0001 or (lift_only and foot.y > dy):
			break
		var radius := Vector2(foot.x, foot.y).length()
		var angle := asin(clampf(dy / radius, -.995, .995)) - atan2(foot.y, side * foot.x)
		axes = axes.rotated(Vector3.BACK, clampf(angle, -.55, .55) * side)
	leg.basis = body.transposed() * axes

func _reach(i: int, depth: float, rise: float, weight := 1.) -> void:
	var leg := bug._legs[i]
	var side := -1. if i < 3 else 1.
	var tip := _low(soles[i], leg, Basis.IDENTITY)
	var shift := torso.position / size + torso.quaternion * leg.position - leg.position
	var y := rise - leg.position.y - shift.y
	var z := depth - shift.z
	var reach := sqrt(maxf(.001, tip.length_squared() - y * y))
	# A rigid leg sweeps on a sphere. Ease off towards the side limit
	# rather than inverting the knee on the last centimetres of reach.
	if absf(z) > reach * .78:
		z = signf(z) * reach * (.78 + .16 * tanh((absf(z) / reach - .78) / .16))
	var target := Vector3(side * sqrt(reach * reach - z * z), y, z)
	var goal := torso.quaternion.inverse() * Quaternion(tip.normalized(), target.normalized())
	leg.quaternion = leg.quaternion.slerp(goal, weight) if weight < 1. else goal
	_plant(i, rise)

func _run(t: float) -> void:
	# Two tripods, slightly spread contacts. The first pair touches down
	# at the established distance marker of the ripper's half-stride.
	var cycle := t * gait.x + .27
	var phase := cycle * TAU
	var breath := sin(t * TAU * 3.)
	var width := gait.w
	var heavy := bug.is_tank()
	var lean := -sin(phase - .52)
	var pause := cos(2. * phase - .77)
	var amount := .016 if heavy else .027
	torso.position = Vector3(width * lean, -.008 - amount * pause, -.009 * sin(phase * 2.)) * size
	torso.rotation = Vector3(-amount * sin(phase * 2. - .45), .025 * cos(phase), -.023 * lean)
	var stride := bug._speed * bug._pose_clip.length / (gait.x * size)
	for i in 6:
		var side := -1. if i < 3 else 1.
		var pair := i % 3
		var step := fposmod(cycle + .5 * (i % 2) - pair * .017, 1.)
		var swing := maxf(0., (step - gait.y) / (1. - gait.y))
		# The foot moves back at travel speed in stance. At take-off it
		# keeps that velocity, clears the ground, then reaches forward.
		var travel := stride * (step - .5 * gait.y - smoothstep(0., 1., swing))
		var arc := sin(PI * swing)
		var rise := gait.z * arc * arc * (1. + .18 * cos(PI * swing) + .064 * breath * side)
		if bug.kind == K.SUPER_TANK and pair == 0:
			special._hammers[int(i >= 3)].rotation = Vector3(.085 * arc * arc, -.13 * side, 0)
		_reach(i, CENTRES[bug.kind][pair] + travel, rise)
	for i in 2:
		var side := -1. if i == 0 else 1.
		bug._jaws[i].rotation = Vector3(.033 * sin(t * TAU * 7. + side * .29),
			side * (-.113 - .029 * breath - .015 * sin(phase - side * .38)), 0)
	match bug.kind:
		K.GROUND, K.SHOOTER, K.CATAPULT:
			var lever := .65 if bug.kind == K.CATAPULT else 1.
			bug._tail.rotation = Vector3(.04 + .073 * cos(phase - .6) * lever,
				.072 * sin(phase - 1.24) + .031 * breath, -.041 * lean)
			bug._sting.rotation = Vector3(-.065 + .087 * cos(phase - 1.48) * lever, .023 * sin(phase - 1.8), 0)
			if bug.kind == K.SHOOTER:
				special._launcher.rotation = Vector3(.024 * sin(phase * 2. - 1.46), 0, 0)
			if bug.kind == K.GROUND:
				for i in 2:
					bug._forks[i].rotation = Vector3(0, (.04 + .016 * sin(phase - 2.)) * (1. if i == 0 else -1.), 0)
		K.RAM:
			special._prow.rotation = Vector3(.02 + .031 * sin(phase * 2. - 1.17), 0, 0)

func _pulse(t: float, start: float, peak: float, end: float) -> float:
	return smoothstep(start, peak, t) * (1. - smoothstep(peak, end, t))

func _melee(t: float) -> void:
	# Keep the original .39 contact. Load the rear support first and let
	# the two attacking limbs recover at slightly different times.
	var load_up := _pulse(t, .18, .275, .38)
	var recoil := _pulse(t, .41, .455, .545)
	var recover := _pulse(t, .455, .545, .64)
	var weight := .65 if bug.is_tank() else 1.
	var brace := smoothstep(.18, .28, t) * (1. - smoothstep(.52, .64, t))
	torso.position += size * Vector3(.024 * load_up - .019 * recoil,
		-.033 * load_up + .016 * recoil - .007 * recover, .037 * recoil - .015 * recover) * weight
	torso.rotation += Vector3(.034 * recoil, .043 * load_up - .023 * recover, -.024 * load_up + .018 * recoil) * weight
	match bug.kind:
		K.GROUND, K.SHOOTER, K.CATAPULT:
			bug._tail.rotation.x += .085 * load_up - .082 * recoil
			bug._sting.rotation.x -= .087 * load_up - .09 * recover
		K.SUPER_TANK:
			for i in 2:
				special._hammers[i].rotation.x += .10 * load_up + .064 * recover
		K.RAM:
			special._prow.rotation.x += .078 * load_up + .054 * recoil
	for i in 6:
		var side := -1. if i < 3 else 1.
		if i % 3 == 0:
			bug._legs[i].rotation.x += .093 * side * load_up + (.09 - .07 * side) * recoil
			bug._jaws[int(i >= 3)].rotation.y -= side * (.087 * load_up + .054 * recover)
			_plant(i, .0, true)
		else:
			_reach(i, BRACE[bug.kind][i % 3 - 1], 0., brace)

func _fall(t: float) -> void:
	# Let the near side buckle under the shell. Compute ground clearance
	# from the moving carapace, jaws and appendages before folding the legs.
	var age := clampf((t - .20) / AsterBug.FALL_TIME, 0., 1.)
	var fall: Vector2 = FALL[bug.kind]
	var side := signf(fall.x)
	var heavy := bug.is_tank()
	var impact := .76 if heavy else .65
	var drop := minf(1., age / impact)
	drop *= drop
	var roll := smoothstep(.045, impact + .11, age)
	var settle := _pulse(age, impact, impact + .09, 1.)
	torso.rotation = Vector3(fall.y * roll - .012 * settle, .067 * side * roll, fall.x * (roll - .07 * settle))
	for i in 2:
		bug._jaws[i].rotation.y += (1. if i == 0 else -1.) * (.17 * roll - .06 * settle)
	if bug.kind in [K.GROUND, K.SHOOTER, K.CATAPULT]:
		bug._tail.rotation.x -= .25 * smoothstep(.17, .94, age)
		bug._sting.rotation.x += .22 * smoothstep(.32, 1., age)
	elif bug.kind == K.RAM:
		special._prow.rotation.x += .026 * drop
	var bottom := INF
	for mesh in hulls:
		if mesh not in soles:
			bottom = minf(bottom, _low(mesh, torso, Basis(torso.quaternion)).y)
	torso.position = size * Vector3(-side * .19 * roll, .01 * (1. - drop) - bottom * drop + .023 * settle, -.14 * roll)
	for i in 6:
		var sign_x := -1. if i < 3 else 1.
		var pair := i % 3
		var curl := smoothstep(.13 + .07 * pair, .75 + .09 * pair, age)
		var outside := sign_x == side
		var leg := bug._legs[i]
		var sweep := lerpf(leg.rotation.y, sign_x * (pair - 1.) * .16, curl)
		var fold := (.52 if outside else .16) * curl + .08 * settle
		leg.quaternion = torso.quaternion.inverse() * Quaternion.from_euler(Vector3(leg.rotation.x, sweep, sign_x * fold))
		_plant(i, .0, outside)

func _animate(clip: Animation, action: String) -> void:
	bug._pose_clip = clip
	assert(clip.get_track_count() == hinges.size() + 1)
	for key in clip.track_get_key_count(0):
		var seconds := clip.track_get_key_time(0, key)
		bug._pose_time = seconds
		bug._apply_support()
		bug._write_support()
		match action:
			"run_planted_loop": _run(0. if is_equal_approx(seconds, clip.length) else seconds / clip.length)
			"melee_planted": _melee(seconds)
			"death_planted": _fall(seconds)
		clip.track_set_key_value(0, key, torso.position)
		for j in hinges.size():
			clip.track_set_key_value(j + 1, key, hinges[j].quaternion)

# Inspect interpolated poses as well as authored keys. Reject a broken
# support library before it can replace the one used by both render paths.
func _check(clip: Animation, action: String) -> bool:
	var start := 0.
	var end := clip.length
	var required := 3
	match action:
		"run_planted_loop":
			for i in clip.get_track_count():
				var last := clip.track_get_key_count(i) - 1
				if not is_equal_approx(clip.track_get_key_time(i, last), end):
					return false
				if i == 0:
					if not clip.position_track_interpolate(i, 0.).is_equal_approx(clip.position_track_interpolate(i, end)):
						return false
				elif clip.rotation_track_interpolate(i, 0.).angle_to(clip.rotation_track_interpolate(i, end)) > .002:
					return false
		"melee_planted":
			start = .39 - AsterBug.WINDUP_TIME
			end = .39 + AsterBug.STRIKE_TIME
			required = 4
		"death_planted":
			start = .20
			end = start + AsterBug.FALL_TIME
			required = 1
	var lowest := INF
	var fewest := 6
	const SAMPLES := preload("res://scripts/swarm_march_view.gd").SAMPLES
	for frame in SAMPLES + 1:
		bug._pose_time = lerpf(start, end, float(frame) / SAMPLES)
		bug._apply_support()
		bug._write_support()
		var contacts := 0
		for mesh in hulls:
			var height := torso.position.y + size * _low(mesh, torso, Basis(torso.quaternion)).y
			if not is_finite(height):
				return false
			lowest = minf(lowest, height)
			if mesh in soles and height <= .015:
				contacts += 1
		fewest = mini(fewest, contacts)
	print("%s %s contacts >= %s, lowest %.4f m" % [AsterFaunaModels.FAMILIES[bug.kind], action, fewest, lowest])
	return fewest >= required and lowest > -.01

func _initialize() -> void:
	var dir: String = get_script().resource_path.get_base_dir()
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("Support.json")))
	var data := FileAccess.get_file_as_bytes(dir.path_join("Support.bin"))
	var library := AnimationLibrary.new()
	var game := Reference.new()
	for entry in manifest.records:
		if bug == null or AsterFaunaModels.FAMILIES[bug.kind] != entry.model:
			if bug != null:
				bug.free()
			_rig(game, entry.model)
		var clip := Animation.new()
		var joints: Array = BASE + EXTRA[entry.model]
		clip.length = entry.tracks[0].duration
		for i in joints.size() + 1:
			var translation := i == 0
			var joint: String = joints[maxi(0, i - 1)]
			var index := clip.add_track(Animation.TYPE_POSITION_3D if translation else Animation.TYPE_ROTATION_3D)
			clip.track_set_path(index, NodePath(joint))
			for track in entry.tracks:
				if track.node != joint or (track.path == "translation") != translation:
					continue
				for key in int(track.keys):
					var off := int(track.offset) + key * int(track.floatsPerKey) * 4
					var t := data.decode_float(off)
					var v := Vector3(data.decode_float(off+4), data.decode_float(off+8), data.decode_float(off+12))
					if translation:
						clip.position_track_insert_key(index, t, v)
					else:
						clip.rotation_track_insert_key(index, t, Quaternion(v.x, v.y, v.z, data.decode_float(off+16)).normalized())
			assert(clip.track_get_key_count(index) > 0)
		_animate(clip, entry.action)
		if not _check(clip, entry.action):
			push_error("Invalid support in %s %s" % [entry.model, entry.action])
			bug.free()
			game.free()
			quit(1)
			return
		library.add_animation(entry.model + "_" + entry.action, clip)
	bug.free()
	game.free()
	assert(library.get_animation_list().size() == 18)
	quit(ResourceSaver.save(library, "res://assets/art/models/fauna/support.res", ResourceSaver.FLAG_COMPRESS))
