extends RefCounted

# STCS WP 3.6. Each library keeps the hand motion name and item clip name.
# Coordinates are already in the slot frame. The rig solves the final contacts.
const LIBRARIES := [
	preload("res://assets/motion/rifle.res"),
	preload("res://assets/motion/sniper.res"),
	preload("res://assets/motion/launcher.res"),
	preload("res://assets/motion/lmg.res"),
	preload("res://assets/motion/shotgun.res")
]
# Eye clearance for the longer stocks, optic bridge and launcher.
const PRESENT := [
	Vector3(.112,.26,-.21), Vector3(.22,.192,-.335), Vector3(.185,-.15,-.045),
	Vector3(.083,.175,-.39), Vector3(-.042,.174,-.225)
]

const RECEIVER := 0
const MAGAZINE := 4
const MECHANISM := 6
const JOINTS := 14
var _library: AnimationLibrary
var _clip: Animation
var _time := 0.
var _clock := 0.
var _first := -1
var _amount := 0.
var elbows := [Vector3.ZERO,Vector3.ZERO]
var magazine := Transform3D.IDENTITY
var action := Vector3.ZERO
var loading := false
var transfer := preload("res://scripts/magazine_exchange.gd").new()
var _reload: Animation
var draw_time := 0.
var shot_time := 0.


func equip(kind: int) -> void:
	transfer.reset()
	_library = LIBRARIES[kind]
	_clock = 0.
	draw_time = _library.get_animation(&"show").length
	shot_time = _library.get_animation(&"shots").length
	_reload = _library.get_animation(&"reload")
	loading = false
	_first = -1
	magazine = Transform3D.IDENTITY
	action = Vector3.ZERO


func reload_time(empty: bool) -> float:
	var full := empty and _library.has_animation(&"reload_empty")
	_reload = _library.get_animation(&"reload_empty" if full else &"reload")
	return _reload.length


func _frame(clip: Animation, t: float, track := RECEIVER) -> Transform3D:
	return Transform3D(Basis(clip.rotation_track_interpolate(track+1,t)),clip.position_track_interpolate(track,t))


func _take(clip: Animation, t: float, amount: float) -> Transform3D:
	_clip = clip
	_time = t
	_amount = amount
	_first = clip.find_track(^"HandL",Animation.TYPE_POSITION_3D)
	for side in 2:
		elbows[side] = elbows[side].lerp(clip.position_track_interpolate(2+side,t),amount)
	if clip.find_track(^"Action",Animation.TYPE_POSITION_3D) == MECHANISM:
		magazine = _frame(clip,t,MAGAZINE)
		action = clip.position_track_interpolate(MECHANISM,t)
	return _frame(clip,t)


func sample(player: CharacterBody3D, delta: float, sight: float) -> Transform3D:
	_clock += delta
	magazine = Transform3D.IDENTITY
	action = Vector3.ZERO
	loading = player.reload_left > 0.
	if loading:
		var time: float = _reload.length*(1.-clampf(player.reload_left/player._reload_duration,0.,1.))
		if player.weapons.primary == player.Kind.LMG:
			# Slow down only the pass over the tray. Keep the lid, fingers
			# and all belt links on one clock, with the original endpoints.
			var distance := time/_reload.step-(174. if player.magazine else 199.)
			time -= .31*distance*exp(-distance*distance/190.)*_reload.step
		return _take(_reload,time,1.)
	if player._draw_left > 0.:
		return _take(_library.get_animation(&"show"),draw_time-player._draw_left,1.)
	var body: RefCounted = player.view.body
	var idle := _library.get_animation(&"idle")
	var pose := _take(idle,fmod(_clock,idle.length),1.)
	var aimed := _library.get_animation(&"idle_aim")
	pose = pose.interpolate_with(_take(aimed,fmod(_clock,aimed.length),sight),sight)
	var gait := &"idle_moving"
	if player.crouching or player.prone:
		gait = &"idle_moving_crouch"
	elif sight > .01:
		gait = &"idle_moving_slow"
	var walk := _library.get_animation(gait)
	var pace: float = minf(body._pace,body._stride.length()) * (1.-sight*.88) * (1.-body._airborne)
	pose = pose.interpolate_with(_take(walk,fmod(_clock,walk.length),pace),pace)
	if body._sprint > 0.:
		var sprint := _library.get_animation(&"idle_sprint")
		pose = pose.interpolate_with(_take(sprint,fmod(_clock,sprint.length),body._sprint),body._sprint)
	var shot := _library.get_animation(&"shots")
	var shot_age: float = player.shot_age
	if player.weapons.primary == player.Kind.SNIPER:
		shot_age *= maxf(1.,shot.length*player.weapons.active().stat(player.RiflePath.RATE))
	elif player.weapons.primary == player.Kind.SHOTGUN and shot_age < shot.length:
		# Reach the last return key before the next shell. The source clip
		# includes a trailing frame of rest beyond the last key.
		var end := shot.track_get_key_time(RECEIVER, shot.track_get_key_count(RECEIVER)-1)
		shot_age *= end * player.weapons.active().stat(player.RiflePath.RATE)
	if shot_age < shot.length:
		var recoil := _take(shot,shot_age,1.)
		pose = pose * recoil
	return pose


func weight(side: int) -> float:
	if _first < 0:
		return 0.
	var free := _clip.position_track_interpolate(_first+side*(JOINTS+3)+2,_time).x*_amount
	return maxf(free,transfer.blend(side))


func hand(side: int) -> Transform3D:
	return transfer.palm(side,_frame(_clip,_time,_first+side*(JOINTS+3)))


func fingers(rig: Skeleton3D, bones: Dictionary, side: int, amount: float, curl: Vector3) -> void:
	var start := _first+side*(JOINTS+3)+3
	var middle := 0.
	for i in range(start,start+JOINTS):
		var key := _clip.track_get_path(i).get_name(0)
		var bone: int = bones[key]
		var bend := transfer.bend(_clip,i,side,_clip.rotation_track_interpolate(i,_time))
		if loading and (key.begins_with("Pip") or key.begins_with("Tip")):
			# The source tips have no child to establish the pad direction.
			# Keep the curl about the glove hinge, measured from its bind pose.
			var axis := rig.get_bone_global_rest(bone).basis.inverse()*curl
			axis = axis.normalized()
			var rest := rig.get_bone_rest(bone).basis.get_rotation_quaternion()
			var delta := rest.inverse()*bend
			var angle := wrapf(2.*atan2(Vector3(delta.x,delta.y,delta.z).dot(axis),delta.w),-PI,PI)
			if key.begins_with("Pip"):
				middle = clampf(angle,0.,1.85)
				angle = middle
			elif key.begins_with("TipThumb"):
				angle = clampf(angle,0.,1.22)
			else:
				# Tracks are ordered knuckle, middle, tip for each finger.
				# Ease the pad open as that finger releases its grip.
				angle = clampf(lerpf(middle*.6,angle,.35),middle*.42,minf(.98,middle*.79+.07))
			bend = rest*Quaternion(axis,angle)
		rig.set_bone_pose_rotation(bone,rig.get_bone_pose_rotation(bone).slerp(bend,amount))

func cradle() -> float:
	return _clip.position_track_interpolate(_first+2,_time).z
