extends SceneTree

# Use the actual 1000-fighter trial. No prescribed losses or victim IDs.
# --headless --fixed-fps 60 --script tests/swarm_casualties.gd -- --automated
# Add --hq14-battle for the individual-physics control.
class Probe extends "res://scripts/swarm_battle.gd":
	var initial := {}
	var halfway := {}
	var expected := {}
	var impact_step := -1
	var caught := 0
	var mines := 0
	var guns := 0
	var artillery := 0
	var area := 0
	var income := 0
	var failures := 0

	func _check(ok: bool, label: String) -> void:
		if not ok:
			printerr("FAIL ", label)
			failures += 1

	func _setup() -> void:
		bench = true
		full_native = not "--hq14-battle" in args
		native = full_native
		if count != 1000:
			_fail("casualties requires the 1000-fighter strike")
			return
		await super._setup()
		if active:
			assault.bug_defeated.connect(_paid)

	func _paid(pos: Vector3, _kind: int, source: Node3D) -> void:
		income += game.last_kill_income
		if source == game.orbital:
			caught += 1
			_check(step == impact_step and expected.has(pos), "unexpected orbital death at %s" % pos)
			if expected.has(pos):
				expected[pos] -= 1
				if expected[pos] == 0:
					expected.erase(pos)
		elif source == game.support:
			mines += 1
		elif source is AsterDreadnought and source in game.dreadnoughts:
			artillery += 1
		elif source is AsterTurret and source in game.turrets:
			guns += 1
		else:
			_check(false, "unknown kill source %s" % source)

	func _award(id: int, source: Node3D, splash_hit: bool, at: Vector3) -> void:
		if source is AsterTurret and splash_hit:
			area += 1
		super._award(id, source, splash_hit, at)

	func _death(bug: AsterBug, id: int) -> void:
		if bug != null and bug.killed_by is AsterTurret and bug.lethal_area:
			area += 1
		super._death(bug, id)

	func _positions() -> Dictionary:
		var result := {}
		if full_native:
			var points := pool.positions()
			for i in points.size():
				var id := pool.handle(i)
				if id:
					result[id] = points[i]
		else:
			for bug in assault.enemies:
				result[bug.get_instance_id()] = bug.global_position
		return result

	func _check_rocks() -> void:
		var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
		var query := PhysicsShapeQueryParameters3D.new()
		var shape := CapsuleShape3D.new()
		var size := AsterRedCanyon.SandStep.STANDARD
		shape.height = size.y
		shape.radius = size.x
		query.shape = shape
		query.collision_mask = sand._clearance.collision_mask
		query.exclude = sand._clearance.exclude
		var overlapping := 0
		for point in pool.positions():
			if not point.is_finite():
				continue
			query.transform = Transform3D(Basis.IDENTITY, point + Vector3.UP * size.z)
			for hit in space.direct_space_state.intersect_shape(query, 1):
				if hit.collider.has_meta(&"assault_rock"):
					overlapping += 1
		_check(overlapping == 0, "%d capsules inside rocks after initial recovery" % overlapping)

	func _begin_step() -> void:
		super._begin_step()
		if not active:
			return
		if step == 0:
			initial = _positions()
		if step == 1 and full_native:
			_check_rocks()
		if step == 120:
			halfway = _positions()
		var strike: AsterOrbitalStrike = game.orbital
		if not strike.point.is_finite() or strike._next_impact > 0 or strike._elapsed + 1./60. < strike.FLIGHT_TIME:
			return
		impact_step = step
		var points := _positions()
		var still := 0
		var stalled := 0
		var radius_sq: float = game.balance.orbital_radius ** 2
		for id in points:
			var point: Vector3 = points[id]
			if point.z > 55.:
				still += int(initial.get(id) == point)
				stalled += int(halfway.get(id) == point)
			if strike.point.distance_squared_to(Vector2(point.x, point.z)) <= radius_sq:
				expected[point] = expected.get(point, 0) + 1
		print("APPROACH step=", step, " live=", points.size(), " unmoved=", still, " stationary_since_120=", stalled)
		_check(initial.size() == count and not halfway.is_empty(), "march snapshots")
		_check(still == 0, "fighters pinned at their starting point in the open approach")
		# HQ-14 is an unchanged control. Seven actors in the original
		# capture stop beside a rock after leaving their initial position.
		if full_native:
			_check(stalled == 0, "fighters stalled for two seconds in the open approach")

	func finish_step() -> void:
		if not active:
			return
		if step + 1 == WARM + WINDOW:
			var balance: AsterBalance = game.balance
			var reward := balance.kill_reward(AsterBug.Kind.GROUND)
			var scale := balance.kill_income_scale
			var kills := sources.size()
			var earned := floori(float((reward.x + reward.y) * kills * scale.x) / scale.y)
			if balance.kill_bonus_interval > 0:
				earned += floori(float(kills) / balance.kill_bonus_interval) * balance.kill_bonus_combat_points
			print("CASUALTIES native=", full_native, " orbital=", caught, " mines=", mines,
				" artillery=", artillery, " direct=", guns - area, " area=", area, " awards=", game.kills, " income=", income)
			_check(impact_step > 0 and expected.is_empty() and caught > 0, "orbital coverage")
			_check(mines > 0 and guns > 0, "perimeter and turret fire")
			_check(kills == caught + mines + guns + artillery and kills == game.kills and earned == income, "one reward per casualty")
		super.finish_step()

	func _shutdown() -> void:
		await super._shutdown()
		if failures:
			get_tree().quit(1)

func _initialize() -> void:
	root.add_child.call_deferred(Probe.new())
