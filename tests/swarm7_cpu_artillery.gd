extends SceneTree

# No world or actors. Optionally add -- --density <swarm_density.jsonl> --step 1200
# to replay recorded XYZ positions. JSON decoding and the all-pairs reference are
# outside both timings. HQ-14 measures totals alone, before its per-gun heavy scan.
const K = AsterBug.Kind
const WARM := 3
const SAMPLES := 21
var pool := AsterSwarmMarch.new()
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _fail(label: String) -> void:
	failures += 1
	printerr("FAIL T5 ", label)

func _run() -> void:
	var edge := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3(3, 4, 0), Vector3(5, 0, 0),
		Vector3(0, -5, 0), Vector3(-5.00001, 0, 0), Vector3(0, 0, 4.99999), Vector3(-3, 0, -4),
		Vector3(-.0001, 0, -.0001), Vector3(0, 6, 0), Vector3(-10.00001, 0, 0)])
	var weights := PackedByteArray([0, 2, 1, 0, 2, 0, 0, 1, 0, 1, 2])
	for squared in [25. - 1e-8, 25., 25. + 1e-8]:
		_verify("boundary %.10f" % squared, edge, weights, squared)
	_verify("single", PackedVector3Array([Vector3.ONE]), PackedByteArray([2]), 1.)
	if not pool.artillery_counts(edge, PackedByteArray(), 25.).is_empty() or \
			not pool.artillery_counts(edge, weights, 0.).is_empty() or \
			not pool.artillery_counts(PackedVector3Array([Vector3.INF]), PackedByteArray([0]), 1.).is_empty():
		_fail("invalid batch")
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	for n: int in [500, 1500, 3000]:
		var points := PackedVector3Array()
		weights.clear()
		for i in n:
			points.append(Vector3(rng.randf_range(-62.,62.), rng.randf_range(-3.,9.), rng.randf_range(21.,145.)))
			weights.append(2 if i % 79 == 0 else int(i % 6 == 0))
		var radius := 5.6 if n == 500 else 8.4 if n == 1500 else 13.5
		_verify("seed71", points, weights, radius * radius)
	var args := OS.get_cmdline_user_args()
	var source := args.find("--density")
	if source >= 0:
		var step := args.find("--step")
		if source + 1 >= args.size() or step + 1 >= args.size():
			_fail("missing replay argument")
		else:
			_replay(args[source+1], int(args[step+1]) if step >= 0 else 1200)
	print("SWARM T5 COUNT failures=", failures)
	quit(int(failures > 0))

func _verify(label: String, points: PackedVector3Array, weights: PackedByteArray, squared: float) -> void:
	var n := points.size()
	var actual := pool.artillery_counts(points, weights, squared)
	if not n or actual.size() != n * 2:
		_fail(label + " size")
		return
	# Independently count every member from each centre, including itself.
	for i in n:
		var total := 0
		var heavy := 0
		var center := points[i]
		for j in n:
			if center.distance_squared_to(points[j]) < squared:
				total += 1
				heavy += int(weights[j] > 0)
		if actual[i] != total or actual[n+i] != heavy:
			_fail("%s at %d got %d/%d expected %d/%d" % [label, i, actual[i], actual[n+i], total, heavy])
			return
	if AsterAssault.cluster_sizes(points, squared) != actual.slice(0, n):
		_fail(label + " HQ-14 totals")
	print("T5 COUNT ", label, " n=", n, " radius_squared=", squared)

func _replay(path: String, step: int) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		_fail("cannot read " + path)
		return
	while not file.eof_reached():
		var line := file.get_line()
		if not line.begins_with("[%d," % step):
			continue
		var frame: Array = JSON.parse_string(line)
		var points := PackedVector3Array()
		var weights := PackedByteArray()
		for row: Array in frame[4]:
			var kind := int(row[1])
			points.append(Vector3(row[2], row[3], row[4]))
			weights.append(2 if kind == K.SUPER_TANK else int(kind in [K.TANK, K.RAM, K.CATAPULT, K.STARBREAKER]))
		var squared := 13.5 * 13.5
		_verify("density step %d" % step, points, weights, squared)
		var old_us := PackedInt64Array()
		var new_us := PackedInt64Array()
		for sample in WARM + SAMPLES:
			var start := Time.get_ticks_usec()
			var old := AsterAssault.cluster_sizes(points, squared)
			var middle := Time.get_ticks_usec()
			var new_counts := pool.artillery_counts(points, weights, squared)
			var end := Time.get_ticks_usec()
			if old != new_counts.slice(0, points.size()):
				_fail("repeat mismatch")
				return
			if sample >= WARM:
				old_us.append(middle - start)
				new_us.append(end - middle)
		old_us.sort()
		new_us.sort()
		var median := SAMPLES >> 1
		var p95 := ceili(.95 * SAMPLES) - 1
		print("T5 COUNT n=", points.size(), " samples=", SAMPLES, " us median/p95 HQ14 totals=",
			old_us[median], "/", old_us[p95], " native totals+heavy=", new_us[median], "/", new_us[p95])
		return
	_fail("missing density step %d" % step)
