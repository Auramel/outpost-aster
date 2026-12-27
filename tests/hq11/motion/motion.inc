
	# HQ-11, diagnostic copy only. A owns _contact. The two other
	# preallocated result objects are never used by the game.
	class Answer:
		var us := 0
		var hit := false
		var normal := Vector3.ZERO
		var rid: RID
		var travel := Vector3.ZERO
		var pos := Vector3.ZERO
		var shape := -1
		var count := 0
		var collider := 0
		var velocity := Vector3.ZERO
		var remainder := Vector3.ZERO
		var depth := 0.

		func inspect_a(value: KinematicCollision3D) -> void:
			if hit:
				count = value.get_collision_count()
				pos = value.get_position()
				shape = value.get_collider_shape_index()
				collider = value.get_collider_id()
				velocity = value.get_collider_velocity()
				remainder = value.get_remainder()
				depth = value.get_depth()

		func inspect_b(value: PhysicsTestMotionResult3D) -> void:
			if hit:
				count = value.get_collision_count()
				pos = value.get_collision_point()
				shape = value.get_collider_shape()
				collider = value.get_collider_id()
				velocity = value.get_collider_velocity()
				remainder = value.get_remainder()
				depth = value.get_collision_depth()

	const HQ_ORDERS := ["AB", "BA", "AC", "CA"]
	const HQ_N := 960
	const HQ_BLOCK := 120
	var _params := PhysicsTestMotionParameters3D.new()
	var _result := PhysicsTestMotionResult3D.new()
	var _other := KinematicCollision3D.new()
	var _a := Answer.new()
	var _b := Answer.new()
	var _c := Answer.new()
	var _running := false
	var _tick := -1
	var _base_frame := 0
	var _drift := 0
	var _seq := 0
	var _rows: Array[Dictionary] = []
	var _counts := PackedInt32Array()
	var _errors := {}
	var _examples := []
	var _distance := 0.
	var _point_error := 0.
	var _normal_error := 0.
	var _kinds := {}

	func hq_start() -> void:
		_params.motion = DOWN
		_params.max_collisions = 1
		_params.recovery_as_collision = false
		_params.collide_separation_ray = false
		_counts.resize(HQ_N)
		for block in HQ_N / HQ_BLOCK:
			for order: String in HQ_ORDERS:
				_rows.append({"block":block, "order":order, "calls":0, "a_us":0, "other_us":0,
					"hits":0, "accepted":0, "server_hits":0, "server_accepted":0, "controls":0,
					"control_hits":0, "control_accepted":0})
		_base_frame = Engine.get_physics_frames()

	func hq_tick() -> void:
		_tick += 1
		_running = _tick < HQ_N
		_seq = 0
		if Engine.get_physics_frames() != _base_frame + _tick + 1:
			_drift += 1

	# Cost includes the live body arguments and all three result fields
	# consumed by A. Read travel on every hit for identical branch shape.
	# Keep all accounting, secondary fields and comparisons out of the timers.
	func _query_a(body: CharacterBody3D, origin: Transform3D, value: KinematicCollision3D, side: Answer) -> void:
		var n := Vector3.ZERO
		var rid := RID()
		var travel := Vector3.ZERO
		var start := Time.get_ticks_usec()
		var found := body.test_move(origin, DOWN, value, body.safe_margin)
		if found:
			n = value.get_normal()
			rid = value.get_collider_rid()
			travel = value.get_travel()
		var elapsed := Time.get_ticks_usec() - start
		side.us = elapsed
		side.hit = found
		side.normal = n
		side.rid = rid
		side.travel = travel

	func _query_b(body: CharacterBody3D, origin: Transform3D, value: PhysicsTestMotionResult3D, side: Answer) -> void:
		var n := Vector3.ZERO
		var rid := RID()
		var travel := Vector3.ZERO
		var start := Time.get_ticks_usec()
		_params.from = origin
		_params.margin = body.safe_margin
		var found := PhysicsServer3D.body_test_motion(body.get_rid(), _params, value)
		if found:
			n = value.get_collision_normal()
			rid = value.get_collider_rid()
			travel = value.get_travel()
		var elapsed := Time.get_ticks_usec() - start
		side.us = elapsed
		side.hit = found
		side.normal = n
		side.rid = rid
		side.travel = travel

	# Same gate as the original SandStep.support below, including creases.
	func _accepted(side: Answer, origin: Transform3D, at: Vector3, up: Vector3) -> bool:
		if not side.hit or not _sand.has(side.rid) or side.normal.y < MIN_UP or side.normal.dot(up) < .995:
			return false
		var landing := origin.origin + side.travel
		return absf(side.travel.x) < .00001 and absf(side.travel.z) < .00001 and absf(landing.y - at.y) < .075 \
			and absf((landing - at).dot(up)) < .005

	func _fail(term: String, at: Vector3) -> void:
		_errors[term] = int(_errors.get(term, 0)) + 1
		if _examples.size() < 12:
			_examples.append({"tick":_tick, "serial":_seq, "at":str(at), "term":term})

	func _compare(side: Answer, accept: bool, reference: bool, origin: Transform3D, at: Vector3, label: String) -> void:
		if accept != reference:
			_fail(label + "_accept", at)
		if _a.hit != side.hit:
			_fail(label + "_hit", at)
			return
		if not side.hit:
			return # No valid contact fields on a miss.
		if _a.count != 1 or side.count != 1:
			_fail(label + "_count", at)
		if _a.rid != side.rid:
			_fail(label + "_rid", at)
		if _a.collider != side.collider:
			_fail(label + "_object", at)
		if _a.shape != side.shape:
			_fail(label + "_shape", at)
		if _a.travel != side.travel:
			_fail(label + "_travel", at)
		if _a.normal != side.normal:
			_fail(label + "_normal", at)
		if _a.pos != side.pos:
			_fail(label + "_point", at)
		if _a.velocity != side.velocity:
			_fail(label + "_velocity", at)
		if _a.remainder != side.remainder:
			_fail(label + "_remainder", at)
		if _a.depth != side.depth:
			_fail(label + "_depth", at)
		var offset := (origin.origin + _a.travel).distance_to(origin.origin + side.travel)
		_distance = maxf(_distance, offset)
		_point_error = maxf(_point_error, _a.pos.distance_to(side.pos))
		_normal_error = maxf(_normal_error, _a.normal.distance_to(side.normal))
		if offset >= .004:
			_fail(label + "_4mm", at)

	func _motion(body: CharacterBody3D, origin: Transform3D, at: Vector3, up: Vector3) -> bool:
		# Alternate the timed pair within each tick. Rotate the first
		# actor and reverse interleaving between adjacent blocks.
		var block := floori(float(_tick) / HQ_BLOCK)
		var code := (_tick + block + (_seq if block % 2 == 0 else -_seq)) & 3
		_seq += 1
		match code:
			0:
				_query_a(body, origin, _contact, _a)
				_query_b(body, origin, _result, _b)
			1:
				_query_b(body, origin, _result, _b)
				_query_a(body, origin, _contact, _a)
			2:
				_query_a(body, origin, _contact, _a)
				_query_a(body, origin, _other, _c)
			3:
				_query_a(body, origin, _other, _c)
				_query_a(body, origin, _contact, _a)
		if code >= 2:
			# Check B on every input. Its warmed third call is never priced.
			_query_b(body, origin, _result, _b)
		_a.inspect_a(_contact)
		_b.inspect_b(_result)
		var row := _rows[4*block + code]
		var accepted := _accepted(_a, origin, at, up)
		var server := _accepted(_b, origin, at, up)
		_compare(_b, server, accepted, origin, at, "AB")
		if _params.from != origin or _params.margin != body.safe_margin or body.global_transform.origin != at:
			_fail("request", at)
		# A has one capsule for both eligible kinds. The server exposes
		# its local shape as an index, in addition to the contacted shape.
		if _b.hit and (PhysicsServer3D.body_get_shape_count(body.get_rid()) != 1 or _result.get_collision_local_shape() != 0):
			_fail("local_shape", at)
		if code >= 2:
			_c.inspect_a(_other)
			var control := _accepted(_c, origin, at, up)
			_compare(_c, control, accepted, origin, at, "AA")
			row.controls += 1
			row.control_hits += int(_c.hit)
			row.control_accepted += int(control)
		_counts[_tick] += 1
		var kind: int = body.get(&"kind")
		_kinds[kind] = int(_kinds.get(kind, 0)) + 1
		row.calls += 1
		row.a_us += _a.us
		row.other_us += _b.us if code < 2 else _c.us
		row.hits += int(_a.hit)
		row.accepted += int(accepted)
		row.server_hits += int(_b.hit)
		row.server_accepted += int(server)
		return _a.hit

	func hq_end(window: Dictionary, scene: String, key: int) -> void:
		_running = false
		print("HQ11_MOTION ", JSON.stringify({"scene":scene, "key":key, "ticks":_tick + 1,
			"base_frame":_base_frame, "drift":_drift, "start":window.start.clock, "end":window.end.clock,
			"begin_us":window.begin_us, "end_us":window.end_us,
			"backend":ProjectSettings.get_setting_with_override("physics/3d/physics_engine"),
			"engine":Engine.get_version_info().string, "max_collisions":_params.max_collisions,
			"down":_params.motion == DOWN, "recovery":_params.recovery_as_collision,
			"separation_ray":_params.collide_separation_ray, "exclude_bodies":_params.exclude_bodies.size(),
			"exclude_objects":_params.exclude_objects.size(), "kinds":_kinds,
			"max_offset_m":_distance, "max_point_m":_point_error, "max_normal":_normal_error,
			"errors":_errors, "examples":_examples, "counts":Array(_counts), "rows":_rows}))
