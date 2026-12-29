extends SceneTree

# Additional instrumented approach, excluded from Release timings.
class Probe extends "res://scripts/swarm_battle.gd":
	var previous := PackedVector3Array()
	var blocked := {}
	var longest := {}
	var rock_id := 0
	var rock_start := Vector3.ZERO
	var nearest := INF
	var pinned := false

	func _begin_step() -> void:
		super._begin_step()
		if not active or step % 60 != 0 and step != 1019:
			return
		var points := pool.positions()
		var current := 0
		for i in points.size():
			var id := pool.handle(i)
			if not id:
				continue
			var p := points[i]
			if step == 0:
				var distance := Vector2(p.x, p.z).distance_to(Vector2(14.75, 85.77))
				if distance < nearest:
					nearest = distance
					rock_id = id
					rock_start = p
			elif p.z > 55. and p.distance_squared_to(previous[i]) < .01 and pool.role_info(id).state == "incoming":
				blocked[id] = blocked.get(id, 0) + 1
				current = maxi(current, blocked[id])
				if blocked[id] >= 2 and (not longest.has(id) or longest[id][1] < blocked[id]):
					longest[id] = [pool.kind_of(id), blocked[id], p]
			else:
				blocked.erase(id)
		previous = points
		if step in [600, 960, 1019]:
			print("GROUND STALLS ", step, " longest=", current, " ids=", longest.size(),
				" rock=", rock_id, " start=", rock_start, " now=", pool.track(rock_id))
			if step == 1019:
				for id in longest:
					var final := pool.track(id)
					print("GROUND HALT ", id, " ", longest[id], " final=", final)
					if not final.is_empty() and blocked.get(id, 0) >= 2:
						pinned = true

	func _shutdown() -> void:
		if pinned:
			_fail("unresolved stop on open approach")
		else:
			super._shutdown()

func _initialize() -> void:
	var probe := Probe.new()
	probe.args = PackedStringArray(["--swarm-battle", "--ground-horde", "--ground-natural", "--battle-measure"])
	probe.full_native = true
	probe.native = true
	probe.bench = true
	root.add_child.call_deferred(probe)
