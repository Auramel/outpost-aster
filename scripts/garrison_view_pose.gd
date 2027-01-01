extends "res://scripts/operator_body.gd"
## Shares KZ-05 bind space, clavicles, two-link IK, twist bones and fingers.
## No CharacterBody simulation or player input. Coordinates below are in rig units.

const Weapon := preload("res://scripts/garrison_view_weapon.gd")
const ROOT := "res://assets/art/models/canyon23/garrison/%s.glb"
var role: StringName
var chair := 0.
var falling := 0.
var reach := 0.
var running := 0.
var pitch := 0.
var breath := 0.
var sway := 0.
var transfer := 0.
var seated := 0.
var stride := 1.44
var _face := Basis.IDENTITY
var _prev_wrist := [Vector3.INF,Vector3.INF]
var _prev_flex := [Vector4.ZERO,Vector4.ZERO]


func bind(body: CharacterBody3D, slot: int) -> void:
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
	# Officer and medic have unprinted, purpose-coloured shell panels.
	# The normal player dye would sample a missing camouflage map here.
	if role != &"officer":
		var key := StringName("_garrison_" + String(role))
		if not host.has_meta(key):
			_desert(model)
			var finishes: Array[Material] = []
			for i in uniform.mesh.get_surface_count():
				var material := uniform.get_surface_override_material(i)
				if role == &"medic" and uniform.mesh.surface_get_material(i).resource_name in ["OA_shell_camo","sand","sand_dark"]:
					material = null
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
	_step = PI*float(slot%2)


func travel(distance: float, speed: float, delta: float) -> void:
	running = smoothstep(1.7,4.35,speed)
	stride = 2.36 if speed > 3. else 1.44
	_step = fmod(_step + TAU*distance/stride,TAU)
	_pace = move_toward(_pace,smoothstep(.04,.75,speed),delta*7.)


func _plant(body: CharacterBody3D, index: int, detailed: bool) -> void:
	var side := float(index*2-1)
	var foot := _feet[index]
	var phase := fposmod(_step/TAU + .5*index,1.)
	var contact_end := lerpf(.52,.30,running)
	var flight := smoothstep(contact_end,1.,phase)
	var height := sin(PI*flight)
	var neutral := Vector3(side*.178,0.,.042*side)
	var reach_forward := .5*stride*contact_end/Config.BODY_SCALE
	var at := neutral + Vector3.FORWARD*(2.*flight-1.)*reach_forward*_pace
	var swing := phase >= contact_end and _pace > .01
	if swing:
		foot.anchor = Vector3.INF
	elif _pace > .01:
		if not foot.anchor.is_finite():
			foot.anchor = skeleton.to_global(neutral + Vector3.FORWARD * reach_forward * _pace)
		var planted := skeleton.to_local(foot.anchor)
		planted.y = 0.
		# A sharp change of heading can invalidate a plant before toe-off.
		at = neutral + (planted-neutral).limit_length(.51)*_pace
	else:
		foot.anchor = Vector3.INF
	var support_height := 0.
	var up := Vector3.UP
	if detailed and chair == 0. and falling == 0. and body.is_on_floor():
		var ground: Vector4 = _ground[index]
		if _pace > .01 or absf(ground.w) > .003:
			ground = _support(body,at,index,_pose_delta)
		support_height = ground.w
		up = Vector3(ground.x,ground.y,ground.z).normalized()
	var push := smoothstep(.72*contact_end,contact_end,phase)*(1.-smoothstep(contact_end,.79,phase))*_pace
	var tilt := -.40*push + .12*height*_pace
	var lifted := .143 + support_height + (height*(.128 + .115*running) + .043*push)*_pace
	foot.ankle = Vector3(at.x,lifted,at.z)
	foot.rotation = Basis(Quaternion(Vector3.UP,up))*Basis.from_euler(Vector3(tilt,-.08*side,0.))
	foot.toe_pitch = .39*push


func solve(body: CharacterBody3D, activity: StringName, target: Vector3, time: float, delta: float, close: bool, armed: bool) -> void:
	_pose_delta = delta
	var work := activity in [&"work",&"inspect",&"supply",&"heal",&"carry",&"gun"]
	var aiming := activity in [&"fire",&"repair"]
	var ease := 1.-exp(-delta*12.)
	reach = lerpf(reach,1. if work else 0.,ease)
	var look := skeleton.to_local(target) if target.is_finite() else Vector3(0.,1.61,-3.)
	look -= Vector3(0.,1.56-.48*seated,0.)
	var glance := .22*sin(.74*time)+.078*sin(1.73*time)
	var yaw := clampf(atan2(-look.x,-look.z),-.85,.85)
	var nod := clampf(atan2(look.y,Vector2(look.x,look.z).length()),-.73,.68)
	if activity in [&"walk",&"watch",&"shelter",&"carry"]:
		yaw = glance
		nod = -.17 if activity == &"carry" else -.042 + .047*sin(time*.95)
	elif activity in [&"bed",&"dead"]:
		nod = -.13
		yaw = .07*sin(.57*time)
	elif activity == &"reload":
		yaw = .13
		nod = -.52
	elif activity == &"work":
		yaw += glance*.48
	pitch = lerpf(pitch,nod,ease)
	breath = sin(time*2.08)*(1.-falling)
	sway = cos(_step-.65)*_pace
	var load := (.5 + .5*cos(2.*_step-.75))*_pace
	var shift := .022*sin(time*1.1)*(1.-_pace)
	var twist := -.095*cos(_step+.35)*_pace
	var hip := Basis.from_euler(Vector3(-.09*_pace,twist,.038*sway))
	var pelvis := Vector3(.032*sway+shift,.969-.057*load,.023*reach)
	pelvis.y -= .048*reach + .29*transfer
	pelvis = pelvis.lerp(Vector3(shift*.3,.49,0.),seated)
	var lean := -.11*_pace -.17*running
	if armed:
		lean -= .135
	if activity == &"heal":
		lean -= .64
	elif activity == &"gun":
		lean -= .34
	elif activity == &"reload":
		lean -= .21
	else:
		lean -= .28*reach + .42*transfer - .10*seated
	if aiming:
		lean += .30*pitch
	var bank := .038*sway + .064*transfer
	var coat := -.205 if armed else .083*yaw
	var chest := Basis.from_euler(Vector3(lean+.013*breath,coat-twist,bank))
	var rest := maxf(chair,falling)
	var fold := sin(PI*rest)
	chest = chest.slerp(Basis.IDENTITY,rest)
	chest *= Basis(Vector3.RIGHT,-.49*fold)
	hip = hip.slerp(Basis.IDENTITY,rest)
	pelvis = pelvis.lerp(Vector3(0.,1.,0.),rest)
	for i in 2:
		_plant(body,i,close)
		var foot := _feet[i]
		var side := float(2*i-1)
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
	var focus_roll := -.12 if aiming else -.018*sway
	_face = _face.slerp(Basis.from_euler(Vector3(pitch,yaw,focus_roll+.24*falling)),ease)
	var neck := chest.slerp(_face,.4)
	var atlas := chest.slerp(_face,.74)
	var cervical: Vector3 = _carrier * _rest.Neck.origin
	var pivot: Vector3 = cervical + neck*(_rest.Atlas.origin-_rest.Neck.origin)
	_pose("Neck",cervical,neck)
	_pose("Atlas",pivot,atlas)
	_pose("Head",pivot + atlas*(_rest.Head.origin-_rest.Atlas.origin),_face)
	for i in 2:
		var suffix := "L" if i == 0 else "R"
		var foot := _feet[i]
		var base: Vector3 = pelvis + hip*(_rest["Thigh"+suffix].origin - _rest.Pelvis.origin)
		var pole := Vector3(.16*(2*i-1),0.,-1.)
		_chain("Thigh"+suffix,"Shin"+suffix,"Foot"+suffix,base,foot.ankle,pole,foot.rotation)
		var ankle := skeleton.get_bone_global_pose(_bones["Foot"+suffix]).origin
		var lever: Vector3 = _rest["Toe"+suffix].origin - _rest["Foot"+suffix].origin
		_pose("Toe"+suffix,ankle+foot.rotation*lever,foot.rotation*Basis(Vector3.RIGHT,foot.toe_pitch))


func hand(i: int, point: Vector3, direction: Vector3, face: Vector3, flex: Vector4, detail: bool, item: Weapon = null) -> void:
	var suffix := "L" if i == 0 else "R"
	var side := float(2*i-1)
	var inward := Vector3(-.7468*side,0.,.665).normalized()
	var shoulder: Vector3 = _carrier*_rest["Upper"+suffix].origin
	var pole := Vector3(.64*side,-1.,.51)
	var palm := _carrier.basis
	var swing := side*cos(_step)*_pace
	var wrist := shoulder + Vector3(side*.085,-.496+.12*absf(swing),-.106+.32*swing)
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
			elif i == 0 and item._key != &"lmg":
				direction = orient*Vector3(.843,-.054,-.536)
				face = orient*Vector3(.092,.995,.046)
				depth = .055
				gap = .016
				adjust = orient*Vector3(-.005,.007,.018)
				flex = Vector4(.69,.84,.87,.96)
				var lift := maxf(item.magazine_grasp,item.bolt_grasp)
				direction = direction.slerp(orient*Vector3.FORWARD,lift)
				face = face.slerp(orient*Vector3.RIGHT,lift)
			elif i == 0:
				adjust = orient*Vector3(-.018,0.,-.0176)
			elif item._key == &"rifle":
				direction = orient*Vector3(-.166,.077,-.983)
				face = orient*Vector3(-.986,.008,.167)
				adjust = orient*Vector3(.0081,-.0156,.0082)
		palm = _hand_basis(direction.normalized(),face.normalized(),inward)
		wrist = skeleton.to_local(point) - palm*(Vector3.DOWN*depth + inward*gap) + adjust
	else:
		palm *= Basis.from_euler(Vector3(.18-.39*swing,0.,.066*side))
		wrist = wrist.lerp(Vector3(.308*side,1.074,-.187),chair)
		wrist = wrist.lerp(Vector3(.468*side,1.05,.08),falling)
	# Limit travel across the plate on task changes and aborted reloads.
	if _prev_wrist[i].is_finite():
		var previous: Vector3 = _prev_wrist[i]
		wrist = previous.move_toward(wrist,4.86*_pose_delta)
		var from := _previous_hand[i].basis
		var arc := from.get_rotation_quaternion().angle_to(palm.get_rotation_quaternion())
		if arc > .0001:
			palm = from.slerp(palm,minf(1.,16.*_pose_delta/arc))
	_prev_wrist[i] = wrist
	_chain("Upper"+suffix,"Lower"+suffix,"Hand"+suffix,shoulder,wrist,pole,palm)
	var axis := Vector3(.665*side,0.,.7468).normalized()
	if detail and _prev_flex[i] != flex:
		for j in 4:
			var digit: String = DIGITS[j]+suffix
			_curl(digit,axis,-side*.76*flex[j])
			_curl("Pip"+digit,axis,-side*1.12*flex[j])
			_curl("Tip"+digit,axis,-side*.62*flex[j])
		_curl("Thumb"+suffix,Vector3.UP,-.54*side*flex.y)
		_curl("TipThumb"+suffix,axis,-.64*side*flex.y)
		_prev_flex[i] = flex
	if detail and i == 1 and item and item.visible and item.pad and item.right_bolt < .03:
		_trigger(item.pad,palm,inward,item._pull,false)
		_prev_flex[i] = Vector4.ZERO
