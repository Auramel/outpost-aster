extends "res://tests/canyon_sand_step.gd"

# Captured examples retain the precision of GDScript's str(Vector3).
# Re-check all raw survey alarms at full precision in the live diagnostic copy.
const RECORDED := [
	[9702, 1502718501625, Vector3(-34.47371, 2.519006, 129.0624), Vector3(-34.45164, 2.510421, 129.0075)],
	[9702, 1974862936896, Vector3(-34.47371, 2.519004, 129.0624), Vector3(-34.45164, 2.510424, 129.0075)],
	[9702, 2224373704899, Vector3(-34.47519, 2.513211, 129.0508), Vector3(-34.45244, 2.510998, 128.9954)],
	[9703, 1502718501625, Vector3(-34.45164, 2.510421, 129.0075), Vector3(-34.42766, 2.510643, 128.948)],
]

func _run() -> void:
	seed(83)
	AsterSettings.config_path = OS.get_temp_dir().path_join("hq10-points-%d.cfg" % OS.get_process_id())
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	assault = game.assault
	game.set_physics_process(false)
	assault.set_physics_process(false)
	game.player.alive = false
	await physics_frame
	await physics_frame
	_check(Engine.physics_ticks_per_second == 60, "requires 60 Hz")
	_check(game.has_meta(AsterRedCanyon.SAND_STEP), "authored sand collision bodies registered")
	var walker := _spawn(0., 36., Kind.GROUND)
	await physics_frame
	var shape := walker.get_child(0) as CollisionShape3D
	var capsule := shape.shape as CapsuleShape3D
	_check(is_equal_approx(capsule.radius, .52) and is_equal_approx(capsule.height, 1.13) \
		and is_equal_approx(shape.position.y, .58), "ground body capsule")
	var query := KinematicCollision3D.new()
	var rows := []
	for sample: Array in RECORDED:
		var at: Vector3 = sample[3]
		var row := _diagnostic_ground(walker, at, query)
		row.step = sample[0]
		row.actor = sample[1]
		row.before = _diagnostic_ground(walker, sample[2], query)
		# A centre ray is a geometric witness only, never the capsule oracle.
		var top := Vector3(at.x, maxf(at.y, row.survey_y) + 2., at.z)
		var ray := PhysicsRayQueryParameters3D.create(top, at + Vector3.DOWN * 2., AsterArt.SOLID)
		var hit := walker.get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty():
			row.ray_y = hit.position.y
			row.ray_collider = str(hit.collider.get_path())
			row.ray_normal = _diagnostic_xyz(hit.normal)
		rows.append(row)
		print("GROUND POINT ", JSON.stringify(row, "", true, true))
		_check(bool(row.ok), "recorded endpoint step=%d actor=%d" % [sample[0], sample[1]])
	var stats := {"records":rows.size(), "failures":failures, "capsule_radius":capsule.radius,
		"capsule_height":capsule.height, "capsule_center_y":shape.position.y, "mask":walker.collision_mask,
		"safe_margin":walker.safe_margin, "seed":83, "kind":"GROUND", "project":ProjectSettings.globalize_path("res://")}
	print("GROUND SUMMARY ", JSON.stringify(stats))
	current_scene = null
	game.queue_free()
	for i in 6:
		await process_frame
	quit(int(failures != 0))

static func _diagnostic_xyz(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

static func _diagnostic_sweep(actor: AsterBug, at: Vector3, start_y: float, stop_y: float, query: KinematicCollision3D) -> Dictionary:
	var from := actor.global_transform
	from.origin = Vector3(at.x, start_y, at.z)
	var motion := Vector3.DOWN * (start_y - stop_y)
	var result := {"from_y":start_y, "to_y":stop_y, "safe_margin":actor.safe_margin,
		"mask":actor.collision_mask, "hit":false, "ok":false}
	if not actor.test_move(from, motion, query, actor.safe_margin):
		return result
	var body := query.get_collider() as Node
	var normal := query.get_normal()
	var foot := from.origin + query.get_travel()
	var error := absf(foot.y - at.y)
	var travel_error := foot.distance_to(at)
	var sand := actor._sand != null and actor._sand._sand.has(query.get_collider_rid())
	result.hit = true
	result.collider = str(body.get_path()) if body != null else str(query.get_collider_rid())
	result.sand = sand
	result.normal = _diagnostic_xyz(normal)
	result.touch = _diagnostic_xyz(query.get_position())
	result.foot = _diagnostic_xyz(foot)
	result.delta_y_mm = (foot.y - at.y) * 1000.
	result.error_mm = error * 1000.
	result.distance_mm = travel_error * 1000.
	result.ok = sand and normal.y >= AsterRedCanyon.SandStep.MIN_UP and error < .004 and travel_error < .004
	return result

static func _diagnostic_ground(actor: AsterBug, at: Vector3, query: KinematicCollision3D) -> Dictionary:
	var survey := AsterRedCanyon.height(at.x, at.z, -INF)
	# The short sweep is the independent HQ-9 support check. Also approach
	# from above the survey to reject a buried body under a second surface.
	var local := _diagnostic_sweep(actor, at, at.y + .05, at.y - .05, query)
	var upper := _diagnostic_sweep(actor, at, maxf(at.y, survey) + .50, at.y - .50, query)
	return {"position":_diagnostic_xyz(at), "survey_y":survey, "survey_gap_mm":(survey - at.y) * 1000.,
		"alarm":at.y + .20 < survey, "local":local, "upper":upper, "ok":bool(local.ok) and bool(upper.ok)}
