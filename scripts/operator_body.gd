extends RefCounted

# Aster-Sand is posed in skeleton space. Metal follows a single bone, cloth
# and glove seams blend over adjacent joints in the exported skin.
const Config := preload("res://scripts/operator_config.gd")
const MODEL := preload("res://assets/art/models/canyon23/operator/operator.glb")
const Stroke := preload("res://scripts/visor_stroke.gd")
const Kind := preload("res://scripts/weapon_tuning.gd").Kind
const LEGS_LAYER := 1 << 14
const SLEEVE_LAYER := 1 << 13
# KZ-05 wrist-to-elbow directions measured at rest, in the slot frame.
const SUPPORT_LOW := [Vector3(-.412,-.638,.651),Vector3(-.455,-.757,.468),Vector3(-.5,-.84,.213),
	Vector3(-.689,-.601,.404),Vector3(-.517,-.722,.46)]
const SUPPORT_HIGH := [Vector3(-.455,-.793,.404),Vector3(-.431,-.711,.556),Vector3(-.485,-.781,-.394),
	Vector3(-.652,-.694,.305),Vector3(-.609,-.681,.407)]
const SUPPORT_PIP := [
	Vector4(26.,57.,44.,29.), Vector4(77.,75.,57.,33.), Vector4(58.,67.,80.,81.),
	Vector4(64.,67.,59.,46.), Vector4(42.,64.,52.,58.)
]
const FIRING_PIP := [
	Vector4(31.,97.,84.,55.), Vector4(63.,89.,84.,95.), Vector4(43.,101.,99.,91.),
	Vector4(34.,82.,69.,51.), Vector4(36.,72.,76.,65.)
]
const DIGITS := ["Index", "Middle", "Ring", "Little"]
# Shared A-02 glove fit, in left/right order. The trigger has its own IK.
const RIFLE_FLEX := [Vector4(.694,.84,.868,.965), Vector4(.14,1.056,.999,.791)]
const RIFLE_KNUCKLE := [Vector4(-.094,.168,.234,.092), Vector4(0.,-.192,.028,.072)]
const RIFLE_MIDDLE := [Vector4(.039,-.046,-.067,-.016), Vector4(0.,.015,-.085,-.105)]
const RIFLE_THUMB := [Vector3(.6,.2,-.2), Vector3(-.817,1.427,-.215)]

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
var _carrier := Transform3D.IDENTITY
var _support_load := 0.
var _last_collar := Vector3.INF
var _rifle_grip := false
var _knife_grip := false
var _external_pose := false
var _extra_roll := [0.,0.]
var _pose_delta := 0.
var _previous_hand: Array[Transform3D] = [Transform3D.IDENTITY,Transform3D.IDENTITY]
var _previous_socket := [Vector3.ZERO,Vector3.ZERO]
var _previous_elbow := [Vector3.ZERO,Vector3.ZERO]
var _exchanging := false
var _lifting_box := false
var _roll: Array[float] = [INF, INF]
# Hinge twist around each limb, L/R arms then L/R legs.
var _hinge_twist: Array[float] = [INF, INF, INF, INF]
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
	var toe_axis := Vector3.RIGHT
	var toe_pitch := 0.
	var stop := Transform3D.IDENTITY
	var curl := 0.

var _feet: Array[Foot] = [Foot.new(), Foot.new()]
var _gather := 2.
var _loaded := 0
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
var _lamp_lens: StandardMaterial3D
# One reversible phase. A reversal keeps the exact pose and foot contacts.
# The shared middle key is a loaded crouch, between standing and prone.
const SIT := .40
const RISE := .50
const DROP_TO_KNEE := .30
const LOWER_TO_DECK := .54
const PUSH_TO_KNEE := .60
var _stance := 0.
var _bracing := 0.
const CRAWL_CYCLE := .99


func advance_stance(player: CharacterBody3D, delta: float) -> void:
	var goal := 2. if player.prone else (1. if player.crouching else 0.)
	var rising := _stance > goal
	var floor_stage := _stance > 1. or (_stance == 1. and goal == 2.)
	var seconds := RISE if rising else (DROP_TO_KNEE if player.prone else SIT)
	if floor_stage:
		seconds = PUSH_TO_KNEE if rising else LOWER_TO_DECK
	# Carry fractional ticks through the knee key, including a direct Z rise.
	var phase := move_toward(_stance, goal, delta / seconds)
	if (phase - 1.)*(_stance - 1.) < 0.:
		var rest := (phase - 1.) * seconds
		phase = 1. + rest / (RISE if rising else LOWER_TO_DECK)
	_stance = phase
	# Leave extra time for the hand-off from palm to elbow at the floor.
	# This remap is reversible. The collision state still uses the input.
	var low_phase := maxf(0.,phase-1.)
	prone_amount = low_phase + .14*low_phase*(1.-low_phase)
	var crouch := smoothstep(0., 1., phase)
	var low := smoothstep(.08, .95, prone_amount)
	player.eye.position.y = lerpf(lerpf(player.STAND_EYE, player.CROUCH_EYE, crouch), player.PRONE_EYE, low)
	# With no rest under the carbine, lower the cheek to the stock and
	# leave the supporting elbow on the ground. Keep the sight line intact.
	if low > 0. and player.tool == 1 and player.weapons.primary == Kind.RIFLE and not player.mounted:
		player.eye.position.y -= .085*low*smoothstep(0.,1.,player.aim_amount)
	# If the off hand is already busy, leave it with its interaction.
	var clear: bool = player.tool == 1 and player.reload_left <= 0. and not player.mounted and not player.view.remote
	clear = clear and player.gesture_progress == 0. and wipe_progress == 0. and jam_progress == 0.
	_bracing = move_toward(_bracing, 1. if clear else 0., delta*7.5)


func brace() -> float:
	return smoothstep(.02,.491,prone_amount) * (1.-smoothstep(.567,.977,prone_amount)) * _bracing


# Apply a bend in model space at the bind joint. The illustration uses
# the actual skin, without feeding its display pose into the live solver.
static func _relax(rig: Skeleton3D, key: String, axis: Vector3, angle: float) -> void:
	var i := rig.find_bone(key)
	var local := rig.get_bone_global_rest(i).basis.orthonormalized().transposed() * axis
	var bind := rig.get_bone_rest(i).basis.get_rotation_quaternion()
	rig.set_bone_pose_rotation(i, bind * Quaternion(local, angle))


static func _desert(figure: Node3D) -> void:
	var dyes := {
		"OA_sandcloth": Color("#d3b590"), "web": Color("#c7ab8a"), "OA_thread": Color("#e6cca7"),
		"OA_edge": Color("#bfaa92"), "OA_hook": Color("#c7ab8a"), "OA_polymer": Color("#e8d0b1"),
		"sand": Color("#d7c6ad"), "sand_dark": Color("#cdb89d")
	}
	var materials := {}
	for mesh: MeshInstance3D in figure.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			var base := mesh.mesh.surface_get_material(i) as StandardMaterial3D
			if not base:
				continue
			var key := base.resource_name
			if not materials.has(base):
				if key in ["fatigue", "OA_shell_camo"]:
					var print_material := ShaderMaterial.new()
					print_material.shader = preload("res://scripts/desert.gdshader")
					print_material.set_shader_parameter("print_map",base.albedo_texture)
					print_material.set_shader_parameter("weave",base.normal_texture)
					print_material.set_shader_parameter("orm",base.roughness_texture)
					print_material.set_shader_parameter("relief",base.normal_scale)
					print_material.set_shader_parameter("cloth",base.ao_enabled)
					materials[base] = print_material
				elif dyes.has(key):
					var dyed := base.duplicate() as StandardMaterial3D
					dyed.albedo_color *= dyes[key]
					materials[base] = dyed
				else:
					continue
			mesh.set_surface_override_material(i,materials[base])
	# The dummy renderer queries surface overrides while retiring each
	# skinned mesh. Keep its finishes alive until all children are gone.
	figure.set_meta(&"_desert_materials", materials.values())


static func preview(parent: Node3D, display := true) -> Node3D:
	var figure := MODEL.instantiate() as Node3D
	figure.scale = Vector3.ONE * Config.BODY_SCALE
	_desert(figure)
	parent.add_child(figure)
	var rig: Skeleton3D = figure.find_children("*", "Skeleton3D", true, false)[0]
	preload("res://scripts/factory_marks.gd").helmet(rig)
	if not display:
		return figure
	_relax(rig, "Thorax", Vector3.RIGHT, -.042)
	_relax(rig, "Neck", Vector3.RIGHT, .032)
	_relax(rig, "Atlas", Vector3.UP, -.058)
	# Relax the display hands from the index towards the little finger.
	# In play the full-body solver poses these same joints every tick.
	for suffix in ["R", "L"]:
		var side := 1. if suffix == "R" else -1.
		_relax(rig, "Clavicle"+suffix, Vector3.BACK, -.038*side)
		_relax(rig, "Upper"+suffix, Vector3.BACK, -.040*side)
		_relax(rig, "Scapula"+suffix, Vector3.BACK, -.025*side)
		var hinge := Vector3(.68, 0., -.733*side).normalized()
		var flex := .29 + .025*side
		_relax(rig, "Lower"+suffix, hinge, flex)
		_relax(rig, "Elbow"+suffix, hinge, .5*flex)
		_relax(rig, "Hand"+suffix, Vector3.BACK, .24*side)
		var axis := Vector3(.665*side, 0, .7468).normalized()
		for i in DIGITS.size():
			for part in ["", "Pip", "Tip"]:
				var angle := (.33+.067*i) * (1.25 if part == "Pip" else .70)
				_relax(rig, part + DIGITS[i] + suffix, axis, -side*angle)
	return figure


func setup(player: CharacterBody3D) -> void:
	model = preview(player, false)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.name == &"Helmet":
			# One instance-local lens. The thermal module and the preview use
			# the same material resource, and must stay dark when L is pressed.
			for surface in mesh.mesh.get_surface_count():
				var glass := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
				if glass and glass.resource_name == "visor":
					_lamp_lens = glass.duplicate() as StandardMaterial3D
					_lamp_lens.emission = player.flashlight.light_color
					_lamp_lens.emission_energy_multiplier = 3.2
					mesh.set_surface_override_material(surface, _lamp_lens)
					break
		if mesh.name in [&"Lowerbody", &"Cuirass"]:
			mesh.layers = LEGS_LAYER
		elif mesh.name in [&"Arms", &"LeftSleeve"]:
			mesh.layers = SLEEVE_LAYER
		else:
			mesh.layers = Config.BODY_LAYER
	for i in skeleton.get_bone_count():
		var key := String(skeleton.get_bone_name(i))
		_bones[key] = i
		_rest[key] = skeleton.get_bone_global_rest(i).orthonormalized()
	_leg_length = _rest.ThighL.origin.distance_to(_rest.ShinL.origin) + _rest.ShinL.origin.distance_to(_rest.FootL.origin) - .002


# The clavicles are solved anew on each update. Project their complete
# subtrees together for the eye camera, leaving the feet and chest alone.
func project_sleeves(eye: Vector3, depth: float) -> void:
	var pivot := skeleton.to_local(eye)
	var project := Transform3D(Basis.from_scale(Vector3.ONE*depth),pivot*(1.-depth))
	for bone: int in [_bones.ClavicleL,_bones.ClavicleR]:
		skeleton.set_bone_global_pose(bone,project*skeleton.get_bone_global_pose(bone))


func reset() -> void:
	_stance = 0.
	_bracing = 0.
	_roll.fill(INF)
	_last_collar = Vector3.INF
	_extra_roll.fill(0.)
	_previous_elbow.fill(Vector3.ZERO)
	_hinge_twist.fill(INF)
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
	_gather = 2.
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
	if _lamp_lens and _lamp_lens.emission_enabled != player.flashlight.visible:
		_lamp_lens.emission_enabled = player.flashlight.visible
	if delta <= 0.:
		return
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
	_turn = clampf(lerpf(_turn, turn/(delta*7.5), 1. - exp(-delta*7.5)), -.45, .45)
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
	var velocity := AsterArt.horizontal(player.get_real_velocity() - player.get_platform_velocity()) if not airborne and not player.mounted else Vector3.ZERO
	# Keep following actual braking distance after the movement key is released.
	moving = moving or velocity.length_squared() > .04
	var local := player.global_basis.inverse() * velocity
	# At the end of braking let the free foot settle first. The loaded
	# sole stays at its last deck contact until the weight has crossed.
	if airborne or moving or absf(turn) > .001 or _stance > .01:
		_gather = 2.
	elif _gather < 2.:
		_gather = minf(2., _gather + delta/.142)
	elif _travel.length() > .35:
		_gather = 0.
		_loaded = 0 if _feet[0].ankle.y < _feet[1].ankle.y else 1
		for i in 2:
			var foot := _feet[i]
			foot.stop = Transform3D(foot.rotation, foot.ankle - Vector3.UP*_ground[i].w)
			foot.curl = foot.toe_pitch
	var response := 1. - exp(-delta * 15.)
	_brake = _brake.lerp((local - _travel).limit_length(3.) / 3., response)
	_travel = _travel.lerp(local, response)
	var stride := local.limit_length(1.) if player.prone else (local/2.75).limit_length(1.)
	_stride = _stride.lerp(stride, response)
	_sprint = move_toward(_sprint, 1. if gait == &"sprint" else 0., 6. * delta)
	_pace = move_toward(_pace, maxf(_stride.length(), minf(1., absf(_turn)*4.)), 10.*delta)
	# Integrate the relative velocity in seconds. On a 120 Hz display every
	# other render frame can see zero displacement between two 60 Hz ticks.
	# Clamp the cadence only once, after combining turns with translation.
	var speed := velocity.length() if moving else 0.
	_cycle = lerpf(1.76, 3.15, smoothstep(2.,6.3,speed)) + .99*smoothstep(6.3,9.7,speed)
	if player.crouching:
		_cycle = 1.56
	elif player.prone:
		_cycle = CRAWL_CYCLE
	if not airborne and _pace > .001:
		var cadence := maxf(speed, absf(_turn)*7.5*.63) / _cycle
		_step = fmod(_step + TAU * delta * clampf(cadence, 1.18, 2.4), TAU)
	var recoil: float = player._recoil
	_kick = clampf(_kick + maxf(recoil - _last_recoil, 0.) * 13., 0., 1.)
	_last_recoil = recoil
	_slide = lerpf(_slide, _kick, 1. - exp(-delta*24.))
	_kick *= exp(-delta*16.)


func _land() -> float:
	return _load * smoothstep(0., .52, _impact) * (1. - smoothstep(.58, 1., _impact))


func _boot(player: CharacterBody3D, index: int, delta: float, crouch: float, prone: float, stepping: float, running: float, trail_shift: Vector3) -> void:
	var state := _feet[index]
	var side := -1. if index == 0 else 1.
	var rest: Vector3 = _rest.FootL.origin if index == 0 else _rest.FootR.origin
	var plant := smoothstep(.09,.8,crouch) if index == 0 else smoothstep(.66,1.,crouch)
	var neutral := rest + Vector3(side*(.016 + plant*.046), 0., lerpf(-.037 + side*.016, -.107*side, plant))
	var step_up := sin(plant * PI) * (1.-_pace) * (.055 if index == 0 else .024)
	# Cross-steps pass on opposite sides in depth, including a reversal.
	neutral.z -= side * .107 * absf(_stride.x) * (1. - crouch)
	var drive := _pace * (1. - _airborne) * (1. - prone)
	neutral.x -= side * .06 * absf(_stride.z) * drive * (1. - crouch)
	neutral.z += .035 * drive * (1. - crouch)
	var phase := fposmod(_step / TAU + index * .5, 1.)
	# Crouching or pivoting keeps a double-support window. At a run the
	# loaded leg bears weight for ~120 ms, dropping to ~84 ms in a sprint.
	neutral.z -= .016*side*running
	neutral.x -= .04*side*running
	var track := lerpf(.53, .765+.045*_sprint, running)
	# At speed a sidestep is a short bound. Spend only the lateral
	# reach of one leg in stance, then gather it while the other lands.
	var lateral := smoothstep(.28, .90, absf(_stride.x)) * (1.-stepping) * (1.-prone)
	track = lerpf(track, .342, lateral)
	var contact := lerpf(track/_cycle, .56, stepping)
	if player.prone:
		contact = .43
	var flight := clampf((phase - contact)/(1. - contact), 0., 1.)
	var swing := smoothstep(0., 1., flight)
	var swing_lift := sin(PI*flight) * drive * (1. + .40*running*cos(PI*flight))
	swing_lift *= lerpf(1., .4 + .6*smoothstep(0.,.28,flight), running)
	swing_lift *= 1. - smoothstep(lerpf(.875,.968,lateral),lerpf(.986,1.,lateral),flight)
	# Delay heel rise when walking. In a sprint the heel leads recovery,
	# then the knee drives forward and the heel drops before landing.
	var push := smoothstep(lerpf(.37,.84,stepping)*contact, 1.27*contact, phase)
	push *= 1. - smoothstep(.17,.70,flight)
	var heel := smoothstep(.65,.86,flight) * (1.-smoothstep(.86,1.,flight))
	var pitch := lerpf(.28, 1.04+.21*_sprint, running) * (1. - .48*absf(_stride.x))
	var roll := drive * (.078*heel - pitch*push)
	var grounded := player.is_on_floor() and prone < .02 and _pace > .001
	var yaw := player.global_rotation.y
	var target := neutral
	var swivel := 0.
	if grounded:
		if delta > 0. and state.anchor.is_finite():
			state.anchor += _drift
		var cycle := _cycle/Config.BODY_SCALE
		var span := cycle * contact
		var lead := lerpf(span*.47, .245 - .011*_sprint, running)
		# The leading boot lands wide. The trailing one starts under
		# the hip and pushes out to the same width, with no crossover.
		var reached := neutral + _stride * lerpf(lead, span*.5, lateral)
		reached.x += .048*side*lateral
		if not state.anchor.is_finite():
			state.anchor = skeleton.to_global(neutral)
			state.heading = yaw
		elif phase < contact and state.swinging:
			# Retain the fraction of travel since the heel actually landed.
			state.anchor = skeleton.to_global(reached - _stride * (phase*cycle))
			state.heading = yaw
		var planted := skeleton.to_local(state.anchor)
		planted.y = neutral.y
		target = planted
		if phase >= contact:
			# Start at the actual contact, even after braking or turning.
			# The correction is released smoothly during early recovery.
			var drift := planted - reached + _stride*(phase*cycle)
			var glide := cycle - span
			var recover := .72*(1.-flight)*exp((flight-1.)*31.) - .65*flight*exp(-flight*28.)
			# Match the deck velocity at each end of a lateral swing.
			var lead_in := 1. - flight
			var gather := lead_in*(1.-smoothstep(0.,.045,lead_in)) - flight*(1.-smoothstep(0.,.045,flight))
			recover = lerpf(recover, gather, lateral)
			target = reached + _stride*(glide*recover - span*(1.-swing))
			target += drift*(1.-smoothstep(0., .52, flight))
		var offset := target - neutral
		var reach := lerpf(.325 - .088*absf(_stride.x) - .162*stepping*(1.-crouch), .532 - .099*maxf(0.,_brake.z), running)
		if offset.length() > reach:
			target = neutral + offset.normalized() * (reach + .118*tanh((offset.length()-reach)/.118))
		target = neutral.lerp(target, smoothstep(0., .54, _pace))
		# A lateral pass gathers the trailing foot. Keep space between
		# the two shins while the body turns or decelerates.
		var inside := side*target.x
		# While the loaded leg reaches out, bring the free one under
		# the pelvis. Opposite phases share one span even on a stop.
		var load := cos(TAU*(phase - .5*contact))
		var narrow := lerpf(.155, .115 - .063*load, lateral)
		var wide := lerpf(.267, .343 + .108*load, lateral)
		if inside < narrow:
			var room := lerpf(.071, .025, lateral)
			target.x = side*(narrow - room*tanh((narrow-inside)/room))
		elif inside > wide:
			var room := lerpf(.084, .021, lateral)
			target.x = side*(wide + room*tanh((inside-wide)/room))
		swivel = clampf(angle_difference(yaw, state.heading), -.55, .55) * (1. - swing)
		state.swinging = phase >= contact
	else:
		state.anchor = Vector3.INF
		state.swinging = false
	# In bind space the pattern already turns out by 11 degrees. Roll
	# around its own transverse axis, not the character's lateral axis.
	var heading := Basis(Vector3.UP, swivel - side*(.014 + .081*crouch - .11*running) - .27*_stride.x*lateral)
	var axis := Vector3(.982,0.,.19*side).normalized()
	var forward := Vector3(axis.z,0.,-axis.x)
	var hinge: Vector3 = (_rest.ToeL.origin if index == 0 else _rest.ToeR.origin) - rest
	var raised := maxf(-roll, 0.)
	var flex := minf(raised, .43)
	# The ball stays planted up to the boot's flex limit. The final
	# push rolls onto the tread 79 mm farther forward. Return the toe
	# to the boot in flight without displacing the ankle.
	var tip := raised - flex
	var pivot := hinge if roll <= 0. else hinge - forward*.197
	var shift := pivot - Basis(axis, roll)*pivot
	shift += .079 * (forward * (1.-cos(tip)) + Vector3.UP * sin(tip))
	target += heading * shift
	state.toe_axis = axis
	state.toe_pitch = flex * (1. - smoothstep(.04,.31,flight)) * (1.-prone)
	# Extend and flatten the leading boot on descent. Keep it loaded
	# when the fall-speed accumulator resets and the trailing knee folds.
	var falling := 1. if player.is_on_floor() else smoothstep(0., 5., _descent)
	target.z += (.045 - side*.16) * _airborne * (1.-falling)
	target.y += (.15 + side*.063 - .087*falling) * _airborne
	target.y += step_up + (.135 + .117*_sprint - .074*stepping)*swing_lift
	if index == 1 and jam_severity == 3 and not player.mounted and not player.crouching and prone < .1:
		var brace := smoothstep(.34, .52, jam_progress) * (1. - smoothstep(.65, .82, jam_progress))
		target.y += .39*brace
		target.z -= .32*brace
	# Let the hips rise before the heel reaches the belt. The stagger is
	# short enough that neither shin flips through the tucked knee.
	var gate := smoothstep(.005 + .275*index, .68 + .30*index, prone_amount)
	# During a crawl, the foot stays under pressure for 38% of a cycle.
	# Cancel travel on both axes. Widen only the recovering leg, with
	# zero lateral velocity at lift-off and touchdown.
	# The opposite forearm bears the load while the free knee advances.
	var push_time := .38
	var recover := clampf((phase-push_time)/(1.-push_time),0.,1.)
	var lift := sin(PI*recover)
	# Start and end the return gently, but keep the middle of the
	# stroke uniform so the feet do not collide on a lateral crawl.
	var rim := minf(recover,1.-recover)
	var ramp := .085
	var glide := (.5*rim*rim/ramp if rim < ramp else rim - .5*ramp) / (1.-ramp)
	var sweep := phase - push_time*.5 - (glide if recover < .5 else 1.-glide)
	var crawl := _stride.length() * (1.-_airborne)
	var toe_drop := .228
	var trail := Vector3(side*.295, toe_drop, 1.344) + trail_shift
	if crawl > 0.:
		var travel := CRAWL_CYCLE*sweep/Config.BODY_SCALE
		trail.x += side*(.142-.105*absf(_stride.x))*lift*lift*crawl - _stride.x*travel
		trail.x += side*.021*absf(_stride.x)
		trail.z -= _stride.z*travel + .305*crawl
		trail.y += .052*lift*lift*crawl
		# Bound the tuck on starts and abrupt stops. A steady stroke
		# stays below the limit, including its loaded part.
		if prone_amount == 1.:
			var previous := Vector3(state.ankle.x, trail.y, state.ankle.z)
			trail = previous.move_toward(trail, 2.64*delta)
	# Stay within the leg's reach until the pelvis follows the knee.
	trail.z -= .19 * (1.-smoothstep(.56,.94,prone_amount))
	target = target.lerp(trail, gate)
	# Start the trailing knee first and make room for the boot to pass
	# beside the pelvis. Both toes stay on their ground arc.
	target.x += side*.103*sin(PI*gate)
	var settle := 1.
	if _gather < 2.:
		settle = smoothstep(0.,1.,_gather - (1. if index == _loaded else 0.))
		var wait := rest + Vector3(side*.016, 0., -.037 + side*.016)
		var lift_at_stop := minf(.046, .38*wait.distance_to(state.stop.origin))
		target = state.stop.origin.lerp(wait,settle)
		if index == _loaded:
			# A short bound can finish with both feet still in the air.
			# Bring the lower sole down onto the ball or heel first.
			var ankle := maxf(-(state.stop.basis*hinge).y, -(state.stop.basis*(hinge-forward*.197)).y)
			var ground_time := smoothstep(0.,.26,_gather)*(1.-settle)
			target.y += (ankle - state.stop.origin.y)*ground_time
		target.y += lift_at_stop*sin(PI*settle)
		state.toe_pitch = state.curl*(1.-settle)
	var support := _support(player, target, index, delta)
	var up := Vector3(support.x, support.y, support.z).normalized()
	# As the sole rolls onto the toe the support point traces an arc.
	# Its mid-swing rise above the chord is 62 mm in the boot pattern.
	var arc := .249*gate*(1. - gate)
	var pad := lerpf(rest.y + shift.y, toe_drop, gate)
	target.y += support.w + (arc + pad)/maxf(.65, up.y) - pad
	var plane := Basis(Quaternion(Vector3.UP, up))
	roll -= .25*_airborne*(1.-falling)
	var foot := plane * heading * Basis(axis, roll)
	state.ankle = target
	var toe := plane * Basis(Vector3.UP, -.24*side) * Basis(Vector3.RIGHT, -1.46)
	state.rotation = foot.slerp(toe, gate)
	if _gather < 2.:
		state.rotation = state.stop.basis.slerp(plane*Basis(Vector3.UP,-side*.014),settle)
	state.pad = up.dot(Vector3(target.x, support.w, target.z))


func update(player: CharacterBody3D, delta: float, right: Vector3, left: Vector3) -> void:
	_external_pose = player.view.third
	_pose_delta = delta
	_advance(player, delta)
	# The right boot takes the weight while the left steps back. Keep the
	# shoulder moving above the loaded foot until the knee begins to extend.
	var prone := smoothstep(.12, .95, prone_amount)
	var walking := _stride.length() * (1. - _airborne)
	var crouch := smoothstep(0.,1.,_stance)
	var transfer := sin(PI*crouch)*(1. - walking)
	var brace_load := sin(PI*prone)
	var burden := 0.
	if player.tool == 1 and not player.mounted:
		match player.weapons.primary:
			Kind.LMG: burden = 1.
			Kind.LAUNCHER: burden = .8
			Kind.SNIPER: burden = .41
	var lean: float = -.22 * crouch - .19 * _sprint + .28 * clampf(player.eye.rotation.x, -.85, .85)
	lean -= .164*transfer + .20*brace_load
	var sight := smoothstep(0., 1., player.aim_amount)
	var pocket := 0.
	if player.tool == 1 and not player.mounted and not player.view.remote:
		pocket = (1. - prone) * (1. - .65*_sprint) * (1. - smoothstep(.49, 1.31, -player.eye.rotation.x))
	# In an external view, bring the torso behind the sight line. The gun
	# and its sight stay on the existing aim/obstruction solution.
	var stock := 0.
	if pocket > 0. and player.view.third and player.weapons.primary != Kind.LAUNCHER:
		stock = pocket * (1.-_sprint) * (1.-player._weapon_retract)
	var set_sight := stock*sight
	# Outside the helmet let the thorax come forward over the feet.
	# Keep the weapon anchors and the first-person chain unchanged.
	var shoulder_load: float = stock*(1.-crouch)*(1.-walking)*(1.-player.bipod._seat)
	if player.reload_left > 0.:
		shoulder_load *= 1.-player._reload_tilt(1.-player.reload_left/player._reload_duration)
	lean -= (.112-.068*sight)*shoulder_load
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
	lean += .14*_brake.z - .09*sight + .067*_slide - .067*burden
	lean -= .139*pocket + .048*_sprint + .056*walking*(1. - crouch)
	# Load each hip at mid-stance, then let the chest follow the belt.
	var stepping := maxf(crouch, 1. - smoothstep(1.35,3.8,_travel.length()))
	var running := (1.-crouch)*(1.-prone)*smoothstep(.2,.95,-_stride.z)
	running *= 1. - smoothstep(.04,.75,stepping)
	var load_phase := lerpf(.57, .81-.15*_sprint, running)
	var sway := -cos(_step - lerpf(load_phase,.75,prone)) * _pace * (1. - _airborne)
	var bob := (.5 + .5*cos(2.*_step - lerpf(.76,2.*load_phase,running) - .64*prone)) * walking
	lean += .024*running*walking*sin(2.*_step - 2.*load_phase)
	var land := _land()
	var pelvis := Vector3(.039*sway + .045*_brake.x - .024*burden + .016*pocket,
		.97 - .53*crouch - (.052 + .012*_sprint - .009*running)*bob - .078*_airborne - .121*land,
		.148*crouch + .056*land + .05*_brake.z + .043*pocket - (.025 + .022*running)*walking)
	pelvis.x -= .055*set_sight
	pelvis += Vector3(.012,-.018,.034)*shoulder_load
	pelvis.x += .048*transfer
	pelvis.z -= .047*transfer
	# Set the weight over the feet before the belt enters the field of view.
	# In F1 the eye is on the capsule axis. Sit back at the hips and share
	# the bend with the lumbar joints so the plate stays below the chin.
	var down := 0.
	if player.eye.current and not player.mounted and not player.view.remote:
		down = smoothstep(.06, .94, -player.eye.rotation.x)
		pelvis.z += down * lerpf(.209, .108, crouch)
		lean = lerpf(lean, .12 + .023*walking - .045*transfer, down)
		pelvis.x += .018*sway*down*(1.-crouch)
	var carry_back := 0.
	if player.eye.current and player.tool == 1 and player.weapons.primary == Kind.RIFLE and not player.mounted and not player.view.remote:
		carry_back = (1.-prone)*(1.-.35*sight)*(1.-down)*(1.-draw)
		if player.reload_left>0.:
			carry_back *= 1.-player._reload_tilt(1.-player.reload_left/player._reload_duration)
		carry_back *= 1.-.35*smoothstep(0.,.24,player.eye.rotation.x)*walking
		pelvis.z += (.045+.05*walking+.045*_sprint)*carry_back
		lean += (.087*walking+.13*_sprint)*carry_back
	elif player.view.third and player.tool == 1 and player.weapons.primary == Kind.RIFLE and not player.mounted and not player.view.remote:
		carry_back = (1.-prone)*(1.-draw)*(1.-_sprint)
		if player.reload_left>0.:
			carry_back *= 1.-player._reload_tilt(1.-player.reload_left/player._reload_duration)
		pelvis.z += (.054+.030*walking)*carry_back
	var fold := smoothstep(.27, .97, prone_amount)
	# Anchor the hips at the local deck, independently of the capsule floor.
	var ground := Basis.IDENTITY
	# Tip the belt forward to clear the final thigh plates, keeping the ribs down.
	var drag := _stride.length()
	var prone_hip := Vector3(.046*sway, .215 + .017*bob, .563 + .036*sin(2.*_step-.81)*drag)
	# Reach the forward grip from the ribs instead of stretching the arm.
	# Follow the stock across the body as the bipod takes the front load.
	var forward_load := 0.
	var machine := 0.
	var aligned := 0.
	if player.view.third and player.tool == 1 and player.weapons.primary in [Kind.RIFLE, Kind.LMG]:
		forward_load = prone*(1.-drag)
		machine = forward_load if player.weapons.primary == Kind.LMG else 0.
		aligned = maxf(sight*forward_load, smoothstep(.3,.85,player.bipod._blend)*machine)
		prone_hip.z -= .012*forward_load + .037*machine - .012*aligned
		prone_hip.x -= .077*aligned
		if player.weapons.primary == Kind.LMG:
			prone_hip.z -= .006*drag*prone
	# Slide the torso and trailing boots together. The bearing displaces
	# the receiver relative to the capsule, sometimes beyond arm's reach.
	var trail_shift := Vector3.ZERO
	var seated := 0.
	if player.view.third and prone > 0. and player.tool == 1 and player.weapons.primary in [Kind.RIFLE, Kind.SNIPER, Kind.LMG]:
		var rifle: bool = player.weapons.primary == Kind.RIFLE
		var weapon: Node3D = player._rifle_visual if rifle else player.weapon_view._model
		var butt := weapon.get_node_or_null("Butt") as Node3D
		if butt:
			# On the M-75 a movement key starts the fold. Transfer the
			# weight to the crawl as the feet come off the ground.
			seated = smoothstep(.57,1.,prone_amount)*(1.-drag*(1.-player.bipod._blend))
			var stop := skeleton.to_local(butt.global_position)
			var rest := Vector3(0.,prone_hip.y,.495 if rifle else .41)
			var pickup_weight := 1.
			if player.bipod._blend > 0.:
				# Start the push before touchdown. Blend over the whole
				# deployment instead of following the short eye correction.
				var pivot: Vector3 = player.bipod._pivot + player.global_position - player.bipod._anchor
				stop += skeleton.to_local(pivot) - skeleton.to_local(player.bipod.root.global_position)
				pickup_weight = smoothstep(.02,.81,player.bipod._blend)
			elif player.reload_left > 0.:
				pickup_weight = 1.-player._reload_tilt(1.-player.reload_left/player._reload_duration)
			var hips := Vector3(clampf(stop.x-.17,-.28,.03),prone_hip.y,clampf(stop.z+.52,.10,.495))
			hips = rest.lerp(hips,pickup_weight)
			prone_hip = prone_hip.lerp(hips,seated)
			trail_shift = (hips - Vector3(0.,hips.y,.55))*seated
	if fold > 0. and player.is_on_floor():
		var support := _prone_surface(player, prone_hip)
		var normal := Vector3(support.x, support.y, support.z).normalized()
		prone_hip.y = support.w + prone_hip.y/maxf(.65, normal.y)
		ground = Basis.IDENTITY.slerp(Basis(Quaternion(Vector3.UP, normal)), fold)
	pelvis = pelvis.lerp(prone_hip, fold)
	pelvis.x -= .049*brace_load
	pelvis.z -= .065*brace_load
	# The neck passes the eye as the elbows take over. The hips follow
	# the planted knees back before the chest turns towards the floor.
	if player.eye.current and not player.mounted and not player.view.remote:
		pelvis.z += (.33 - .12*down)*brace_load + .205*prone*down
	pelvis.y += .035*brace_load
	var rest_load: float = player.bipod._seat*(1.-prone)*(1.-crouch)
	pelvis.y -= rest_load*clampf(player.STAND_EYE-player.eye.position.y,.05,.31)
	pelvis.z += .065*rest_load
	lean -= .091*rest_load
	# One stride drives weight transfer, counter-rotation and the slower
	# head response. Left contact is phase zero, forward is -Z.
	var travel_weight := _pace * (1. - _airborne)
	var drive := (1. - prone) * travel_weight
	var forward := -_stride.z
	var belt_lead := cos(_step + .70)
	var twist := -(.115 + .041*_sprint) * belt_lead * forward
	twist += .072 * _stride.x * sin(_step - .28)
	twist = lerpf(twist, sin(_step-.49) * .255, prone) * travel_weight - _turn + .09*cut
	var roll := (.063 - .021*running) * sway * (1.-prone) * (1.-.4*crouch)
	var hip_basis := ground * Basis(Vector3.UP, twist) * Basis(Vector3.FORWARD, -roll)
	hip_basis *= Basis(Vector3.RIGHT, lerpf(.30 * down - .062*walking - .082*_sprint, -1.572, fold))
	for i in 2:
		_boot(player, i, delta, crouch, prone, stepping, running, trail_shift)
		if prone_amount < .08 and _airborne < .01:
			var hip: Vector3 = hip_basis * ((_rest.ThighL.origin if i == 0 else _rest.ThighR.origin) - _rest.Pelvis.origin)
			var span := AsterArt.horizontal(_feet[i].ankle - pelvis - hip).length_squared()
			# Reach from the source thigh and shin, not from capsule height.
			var limit := _feet[i].ankle.y + sqrt(maxf(.32, _leg_length*_leg_length - span))
			pelvis.y = minf(pelvis.y, limit - hip.y - .012*walking)
	_pose("Pelvis", pelvis, hip_basis)
	# The belt, lower back, rib cage and skull have distinct pivots.
	# Breathing changes chest angle instead of changing vertebral length.
	var spine: Vector3 = pelvis + hip_basis * (_rest.Spine.origin - _rest.Pelvis.origin)
	var pickup := 0.
	if player.reload_left > 0. and player.tool == 1 and not player.mounted:
		var cycle: float = 1. - player.reload_left / player._reload_duration
		pickup = smoothstep(.16, .45, cycle) * (1. - smoothstep(.5, .76, cycle)) * (1. - prone)
	var free := 1. - sight*.72
	var counter := (.109 + .034*_sprint) * cos(_step + .35) * forward * free
	counter -= .068*_stride.x*sin(_step - .6)
	counter = lerpf(counter, -.18*sin(_step-.21), prone)*travel_weight
	var twist_back := -.137*(1. - prone) - .093*pocket + counter - .23*_turn + .19*cut - .14*shoulder_work
	twist_back += .093*pickup + .114*_sprint + .143*aligned
	twist_back -= (.16+.27*_sprint)*carry_back
	twist_back = lerpf(twist_back,-.19*maxf(sight,player.bipod._seat),seated)
	var bank := -.037*burden - .092*_brake.x - .042*sway - .092*shoulder_work + .04*_slide
	bank += .058*prone*sway
	bank += .126*set_sight - .045*pickup + .15*brace_load - .055*transfer
	# Wider receivers sit closer to the centreline. Move the rib cage
	# behind their stock so the upper arm need not cross the breastplate.
	if stock > 0. and not player.bipod.active:
		match player.weapons.primary:
			Kind.SNIPER: bank += .126*stock
			Kind.SHOTGUN: bank += .068*stock
			Kind.LMG: bank += .097*stock
	var inhale: float = sin(player.effort.phase) * (.009 + .008*player.effort.breath) * (1. - prone)
	var pitch := lerpf(lean - .13*land + .05*_takeoff + inhale - .068*pickup, -1.424, prone)
	var chest := ground * Basis.from_euler(Vector3(pitch, twist_back, bank))
	# Lumbar flexion leads the lower ribs. Keep the two links at their
	# bind lengths even while transferring weight onto the elbows.
	var waist := hip_basis.slerp(chest, lerpf(.34, .26, prone))
	var thoracic := hip_basis.slerp(chest, lerpf(.80, .65, prone))
	_pose("Spine", spine, waist)
	var back: Vector3 = spine + waist * (_rest.Thorax.origin - _rest.Spine.origin)
	_pose("Thorax", back, thoracic)
	var ribs: Vector3 = back + thoracic * (_rest.Chest.origin - _rest.Thorax.origin)
	_pose("Chest", ribs, chest)
	_carrier = Transform3D(chest, ribs - chest * _rest.Chest.origin)
	var cervical: Vector3 = _carrier * _rest.Neck.origin
	var look := clampf(player.eye.rotation.x - .035*crouch - .114*pocket*(1. - sight), -.8, .83)
	# Keep the eye on its target through a step. Duck under the helmet on
	# landing, glance down to take a magazine, incline into a sprint.
	look += free*(.12*_brake.z - .093*_sprint - .086*land - .145*pickup + .023*drive*sin(2.*_step - 1.32))
	var skull := Basis.from_euler(Vector3(look, .09*_turn + .18*counter + .068*pickup, -.085*sight - .068*pocket - .024*sway*free))
	# Distribute the gaze from the base of the collar through the atlas.
	# In prone the eye can look farther up than the helmet can turn.
	var sweep := chest.get_rotation_quaternion().angle_to(skull.get_rotation_quaternion())
	if sweep > 1.64:
		skull = chest.slerp(skull, 1.64/sweep)
	var neck_tuck := Vector3(-.16*pocket - .075*sight*(1.-prone) - .08*pickup, 0., -.17*pocket - .26*set_sight)
	neck_tuck += Vector3(-.18,0.,-.12)*shoulder_load
	if shoulder_load > 0.:
		skull *= Basis.from_euler(Vector3(-.128+.104*sight,.05,-.105+.064*sight)*shoulder_load)
	var neck := chest.slerp(skull, .40) * Basis.from_euler(neck_tuck)
	var atlas := chest.slerp(skull, .74) * Basis.from_euler(neck_tuck*.68)
	_pose("Neck", cervical, neck)
	var pivot: Vector3 = cervical + neck * (_rest.Atlas.origin - _rest.Neck.origin)
	_pose("Atlas", pivot, atlas)
	_head = Transform3D(skull, pivot + atlas * (_rest.Head.origin - _rest.Atlas.origin))
	_pose("Head", _head.origin, skull)
	for i in 2:
		var side := -1. if i == 0 else 1.
		var suffix := "L" if i == 0 else "R"
		var hip: Vector3 = pelvis + hip_basis * (_rest["Thigh" + suffix].origin - _rest.Pelvis.origin)
		var foot := _feet[i]
		var pole := Vector3((.20 + .29*crouch)*side + .22*_stride.x, 0, -1)
		# Rotate the knee hinge outwards before the tucked ankle passes
		# under the hip. The trailing knee folds first. Blending between
		# two bend directions directly can line the pole up with the shin.
		if prone_amount > 0.:
			var track := hip.direction_to(foot.ankle)
			var tuck := smoothstep(.03 + .254*i, .494 + .226*i, prone_amount)
			var hinge := Vector3(.88,-.05*side,.45*side).lerp(Vector3(.28,.95*side,-.17*side),tuck)
			var across := hinge.cross(track)
			pole = pole.lerp(across, smoothstep(.01+.21*i,.24+.19*i,prone_amount))
		var floor_plane: Vector4 = _ground[i]
		var normal := Vector3(floor_plane.x, floor_plane.y, floor_plane.z).normalized()
		_chain("Thigh" + suffix, "Shin" + suffix, "Foot" + suffix, hip, foot.ankle, pole,
			foot.rotation, smoothstep(.30 + .241*i, .646 + .27*i, prone_amount), foot.pad + .107, normal)
		# The forefoot follows the solved ankle, including any IK reach
		# correction, and flexes around the boot's own transverse axis.
		var toe := "Toe"+suffix
		var ankle := "Foot"+suffix
		var toe_lever: Vector3 = _rest[toe].origin - _rest[ankle].origin
		var joint := skeleton.get_bone_global_pose(_bones[ankle]).origin
		_pose(toe, joint + foot.rotation*toe_lever, foot.rotation * Basis(foot.toe_axis,foot.toe_pitch))
		var shoulder: Vector3 = _carrier * _rest["Upper" + suffix].origin
		# The advancing arm leads its side of the chest, with less
		# excursion at the aiming shoulder. Keep the elbow under load.
		shoulder.z += side * (.024 + .017*_sprint) * cos(_step+.16) * drive * free * forward
		shoulder.y += .011 * drive * sin(2.*_step - 1.1) - .009*pickup
		shoulder.z += .029*_slide - .047*cut*side + .038*side*sight
		if i == 1:
			shoulder += Vector3(-.024, .027, -.024)*pocket
			shoulder.z -= .08*machine
			shoulder.y += .035*aligned
			if player.view.third:
				shoulder += Vector3(-.009,-.010,.041)*pocket
				# Let the clavicle follow the real stock through small turns
				# without dragging the chest after the gun on reload or draw.
				var settle := stock * (1. - draw)
				if player.reload_left > 0.:
					settle *= 1. - player._reload_tilt(1. - player.reload_left/player._reload_duration)
				if settle > 0. and not player.bipod.active:
					var item: Node3D = player._rifle_visual if player.weapons.primary == Kind.RIFLE else player.weapon_view._model
					var butt := item.get_node_or_null("Butt") as Node3D
					if butt:
						var target := skeleton.to_local(butt.global_position) + chest*Vector3(.095,.018,.104)
						shoulder += (target-shoulder).limit_length(.076)*settle
		else:
			shoulder.y -= .026*pocket + .013*forward_load
		shoulder.y += .020*sight - .032*draw + .02*player.bipod.grip
		_arm(player, suffix, side, shoulder, chest, right if i == 1 else left, side*cos(_step)*walking)


# Probe the contact under the joint. Local height matters on deck lips and
# uneven sand where the character's own contact may be on another surface.
func _prone_surface(player: CharacterBody3D, at: Vector3) -> Vector4:
	var point := skeleton.to_global(Vector3(at.x, 0., at.z))
	var hit := AsterArt.ray(player.get_world_3d(), point + Vector3.UP*.40,
		point - Vector3.UP*.43, player.collision_mask, false, [player.get_rid()])
	if hit.is_empty() or hit.normal.y < .65:
		return Vector4(0.,1.,0.,0.)
	var normal: Vector3 = player.global_basis.inverse() * hit.normal
	return Vector4(normal.x, normal.y, normal.z, skeleton.to_local(hit.position).y)


# A sole is supported by its toe or heel at a stair lip. On ramps use the
# actual plane rather than tilting a boot across two unrelated stair treads.
func _support(player: CharacterBody3D, at: Vector3, index: int, delta: float) -> Vector4:
	var current: Vector4 = _ground[index]
	if delta <= 0.:
		return current
	# During flight reference the bottom of the collision capsule. The
	# player's origin lies below it, even over a perfectly level deck.
	var target := Vector4(0, 1, 0, 0)
	if not player.is_on_floor():
		target.w = player._capsule_center(0.) / Config.BODY_SCALE
	else:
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
	var seat_offset := Vector3.ZERO
	var knuckle := Vector4.ZERO
	var middle := Vector4.ZERO
	var thumb_pose := Vector3.ZERO
	var spread := 0.
	# The weight of a shouldered gun brings the elbows below the wrists.
	var pole := Vector3(sign_side*.55, -1., .52)
	if grip.is_finite() and player.tool == 1 and not player.mounted:
		pole.x -= sign_side * (.10 + .08*player.aim_amount) * (1. - prone_amount)
	var effort: float = _pace * (1.-prone_amount) * (1.-player.aim_amount)
	pole += Vector3(.18*sign_side*_sprint, .12*wave, -.23*wave + .24*_sprint) * effort
	var action := 0.
	var channel := 0 if left else 1
	var handheld: bool = player.tool == 1 and not player.mounted and not player.view.remote
	var free_hand: float = player.motion.weight(channel) * (1.-brace() if left else 1.) if handheld else 0.
	var thumb_fan := 0.
	var elbow := Vector3.ZERO
	var trigger: Node3D
	var aim := skeleton.global_basis.orthonormalized().transposed()
	var kind: int = player.weapons.item(player.tool)
	var raise_tube := 0.
	if not left and kind == Kind.LAUNCHER and player.reload_left > 0. and not player.mounted:
		raise_tube = player._reload_tilt(1. - player.reload_left / player._reload_duration)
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
					# Cradle the lower rail across the palm. The index clears
					# the front bevel and the thumb presses the near wall.
					direction = Vector3(.843,-.054,-.536)
					face = Vector3(.092,.995,.046)
					depth = .055
					gap = .0157
					seat_offset = Vector3(-.0053,.0073,.0186)
					fingers = RIFLE_FLEX[0]
					knuckle = RIFLE_KNUCKLE[0]
					middle = RIFLE_MIDDLE[0]
					thumb_pose = RIFLE_THUMB[0]
				Kind.LMG:
					# Wrap the narrow, raked vertical grip ahead of the box.
					direction = Vector3(.001,-.045,-.999)
					face = Vector3(.998,.061,-.002)
					seat_offset = Vector3(-.018,-.0006,-.0176)
					fingers = Vector4(1.143,1.129,1.148,.873)
					knuckle = Vector4(.386,.263,-.067,-.297)
					middle = Vector4(-.152,.039,.047,.142)
					thumb_pose = Vector3(-.972,2.142,-.962)
					pole.x -= .31
				Kind.SHOTGUN:
					direction = Vector3(.866,.027,-.50)
					face = Vector3(.32,1.,.04)
					seat_offset = Vector3(.001,-.001,.006)
					fingers = Vector4(.71,.81,.82,.82)
					thumb_fan = -.195
					thumb = .56
					gap = .026
				Kind.SNIPER:
					direction = Vector3(.76,.035,-.65)
					face = Vector3(.275,.967,.1)
					seat_offset = Vector3(.002,.003,.006)
					pole.x += .17
					fingers = Vector4(.58,.68,.74,.8)
					thumb = .4
					thumb_fan = -.39
				Kind.LAUNCHER:
					direction = Vector3(.982,.056,-.180)
					face = Vector3.UP
					thumb = .35
					thumb_fan = .58
					fingers = Vector4(.69,.78,.75,.63)
					pole = Vector3(-.44,-1.36,-.22)
			var guide: float = player.bipod.grip
			action = maxf(guide, player.view.jam_motion().x if jam_progress > 0. else 0.)
			var hold := _hand_basis(direction, face, inward)
			hold = hold.slerp(_hand_basis(Vector3(.47,.4,-1.), Vector3(.94,.33,0.), inward), guide)
			direction = hold * Vector3.DOWN
			face = hold * inward
			fingers *= 1. - .31*sin(PI*action)
		elif kind == Kind.KNIFE:
			# The pommel and guard bracket the +X grip on the K-9 mesh.
			var knife: Node3D = player.weapon_view._model
			weapon = aim * knife.global_basis.orthonormalized()
			handle = skeleton.to_local(knife.to_global(Vector3(.092,-.002,0.)))
			direction = Vector3(-.325,.515,.809)
			face = Vector3(0.,.844,-.537)
			depth = .081
			gap = .028
			fingers = Vector4(1.17,1.19,1.18,1.15)
			knuckle = Vector4(-.084,.195,.265,.182)
			middle = Vector4(.31,.18,.12,.038)
			thumb_pose = Vector3(-.81,1.09,-.13)
			pole = weapon * -direction + Vector3(.4,-.3,0.)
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
					direction = Vector3(-.166,.077,-.983)
					face = Vector3(-.986,.008,.167)
					seat_offset = Vector3(.0081,-.0156,.0082)
					fingers = RIFLE_FLEX[1]
					knuckle = RIFLE_KNUCKLE[1]
					middle = RIFLE_MIDDLE[1]
					thumb_pose = RIFLE_THUMB[1]
				Kind.LMG:
					direction = Vector3(-.113,.226,-.968)
					face = Vector3(-.994,-.012,.113)
					seat_offset = Vector3(.0046,-.0185,.0115)
					fingers = Vector4(.13,1.145,1.011,1.063)
					knuckle = Vector4(0.,-.17,.321,.385)
					middle = Vector4(0.,.067,-.061,-.247)
					thumb_pose = Vector3(-.096,.977,.206)
					pole.x += .24
				Kind.SHOTGUN:
					direction = Vector3(-.08,.25,-1.)
					fingers = Vector4(.13,1.199,1.129,1.01)
				Kind.SNIPER:
					direction = Vector3(-.11,.12,-1.)
					fingers = Vector4(.12,1.04,1.002,.90)
					pole.x -= .16
				Kind.LAUNCHER:
					direction = Vector3(.2,.84,-1.)
					face = Vector3(-1.,-.052,0.)
					fingers = Vector4(.12,.875,.68,.497)
					thumb_fan = 1.10
					thumb = .08
					pole = Vector3(.79,-1.34,-.32) + Vector3(-2.052,.085,-.838)*raise_tube
				_:
					fingers = Vector4(.42,.79,.87,.94)
		palm = weapon * _hand_basis(direction, face, inward)
		wrist = handle - palm * (Vector3.DOWN*depth + inward*gap)
		if not player.mounted and player.tool != player.BINOCULAR_SLOT:
			wrist += weapon * seat_offset * (1. - action)
			if kind == Kind.LAUNCHER:
				var tube: Node3D = player.weapon_view._model.get_node("Tube")
				var seat := Vector3(-.112,-.094,.106) if left else Vector3(.092,-.04,-.0946)
				wrist = skeleton.to_local(tube.to_global(seat))
			if handheld:
				elbow = weapon * player.motion.elbows[channel]
			var carry: float = player.motion.transfer.blend(channel)
			if carry > 0.:
				elbow = elbow.lerp(aim * player.global_basis * Vector3(.11*sign_side,-.18,.16),carry)
			if free_hand > 0.:
				var recorded: Transform3D = player.motion.hand(channel)
				var target := skeleton.to_local(frame.to_global(recorded.origin))
				var turn := weapon * recorded.basis
				if left and kind == Kind.LAUNCHER and player.motion.loading:
					var round_node: Node3D = player.weapon_view._rocket
					var push: float = player.weapon_view.push
					var press_basis := Basis(Vector3.BACK,-PI*.5*push)*Basis(Vector3.RIGHT,.46)
					var grip_basis := aim * round_node.global_basis.orthonormalized()*press_basis
					var hold: float = player.motion.cradle()
					var support := Vector3.LEFT*.132*push + press_basis*Vector3(-.005,-.067,.125)
					target = target.lerp(skeleton.to_local(round_node.to_global(support)),hold)
					turn = turn.slerp(grip_basis*_hand_basis(Vector3(-.06,.02,-1.),Vector3.UP,inward),hold)
					fingers = fingers.lerp(Vector4(.84,.91,.83,.62)*(1.-push*.73),hold)
					thumb = lerpf(thumb,.35,hold)
					thumb_fan += .45*hold
				if not left and kind == Kind.LMG and player.motion.loading:
					var feed: RefCounted = player.weapon_view.feed
					var contact := skeleton.to_local(player.weapon_view._model.to_global(feed.palm))
					target = target.lerp(contact,feed.grip)
				wrist = wrist.lerp(target,free_hand)
				palm = palm.slerp(turn,free_hand)
				action = maxf(action,free_hand)
				if not left:
					trigger = null
	# Keep the original curve at the contact patch. Share the difference
	# with the base and end joints, unweighting on release.
	if grip.is_finite() and kind >= 0 and kind < SUPPORT_PIP.size():
		var ref: Vector4 = SUPPORT_PIP[kind] if left else FIRING_PIP[kind]
		var flex := ref*(PI/180.) - (1.12*fingers + middle)
		var weight := .23 if kind in [Kind.LMG, Kind.RIFLE] else .35
		if kind == Kind.LAUNCHER:
			weight = .0
		middle += flex*weight
		knuckle -= flex*(weight*.49)
		# Relieve pressure at the distal pads against the A-02 rails.
		# The contact weight below releases these offsets with the grip.
		if kind == Kind.RIFLE and handheld:
			middle -= Vector4(0.,0.,0.,.034) if left else Vector4(0.,.030,.020,0.)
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
				# Elliptical shield, relative to Head in helmet_kit._visor().
				var angle := .83*arc
				var around := Basis(Vector3.UP, -angle)
				turn = _head.basis * around * _hand_basis(tilt, Vector3.BACK, inward)
				target = _head * Vector3(.123*sin(angle), .148 + (.50-uv.y)*.108, -.007-.148*cos(angle))
			# Soft pressure on the finger pads follows the same arc as the film.
			var pressure := sin(PI*smoothstep(Stroke.TOUCH,Stroke.LIFT,wipe))
			var flex := Vector4(.065,.092,.14,.21) - Vector4(.068,.074,.10,.12)*pressure
			fingers = fingers.lerp(flex, lift)
			thumb = lerpf(thumb, .24 - .12*pressure, lift)
		else:
			lift = smoothstep(.0,.29,gesture)*(1. - smoothstep(.69,1.,gesture))
			spread = smoothstep(.09,.35,gesture)*(1. - smoothstep(.66,.93,gesture))
			# Raise the elbow with the palm. Hold the wrist neutral beside
			# the visor, with a single return along the same short arc.
			var fan := Basis.from_euler(Vector3(.10,.19,-.37))
			turn = aim * eye.global_basis * fan * _hand_basis(Vector3.UP,Vector3.BACK,inward)
			var sign_position := Vector3(-.139,-.047,-.237)
			if not eye.current:
				sign_position = Vector3(-.230,-.066,-.229)
			target = skeleton.to_local(eye.to_global(sign_position))
			pole = pole.lerp(Vector3(-.06,-1.,.04),lift)
			fingers = fingers.lerp(Vector4(1.13,1.18,1.15,-.12), spread)
			thumb = lerpf(thumb, .79, spread)
		action = lift
		var reach: Vector3 = _rest.MiddleL.origin-_rest.HandL.origin if wipe>0. and eye.current else Vector3.DOWN*.099
		wrist = wrist.lerp(target - turn*reach, lift)
		wrist += aim * eye.global_basis * Vector3(-.069,-.067,-.067)*sin(PI*lift)
		palm = palm.slerp(turn, lift)
	var prone := smoothstep(.44, .98, prone_amount)
	# Shift pressure diagonally. Use the same phase as the opposite boot.
	var phase := fposmod(_step/TAU + (.5 if left else 0.),1.)
	var push := smoothstep(.39,.66,phase)*(1.-smoothstep(.7,.985,phase))*prone*_pace
	var pull := (.5-phase + smoothstep(.38,1.,phase) - .31)*prone*_pace
	var elbow_pad := .059 + .048 * push
	if left and brace() > 0. and player.is_on_floor():
		# Pivot over a spread palm on the actual terrain. The elbow folds
		# towards the ribs as the front knee comes under the weapon.
		var plant := brace()
		var heel := Vector3(-.319,0.,-.173)
		var plane := _prone_surface(player, heel)
		var up := Vector3(plane.x,plane.y,plane.z).normalized()
		heel.y = plane.w + .037
		var point := Vector3(-.36,0.,-1.).slide(up).normalized()
		var hand := _hand_basis(point, -up, inward)
		# When looking straight down, bring the palm around the visor
		# as the forearm takes the weight. Keep both end poses fixed.
		var arc := Vector3(-.074,.042,.016)
		if kind == Kind.RIFLE or kind == Kind.LMG:
			var low := smoothstep(.92,1.42,-player.eye.rotation.x)*smoothstep(.55,.74,prone_amount)
			arc += Vector3(-.155,-.021,-.078)*low
		wrist = wrist.lerp(heel, plant) + arc*sin(PI*plant)
		# At the launcher, supporting the tube and pressing on the deck
		# are nearly opposite rotations. Pass through the thumb-up pose
		# so a small change of pitch cannot reverse the roll.
		if kind == Kind.LAUNCHER:
			var guide := _hand_basis(Vector3(.31,-.62,-1.),Vector3.RIGHT,inward)
			var a := palm.get_rotation_quaternion()
			var b := hand.get_rotation_quaternion()
			var mid := guide.get_rotation_quaternion()
			palm = Basis(a.slerpni(-b if a.dot(mid)*b.dot(mid) < 0. else b,plant))
		else:
			palm = palm.slerp(hand, plant)
		pole = pole.lerp(Vector3(-.82,.14,1.), plant)
		fingers = fingers.lerp(Vector4(.131,.124,.109,.101), plant)
		spread = lerpf(spread,.32,plant)
		thumb = lerpf(thumb,1.12,plant)
		action = maxf(action,plant)
	# As the eye rises the right hand leaves the deck rapidly. Release
	# the planted elbow before the reachable bend circle turns vertical.
	var contact := smoothstep(.819 if left else .71, .992, prone_amount)
	var press := prone * (1. - action) * contact
	pole.x += sign_side * .76 * prone
	pole.z -= .63 * prone
	if left:
		pole += Vector3(-.46,.17,-.32)*action
	shoulder.z -= .058 * push + .154 * pull
	shoulder.y += .021*push
	pole.z -= 1.44*pull
	pole.x += sign_side*.19*push
	if not left and kind == Kind.LAUNCHER and not player.mounted:
		# The rear elbow needs space behind the wrist under the tube.
		var seat := Vector3(.027,-.052,.088) if player.view.third else Vector3(.018,-.052,.062)
		shoulder += seat*(1. - raise_tube)*(1. - prone)
		# Shoulder stays behind the trigger hand while the torso tips.
		var settle := smoothstep(.06,.43,prone_amount) * (1.-smoothstep(.707,.989,prone_amount))
		shoulder += Vector3(.055,.014,.194)*settle
		pole = pole.lerp(Vector3(1.,-.7,.38),settle)
	# Lead the elbow behind the gripping hand on a transfer. The signed
	# bend about the shoulder-to-hand axis keeps arm lengths fixed.
	var loading := 0.
	if kind == Kind.LAUNCHER:
		loading = player.weapon_view.rocket_hold if left else .84-.608*raise_tube
	elif left and grip.is_finite() and player.reload_left > 0.:
		loading = action
	if loading > 0. and not player.mounted:
		var arm_axis := shoulder.direction_to(wrist)
		var behind := (palm*Vector3.UP).slide(arm_axis)
		var bias := pole.slide(arm_axis)
		if bias.length_squared() > .001 and behind.length_squared() > .001:
			var angle := bias.signed_angle_to(behind,arm_axis)
			var safe := smoothstep(.015,.42,behind.length())*(1.-smoothstep(2.42,3.14,absf(angle)))
			pole = pole.rotated(arm_axis,clampf(angle,-1.16,1.16)*safe*loading)
	# Clavicle travel absorbs long reaches before the fixed-length IK.
	var reach := clampf(shoulder.distance_to(wrist) - (.469 if left else .504), 0., .177)
	shoulder += shoulder.direction_to(wrist) * reach
	var normal := Vector3.UP
	if press > 0.:
		# Reach forward on the low side and brace the stock with the other.
		shoulder += (Vector3(0.,-.021,0.) if left else Vector3(.009,.016,.063)) * press
	if press > 0. and player.is_on_floor():
		var point := shoulder.lerp(wrist, .63)
		var support := _prone_surface(player, point)
		normal = Vector3(support.x, support.y, support.z)
		elbow_pad += normal.dot(Vector3(point.x, support.w, point.z))
	if (left or free_hand > 0.) and not elbow.is_zero_approx():
		# Pick the point nearest the reference on the two-bone bend circle.
		# Release that bias as the hand moves onto the floor or the magazine.
		var target_elbow := wrist + elbow - shoulder
		var amount := (1.-prone)*maxf(free_hand, (1.-action)*(1.-_sprint)*(1.-.7*_pace) if left else 0.)
		if target_elbow.length_squared() > .001:
			pole = pole.lerp(target_elbow.normalized(), .77 * amount)
	if left and kind==Kind.LAUNCHER and not player.view.third and player._draw_left>0.:
		# Keep the sleeve below the eye while the tube crosses the chest.
		var draw := smoothstep(.08,.38,player._draw_left)
		var below: Vector3 = aim * player.eye.global_basis * Vector3(-.64,-1.,-.39)
		pole = pole.lerp(below,draw)
	_support_load = 0.
	if left and kind>=0 and kind<SUPPORT_LOW.size() and not player.mounted:
		var rifle := kind == Kind.RIFLE and handheld and grip.is_finite()
		var carry := (1.-action)*(1.-prone)
		if not rifle:
			carry *= 1.-_sprint
			if player.view.third:
				carry *= .48
		if player.reload_left>0.:
			carry *= 1.-player._reload_tilt(1.-player.reload_left/player._reload_duration)
		carry *= 1.-smoothstep(0.,.16,player._draw_left)
		_support_load = carry
		if carry>0.:
			var direction: Vector3
			if rifle:
				direction = _rail_elbow(palm)
			else:
				var blend := smoothstep(0.,1.,player.bipod.sight(player.aim_amount))
				direction = SUPPORT_LOW[kind].lerp(SUPPORT_HIGH[kind],blend).normalized()
				direction = aim * player._weapon_slot.global_basis.orthonormalized() * direction
			shoulder = shoulder.lerp(_support_socket(shoulder,wrist,direction,rifle),carry)
			pole = pole.normalized().lerp(direction,carry)
	_rifle_grip = handheld and kind == Kind.RIFLE and grip.is_finite()
	_knife_grip = not left and kind == Kind.KNIFE and grip.is_finite() and not player.mounted
	# Keep the trigger wrist fixed to the grip as the stock sweeps back.
	if _rifle_grip and not left:
		var carry := (1.-action)*(1.-prone)*(1.-free_hand)
		carry *= 1.-smoothstep(0.,.16,player._draw_left)
		if player.reload_left>0.:
			carry *= 1.-player._reload_tilt(1.-player.reload_left/player._reload_duration)
		if carry>0.:
			var forward: Vector3 = palm * _rest.HandR.origin.direction_to(_rest.MiddleR.origin)
			var direction := (-forward + Vector3(.26,-.32,0.)).normalized()
			if not player.view.third:
				var pocket: Vector3 = _carrier * (_rest.ClavicleR.origin + Vector3(.169,.06,.105))
				var sight := smoothstep(.12,1.,player.aim_amount)
				pocket = pocket.lerp(_carrier * (_rest.ClavicleR.origin + Vector3(.20,.045,.02)),sight)
				shoulder = shoulder.lerp(pocket,carry)
			else:
				var settle: float = (1.-_sprint)
				shoulder += Vector3(.018,.012,.072)*settle*carry
			pole = pole.normalized().lerp(direction,carry)
	if left and (not _rifle_grip or _support_load<.01):
		_last_collar = Vector3.INF
	_lifting_box = kind == Kind.LMG and left
	_exchanging = handheld and player.reload_left>0. and _pose_delta>0. and not _previous_elbow[channel].is_zero_approx()
	if _exchanging and not (left and kind == Kind.RIFLE and free_hand == 0.):
		# The A-02 support hand stays with the fore-end. The M-75 releases
		# it early and needs a bounded approach even after its weight fades.
		var previous := _previous_hand[channel]
		var speed := 2.84 if kind==Kind.SNIPER else 3.48
		if left and (kind == Kind.LMG or kind == Kind.SNIPER):
			speed = 2.32
		wrist = previous.origin.move_toward(wrist,speed*_pose_delta)
	# During the M-75 exchange the fore-end turns in the left hand.
	# Bring the elbow back gradually as the receiver levels out.
	var support_turn := 0.
	if _exchanging and _lifting_box and not _external_pose:
		support_turn = player._reload_tilt(1.-player.reload_left/player._reload_duration)
	_chain("Upper" + suffix, "Lower" + suffix, "Hand" + suffix, shoulder, wrist,
		pole, palm, press, elbow_pad, normal, support_turn)
	# Distribute the bend between knuckles and middle joints. Release
	# these contacts with the wrist before touching the magazine or lid.
	var contact_weight := 1. - action
	for i in DIGITS.size():
		var digit: String = DIGITS[i] + suffix
		var bend := fingers[i]
		_curl(digit, axis, -sign_side*(.76*bend+knuckle[i]*contact_weight), -.43*spread if i == 3 else 0.)
		_curl("Pip" + digit, axis, -sign_side*(1.12*bend+middle[i]*contact_weight))
		_curl("Tip" + digit, axis, -.62*sign_side*bend)
	var thumb_spread := thumb_fan*(1.-action)
	if left and kind == Kind.LAUNCHER:
		thumb_spread += .35 * player.weapon_view.rocket_hold
	var base_thumb := thumb
	var end_thumb := lerpf(thumb,-.08,spread)
	if thumb_pose != Vector3.ZERO:
		base_thumb = lerpf(base_thumb,thumb_pose.x,contact_weight)
		end_thumb = lerpf(end_thumb,thumb_pose.y,contact_weight)
		thumb_spread += thumb_pose.z*contact_weight
	_curl("Thumb" + suffix, Vector3.UP, -.64*sign_side*base_thumb, .85*spread + thumb_spread)
	_curl("TipThumb" + suffix, axis, -.66*sign_side*end_thumb)
	if free_hand > 0.:
		var amount := free_hand
		if left and kind == Kind.LAUNCHER and player.motion.loading:
			amount *= 1.-player.motion.cradle()
		player.motion.fingers(skeleton,_bones,channel,amount,-sign_side*axis)
		if not left and kind==Kind.LMG and player.motion.loading:
			_grasp_belt(player.weapon_view.feed,axis)
	if trigger:
		_trigger(trigger, palm, inward, player.trigger_pull, kind == Kind.LAUNCHER)


func _grasp_belt(feed: RefCounted, axis: Vector3) -> void:
	var pinch: float = feed.pinch
	if pinch <= 0.:
		return
	for digit in DIGITS:
		for j in 3:
			var key: String = ["","Pip","Tip"][j]+digit+"R"
			var bone: int = _bones[key]
			var pose := skeleton.get_bone_pose_rotation(bone)
			_curl(key,axis,-[.68,1.08,.54][j])
			skeleton.set_bone_pose_rotation(bone,pose.slerp(skeleton.get_bone_pose_rotation(bone),pinch))
	var thumb := skeleton.get_bone_global_pose(_bones.ThumbR)
	var tip := skeleton.get_bone_global_pose(_bones.TipThumbR)
	var contact := skeleton.to_local(feed.lead.to_global(Vector3(0,0,.039)))
	var rotation := Quaternion(thumb.origin.direction_to(tip.origin),thumb.origin.direction_to(contact))
	thumb.basis = Basis(Quaternion.IDENTITY.slerp(rotation,pinch))*thumb.basis
	skeleton.set_bone_global_pose(_bones.ThumbR,thumb)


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
	var target := skeleton.to_local(marker.global_position) + normal * (.006 if top else .009)
	if top:
		target += skeleton.global_basis.orthonormalized().transposed() * marker.global_basis.z.normalized() * -.004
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
	# Abduct the thumb and little finger in the plane of the palm.
	if spread != 0.:
		var normal := bind.basis.transposed() * Vector3(-.7468 if key.ends_with("R") else .7468,0.,.665)
		rest = rest * Quaternion(normal.normalized(), spread)
	skeleton.set_bone_pose_rotation(index, rest * Quaternion(local_axis.normalized(), angle))


func _pose(key: String, origin: Vector3, rot: Basis) -> void:
	var bind: Transform3D = _rest[key]
	skeleton.set_bone_global_pose(_bones[key], Transform3D(rot * bind.basis, origin))


# The rail fixes the palm. Aim the forearm down from the heel of the
# hand, leaving a small extension in the wrist as the gun moves.
func _rail_elbow(palm: Basis) -> Vector3:
	var knuckles: Vector3 = _rest.HandL.origin.direction_to(_rest.MiddleL.origin)
	return -(palm*(knuckles + Vector3(.7468,0.,.665)*.38).normalized())


func _support_socket(shoulder: Vector3, wrist: Vector3, direction: Vector3, rifle: bool) -> Vector3:
	var goal: Vector3 = wrist + direction * _rest.HandL.origin.distance_to(_rest.LowerL.origin)
	var socket: Vector3 = _carrier * _rest.ClavicleL.origin
	var collar: float = _rest.UpperL.origin.distance_to(_rest.ClavicleL.origin)
	var arm: float = _rest.UpperL.origin.distance_to(_rest.LowerL.origin)
	var span := maxf(.001,socket.distance_to(goal))
	var along := clampf((span*span+collar*collar-arm*arm)/(2.*span),-.999*collar,.999*collar)
	var line := socket.direction_to(goal)
	var lateral := (shoulder-socket).slide(line).normalized()
	var offset := line*along+lateral*sqrt(collar*collar-along*along)
	if rifle:
		# Do not hoist the shoulder towards the ear when the stock
		# crosses the chest. Let the elbow take the remaining travel.
		var local := _carrier.basis.transposed()*offset
		local.y = clampf(local.y,-.045,.062)
		local.z = clampf(local.z,-.138,.115)
		local.x = -sqrt(maxf(0.,collar*collar-local.y*local.y-local.z*local.z))
		if _last_collar.is_finite():
			local = _last_collar.move_toward(local,1.56*_pose_delta)
		_last_collar = local
		offset = _carrier.basis*local
	return socket+offset


# Project the desired shoulder onto a fixed clavicle. Where the wrist
# would be unreachable, use the closest point on the intersection of the
# arm's reach sphere and the clavicle sphere, keeping the original side.
func _clavicle(suffix: String, desired: Vector3, wrist: Vector3, reach: float) -> Vector3:
	var key := "Clavicle" + suffix
	var start: Vector3 = _carrier * _rest[key].origin
	var bind: Vector3 = _rest["Upper" + suffix].origin - _rest[key].origin
	var length := bind.length()
	var axis := start.direction_to(wrist)
	var span := maxf(.001,start.distance_to(wrist))
	var toward := start.direction_to(desired)
	var limit := clampf((span*span + length*length - reach*reach) / (2.*span*length), -.9999, .9999)
	if toward.dot(axis) < limit:
		var outer := toward.slide(axis).normalized()
		toward = axis*limit + outer*sqrt(1. - limit*limit)
	var rest_dir := _carrier.basis * bind.normalized()
	var angle := rest_dir.angle_to(toward)
	if angle > .93:
		toward = rest_dir.slerp(toward, .93/angle)
	var side := 0 if suffix=="L" else 1
	if _exchanging and _lifting_box:
		var old := start.direction_to(_previous_socket[side])
		var sweep := old.angle_to(toward)
		if sweep>_pose_delta*8.:
			toward = old.slerp(toward,_pose_delta*8.)
	var turn := Basis(Quaternion(rest_dir, toward)) * _carrier.basis
	if _support_load>0. and absf(wrist.y-start.y)>.28 and prone_amount == 0.:
		# Slide the shoulder girdle the last few centimetres on a steep look.
		# The arm keeps its lengths and the palm stays on the foregrip.
		var socket := start + turn * bind
		var excess := maxf(0.,socket.distance_to(wrist)-reach)
		start += socket.direction_to(wrist)*maxf(0.,excess-.004)*_support_load
	_pose(key, start, turn)
	_previous_socket[side] = start + turn * bind
	return _previous_socket[side]


# Carry the elbow frame down the arm, then extract only the axial part
# of the rotation into the glove. Wrist flexion stays in the hand.
func _forearm(suffix: String, elbow: Vector3, end: Vector3, rest: Vector3, upper: Basis, palm: Basis) -> void:
	var axis := elbow.direction_to(end)
	var swing := Basis(Quaternion(upper * rest.normalized(), axis)) * upper
	var relative := (palm * swing.transposed()).get_rotation_quaternion()
	var axial := Vector3(relative.x, relative.y, relative.z).dot(axis)
	var angle := wrapf(2.*atan2(axial,relative.w), -PI, PI)
	var palm_roll := angle
	var i := 0 if suffix == "L" else 1
	# Keep the winding continuous when the hand turns past 180 degrees
	# during a wipe or a magazine change. A resample must not advance it.
	var continuing := is_finite(_roll[i])
	if continuing:
		if _rifle_grip:
			# Unwrap against the whole sleeve before limiting the elbow.
			# The rail can carry the glove through the half-turn in either view.
			var sleeve: float = .87*_roll[i] + _extra_roll[i]
			angle = sleeve + angle_difference(sleeve,angle)
			palm_roll = angle
		elif absf(angle) > 2.67 and signf(angle) != signf(_roll[i]):
			angle = _roll[i] + angle_difference(_roll[i],angle)
		angle = move_toward(_roll[i], clampf(angle,-1.82,1.82), _pose_delta*14.)
	_roll[i] = clampf(angle,-1.82,1.82)
	var proximal := Basis(axis, .18*_roll[i]) * swing
	var distal := Basis(axis, .87*_roll[i]) * swing
	if _external_pose or _rifle_grip:
		# Distribute pronation along the sleeve. A glove should not spin
		# independently at the cuff when moving from the rail to the box.
		var twist := palm_roll-.87*_roll[i] if _rifle_grip else angle_difference(.87*_roll[i],palm_roll)
		var extra := twist-clampf(twist,-.23,.23)
		var weight := 1.-smoothstep(.0,.32,prone_amount)
		if continuing:
			var speed := 21. if _rifle_grip else 12.
			extra = move_toward(_extra_roll[i],extra*weight,speed*_pose_delta)
		if _rifle_grip:
			# Bound the complete turn so repeated optic transitions cannot wind up the sleeve.
			var base := .87*_roll[i]
			extra = clampf(base+extra,-2.68,2.68)-base
		_extra_roll[i] = extra
		distal = Basis(axis,extra)*distal
		if _rifle_grip:
			# Share the axial turn between the elbow sleeve and the cuff.
			# Blending a large angle at one skin seam collapses its radius.
			proximal = Basis(axis,.53*(.87*_roll[i]+extra))*swing
		else:
			proximal = Basis(axis,.38*extra)*proximal
	else:
		_extra_roll[i] = 0.
	if not _external_pose and not _rifle_grip and _support_load>0.:
		var twist := angle_difference(.87*_roll[i],palm_roll)*_support_load
		distal = Basis(axis,twist)*distal
		proximal = Basis(axis,twist*.42)*proximal
	var key := "ForearmRoll" + suffix
	_pose("Elbow"+suffix, elbow, upper.slerp(proximal, .50))
	_pose("Lower"+suffix, elbow, proximal)
	var split: Vector3 = _rest[key].origin - _rest["Lower"+suffix].origin
	_pose(key, elbow + proximal * split, distal)


# Align the transverse axis with the actual bend plane. As a limb
# straightens the plane becomes undefined, so ease back to the swing
# frame. Keep twist continuous when passing a pole in a fast transition.
func _hinge(frame: Basis, rest: Vector3, axis: Vector3, hinge: Vector3, index: int) -> Basis:
	var lateral := frame * Vector3.RIGHT.slide(rest.normalized()).normalized()
	var limit := 1.20 if index < 2 else 1.06
	var twist := 0.
	if hinge.length_squared() > .001:
		twist = lateral.signed_angle_to(hinge.normalized(), axis)
		if is_finite(_hinge_twist[index]) and absf(twist) > 2.45:
			twist = _hinge_twist[index] + angle_difference(_hinge_twist[index], twist)
		twist = clampf(twist, -limit, limit) * smoothstep(.08, .53, hinge.length())
	if _rifle_grip and index == 0:
		# The palm under the rail turns the upper arm in its socket too.
		# Retain the planted elbow when the body settles on the ground.
		twist = clampf(twist-1.48*(1.-smoothstep(0.,.32,prone_amount)),-limit,limit)
	if _rifle_grip and index == 1:
		var low := smoothstep(-.05,.67,-hinge.cross(axis).y)
		twist = clampf(twist+1.62*low*(1.-smoothstep(0.,.32,prone_amount)),-limit,limit)
	if _knife_grip and index == 1:
		# Lead the cut from the shoulder so the sleeve never needs
		# to reverse its winding as the blade rises.
		twist = clampf(twist-.72,-limit,limit)
	if is_finite(_hinge_twist[index]):
		twist = move_toward(_hinge_twist[index], twist, _pose_delta * 9.)
	_hinge_twist[index] = twist
	return Basis(axis, twist) * frame


# The padded thorax and sleeve occupy the inner part of the bend circle.
# Clip the arc against a tangent plane in chest space. This leaves both
# hand and shoulder fixed, even when the reload pole passes through the vest.
func _clear_elbow(center: Vector3, axis: Vector3, across: Vector3, radius: float, side: int) -> Vector3:
	var local := _carrier.inverse()*(center+across*radius)
	var clearance := .234*(1.-smoothstep(.06,.32,prone_amount))
	if local.y < .94 or local.y > 1.57 or local.x*local.x+local.z*local.z >= clearance*clearance:
		return across
	var outward := -1. if side == 0 else 1.
	var normal := _carrier.basis*Vector3(outward*maxf(.07,outward*local.x),0.,minf(-.055,local.z)).normalized()
	var radial := normal.slide(axis)
	if radial.length_squared() < .0001:
		return across
	var along := (clearance-normal.dot(center-_carrier.origin))/(radius*radial.length())
	var rim := radial.normalized()
	if along >= 1.:
		return rim
	var limit := acos(clampf(along,-1.,1.))
	return rim.rotated(axis,clampf(rim.signed_angle_to(across,axis),-limit,limit))


func _chain(upper: String, lower: String, tip: String, base: Vector3, target: Vector3,
		pole: Vector3, tip_rotation: Basis, press := 0., pad := 0., normal := Vector3.UP,
		support_turn := 0.) -> void:
	var u: Transform3D = _rest[upper]
	var l: Transform3D = _rest[lower]
	var t: Transform3D = _rest[tip]
	var first := l.origin - u.origin
	var second := t.origin - l.origin
	var a := first.length()
	var b := second.length()
	# Slide the clavicle toward the support hand if a planted elbow could
	# otherwise only be reached by extending either arm segment.
	var arm := upper.begins_with("Upper")
	if press > 0. and arm:
		var offset := (target - base).slide(normal)
		var dy := base.dot(normal) - pad
		var dh := target.dot(normal) - pad
		var span := sqrt(maxf(0., a*a - dy*dy)) + sqrt(maxf(0., b*b - dh*dh))
		var travel := clampf(offset.length() - span + .012, 0., .13) * press
		base += (offset.normalized() - .22*normal) * travel
	if arm:
		base = _clavicle(upper.right(1), base, target, a+b-.004)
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
		var up := normal.slide(axis)
		var vertical := radius * up.length()
		if vertical > .001:
			var height := clampf((pad - center.dot(normal)) / vertical, -.995, .995)
			up = up.normalized()
			var tangent := axis.cross(up)
			# Keep the elbow on the same side of the sight line even
			# when the direction to the hand passes through the pole.
			var side_test := tangent.dot(pole)
			if arm:
				side_test = tangent.x * (-1. if upper.ends_with("L") else 1.)
			if side_test < 0.:
				tangent = -tangent
			var contact := up*height + tangent*sqrt(1. - height*height)
			# When the contact plane is out of reach, the two mathematical
			# solutions meet. Release pressure instead of folding through
			# the near side of the chest as the hand rises.
			var pressure := press
			if arm:
				var excess := absf(pad - center.dot(normal)) - vertical
				pressure *= 1. - smoothstep(.022,.11,excess)
			across = across.slerp(contact, pressure).normalized()
	var suffix := upper.right(1)
	var side := 0 if suffix == "L" else 1
	# The hand contacts are fixed. Rotate the elbow on the intersection
	# circle toward a neutral wrist without moving either weapon marker.
	if arm and (_external_pose or _rifle_grip or support_turn > 0.) and press == 0. and radius > .001:
		var ray: Vector3 = tip_rotation*(_rest["Middle"+suffix].origin-t.origin).normalized()
		var neutral := -ray.slide(axis)
		var forearm := (axis*(distance-along)-across*radius).normalized()
		var strain := smoothstep(.29,1.08,forearm.angle_to(ray)) if _rifle_grip else smoothstep(.49,1.25,forearm.angle_to(ray))
		strain *= 1.-smoothstep(0.,.32,prone_amount)
		if not _external_pose and not _rifle_grip:
			strain *= support_turn
		if neutral.length_squared() > .001 and strain > 0.:
			var correction := across.signed_angle_to(neutral.normalized(),axis)
			# Don't change winding when the palm points through the pole.
			correction *= 1.-smoothstep(2.16,PI,absf(correction))
			across = across.rotated(axis,clampf(correction,-.72,.72)*strain)
		if _external_pose:
			across = _clear_elbow(center,axis,across,radius,side)
	var follow_grip: bool = arm and _rifle_grip and _pose_delta > 0. and not _previous_elbow[side].is_zero_approx()
	if arm and (_exchanging or follow_grip) and radius > .001:
		# Stay on the elbow circle when the recorded pole crosses the arm.
		var old: Vector3 = _previous_elbow[side]
		var radial := (old-center).slide(axis)
		if radial.length() > .001:
			var start := radial.normalized()
			var arc := start.signed_angle_to(across,axis)
			var speed := (2.45 if side == 0 else 3.55) if follow_grip and not _exchanging else 4.65
			var allowance := (speed*_pose_delta)**2 - old.distance_squared_to(center+start*radius)
			var angle := acos(clampf(1.-maxf(0.,allowance)/(2.*radius*radial.length()),-1.,1.))
			across = start.rotated(axis,clampf(arc,-angle,angle))
	var joint := center + across * radius
	var end := base + axis * distance
	var proximal := base.direction_to(joint)
	var distal := joint.direction_to(end)
	if arm:
		if _exchanging:
			var middle: Vector3 = tip_rotation*(_rest["Middle"+suffix].origin-t.origin)
			var bend := distal.angle_to(middle)
			var limit := 1.01 if _external_pose or _rifle_grip else 1.24
			if bend > limit:
				tip_rotation = Basis(middle.cross(distal).normalized(),bend-limit)*tip_rotation
			var last := _previous_hand[side].basis
			var angle := last.get_rotation_quaternion().angle_to(tip_rotation.get_rotation_quaternion())
			if angle > _pose_delta*15.:
				tip_rotation = last.slerp(tip_rotation,_pose_delta*15./angle)
		_previous_hand[side] = Transform3D(tip_rotation,end)
		_previous_elbow[side] = joint
		# In prone the upper arm points opposite the longitudinal back
		# axis. Swinging directly from the chest then flips near pi.
		var reference := _carrier.basis.slerp(Basis.IDENTITY, smoothstep(.12, .87, prone_amount))
		var swing := Basis(Quaternion(reference * first.normalized(), proximal)) * reference
		var upper_rot := _hinge(swing, first, proximal, proximal.cross(distal), side)
		# The shoulder cover rides on the scapula. Follow the clavicle
		# and the lift of the arm without inheriting humeral twist.
		var collar := "Clavicle" + suffix
		var turn: Basis = skeleton.get_bone_global_pose(_bones[collar]).basis * _rest[collar].basis.transposed()
		var local := _carrier.basis.transposed() * proximal
		var lift := acos(clampf(-local.y, -1., 1.))
		var sign_side := -1. if side == 0 else 1.
		var blade := Basis.from_euler(Vector3(.33*lift, .14*local.z*sign_side, .17*local.x))
		_pose("Scapula"+suffix, base, turn * blade)
		_pose(upper, base, upper_rot)
		_forearm(suffix, joint, end, second, upper_rot, tip_rotation)
	else:
		var swing := Basis(Quaternion(first.normalized(), proximal))
		var thigh := _hinge(swing, first, proximal, distal.cross(proximal), side + 2)
		var shin := Basis(Quaternion(thigh * second.normalized(), distal)) * thigh
		_pose(upper, base, thigh)
		_pose("Patella"+suffix, joint, thigh.slerp(shin, .5))
		_pose(lower, joint, shin)
	_pose(tip, end, tip_rotation)
