extends "res://scripts/operator_body.gd"
## Only the garrison poses use this clock. Route motion and footstep sounds
## still belong to the director. A full cycle includes two footfalls.

var chair := 0.
var falling := 0.
var running := 0.
var sway := 0.
var stride := 1.44
var gait_twist := 0.
var gait_drop := 0.
var _occupied := false
var _walking := false
var _moving := false
var _opening := -1
var _adjust := -1
var _progress := 0.
var _contact := .56
var _previous_center := Vector3.INF
var _sampled_floor := [false,false]
var _last_boot: Array[Vector3] = [Vector3.INF,Vector3.INF]
var _last_frame: Array[Basis] = [Basis.IDENTITY,Basis.IDENTITY]


func travel(distance: float, speed: float, delta: float) -> void:
	var moving := speed > .04 and distance > .0001
	if moving and not _moving and _pace < .01:
		# Start over one supporting boot, with the other already free.
		_opening = 1-int(_step/PI)
		_step = PI*floorf(_step/PI) + (.32 if speed > 3. else .47)*PI
	_moving = moving
	running = move_toward(running,smoothstep(1.7,4.35,speed),delta*6.)
	_pace = move_toward(_pace,smoothstep(.04,.75,speed),delta*7.)
	if moving:
		stride = 2.36 if speed > 3. else 1.44
		_step = fmod(_step + TAU*distance/stride,TAU)


func _home(index: int) -> Vector3:
	var side := float(index*2-1)
	# On the move the boots pass under the hip sockets. The rear
	# foot falls back into a wider, staggered stance on stopping.
	return Vector3(side*lerpf(.155,.106,_pace),0.,.049*side*(1.-_pace))


func _balance_gait(delta: float, occupied: bool) -> void:
	var center := skeleton.global_position
	var motion := AsterArt.horizontal(center-_previous_center) if _previous_center.is_finite() else Vector3.ZERO
	var reset_contacts := _occupied or not _previous_center.is_finite() or center.distance_to(_previous_center) > 1.1
	_occupied = occupied or chair > 0. or falling > 0.
	_previous_center = center
	reset_contacts = reset_contacts or _occupied
	if reset_contacts:
		_adjust = -1
		for i in 2:
			_last_boot[i] = Vector3.INF
			_sampled_floor[i] = false
			_feet[i].swinging = false
			_ground[i] = Vector4(0.,1.,0.,0.)
	if _moving and not reset_contacts:
		_adjust = -1
		if motion.length_squared() > .000001:
			_stride = skeleton.global_basis.orthonormalized().transposed()*motion.normalized()
		# Shorten support on lateral passes and allow flight at running speed.
		_contact = minf(lerpf(.56,.295,running),.79/stride)*(1.-.39*absf(_stride.x))
	elif not reset_contacts:
		_gather_boot(delta)
	_walking = _moving and not reset_contacts
	var weight := _step - PI*_contact
	sway = -cos(weight)*_pace*(1.-.37*running)
	gait_twist = -(.089+.041*running)*cos(_step+.31)*_pace
	# Walk high over the stance leg. A runner compresses that leg under
	# load instead and reaches the highest point during suspension.
	var compression := cos(2.*weight-.26)
	gait_drop = lerpf(.032-.027*compression,.036+.042*compression,running)*_pace
	if _adjust >= 0:
		var transfer := sin(PI*_progress)
		sway += (1.-2.*_adjust)*transfer*(1.-_pace)
		gait_drop += .016*transfer


# Finish a free step first, then bring the loaded boot home. A turn in
# place uses the same alternating adjustment, with the other sole fixed.
func _gather_boot(delta: float) -> void:
	if _adjust < 0:
		var largest := .045
		for i in 2:
			if not _last_boot[i].is_finite():
				continue
			var offset := AsterArt.horizontal(skeleton.to_local(_last_boot[i])-_home(i))
			var error := offset.length() + (.6 if _feet[i].swinging else 0.)
			if absf(angle_difference(skeleton.global_rotation.y,_feet[i].heading)) > .22:
				error += .06
			if _feet[i].toe_pitch > .001 or absf(_last_frame[i].z.y) > .01 and absf(_ground[i].z) < .01:
				error += .06
			if error > largest:
				_adjust = i
				largest = error
		_progress = 0.
	if _adjust >= 0:
		var turn := absf(angle_difference(skeleton.global_rotation.y,_feet[_adjust].heading))
		_progress = minf(1.,_progress+delta*lerpf(7.5,10.,smoothstep(.2,.8,turn)))
	if _walking:
		_opening = -1
		for i in 2:
			var foot := _feet[i]
			foot.stop = Transform3D(_last_frame[i],_last_boot[i])
			foot.curl = foot.toe_pitch


func _plant(body: CharacterBody3D, index: int, detailed: bool) -> void:
	var foot := _feet[index]
	var side := float(index*2-1)
	var neutral := _home(index)
	var yaw := skeleton.global_rotation.y
	var at := neutral
	var swivel := 0.
	var settle := smoothstep(0.,1.,_progress) if index == _adjust else 0.
	var roll := 0.
	var lift := 0.
	foot.toe_pitch = 0.
	if not _last_boot[index].is_finite():
		foot.anchor = skeleton.to_global(neutral)
		foot.heading = yaw
		foot.stop = Transform3D(skeleton.global_basis.orthonormalized()*Basis(Vector3.UP,-.08*side),
				skeleton.to_global(neutral+Vector3.UP*.143))
		foot.curl = 0.
	elif _walking:
		var phase := fposmod(_step/TAU + .5*index,1.)
		var flight := clampf((phase-_contact)/(1.-_contact),0.,1.)
		var cycle := stride/Config.BODY_SCALE
		var span := cycle*_contact
		var lead := neutral + _stride*(span*.47)
		if foot.swinging and phase < _contact:
			# Recover the fraction of travel since touchdown, also at low LOD.
			if index == _opening:
				_opening = -1
			foot.anchor = skeleton.to_global(lead-_stride*(phase*cycle))
			foot.heading = yaw
		var planted := AsterArt.horizontal(skeleton.to_local(foot.anchor))
		var swing := smoothstep(0.,1.,flight)
		at = planted
		foot.swinging = phase >= _contact
		if foot.swinging:
			# Follow the old contact through release. Match zero world
			# speed at both ends without dragging the toe through the dirt.
			var drift := planted - lead + _stride*(phase*cycle)
			var edge := (1.-flight)*exp((flight-1.)*18.) - flight*exp(-flight*18.)
			at = lead + _stride*((cycle-span)*edge-span*(1.-swing))
			at += drift*(1.-smoothstep(0.,.46,flight))
			if index == _opening:
				var start := .66 if stride > 2. else .735
				var t := clampf((phase-start)/(1.-start),0.,1.)
				at = planted.lerp(lead + _stride*(cycle*(1.-phase)),smoothstep(0.,1.,t))
			lift = sin(PI*flight)*(.079+.185*running)*(1.+.45*running*cos(PI*flight))*_pace
		swivel = angle_difference(yaw,foot.heading)*(1.-swing)
		var push := smoothstep(.63*_contact,_contact,phase)*(1.-smoothstep(.06,.68,flight))
		var heel := smoothstep(.66,.93,flight) if foot.swinging else 1.-smoothstep(0.,.18*_contact,phase)
		roll = (.195*heel - (.42+.46*running)*push)*_pace
		foot.toe_pitch = minf(.42,maxf(0.,-roll))*(1.-smoothstep(.06,.37,flight))
		# Keep both knees on their own side after a sudden course change.
		at = neutral+(at-neutral).limit_length(.51)
		at.x = side*maxf(.065,at.x*side)
	else:
		at = AsterArt.horizontal(skeleton.to_local(foot.stop.origin)).lerp(neutral,settle)
		lift = .079*sin(PI*settle)
		foot.toe_pitch = foot.curl*(1.-settle)
		if settle >= 1.:
			foot.swinging = false
			foot.anchor = skeleton.to_global(neutral)
			foot.heading = yaw

	var ground := Vector4(0.,1.,0.,0.)
	if detailed and chair == 0. and falling == 0. and body.is_on_floor():
		ground = _ground[index]
		# A boot can already have an anchor from a distant pose without
		# ever sampling the deck. Reacquire support when detail returns.
		if not _sampled_floor[index] or _walking or _adjust >= 0 or absf(ground.w) > .003:
			ground = _support(body,at,index,_pose_delta)
			_sampled_floor[index] = true
	else:
		_sampled_floor[index] = false
	var up := Vector3(ground.x,ground.y,ground.z).normalized()
	var flat := Basis(Quaternion(Vector3.UP,up))*Basis(Vector3.UP,swivel-.08*side)
	var pitch_frame := Basis(Vector3.RIGHT,roll)
	# Roll on the heel at touchdown, then around the toe hinge at push-off.
	var suffix := "L" if index == 0 else "R"
	var pivot: Vector3 = _rest["Toe"+suffix].origin-_rest["Foot"+suffix].origin
	if roll > 0.:
		pivot.z += .197
	foot.ankle = at+Vector3.UP*(.143+ground.w+lift)+flat*(pivot-pitch_frame*pivot)
	foot.rotation = flat*pitch_frame
	var frame := skeleton.global_basis.orthonormalized()
	if _walking:
		# A route corner may change velocity in one tick, faster than the
		# body can turn. Limit the free boot in world space and keep the
		# actual touchdown if the remaining reach was insufficient.
		var goal := skeleton.to_global(foot.ankle)
		var bounded := _last_boot[index].move_toward(goal,(6.+6.*running)*_pose_delta)
		if bounded != goal:
			if not foot.swinging:
				foot.anchor += bounded-goal
			foot.ankle = skeleton.to_local(bounded)
	else:
		foot.rotation = (frame.transposed()*foot.stop.basis).orthonormalized().slerp(flat,settle)
		if index == _adjust:
			foot.ankle.y = lerpf(skeleton.to_local(foot.stop.origin).y,.143+ground.w,settle)+lift
		elif _adjust >= 0 and settle == 0.:
			# Braking can interrupt suspension. Land the supporting boot
			# before the second half of the gathering step.
			foot.ankle.y = lerpf(skeleton.to_local(foot.stop.origin).y,.143+ground.w,smoothstep(0.,.55,_progress))
			if _progress >= .55:
				foot.stop.origin.y = skeleton.to_global(foot.ankle).y
		if settle >= 1.:
			foot.curl = 0.
			foot.stop = Transform3D(frame*foot.rotation,skeleton.to_global(foot.ankle))
	if index == 1 and _progress >= 1.:
		_adjust = -1
	_last_boot[index] = skeleton.to_global(foot.ankle)
	_last_frame[index] = frame*foot.rotation
