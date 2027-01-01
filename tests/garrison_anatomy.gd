extends "res://tests/garrison_view.gd"
## Deterministic anatomy diagnostics for actual NPC rigs. Pass --automated
## --no-garrison --settings-file <scratch config> with --fixed-fps 60.
## Bounds are regression limits for these particular poses at 60 Hz.
## Distances are millimetres and rotations are degrees.

const Hmg := preload("res://scripts/manual_hmg.gd")
const HANDS := ["L","R"]
const WRIST_AXES := ["swing","deviation","flex","twist","lower_twist","forearm_roll"]
var _view: View
var _soldier: Routes.Soldier
var _rests: Array[Transform3D]
var _poses: Array[Transform3D]
var _old: Array[Transform3D]
var _old_step: Array[Vector3]
var _have_step := false
var _maxima := {}
var _roles := {}
var _weapons := {}
var _stage := ""
var _previous_stage := ""
var _stage_frame := 0
var _phase := 0.
var _sample_count := 0
var _stage_samples := 0
var _weapon_contacts := 0
var _bad_bones := {}


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var settings := args.find("--settings-file")
	if "--automated" not in args or "--no-garrison" not in args or settings < 0 or settings+1 >= args.size():
		printerr("Pass --automated --no-garrison --settings-file <scratch config>")
		quit(2)
		return
	AsterSettings.config_path = args[settings+1]
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	await _frames(8)
	game.hud.hide()
	_level = _routes.setup(game)
	Rest.install(game,_level.points,false)
	_camera = Camera3D.new()
	game.add_child(_camera)
	_camera.make_current()
	_camera.fov = 4.
	await physics_frame
	for slot in [3,8,9,13]:
		await _locomotion(slot)
	for slot in [2,3,4,6]:
		_personal(slot)
	for slot in 2:
		_mounted(slot)
	_workplaces()
	_check(_roles.size() == 4 and _weapons.size() == 5,"all professions and assigned items")
	_check(_sample_count > 1800,"scenario coverage")
	failures += await Close.finish(self,game)
	print("ASTER GARRISON ANATOMY samples=%d checks=%d failures=%d roles=%s items=%s" %
		[_sample_count,checks,failures,str(_roles.keys()),str(_weapons.keys())])
	quit(int(failures > 0))


func _spawn(slot: int, point: int) -> void:
	_soldier = _routes.create_body(game,_level.points[point])
	var focus: Vector3 = _level.looks[point]
	_face_point(focus)
	_view = View.new()
	_view.setup(game,_soldier,slot)
	var rig := _view.rig.skeleton
	_check(rig.get_bone_count() == 59,"slot %d imports 59 bones" % slot)
	_roles[_view.rig.role] = true
	_rests.clear()
	_old.clear()
	_old_step.clear()
	_have_step = false
	_bad_bones.clear()
	_previous_stage = ""
	for bone in rig.get_bone_count():
		_rests.append(rig.get_bone_global_rest(bone))


func _finish() -> void:
	_soldier.free()
	_view = null


func _face_point(point: Vector3) -> void:
	var at := Vector3(point.x,_soldier.global_position.y,point.z)
	if not _soldier.global_position.is_equal_approx(at):
		_soldier.look_at(at)


func _start(stage: String) -> void:
	_stage = stage
	_stage_frame = 0
	_stage_samples = 0
	_weapon_contacts = 0
	_maxima.clear()


func _end() -> void:
	_check(_stage_samples > 0,_stage+" has samples")
	# Verify the skinned chain including auxiliary joints, not just IK targets.
	# Crossing the angle cut must never flip a finger for one frame.
	var limits := {"link_length_delta_mm":.1,"parent_tip_gap_mm":.1,"step_deg":48.,
		"elbow_L":145.,"elbow_R":145.,"knee_L":149.,"knee_R":149.,
		"forearm_to_middle_L":52.,"forearm_to_middle_R":52.,
		"wrist_twist_L":38.,"wrist_twist_R":38.,
		"socket_error_after_250ms_L":1.,"socket_error_after_250ms_R":1.}
	for key in limits:
		if _maxima.has(key):
			_check(absf(_maxima[key][0]) <= limits[key],"%s %s %s" % [_stage,key,_maxima[key]])
	var fields := PackedStringArray()
	for key in _maxima:
		var record: Array = _maxima[key]
		fields.append("%s=%.3f@%d:%s" % [key,record[0],record[1],record[2]])
	print("PROBE %s (%d samples, %d weapon palm samples) %s" %
		[_stage,_stage_samples,_weapon_contacts," ".join(fields)])


func _observe(key: String, value: float, detail := "") -> void:
	if not _maxima.has(key) or absf(value) > absf(_maxima[key][0]):
		_maxima[key] = [value,_stage_frame,detail]


func _capture_pose(activity: StringName, target: Vector3, speed: float, phase: float) -> void:
	_focus(_soldier,Vector3(.62,.85,1.9))
	_view.tick(TICK,activity,target,speed,phase)
	_check(_view.pixels > 165. and _view._elapsed == 0.,_stage+" near-detail sample")
	_phase = phase
	_capture_bones(target)
	_sample_count += 1
	_stage_samples += 1
	_stage_frame += 1
	_previous_stage = _stage


func _bone(key: String) -> int:
	return _view.rig._bones[key]


func _deformation(index: int) -> Basis:
	return _poses[index].basis.orthonormalized()*_rests[index].basis.orthonormalized().transposed()


func _capture_bones(target: Vector3) -> void:
	var rig := _view.rig.skeleton
	rig.force_update_all_bone_transforms()
	_poses.resize(rig.get_bone_count())
	var model := _soldier.global_transform.affine_inverse()*rig.global_transform
	var current: Array[Transform3D] = []
	var steps: Array[Vector3] = []
	var identity := Quaternion.IDENTITY
	var mm := rig.global_basis.x.length()*1000.
	for i in rig.get_bone_count():
		var pose := rig.get_bone_global_pose(i)
		_poses[i] = pose
		var name := String(rig.get_bone_name(i))
		if not pose.is_finite() or pose.basis.determinant() < .001:
			if not _bad_bones.has(name):
				_check(false,_stage+" invalid bone "+name)
				_bad_bones[name] = true
		current.append(model*pose)
		if _old.is_empty() or not current[i].is_finite() or not _old[i].is_finite():
			steps.append(Vector3.ZERO)
			continue
		var step := current[i].origin-_old[i].origin
		steps.append(step)
		var transition := name+"<"+_previous_stage
		var before := _old[i].basis.orthonormalized().get_rotation_quaternion()
		var now := current[i].basis.orthonormalized().get_rotation_quaternion()
		_observe("step_mm",step.length()*1000.,transition)
		var turn := rad_to_deg(before.angle_to(now))
		_observe("step_deg",turn,transition)
		if name in ["HandL","HandR","LowerL","LowerR","FootL","FootR","Pelvis","Head"]:
			_observe("major_step_mm",step.length()*1000.,transition)
			_observe("major_step_deg",turn,transition)
		if _have_step:
			# Three-sample change in displacement in the body frame.
			_observe("step_change_mm",(step-_old_step[i]).length()*1000.,transition)
	for i in rig.get_bone_count():
		var p := rig.get_bone_parent(i)
		if p < 0 or not _poses[i].is_finite() or not _poses[p].is_finite():
			continue
		var name := String(rig.get_bone_name(i))
		var rest := _rests[i].origin-_rests[p].origin
		var link := _poses[i].origin-_poses[p].origin
		var parent_rotation := _deformation(p)
		_observe("link_length_delta_mm",absf(link.length()-rest.length())*mm,name)
		_observe("parent_tip_gap_mm",(link-parent_rotation*rest).length()*mm,name)
		var local := (parent_rotation.transposed()*_deformation(i)).get_rotation_quaternion()
		_observe("joint_deg",rad_to_deg(identity.angle_to(local)),name)
	for side in HANDS:
		_joints(side)
	_contacts(rig)
	_work_contact(rig,target)
	_have_step = not _old.is_empty()
	_old_step = steps
	_old = current


func _twist(rotation: Quaternion, axis: Vector3) -> float:
	var projected := Vector3(rotation.x,rotation.y,rotation.z).dot(axis)
	return wrapf(2.*atan2(projected,rotation.w),-PI,PI)


func _joints(side: String) -> void:
	var upper := _bone("Upper"+side)
	var lower := _bone("Lower"+side)
	var roll := _bone("ForearmRoll"+side)
	var hand := _bone("Hand"+side)
	var middle := _bone("Middle"+side)
	var thigh := _bone("Thigh"+side)
	var shin := _bone("Shin"+side)
	var foot := _bone("Foot"+side)
	_observe("elbow_"+side,rad_to_deg(_bend(upper,lower,hand)))
	_observe("knee_"+side,rad_to_deg(_bend(thigh,shin,foot)))
	# Bind-derived longitudinal axis; compare deformation frames with each
	# bone's import rotation removed. Project the middle ray to define a
	# transverse deviation axis and use the palm plane for signed components.
	var axis := _rests[lower].origin.direction_to(_rests[hand].origin)
	var index := _rests[hand].origin.direction_to(_rests[_bone("Index"+side)].origin)
	var little := _rests[hand].origin.direction_to(_rests[_bone("Little"+side)].origin)
	var palm_normal := index.cross(little).normalized()
	var dorsal := palm_normal.slide(axis).normalized()
	var lateral := axis.cross(dorsal).normalized()
	var distal := _deformation(roll)
	var palm := _deformation(hand)
	var relative := (distal.transposed()*palm).get_rotation_quaternion()
	var moved_axis := relative*axis
	var values := [
		rad_to_deg(axis.angle_to(moved_axis)),
		rad_to_deg(atan2(moved_axis.dot(lateral),moved_axis.dot(axis))),
		rad_to_deg(atan2(moved_axis.dot(dorsal),moved_axis.dot(axis))),
		rad_to_deg(_twist(relative,axis)),
		rad_to_deg(_twist((_deformation(lower).transposed()*palm).get_rotation_quaternion(),axis)),
		rad_to_deg(_twist((_deformation(lower).transposed()*distal).get_rotation_quaternion(),axis)),
	]
	for i in WRIST_AXES.size():
		_observe("wrist_"+WRIST_AXES[i]+"_"+side,values[i],"p=%.3f" % _phase)
	if not _old.is_empty():
		var previous := _old[roll].basis.orthonormalized().transposed()*_old[hand].basis.orthonormalized()
		var current := _poses[roll].basis.orthonormalized().transposed()*_poses[hand].basis.orthonormalized()
		_observe("wrist_step_deg_"+side,rad_to_deg(previous.get_rotation_quaternion().angle_to(current.get_rotation_quaternion())),_previous_stage)
	var forearm := _poses[lower].origin.direction_to(_poses[hand].origin)
	var palm_ray := _poses[hand].origin.direction_to(_poses[middle].origin)
	_observe("forearm_to_middle_"+side,rad_to_deg(forearm.angle_to(palm_ray)))


func _bend(first: int, joint: int, last: int) -> float:
	return (_poses[joint].origin-_poses[first].origin).angle_to(_poses[last].origin-_poses[joint].origin)


func _contacts(rig: Skeleton3D) -> void:
	var item := _view.weapon
	if item == null or _view.rig.chair > .01 or _view._last in [&"dead",&"bed"]:
		return
	for i in 2:
		if not item.contact[i].is_finite() or (_view._last == &"supply" and i == 0):
			continue
		var hand := _bone("Hand"+HANDS[i])
		var inward := Vector3(-.7468*(2*i-1),0.,.665).normalized()
		var depth := .070
		var gap := .024
		var correction := Vector3.ZERO
		if not item.visible:
			gap = .041
		elif i == 0 and item._key != &"lmg":
			depth = .055
			gap = .016
			correction = Vector3(-.005,.007,.018)
			if item._key == &"rifle":
				gap = .0157
				correction = Vector3(-.0053,.0073,.0186)
		elif i == 0:
			correction = Vector3(-.018,0.,-.0176)
		elif item._key == &"rifle":
			gap = .020
			correction = Vector3(.0081,-.0156,.0082)
		var palm := rig.to_global(_poses[hand].origin+_deformation(hand)*(Vector3.DOWN*depth+inward*gap))
		# Compare the raw palm anchor and the authored offset-corrected socket.
		var socket := palm-rig.global_basis*(rig.global_basis.orthonormalized().transposed()*item.frame*correction)
		var detail := "p=%.3f,g=%s" % [_phase,_grasp(item,i)]
		_observe("palm_anchor_mm_"+HANDS[i],palm.distance_to(item.contact[i])*1000.,detail)
		var error := socket.distance_to(item.contact[i])*1000.
		_observe("socket_error_mm_"+HANDS[i],error,detail)
		if _stage_frame >= 15:
			_observe("socket_error_after_250ms_"+HANDS[i],error,detail)
		_weapon_contacts += 1


func _grasp(item: View.Weapon, side: int) -> String:
	if not item.visible:
		return "cassette/belt" if side == 0 and _phase > .02 and _phase < .94 and item.mount.reload_left > 0. else "handle"
	if side == 1:
		return "bolt" if item.right_bolt > .05 else "trigger"
	if item.feed_grasp > .05:
		return "belt"
	if item.cover_grasp > .05:
		return "cover"
	if item.magazine_grasp > .05:
		return "magazine"
	return "foregrip"


func _work_contact(rig: Skeleton3D, target: Vector3) -> void:
	var activity := _view._last
	for i in 2:
		var side := float(2*i-1)
		var point := Vector3.INF
		var clock: float = _view._clock
		var label := String(activity)
		if _view.crate and activity in [&"carry",&"work"]:
			var frame := _view.crate.global_basis.orthonormalized()
			var center := _view.crate.global_position-frame*_view._crate_offset
			# Check the palm marker behind the glove surface, once the
			# initial reach is complete. The right hand lifts to check the lid.
			if activity == &"carry" or (_phase > .6 and (i == 0 or _phase <= .85 or _phase >= 3.11)):
				point = center+frame*Vector3(side*(View.CRATE.x*.5+.027),-.015,.035)
				label = "crate"
		elif activity == &"heal":
			var pulse := .5+.5*cos(clock*4.4)
			var shift := .08*sin(clock*1.7)
			point = target+_soldier.global_basis*Vector3(.088*side+shift,.045+.087*pulse if i else .035,.18 if i else .24)
		elif activity == &"supply" and i == 0:
			point = target.lerp(_soldier.to_global(Vector3(-.14,1.088,-.238)),.5+.5*sin(clock*4.7))
		if point.is_finite():
			var hand := _bone("Hand"+HANDS[i])
			var inward := Vector3(-.7468*side,0.,.665).normalized()
			var palm := rig.to_global(_poses[hand].origin+_deformation(hand)*(Vector3.DOWN*.081+inward*.024))
			_observe(label+"_palm_mm_"+HANDS[i],palm.distance_to(point)*1000.,"p=%.3f" % _phase)


func _segment(label: String, activity: StringName, target: Vector3, count: int, speed := 0.) -> void:
	_start(label)
	for i in count:
		_capture_pose(activity,target,speed,i*TICK)
	_end()


func _locomotion(slot: int) -> void:
	_spawn(slot,120)
	var route := _soldier.global_position
	var target := route+Vector3.RIGHT*10.
	_face_point(target)
	_segment("%s/free-idle" % _view.rig.role,&"watch",target,36)
	var run: float = game.balance.player_speed*.84
	for pace: Vector2 in [Vector2(1.24,53),Vector2(run,65),Vector2(0.,24)]:
		var last := _soldier.global_position
		var name := "walk" if pace.x < 2. else "run"
		_start("%s/%s" % [_view.rig.role,"brake" if pace.x == 0. else name])
		var floor_samples := 0
		for i in int(pace.y):
			await physics_frame
			var before := _soldier.global_position
			_routes.move(_soldier,target,pace.x,TICK)
			var speed := AsterArt.horizontal(_soldier.global_position-before).length()/TICK
			_capture_pose(&"walk" if pace.x > 0. else &"shelter",target,speed,i*TICK)
			floor_samples += int(_soldier.is_on_floor())
		var distance := AsterArt.horizontal(_soldier.global_position-last).length()
		_check(pace.x == 0. or distance > pace.x*pace.y*TICK*.8,_stage+" route advances")
		_check(floor_samples > pace.y*.8,_stage+" grounded route")
		print("ROUTE ",_stage," metres=",distance," grounded=",floor_samples)
		_end()
	_finish()


func _alternate_aim(focus: Vector3, count: int, label: String) -> void:
	_start(label)
	var sniper := _view.weapon._kind == Catalog.Kind.SNIPER
	var interval := 31
	if sniper:
		# A forced shot halfway through the bolt stroke snaps the test
		# socket back to the trigger while the hand is still on the handle.
		interval = ceili(1. / (TICK*Catalog.SNIPER_RATE))
		count = 2*interval
	for i in count:
		var shake := sin(i*TICK*TAU)
		var target := focus + Vector3(8.*shake,4.*cos(i*TICK*TAU),0.)
		if i % interval == 0:
			_view.fire()
		_capture_pose(&"fire",target,0.,i*TICK)
		if sniper:
			var tick := i%interval+1
			if tick == ceili(Catalog.SNIPER_LIFT/TICK) or tick == ceili(Catalog.SNIPER_FEED/TICK):
				_check(is_equal_approx(_view.weapon.right_bolt,1.),label+" grips moving bolt")
			if tick == interval:
				_check(is_zero_approx(_view.weapon.right_bolt),label+" returns to trigger")
	_end()


func _personal(slot: int) -> void:
	_spawn(slot,slot)
	var item := _view.weapon
	_weapons[item._key] = true
	var focus: Vector3 = _level.looks[slot]
	var label := "%s-%d" % [item._key,slot]
	_segment(label+"/ready",&"watch",focus,42)
	var supported := item.bipod != null
	_check(not supported or item.bipod.root.visible,label+" physical rest engaged")
	_alternate_aim(focus+Vector3(0.,0.,24.),96,label+"/shoulder-aim-recoil")
	var frames := ceili(Catalog.reload_duration(item._kind,game.balance)/TICK)
	_start(label+"/reload")
	for i in frames+1:
		_capture_pose(&"reload",focus,0.,float(i)/frames)
	_check(_weapon_contacts == 2*(frames+1),label+" two reload contact channels")
	_end()
	_segment(label+"/return-aim",&"fire",focus,28)
	_start(label+"/disengage")
	for i in 32:
		_soldier.global_position += _soldier.global_basis.z*TICK*1.24
		_capture_pose(&"walk",focus,1.24,i*TICK)
	_check(not supported or not item.bipod.root.visible,label+" rest disengaged")
	_end()
	if supported:
		_alternate_aim(_soldier.to_global(Vector3(0.,1.4,-20.)),64,label+"/off-rest-aim")
	_finish()


func _mounted(slot: int) -> void:
	_spawn(slot,slot)
	var gun := _view.weapon.mount as Hmg
	_weapons[&"hmg"] = true
	_weapons[_view.weapon._key] = true
	gun.assigned = true
	var id := 40+slot
	_check(gun.take_crew(id),"HMG crew lease %d" % slot)
	_soldier.global_basis = gun.global_basis
	_soldier.global_position = gun.crew_spot()
	var label := "hmg-%d" % slot
	var focus: Vector3 = _level.looks[slot]
	_segment(label+"/approach",&"watch",focus,24)
	_start(label+"/traverse-recoil")
	var accepted := 0
	for i in 160:
		var t := i*TICK
		var yaw := deg_to_rad((Hmg.Config.HMG_YAW-.01)*sin(t*TAU*.39))
		var pitch := deg_to_rad((Hmg.Config.HMG_UP-.01)*sin(t*TAU*.51))
		pitch = maxf(pitch,deg_to_rad(.01-Hmg.Config.HMG_DOWN))
		var aim := gun.global_basis*Basis.from_euler(Vector3(pitch,yaw,0.))
		accepted += int(gun.crew_aim(-aim.z,_soldier))
		gun._stroke = (i%6)/5.
		gun._animate()
		_capture_pose(&"gun",focus,0.,t)
	_check(accepted > 0 and _weapon_contacts == 320,label+" traverse and contact coverage")
	print("MOUNT ",label," traverse accepted=",accepted,"/160")
	_end()
	_start(label+"/centre")
	var angles := Vector2(gun.fork.rotation.y,gun.cradle.rotation.x)
	for i in 45:
		var t := smoothstep(0.,1.,float(i)/44)
		var aim := gun.global_basis*Basis.from_euler(Vector3(angles.y,angles.x,0.)*(1.-t))
		gun.crew_aim(-aim.z,_soldier)
		gun._stroke = 1.
		gun._animate()
		_capture_pose(&"gun",focus,0.,i*TICK)
	_check(absf(gun.fork.rotation.y) < .001 and absf(gun.cradle.rotation.x) < .001,label+" return to centre")
	_end()
	_start(label+"/belt")
	gun._stroke = 1.
	var frames := ceili(Hmg.Config.HMG_RELOAD/TICK)
	for i in frames+1:
		var progress := float(i)/frames
		gun.reload_left = (1.-progress)*Hmg.Config.HMG_RELOAD
		gun._animate()
		_capture_pose(&"gun",focus,0.,progress)
	_end()
	gun.release_crew()
	gun.assigned = false
	_segment(label+"/release",&"watch",focus,26)
	_finish()
	_spawn(slot,Routes.FIX+slot)
	focus = _level.looks[Routes.FIX+slot]
	_segment(label+"/repair-prep",&"watch",focus,26)
	_segment(label+"/repair",&"repair",focus,72)
	_segment(label+"/tool-away",&"watch",focus,32)
	_finish()


func _workplaces() -> void:
	for slot in [8,9,10,11,12,13,14,18]:
		_spawn(slot,slot)
		var focus: Vector3 = _level.looks[slot]
		var label := "post-%02d-%s" % [slot,_view.rig.role]
		_segment(label+"/idle",&"watch",focus,27)
		_segment(label+"/work",&"work",focus,246 if slot == 8 else 106)
		if slot == 8:
			_check(_view._held,"keeper lifts crate")
			var shelf: Vector3 = _level.points[119]
			_start(label+"/carry")
			var direction := _soldier.global_position.direction_to(shelf)
			for i in ceili(_soldier.global_position.distance_to(shelf)/1.24/TICK):
				_soldier.rotation.y = rotate_toward(_soldier.rotation.y,atan2(-direction.x,-direction.z),7.*TICK)
				_soldier.global_position = _soldier.global_position.move_toward(shelf,TICK*1.24)
				_capture_pose(&"carry",shelf,1.24,i*TICK)
			_end()
			focus = _level.looks[119]
			_start(label+"/set-down")
			for i in 94:
				_soldier.rotation.y = rotate_toward(_soldier.rotation.y,-PI*.5,7.*TICK)
				_capture_pose(&"work",focus,0.,i*TICK)
			_check(not _view._held,"keeper sets down crate")
			_end()
		_segment(label+"/leave",&"shelter",focus,60)
		_finish()
	for pair: Vector2i in [Vector2i(9,80),Vector2i(18,84)]:
		_spawn(pair.x,pair.y)
		var focus: Vector3 = _level.looks[pair.y]
		var label := "medic/aid-%d" % pair.y
		_segment(label+"-ready",&"watch",focus,26)
		_segment(label+"-heal",&"heal",focus,86)
		_segment(label+"-leave",&"shelter",focus,32)
		_finish()
	_spawn(3,Routes.ISSUE)
	var depot: Vector3 = _level.looks[Routes.ISSUE]
	_segment("operator/supply",&"supply",depot,90)
	_finish()
	_spawn(9,60)
	var bed: Vector3 = _level.beds[0]
	_segment("medic/bed-entry",&"bed",bed,85)
	_segment("medic/bed-exit",&"watch",depot,70)
	_segment("medic/fall",&"dead",depot,65)
	_finish()
