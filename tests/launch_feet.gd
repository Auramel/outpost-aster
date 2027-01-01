extends "res://tests/fleet_deck.gd"
# Run like fleet_deck.gd with --script tests/launch_feet.gd.

func _roster() -> void:
	await super._roster()
	_berths()
	await _capture("ksm", Vector3(27.5, 16.299, -4.17), Vector3(27.55, 16.41, -5.56))
	await _capture("loader", Vector3(27.9, 16.29, -1.62), Vector3(27.9, 16.45, -.60), 52.)
	await _capture("scout", Vector3(28.1, 16.27, 4.2), Vector3(31.3, 16.61, 3.10), 49.)
	await _capture("scout_stands", Vector3(29.5, 16.54, 3.98), Vector3(31.3, 16.61, 3.1), 54.)
	await _capture("view", Vector3(26.65, 17.8, 1.22), Vector3(30.8, 16.4, -2.62), 62.)

func _upgrades() -> void:
	await super._upgrades()
	_check_contact(engineers.robots[0]._claw)

func _berths() -> void:
	var count := 0
	var cradles := 0
	for parent: Node3D in [engineers, loaders, game.recon]:
		for slab in parent.get_children():
			if not slab is MeshInstance3D or slab.material_override != AsterModels.deck_finish():
				continue
			count += 1
			var base := slab.get_node_or_null("Plinth") as MeshInstance3D
			_check(base != null and base.is_visible_in_tree(), "visible berth plinth")
			if not base:
				continue
			var bottom := base.global_position.y + base.get_aabb().position.y
			var start := base.global_position
			var deck := AsterArt.ray(game.get_world_3d(), start, start + Vector3.DOWN, AsterArt.SOLID | AsterArt.ACCESS)
			_check(not deck.is_empty() and bottom <= deck.position.y and bottom >= deck.position.y - .03, "plinth seats into deck")
			for rest: MeshInstance3D in slab.find_children("Cradle*", "MeshInstance3D", false, false):
				cradles += 1
				var bounds := rest.global_transform * rest.get_aabb()
				_check(bounds.position.y <= start.y + slab.get_aabb().end.y, "cradle seated on berth")
				if parent == game.recon:
					var hull := game.recon.flight._rig.get_node("Hull") as MeshInstance3D
					var underside := hull.mesh.generate_triangle_mesh().intersect_ray(hull.to_local(rest.global_position), Vector3.UP)
					_check(not underside.is_empty() and absf(hull.to_global(underside.position).y - bounds.end.y) < .01, "support under scout fuselage")
	_check(count == 17 and cradles == 10, "six engineering berths, ten couriers, one four-point scout berth")
	for robot in engineers.robots:
		_check_contact(robot._claw)
	for drone in loaders.drones:
		_check_contact(drone.get_node("Loader/Hull"))

func _check_contact(part: MeshInstance3D) -> void:
	var low := Vector3.INF
	for v in part.mesh.get_faces():
		var vertex := part.to_global(v)
		if vertex.y < low.y:
			low = vertex
	var hit := AsterArt.ray(game.get_world_3d(), low + Vector3.UP * .02, low + Vector3.DOWN * .02, AsterArt.OPERATOR_BARRIER)
	_check(not hit.is_empty() and absf(hit.position.y - low.y) < .01, "parked contact " + str(part.get_path()))
