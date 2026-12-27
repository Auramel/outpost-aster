
# Shared trace schema. No Objects or RIDs are serialized. IDs in the trace
# are always those of the source scene, never the transient replay IDs.
const HQ_VERSION := "HQ11/world/1"
const HQ_LENGTH := 48
const HQ_NAMES := ["approach", "wall", "incident"]
const HQ_BODY := 0
const HQ_LOOK := 1
const HQ_META := 2
const HQ_JOIN := 3
const HQ_EXIT := 4
const HQ_GEO := 5
const HQ_REMOVE := 6

func _hq_desc(bug: AsterBug) -> Array:
	var shape_node := bug.get_child(0) as CollisionShape3D
	var capsule := shape_node.shape as CapsuleShape3D
	var area: Area3D = bug._direct_area
	var box_node := area.get_child(0) as CollisionShape3D
	var box := box_node.shape as BoxShape3D
	return [bug.state, bug.hp > 0., bug.collision_layer, bug.collision_mask,
		area.collision_layer, area.collision_mask, bug._look.visible,
		shape_node.transform, shape_node.disabled, capsule.radius, capsule.height, capsule.margin,
		box_node.transform, box_node.disabled, box.size, box.margin, area.transform,
		area.monitoring, area.monitorable, bug.generation, bug.kind, bug.motion_mode]

func _hq_digest(id: int, bug: AsterBug, desc: Array) -> int:
	return hash([id, bug.transform, bug._look.transform, desc])

func _hq_overrides() -> String:
	return str(ProjectSettings.get_setting_with_override("physics/3d/physics_engine"))

func _hq_world_space(node: CollisionObject3D) -> RID:
	if node is Area3D:
		return PhysicsServer3D.area_get_space(node.get_rid())
	return PhysicsServer3D.body_get_space(node.get_rid())

func _hq_shape_data(shape: Shape3D) -> Array:
	var data: Array = [shape.get_class(), shape.margin]
	if shape is BoxShape3D:
		data.append(shape.size)
	elif shape is CapsuleShape3D:
		data.append_array([shape.radius, shape.height])
	elif shape is CylinderShape3D:
		data.append_array([shape.radius, shape.height])
	elif shape is SphereShape3D:
		data.append(shape.radius)
	elif shape is ConvexPolygonShape3D:
		data.append(shape.points)
	elif shape is ConcavePolygonShape3D:
		data.append_array([shape.get_faces(), shape.backface_collision])
	return data
