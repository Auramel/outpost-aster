extends RefCounted
## One director supplies activities, clocks and world anchors. Nothing in
## this presentation decides who works, fires, heals, moves or takes stock.

const Pose := preload("res://scripts/garrison_view_pose.gd")
const Weapon := preload("res://scripts/garrison_view_weapon.gd")
const Deck := preload("res://scripts/freight_deck.gd")
const CRATE := Vector3(.424,.209,.289)
const SHELF_FRAME := Basis(Vector3.UP,-PI*.5)
const RELAXED := Vector4(.24,.35,.40,.45)
const LOADED := Vector4(.73,.88,.94,1.)
var rig := Pose.new()
var weapon: Weapon
var crate: MeshInstance3D
var pixels := 0.
var _body: CharacterBody3D
var _slot := -1
var _previous := Vector3.ZERO
var _last: StringName
var _clock := 0.
var _elapsed := 0.
var _next := 0.
var _bed := Transform3D.IDENTITY
var _delivered := false
var _held := false
var _shelf := Vector3.INF
var _work_time := 0.
var _bend := 0.
var _shelf_at := Vector3.ZERO
var _crate_offset := Vector3.ZERO
var _in_frame := false
var _seat_phase := 0.
var desk_paused := false
var _typing := 1.
var _lift_time := 0.


# Only the synchronous pose loop shares these values. Corpses and
# calls from outside that loop read the current viewport independently.
class CameraFrame:
	var camera: Camera3D
	var projection: Projection
	var height := 0.
	var shared := false

	func read(viewport: Viewport) -> void:
		camera = viewport.get_camera_3d()
		if camera:
			projection = camera.get_camera_projection()
			height = viewport.get_visible_rect().size.y*viewport.scaling_3d_scale

var _frame: CameraFrame


func setup(game: Node, body: CharacterBody3D, slot: int, frame: CameraFrame = null) -> void:
	_frame = frame if frame else CameraFrame.new()
	_body = body
	_slot = slot
	_clock = fmod(slot*2.39996,TAU)
	_previous = body.global_position
	rig.bind(body,slot)
	if game and rig.role == &"officer" and DisplayServer.get_name() != "headless":
		_register_roof(game)
	if rig.role == &"operator":
		weapon = Weapon.new()
		body.add_child(weapon)
		weapon.bind(game,slot)
		weapon.present(&"watch",Vector3.INF,0.,0.,0.,1.)
	if slot == 8:
		crate = Deck.container(body,CRATE,Vector3.ZERO,false)
		_crate_offset = crate.position
		crate.top_level = true
		crate.hide()


func muzzle() -> Vector3:
	if weapon and weapon.visible:
		return weapon.to_global(weapon.tip)
	if _last == &"gun" and weapon and is_instance_valid(weapon.mount):
		return weapon.mount.gun.to_global(Weapon.Hmg.MUZZLE)
	return Vector3.INF


func port() -> Vector3:
	if weapon and weapon.visible:
		return weapon.ejection_port()
	if _last == &"gun" and weapon and is_instance_valid(weapon.mount):
		return weapon.mount.gun.to_global(Weapon.Hmg.PORT)
	return Vector3.INF


func fire() -> void:
	if weapon:
		weapon._age = 0.


func _interval() -> float:
	if not _frame.shared:
		_frame.read(_body.get_viewport())
	var camera := _frame.camera
	if not camera:
		pixels = 0.
		_in_frame = false
		return .25
	var center := _body.global_position + Vector3.UP*.89
	if rig.chair > .1:
		center = rig.model.to_global(Vector3.UP)
	var relative := camera.to_local(center)
	var depth := -relative.z
	# Keep a full figure at the border, including tilted beds and rifle tips.
	# Projection includes zoom and the viewport's aspect policy.
	var projection := _frame.projection
	var onscreen := depth > -1.6 and (absf(relative.x)-1.6)*projection.x.x < depth + 1.6 \
			and (absf(relative.y)-1.6)*projection.y.y < depth + 1.6
	pixels = _frame.height*projection.y.y*.89/maxf(.1,depth) if onscreen else 0.
	_in_frame = onscreen
	if not onscreen:
		return .125 if rig._pace > .05 else .35
	if pixels > 162.:
		return 0.
	if pixels > 70.:
		return 1./30.
	return 1./18. if pixels > 32. else 1./10.


func tick(delta: float, activity: StringName, look_at_world: Vector3, speed: float, phase: float) -> void:
	if delta <= 0.:
		return
	_clock += delta
	_elapsed += delta
	var at := _body.global_position
	var travel := AsterArt.horizontal(at-_previous).length()
	_previous = at
	rig.travel(minf(travel,.5),speed,delta)
	if crate:
		# The native job may change to cover while a crate is in transit.
		# Keep both hands on the same cargo until a shelf is reached. A
		# replacement or a worker returning empty must first reach the box.
		if _held and activity in [&"walk",&"shelter"]:
			activity = &"carry"
		elif not _held and activity == &"carry":
			activity = &"walk"
		elif not _held and activity == &"work" and _shelf.is_finite() and _shelf.distance_to(look_at_world) > .25:
			activity = &"inspect"
	var changed := _last != activity
	if changed:
		# Finish presenting the weapon within the target acquisition time.
		# A return from a reload already has the stock at the shoulder.
		_lift_time = .132 if activity == &"repair" or (activity == &"fire" and _last in [&"walk",&"watch",&"shelter"]) else 0.
	if activity == &"bed":
		_bed = Transform3D(_body.global_basis.orthonormalized(),look_at_world)
	if activity != &"dead":
		rig.chair = move_toward(rig.chair,1. if activity == &"bed" else 0.,delta/(1.1 if activity == &"bed" else .85))
		rig.falling = 0.
	elif rig.chair <= 0.:
		rig.falling = smoothstep(.02,.69,phase)
	if changed and activity == &"work":
		_delivered = _held
	if _slot in [12,13,14]:
		_typing = move_toward(_typing,0. if desk_paused else 1.,delta/.18)
		if activity == &"work":
			_seat_phase = 1. if _last == &"" else move_toward(_seat_phase,1.,delta/.98)
		else:
			_seat_phase = move_toward(_seat_phase,0.,delta/.58)
	_last = activity
	var was_visible := _in_frame
	var interval := _interval()
	# This still updates the authoritative weapon sockets off camera.
	var exact := activity in [&"fire",&"repair"]
	var at_gun := activity == &"gun" and weapon != null and is_instance_valid(weapon.mount)
	# The last lift can otherwise be skipped at the off-camera cadence.
	var lifting := crate != null and activity == &"work" and phase >= 3.96
	var sample_pose := lifting or changed or _in_frame != was_visible or _elapsed >= minf(_next,interval) or (at_gun and pixels > 66.)
	if weapon:
		weapon._age += delta
		if exact or sample_pose:
			var local := _body.to_local(look_at_world) if look_at_world.is_finite() else Vector3.INF
			var wave := .29*rig._pace*cos(2.*rig._step) + .09*sin(_clock*2.08)
			var lift := minf(1.,delta/_lift_time) if _lift_time > 0. else 1.
			weapon.present(activity,local,phase,rig._pace,wave,1.-exp(-_elapsed*17.),lift)
			_lift_time = maxf(0.,_lift_time-delta)
			if rig.chair > .01:
				weapon.hide()
	if not sample_pose:
		return
	var dt := _elapsed
	_elapsed = 0.
	_next = interval
	# Stagger the first interval so stationary staff don't all resample together.
	if changed:
		_next *= .45 + .55*fmod(float(_slot)*.61803,1.)
	var close := _in_frame and pixels > 165.
	var detail := _in_frame and pixels > 66.
	var ready := weapon != null and weapon.visible and activity != &"supply"
	var rest_pitch := INF
	if ready and weapon.bipod and weapon.bipod.root.visible:
		# The yoke supplies the complete model transform. A neutral
		# transform here would immediately be overwritten, before solve().
		rig.seated = 0.
		rest_pitch = asin(clampf(-weapon.frame.z.y,-1.,1.))
		# Swing shoulders and feet around the fixed yoke instead of stretching
		# the wrists across the stock. Vertical aim is taken up by the spine.
		var forward := AsterArt.horizontal(-weapon.frame.z).normalized()
		var stance := Basis.looking_at(forward)
		var feet := weapon.to_global(weapon.butt) - stance*Vector3(.109,0.,-.119)
		feet.y = _body.global_position.y
		var at_yoke := Transform3D(stance.scaled(Vector3.ONE*Pose.Config.BODY_SCALE),feet)
		if rig.model.global_transform != at_yoke:
			rig.model.global_transform = at_yoke
	else:
		_posture()
	if crate:
		_box(activity,look_at_world,phase)
		# The crate can already be on the shelf as the worker arrives.
		# The body must still bend into and rise out of that pose.
		if rig.transfer > 0.:
			_shelf_at = look_at_world
		_bend = move_toward(_bend,rig.transfer,dt*1.94)
		rig.transfer = smoothstep(0.,1.,_bend)
		if rig.transfer > 0. and rig.chair == 0. and rig.falling == 0.:
			_reach_shelf(_shelf_at)
	if at_gun:
		# The fork can stay traversed when a target disappears. Neither a
		# rejected target nor receiver recoil should turn the operator away.
		look_at_world = _body.global_position + Vector3.UP*1.41 - weapon.mount.cradle.global_basis.z*50.
	rig.solve(_body,activity,look_at_world,_clock,dt,close,ready,weapon if at_gun else null,rest_pitch)
	for i in 2:
		_gesture(i,activity,look_at_world,detail)


func _posture() -> void:
	var sit := rig.chair
	var drop := rig.falling
	var figure := rig.model
	rig.seated = 0.
	var scale_frame := Basis.IDENTITY.scaled(Vector3.ONE*Pose.Config.BODY_SCALE)
	if sit == 0. and drop == 0.:
		if _slot in [12,13,14]:
			_desk_pose(scale_frame)
		else:
			var standing := Transform3D(scale_frame,Vector3.ZERO)
			if figure.transform != standing:
				figure.transform = standing
		return
	var origin := _body.global_position + Vector3.UP*Pose.Config.BODY_SCALE
	var frame := _body.global_basis.orthonormalized()
	if sit > 0.:
		var edge := _bed * Vector3(0.,.157,-.931)
		var center := _bed * Vector3(0.,.157,.005)
		var slide := smoothstep(.26,.97,sit)
		origin = origin.lerp(edge,smoothstep(0.,.28,sit)).lerp(center,slide)
		origin.y += sin(PI*slide)*.128
		frame = frame.slerp(_bed.basis,smoothstep(0.,.28,sit))
		frame *= Basis(Vector3.RIGHT,PI*.5*smoothstep(.22,.96,sit))
	else:
		origin += frame*Vector3(.09,-.741,.505)*drop
		frame *= Basis.from_euler(Vector3(PI*.5*drop,.20*drop,.09*drop))
	var basis := frame*scale_frame
	figure.global_transform = Transform3D(basis,origin-basis.y)


# BridgeConsoles has a fixed backrest. Walk around its outside corner,
# then slide across the seat. The body's route and arrival radius stay intact.
func _desk_pose(scale_frame: Basis) -> void:
	var side := 1. if _slot == 14 else -1.
	var seat := Vector3([16.64,14.958,18.322][_slot-12],16.1824,8.246)
	var at := _body.global_position
	if at.distance_squared_to(seat) > 1.44 and _seat_phase == 0.:
		var standing := Transform3D(scale_frame,Vector3.ZERO)
		if rig.model.transform != standing:
			rig.model.transform = standing
		return
	var edge := seat + Vector3(side*.53,0.,.19)
	at.x += side*maxf(0.,side*(edge.x-at.x))*smoothstep(7.32,7.88,at.z)
	var step := smoothstep(0.,.36,_seat_phase)
	rig.seated = smoothstep(.34,1.,_seat_phase)
	at = at.lerp(edge,step).lerp(seat,rig.seated)
	var frame := _body.global_basis.orthonormalized().slerp(Basis(Vector3.UP,PI),step)
	var placement := Transform3D(frame*scale_frame,at)
	if rig.model.global_transform != placement:
		rig.model.global_transform = placement


func _box(activity: StringName, target: Vector3, t: float) -> void:
	_work_time = t
	rig.transfer = 0.
	# During a carry the root advances even between reduced-rate poses.
	crate.top_level = activity != &"carry"
	if activity == &"inspect":
		rig.transfer = smoothstep(0.,.76,t)*(1.-smoothstep(3.21,3.98,t))
	if activity not in [&"work",&"carry"]:
		if _held:
			# Incapacitated workers can no longer support their load.
			crate.global_position.y = _body.global_position.y + CRATE.y*.5 + _crate_offset.y
			_held = false
			_shelf = Vector3.INF
		return
	var carried := _body.to_global(Vector3(.015*cos(rig._step)*rig._pace,1.011+.014*sin(2.*rig._step)*rig._pace,-.437))
	var center := carried
	if activity == &"work":
		var set_down := smoothstep(.19,.85,t) if _delivered else 1.
		var lift := smoothstep(3.21,3.98,t)
		rig.transfer = set_down*(1.-lift)
		center = carried.lerp(target+Vector3.UP*CRATE.y*.5,rig.transfer)
		center.y += .043*sin(PI*rig.transfer)
	if rig.transfer >= 1.:
		if not _held and _shelf == target:
			return
		_shelf = target
	_held = rig.transfer < 1.
	# The native arrival radius leaves a varying angle to the rack.
	# Square the load to the ledge before it enters the recess.
	var frame := _body.global_basis.orthonormalized().slerp(SHELF_FRAME,rig.transfer)
	crate.global_transform = Transform3D(frame.scaled_local(CRATE/crate.get_aabb().size),center + frame*_crate_offset)
	crate.show()


func _reach_shelf(target: Vector3) -> void:
	var feet := _body.global_position
	var at := feet.lerp(Vector3(target.x-.67,feet.y,target.z),rig.transfer)
	var frame := _body.global_basis.orthonormalized().slerp(SHELF_FRAME,rig.transfer)
	rig.model.global_transform = Transform3D(frame.scaled(Vector3.ONE*Pose.Config.BODY_SCALE),at)


func _gesture(i: int, activity: StringName, target: Vector3, detail: bool) -> void:
	if rig.chair > .01 or activity == &"dead":
		rig.hand(i,Vector3.INF,Vector3.FORWARD,Vector3.UP,RELAXED,detail)
		return
	var side := float(2*i-1)
	var point := Vector3.INF
	var direction := Vector3.FORWARD
	var face := Vector3.DOWN
	var flex := RELAXED
	var time := _clock
	if crate and activity in [&"carry",&"work"]:
		var box_frame := crate.global_basis.orthonormalized()
		var center := crate.global_position - box_frame*_crate_offset
		var check := rig.transfer*smoothstep(.85,1.21,_work_time)*(1.-smoothstep(2.69,3.11,_work_time)) if i == 1 else 0.
		# Lift the checking hand above the rim before reaching over the lid.
		var grip := Vector3(side*(CRATE.x*.5+.027),-.015,.035)
		grip.x = lerpf(grip.x,.047*sin(4.*time),smoothstep(.45,1.,check)) + .028*sin(PI*check)
		grip.y = lerpf(grip.y,.129,smoothstep(0.,.59,check)) + .045*sin(PI*check)
		grip.z = lerpf(grip.z,.048*cos(time),check)
		point = center + box_frame*grip
		direction = Vector3(0.,-.17,-1.).normalized().slerp(Vector3.FORWARD,check)
		face = (Vector3.LEFT*side).slerp(Vector3.DOWN,check)
		flex = Vector4(.09,.11,.14,.16)
	elif activity == &"inspect":
		# A storm can change the next rack assignment. Check the vacant
		# shelf and move on without pulling cargo from the opposite rack.
		point = target + _body.global_basis*Vector3(.13*side,.052+.021*sin(time*4.+side),.038)
		flex = Vector4(.09,.28,.32,.41)
	elif activity == &"heal":
		# Work from the near side of the chest, bracing with the other palm.
		var pulse := .5+.5*cos(time*4.4)
		var shift := .08*sin(time*1.7)
		var contact := Vector3(.088*side + shift,.045+.087*pulse if i else .035,.18 if i else .24)
		point = target + _body.global_basis*contact
		direction = Vector3(.21*-side,-.18,-1.)
		flex = Vector4(.12,.21,.26,.31)
	elif activity == &"work" and _slot == 11 and i == 1:
		# The map officer indicates one location with his right hand.
		var reach := rig.indicate
		var rest := Vector3(.235,.935,-.231)
		var cursor := Vector3(.112+.087*sin(time*1.23),1.015+.028*sin(time*1.3),-.539)
		var at := rest.lerp(cursor,reach)
		at.y += .079*sin(PI*reach)
		point = _body.to_global(at)
		direction = Vector3(-.12,-.56,-1.).normalized().slerp(Vector3(-.125,-.32,-1.).normalized(),reach)
		face = Vector3.LEFT.slerp(Vector3.DOWN,.79*reach)
		flex = RELAXED.lerp(Vector4(.026,.58,.68,.77),reach)
	elif activity == &"work" and _slot in [12,13,14]:
		var tap := pow(.5+.5*cos(9.8*time+PI*i),3.)*_typing
		var pan := .043*sin(2.7*time+side)*_typing
		if rig.seated > .22:
			var offset := 0. if _slot == 12 else (.07 if _slot == 13 else -.07)
			# Fingertips, not the wrist, bottom out at the top of
			# the keys (16.7895 m). The index curls on the downstroke.
			var keys := Vector3(side*.127+pan+offset,.653-.006*tap,-.553+.022*cos(time*1.64)*_typing)
			point = rig.model.to_global(keys/Pose.Config.BODY_SCALE)
		flex = Vector4(.14+.42*tap,.32,.38,.42)
	elif activity == &"work" and rig.role == &"medic":
		point = _body.to_global(Vector3(.09*side,1.024+.046*sin(time*2.4),-.317))
		face = Vector3.LEFT*side
		flex = Vector4(.28,.47,.59,.63)
	elif activity == &"supply" and i == 0:
		var fetch := .5+.5*sin(time*4.7)
		point = target.lerp(_body.to_global(Vector3(-.14,1.088,-.238)),fetch)
		flex = RELAXED.lerp(LOADED,fetch)
	elif weapon and weapon.contact[i].is_finite():
		rig.hand(i,weapon.contact[i],direction,face,LOADED,detail,weapon)
		return
	rig.hand(i,point,direction,face,flex,detail)


# Reserved visual layer. All gameplay cameras and local lights see it like
# layer 1. Only the sun's caster mask differs. Never hide a model, switch
# its cast_shadow mode, or suppress the player's flashlight.
const UNDER_ROOF := 1 << 11
var _ceiling: MeshInstance3D
var _cloth: MeshInstance3D
var _sun: DirectionalLight3D
var _bounds_dirty := true
var _bounds_ok := false
var _joint_bounds := AABB()


func _register_roof(game: Node) -> void:
	_ceiling = game.get_node_or_null("RedCanyonFortress/R5/BridgeStructure") as MeshInstance3D
	if not _ceiling or not _ceiling.mesh or _ceiling.mesh.get_surface_count() != 21:
		return
	var meshes := rig.model.find_children("*","MeshInstance3D",true,false)
	if meshes.is_empty():
		return
	_cloth = meshes[0]
	if not _cloth.mesh or not _cloth.skin or _cloth.skin.get_bind_count() != 59 or rig.skeleton.get_bone_count() != 59:
		return
	if _cloth.layers != 1 or _cloth.mesh.get_surface_count() != 24 or _cloth.is_physics_interpolated_and_enabled():
		return
	_sun = game.daylight._sun
	if _sun.shadow_caster_mask & UNDER_ROOF:
		_sun.shadow_caster_mask &= ~UNDER_ROOF
	rig.skeleton.skeleton_updated.connect(_invalidate_bounds)
	RenderingServer.frame_pre_draw.connect(_project_shadow)
	_body.tree_exiting.connect(_release_roof,CONNECT_ONE_SHOT)


func _release_roof() -> void:
	RenderingServer.frame_pre_draw.disconnect(_project_shadow)
	if is_instance_valid(_cloth) and _cloth.layers == UNDER_ROOF:
		_cloth.layers = 1


func _invalidate_bounds() -> void:
	_bounds_dirty = true


func _joint_box() -> bool:
	# officer.glb: every corner of every influenced bone AABB lies within
	# .464 rig units of that joint after applying the inverse bind matrix.
	# Positive normalized skin weights keep the blend in the convex hull.
	# Reserve .50 for weight quantization and scale up to 1.02.
	var content := AABB()
	for i in 59:
		var pose := rig.skeleton.get_bone_global_pose(i)
		if not pose.is_finite() or not pose.basis.is_conformal() or pose.basis.x.length_squared() > 1.0404:
			return false
		content = AABB(pose.origin,Vector3.ZERO) if i == 0 else content.expand(pose.origin)
	_joint_bounds = content.grow(.5)
	return true


func _covered() -> bool:
	if not is_instance_valid(_sun) or not _sun.shadow_enabled or not _sun.is_visible_in_tree():
		return false
	var light := _sun.global_basis.z.normalized()
	if light.y < .65 or not is_instance_valid(_ceiling) or not _ceiling.is_visible_in_tree():
		return false
	if _ceiling.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or _ceiling.global_transform != Transform3D.IDENTITY:
		return false
	if (_sun.shadow_caster_mask & _ceiling.layers) == 0 or _cloth.global_transform != rig.skeleton.global_transform:
		return false
	if _bounds_dirty:
		_bounds_ok = _joint_box()
		_bounds_dirty = false
	if not _bounds_ok:
		return false
	var box: AABB = rig.skeleton.global_transform * _joint_bounds
	if box.position.y < 15. or box.end.y > 18.52:
		return false
	# Opposite opaque faces of BridgeStructure (iron and shell) cover
	# this inset rectangle in all original and shadow LODs. Edge margin
	# >= .74 m. Project the entire animated box, not just its origin.
	var near := light*((18.918-box.end.y)/light.y)
	var far := light*((18.918-box.position.y)/light.y)
	var lo := box.position+near.min(far)
	var hi := box.end+near.max(far)
	return lo.x >= 10.9 and hi.x <= 22.35 and lo.z >= .9 and hi.z <= 11.45


func _project_shadow() -> void:
	if not is_instance_valid(_cloth) or not is_instance_valid(rig.skeleton) or (_cloth.layers != 1 and _cloth.layers != UNDER_ROOF):
		return
	var layer := UNDER_ROOF if _covered() else 1
	if _cloth.layers != layer:
		_cloth.layers = layer
