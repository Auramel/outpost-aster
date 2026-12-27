
# Only the presentation tree and the recorded collision world run here.
# No outpost game loop, navigation, live movement, shooting or animation.
class Stage extends Node3D:
	var balance: AsterBalance = preload("res://scenes/balance.tres")

const STATES := ["T11", "T10", "T01", "T00"]
const ORDERS := [[0, 1, 3, 2], [1, 2, 0, 3], [2, 3, 1, 0], [3, 0, 2, 1]]
var stage: Stage
var camera: Camera3D
var clip := {}
var frames := []
var world := {}
var geometry := {}
var shapes: Array[Shape3D] = []
var shape_ids := {}
var actors: Array[AsterBug] = []
var present := PackedByteArray()
var selected := PackedByteArray()
var space: RID
var include_body := true
var include_area := true
var failures := 0
var checks := 0
var points := [0, 0]
var max_offset := 0.
var max_basis := 0.
var expected_ops := 0
var result := {"clips":{}}
var args := OS.get_cmdline_user_args()
var sanity := "--hq11-check" in OS.get_cmdline_user_args()

func _initialize() -> void:
	_run.call_deferred()

func _arg(flag: String) -> String:
	var i := args.find(flag)
	return args[i+1] if i >= 0 and i+1 < args.size() else ""

func _check(ok: bool, label: String) -> void:
	if not ok:
		if failures < 12:
			printerr("FAIL HQ11 ", label)
		failures += 1

func _read(path: String, label: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		_check(false, "missing trace " + path)
		return
	clip = file.get_var()
	_check(clip.format == HQ_VERSION and clip.label == label and clip.count == HQ_LENGTH, "trace header")
	_check(clip.check == sanity and clip.seed == 71 and clip.engine == _hq_overrides() and clip.version == Engine.get_version_info().string, "A identity")
	_check(hash([clip.world, clip.shapes]) == clip["static"], "geometry checksum")
	frames.clear()
	expected_ops = 0
	for tick in HQ_LENGTH:
		var frame: Dictionary = file.get_var()
		_check(frame.ops.size() == 2 and (tick == 0 or frame.tick == frames[-1].tick + 1), "phase or step gap")
		frames.append(frame)
		expected_ops += frame.ops[0].size() + frame.ops[1].size()
	_check(file.get_position() == file.get_length() and hash(frames) == clip.stream, "trace checksum")
	file.close()

func _make_shape(d: Array) -> Shape3D:
	var shape: Shape3D
	match d[0]:
		"BoxShape3D":
			var box := BoxShape3D.new()
			box.size = d[2]
			shape = box
		"SphereShape3D":
			var sphere := SphereShape3D.new()
			sphere.radius = d[2]
			shape = sphere
		"CapsuleShape3D":
			var capsule := CapsuleShape3D.new()
			capsule.radius = d[2]
			capsule.height = d[3]
			shape = capsule
		"CylinderShape3D":
			var cylinder := CylinderShape3D.new()
			cylinder.radius = d[2]
			cylinder.height = d[3]
			shape = cylinder
		"ConvexPolygonShape3D":
			var hull := ConvexPolygonShape3D.new()
			hull.points = d[2]
			shape = hull
		"ConcavePolygonShape3D":
			var mesh := ConcavePolygonShape3D.new()
			mesh.backface_collision = d[3]
			mesh.set_faces(d[2])
			shape = mesh
		_:
			_check(false, "unknown shape")
			shape = BoxShape3D.new()
	if shape.margin != d[1]:
		shape.margin = d[1]
	_check(_hq_shape_data(shape) == d, "shape data " + str(d[0]))
	return shape

func _space_for(node: CollisionObject3D, target: RID) -> void:
	if node is Area3D:
		PhysicsServer3D.area_set_space(node.get_rid(), target)
	else:
		PhysicsServer3D.body_set_space(node.get_rid(), target)

func _create_geometry(id: int, desc: Array) -> void:
	if geometry.has(id):
		return
	var node: CollisionObject3D
	match desc[0]:
		"StaticBody3D": node = StaticBody3D.new()
		"AnimatableBody3D":
			var moving := AnimatableBody3D.new()
			moving.sync_to_physics = false
			node = moving
		"CharacterBody3D": node = CharacterBody3D.new()
		"Area3D":
			var area := Area3D.new()
			area.monitoring = desc[6]
			area.monitorable = desc[7]
			node = area
		_:
			_check(false, "unsupported world object " + str(desc[0]))
			return
	for entry: Array in desc[4]:
		var child := CollisionShape3D.new()
		child.shape = shapes[entry[0]]
		child.transform = entry[1]
		child.disabled = entry[2]
		node.add_child(child)
	node.transform = desc[1]
	node.collision_layer = desc[2]
	node.collision_mask = desc[3]
	stage.add_child(node)
	geometry[id] = node
	_space_for(node, RID())

func _geo(id: int, desc: Array) -> void:
	var node: CollisionObject3D = geometry[id]
	if node.transform != desc[1]:
		node.transform = desc[1]
	if node.collision_layer != desc[2]:
		node.collision_layer = desc[2]
	if node.collision_mask != desc[3]:
		node.collision_mask = desc[3]
	if not world.has(id) or world[id][4] != desc[4]:
		_check(node.get_child_count() == desc[4].size(), "world shape topology")
		for i in desc[4].size():
			var child := node.get_child(i) as CollisionShape3D
			var entry: Array = desc[4][i]
			child.shape = shapes[entry[0]]
			child.transform = entry[1]
			child.disabled = entry[2]
	if not world.has(id) or world[id][5] != desc[5]:
		_space_for(node, space if desc[5] else RID())
	world[id] = desc

func _make_scene() -> void:
	stage = Stage.new()
	root.add_child(stage)
	space = stage.get_world_3d().space
	root.size = clip.camera[4]
	root.content_scale_size = root.size
	camera = Camera3D.new()
	stage.add_child(camera)
	camera.global_transform = clip.camera[0]
	camera.fov = clip.camera[1]
	camera.near = clip.camera[2]
	camera.far = clip.camera[3]
	camera.make_current()
	for d: Array in clip.shapes:
		var shape := _make_shape(d)
		shape_ids[shape.get_instance_id()] = shapes.size()
		shapes.append(shape)
	for id: int in clip.world:
		_create_geometry(id, clip.world[id])
	for frame: Dictionary in frames:
		for phase: Array in frame.ops:
			for op: Array in phase:
				if op[0] == HQ_GEO:
					_create_geometry(op[1], op[2])
	for row: Array in clip.roster:
		var bug := AsterAssault.make_bug(row[3][20])
		stage.add_child(bug)
		bug.transform = row[1]
		bug.setup(stage, row[3][20], Vector2.ZERO)
		bug.set_process(false)
		bug.set_physics_process(false)
		actors.append(bug)
	present.resize(actors.size())
	selected.resize(actors.size())

func _metadata(bug: AsterBug, d: Array) -> void:
	bug.state = d[0]
	if (bug.hp > 0.) != d[1]:
		bug.hp = bug.max_hp if d[1] else 0.
	if bug.collision_layer != d[2]:
		bug.collision_layer = d[2]
	if bug.collision_mask != d[3]:
		bug.collision_mask = d[3]
	var area := bug._direct_area
	if area.collision_layer != d[4]:
		area.collision_layer = d[4]
	if area.collision_mask != d[5]:
		area.collision_mask = d[5]
	if bug._look.visible != d[6]:
		bug._look.visible = d[6]
	var body := bug.get_child(0) as CollisionShape3D
	var capsule := body.shape as CapsuleShape3D
	if body.transform != d[7]:
		body.transform = d[7]
	if body.disabled != d[8]:
		body.disabled = d[8]
	if capsule.radius != d[9] or capsule.height != d[10]:
		capsule.radius = d[9]
		capsule.height = d[10]
	if capsule.margin != d[11]:
		capsule.margin = d[11]
	var proxy := area.get_child(0) as CollisionShape3D
	if proxy.transform != d[12]:
		proxy.transform = d[12]
	if proxy.disabled != d[13]:
		proxy.disabled = d[13]
	if area.transform != d[16]:
		area.transform = d[16]
	if bug.generation != d[19]:
		bug.generation = d[19]
	if bug.motion_mode != d[21]:
		bug.motion_mode = d[21]
	# The real kind's proxy size/margin and monitoring flags are immutable
	# in A and checked by the round-trip state digest, never zeroed here.

func _attach(i: int, active: bool) -> void:
	var bug := actors[i]
	present[i] = int(active)
	var body := active and (not selected[i] or include_body)
	var area := active and (not selected[i] or include_area)
	PhysicsServer3D.body_set_space(bug.get_rid(), space if body else RID())
	PhysicsServer3D.area_set_space(bug._direct_area.get_rid(), space if area else RID())

func _reset(mode: String) -> void:
	include_body = mode in ["T11", "T10"]
	include_area = mode in ["T11", "T01"]
	for id: int in world:
		if not clip.world.has(id):
			_space_for(geometry[id], RID())
	for id: int in world.keys():
		if not clip.world.has(id):
			world.erase(id)
	for id: int in clip.world:
		if world.get(id) != clip.world[id]:
			_geo(id, clip.world[id])
	for i in actors.size():
		_attach(i, false)
		var row: Array = clip.roster[i]
		var bug := actors[i]
		bug.transform = row[1]
		bug._look.transform = row[2]
		_metadata(bug, row[3])
	await physics_frame
	for i in actors.size():
		_attach(i, not clip.roster[i][4])
	await physics_frame
	await physics_frame

func _apply(phase: Array, audit := false) -> int:
	for op: Array in phase:
		var i: int = op[1]
		match op[0]:
			HQ_BODY: actors[i].transform = op[2]
			HQ_LOOK: actors[i]._look.transform = op[2]
			HQ_META: _metadata(actors[i], op[2])
			HQ_JOIN: _attach(i, true)
			HQ_EXIT: _attach(i, false)
			HQ_GEO: _geo(i, op[2])
			HQ_REMOVE:
				_space_for(geometry[i], RID())
				world.erase(i)
			_: _check(false, "bad operation")
		if audit and op[0] in [HQ_BODY, HQ_LOOK]:
			var bug := actors[i]
			var got := bug.transform if op[0] == HQ_BODY else bug._look.transform
			_check(present[i] and got == op[2] and bug.state == op[4] and bug.generation == op[5], "write order/state")
	return phase.size()

func _compare(want: Transform3D, got: Transform3D) -> void:
	var delta := want.origin.distance_to(got.origin)
	var angle := maxf(want.basis.x.distance_to(got.basis.x), maxf(want.basis.y.distance_to(got.basis.y), want.basis.z.distance_to(got.basis.z)))
	max_offset = maxf(max_offset, delta)
	max_basis = maxf(max_basis, angle)
	_check(delta < .0005 and angle < .0005, "server transform")

func _point(node: CollisionObject3D, active: bool) -> void:
	var query := PhysicsPointQueryParameters3D.new()
	var shape := node.get_child(0) as CollisionShape3D
	query.position = shape.global_position
	query.collision_mask = node.collision_layer
	query.collide_with_areas = node is Area3D
	query.collide_with_bodies = not query.collide_with_areas
	var found := false
	for hit: Dictionary in stage.get_world_3d().direct_space_state.intersect_point(query, 512):
		if hit.rid == node.get_rid():
			found = true
			break
	points[int(active)] += 1
	_check(found == active, "point membership " + node.get_class() + " expected " + str(active))

func _verify_rids(probe: bool) -> void:
	var queried := 0
	for i in actors.size():
		var bug := actors[i]
		var body := present[i] and (not selected[i] or include_body)
		var area := present[i] and (not selected[i] or include_area)
		var bid := bug.get_rid()
		var aid := bug._direct_area.get_rid()
		_check(PhysicsServer3D.body_get_space(bid) == (space if body else RID()), "body returned to space")
		_check(PhysicsServer3D.area_get_space(aid) == (space if area else RID()), "area returned to space")
		checks += 2
		if not probe or not present[i]:
			continue
		_check(PhysicsServer3D.body_get_collision_layer(bid) == bug.collision_layer and PhysicsServer3D.body_get_collision_mask(bid) == bug.collision_mask, "body filter")
		_check(PhysicsServer3D.area_get_collision_layer(aid) == bug._direct_area.collision_layer and PhysicsServer3D.area_get_collision_mask(aid) == bug._direct_area.collision_mask, "area filter")
		_check(PhysicsServer3D.body_get_shape_count(bid) == 1 and PhysicsServer3D.area_get_shape_count(aid) == 1, "shape count")
		if body:
			_compare(bug.global_transform, PhysicsServer3D.body_get_state(bid, PhysicsServer3D.BODY_STATE_TRANSFORM))
		if area:
			_compare(bug._direct_area.global_transform, PhysicsServer3D.area_get_transform(aid))
		if selected[i] and bug.collision_layer and bug._direct_area.collision_layer and (i % 23 == 0 or queried == 0) and queried < 20:
			_point(bug, body)
			_point(bug._direct_area, area)
			queried += 1
	if probe:
		_check(queried > 0, "no spatial probes")

func _verify_frame(frame: Dictionary) -> int:
	var data := PackedInt64Array()
	for i in actors.size():
		if present[i]:
			var bug := actors[i]
			data.append(_hq_digest(clip.roster[i][0], bug, _hq_desc(bug)))
	var digest := hash(data)
	_check(data.size() == frame.active and digest == frame.state, "actor checksum at " + str(frame.tick) + " got " + str(digest) + " expected " + str(frame.state))
	var actual := {}
	for id: int in world:
		var node: CollisionObject3D = geometry[id]
		var desc := [node.get_class(), node.global_transform, node.collision_layer, node.collision_mask, [], _hq_world_space(node) == space]
		for child: CollisionShape3D in node.get_children():
			desc[4].append([shape_ids[child.shape.get_instance_id()], child.transform, child.disabled])
		if node is Area3D:
			desc.append_array([node.monitoring, node.monitorable])
		actual[id] = desc
	_check(hash(actual) == frame.geo, "world checksum at " + str(frame.tick))
	_check(camera.global_transform == clip.camera[0] and camera.current, "camera")
	return digest

# Warm one complete replay per state. The audit reads every RID after
# every step, then probes a separate set of points outside the timed runs.
func _warm(mode: String) -> Dictionary:
	await _reset(mode)
	_verify_rids(true)
	var ops := 0
	var states := PackedInt64Array()
	for i in frames.size():
		var frame: Dictionary = frames[i]
		var tick := Engine.get_physics_frames()
		ops += _apply(frame.ops[0], true)
		await process_frame
		ops += _apply(frame.ops[1], true)
		await physics_frame
		_check(Engine.get_physics_frames() == tick + 1, "warm cadence")
		_verify_rids(i in [0, HQ_LENGTH/2, HQ_LENGTH-1])
		states.append(_verify_frame(frame))
		if failures:
			break
	_check(ops == expected_ops, "warm count")
	return {"mode":mode, "ops":ops, "digest":hash(states), "verified_steps":states.size()}

func _time(mode: String, block: int, repeat: bool) -> Dictionary:
	await _reset(mode)
	_verify_rids(true)
	await physics_frame
	var ops := 0
	var submit := 0
	var wait_process := 0
	var wait_physics := 0
	var intervals := PackedInt64Array()
	intervals.resize(frames.size())
	var first := Engine.get_physics_frames()
	var first_idle := Engine.get_process_frames()
	var start := Time.get_ticks_usec()
	var prev := start
	for i in frames.size():
		var frame: Dictionary = frames[i]
		var a := Time.get_ticks_usec()
		ops += _apply(frame.ops[0])
		var b := Time.get_ticks_usec()
		await process_frame
		var c := Time.get_ticks_usec()
		ops += _apply(frame.ops[1])
		var d := Time.get_ticks_usec()
		await physics_frame
		var e := Time.get_ticks_usec()
		submit += (b-a) + (d-c)
		wait_process += c-b
		wait_physics += e-d
		intervals[i] = e-prev
		prev = e
	var wall := prev - start
	var ticks := Engine.get_physics_frames() - first
	var idle := Engine.get_process_frames() - first_idle
	_check(ticks == HQ_LENGTH and idle == ticks and ops == expected_ops, "measured cadence")
	_check(Engine.physics_ticks_per_second == 60 and Engine.time_scale == 1., "time scale")
	_verify_rids(true)
	var digest := _verify_frame(frames[-1])
	return {"mode":mode, "block":block, "repeat":repeat, "steps":ticks, "idle":idle,
		"ops":ops, "state":digest, "wall_us":wall, "apply_us":submit,
		"wait_process_us":wait_process, "wait_physics_us":wait_physics,
		"other_us":wall-submit-wait_process-wait_physics, "frames_us":Array(intervals)}

func _bench(scope: String) -> Dictionary:
	for i in actors.size():
		selected[i] = int(scope == "all" or actors[i].kind == AsterBug.Kind.GROUND)
	var group := {"scope":scope, "selected":selected.count(1), "warm":[], "rows":[]}
	_check(group.selected > 0, "empty test group")
	for mode: String in STATES:
		group.warm.append(await _warm(mode))
		if failures:
			return group
	for block in (1 if sanity else ORDERS.size()):
		for code: int in ORDERS[block]:
			var row := await _time(STATES[code], block, false)
			group.rows.append(row)
			if failures:
				return group
		# Same input and membership, separate repeat for the noise floor.
		group.rows.append(await _time("T11", block, true))
		print("HQ11 BLOCK ", clip.label, " ", scope, " ", block, " failures=", failures)
	return group

func _run_clip(path: String, label: String) -> void:
	_read(path, label)
	if failures:
		return
	_make_scene()
	await physics_frame
	await physics_frame
	var kinds := {}
	var active := 0
	var front := 0
	var wall_range := 0
	var crossing := 0
	for frame: Dictionary in frames:
		front = maxi(front, frame.front)
		wall_range = maxi(wall_range, frame.wall_range)
		crossing = maxi(crossing, frame.crossing)
	for row: Array in clip.roster:
		var kind: String = AsterBug.Kind.keys()[row[3][20]]
		kinds[kind] = kinds.get(kind, 0) + 1
		active += int(row[3][1] and not row[4])
	var summary := {"path":path.get_file(), "sha256":FileAccess.get_sha256(path), "stream":clip.stream,
		"static":clip["static"], "start":clip.clock, "stop":clip.stop, "kinds":kinds, "live":active,
		"front":front, "wall_range":wall_range, "crossing":crossing, "world":clip.world.size(), "shapes":clip.shapes.size(), "actors":actors.size(),
		"writes":clip.stats, "episode":clip.episode, "ops":expected_ops, "final":frames[-1].state, "groups":[]}
	result.clips[label] = summary
	print("HQ11 REPLAY ", JSON.stringify(summary))
	for scope: String in ["ground", "all"]:
		if sanity and scope == "ground":
			continue
		if failures == 0:
			summary.groups.append(await _bench(scope))
	_check(hash(frames) == clip.stream, "stream modified")
	stage.free()
	camera = null
	stage = null
	actors.clear()
	shape_ids.clear()
	geometry.clear()
	world.clear()
	shapes.clear()
	frames.clear()
	clip = {}
	await physics_frame
	await physics_frame

func _run() -> void:
	var trace := _arg("--trace")
	var out := _arg("--out")
	var folder := ProjectSettings.globalize_path("res://.tools/tmp/hq11/").trim_suffix("/") + "/"
	if "--automated" not in args or DisplayServer.get_name() != "headless" or _hq_overrides() != "Jolt Physics" \
			or Engine.physics_ticks_per_second != 60 or Engine.time_scale != 1. or not out.ends_with(".world.json") \
			or not trace.simplify_path().begins_with(folder) or not out.simplify_path().begins_with(folder):
		printerr("invalid HQ11 world playback options or backend")
		quit(2)
		return
	AsterSettings.config_path = out.get_basename() + ".cfg"
	seed(71)
	result.merge({"check":sanity, "version":Engine.get_version_info().string, "engine":_hq_overrides(),
		"engine_args":Array(OS.get_cmdline_args()), "cpu":OS.get_processor_name(),
		"debug":OS.is_debug_build(), "hz":Engine.physics_ticks_per_second,
		"scale":Engine.time_scale, "render":DisplayServer.get_name()})
	await physics_frame
	for label: String in HQ_NAMES:
		if sanity and label != "incident":
			continue
		if failures == 0:
			await _run_clip(trace + "." + label + ".bin", label)
	result.merge({"failures":failures, "rid_checks":checks, "queries_absent":points[0],
		"queries_present":points[1], "max_position_m":max_offset, "max_basis":max_basis})
	var file := FileAccess.open(out, FileAccess.WRITE)
	if not file:
		printerr("cannot write HQ11 world results")
		quit(2)
		return
	file.store_string(JSON.stringify(result))
	file.close()
	print("HQ11 END failures=", failures, " rid_checks=", checks, " points=", points)
	for i in 4:
		await process_frame
	quit(int(failures != 0))
