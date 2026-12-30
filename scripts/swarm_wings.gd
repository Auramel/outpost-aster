extends RefCounted

# Detached R2 reference only. The hinge order matches AirJoint in swarm_wings.h.
# Preserve each mesh's local transform, including the rotated trailing membranes.
static func bindings(model: AsterFlyingBug) -> Dictionary:
	var hinges: Array = [model._look, model._tail, model._needle]
	hinges.append_array(model._jaws)
	hinges.append_array(model._flight_legs if model._flight_legs.size() else [null, null])
	hinges.append_array(model._wings)
	if model.kind == AsterBug.Kind.TRANSPORTER:
		var carrier := model as AsterSpecialFlyer
		hinges.append_array(carrier._grips)
		hinges.append_array(carrier._talons)
	var mounts := PackedVector3Array()
	for node: Node3D in hinges:
		mounts.append(node.position if node else Vector3.ZERO)
	var joints := PackedInt32Array()
	var meshes: Array[Transform3D] = []
	for piece in model._parts:
		joints.append(hinges.find(piece.visual.get_parent()))
		meshes.append(piece.visual.transform)
	return {"mounts": mounts, "joints": joints, "meshes": meshes}

# Sitting and dropping use the procedural joints instead of planted footfalls.
# The passenger's body placement is applied by the carrier's live rig in C++.
static func passenger(model: AsterBug, phase: float, held: bool) -> void:
	model._phase = phase
	model._stride_weight = 0.
	model._look.transform = Transform3D.IDENTITY
	if not held:
		model._chassis_lift = .008
		model._pose_body(0., 0., sin(phase))
	model._write_joints(not held, 0., 0., sin(phase), held)

static func warning(parent: Node3D, source: MeshInstance3D, count: int) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = source.mesh
	batch.instance_count = count
	batch.visible_instance_count = 0
	var view := MultiMeshInstance3D.new()
	view.name = &"EggPulse"
	view.multimesh = batch
	view.material_override = source.material_override
	view.cast_shadow = source.cast_shadow
	parent.add_child(view)
	return batch
