extends "res://tests/hit_contacts.gd"

# Compare the actual ray chain with the closest exact surface on each actor.
const SIGHT := AsterArt.SOLID | AsterArt.ENEMY
const ORIGIN := Vector3(0., 25., 50.)
var _tested := 0

func _probe(start: Vector3, end: Vector3, actors: Array, label: String) -> Dictionary:
	var world := player.get_world_3d()
	var actual := AsterBallistics.trace(world, start, end, SIGHT)
	var cover := AsterArt.ray(world, start, end, AsterArt.SOLID, true)
	var limit: Vector3 = cover.get("position", end)
	var closest := start.distance_to(limit)
	var hits := {}
	for actor: AsterBug in actors:
		var candidate := actor.direct_contact(start, limit)
		if not candidate.is_empty():
			hits[actor] = candidate
			closest = minf(closest, start.distance_to(candidate.position))
	var target: Object = actual.get("collider")
	if hits.is_empty():
		_check(target == cover.get("collider"), label + " expected cover or miss")
	elif not hits.has(target):
		_check(false, label + " missed target")
	else:
		var hit: Dictionary = hits[target]
		_check(absf(start.distance_to(actual.position) - closest) < .001, label + " nearest")
		_check(actual.rid == target.get_rid() and hit.organ == actual.organ and hit.surface == actual.surface
			and hit.face_index == actual.face_index and hit.position.distance_to(actual.position) < .001
			and hit.normal.dot(actual.normal) > .999, label + " contact")
	_tested += 1
	return actual

func _cases() -> void:
	var a := _spawn(Kind.GROUND, ORIGIN)
	var b := _spawn(Kind.GROUND, ORIGIN + Vector3.BACK * .37)
	var z := ORIGIN + Vector3.UP * .8
	var start := z + Vector3.FORWARD * 6.
	var end := z + Vector3.BACK * 6.
	var shield := AsterArt.collider(game, Vector3(4., 4., .1), start.lerp(z, .4), AsterArt.SOLID)
	await physics_frame
	_check(_probe(start, end, [a,b], "blocked").get("collider") == shield, "cover wins")
	shield.global_position.x = 2.3
	await physics_frame
	_check(_probe(start, end, [a,b], "overlap").get("collider") == a, "front of overlapping targets")
	_probe(z, end, [a,b], "inside boxes")
	b.global_transform = a.global_transform
	await physics_frame
	_check(_probe(start, end, [a,b], "coincident").get("collider") in [a,b], "coincident targets")
	b.global_position.z += .37
	var deaths := [0]
	a.died.connect(func(_actor: AsterBug) -> void: deaths[0] += 1)
	a.damage(100000., Vector3.INF, Vector3.UP, INF, -1, true)
	a.damage(100000., Vector3.INF, Vector3.UP, INF, -1, true)
	_check(deaths[0] == 1, "single death")
	_check(_probe(start, end, [a,b], "immediate death").get("collider") == b, "live target after death")
	await physics_frame
	_check(_probe(start, end, [a,b], "deferred death").get("collider") == b, "deferred collision layer")
	shield.free()
	_clear()
	var flyer := _spawn(Kind.FLYER, ORIGIN)
	var found := 0
	var missed := 0
	for i in range(-9, 10):
		flyer.global_position.x = i * .45
		var point := ORIGIN + Vector3.UP * .02
		var hit := _probe(point + Vector3.FORWARD*6., point + Vector3.BACK*6., [flyer], "crossing %d" % i)
		found += int(hit.get("collider") == flyer)
		missed += int(hit.is_empty())
		await physics_frame
	_check(found > 0 and missed > 0, "flyer entered and left the ray")
	print("HQ11 VISIT rays=", _tested, " flyer_hits=", found, " misses=", missed, " failures=",failures)
	_clear()
