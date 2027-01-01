extends "res://tests/swarm_fixture.gd"
# --headless --fixed-fps 60 --script tests/swarm_gallery.gd -- --automated --no-garrison

func exercise() -> void:
	game.player.alive = false
	for gun: AsterTurret in game.turrets:
		gun.hp = 0.
	game.core.hp = 1e7
	var outer: AsterStructure = game.outer_gate
	var inner: AsterStructure = game.gate
	for gate: AsterStructure in game.entry_gates:
		check(gate.blocking and gate._solid.collision_layer == AsterArt.SOLID, gate.name + " intact")
		gate.damage(gate.hp - 1., INF)
	if not spawn([K.RAM], [at(1.05,43.)]):
		return
	var before: float = game.core.hp
	for step in 1200:
		tick()
		if not outer.hp:
			break
	check(not outer.hp and inner.blocking and pool.positions()[0].z > outer.global_position.z, "outer impact before crossing")
	await physics_frame
	for step in 600:
		tick()
		if not inner.hp:
			break
	check(not inner.hp and pool.positions()[0].z > inner.global_position.z and ground.events.get("ram",0) == 2, "inner impact from buffer")
	await physics_frame
	tick(660)
	check(game.core.hp < before and pool.positions()[0].z < 0., "ram climbs after breaking both pairs")

	for side: float in [-1.,1.]:
		var start := Vector3(side * 1.55,.07,13.50)
		if spawn([K.RAM], [start]):
			pool.route_resume(id(K.RAM),start,-1)
			tick(360)
			check(_inside(pool.positions()[0]), "offset ram leaves jamb " + str(side))
	for kind in [K.GROUND,K.SHOOTER,K.TANK,K.SUPER_TANK]:
		var start := at(-1.05,26.)
		if not spawn([kind], [start]):
			continue
		pool.route_resume(id(kind),start,-1)
		before = game.core.hp
		var limits := Vector2.ZERO
		var hulls: Array[PackedVector3Array] = []
		if kind == K.SUPER_TANK:
			for key in [&"Fore",&"Hammer",&"Mid",&"Hind"]:
				var mesh: Mesh = AsterFaunaModels.parts(kind)[key]
				hulls.append(mesh.create_convex_shape().points)
		for step in 1800:
			tick()
			if kind == K.SUPER_TANK and pool.positions()[0].x < 2.9:
				limits = _sweep(id(kind),hulls,limits)
			if game.core.hp < before:
				break
		check(_inside(pool.positions()[0]) and game.core.hp < before,
			"assault %d reaches airlock at %s" % [kind,pool.positions()[0]])
		if kind == K.SUPER_TANK:
			print("CRUSHER limb sweep at gate and stair rail ",limits)
			check(limits.x>1. and limits.x<3.25,"folded limbs clear gallery walls")
			check(limits.y>1. and limits.y<2.98,"folded limbs clear stair rails")
			# Test the animated carapace, including its overhanging tail.
			var shell: Mesh = AsterFaunaModels.parts(kind)[&"Body"]
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = shell.create_convex_shape()
			query.collision_mask = AsterArt.SOLID
			var clear := true
			for i in 12:
				tick(5)
				query.transform = pool.part_transform(id(kind),0)
				for hit in game.get_world_3d().direct_space_state.intersect_shape(query):
					if hit.collider.name == &"R2Guard_GateRailsCollision":
						clear = false
			check(clear, "crusher tail clears the rails throughout strike")

	# Guards pursue an operator within their post radius. The catapult
	# closes for melee after losing its throwing organ.
	for kind in [K.REAPER,K.STARBREAKER,K.CATAPULT]:
		var start := at(.5,19.5)
		if not spawn([kind],[start]):
			continue
		pool.route_resume(id(kind),start,-1)
		game.player.alive = true
		if kind == K.CATAPULT:
			cut(id(kind),ground.stats[kind].dmg_zones.find(AsterDamage.Zone.TAIL))
		for step in 750:
			var p := pool.positions()[0]
			if _inside(p):
				break
			var z := p.z - 2.49
			game.player.global_position = Vector3(.5,clampf((11.58-z)*.614,.04,7.02),z)
			tick()
		check(_inside(pool.positions()[0]), "pursuit up the stairs " + str(kind))
		game.player.alive = false

	var party := [K.RAM,K.GROUND,K.TANK,K.SUPER_TANK,K.SHOOTER,K.GROUND,K.TANK]
	var points := []
	for i in party.size():
		points.append(at(.7 if i%2 else -.7,43.+i*2.7))
	if spawn(party,points):
		tick(2700)
		var arrived := 0
		for p in pool.positions():
			arrived += int(_inside(p))
		check(arrived == party.size(), "mixed column enters courtyard " + str(pool.positions()))

	for gate: AsterStructure in game.entry_gates:
		var start := gate.global_position + Vector3.RIGHT * 2.95
		if not spawn([K.GROUND],[start]):
			continue
		pool.route_resume(id(K.GROUND),start,-1)
		gate.repair(gate.max_hp)
		gate.tick(DT)
		check(not gate.blocking and not gate._solid.collision_layer, gate.name + " waits for jamb")
		pool.route_resume(id(K.GROUND),at(0.,24.),-1)
		gate.tick(DT)
		await physics_frame
		check(gate.blocking and gate._solid.collision_layer == AsterArt.SOLID, gate.name + " frame restored")

func _inside(p: Vector3) -> bool:
	return p.z < 0. and p.y > game.core.global_position.y - .30


# The shell and the compact navigation capsule miss the lateral sweep
# of the hammer wrists. Sample the full six legs and both hammers.
func _sweep(handle: int, hulls: Array[PackedVector3Array], limits: Vector2) -> Vector2:
	for part in 8:
		var pose := pool.part_transform(handle,part+3)
		if not pose.origin.is_finite():
			return Vector2.INF
		for v in hulls[part%4]:
			var p := pose*v
			if p.z > 11.9 and p.z < 19.65:
				limits.x = maxf(limits.x,absf(p.x))
			elif p.z > .2 and p.z <= 11.9 and p.y < 8.4:
				limits.y = maxf(limits.y,absf(p.x))
	return limits
