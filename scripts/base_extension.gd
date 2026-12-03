class_name AsterBaseExtension
extends RefCounted

const FREIGHT_X := 57.0

static func build_freight_yard(world: Node3D, front: float) -> void:
	var depot := Node3D.new()
	depot.name = "FreightDistrict"
	world.add_child(depot)
	var gate := Node3D.new()
	gate.name = "SealedFreightGate"
	gate.position = Vector3(FREIGHT_X, .015, front)
	depot.add_child(gate)
	AsterModels.attach(gate, &"freight_gantry")
	AsterModels.attach(gate, &"freight_leaf")
	AsterArt.collider(gate, Vector3(20.6, 8.31, 1.28), Vector3(0, 4.15, 0), AsterArt.SOLID)
	AsterArt.collider(gate, Vector3(20.58, 8.60, 5.24), Vector3(0, 12.60, -.62), AsterArt.SOLID)
	AsterArt.collider(depot, Vector3(184, 15.5, 1.10), Vector3(0, 4.7, -17.85), AsterArt.SOLID)

	_paving(depot, Vector3(1, .01, -31), Vector2(143, 8.8))
	_paving(depot, Vector3(-2, .01, -61), Vector2(136, 7.2))
	for x: float in [-53, -20, 17, 55]:
		_paving(depot, Vector3(x, .012, -53), Vector2(6.4, 61))
	_paving(depot, Vector3(FREIGHT_X, .014, -7.5), Vector2(12.85, 49.2))
	AsterModels.attach(depot, &"freight_apron", Vector3(39, .027, -74.0), Vector3(1.22, 1, 1.0))
	var hangars: Array[Transform3D] = []
	var garages: Array[Transform3D] = []
	var reservoirs: Array[Transform3D] = []
	for spec: Vector4 in [
		Vector4(-65, -44, 1.06, 1), Vector4(-36, -44, .86, 1), Vector4(1, -43, 1, 1),
		Vector4(38, -44, 1.32, 1), Vector4(68, -43, .92, 1), Vector4(-70, -75, .95, -1),
		Vector4(-39, -75, 1.22, -1), Vector4(-4, -74, .94, -1), Vector4(69, -74, 1.02, -1),
	]:
		var orientation := Basis(Vector3.UP, 0 if spec.w > 0 else PI)
		hangars.append(Transform3D(orientation.scaled_local(Vector3(spec.z, 1.0 if spec.w > 0 else 1.24, 1.15)),
			Vector3(spec.x, .012, spec.y)))
	for x: float in [-76, -70, -43, -37, -12, -6, 6, 12, 28, 34, 66, 72]:
		garages.append(Transform3D(Basis(Vector3.UP, PI).scaled_local(Vector3(1.16, 1.14 + .1 * sin(x), 1.1)), Vector3(x, .018, -23.8)))
	for center: Vector3 in [Vector3(-32, 0, -54), Vector3(20, 0, -53.2), Vector3(-13, 0, -82)]:
		for lane in range(3):
			var at := center + Vector3((lane - 1) * 7.65, 0.024, 0)
			reservoirs.append(Transform3D(Basis(Vector3.UP, lane * .38), at))
			var pipe := AsterArt.primitive(depot, "cylinder", Vector3(.32, 5.0, .32), at + Vector3(0, 3.3, 4.64), AsterArt.METAL)
			pipe.rotation.x = PI * .5
		var header := AsterArt.primitive(depot, "cylinder", Vector3(.42, 22.2, .42), center + Vector3(0, 3.3, 6.4), AsterArt.METAL)
		header.rotation.z = PI * .5
	AsterModels.scatter(depot, &"freight_hangar", hangars)
	AsterModels.scatter(depot, &"engineer_garage", garages)
	AsterModels.scatter(depot, &"freight_reservoir", reservoirs)

static func _paving(parent: Node3D, at: Vector3, size: Vector2) -> void:
	var paving := AsterArt.box(parent, Vector3(size.x, .092, size.y), at - Vector3.UP * .024, AsterArt.METAL)
	paving.material_override = AsterEnvironmentInfrastructure.road_finish()
	paving.set_instance_shader_parameter(&"road_half_extents", size * .5)
