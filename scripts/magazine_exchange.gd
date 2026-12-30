extends RefCounted

const Kind := preload("res://scripts/weapon_tuning.gd").Kind
# STCS source frames for the grip, pull, release, pickup, lift, approach,
# seating and return to the original hand track. Empty L96 opens the bolt first.
const RIFLE := [17.,23.,31.,43.,47.,60.,71.,79.]
const SHOTGUN := [11.,16.,23.,34.,39.,55.,72.,80.]
const SNIPER := [14.,25.,36.,44.,48.,66.,75.,84.]


var active: bool:
	get: return _detached
var outgoing: MeshInstance3D
var _loose := {}
var _fall := Transform3D.IDENTITY
var _velocity := Vector3.ZERO
var _detached := false
var _side := -1
var _target := Transform3D.IDENTITY
var _mix := 0.
var _opening := 0.
var _grip_time := 0.
var _reach := 0.
var _spare: Node3D


func reset() -> void:
	if outgoing:
		outgoing.hide()
	if _spare:
		_spare.show()
		_spare = null
	_detached = false
	_side = -1
	_mix = 0.
	_opening = 0.


func _drop(player: CharacterBody3D, kind: int, elapsed: float) -> void:
	if not _detached:
		var mesh: MeshInstance3D = player._rifle_magazine.get_node("MagazineMesh") if kind==Kind.RIFLE else player.weapon_view._magazine
		if not _loose.has(kind):
			var copy := mesh.duplicate(0) as MeshInstance3D
			copy.name = "Spent" + str(kind)
			player.add_child(copy)
			copy.top_level = true
			_loose[kind] = copy
		outgoing = _loose[kind]
		if kind==Kind.LMG:
			var belt: Node3D = outgoing.get_node("Belt")
			belt.visible = player.magazine > 0
			for part: Node3D in belt.get_children():
				var source: Node3D = player.weapon_view._belt.get_node(NodePath(part.name))
				part.transform = source.transform
				part.visible = source.visible
			for part in ["box_cover","lock"]:
				outgoing.get_node(part).transform = mesh.get_node(part).transform
		outgoing.show()
		_fall = mesh.global_transform
		_velocity = player.velocity + player.global_basis*Vector3(.54 if _side==1 else -.54,-.84,-.35)
		_detached = true
	var falling := _fall
	falling.origin += _velocity*elapsed + Vector3.DOWN*4.905*elapsed*elapsed
	falling.basis = falling.basis.rotated(_fall.basis.x.normalized(),elapsed*3.6)
	outgoing.global_transform = falling
	outgoing.visible = falling.origin.y > player.global_position.y-.13


func _arc(a: Transform3D, b: Transform3D, t: float, bend: Vector3) -> Transform3D:
	var path := a.interpolate_with(b,t)
	path.origin += bend*(4.*t*(1.-t))
	return path


func _profile(kind: int) -> Array:
	match kind:
		Kind.RIFLE: return RIFLE
		Kind.SHOTGUN: return SHOTGUN
		_: return SNIPER


func apply(player: CharacterBody3D) -> void:
	var motion: RefCounted = player.motion
	var kind: int = player.weapons.primary
	if not motion.loading or kind == Kind.LAUNCHER:
		reset()
		return
	var empty: bool = player.magazine == 0
	if kind==Kind.LMG:
		# The two PKM takes exchange boxes at different source frames.
		var frame: float = motion._time/motion._clip.step
		var release := 97. if empty else 76.
		_side = 1
		if frame >= release:
			_drop(player,kind,(frame-release)*motion._clip.step*player._reload_duration/motion._clip.length)
			_spare = player.weapon_view._magazine
			_spare.visible = frame >= (128. if empty else 99.)
		return
	var keys := _profile(kind)
	var delay := 24. if empty and kind==Kind.SNIPER else 0.
	var step: float = motion._clip.step
	var frame: float = motion._time/step-delay
	var sniper := kind==Kind.SNIPER
	var rifle := kind==Kind.RIFLE
	_side = 1 if rifle else 0
	var sign_side := 1. if _side else -1.
	var slot: Node3D = player._weapon_slot
	var lip: Vector3 = player.MAGAZINE_SEAT if rifle else player.weapon_view._lip
	var seat := Transform3D(Basis.IDENTITY,lip)
	var grasp := Vector3(.093,-.304,.038) if rifle else Vector3(-.092,-.198,.071)
	if sniper:
		grasp = Vector3(-.067,-.127,.124)
	var depth := .154 if sniper else .248
	var grip := Transform3D(Basis.IDENTITY,grasp)
	_grip_time = (keys[1]-2.+delay)*step
	var track: int = motion._first + _side*17
	grip.basis = Basis(motion._clip.rotation_track_interpolate(track+1,_grip_time))
	_mix = smoothstep(keys[0]-6.,keys[0],frame)*(1.-smoothstep(keys[6]+1.,keys[7],frame))
	_reach = smoothstep(keys[2],keys[3],frame)
	_opening = sin(PI*_reach)
	# Pull clear of the receiver. The released piece keeps its world position
	# and velocity even as the arm and the weapon move back towards the chest.
	var pull := smoothstep(keys[1],keys[2],frame)
	var extracted := Transform3D(Basis(Vector3.RIGHT,.12 if not sniper else .025),
		lip+Vector3(.044*sign_side,-depth,-.042))
	var live := seat.interpolate_with(extracted,pull)
	_target = live*grip
	if frame >= keys[2]:
		_drop(player,kind,(frame-keys[2])*step*player._reload_duration/motion._clip.length)
		_spare = player._rifle_magazine if rifle else player.weapon_view._magazine
		_spare.visible = frame >= keys[3]
		var prone: float = player.view.body.prone_amount
		var place := Vector3(.145*sign_side,-.39,-.205)
		place += Vector3(.113*sign_side,.174,-.046)*prone
		var belt: Transform3D = player.eye.global_transform
		belt.origin = player.eye.global_position+player.global_basis*place
		belt.basis = player.global_basis * Basis(Vector3.UP,-.22*sign_side)
		var pouch := slot.global_transform.affine_inverse()*belt
		pouch.basis = pouch.basis.orthonormalized()
		var out := smoothstep(keys[4],keys[5],frame)
		var bend := player.global_basis*Vector3(.062*sign_side,.051,-.071)
		var arc := slot.global_basis.inverse()*bend
		# Keep the new magazine down until the free palm actually reaches it.
		live = _arc(pouch,extracted,out,arc)
		if frame >= keys[5]:
			var insert := smoothstep(keys[5],keys[6],frame)
			live = extracted.interpolate_with(seat,insert)
		_target = _arc(extracted*grip,live*grip,_reach,arc*.62)
	if frame<keys[0] or frame>keys[6]:
		live = seat
	motion.magazine = Transform3D(live.basis,live.origin-lip)


func blend(side: int) -> float:
	return _mix if side==_side else 0.


func palm(side: int, recorded: Transform3D) -> Transform3D:
	return recorded.interpolate_with(_target,blend(side))


func bend(clip: Animation, track: int, side: int, recorded: Quaternion) -> Quaternion:
	if side!=_side or _mix<=0.:
		return recorded
	var pose := clip.rotation_track_interpolate(track,_grip_time)
	return recorded.slerp(pose,_mix*(1.-.78*_opening))
