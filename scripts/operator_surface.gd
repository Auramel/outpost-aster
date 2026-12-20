class_name AsterOperatorSurface
extends RefCounted

# Only the operator's walking and head-clearance queries see this layer.
# Leave weapon rays, maintenance targets and all flight paths as authored.
const Type = AsterTurretTuning.Type
static var _stationary: Dictionary[Mesh, ConcavePolygonShape3D] = {}


# A charger can cover 77 cm in one tick. At a sharp turn, extrapolating its
# previous velocity would move the rider further than the entire deck width.
# Sweep through the actual displacement instead, before normal player input.
class Rider:
	var _deck: StaticBody3D
	var _origin := Vector3.ZERO
	var _feet := Vector3.ZERO
	var _contact := KinematicCollision3D.new()

	func reset() -> void:
		_deck = null

	func carry(player: CharacterBody3D) -> void:
		if not is_instance_valid(_deck) or not _deck.is_visible_in_tree() or not player.global_position.is_equal_approx(_feet):
			_deck = null
			return
		var travel := _deck.global_position - _origin
		if travel.is_zero_approx():
			return
		player.add_collision_exception_with(_deck)
		player.move_and_collide(travel)
		player.remove_collision_exception_with(_deck)
		_deck.force_update_transform()

	func track(player: CharacterBody3D) -> void:
		var attached := is_instance_valid(_deck)
		_deck = null
		if not player.is_on_floor():
			return
		for i in player.get_slide_collision_count():
			if _boarding(player, player.get_slide_collision(i)):
				return
		# Stationary passengers can stay grounded by floor snap alone. Never
		# issue an extra physics query while the operator walks on terrain.
		if attached and player.test_move(player.global_transform, Vector3.DOWN * .05, _contact):
			_boarding(player, _contact)

	func _boarding(player: CharacterBody3D, contact: KinematicCollision3D) -> bool:
		for i in contact.get_collision_count():
			var body := contact.get_collider(i)
			if body != null and body.has_meta(&"operator_carrier") and contact.get_normal(i).y >= cos(player.floor_max_angle) - .001:
				_deck = body
				_origin = _deck.global_position
				_feet = player.global_position
				return true
		return false


static func _carrier(parent: Node3D) -> StaticBody3D:
	var deck := _body(parent)
	deck.set_meta(&"operator_carrier", true)
	return deck


static func _body(parent: Node3D, moving := false) -> StaticBody3D:
	var support: StaticBody3D
	if moving:
		var platform := AnimatableBody3D.new()
		platform.sync_to_physics = false # The parent moves in the physics tick.
		support = platform
	else:
		support = StaticBody3D.new()
	support.name = "OperatorSurface"
	support.collision_mask = 0
	support.set_meta(AsterArt.FOOTSTEP_SURFACE, &"metal")
	parent.add_child(support, true)
	# Covers turrets on fallen walls, wrecks, orders, payloads and parked cargo.
	support.visibility_changed.connect(_refresh.bind(support))
	_refresh(support)
	return support


static func _refresh(support: StaticBody3D) -> void:
	support.collision_layer = AsterArt.OPERATOR_BARRIER if support.is_visible_in_tree() else 0


static func _add(body: StaticBody3D, shape: Shape3D, center := Vector3.ZERO) -> void:
	var collider := CollisionShape3D.new()
	collider.position = center
	collider.shape = shape
	body.add_child(collider)


static func _box(body: StaticBody3D, size: Vector3, center: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	_add(body, shape, center)


static func _ring(body: StaticBody3D, radius: float, bottom: float, top: float) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = top - bottom
	_add(body, shape, Vector3.UP * ((top + bottom) * .5))


# Cables share a mesh with the freight buildings. Keep the actual sag, air
# between the strands and open spaces in the metalwork, including both sides.
static func stationary(part: MeshInstance3D, surface := &"metal") -> void:
	if not _stationary.has(part.mesh):
		var shell := part.mesh.create_trimesh_shape()
		shell.backface_collision = true
		_stationary[part.mesh] = shell
	var body := _body(part)
	body.set_meta(AsterArt.FOOTSTEP_SURFACE, surface)
	_add(body, _stationary[part.mesh])


static func equipment(part: MeshInstance3D, moving := false) -> void:
	var bounds := part.get_aabb()
	_box(_body(part, moving), bounds.size, bounds.get_center())


# Match the successive rims in the five GLBs. A single hull across the
# pedestal and head would remove the footholds needed for a second jump.
static func turret_base(base: Node3D, kind: int) -> void:
	var support := _body(base)
	match kind:
		Type.THRESHER:
			_ring(support, .68, 0, .20)
			_ring(support, .61, .20, .46)
			_ring(support, .52, .46, .63)
		Type.STINGER:
			_ring(support, 1.07, 0, .43)
			_ring(support, .79, .43, .55)
		Type.DRAGONFLY:
			_ring(support, 1.02, 0, .31)
			_ring(support, .70, .31, .54)
		Type.BULBA:
			_ring(support, .69, 0, .19)
			_ring(support, .50, .19, .33)
		Type.DREADNOUGHT:
			_ring(support, 1.92, 0, .61)
			_ring(support, 1.45, .61, .78)
			_ring(support, 1.20, .78, .90)


# Dimensions are in local metres at the yaw joint. Attach the moving parts
# to their actual pivots so pitch and recoil leave no stationary shelves.
static func turret_head(head: Node3D, kind: int) -> void:
	var support := _body(head, true)
	match kind:
		Type.THRESHER:
			_box(support, Vector3(1.48, .46, 1.08), Vector3(0, .02, 0))
			_box(support, Vector3(.38, .25, .46), Vector3(0, .36, .12))
		Type.STINGER:
			_box(support, Vector3(1.53, .67, 1.68), Vector3(0, -.11, .07))
			_box(support, Vector3(.77, .12, 1.44), Vector3(0, .27, 0))
			_box(support, Vector3(.68, .18, .64), Vector3(0, .42, .42))
		Type.DRAGONFLY:
			_box(support, Vector3(.92, .74, 1.34), Vector3(0, -.17, .03))
			_box(support, Vector3(.48, .34, .38), Vector3(0, .37, .11))
		Type.BULBA:
			_box(support, Vector3(.59, .66, .87), Vector3(0, -.30, 0))
		Type.DREADNOUGHT:
			_box(support, Vector3(3.47, 1.39, 2.95), Vector3(0, .88, .10))
			_box(support, Vector3(1.29, .29, 1.53), Vector3(0, 1.71, .58))


static func turret_guns(carriage: Node3D, kind: int) -> void:
	var support := _body(carriage, true)
	for side: float in [-1, 1]:
		match kind:
			Type.DRAGONFLY:
				_box(support, Vector3(.72, .66, 2.67), Vector3(side * .81, .04, -.73))
			Type.BULBA:
				_box(support, Vector3(.61, .54, 1.03), Vector3(side * .62, .065, -.01))
			Type.DREADNOUGHT:
				_box(support, Vector3(.57, .58, 3.35), Vector3(side * .73, 0, -3.025))


static func charger(drone: Node3D) -> void:
	var support := _carrier(drone)
	_box(support, Vector3(.74, .40, .54), Vector3(0, .185, -.01))
	for side: float in [-1, 1]:
		_box(support, Vector3(.283, .80, .49), Vector3(side * .465, 0, -.01))


static func engineer(drone: Node3D) -> void:
	var support := _carrier(drone)
	_box(support, Vector3(.53, .59, .87), Vector3(0, .44, 0))
	_box(support, Vector3(.18, .19, .20), Vector3(0, .824, 0))
	for side: float in [-1, 1]:
		_box(support, Vector3(.31, .307, .67), Vector3(side * .37, .536, .092))


static func courier(drone: Node3D) -> void:
	var support := _carrier(drone)
	_box(support, Vector3(.86, 1.17, 3.48), Vector3(0, .875, 0))
	for side: float in [-1, 1]:
		_box(support, Vector3(1.37, .55, 1.88), Vector3(side * 1.04, .79, .29))


static func scout(drone: Node3D) -> void:
	var support := _carrier(drone)
	_box(support, Vector3(1.49, 1.02, 4.07), Vector3(0, .211, 0))
	for side: float in [-1, 1]:
		_box(support, Vector3(1.27, .79, 2.35), Vector3(side * 1.38, .108, .38))
