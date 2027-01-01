extends "res://scripts/garrison_gait.gd"
## Shares KZ-05 bind space, clavicles, two-link IK, twist bones and fingers.
## No CharacterBody simulation or player input. Coordinates below are in rig units.

const Weapon := preload("res://scripts/garrison_view_weapon.gd")
const ROOT := "res://assets/art/models/canyon23/garrison/%s.glb"
var role: StringName
var reach := 0.
var _post := -1
var _briefing := 0.
var _at_ease := 0.
var indicate := 0.
var pitch := 0.
var breath := 0.
var transfer := 0.
var seated := 0.
var _face := Basis.IDENTITY
var _aim_load := 0.
var _treat := 0.
var _reload := 0.
var _equipped := 0.
var _seated_grip := [false,false]
var _index_pose: Array[Quaternion] = []
var _last_shoulder := [Vector3.INF,Vector3.INF]
var _prev_wrist := [Vector3.INF,Vector3.INF]
var _prev_flex := [Vector4.ZERO,Vector4.ZERO]
var _finger_fit := Vector2.ZERO
const BOOTS := [Vector3(-.25,.143,-.115),Vector3(.25,.143,.115)]
var _arc_center := Vector3.INF
var _swing_foot := -1
var _swing_phase := 0.
var _shoulders: Array[Vector3] = []
var _upper_length: Array[float] = []
var _lower_length: Array[float] = []
var _hand_ray: Array[Vector3] = []
var _solved_side := -1
var _solved_shoulder := Vector3.ZERO
var _solved_wrist := Vector3.ZERO
var _solved_reach := 0.


func bind(body: CharacterBody3D, slot: int) -> void:
	_external_pose = true
	_post = slot
	role = &"operator"
	if slot == 8:
		role = &"keeper"
	elif slot in [9,18]:
		role = &"medic"
	elif slot in [10,11,12,13,14]:
		role = &"officer"
	var host := body.get_parent()
	var source_key := StringName("_crew_model_" + String(role))
	if not host.has_meta(source_key):
		host.set_meta(source_key,load(ROOT % role))
	model = (host.get_meta(source_key) as PackedScene).instantiate() as Node3D
	model.scale = Vector3.ONE*Config.BODY_SCALE
	body.add_child(model)
	skeleton = model.find_children("*","Skeleton3D",true,false)[0]
	var uniform: MeshInstance3D = model.find_children("*","MeshInstance3D",true,false)[0]
	# The medic shell lacks the operator print map. Use the same desert
	# cloth but finish its plain armour separately, leaving OA_red intact.
	if role != &"officer":
		var key := StringName("_garrison_" + String(role))
		if not host.has_meta(key):
			_desert(model)
			var finishes: Array[Material] = []
			for i in uniform.mesh.get_surface_count():
				var material := uniform.get_surface_override_material(i)
				if role == &"medic":
					var base := uniform.mesh.surface_get_material(i) as StandardMaterial3D
					var paint := {"OA_shell_camo":Color("#887456"), "sand":Color("#897659"),
							"sand_dark":Color("#695c4a"), "OA_ivory":Color("#50483b")}
					if paint.has(base.resource_name):
						var shell := base.duplicate() as StandardMaterial3D
						shell.albedo_color = paint[base.resource_name]
						material = shell
				finishes.append(material)
			host.set_meta(key,finishes)
		var shared: Array = host.get_meta(key)
		for i in shared.size():
			uniform.set_surface_override_material(i,shared[i])
		model.set_meta(&"_desert_materials",shared)
	if role == &"operator":
		preload("res://scripts/factory_marks.gd").helmet(skeleton)
	for i in skeleton.get_bone_count():
		var key := String(skeleton.get_bone_name(i))
		_bones[key] = i
		_rest[key] = skeleton.get_bone_global_rest(i).orthonormalized()
	_leg_length = _rest.ThighL.origin.distance_to(_rest.ShinL.origin) + _rest.ShinL.origin.distance_to(_rest.FootL.origin) - .002
	# These are bind-space values, independent of the current pose.
	_shoulders.resize(2)
	_upper_length.resize(2)
	_lower_length.resize(2)
	_hand_ray.resize(2)
	for i in 2:
		var suffix := "L" if i == 0 else "R"
		var upper: Vector3 = _rest["Upper"+suffix].origin
		var fore: Vector3 = _rest["Lower"+suffix].origin
		var palm: Vector3 = _rest["Hand"+suffix].origin
		_shoulders[i] = upper
		_upper_length[i] = upper.distance_to(fore)
		_lower_length[i] = fore.distance_to(palm)
		_hand_ray[i] = palm.direction_to(_rest["Middle"+suffix].origin)
	_step = PI*float(slot%2)


# Sidestep around the pedestal. Keep one boot planted in world space,
# lift the leading boot first and gather the trailing foot after the turn.
func _traverse(delta: float) -> void:
	var center := skeleton.global_position
	var travel := center.distance_to(_arc_center)
	if not _arc_center.is_finite() or travel > .55:
		_swing_foot = -1
		for i in 2:
			_feet[i].anchor = skeleton.to_global(BOOTS[i])
			_feet[i].heading = skeleton.global_rotation.y
		travel = 0.
	_arc_center = center
	if _swing_foot < 0:
		var left := skeleton.to_local(_feet[0].anchor) - BOOTS[0]
		var right := skeleton.to_local(_feet[1].anchor) - BOOTS[1]
		if maxf(left.length(),right.length()) > .105:
			_swing_foot = int(right.length_squared() > left.length_squared())
			if absf(left.x-right.x) < .045:
				_swing_foot = int(right.x < 0.)
			_swing_phase = 0.
	if _swing_foot >= 0:
		_swing_phase = minf(1.,_swing_phase + maxf(delta*6.8,travel/.235))
	for i in 2:
		var foot := _feet[i]
		var side := float(2*i-1)
		var heading := angle_difference(skeleton.global_rotation.y,foot.heading)
		var t := smoothstep(0.,1.,_swing_phase) if i == _swing_foot else 0.
		var home: Vector3 = BOOTS[i]
		var shift := skeleton.to_local(foot.anchor) - home
		# At maximum traverse the next physics step can cover ten cm.
		# Keep both knees on their own side even after a dropped frame.
		foot.ankle = home + shift.limit_length(.32)*(1.-t)
		foot.ankle.x = side*maxf(.065,foot.ankle.x*side)
		foot.ankle.y = home.y + sin(PI*t)*.085
		foot.rotation = Basis(Vector3.UP,heading*(1.-t)-.135*side)
		foot.toe_pitch = 0.
		if t >= 1.:
			foot.anchor = skeleton.to_global(home)
			foot.heading = skeleton.global_rotation.y
			_swing_foot = -1


func solve(body: CharacterBody3D, activity: StringName, target: Vector3, time: float, delta: float, close: bool, armed: bool, station: Weapon = null, rest_pitch := INF) -> void:
	_pose_delta = delta
	var work := activity in [&"work",&"inspect",&"supply",&"heal",&"carry",&"gun"]
	var ease := 1.-exp(-delta*12.)
	reach = lerpf(reach,1. if work else 0.,ease)
	_aim_load = lerpf(_aim_load,float(activity == &"fire"),ease)
	_treat = lerpf(_treat,float(activity == &"heal"),ease)
	_reload = lerpf(_reload,float(activity == &"reload"),ease)
	_equipped = lerpf(_equipped,float(armed),ease)
	var yaw := 0.
	var nod := 0.
	if activity in [&"walk",&"watch",&"shelter",&"carry"]:
		yaw = .22*sin(.74*time)+.078*sin(1.73*time)
		nod = -.17 if activity == &"carry" else -.042 + .047*sin(time*.95)
	elif activity in [&"bed",&"dead"]:
		nod = -.13
		yaw = .07*sin(.57*time)
	elif activity == &"reload":
		yaw = .13
		nod = -.52
	else:
		var look := skeleton.to_local(target) if target.is_finite() else Vector3(0.,1.61,-3.)
		look -= Vector3(0.,1.56-.48*seated,0.)
		yaw = clampf(atan2(-look.x,-look.z),-.85,.85)
		nod = clampf(atan2(look.y,Vector2(look.x,look.z).length()),-.73,.68)
		if activity == &"work":
			yaw += (.22*sin(.74*time)+.078*sin(1.73*time))*.48
	# Standing posts are at different heights. The surveillance officer
	# reads a vertical display, the other looks down at the projection.
	var watch := _post == 10
	var briefing := activity == &"work" and (watch or _post == 11)
	_briefing = lerpf(_briefing,float(briefing),ease)
	_at_ease = move_toward(_at_ease,float(briefing and watch),delta/.72)
	if briefing and watch:
		# Follow the two rows of cameras with the eyes and head.
		yaw = .394*tanh(1.9*sin(.68*time))
		nod = -.029+.176*tanh(2.4*sin(.43*time+.55))
	elif briefing:
		indicate = smoothstep(-.42,.84,cos(.86*time-1.19))
		nod = -.319-.074*indicate
		yaw = -.132*indicate+.114*sin(time*.89)
	pitch = lerpf(pitch,nod,ease)
	breath = sin(time*2.08)*(1.-falling)
	_balance_gait(delta,station != null or is_finite(rest_pitch) or seated > 0.)
	var shift := .022*sin(time*1.1)*(1.-_pace)
	var twist := gait_twist
	var hip := Basis.from_euler(Vector3(-.09*_pace,twist,.038*sway))
	var upright := (1.-_pace)*(1.-_equipped)
	var pelvis := Vector3(.042*sway+shift,.974+.025*upright-gait_drop,.023*reach)
	pelvis.y -= .018*reach + .315*transfer
	pelvis = pelvis.lerp(Vector3(shift*.3,.49,0.),seated)
	var lean := -.11*_pace -.17*running
	var feed := 0.
	lean -= .155*_equipped
	if station:
		_traverse(delta)
		# Raising the muzzle lowers the grips. Bend at knees and hips
		# rather than extending the forearms or losing the right handle.
		var lift: float = sin(station.mount.cradle.rotation.x)
		var crouch := maxf(lift,0.) / sin(deg_to_rad(Config.HMG_UP))
		var rise := maxf(-lift,0.) / sin(deg_to_rad(Config.HMG_DOWN))
		var left: Vector3 = station.mount.gun.to_local(station.contact[0])
		feed = smoothstep(.015,.35,.906-left.z)
		var balance := (1.-2.*_swing_foot)*sin(PI*_swing_phase) if _swing_foot >= 0 else 0.
		pelvis = Vector3(.031*balance-.115*feed,.926-.416*crouch+.042*rise-.063*feed,.018+.014*crouch-.108*feed-.072*rise)
		hip = Basis.from_euler(Vector3(-.15*crouch,-.16*feed,.04*balance))
		lean = -.31-.16*crouch+.03*rise-.32*feed
		twist = 0.
	else:
		lean -= .28*reach + .65*transfer - .10*seated + .19*_reload
		# Bring the shoulder girdle over the patient's near side. Leave
		# enough elbow travel to work without straightening both arms.
		lean -= .54*_treat
		pelvis += Vector3(0.,-.025,-.104)*_treat
		lean += (.28*pitch-.226)*_aim_load
		pelvis += Vector3(-.011,-.065,.017)*_aim_load
	if _briefing > .001:
		# Let the load shift onto one foot. Hinge at the hips and keep
		# the rib cage over the pelvis instead of folding at the chest.
		var lean_in := (.014 if watch else .102+.114*indicate)
		var weight := (.011*sin(.61*time) if watch else -.022+.039*indicate)
		pelvis = pelvis.lerp(Vector3(weight+.32*shift,1.008,.012*indicate),_briefing)
		hip = hip.slerp(Basis.from_euler(Vector3(-.72*lean_in,.027*indicate,-.44*weight)),_briefing)
		lean = lerpf(lean,-lean_in,_briefing)
	var supported := is_finite(rest_pitch)
	if supported:
		_traverse(delta)
		# Lower the eye to the optic. The stock rises as the barrel dips, so
		# straighten the knees on a downhill shot and squat on an uphill shot.
		var crouch := clampf(.085+.55*sin(rest_pitch),0.,.24)
		pelvis = Vector3(.031,.969-crouch,.039)
		lean = -.36+.27*rest_pitch-.046*_aim_load
		yaw *= 1.-_aim_load
		pitch = lerpf(pitch,rest_pitch,_aim_load)
	elif not station and _arc_center.is_finite():
		_arc_center = Vector3.INF
		for foot in _feet:
			foot.anchor = Vector3.INF
	var bank := .038*sway + .064*transfer + .24*feed
	bank -= .062*_aim_load
	var coat := lerpf(.083*yaw-.59*feed,-.255,_equipped)
	# The right shoulder leads the reach. Counter-rotate the chest
	# relative to the planted feet, with a small lag in the arm.
	coat += (0. if watch else .031+.092*indicate)*_briefing
	var chest := Basis.from_euler(Vector3(lean+.013*breath,coat-twist,bank))
	var rest := maxf(chair,falling)
	var fold := sin(PI*rest)
	chest = chest.slerp(Basis.IDENTITY,rest)
	chest *= Basis(Vector3.RIGHT,-.49*fold)
	hip = hip.slerp(Basis.IDENTITY,rest)
	pelvis = pelvis.lerp(Vector3(0.,1.,0.),rest)
	for i in 2:
		if not station and not supported:
			# At full seating the slide below replaces both boot poses.
			# _balance_gait resets contacts throughout seating and on exit.
			# Keep the entire contact update on entry and every partial slide.
			_plant(body,i,close and seated != 1.)
		var foot := _feet[i]
		var side := float(2*i-1)
		# When stopping with a load, the trailing heel can still be up.
		# Preserve the toe pivot until the boot has settled flat.
		if role == &"keeper" and not _walking and foot.rotation.z.y > 0. and rest == 0.:
			foot.ankle.y = maxf(foot.ankle.y,.143+_ground[i].w+.129*foot.rotation.z.y)
		if seated > 0.:
			# Send the boots under the console before lowering the hips.
			var slide := smoothstep(0.,.98,seated)
			foot.ankle = foot.ankle.lerp(Vector3(.15*side,.143,-.755),slide)
			foot.rotation = foot.rotation.slerp(Basis.IDENTITY,slide)
			foot.toe_pitch *= 1.-slide
		# Tuck the knees while lifting the feet over the end of the mattress.
		foot.ankle = foot.ankle.lerp(Vector3(.17*side,.153,.045),rest)
		foot.ankle += Vector3(.038*side,.21,-.18)*fold
		foot.rotation = foot.rotation.slerp(Basis.from_euler(Vector3(-.14,-side*.27,.10*side)),rest)
		var socket: Vector3 = hip*(_rest["ThighL" if i==0 else "ThighR"].origin-_rest.Pelvis.origin)
		var span := AsterArt.horizontal(foot.ankle - pelvis - socket).length_squared()
		pelvis.y = minf(pelvis.y,foot.ankle.y+sqrt(maxf(.26,_leg_length*_leg_length-span))-socket.y)
	_pose("Pelvis",pelvis,hip)
	var lumbar := hip.slerp(chest,.38)
	var ribs := hip.slerp(chest,.79)
	var spine: Vector3 = pelvis + hip*(_rest.Spine.origin-_rest.Pelvis.origin)
	var back: Vector3 = spine + lumbar*(_rest.Thorax.origin-_rest.Spine.origin)
	var collar: Vector3 = back + ribs*(_rest.Chest.origin-_rest.Thorax.origin)
	_pose("Spine",spine,lumbar)
	_pose("Thorax",back,ribs)
	_pose("Chest",collar,chest)
	_carrier = Transform3D(chest,collar-chest*_rest.Chest.origin)
	var focus_roll := -.205*_aim_load-.018*sway
	if activity == &"heal":
		yaw *= .36
		pitch = minf(pitch,-.42)
	_face = _face.slerp(Basis.from_euler(Vector3(pitch,yaw,focus_roll+.24*falling)),ease)
	var turn := chest.get_rotation_quaternion().angle_to(_face.get_rotation_quaternion())
	if turn > 1.36:
		_face = chest.slerp(_face,1.36/turn)
	var tuck := Vector3(-.31,0.,-.22)*_aim_load
	var neck := chest.slerp(_face,.4)*Basis.from_euler(tuck)
	var atlas := chest.slerp(_face,.74)*Basis.from_euler(.62*tuck)
	var cervical: Vector3 = _carrier * _rest.Neck.origin
	var pivot: Vector3 = cervical + neck*(_rest.Atlas.origin-_rest.Neck.origin)
	_pose("Neck",cervical,neck)
	_pose("Atlas",pivot,atlas)
	_pose("Head",pivot + atlas*(_rest.Head.origin-_rest.Atlas.origin),_face)
	for i in 2:
		var suffix := "L" if i == 0 else "R"
		var foot := _feet[i]
		var base: Vector3 = pelvis + hip*(_rest["Thigh"+suffix].origin - _rest.Pelvis.origin)
		var pole := Vector3((.16+.42*transfer)*(2*i-1),0.,-1.)
		_chain("Thigh"+suffix,"Shin"+suffix,"Foot"+suffix,base,foot.ankle,pole,foot.rotation)
		var ankle := skeleton.get_bone_global_pose(_bones["Foot"+suffix]).origin
		var lever: Vector3 = _rest["Toe"+suffix].origin - _rest["Foot"+suffix].origin
		_pose("Toe"+suffix,ankle+foot.rotation*lever,foot.rotation*Basis(Vector3.RIGHT,foot.toe_pitch))


# The inherited arm chain asks for the same clavicle after the wrist
# constraint converges. Reuse only that exact solve in this hand() call.
func _clavicle(suffix: String, desired: Vector3, wrist: Vector3, arm_reach: float) -> Vector3:
	var side := 0 if suffix == "L" else 1
	if _solved_side == side and _solved_shoulder == desired and _solved_wrist == wrist and _solved_reach == arm_reach:
		return _previous_socket[side]
	return super._clavicle(suffix,desired,wrist,arm_reach)


func hand(i: int, point: Vector3, direction: Vector3, face: Vector3, flex: Vector4, detail: bool, item: Weapon = null) -> void:
	var suffix := "L" if i == 0 else "R"
	var side := float(2*i-1)
	var inward := Vector3(-.7468*side,0.,.665).normalized()
	var shoulder := _carrier*_shoulders[i]
	var pole := Vector3(.64*side,-1.,.51)
	var palm := _carrier.basis
	var wrist := shoulder
	var offset := Vector3.ZERO
	var fit := 0.
	if point.is_finite():
		var gap := .024
		var depth := .081
		var adjust := Vector3.ZERO
		if item:
			var orient := skeleton.global_basis.orthonormalized().transposed()*item.frame
			direction = orient*Vector3.FORWARD
			face = orient*(Vector3.LEFT*side)
			depth = .070
			if not item.visible:
				gap = .041
				pole.x *= 1.35
			elif i == 0 and item._key != &"lmg":
				direction = orient*Vector3(.843,-.054,-.536)
				face = orient*Vector3(.092,.995,.046)
				depth = .055
				gap = .016
				adjust = orient*Vector3(-.005,.007,.018)
				flex = Vector4(.69,.84,.87,.96)
				var lift := maxf(item.magazine_grasp,item.bolt_grasp)
				if item._key == &"rifle":
					fit = 1.-lift
					gap = .0157
					adjust = orient*Vector3(-.0053,.0073,.0186)
					flex = flex.lerp(RIFLE_FLEX[i],fit)
				direction = direction.slerp(orient*Vector3.FORWARD,lift)
				face = face.slerp(orient*Vector3.RIGHT,lift)
			elif i == 0:
				adjust = orient*Vector3(-.018,0.,-.0176)
			elif item._key == &"rifle":
				fit = 1.
				gap = .020
				flex = RIFLE_FLEX[i]
				direction = orient*Vector3(-.166,.077,-.983)
				face = orient*Vector3(-.986,.008,.167)
				adjust = orient*Vector3(.0081,-.0156,.0082)
		palm = _hand_basis(direction.normalized(),face.normalized(),inward)
		offset = Vector3.DOWN*depth + inward*gap
		wrist = skeleton.to_local(point) - palm*offset + adjust
		# Carry the front elbow in reserve. The fixed stock and the
		# magazine move the clavicles before the forearm reaches its limit.
		var extension := shoulder.distance_to(wrist)
		if _briefing > .001:
			# Keep the medial end of the clavicle high as the scapula
			# advances. A long downward reach is not a shoulder shrug.
			pole = pole.lerp(Vector3(.30*side,-1.,.72),_briefing)
			var advance := clampf(extension-.475,0.,.067)
			var motion := shoulder.direction_to(wrist)*advance
			motion.y = maxf(motion.y,-.014)
			shoulder += (shoulder.direction_to(wrist)*clampf(extension-.46,0.,.137)).lerp(motion,_briefing)
		else:
			shoulder += shoulder.direction_to(wrist)*clampf(extension-.46,0.,.137)
		if item and item.visible and item._key != &"repair" and i == 1:
			var stock := skeleton.to_local(item.to_global(item.butt))
			var socket := stock+_carrier.basis*Vector3(.095,.012,.104)
			shoulder += (socket-shoulder).limit_length(.091)*(1.-_reload)
	else:
		# Free arm swing starts at the shoulder. The forearm follows
		# with the elbow flexed, and the hand follows the forearm.
		# Let the shoulder settle under the weight of the hanging arm.
		# Rotate the clavicle around its sternum attachment, preserving length.
		var collar: Vector3 = _carrier*_rest["Clavicle"+suffix].origin
		shoulder = collar+Basis(_carrier.basis.z,-side*(.136-.09*_pace))*(shoulder-collar)
		wrist = shoulder
		var swing := side*cos(_step-.19)*_pace
		var sprint := running*_pace
		# Keep the rear swing inside shoulder extension as the runner
		# leans forward. The lower arm still folds during recovery.
		var lift := -.136-.25*sprint + (.35+.16*sprint)*swing
		var bend := .39+.19*_pace+1.01*sprint + .13*swing
		var humerus := Basis.from_euler(Vector3(lift,0.,side*(.136+.095*sprint)))
		var lower_arm := Basis.from_euler(Vector3(lift+bend,.21*side*sprint,side*.018))
		var elbow: Vector3 = humerus*Vector3.DOWN*_upper_length[i]
		var lower: Vector3 = lower_arm*Vector3.DOWN*_lower_length[i]
		wrist += elbow+lower
		pole = elbow.normalized()
		palm = lower_arm*Basis.from_euler(Vector3(-.05,-.42*side,.016*side))
		flex = flex.lerp(Vector4(.47,.59,.63,.69),sprint)
		if _at_ease > 0.:
			# Pass the pouches on the outside, then cross the hands behind
			# the belt. The inner hand settles first and leaves last.
			var phase := clampf((_at_ease-.16*i)/.84,0.,1.)
			var back := smoothstep(0.,.61,phase)
			var close := smoothstep(.34,1.,phase)
			var clasp := Vector3(-.087,1.062,.204) if i==0 else Vector3(.077,1.104,.2555)
			var reach_back := Vector3(.303*side,1.05,.207+.04*i)
			wrist = wrist.lerp(_carrier*reach_back,back).lerp(_carrier*clasp,close)
			pole = pole.lerp(_carrier.basis*Vector3(.26*side,-.84,.85),smoothstep(.0,.77,phase))
			var heading := Vector3(-side,-.44,-.06).normalized()
			var normal := Vector3(0.,.56,1.) if i==0 else Vector3(.0,-.52,1.)
			var folded := _carrier.basis*_hand_basis(heading,normal,inward)
			palm = palm.slerp(folded,smoothstep(.15,.94,phase))
			flex = flex.lerp(Vector4(.19,.28,.34,.39) if i==0 else Vector4(.10,.16,.18,.21),close)
		wrist = wrist.lerp(Vector3(.308*side,1.074,-.187),chair)
		wrist = wrist.lerp(Vector3(.468*side,1.05,.08),falling)
	# During a change of task, acquire the new grip along a bounded arc.
	# Once seated, track even a rapid traverse without rubber-banding.
	var mounted := item != null and not item.visible
	if _prev_wrist[i].is_finite() and (not mounted or not _seated_grip[i]):
		var previous: Vector3 = _prev_wrist[i]
		var from := _previous_hand[i].basis
		# Approach the contact itself. Smoothing the wrist in isolation
		# sweeps the fingers off a moving magazine as the palm turns.
		# The short return stroke of the SV-12 bolt is faster than a reach.
		var speed := 5.42 if i == 1 and item and item._key == &"sniper" else 4.86
		var angular_speed := 16.
		if _post == 11 and _briefing > .001:
			speed = 1.68
			angular_speed = 7.5
		var goal := (previous+from*offset).move_toward(wrist+palm*offset,speed*_pose_delta)
		var arc := from.get_rotation_quaternion().angle_to(palm.get_rotation_quaternion())
		if arc > .0001:
			palm = from.slerp(palm,minf(1.,angular_speed*_pose_delta/arc))
		wrist = goal-palm*offset
	if i == 0 and fit > 0.:
		var under := _rail_elbow(palm)
		shoulder = shoulder.lerp(_support_socket(shoulder,wrist,under,true),fit)
		pole = pole.normalized().lerp(under,fit)
	elif i == 0:
		_last_collar = Vector3.INF
	if _last_shoulder[i].is_finite() and not mounted:
		var old: Vector3 = _last_shoulder[i]
		shoulder = old.move_toward(shoulder,1.75*_pose_delta)
	_last_shoulder[i] = shoulder
	_seated_grip[i] = mounted and (not _prev_wrist[i].is_finite() or skeleton.to_local(point).distance_to(wrist+palm*offset)<.001)
	# Solve wrist orientation around the actual contact patch. Updating
	# just the rotation at the end of IK would let go of the handle.
	var anchor := wrist+palm*offset
	var a := _upper_length[i]
	var b := _lower_length[i]
	var ray := _hand_ray[i]
	_rifle_grip = item != null and item.visible and item._key == &"rifle"
	for iteration in 3:
		var base := super._clavicle(suffix,shoulder,wrist,a+b-.004)
		var line := base.direction_to(wrist)
		var span := clampf(base.distance_to(wrist),absf(a-b)+.001,a+b-.001)
		var along := (span*span+a*a-b*b)/(2.*span)
		var across := pole.slide(line).normalized()
		var distal := (line*(span-along)-across*sqrt(maxf(0.,a*a-along*along))).normalized()
		var forward := palm*ray
		var bend := forward.angle_to(distal)
		var limit := .64 if _rifle_grip or not item else .88
		if bend < limit+.002:
			# The operator's moving box uses the previous socket to limit
			# travel. Never reuse that stateful path.
			if not (_exchanging and _lifting_box):
				_solved_side = i
				_solved_shoulder = shoulder
				_solved_wrist = wrist
				_solved_reach = a+b-.004
			break
		palm = Basis(Quaternion(forward,forward.slerp(distal,1.-limit/bend).normalized()))*palm
		wrist = anchor-palm*offset
	_prev_wrist[i] = wrist
	_chain("Upper"+suffix,"Lower"+suffix,"Hand"+suffix,shoulder,wrist,pole,palm)
	_solved_side = -1
	var axis := Vector3(.665*side,0.,.7468).normalized()
	if detail and (_prev_flex[i] != flex or _finger_fit[i] != fit):
		_finger_fit[i] = move_toward(_finger_fit[i],fit,10.*_pose_delta)
		fit = _finger_fit[i]
		var old_flex: Vector4 = _prev_flex[i]
		if not old_flex.is_zero_approx() and flex.distance_squared_to(old_flex) > .0001:
			flex = old_flex.lerp(flex,minf(1.,_pose_delta*14.))
		for j in 4:
			var digit: String = DIGITS[j]+suffix
			_curl(digit,axis,-side*(.76*flex[j]+fit*RIFLE_KNUCKLE[i][j]))
			_curl("Pip"+digit,axis,-side*(1.12*flex[j]+fit*RIFLE_MIDDLE[i][j]))
			_curl("Tip"+digit,axis,-side*.62*flex[j])
		var thumb: Vector3 = RIFLE_THUMB[i]
		_curl("Thumb"+suffix,Vector3.UP,-side*lerpf(.54*flex.y,.64*thumb.x,fit),thumb.z*fit)
		_curl("TipThumb"+suffix,axis,-side*lerpf(.64*flex.y,.66*thumb.y,fit))
		_prev_flex[i] = flex
	if detail and i == 1 and item and item.visible and item.pad and item.right_bolt < .03 and skeleton.to_local(point).distance_to(_previous_hand[i].origin+palm*offset)<.038:
		_trigger(item.pad,palm,inward,item._pull,false)
		_prev_flex[i] = Vector4.ZERO
	if detail and i == 1:
		# Release and re-seat the index finger without snapping between
		# the curled and trigger-constrained local rotations.
		var chain := [_bones.IndexR,_bones.PipIndexR,_bones.TipIndexR]
		for j in 3:
			var rotation := skeleton.get_bone_pose_rotation(chain[j])
			if _index_pose.size() <= j:
				_index_pose.append(rotation)
				continue
			var arc := _index_pose[j].angle_to(rotation)
			if arc > _pose_delta*16.:
				rotation = _index_pose[j].slerp(rotation,16.*_pose_delta/arc)
				skeleton.set_bone_pose_rotation(chain[j],rotation)
				_prev_flex[i] = Vector4.ZERO
			_index_pose[j] = rotation
