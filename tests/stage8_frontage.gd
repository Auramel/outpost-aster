extends SceneTree

# Probe the actual placement, not the distribution formula in isolation.
# Run headless at fixed 60 Hz with the same flags as swarm_battle.
class Probe extends "res://scripts/swarm_battle.gd":
	var invalid := 0

	func finish_step() -> void:
		if not active:
			return
		if step in [0, 60, 300, 540, 780, 1019]:
			measure()
		if invalid:
			_fail("distribution or obstruction")
			return
		super.finish_step()

	func measure() -> void:
		var cast := PhysicsShapeQueryParameters3D.new()
		cast.collision_mask = AsterArt.SOLID
		var skip: Array[RID] = []
		for rid in game.get_meta(AsterRedCanyon.SAND_STEP)._sand:
			skip.append(rid)
		cast.exclude = skip
		var cap := CapsuleShape3D.new()
		cap.radius = .65
		cap.height = 1.6
		cast.shape = cap
		var data := pool.contacts()
		var outside := [0,0]
		var off := [[0, 0], [0, 0]]
		var bins := [[0,0,0,0,0,0,0,0,0,0], [0,0,0,0,0,0,0,0,0,0]]
		for i in data[0].size():
			if data[5][i]:
				continue
			var air := int(data[6][i] != 0)
			if not air and pool.recon(data[0][i]).off_ground:
				continue
			var p: Vector3 = data[7][i]
			if step > 0 and p.z < 60.:
				continue
			var banks := FRONTAGE.section(p.z)
			var t := inverse_lerp(banks.x, banks.y, p.x)
			if t < 0. or t > 1.:
				outside[air] += 1
				off[air][int(t > 1.)] += 1
			bins[air][clampi(floori(10. * t), 0, 9)] += 1
			if step == 0:
				cast.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * (.0 if air else .85))
				var hits := space.direct_space_state.intersect_shape(cast, 1)
				if t < 0. or t > 1. or not hits.is_empty():
					invalid += 1
					if invalid <= 8:
						printerr("OBSTRUCTION ", air, " ", i, " ", p, " ", hits)
		print("FRONT ", step, " ", JSON.stringify(bins), " outside ", outside)
		for layer in [0, 1]:
			var band: Array = bins[layer]
			var number := int(band.reduce(func(a,b): return a + b, 0))
			if number < 500:
				continue
			if step == 0:
				if band.min() < .07 * number or band.max() > .13 * number:
					invalid += 1
			else:
				# The front narrows towards the fort. Free flight above the
				# banks is allowed, but cannot pad either check for flank traffic.
				var west := int(band.front()) - int(off[layer][0])
				var east := int(band.back()) - int(off[layer][1])
				var inside := number - int(outside[layer])
				print("BANKS ", step, " layer ", layer, " west ", west, " east ", east, " inside ", inside)
				if inside < .85 * number or mini(west, east) < .035 * inside \
						or band.front() < .05 * number or band.back() < .05 * number \
						or band[4] + band[5] > .27 * inside:
					invalid += 1

func _initialize() -> void:
	root.add_child.call_deferred(Probe.new())
