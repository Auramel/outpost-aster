extends RefCounted

const Config := preload("res://scripts/operator_config.gd")
const Kind := preload("res://scripts/weapon_tuning.gd").Kind
const MASK := AsterArt.SOLID | AsterArt.OPERATOR_BARRIER
const SEATS := {Kind.RIFLE: -.62, Kind.SNIPER: -.75, Kind.LMG: -.655}
const RUBBER := Color("#21242a")
const STEEL := Color("#545b60")
const SAND := Color("#b49b72")

var active := false
var feet := PackedVector3Array()
var root := Node3D.new()
var _legs: Array[Node3D] = []
var _shoes: Array[Node3D] = []
var _yaw := 0.
var _pitch := 0.
var _anchor := Vector3.ZERO
var _delay := 0.
var _blend := 0.
var _held := false
var _kind := -1


func setup(slot: Node3D) -> void:
	root.name = "Bipod"
	slot.add_child(root)
	AsterArt.box(root, Vector3(.104, .03, .061), Vector3.ZERO, RUBBER)
	for side: float in [-1., 1.]:
		var leg := Node3D.new()
		root.add_child(leg)
		_legs.append(leg)
		AsterArt.primitive(leg, "cylinder", Vector3(.023, .99, .023), Vector3.DOWN * .5, STEEL)
		AsterArt.primitive(leg, "cylinder", Vector3(.032, .53, .032), Vector3.DOWN * .285, RUBBER)
		AsterArt.primitive(leg, "cylinder", Vector3(.036, .064, .036), Vector3.DOWN * .554, SAND)
		var pin := AsterArt.primitive(root, "cylinder", Vector3(.039, .026, .039), Vector3(.048 * side, 0, 0), SAND)
		pin.rotation.z = PI / 2
		_shoes.append(AsterArt.box(root, Vector3(.057, .025, .058), Vector3.ZERO, RUBBER))
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = AsterModels.VIEWMODEL_LAYER
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.hide()


func release(wait_for_trigger := false) -> void:
	active = false
	_held = wait_for_trigger
	_delay = 0.


func constrain(player: CharacterBody3D) -> void:
	if active:
		var limit := deg_to_rad(Config.BIPOD_YAW)
		player.rotation.y = _yaw + clampf(angle_difference(_yaw, player.rotation.y), -limit, limit)
		player.eye.rotation.x = clampf(player.eye.rotation.x, _pitch - deg_to_rad(Config.BIPOD_DOWN),
			_pitch + deg_to_rad(Config.BIPOD_UP))


func tick(player: CharacterBody3D, delta: float, aiming: bool, moving: bool) -> void:
	var kind: int = player.weapons.primary
	var allowed: bool = player.tool == 1 and SEATS.has(kind)
	root.visible = allowed and not player.scoped()
	if not aiming:
		_held = false
	if not aiming or not allowed or moving or player.reload_left > 0. or not player.is_on_floor():
		release(aiming and (moving or _held))
	elif not active and not _held and player.aim_amount > .65:
		_delay -= delta
		if _delay <= 0.:
			_delay = .18
			_find_support(player)
	if not allowed:
		_blend = 0.
		return
	var seat: float = SEATS[kind]
	if active:
		seat = clampf(root.get_parent_node_3d().to_local((feet[0] + feet[1]) * .5).z, seat, -.245)
	root.position = Vector3(0, -.048, seat)
	if active and (player.global_position.distance_to(_anchor) > .05 or kind != _kind or not _intact(player)):
		release(true)
	_blend = move_toward(_blend, 1. if active else 0., delta * 9.)
	for index in 2:
		var hinge := Vector3(-.043 if index == 0 else .043, 0, 0)
		var shoe := hinge + Vector3(hinge.x * .21, -.029, -.295)
		if _blend > 0. and feet.size() == 2:
			shoe = shoe.lerp(root.to_local(feet[index] + Vector3.UP * .0125), _blend)
		var leg := _legs[index]
		leg.transform = Transform3D(Basis(Quaternion(Vector3.DOWN, hinge.direction_to(shoe)))
			* Basis.from_scale(Vector3(1, hinge.distance_to(shoe), 1)), hinge)
		_shoes[index].position = shoe
		_shoes[index].global_basis = Basis(Vector3.UP, player.rotation.y) if active else root.global_basis


func _find_support(player: CharacterBody3D) -> void:
	var forward := -player.global_basis.z
	var step := player.global_basis.x * Config.BIPOD_HALF_WIDTH
	var eye: Vector3 = player.eye.global_position
	var world := player.get_world_3d()
	for i in 17:
		var top := eye + forward * (.40 + i * .058)
		var center := AsterArt.ray(world, top, top + Vector3.DOWN * 1.06, MASK)
		if center.is_empty() or center.normal.y < .91 or eye.y - center.position.y < .27:
			continue
		var point: Vector3 = center.position
		# There must be a drop on one side, and enough flat surface below
		# both pads. Thin pipes and isolated posts cannot hold the weapon.
		if _contact(world, point + forward * .34) and _contact(world, point - forward * .34):
			continue
		var width := forward * .037
		if not (_contact(world, point - step) and _contact(world, point + step)
				and _contact(world, point - step + width) and _contact(world, point + step + width)
				and _contact(world, point - step - width) and _contact(world, point + step - width)):
			continue
		var to := point + Vector3.UP * .035
		if not AsterArt.ray(world, eye, to, MASK).is_empty():
			continue
		# The hinge slides along the fore-end rail for close parapets.
		feet = PackedVector3Array([point - step, point + step])
		_anchor = player.global_position
		_yaw = player.rotation.y
		_kind = player.weapons.primary
		player._recoil = 0.
		player._set_view_kick(0.)
		_pitch = player.eye.rotation.x
		active = true
		return


func _intact(player: CharacterBody3D) -> bool:
	var world := player.get_world_3d()
	for foot in feet:
		if not _contact(world, foot):
			return false
		if root.global_position.distance_to(foot) > Config.BIPOD_MAX_LENGTH or root.global_position.y <= foot.y + .065:
			return false
	return true


func _contact(world: World3D, at: Vector3) -> bool:
	var hit := AsterArt.ray(world, at + Vector3.UP * .046, at + Vector3.DOWN * .046, MASK)
	return not hit.is_empty() and hit.normal.y > .9 and absf(hit.position.y - at.y) < .02
