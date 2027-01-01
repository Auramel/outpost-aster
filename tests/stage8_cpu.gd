extends SceneTree

# Run unchanged on the two builds. Compare the digest as well as the
# independent grid, segment, gun order and support checks.
const STEER := Vector3(2., 1.68, 3.)
var checks := 0
var failures := 0
var bytes := PackedByteArray()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		if failures < 10:
			printerr("FAIL CPU ",label)
		failures += 1

func grid() -> void:
	var solver := AsterGroundSpacing.new()
	var points := PackedVector3Array()
	var ids := PackedInt64Array()
	var tanks := PackedByteArray()
	var cells := {}
	for x: int in [-129,-128,-127,-1,0,1,127,128,129]:
		for z: int in [-129,-128,-127,-1,0,1,127,128,129]:
			for k in 4:
				var at := Vector3(2*x+.23*k,.05*k,2*z+.11*k)
				var j := points.size()
				points.append(Vector3.INF if j%19 == 3 else at)
				ids.append(0 if j%13 == 4 else j+71)
				tanks.append(int(j%7 == 0))
				if ids[j] and points[j].is_finite():
					var key := Vector2i(x,z)
					if not cells.has(key):
						cells[key] = []
					cells[key].append(j)
	var epoch := solver.rebuild(points,ids,tanks,2.,1.68,3.)
	for x: int in [-128,0,128]:
		for z: int in [-128,0,128]:
			var expected := PackedInt32Array()
			for i in range(x-1,x+2):
				for j in range(z-1,z+2):
					expected.append_array(PackedInt32Array(cells.get(Vector2i(i,j),[])))
			var seen := solver.neighbor_indices(Vector2i(x,z))
			check(seen==expected,"wrapped grid cell order")
			bytes.append_array(seen.to_byte_array())
	# The grid owns old cells while avoidance reads live positions.
	points[0] += Vector3(.1,0,.1)
	var out := PackedVector3Array()
	for i in points.size():
		if ids[i] and points[i].is_finite():
			out.append(solver.steer(points,epoch,ids[i],bool(tanks[i]),points[i],Vector3.FORWARD))
	bytes.append_array(out.to_byte_array())

func words() -> void:
	var pool := AsterSwarmMarch.new()
	var poses := PackedVector3Array()
	for x: float in [0.,.49999997,.5,.50000006,.99999994,1.,1.00000012,1.4999999,1.5,1.5000001,1.99999988]:
		for z: float in [0.,.5,1.,1.5,1.99999988]:
			poses.append(Vector3(x,0,z))
	var phases := PackedFloat32Array()
	phases.resize(poses.size())
	for n: int in [1,31,32,63,64,65,127,128,129,191,192,193]:
		var faces := PackedVector3Array()
		for j in n:
			var y := j / 512.
			faces.append_array(PackedVector3Array([Vector3(-1,y,-1),Vector3(-1,y,6),Vector3(6,y,-1)]))
		if not pool.setup(faces,poses,poses,phases,3.,STEER):
			check(false,"word setup")
			continue
		var seated := pool.positions()
		for p in seated:
			check(absf(p.y - ((n-1) / 512. - .014)) < .000001,"last face in word")
		bytes.append_array(seated.to_byte_array())

func vertex(offset: Vector3, x: int, z: int) -> Vector3:
	return offset + Vector3(x*.375,.075*sin(.82*x+.34*z)+.05*cos(.81*z),z*.375)

func by_priority(a: Array,b: Array) -> bool:
	if a[0]!=b[0]:
		return a[0]>b[0]
	return a[1]<b[1] if a[1]!=b[1] else a[2]<b[2]

func targets(pool: AsterSwarmMarch, pivot: Vector3, rocket: bool) -> void:
	var positions := pool.positions()
	var impacts := PackedVector3Array([pivot,pivot+Vector3.RIGHT])
	const RADIUS := 1.5
	const REACH := 2.45
	const FRONT := -1.5
	var ranks := []
	for i in positions.size():
		if not pool.handle(i):
			continue
		var p := positions[i]
		var hit := p + Vector3(0,.64,0)
		var d := pivot.distance_squared_to(hit)
		if d>REACH*REACH or (rocket and p.z<FRONT):
			continue
		var density := 0
		if rocket:
			for q in positions:
				if q.is_finite() and q.z>=FRONT and p.distance_squared_to(q)<RADIUS*RADIUS:
					density += 1
			if density<2:
				continue
			for strike in impacts:
				var delta := hit-strike
				delta.y = 0.
				if delta.length_squared()<RADIUS*RADIUS:
					density -= 3
		ranks.append([density,d,i])
	ranks.sort_custom(by_priority)
	var expected := PackedInt64Array()
	for rank: Array in ranks:
		expected.append(pool.handle(rank[2]))
	var seen := pool.rank_gun(pivot,REACH,RADIUS,FRONT,2,3.,impacts,3 if rocket else 0)
	check(seen==expected,"turret rank with overlapping bucket addresses")
	bytes.append_array(seen.to_byte_array())

func terrain() -> void:
	var pool := AsterSwarmMarch.new()
	var faces := PackedVector3Array()
	var starts := PackedVector3Array()
	var phases := PackedFloat32Array()
	var centers := PackedVector3Array()
	for offset in [Vector3.ZERO,Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]:
		var c: Vector3 = offset*512.
		centers.append(c)
		for x in range(-9,9):
			for z in range(-9,9):
				var a := vertex(c,x,z)
				var b := vertex(c,x+1,z)
				var d := vertex(c,x,z+1)
				var e := vertex(c,x+1,z+1)
				faces.append_array(PackedVector3Array([a,d,e,a,e,b]))
		for x in range(-5,6):
			for z in range(-5,6):
				starts.append(c+Vector3(x*.5+.000001*((z+5)%3-1),0,z*.5))
				phases.append(0.)
	if not pool.setup(faces,starts,starts,phases,3.,STEER):
		check(false,"terrain setup")
		return
	var seated := pool.positions()
	bytes.append_array(seated.to_byte_array())
	pool.reindex()
	for c in centers:
		var expected := PackedInt32Array()
		for i in seated.size():
			var gap := seated[i]-c
			gap.y = 0.
			if gap.length_squared()<=4.:
				expected.append(i)
		check(pool.along(c,c,2.,true)==expected,"wrapped combat buckets")
		targets(pool,c,false)
		targets(pool,c,true)
	for j in range(0,starts.size(),17):
		var id := pool.handle(j)
		var transferred := pool.transfer(j)
		check(transferred.size()==5 and transferred[0]==seated[j] and transferred[1].is_finite(),"normal")
		check(pool.resolve(id)<0 and pool.transfer(j).is_empty(),"retired generation")
		bytes.append_array(transferred.to_byte_array())
	for c in centers:
		targets(pool,c,true)

func _initialize() -> void:
	grid()
	words()
	terrain()
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(bytes)
	print("CPU CHECKS ",checks," failures=",failures," bytes=",bytes.size()," sha256=",digest.finish().hex_encode())
	quit(int(failures>0))
