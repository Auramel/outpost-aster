
var _h12_trace: FileAccess
var _h12_first := {}
var _h12_cases: FileAccess

func _h12_body(body: PhysicsBody3D, index: int) -> Array:
	var rid := body.get_rid()
	var shape := PhysicsServer3D.body_get_shape(rid, index)
	var local := PhysicsServer3D.body_get_shape_transform(rid, index)
	var pose := body.global_transform
	var owner := body.shape_find_owner(index)
	var node := body.shape_owner_get_owner(owner) as Node
	var dimensions: Array = []
	if node is CollisionShape3D and node.shape is CapsuleShape3D:
		var capsule := node.shape as CapsuleShape3D
		dimensions = [capsule.radius, capsule.height]
	return [rid.get_id(), body.get_instance_id(), str(body.get_path()), body.get_class(),
		body.generation if body is AsterBug else -1, PhysicsServer3D.body_get_collision_layer(rid),
		PhysicsServer3D.body_get_collision_mask(rid), index, shape.get_id(), PhysicsServer3D.shape_get_type(shape),
		str(node.get_path()) if node != null else "", dimensions,
		[local.origin, local.basis.x, local.basis.y, local.basis.z],
		[pose.origin, pose.basis.x, pose.basis.y, pose.basis.z]]

func _h12_hit(hit: KinematicCollision3D, index: int = 0) -> Array:
	var actor := hit.get_collider(index) as PhysicsBody3D
	var rid := hit.get_collider_rid(index)
	var shape := hit.get_collider_shape_index(index)
	var binding: Array = []
	if actor != null and actor.get_rid() == rid and shape >= 0 and shape < PhysicsServer3D.body_get_shape_count(rid):
		binding = _h12_body(actor, shape)
	return [rid.get_id(), hit.get_collider_id(index), shape, binding, hit.get_position(index),
		hit.get_normal(index), hit.get_travel()]

func _h12_record(bug: AsterBug, phase: String, operation: String, author: AsterBug) -> void:
	if _h11_wadi == null:
		return
	var p := bug.global_position
	var contacts: Array = []
	if phase == "post" and bug._siege_slide:
		for i in bug.get_slide_collision_count():
			var slide := bug.get_slide_collision(i)
			for j in slide.get_collision_count():
				contacts.append(_h12_hit(slide, j))
	elif phase == "post" and operation == "sand":
		contacts.append(_h12_hit(bug._sand._contact))
	var short: Array = []
	var upper: Array = []
	var y := 0.
	var sampled := step >= 9582 and Vector2(p.x + 34.45, p.z - 129.01).length() <= 6. and bug.state != &"carried"
	if sampled:
		y = AsterRedCanyon.height(p.x, p.z, p.y)
		short = _h11_check(bug, .05, .1)
		upper = _h11_check(bug, maxf(0., y - p.y) + .50, maxf(0., y - p.y) + 1.)
		_h11_floor(bug, phase, phase == "post" and bug._siege_slide, y, short, upper)
	var row := [step, bug.get_instance_id(), bug.generation, phase, bug.state, p, bug.velocity,
		bug.is_on_floor(), bug._h12_last, [operation, author.get_instance_id(), author.generation, contacts],
		[_h12_body(bug, 0), bug.safe_margin, y, Engine.get_physics_frames()], short, upper]
	if sampled:
		var cases: Array = []
		for hit: Array in [short, upper]:
			if hit.is_empty():
				cases.append("missing")
			elif not hit[2]:
				cases.append("other")
			elif p.distance_to(hit[0]) * 1000. >= 4.:
				cases.append("offset")
		var fresh: Array = []
		for label: String in cases:
			if not _h12_first.has(label):
				fresh.append(label)
				_h12_first[label] = step
		var replay: Array = []
		if not fresh.is_empty():
			# Same capsule, pose, world and margin. Never repeat a move or apply a correction.
			var ring := bug._h12_ring
			var history := ring.slice(bug._h12_head) + ring.slice(0, bug._h12_head)
			replay = [fresh, history, _h11_check(bug, .05, .1),
				_h11_check(bug, maxf(0., y - p.y) + .50, maxf(0., y - p.y) + 1.)]
			_h12_cases.store_var([row, replay])
		_h12_trace.store_var(row)
	if bug._h12_ring.size() < 24:
		bug._h12_ring.append(row)
	else:
		bug._h12_ring[bug._h12_head] = row
		bug._h12_head = (bug._h12_head + 1) % 24
