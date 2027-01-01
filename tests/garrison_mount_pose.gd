extends "res://tests/garrison_view.gd"
# Same arguments as garrison_view. Exercise both real posts, including
# contact at the palm, instead of checking only the weapon's grip markers.

const Mount := preload("res://scripts/manual_hmg.gd")


func _bone(view: View, key: String) -> Vector3:
	var skeleton := view.rig.skeleton
	return skeleton.to_global(skeleton.get_bone_global_pose(view.rig._bones[key]).origin)


func _error(view: View, index: int) -> float:
	var key := "HandL" if index == 0 else "HandR"
	var side := float(2*index-1)
	var skeleton := view.rig.skeleton
	var wrist := skeleton.get_bone_global_pose(view.rig._bones[key])
	var rest: Transform3D = view.rig._rest[key]
	var palm := wrist.basis*rest.basis.transposed()
	var inward := Vector3(-.7468*side,0.,.665).normalized()
	var at := skeleton.to_global(wrist.origin+palm*(Vector3.DOWN*.07+inward*.041))
	return at.distance_to(view.weapon.contact[index])


func _post(slot: int) -> void:
	if slot > 1:
		return
	var gun := player.emplacements[slot*3] as Mount
	var body := _routes.create_body(game,_level.points[slot])
	body.global_basis = gun.global_basis
	var view := View.new()
	view.setup(game,body,slot)
	var label := "station-%d" % slot
	gun.assigned = true
	_check(gun.take_crew(32+slot),label+" lease")
	_camera.fov = 6. if DisplayServer.get_name() == "headless" else 61.
	_frame_world(gun.to_global(Vector3(2.16,1.58,2.54)),gun.to_global(Vector3(0.,.90,1.07)))
	var max_error := 0.
	var max_offset := 0.
	var supported := true
	var stepped := 0
	var sweep := Vector2.ZERO
	var low := INF
	var high := -INF
	var initial := Vector3.ZERO
	var displaced := 0.
	var limit := int(Mount.Config.HMG_YAW)
	var elevation := Vector2.ZERO
	var end := limit*4 + int(Mount.Config.HMG_DOWN + Mount.Config.HMG_UP)
	for i in end+1:
		var yaw := float(i if i <= limit else (2*limit-i if i <= 3*limit else mini(i-4*limit,0)))
		# Approach the stops from the inside to avoid testing float rounding.
		yaw = clampf(yaw,.001-limit,limit-.001)
		var pitch := 4. if i <= 3*limit else clampf(float(i-3*limit),0.,Mount.Config.HMG_UP-.001)
		if i >= 4*limit:
			pitch = maxf(.001-Mount.Config.HMG_DOWN,Mount.Config.HMG_UP-.001-(i-4*limit))
		var aim := gun.global_basis*Basis.from_euler(Vector3(deg_to_rad(pitch),deg_to_rad(yaw),0.))
		var before := body.global_position
		var previous := gun.cradle.global_transform
		if not gun.crew_aim(-aim.z,body):
			_check(body.global_position==before and gun.cradle.global_transform.is_equal_approx(previous),label+" blocked turn is atomic")
		gun._stroke = (i%6)/5.
		gun._animate()
		elevation.x = minf(elevation.x,rad_to_deg(gun.cradle.rotation.x))
		elevation.y = maxf(elevation.y,rad_to_deg(gun.cradle.rotation.x))
		# Deliberately keep the previous static focus as in a lost lock.
		view.tick(TICK,&"gun",_level.looks[slot],0.,i*TICK)
		sweep.x = minf(sweep.x,rad_to_deg(gun.fork.rotation.y))
		sweep.y = maxf(sweep.y,rad_to_deg(gun.fork.rotation.y))
		max_offset = maxf(max_offset,body.global_position.distance_to(gun.crew_spot()))
		max_error = maxf(max_error,maxf(_error(view,0),_error(view,1)))
		var pelvis := _bone(view,"Pelvis")
		var height := pelvis.y-body.global_position.y
		low = minf(low,height)
		high = maxf(high,height)
		if i == 0:
			initial = pelvis
		displaced = maxf(displaced,AsterArt.horizontal(pelvis-initial).length())
		var left := _bone(view,"FootL").y-body.global_position.y
		var right := _bone(view,"FootR").y-body.global_position.y
		supported = supported and absf(minf(left,right)-.143*Mount.Config.BODY_SCALE) < .008
		if left > .163:
			stepped |= 1
		if right > .163:
			stepped |= 2
		if i in [0,limit,3*limit,4*limit,end]:
			_check_rig(view,label)
			await _still(label+"-%03d"%i)
	_check(sweep.x < .01-limit and sweep.y > limit-.01,label+" both yaw limits")
	_check(elevation.x < 0. and elevation.y > Mount.Config.HMG_UP-.01,label+" down to the parapet and up to the stop")
	var beyond := gun.global_basis*Basis(Vector3.UP,deg_to_rad(limit+.1))
	_check(not gun.crew_aim(-beyond.z,body),label+" beyond the stop")
	_check(max_offset < .025 and displaced > .64,label+" collision and hips move with the fork")
	_check(high-low > .26,label+" knees flex as grips descend")
	_check(supported and stepped == 3,label+" both boots step, one remains planted")
	_check(max_error < .004,label+" locked hands on traverse")
	print(label," yaw=",sweep," elevation=",elevation," capsule=",max_offset," palm error=",max_error," hip travel=",displaced," crouch=",high-low)
	gun._stroke = 1.
	_check(gun.crew_aim(-gun.global_basis.z,body),label+" return to centre")
	var belt_error := 0.
	for i in 91:
		gun.reload_left = (1.-i/90.)*Mount.Config.HMG_RELOAD
		gun._animate()
		view.tick(2.*TICK,&"gun",_level.looks[slot],0.,i*2.*TICK)
		belt_error = maxf(belt_error,maxf(_error(view,0),_error(view,1)))
		if i == 45:
			await _still(label+"-belt")
	print(label," belt error=",belt_error)
	_check(belt_error < .004,label+" right hand remains and left follows the belt")
	gun.claim_for_player()
	var at := body.global_position
	_check(not gun.crew_aim(Vector3.BACK,body) and at==body.global_position,label+" no traverse after release")
	view.tick(TICK,&"walk",Vector3.INF,1.,0.)
	_check(not view.rig._arc_center.is_finite(),label+" boot anchors released")
	gun.assigned = false
	body.free()
