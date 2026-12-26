
# SceneTree-only observer. Retain the stock roster, transitions, samples and
# garrison. No gameplay method or random source is called for target selection.
var _siege := {"attacks":0, "effective":0, "attack_hp":0., "by_kind":{}, "by_target":{},
	"first_strike":null, "first_wall_strike":null, "first_ground_wall_strike":null, "first_intrusion":null, "intrusions":[],
	"ground_entries":[], "walls":{}, "destroyed":[], "restored":[], "repaired_full":[],
	"core_damage":0., "core_repair":0., "issues":{}, "examples":{}, "window":{},
	"bo_awards":0, "award_count":0, "ko":null}
var _siege_grid := {}
var _siege_shapes := []
var _siege_ready := false

func _siege_failure(code: String, details: Array) -> void:
	var count := int(_siege.issues.get(code, 0))
	if count == 0:
		print("SIEGE ISSUE ", code, " step=", step, " details=", details)
		errors.append("siege/" + code)
		_siege.examples[code] = []
	_siege.issues[code] = count + 1
	if count < 4:
		_siege.examples[code].append([step, assault.elapsed if assault else 0., details])

func _siege_entry(actor: AsterBug, at: Vector3) -> void:
	_siege.ground_entries.append([assault.elapsed, actor.get_instance_id(), actor.state, at.x, at.y, at.z])

func _siege_intrusion(active: bool) -> void:
	_siege.intrusions.append([assault.elapsed, active])
	if active and _siege.first_intrusion == null:
		_siege.first_intrusion = assault.elapsed

func _siege_balance() -> Dictionary:
	return {"time":assault.elapsed, "core_hp":game.core.hp, "core_max":game.core.max_hp,
		"bo":game.combat_points, "kills":game.kills, "respawns":game.points,
		"reward_remainder":game._reward_remainder, "active":assault.enemies.size(),
		"attacks":_siege.attacks, "effective":_siege.effective, "bo_awards":_siege.bo_awards,
		"destroyed":_siege.destroyed.size(), "restored":_siege.restored.size(),
		"repaired_full":_siege.repaired_full.size(), "service":_service.duplicate()}

func _siege_begin() -> void:
	_siege.initial = _siege_balance()
	_siege_ready = true
	assault.intrusion_changed.connect(_siege_intrusion)
	var leaves := 0
	var bodies := 0
	for wall: AsterStructure in game.walls:
		var id := str(wall.get_instance_id())
		_siege.walls[id] = {"title":wall.title, "gate":wall.is_gate, "outwork":wall.is_outwork,
			"initial_hp":wall.hp, "max_hp":wall.max_hp, "damage":0., "repair":0., "repair_calls":0,
			"attacks":0, "destroyed":0, "restored":0, "repaired_full":0}
		if wall.is_gate:
			if wall._gate_leaves.size() != 2:
				_siege_failure("unexpected_gate_leaf_count", [wall.title, wall._gate_leaves.size()])
			for leaf in wall._gate_leaves:
				leaves += 1
				bodies += 1
				_siege_index(wall, leaf)
		else:
			bodies += 1
			_siege_index(wall, wall._solid)
	_siege.collision_shapes = _siege_shapes.size()
	_siege.gate_leaves = leaves
	_siege.wall_bodies = bodies
	print("SIEGE INDEX bodies=", bodies, " gate_leaves=", leaves, " shapes=", _siege_shapes.size())
	if _siege_shapes.size() < bodies:
		_siege_failure("incomplete_wall_index", [_siege_shapes.size(), bodies])

func _siege_index(wall: AsterStructure, body: CollisionObject3D) -> void:
	if not is_instance_valid(body):
		_siege_failure("missing_wall_body", [wall.title])
		return
	# Gate leaves attach a visual panel before the collision shape.
	var previous := _siege_shapes.size()
	for child in body.get_children():
		if child is CollisionShape3D:
			_siege_shape(wall, body, child)
	if _siege_shapes.size() == previous:
		_siege_failure("missing_wall_shape", [wall.title, str(body.get_path())])

func _siege_shape(wall: AsterStructure, body: CollisionObject3D, collider: CollisionShape3D) -> void:
	var hull := collider.shape
	if hull == null:
		_siege_failure("empty_wall_shape", [wall.title])
		return
	var bounds := AABB()
	var faces := PackedVector3Array()
	if hull is ConcavePolygonShape3D:
		faces = collider.global_transform * hull.get_faces()
		if faces.is_empty():
			_siege_failure("empty_wall_faces", [wall.title])
			return
		bounds = AABB(faces[0], Vector3.ZERO)
		for p in faces:
			bounds = bounds.expand(p)
	elif hull is BoxShape3D:
		var size: Vector3 = hull.size
		bounds = collider.global_transform * AABB(-.5 * size, size)
		if wall.is_gate:
			bounds = bounds.grow(wall._gate_leaf_width)
	else:
		_siege_failure("unsupported_wall_shape", [wall.title, hull.get_class()])
		return
	var item := {"wall":wall, "body":body, "collider":collider, "faces":faces,
		"bounds":bounds.grow(.001), "lines":[]}
	_siege_shapes.append(item)
	# Shoves travel up to .504 m. Longer segments are split before lookup.
	bounds = bounds.grow(1.)
	AsterBug._siege_wall_z = maxf(AsterBug._siege_wall_z, bounds.end.z)
	for x in range(floori(bounds.position.x / 2.), floori(bounds.end.x / 2.) + 1):
		for z in range(floori(bounds.position.z / 2.), floori(bounds.end.z / 2.) + 1):
			_siege_grid.get_or_add(Vector2i(x,z), []).append(item)

func _siege_segment(actor: AsterBug, origin: Vector3, destination: Vector3) -> void:
	var segments := maxi(1, ceili(origin.distance_to(destination)))
	if segments > 100:
		_siege_failure("extreme_displacement", [str(origin), str(destination)])
		return
	var offset := actor._siege_offset
	var a := origin + offset
	for i in segments:
		var b := destination + offset if segments == 1 else origin.lerp(destination, float(i + 1) / segments) + offset
		var cell := Vector2i(floori(a.x * .5), floori(a.z * .5))
		if _siege_grid.has(cell):
			for item: Dictionary in _siege_grid[cell]:
				if not item.wall.blocking or item.collider.disabled or (item.body.collision_layer & AsterArt.SOLID) == 0:
					continue
				var bounds: AABB = item.bounds
				if bounds.intersects_segment(a, b) == null:
					continue
				AsterBug._siege_wall_segments += 1
				if item.faces.is_empty():
					# Gate leaves can be moving while the gate is logically closed.
					var shape: CollisionShape3D = item.collider
					var size := (shape.shape as BoxShape3D).size
					var box := AABB(-.5 * size, size)
					if box.intersects_segment(shape.to_local(a), shape.to_local(b)) != null:
						_siege_failure("through_closed_leaf", [actor.get_instance_id(), item.wall.title, str(a), str(b)])
				else:
					item.lines.append([a, b, actor.get_instance_id(), step, assault.elapsed])
		a = b

func _siege_check_segments() -> void:
	# Defer all TriangleMesh allocations until after combat. Instance IDs
	# influence steering ties and body phases. No additional queries to Jolt.
	var checked := 0
	for item: Dictionary in _siege_shapes:
		if item.lines.is_empty():
			continue
		var mesh := TriangleMesh.new()
		var faces: PackedVector3Array = item.faces
		if not mesh.create_from_faces(Transform3D.IDENTITY.scaled(Vector3.ONE * AsterBug.SURFACE_SCALE) * faces):
			_siege_failure("bad_wall_mesh", [item.wall.title])
			continue
		for line: Array in item.lines:
			checked += 1
			if not mesh.intersect_segment(line[0] * AsterBug.SURFACE_SCALE, line[1] * AsterBug.SURFACE_SCALE).is_empty():
				_siege_failure("through_intact_wall", [line[2], item.wall.title, str(line[0]), str(line[1]), line[3], line[4]])
		item.lines.clear()
	_siege.wall_mesh_segments = checked

func _siege_wall_health(wall: AsterStructure, previous: float, repaired: bool) -> void:
	if not _siege_ready:
		return
	var change := wall.hp - previous
	if wall.is_core:
		if repaired:
			_siege.core_repair += change
		else:
			_siege.core_damage -= change
		return
	var row: Dictionary = _siege.walls[str(wall.get_instance_id())]
	if repaired:
		row.repair += change
		row.repair_calls += 1
		if previous < wall.max_hp and wall.hp == wall.max_hp:
			row.repaired_full += 1
			_siege.repaired_full.append([assault.elapsed, wall.title])
	else:
		row.damage -= change
		if previous > 0. and wall.hp == 0.:
			row.destroyed += 1
			_siege.destroyed.append([assault.elapsed, wall.title, wall.is_gate, wall.is_outwork])

func _siege_restored(wall: AsterStructure) -> void:
	if _siege_ready:
		_siege.walls[str(wall.get_instance_id())].restored += 1
		_siege.restored.append([assault.elapsed, wall.title, wall.hp])

func _siege_award(amount: int) -> void:
	if _siege_ready:
		_siege.bo_awards += amount
		_siege.award_count += 1

func _siege_hit(actor: AsterBug, target: Node, before: float, power: float) -> void:
	var group := ""
	var armor := 0.
	if target is AsterStructure:
		armor = target.armor_rating()
		group = "core" if target.is_core else ("gate" if target.is_gate else "wall")
		if not target.is_core:
			if _siege.first_wall_strike == null:
				_siege.first_wall_strike = assault.elapsed
			if actor.kind == Kind.GROUND and _siege.first_ground_wall_strike == null:
				_siege.first_ground_wall_strike = assault.elapsed
			_siege.walls[str(target.get_instance_id())].attacks += 1
	elif target is AsterTurret:
		group = "turret"
		armor = game.fortification_tuning.turret_armor()
	elif target is AsterPlayer:
		group = "player"
		armor = target.operator_tuning.stat(AsterPlayerTuning.Path.ARMOR)
	elif target is AsterEngineer:
		group = "engineer"
		armor = target._tuning.stat(AsterEngineeringTuning.Robot.ARMOR)
	elif target is AsterAmmoDrone:
		group = "drone"
		armor = target.upgrades.stat(AsterDroneTuning.Path.ARMOR)
	elif target is AsterTurretSite:
		group = "site"
		armor = target._fortification.turret_armor() - target._balance.turret_armor
	else:
		_siege_failure("unknown_melee_receiver", [str(target)])
		return
	var after: float = target.get("hp")
	var expected := maxf(0., before - AsterDamage.after_armor(power, armor, game.balance.melee_penetration))
	if absf(after - expected) > .00001:
		_siege_failure("strike_hp_mismatch", [actor.get_instance_id(), group, before, power, expected, after])
	if _siege.first_strike == null:
		_siege.first_strike = assault.elapsed
	var species: String = Kind.keys()[actor.kind]
	_siege.attacks += 1
	_siege.effective += int(before > after)
	_siege.attack_hp += before - after
	_siege.by_kind[species] = int(_siege.by_kind.get(species, 0)) + 1
	_siege.by_target[group] = int(_siege.by_target.get(group, 0)) + 1

func _siege_tick() -> void:
	if assault.has_method("hq10_stats") and ("--hq10-shadow" in args or "--hq10-fast" in args):
		if not _siege.window.has("start") and assault.elapsed + .000001 >= contact - 9.:
			_siege.window.start = assault.call("hq10_stats", true)
			print("HQ10 START ", JSON.stringify(_siege.window.start))
		elif not _siege.window.has("end") and assault.elapsed + .000001 >= contact + 7.:
			_siege.window.end = assault.call("hq10_stats", true)
			print("HQ10 END ", JSON.stringify(_siege.window.end))

func _siege_finish() -> void:
	_siege_check_segments()
	_siege.final = _siege_balance()
	_siege.steps = {"ground_ticks":AsterBug._siege_ticks, "walks":AsterBug._siege_steps,
		"carried_ticks":AsterBug._siege_in_air, "external_moves":AsterBug._siege_external,
		"ramp_moves":AsterBug._siege_ramps, "slides":AsterBug._siege_slides,
		"jolt_corrections":AsterBug._siege_corrections, "direct_steps":AsterBug._siege_support,
		"max_direct_horizontal_m":sqrt(AsterBug._siege_max_step), "max_direct_vertical_m":AsterBug._siege_max_dy,
		"wall_segments":AsterBug._siege_wall_segments, "entries":AsterBug._siege_entries,
		"bug_damage_calls":AsterBug._siege_damage_calls}
	if _siege.steps.walks <= 0 or _siege.steps.ground_ticks <= 0:
		_siege_failure("no_ground_ticks", [])
	if absf(_siege.initial.core_hp + _siege.core_repair - _siege.core_damage - game.core.hp) > .0001:
		_siege_failure("core_ledger", [])
	if _siege.award_count != game.kills - int(_siege.initial.kills):
		_siege_failure("kill_ledger", [])
	for wall: AsterStructure in game.walls:
		var row: Dictionary = _siege.walls[str(wall.get_instance_id())]
		row.final_hp = wall.hp
		row.blocking = wall.blocking
		if absf(row.initial_hp + row.repair - row.damage - wall.hp) > .0001:
			_siege_failure("wall_ledger", [wall.title])
	if not game.lost and (step != 206 * HZ or absf(assault.elapsed - contact - 31.) > .0001):
		_siege_failure("wrong_end_time", [step, assault.elapsed])
	if issued != event.plan or issued.x + issued.y != limit:
		_siege_failure("partial_release", [_pair(issued), _pair(event.plan)])
	if "--hq10-shadow" in args or "--hq10-fast" in args:
		if not _siege.window.has("end") or not _siege.window.end.get("ready", false):
			_siege_failure("native_window_incomplete", [])
	_siege_ready = false
	print("SIEGE ", JSON.stringify({"initial":_siege.initial, "final":_siege.final, "steps":_siege.steps,
		"issues":_siege.issues, "first_intrusion":_siege.first_intrusion, "by_kind":_siege.by_kind}))
