extends "res://tests/swarm_fixture.gd"
# Isolated full-native pool, --headless --fixed-fps 60 -- --automated.
# The scene has no live director. All inputs are controlled here.
const EYE := Vector3(0, 3, 35)
const REACH := 105.
const YAW := .62
const PITCH := .92


func exercise() -> void:
	_scan()
	_hidden()
	_generation()
	_passenger()
	_burrow()


func _posts(axis := Vector3.BACK, distance := REACH) -> PackedVector3Array:
	var rows := PackedVector3Array()
	rows.resize(7 * 4)
	rows.fill(Vector3.ZERO)
	for post: int in [0, 6]:
		rows[post*4] = EYE
		rows[post*4+1] = axis
		rows[post*4+2] = Vector3(distance, YAW, PITCH)
		rows[post*4+3] = Vector3(PITCH, 0, 0)
	return rows


func _query(rows: PackedVector3Array, lock := 0, ignored := 0, phase := 0, mask := 0) -> Array:
	var locks := PackedInt64Array([lock, 0, 0, 0, 0, 0, 0])
	var refused := PackedInt64Array([ignored, 0, 0, 0, 0, 0, 0])
	return pool.garrison_targets(rows, locks, refused, phase, mask)


# Independent linear oracle for equal threats spaced more than four metres
# apart. No cell or shared-heap lookup and no common distance or sector code.
func _reference(rows: PackedVector3Array, ignore: int, occupied: int) -> int:
	var handle := 0
	var best := INF
	for candidate in pool.role_handles(K.GROUND):
		if candidate == ignore:
			continue
		var line := pool.track(candidate)[0] - rows[0]
		var distance := line.length()
		var direction := AsterArt.horizontal(line).normalized()
		if distance > rows[2].x or absf(line.y) > PITCH*distance or direction.dot(rows[1]) < YAW:
			continue
		var rank := distance + (REACH + 1. if occupied == candidate else 0.)
		if rank < best or rank == best and pool.resolve(candidate) < pool.resolve(handle):
			best = rank
			handle = candidate
	return handle


func _scan() -> void:
	var kinds := []
	var points := []
	for i in 32:
		kinds.append(K.GROUND)
		points.append(at(-23.6 + (i % 8) * 6.7, 44. + floori(i / 8.) * 10.1))
	if not spawn(kinds, points):
		return
	var good := true
	for sample in 48:
		var axis := Vector3.BACK.rotated(Vector3.UP, sample * TAU / 48.)
		var rows := _posts(axis, 8. + (sample * 37) % 97)
		var excluded := id(K.GROUND, sample % 32)
		var answer := _query(rows, 0, excluded)
		var primary := _reference(rows, excluded, 0)
		var secondary := _reference(rows, 0, primary)
		good = good and answer[0][0] == primary and answer[0][6] == secondary
		if primary:
			good = good and answer[1][0].is_equal_approx(pool.track(primary)[0]) and answer[1][1].is_equal_approx(pool.track(primary)[1])
	check(good, "G03 96 individual sectors, ranges, refusals and lock penalties match full scan")
	var sector := _posts()
	check(pool.garrison_can_aim(sector, 6, EYE + Vector3(1.,-3.,2.)) and
		not pool.garrison_can_aim(sector, 6, EYE + Vector3(1.,-8.,2.)) and
		not pool.garrison_can_aim(sector, 6, EYE + Vector3(5.,-3.,2.)) and
		not pool.garrison_can_aim(sector, 6, EYE + Vector3.FORWARD),
		"G03 lead respects close depression, traverse and rear stops")
	var pair: PackedInt64Array = _query(_posts())[0]
	check(pair[0] != 0 and pair[6] != 0 and pair[0] != pair[6], "G03 two simultaneous vacancies distribute fire")
	check(_query(_posts(), pair[0], 0, 1)[0][0] == pair[0] and _query(_posts(), 0, 0, 1)[0][0] == 0,
		"G03 track every tick, stagger searches")
	check(_query(_posts(Vector3.FORWARD), pair[0], 0, 1)[0][0] == 0 and
		_query(_posts(Vector3.BACK, 1.), pair[0], 0, 1)[0][0] == 0, "G03 reject stale sector and range immediately")


func _hidden() -> void:
	var kinds := [K.GROUND]
	var points := [at(26, 96)]
	for i in 9:
		kinds.append(K.GROUND)
		points.append(at(0, 48 + 5*i))
	if not spawn(kinds, points):
		return
	var mask := AsterBugProjectile.CREW_LAYER
	var obstacle := AsterArt.collider(game, Vector3(2., 12., .5), Vector3(0, 2, 42), mask)
	var rows := _posts()
	var first := _query(rows, 0, 0, 0, mask)
	var rank: int = first[2][0]
	check(first[0][0] == 0 and rank == 8, "G03 defer blocked candidates after bounded visibility work")
	rows[3] = Vector3(PITCH, 0, rank)
	var next := _query(rows, 0, 0, 0, mask)
	check(next[0][0] == id(K.GROUND) and next[2][0] == 0, "G03 acquire clear alternative beyond first eight")
	obstacle.free()


func _generation() -> void:
	if not spawn([K.SHOOTER, K.RAM], [at(0, 43), at(4, 43)]):
		return
	var old := id(K.SHOOTER)
	check(_query(_posts())[0][0] == old, "G03 ranged threat has priority")
	damage.hit(old, -1, 1e6, Vector3.INF, Vector3.UP, INF)
	tick(120)
	var ok := pool.reinforce(PackedVector3Array([at(0, 45)]), PackedVector3Array([at(0, 25)]),
		PackedVector3Array([Vector3(0, 0, 1)]), PackedVector2Array([Vector2.ZERO]), 1., PackedInt32Array([K.SHOOTER]))
	pool.reindex()
	var fresh := id(K.SHOOTER)
	check(ok and old != fresh and (old & 0xffffffff) == (fresh & 0xffffffff) and
		_query(_posts(), old, 0, 1)[0][0] == 0 and _query(_posts())[0][0] == fresh,
		"G03 recycled slot cancels stale lock and requires acquisition")


func _passenger() -> void:
	if not spawn([K.TRANSPORTER, K.GROUND, K.KAMIKAZE], [Vector3(3, 19, 84), at(3, 84), Vector3(-6, 18, 83)]):
		return
	var passenger := id(K.GROUND)
	var carrier := id(K.TRANSPORTER)
	check(pool.embark(carrier, passenger), "G03 embark")
	pool.reindex()
	check(_query(_posts())[0][0] == id(K.KAMIKAZE) and _query(_posts(), passenger, 0, 1)[0][0] == 0 and
		_query(_posts(), carrier, 0, 1)[0][0] == carrier, "G03 airborne threats, carrier and passenger masks")


func _burrow() -> void:
	game.player.alive = false
	if not spawn([K.RAM], [at(0, 43)]):
		return
	var ram := id(K.RAM)
	check(_query(_posts())[0][0] == ram, "G03 exposed ram")
	for i in 160:
		tick()
		if info(K.RAM).buried:
			break
	check(info(K.RAM).buried and _query(_posts(), ram)[0][0] == 0 and _query(_posts(), ram, 0, 1)[0][0] == 0,
		"G03 burrowing cancels existing lock and new acquisition")
