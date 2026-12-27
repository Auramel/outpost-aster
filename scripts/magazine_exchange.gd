extends RefCounted
# Presentation only. Each magazine has its own continuous path. The player
# controller remains the sole owner of rounds, reload time and cancellation.
const Kind = preload("res://scripts/weapon_tuning.gd").Kind
var _used := {}
var outgoing: Node3D
var hand := Transform3D.IDENTITY
var release := 0.
var active := false
var stow := Vector3.ZERO
var draw := Vector3.ZERO
var _drop := Transform3D.IDENTITY
var _falling := false


func reset() -> void:
	if active:
		outgoing.hide()
	active = false
	release = 0.
	_falling = false


func _spare(part: MeshInstance3D, kind: int) -> MeshInstance3D:
	if not _used.has(kind):
		# Share the mesh, factory finish and installed geometry with the live item.
		var old := part.duplicate(0) as MeshInstance3D
		old.name = "SpentMagazine"
		part.get_parent().add_child(old)
		_used[kind] = old
	var node: MeshInstance3D = _used[kind]
	node.material_overlay = part.material_overlay
	return node


func _pouch(chest: Transform3D, slot: Vector3, receiver: Basis, size: float) -> Transform3D:
	# Leave the mouth of the pouch exposed. The feed end points up and the
	# floorplate settles behind the retention webbing.
	return Transform3D(chest.basis.orthonormalized()*receiver.scaled(Vector3.ONE*size), chest*slot)


func _arc(a: Transform3D, b: Transform3D, t: float, lift: Vector3, roll: float) -> Transform3D:
	var travel := a.interpolate_with(b,t)
	var bend := sin(PI*t)
	travel.origin += lift*bend
	travel.basis = travel.basis.rotated(travel.basis.z.normalized(),roll*bend)
	return travel


# Called after the chest and weapon have been posed, before left arm IK.
func pose(player: CharacterBody3D, chest: Transform3D) -> void:
	var kind: int = player.weapons.primary
	if player.tool != 1 or player.reload_left <= 0. or player.mounted or player.view.remote or kind == Kind.LAUNCHER:
		reset()
		return
	var t: float = 1. - player.reload_left/player._reload_duration
	if t < .21 or t >= .74:
		reset()
		return
	var retained: bool = player.magazine > 0
	var rifle := kind == Kind.RIFLE
	var heavy := kind == Kind.LMG
	var live: Node3D = player._rifle_magazine if rifle else player.weapon_view._magazine
	var mesh := live.get_node("MagazineMesh") as MeshInstance3D if rifle else live as MeshInstance3D
	var parent := live.get_parent_node_3d()
	var seat := Transform3D(Basis.IDENTITY,player.MAGAZINE_SEAT) if rifle else Transform3D.IDENTITY
	var origin := parent.global_transform * seat
	var size := origin.basis.x.length()
	var axis := origin.basis.orthonormalized()
	var offset := mesh.transform if rifle else Transform3D.IDENTITY
	var basis := Basis.IDENTITY if rifle else Basis(Vector3.UP,-PI*.5)
	var depth := .124 if rifle else (.171 if heavy else (.098 if kind == Kind.SNIPER else .118))
	var dir := chest.basis.orthonormalized()
	var low: float = player.view.body.prone_amount
	# In prone, use the outer carrier edge instead of pushing through the floor.
	var left := Vector3(-.078,1.412,-.178).lerp(Vector3(-.246,1.326,-.095),low)
	var middle := Vector3(.003,1.410,-.178).lerp(Vector3(-.161,1.305,-.114),low)
	if heavy:
		left = Vector3(-.27,1.126,-.142).lerp(Vector3(-.302,1.29,-.075),low)
		middle = Vector3(-.208,1.172,-.207).lerp(Vector3(-.278,1.31,-.134),low)
	elif not rifle:
		middle -= Vector3(0.,.04,.032)
		left -= Vector3(.02,.04,.038)
	var a := _pouch(chest,middle,Basis(Vector3.UP,-.14)*basis,size)
	var b := _pouch(chest,left,Basis(Vector3.UP,.23)*basis,size)
	# Imported box magazines share the weapon origin. Locate the feed lip,
	# not that origin, at the edge of the pouch.
	if not rifle:
		var box := mesh.get_aabb()
		var lip := Vector3(box.get_center().x,box.end.y,box.get_center().z)
		a.origin -= a.basis*lip
		b.origin -= b.basis*lip
	else:
		depth += player.rifle_tuning.magazine_draw_extension()
	stow = chest*middle
	draw = chest*left
	var midway := origin
	midway.origin += axis*Vector3(0.,-depth,0.)
	var curve := dir*Vector3(-.065,.047,-.066)
	var remove := smoothstep(.227,.324,t)
	var away := origin.interpolate_with(midway,remove)
	var pick := smoothstep(.505,.657,t)
	var fresh := _arc(b,midway,pick,dir*Vector3(-.060,.100,-.103),-.30)
	fresh = fresh.interpolate_with(origin,smoothstep(.639,.72,t))
	# Hold the used magazine by its side until it is stowed. For empty
	# reloads the same piece falls independently in world space.
	if retained:
		away = _arc(away,a,smoothstep(.317,.433,t),curve,.36)
		away.origin -= dir.y*.034*smoothstep(.435,.513,t)
	else:
		if not _falling and t >= .317:
			_falling = true
			_drop = midway
		if _falling:
			var seconds: float = maxf(0.,t-.317)*player._reload_duration
			away = _drop
			away.origin += dir*Vector3(-.51,0.,-.19)*seconds + Vector3.DOWN*seconds*(.73+4.905*seconds)
			away.basis = away.basis.rotated(dir.x,-4.7*seconds).rotated(dir.z,2.1*seconds)
	if not active:
		outgoing = _spare(mesh,kind)
		if heavy:
			var links := outgoing.get_node_or_null("Belt") as Node3D
			if links:
				links.visible = retained
		active = true
	# For the carbine the mesh is below the moving seat. Compensate for
	# the shared parent so the two magazines can move independently.
	live.global_transform = fresh
	outgoing.global_transform = away*offset
	outgoing.visible = t < (.518 if retained else .714) and away.origin.y > player.global_position.y+.065
	var cross := smoothstep(.429,.513,t) if retained else smoothstep(.306,.449,t)
	release = sin(PI*cross)
	hand = _arc(away if retained else origin.interpolate_with(midway,remove),fresh,cross,dir*Vector3(-.038,.029,-.070),-.23)*offset
	if not rifle:
		player.weapon_view._support.global_position = hand * (parent.transform.affine_inverse()*player.weapon_view._reload_grip)
