extends "res://tests/swarm_fixture.gd"

# --headless --fixed-fps 60 --script tests/swarm_valley.gd -- --automated
# Use the actual scene, entry admission and native bodies. The fixture
# releases every trial and calls match_teardown after the last group.
const SECTION := [35, 60, 100, 150, 200, 300, 400, 500, 600]
const EDGES := [Vector2(-27.8,34), Vector2(-45,53), Vector2(-57,65),
	Vector2(-68,76), Vector2(-81,89), Vector2(-94,102), Vector2(-96,104),
	Vector2(-92,100), Vector2(-83,90)]
const CUTS := [400, 200, 100, 60]
const MOUTHS := 12
const STRIDE := 15
var crossed := {}
var space: PhysicsDirectSpaceState3D

func exercise() -> void:
	var director: AsterAssault = game.assault
	var world: World3D = game.get_world_3d()
	game.player.alive = false
	space = world.direct_space_state
	check(Engine.physics_ticks_per_second == 60, "60 Hz simulation")
	check(game.has_meta(AsterRedCanyon.SAND_STEP), "native canyon sand index")
	check(AsterRedCanyon.ground_size() == MOUTHS, "twelve entrances")
	if not game.has_meta(AsterRedCanyon.SAND_STEP) or AsterRedCanyon.ground_size() != MOUTHS:
		return
	_surface()
	# The director normally prepares one choice or branch set per frame.
	for _step in MOUTHS * 3:
		if director._cave_cursor >= MOUTHS:
			break
		director._prepare_cave(world)
	check(director._cave_routes.size() == MOUTHS, "all mouths admitted by director")
	var guides := {}
	for z in SECTION:
		guides[z] = []
	for z in CUTS:
		crossed[z] = {}
	for variation in 2:
		var files: Array[PackedVector3Array] = []
		for mouth in MOUTHS:
			var path := director._cave_route(mouth,variation)
			if not _valid(path,false,"mouth %d variant %d" % [mouth,variation]):
				continue
			var eye := Vector3(0,9.617962+AsterPlayer.STAND_EYE,13.18)
			check(director.screened_from_camera(world,eye,path[0]),"screened mouth %d variant %d" % [mouth,variation])
			files.append(path)
			for z in SECTION:
				var x := _intersection(path,z)
				if is_finite(x):
					guides[z].append(x)
		if files.size() == MOUTHS:
			_march(files,variation)
	for z in SECTION:
		_width(z,guides[z],false)
		if z in CUTS:
			_width(z,crossed[z].values(),true)
	var heavy := director._ground_route(AsterRedCanyon.heavy_route())
	if _valid(heavy,true,"Crusher"):
		var single: Array[PackedVector3Array] = [heavy]
		_march(single,2)
	space = null

func _edges(z: float) -> Vector2:
	for i in range(1,SECTION.size()):
		if z <= SECTION[i]:
			return EDGES[i-1].lerp(EDGES[i],inverse_lerp(SECTION[i-1],SECTION[i],z))
	return EDGES[-1]

func _surface() -> void:
	# Build the independent reference from the displayed terrain tiles,
	# never from SandStep.faces or the baked height tables.
	var faces := PackedVector3Array()
	for tile: MeshInstance3D in game.get_node("RedCanyon/Ground").find_children("*","MeshInstance3D",true,false):
		var label := String(tile.name)
		if label.begins_with("Sand • Wadi") or label.begins_with("Sand • Salt pan and distant ridge"):
			faces.append_array(tile.global_transform * tile.mesh.get_faces())
	var visible := TriangleMesh.new()
	if faces.is_empty() or not visible.create_from_faces(faces):
		check(false, "terrain render triangles")
		return
	var near := AsterRedCanyon._near
	var far := AsterRedCanyon._far
	var seam := far.start.y
	var split := absf(seam - near.start.y - (near.size.y-1) * near.step)
	for column in near.size.x:
		var x := near.start.x + near.step * column
		var point := Vector2(x,seam)
		split = maxf(split,absf(near.sample(point,INF) - far.sample(point,-INF)))
	check(split < .002, "continuous Wadi and salt pan seam, max %.6f m" % split)
	var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = AsterArt.SOLID
	# Probe the sand itself even beneath overhangs. Admission and the
	# moving capsule checks below retain all obstacles and terrain.
	var rocks: Array[RID] = []
	for body: StaticBody3D in game.get_node("RedCanyon").find_children("*","StaticBody3D",true,false):
		if body.has_meta(&"assault_rock"):
			rocks.append(body.get_rid())
	ray.exclude = rocks
	var rows := PackedFloat32Array([seam-.035,seam+.035])
	for z in range(42,575,4):
		rows.append(z+.137)
	var errors := 0
	var max_error := 0.
	var worst := Vector3.ZERO
	var grades := PackedFloat32Array()
	var bends := PackedFloat32Array()
	var samples := PackedInt32Array()
	bends.resize(9)
	samples.resize(9)
	for z in rows:
		var span := _edges(z)
		var prev := INF
		var older := INF
		for i in 41:
			var x := lerpf(span.x,span.y,(i+.5)/41.)
			var p := Vector3(x,AsterRedCanyon.height(x,z,INF),z)
			if not p.is_finite():
				errors += 1
				older = INF
				prev = INF
				continue
			ray.from = p + Vector3.UP
			ray.to = p + Vector3.DOWN
			var hit := space.intersect_ray(ray)
			var mesh := visible.intersect_segment(ray.from,ray.to)
			if hit.is_empty() or mesh.is_empty() or not sand._sand.has(hit.rid):
				if errors < 4:
					printerr("VALLEY missing sand at ",p)
				errors += 1
				older = INF
				prev = INF
				continue
			var error := maxf(absf(hit.position.y-p.y),absf(mesh.position.y-p.y))
			error = maxf(error,absf(mesh.position.y-hit.position.y))
			if error > max_error:
				max_error = error
				worst = p
			# Retained footings of the wind-cut screen and eastern hive
			# are included in the height comparison, outside the grade test.
			if Vector2(x-14.5,z-82.4).length() < 13. or (x >= 86. and z >= 428. and z <= 572.):
				older = INF
				prev = INF
				continue
			var n: Vector3 = hit.normal
			grades.append(Vector2(n.x,n.z).length() / maxf(.001,n.y))
			if is_finite(older):
				# A tilted plane gives zero midpoint departure. Require
				# small undulations in each third across and along the fan.
				var zone := (0 if z < 150. else (3 if z < seam else 6)) + floori((i-1)*3./41.)
				bends[zone] += absf(prev - (older + hit.position.y) * .5)
				samples[zone] += 1
			older = prev
			prev = hit.position.y
	check(errors == 0 and max_error < .01, "mesh, Jolt and survey missing=%d max=%.6f m at %s" % [errors,max_error,worst])
	if grades.is_empty():
		check(false, "valley surface samples")
		return
	grades.sort()
	var p95 := grades[floori(.95 * grades.size())]
	check(grades.size() >= 5000 and p95 <= .10 and grades[-1] <= .15,
		"open valley slope samples=%d p95=%.4f max=%.4f" % [grades.size(),p95,grades[-1]])
	for zone in samples.size():
		var wave := bends[zone] / maxi(1,samples[zone])
		check(samples[zone] > 100 and wave > .001 and wave < .12,
			"zone %d mean transverse departure %.4f m (%d samples)" % [zone,wave,samples[zone]])

func _valid(path: PackedVector3Array, heavy: bool, label: String) -> bool:
	var director: AsterAssault = game.assault
	var ok := path.size() >= 2 and path[0].z >= 600. and path[-1].z < 39.
	for p in path:
		ok = ok and p.is_finite()
	if ok:
		ok = director._entry_is_clear(game.get_world_3d(),path,1.82 if heavy else .72,1.22 if heavy else .57)
	check(ok,"clear route " + label)
	return ok

func _intersection(path: PackedVector3Array, z: int) -> float:
	for i in range(1,path.size()):
		var a := path[i-1]
		var b := path[i]
		if a.z > z and b.z <= z:
			return lerpf(a.x,b.x,inverse_lerp(a.z,b.z,z))
	# Apron endpoints lie on the curved perimeter at Z=33..37.
	return path[-1].x if z == 35 else INF

func _width(z: int, values: Array, moving: bool) -> void:
	var label := ("movement" if moving else "guides") + " Z=%d" % z
	if values.size() != 2*MOUTHS:
		check(false,"%s only %d/24 crossings" % [label,values.size()])
		return
	values.sort()
	var target := _edges(z)
	var edge := Vector2(values.front(),values.back())
	var delta := (target-edge).abs()
	# At Z500 the eastern lane bends around the hive. At Z600
	# several mouths are still blending into their open-valley files.
	var margin := 6. if moving else 4.5
	if z == 600:
		margin = 14.
	var right := 20. if z == 500 else margin
	var largest := 0.
	for i in range(1,values.size()):
		largest = maxf(largest,values[i]-values[i-1])
	check(delta.x <= margin and delta.y <= right and largest < .30*(target.y-target.x),
		"%s edges=%s span=%.2f m largest gap=%.2f m" % [label,edge,edge.y-edge.x,largest])

func _support(query: PhysicsShapeQueryParameters3D, body: Vector4, p: Vector3, axis: Vector3) -> float:
	var turn := Basis.IDENTITY
	if body.w != 0.:
		turn = Basis(Vector3.UP,atan2(axis.x,axis.z)) * Basis(Vector3.RIGHT,PI*.5)
	var center := p + Vector3.UP * body.z + axis * body.w
	query.transform = Transform3D(turn,center + Vector3.UP * .1)
	query.motion = Vector3.DOWN * .2
	var hit := space.cast_motion(query)
	if hit.size() != 2 or hit[0] >= 1.:
		return INF
	return absf(.1 - .2 * hit[0])

func _march(paths: Array[PackedVector3Array], variation: int) -> void:
	var director: AsterAssault = game.assault
	var heavy := variation == 2
	var starts := []
	var kinds := []
	for path in paths:
		starts.append(path[0])
		kinds.append(K.SUPER_TANK if heavy else K.GROUND)
	if not spawn(kinds,starts):
		return
	if not heavy:
		pool.route_valley(director._cave_routes,AsterRedCanyon.CAVE_THROAT_DEPTH)
	for i in paths.size():
		var path := paths[i]
		var confined := 0 if heavy else director._cave_throat_points(path)
		if not pool.role_entry(pool.handle(i),path.slice(1),confined):
			check(false,"entry order variant=%d slot=%d" % [variation,i])
			return
	var body: Vector4 = pool.role_info(pool.handle(0)).capsule
	var hull := CapsuleShape3D.new()
	hull.radius = body.x
	hull.height = body.y
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = hull
	query.collision_mask = AsterRedCanyon.SandStep.MASK
	var previous := pool.positions()
	var done := {}
	var maximum := 0.
	var worst := Vector3.ZERO
	var probes := 0
	var steps := 0
	var limit := 36000 if heavy else 14400
	while steps < limit and done.size() < paths.size() and not game.lost:
		tick(STRIDE)
		steps += STRIDE
		var positions := pool.positions()
		var poses := pool.instances() if heavy else PackedFloat32Array()
		for i in paths.size():
			if done.has(i):
				continue
			var p := positions[i]
			if not pool.handle(i) or not p.is_finite() or (heavy and poses.size() < 16):
				check(false,"lost marcher variant=%d slot=%d" % [variation,i])
				return
			var axis := Vector3(poses[2],0,poses[10]).normalized() if heavy else Vector3.BACK
			var gap := _support(query,body,p,axis)
			probes += 1
			if gap > maximum:
				maximum = gap
				worst = p
			if not heavy:
				var key := variation*MOUTHS + i
				for z in CUTS:
					if previous[i].z > z and p.z <= z and not crossed[z].has(key):
						crossed[z][key] = lerpf(previous[i].x,p.x,inverse_lerp(previous[i].z,p.z,z))
			if pool.route_info(i).x > 0.:
				check(p.z < 39., "reached apron variant=%d slot=%d step=%d at %s" % [variation,i,steps,p])
				done[i] = steps
		previous = positions
	for i in paths.size():
		if not done.has(i):
			printerr("VALLEY stalled ",variation," slot=",i," at=",previous[i]," state=",pool.role_info(pool.handle(i)))
	check(done.size() == paths.size(),"variant %d arrivals %d/%d" % [variation,done.size(),paths.size()])
	check(probes >= paths.size()*300 and maximum < .015,
		"variant %d support samples=%d max=%.6f m at %s" % [variation,probes,maximum,worst])
