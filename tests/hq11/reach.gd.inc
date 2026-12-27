
# One shot direction per living actor, through the actual cover and organ path.
# This changes query volume. Never install on clean timing or query profiles.
func _h11_population(camera: Camera3D) -> void:
	var world := camera.get_world_3d()
	var row := {"clock":assault.elapsed, "spawned":assault.h11_spawned, "live":0, "processing":0,
		"frustum":0, "visible":0, "registered":0, "aim_hit":0, "in_view_hit":0}
	for actor: AsterBug in assault.enemies:
		if actor.hp <= 0.:
			continue
		row.live += 1
		row.processing += int(actor.is_physics_processing() and actor.can_process())
		var point := actor.hit_point()
		var inside := camera.is_position_in_frustum(point)
		row.frustum += int(inside)
		row.visible += int(inside and actor._look.is_visible_in_tree() and actor.state != &"burrowing")
		var area := actor._direct_area
		if not is_instance_valid(area) or not area.is_inside_tree() or not (area.collision_layer & AsterArt.BUG_ORGAN):
			continue
		if PhysicsServer3D.area_get_space(area.get_rid()) != world.space:
			continue
		row.registered += 1
		var mask := AsterArt.SOLID | AsterArt.ACCESS | AsterArt.ENEMY
		var hit := AsterBallistics.trace(world, camera.global_position, point, mask)
		if hit.get("collider") == actor:
			row.aim_hit += 1
			row.in_view_hit += int(inside)
	print("HQ11 POPULATION ", JSON.stringify(row))
