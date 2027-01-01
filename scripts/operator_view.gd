extends RefCounted

const Config := preload("res://scripts/operator_config.gd")
const MASK := AsterArt.SOLID | AsterArt.ACCESS | AsterArt.OPERATOR_BARRIER | AsterArt.TANK
const EYE_GRIP := Transform3D(Basis(Vector3(.515,0,0), Vector3(0,.515,0), Vector3(0,0,.515)), Vector3.ZERO)
const WORLD_GRIP := Transform3D(EYE_GRIP.basis, Vector3(-.018, -.023, .074))

# First-person mount in slot coordinates. The world stock stays seated on the shoulder.
# Order matches Kind: A-02, SV-12, RG-4, M-75, DK-12.
const REST := [
	Vector3(.246,-.273,-.46),
	Vector3(.157,-.179,-.15),
	Vector3(.255,-.179,-.529),
	Vector3(.224,-.263,-.152),
	Vector3(.176,-.195,-.258)
]
const CANT := [
	Vector3(.111,.104,.019),
	Vector3(.011,.013,.013),
	Vector3(.078,.039,-.115),
	Vector3(.114,.1,.047),
	Vector3(.006,.045,.02)
]
const RELIEF := [.191,.232,.021,.34,.235]

enum Mode { FIRST, FOLLOW, FREE }

var chase := Camera3D.new()
var body := preload("res://scripts/operator_body.gd").new()
var exchange: RefCounted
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
var _ready_left := 0.
var _jog := 0.
var _player: CharacterBody3D


func setup(player: CharacterBody3D) -> void:
	_player = player
	exchange = player.motion.transfer
	chase.name = "Shoulder"
	chase.near = .055
	# A uniform scale about the pupil preserves the original projection,
	# including the sight axis. External cameras retain the original stock offset.
	carry.transform = EYE_GRIP
	player.eye.cull_mask &= ~Config.BODY_LAYER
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
	var supported: bool = _player.bipod.active and _player.weapons.primary == _player.Kind.LMG
	if next == Mode.FREE:
		_yaw = _player.global_rotation.y
		_pitch = Config.ORBIT_PITCH
		_player.interaction.cancel()
		_player._binocular_step = 0
		if not supported and _player.tool != 1:
			_player.clear_aim()
	if not supported and _player.tool != 1 and (next == Mode.FREE or inspecting):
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
	if ((was_inspecting and not inspecting) or (inspecting and _player.tool != 1)) and (firing or aiming):
		# Also guard against a click and a view key arriving on the same tick.
		_player.suppress_held_fire()
		if inspecting:
			select(Mode.FOLLOW)


func orbit(relative: Vector2, sensitivity: float) -> void:
	_yaw = wrapf(_yaw - relative.x * sensitivity, -PI, PI)
	_pitch = clampf(_pitch - relative.y * sensitivity, Config.ORBIT_PITCH_MIN, Config.ORBIT_PITCH_MAX)


func _change(show: bool) -> void:
	if show == third:
		if not show and not remote and not _player.mounted and chase.current:
			_player.eye.make_current()
		return
	third = show
	carry.transform = WORLD_GRIP if show else EYE_GRIP
	if _player.mounted == null and not remote:
		if show:
			chase.make_current()
		else:
			_player.eye.make_current()


func reset() -> void:
	_ready_left = 0.
	_jog = 0.
	remote = false
	body.reset()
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
	# Use the foot cycle for a weighted low carry. A shot keeps the gun
	# shouldered through the next steps, including gaps in an automatic burst.
	_ready_left = maxf(0.,_ready_left-delta)
	if _player._shot_timer > 0. or _player.aim_amount > .05:
		_ready_left = .45
	var jogging := 0.
	if _player.tool == 1 and not remote and not _player.mounted and _ready_left == 0. and not _player.crouching and not _player.prone:
		jogging = smoothstep(2.4,5.55,body._travel.length())
	_jog = move_toward(_jog,jogging,delta*(5.6 if _ready_left > 0. else 3.9))
	# A raised optic uses the original eye, as does a passage narrower
	# than the camera. No extra shot or interaction ray starts at the boom.
	var present: bool = requested and not remote and not _player.mounted and not _player.binoculars_raised()
	if present:
		present = _boom(delta)
	else:
		present = false
	_change(present)
	# Hide the arms together with the weapon behind a full-screen scope.
	# The optical housing replaces only the weapon geometry. Gas and
	# muzzle light keep the original world transforms and effect clocks.
	if _player.through_optic():
		_player.eye.cull_mask &= ~AsterModels.VIEWMODEL_LAYER
	else:
		_player.eye.cull_mask |= AsterModels.VIEWMODEL_LAYER
	if _player.through_optic() or _player.binoculars_raised():
		_player.eye.cull_mask &= ~(body.SLEEVE_LAYER | body.LEGS_LAYER)
	else:
		_player.eye.cull_mask |= body.SLEEVE_LAYER | body.LEGS_LAYER
	if body.model == null:
		body.setup(_player)
	body.model.show()
	# Solve the original grip at arm's length first. Only the local view
	# projects the weapon and both sleeves around the eye for tight cover.
	var depth: float = _player._display_depth if not (third or remote or _player.mounted) else 1.
	var slot: Node3D = _player._weapon_slot
	var shown := slot.transform
	if depth < 1.:
		slot.transform = shown.scaled(Vector3.ONE / depth)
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
			right = _player._rifle_visual.to_global(_player.CARBINE_GRIP)
			left = _player._support_hand.global_position
	body.update(_player, delta, right, left)
	if depth < 1.:
		slot.transform = shown
		body.project_sleeves(_player.eye.global_position, depth)


# Add the motion before the player's single clearance sweep. Full aim,
# optics and deployed bipods retain their authored sight line.
func handling(blend: float, draw: float, inspection: float) -> Transform3D:
	if _player.mounted or remote or _player.bipod.active:
		return Transform3D.IDENTITY
	var low := (1. - blend) * (1. - inspection)
	var step := body._step
	var carry_weight := body._pace * low * (1. - body._airborne)
	var run := body._sprint * low
	var jog := smoothstep(0.,1.,_jog) * low * (1.-body._sprint) * (1.-body._airborne)
	var crawl := body.prone_amount * carry_weight
	var rise := 4.*blend*(1. - blend)
	var reach := 4.*draw*(1. - draw)
	var wipe := smoothstep(.0,.18,body.wipe_progress) * (1. - smoothstep(.78,1.,body.wipe_progress))
	var gesture: float = _player.gesture_progress
	wipe += .68 * smoothstep(.0,.29,gesture) * (1. - smoothstep(.69,1.,gesture))
	var dip := body._land() - .45*body._takeoff
	var offset := Vector3(.025*sin(step-.46), -.018*cos(step*2. - .74), .012*sin(step*2.)) * carry_weight
	var tilt := Vector3(.019*sin(2.*step-.31), -.022*cos(step), -.035*sin(step)) * carry_weight
	# Take the stock across the chest while running and lead the muzzle
	# into the shoulder pocket on a curved draw instead of a linear lift.
	var support := body.brace()*low
	offset += Vector3(.066,-.071,-.033)*support
	tilt += Vector3(.029,-.094,-.23)*support
	var weight := .36 if _player.weapons.primary == _player.Kind.LAUNCHER else 1.
	var load := weight * (.52*jog + run)
	var roll := sin(step-.77)
	var sink := cos(2.*step-1.13)
	offset += Vector3(-.10+.036*roll,-.156-.026*sink,-.066-.013*roll)*load + Vector3(.038,-.023,.051)*reach
	tilt += Vector3(-.278-.043*sink,.475-.054*roll,-.278+.071*roll)*load + Vector3(.11,.12,-.16)*reach
	if _player.tool == _player.KNIFE_SLOT:
		# Keep both strikes in their authored frame. Match the reach of
		# the two cameras and clear the vest as the chest leans forward.
		if third:
			var pitch := clampf(.56*sin(_player.eye.rotation.x),-.22,.19)
			offset += Vector3(-.038,.112,-.19 + pitch)
		offset.z -= .17*load
	# The external mount is scaled about the eye. A runner leaning
	# forward would otherwise put the firing wrist inside the vest.
	# Follow the sternum as the gun is carried across the armour. The
	# same sweep still tests the complete pose before it is applied.
	if third and _player.tool == 1 and _player.weapons.primary != _player.Kind.LAUNCHER:
		var carry_out := run + .74*jog
		var forward := -.392 if _player.weapons.primary == _player.Kind.RIFLE else -.292
		offset += Vector3(.124, -.204, forward) * carry_out
		tilt += Vector3(-.105, .078, -.044) * carry_out
	offset += Vector3(-.013,.018,-.042)*rise + Vector3(.068,-.138,.011)*wipe
	tilt += Vector3(.026,.017,-.097)*rise + Vector3(-.16,-.077,-.21)*wipe
	if _player.tool == 1 and _player.weapons.primary == _player.Kind.RIFLE:
		# Lead with the front sight while the butt is still crossing to the
		# pocket. A single reversible path also covers a second press mid-lift.
		var mount := rise * (1.-inspection) * (1.-draw) * (1.55-1.1*blend)
		offset += Vector3(-.037,.018,.052)*mount
		tilt += Vector3(.039,.098,.039)*mount
	offset += Vector3(.031*sin(step), .016*cos(step*2.), -.046*cos(step))*crawl
	tilt += Vector3(.017*sin(step), .047*cos(step), -.081*sin(step))*crawl
	offset += Vector3(-.026*body._brake.x, -.043*dip, .027*body._brake.z) * low
	tilt += Vector3(-.059*dip, -.16*body._turn, .061*body._brake.x) * low
	if _player.tool == 1:
		# Delayed shoulder compression and a small counter-rotation during
		# recovery. No additional impulses enter the camera or shot clock.
		tilt.x += (.024*body._kick - .013*body._slide) * low
		offset.z += .012*body._slide * low
	return Transform3D(Basis.from_euler(tilt), offset)


# Per-weapon motion at full presentation. Keep the sight line unchanged
# outside the reload. The controller applies its single collision sweep.
func presentation(kind: int, t: float, retained: bool) -> Transform3D:
	var take := sin(PI*smoothstep(.20,.448,t))
	var seat := sin(PI*smoothstep(.548,.763,t))
	var lock := smoothstep(.692,.818,t)*(1.-smoothstep(.875,.993,t)) if not retained else 0.
	var shift := Vector3.ZERO
	var turn := Vector3.ZERO
	match kind:
		_player.Kind.RIFLE:
			shift = Vector3(.016-.047*take, .106+.024*seat, -.105+.045*take)
			turn = Vector3(.33+.061*take-.055*seat, .208+.048*take, -.82-.122*take+.79*lock)
			if not third:
				# Lift the well into view and lean against the last push.
				var catch := sin(PI*smoothstep(.683,.764,t))
				shift += Vector3(-.041,.051+.018*catch,-.052)
				turn.z -= .083*take - .048*catch
		_player.Kind.SHOTGUN:
			shift = Vector3(-.003, .088+.031*seat, -.061+.032*take)
			turn = Vector3(.175+.033*take-.026*seat,.221+.059*take,-.43-.13*take+.48*lock)
		_player.Kind.SNIPER:
			var cant := smoothstep(.091,.288,t)*(1.-smoothstep(.682,.832,t))
			shift = Vector3(-.031, .096+.028*seat, -.049+.042*take)
			turn = Vector3(.058+.144*cant,.135+.101*cant,-.13-.501*cant)
		_player.Kind.LMG:
			var box := smoothstep(.128,.311,t)*(1.-smoothstep(.653,.796,t))
			shift = Vector3(-.093+.015*seat, .092+.069*box, .014+.041*box)
			turn = Vector3(.045+.064*box-.022*seat, .259+.079*take, -.22-.21*box+.165*lock)
			if third:
				# Drop the comb below the cheek piece when rolling the box
				# into view. The different eye offset otherwise clips the mask.
				shift += Vector3(.081,-.135,-.013)
	return Transform3D(Basis.from_euler(turn),shift)


# The magazine and every extension follow the same hand-off at the pouch.
func carbine_reload(progress: float) -> void:
	var hand: MeshInstance3D = _player._support_hand
	var magazine: Node3D = _player._rifle_magazine
	if progress >= 1. or progress <= 0.:
		_player.carbine_grasp = 0.
		magazine.transform = Transform3D(Basis.IDENTITY, _player.MAGAZINE_SEAT)
		hand.transform = Transform3D(Basis(Vector3.RIGHT, .40), _player.SUPPORT_GRIP)
		return
	var tactical: bool = _player.magazine > 0
	var grip: float = _player.weapon_view.box_hold(progress,tactical,&"rifle")
	_player.carbine_grasp = grip
	var pivot: Vector3 = _player.RELOAD_GRIP
	var extra: float = _player.rifle_tuning.magazine_draw_extension()
	var transfer: Transform3D = _player.weapon_view.magazine_path(progress, tactical, &"rifle", extra)
	magazine.transform = Transform3D(transfer.basis, pivot + transfer.origin + transfer.basis*(_player.MAGAZINE_SEAT - pivot))
	var reach := 4.*grip*(1. - grip)
	hand.position = _player.SUPPORT_GRIP.lerp(pivot + transfer.origin, grip) + Vector3(-.059,-.046,0.)*reach
	var turn := Vector3(.40,0.,0.).lerp(Vector3(-.20,-.42,.49), grip)
	hand.basis = transfer.basis * Basis.from_euler(turn)
	var rack: float = _player.weapon_view.handle_hold(progress,tactical,&"rifle")
	var pull := smoothstep(.80,.86,progress) * (1. - smoothstep(.87,.94,progress))
	var latch: Vector3 = _player.MAGAZINE_SEAT + Vector3(-.056,-.02,0.) if tactical else _player.BOLT_SEAT + Vector3(-.08,0.,.022*pull)
	hand.position = hand.position.lerp(latch, rack) + Vector3.LEFT*.21*rack*(1. - rack)
	hand.basis = hand.basis.slerp(Basis.from_euler(Vector3(-.11,-.28,1.04)), rack)


# Hold, pull and shake are sampled from progress, independently of frame rate.
func jam_motion() -> Vector3:
	return jam_stroke(body.jam_progress, body.jam_severity)


static func jam_stroke(progress: float, severity: int) -> Vector3:
	var t := clampf(progress, 0., 1.)
	var hold := smoothstep(.0, .17, t) * (1. - smoothstep(.8, 1., t))
	var tries := clampi(severity, 1, 3)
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
	var aim := smoothstep(0.,1.,_player.aim_amount)
	var motion := eye.global_basis * Config.CHASE_ARM.lerp(Config.AIM_ARM, aim)
	var focus := _player.global_position.lerp(eye.global_position, Config.ORBIT_FOCUS)
	if inspecting:
		var pitch := lerpf(_pitch,eye.rotation.x,aim)
		var yaw := lerp_angle(_yaw,_player.global_rotation.y,aim)
		var arm := Basis(Vector3.UP,yaw)*Basis(Vector3.RIGHT,pitch)
		focus = focus.lerp(eye.global_position,aim)
		motion = focus + arm*Vector3(0,0,Config.ORBIT_DISTANCE).lerp(Config.AIM_ARM,aim) - eye.global_position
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
	if inspecting and aim <= 0.:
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
	if inspecting:
		var orbit_basis := Basis(Vector3.UP,_yaw)*Basis(Vector3.RIGHT,_pitch)
		chase.global_basis = orbit_basis.slerp(chase.global_basis,aim)
		chase.fov = lerpf(Config.ORBIT_FOV,eye.fov,aim)
	return true
