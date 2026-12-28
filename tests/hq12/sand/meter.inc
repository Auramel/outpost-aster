	# Facade for the isolated diagnostic only. The caller commits A exactly once.
	class Reading:
		var us := 0
		var success := false
		var point := Vector3.ZERO
		var normal := Vector3.ZERO

	const N := 960
	const WIDTH := 32
	var _a: H12Reference
	var _b: H12Native
	var _c: H12Reference
	var _proof: H12Witness
	var _sand: Dictionary[RID, bool]
	var point: Vector3
	var normal: Vector3
	var _ra := Reading.new()
	var _rb := Reading.new()
	var _rc := Reading.new()
	var _tick := -1
	var _first := 0
	var _seq := 0
	var _drift := 0
	var _window := false
	var _warming := false
	var _warm := 0
	var _calls := 0
	var _applied := 0
	var _refused := 0
	var _counts := PackedInt32Array()
	var _rows := PackedByteArray()
	var _errors := {}
	var _samples := []
	var _max_point := 0.0
	var _max_normal := 0.0
	var _max_contact := 0.0
	var _max_origin := 0.0

	func _init(terrain: Array[RID]) -> void:
		_a = H12Reference.new(terrain)
		_b = H12Native.new(terrain)
		_c = H12Reference.new(terrain)
		_proof = H12Witness.new(terrain)
		_sand = _a._sand

	func h12_warm() -> void:
		_warming = true
		_b.point = _a.point
		_b.normal = _a.normal
		_c.point = _a.point
		_c.normal = _a.normal
		_proof.point = _a.point
		_proof.normal = _a.normal

	func h12_start() -> void:
		_rows.resize(1600000 * WIDTH)
		_counts.resize(N)
		_warming = false
		_first = Engine.get_physics_frames()

	func h12_tick() -> void:
		_tick += 1
		_seq = 0
		_window = _tick < N
		if Engine.get_physics_frames() != _first + _tick + 1:
			_drift += 1

	func _read_a(solver: H12Reference, reading: Reading, body: CharacterBody3D, at: Vector3, motion: Vector3, up: Vector3) -> void:
		var clock := Time.get_ticks_usec()
		var accepted := solver.support(body, at, motion, up)
		var landing := solver.point if accepted else Vector3.ZERO
		var ground := solver.normal if accepted else Vector3.ZERO
		reading.us = Time.get_ticks_usec() - clock
		reading.success = accepted
		reading.point = landing
		reading.normal = ground

	func _read_b(solver: H12Native, reading: Reading, body: CharacterBody3D, at: Vector3, motion: Vector3, up: Vector3) -> void:
		var clock := Time.get_ticks_usec()
		var accepted := solver.support(body, at, motion, up)
		var landing := solver.point if accepted else Vector3.ZERO
		var ground := solver.normal if accepted else Vector3.ZERO
		reading.us = Time.get_ticks_usec() - clock
		reading.success = accepted
		reading.point = landing
		reading.normal = ground

	func _fail(label: String, body: CharacterBody3D, left: Variant, right: Variant) -> void:
		_errors[label] = int(_errors.get(label, 0)) + 1
		if _samples.size() < 20:
			_samples.append({"term":label, "tick":_tick, "serial":_seq, "id":str(body.get_instance_id()),
				"generation":body.get(&"generation"), "at":str(body.global_position), "a":str(left), "other":str(right),
				"point_delta":_a.point.distance_to(_b.point), "normal_delta":_a.normal.distance_to(_b.normal),
				"phase":_proof.phase, "native_phase":_b._result.z.y})

	func _contacts(body: CharacterBody3D, other: KinematicCollision3D, label: String) -> void:
		var hit := _a._contact
		if hit.get_collision_count() != 1 or other.get_collision_count() != 1:
			_fail(label + "_count", body, hit.get_collision_count(), other.get_collision_count())
			return
		if hit.get_collider_rid() != other.get_collider_rid():
			_fail(label + "_rid", body, hit.get_collider_rid(), other.get_collider_rid())
		if hit.get_collider_id() != other.get_collider_id():
			_fail(label + "_object", body, hit.get_collider_id(), other.get_collider_id())
		if hit.get_collider_shape_index() != other.get_collider_shape_index():
			_fail(label + "_shape", body, hit.get_collider_shape_index(), other.get_collider_shape_index())
		if hit.get_normal() != other.get_normal():
			_fail(label + "_normal", body, hit.get_normal(), other.get_normal())
		if hit.get_travel() != other.get_travel():
			_fail(label + "_travel", body, hit.get_travel(), other.get_travel())
		if hit.get_position() != other.get_position():
			_fail(label + "_position", body, hit.get_position(), other.get_position())
		if hit.get_remainder() != other.get_remainder():
			_fail(label + "_remainder", body, hit.get_remainder(), other.get_remainder())
		if hit.get_collider_velocity() != other.get_collider_velocity():
			_fail(label + "_velocity", body, hit.get_collider_velocity(), other.get_collider_velocity())
		if hit.get_depth() != other.get_depth():
			_fail(label + "_depth", body, hit.get_depth(), other.get_depth())
		_max_contact = maxf(_max_contact, hit.get_position().distance_to(other.get_position()))

	func _compare(body: CharacterBody3D, control: bool, witnessed: bool) -> void:
		var phase := _proof.phase
		var native := _b._result.z
		if native.y != phase or phase <= 0 or phase > 11:
			_fail("phase", body, phase, native.y)
		if _ra.success != _rb.success or _ra.success != witnessed or witnessed != (phase == 11):
			_fail("decision", body, _ra.success, [_rb.success, witnessed])
		if _a.point != _b.point or _ra.point != _rb.point or _a.point != _proof.point:
			_fail("point", body, _a.point, [_b.point, _proof.point])
		if _a.normal != _b.normal or _ra.normal != _rb.normal or _a.normal != _proof.normal:
			_fail("normal", body, _a.normal, [_b.normal, _proof.normal])
		_max_point = maxf(_max_point, _a.point.distance_to(_b.point))
		_max_normal = maxf(_max_normal, _a.normal.distance_to(_b.normal))
		if control and (_ra.success != _rc.success or _a.point != _c.point or _a.normal != _c.normal):
			_fail("control", body, [_ra.success, _a.point, _a.normal], [_rc.success, _c.point, _c.normal])
		if phase >= 3:
			var box := _a._clearance.transform
			if box != _b._clearance.transform or box != _proof._clearance.transform or (control and box != _c._clearance.transform):
				_fail("box", body, box, _b._clearance.transform)
		if phase >= 4:
			# Velocity.y == 0 is a prerequisite of _step_on_sand. Both
			# paths use the same constant lift and unchanged body basis.
			var expected := _proof.request.origin
			var actual := Vector3(native.x, (body.global_position + Vector3.UP * LIFT).y, native.z)
			if expected != actual or _proof.request.basis != body.global_basis:
				_fail("origin", body, expected, actual)
			_max_origin = maxf(_max_origin, expected.distance_to(actual))
		if phase >= 5 and native.y >= 5:
			_contacts(body, _b._contact, "AB")
			_contacts(body, _proof._contact, "witness")
			if control:
				_contacts(body, _c._contact, "AA")

	func _observe(body: CharacterBody3D, at: Vector3, motion: Vector3, up: Vector3) -> bool:
		var block := maxi(0, floori(float(_tick) / 120.0))
		var code := (_tick + block + (_seq if block % 2 == 0 else -_seq)) & 3
		var before := body.global_transform
		var velocity := body.velocity
		var floor_state := body.is_on_floor()
		var start_errors := _errors.size()
		match code:
			0:
				_read_a(_a, _ra, body, at, motion, up)
				_read_b(_b, _rb, body, at, motion, up)
			1:
				_read_b(_b, _rb, body, at, motion, up)
				_read_a(_a, _ra, body, at, motion, up)
			2:
				_read_a(_a, _ra, body, at, motion, up)
				_read_a(_c, _rc, body, at, motion, up)
			3:
				_read_a(_c, _rc, body, at, motion, up)
				_read_a(_a, _ra, body, at, motion, up)
		if code >= 2:
			# The third read of B checks equivalence only. Never price it.
			_read_b(_b, _rb, body, at, motion, up)
		else:
			# Refusals can leave one or both public outputs unchanged.
			_c.point = _a.point
			_c.normal = _a.normal
		# Extra reference read identifies the individual rejection gate
		# without putting even one additional store in either timed method.
		var witnessed := _proof.support(body, at, motion, up)
		_compare(body, code >= 2, witnessed)
		if body.global_transform != before or at != before.origin or body.velocity != velocity or body.is_on_floor() != floor_state or motion.y != 0.0:
			_fail("world", body, before, body.global_transform)
		if _window:
			var pos := _calls * WIDTH
			if pos + WIDTH <= _rows.size():
				_rows.encode_u16(pos, _tick)
				_rows.encode_u8(pos + 2, code)
				_rows.encode_u8(pos + 3, int(body.get(&"kind")))
				_rows.encode_u32(pos + 4, _ra.us)
				_rows.encode_u32(pos + 8, _rb.us if code < 2 else _rc.us)
				_rows.encode_u8(pos + 12, _proof.phase)
				_rows.encode_u8(pos + 13, int(_b._result.z.y))
				_rows.encode_u8(pos + 14, int(_ra.success) | int(_rb.success) << 1 | int(code >= 2 and _rc.success) << 2 | int(witnessed) << 3)
				_rows.encode_u8(pos + 15, int(_errors.size() != start_errors))
				_rows.encode_u64(pos + 16, body.get_instance_id())
				_rows.encode_u32(pos + 24, int(body.get(&"generation")))
				_rows.encode_u32(pos + 28, _seq)
			else:
				_fail("overflow", body, pos, _rows.size())
			_counts[_tick] += 1
			_calls += 1
		else:
			_warm += 1
		_seq += 1
		return _ra.success

	func support(body: CharacterBody3D, at: Vector3, motion: Vector3, up: Vector3) -> bool:
		var accepted := _observe(body, at, motion, up) if _window or _warming else _a.support(body, at, motion, up)
		point = _a.point
		normal = _a.normal
		return accepted

	func h12_end(out: String, window: Dictionary) -> void:
		_window = false
		var binary := FileAccess.open(out + ".pairs", FileAccess.WRITE)
		binary.store_buffer(_rows.slice(0, _calls * WIDTH))
		binary.close()
		var report := FileAccess.open(out + ".sand", FileAccess.WRITE)
		report.store_string(JSON.stringify({"version":1, "calls":_calls, "warm":_warm, "counts":Array(_counts),
			"applied":_applied, "refused":_refused, "ticks":_tick + 1, "first_frame":_first, "drift":_drift,
			"begin_us":window.begin_us, "end_us":window.end_us, "errors":_errors, "examples":_samples,
			"max_point_m":_max_point, "max_normal":_max_normal, "max_contact_m":_max_contact,
			"max_origin_m":_max_origin, "backend":ProjectSettings.get_setting_with_override("physics/3d/physics_engine")}))
		report.close()
		print("HQ12_SAND ", _calls, " ", _applied, " ", _errors.size())
