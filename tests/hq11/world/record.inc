
# Runs in the unchanged field scenario up to and including the wall clip.
# Only the final, separately labelled clip drives explicit interventions.
var _hq_check := "--hq11-check" in OS.get_cmdline_user_args()
var _hq_windows := {}
var _hq_clip := {}
var _hq_phase := 0
var _hq_writer := 0
var _hq_active := {}
var _hq_index := {}
var _hq_current := {}
var _hq_shapes := {}
var _hq_objects := {}
var _hq_previous := {}
var _hq_frame := {}
var _hq_wall: AsterStructure
var _hq_guest: AsterBug
var _hq_return := Vector3.ZERO

func _hq_setup() -> void:
	if _native or _hq_overrides() != "Jolt Physics" or DisplayServer.get_name() != "headless":
		errors.append("HQ11 recording needs a separate headless Jolt run")
	process_frame.connect(_hq_idle)
	node_removed.connect(_hq_exit)
	node_added.connect(_hq_added)
	if _hq_check:
		# Early integration check only. Never accepted as a measured clip.
		for i in 12:
			assault.spawn_enemy(Vector3(i * 5. - 30., .2, 252.))
		assault.spawn_enemy(Vector3(29., .2, 237.), Kind.TANK)
		assault.spawn_enemy(Vector3(-32., 9., 246.), Kind.FLYER)

func _hq_op(row: Array) -> void:
	_hq_frame.ops[_hq_phase].append(row)

func _hq_join(bug: AsterBug, birth: bool) -> void:
	var id := bug.get_instance_id()
	var idx: int = _hq_clip.roster.size()
	var desc := _hq_desc(bug)
	_hq_clip.roster.append([id, bug.transform, bug._look.transform, desc, birth])
	_hq_index[id] = idx
	_hq_current[id] = desc
	_hq_active[id] = bug
	bug.set_notify_local_transform(true)
	bug._look.set_notify_local_transform(true)
	if birth:
		_hq_op([HQ_JOIN, idx])
		_hq_clip.stats.join += 1

func _hq_metadata(bug: AsterBug) -> void:
	var id := bug.get_instance_id()
	if not _hq_active.has(id):
		return
	var desc := _hq_desc(bug)
	var old: Array = _hq_current[id]
	if desc != old:
		_hq_current[id] = desc
		_hq_op([HQ_META, _hq_index[id], desc])
		_hq_clip.stats.deaths += int(old[1] and not desc[1])
		_hq_clip.stats.layers += int(old[2] != desc[2] or old[4] != desc[4])
		_hq_clip.stats.shapes += int(old[7] != desc[7] or old[9] != desc[9] or old[10] != desc[10])

func _hq_change(bug: AsterBug, part: int, value: Transform3D) -> void:
	var id := bug.get_instance_id()
	if not _hq_active.has(id):
		return
	_hq_op([part, _hq_index[id], value, _hq_writer, bug.state, bug.generation])
	if part == HQ_BODY:
		_hq_clip.stats.body += 1
		_hq_clip.stats.external += int(_hq_writer != id)
	else:
		_hq_clip.stats.look += 1

func _hq_exit(node: Node) -> void:
	if _hq_clip.is_empty() or not node is CollisionObject3D:
		return
	var id := node.get_instance_id()
	if _hq_active.erase(id):
		_hq_op([HQ_EXIT, _hq_index[id]])
		_hq_clip.stats.exit += 1
	if _hq_objects.erase(id) and _hq_previous.erase(id):
		_hq_op([HQ_REMOVE, id])

func _hq_added(node: Node) -> void:
	if _hq_clip.is_empty() or not node is CollisionObject3D or node is AsterBug:
		return
	if node is Area3D and node.has_meta(&"target") and node.get_meta(&"target") is AsterBug:
		return
	_hq_objects[node.get_instance_id()] = node

func _hq_shape(shape: Shape3D) -> int:
	var id := shape.get_instance_id()
	if _hq_shapes.has(id):
		return _hq_shapes[id]
	var data := _hq_shape_data(shape)
	if data.size() < 3:
		errors.append("unsupported world shape " + shape.get_class())
	var idx: int = _hq_clip.shapes.size()
	_hq_shapes[id] = idx
	_hq_clip.shapes.append(data)
	if not shape.changed.is_connected(_hq_dirty.bind(id)):
		shape.changed.connect(_hq_dirty.bind(id))
	return idx

func _hq_dirty(id: int) -> void:
	_hq_shapes.erase(id)

func _hq_geometry(node: CollisionObject3D, initial := false) -> void:
	var id := node.get_instance_id()
	var desc := [node.get_class(), node.global_transform, node.collision_layer, node.collision_mask, [], _hq_world_space(node) == eye.get_world_3d().space]
	for owner_id: int in node.get_shape_owners():
		for i in node.shape_owner_get_shape_count(owner_id):
			var shape := node.shape_owner_get_shape(owner_id, i)
			desc[4].append([_hq_shape(shape), node.shape_owner_get_transform(owner_id), node.is_shape_owner_disabled(owner_id)])
	if node is Area3D:
		desc.append_array([node.monitoring, node.monitorable])
	if _hq_previous.get(id) == desc:
		return
	_hq_previous[id] = desc
	if initial:
		_hq_clip.world[id] = desc
	else:
		_hq_op([HQ_GEO, id, desc])
		_hq_clip.stats.geometry += 1

func _hq_scan() -> void:
	for id: int in _hq_objects:
		_hq_geometry(_hq_objects[id])
	for id: int in _hq_active:
		_hq_metadata(_hq_active[id])

func _hq_idle() -> void:
	if not _hq_clip.is_empty():
		# After physics, queued frees and deferred layer changes. Nothing
		# observed in idle can move backward across the physics step.
		_hq_scan()
		_hq_phase = 1

func _hq_begin(label: String) -> void:
	_hq_clip = {"format":HQ_VERSION, "label":label, "defense":defense, "seed":key,
		"clock":assault.elapsed, "start":step, "check":_hq_check, "renderer":DisplayServer.get_name(), "engine":_hq_overrides(),
		"camera":[eye.global_transform, eye.fov, eye.near, eye.far, root.size],
		"issued":_pair(issued), "version":Engine.get_version_info().string,
		"roster":[], "world":{}, "shapes":[], "stats":{"body":0,"look":0,"external":0,
			"join":0,"exit":0,"deaths":0,"layers":0,"shapes":0,"geometry":0},
		"frames":[], "episode":{}, "profile":_arg("--sha","")}
	_hq_active.clear()
	_hq_index.clear()
	_hq_current.clear()
	_hq_objects.clear()
	_hq_previous.clear()
	_hq_shapes.clear()
	for node: CollisionObject3D in game.find_children("*", "CollisionObject3D", true, false):
		if node is AsterBug:
			_hq_join(node, false)
		else:
			_hq_added(node)
	for id: int in _hq_objects:
		_hq_geometry(_hq_objects[id], true)
	AsterBug.hq_world = self
	print("HQ11 BEGIN ", label, " t=", assault.elapsed, " actors=", _hq_active.size(), " world=", _hq_objects.size())

func _hq_end() -> void:
	AsterBug.hq_world = null
	for bug: AsterBug in _hq_active.values():
		bug.set_notify_local_transform(bug._spacing_slot >= 0)
		bug._look.set_notify_local_transform(false)
	var label: String = _hq_clip.label
	var path := out.get_basename() + "." + label + ".bin"
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		errors.append("cannot store " + path)
		return
	var frames: Array = _hq_clip.frames
	_hq_clip.erase("frames")
	_hq_clip["stop"] = assault.elapsed
	_hq_clip["count"] = frames.size()
	_hq_clip["stream"] = hash(frames)
	_hq_clip["static"] = hash([_hq_clip.world, _hq_clip.shapes])
	file.store_var(_hq_clip)
	for frame: Dictionary in frames:
		file.store_var(frame)
	file.close()
	_hq_windows[label] = {"file":path.get_file(), "sha256":FileAccess.get_sha256(path), "stream":_hq_clip.stream,
		"static":_hq_clip["static"], "start":_hq_clip.clock, "stop":_hq_clip.stop,
		"count":frames.size(), "roster":_hq_clip.roster.size(), "stats":_hq_clip.stats,
		"world":_hq_clip.world.size(), "shapes":_hq_clip.shapes.size(), "episode":_hq_clip.episode}
	events.hq11 = _hq_windows
	print("HQ11 SAVED ", label, " ", JSON.stringify(_hq_windows[label]))
	_hq_clip = {}
	_hq_frame = {}
	_hq_active.clear()
	_hq_objects.clear()

func _hq_tick() -> void:
	if not _hq_clip.is_empty():
		_hq_scan()
		var check := PackedInt64Array()
		var front := 0
		var wall_range := 0
		var crossing := 0
		for id: int in _hq_active:
			var bug: AsterBug = _hq_active[id]
			check.append(_hq_digest(id, bug, _hq_current[id]))
			front += int(bug.hp > 0. and bug.global_position.z < 27.)
			if bug.is_ground_target() and is_instance_valid(bug.wall):
				wall_range += int(AsterArt.horizontal(bug.global_position - bug.wall.global_position).length_squared() < 36.)
				crossing += int(bug.state == &"cross")
		_hq_frame["state"] = hash(check)
		_hq_frame["front"] = front
		_hq_frame["wall_range"] = wall_range
		_hq_frame["crossing"] = crossing
		_hq_frame["geo"] = hash(_hq_previous)
		_hq_frame["active"] = _hq_active.size()
		if _hq_phase != 1 or Engine.get_physics_frames() != _hq_frame.tick + 1 or eye.global_transform != _hq_clip.camera[0]:
			errors.append("camera/step mismatch")
		if _hq_clip.frames.size() == HQ_LENGTH:
			_hq_end()
	if _hq_clip.is_empty():
		var starts := [-8., 10., 12.]
		var cursor := _hq_windows.size()
		if _hq_check:
			if cursor > 0:
				return
			_hq_begin("incident")
		else:
			if cursor == starts.size() or assault.elapsed < contact + starts[cursor]:
				return
			_hq_begin(HQ_NAMES[cursor])
	_hq_phase = 0
	_hq_frame = {"tick":Engine.get_physics_frames(), "ops":[[],[]]}
	_hq_clip.frames.append(_hq_frame)
	if _hq_clip.label == "incident":
		_hq_incident(_hq_clip.frames.size())

func _hq_incident(tick: int) -> void:
	var episode: Dictionary = _hq_clip.episode
	if _hq_check and tick in [2, 5]:
		for bug: AsterBug in assault.enemies.duplicate():
			if bug is AsterSpecialBug and bug.kind == Kind.TANK:
				bug._fit_tank(tick == 2)
			elif bug is AsterFlyingBug and tick == 5:
				bug.ground_in_storm()
	if tick == 3:
		for wall: AsterStructure in game.walls:
			if not wall.is_core and not wall.is_gate and wall.blocking and not wall.authored_section.is_empty() and wall._volume_clear():
				_hq_wall = wall
				break
		if _hq_wall != null:
			episode.wall = str(_hq_wall.name)
			episode.solid = _hq_wall._solid.get_instance_id()
			episode.before = _hq_wall._solid.collision_layer
			_hq_wall.damage(_hq_wall.max_hp * 10., INF)
			episode.breach = _hq_wall._solid.collision_layer
	if tick == 4 and _hq_wall != null:
		for bug: AsterBug in assault.enemies:
			if bug.kind == Kind.GROUND and bug.hp > 0. and bug.state not in [&"carried", &"transport_fall"]:
				_hq_guest = bug
				_hq_return = bug.global_position
				bug.set_physics_process(false)
				bug.global_position = _hq_wall.global_position + Vector3.UP * .05
				episode.guest = bug.get_instance_id()
				break
	if tick == 6 and _hq_wall != null:
		_hq_wall.repair(_hq_wall.max_hp)
		_hq_wall.tick(1. / 60.)
		episode.occupied = _hq_wall._solid.collision_layer
	if tick == 8 and is_instance_valid(_hq_guest):
		_hq_guest.global_position = _hq_wall.global_position - _hq_wall.outward * 3. + Vector3.UP * .05
	if tick == 10 and is_instance_valid(_hq_guest):
		_hq_guest.global_position = _hq_return
		_hq_guest.set_physics_process(true)
	if tick == 15 and _hq_wall != null:
		_hq_wall.tick(1. / 60.)
		episode.repaired = _hq_wall._solid.collision_layer
	if tick == 18:
		# Sample the densest ground patch for one explicit, reproducible
		# artillery event. No queries or damage are executed in replay.
		var best := 0
		var point := Vector3.ZERO
		for i in range(0, assault.enemies.size(), 11):
			var center: AsterBug = assault.enemies[i]
			if center.is_airborne():
				continue
			var at := center.hit_point()
			var count := 0
			for bug: AsterBug in assault.enemies:
				count += int(bug.global_position.distance_squared_to(at) < 225.)
			if count > best:
				best = count
				point = at
		var before := assault.enemies.size()
		game.artillery_impact(point, Vector3.UP, 1e6, 15., false, INF)
		episode.blast = before - assault.enemies.size()
		episode.center = str(point)
