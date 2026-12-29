extends "res://tests/canyon_sand_step.gd"

# Run both physics callbacks with identical movement inputs and no targeting.
class Pilot extends AsterFlyingBug:
	func _move(_delta: float) -> void:
		pass

class Carrier extends AsterSpecialFlyer:
	func _move(_delta: float) -> void:
		_hold_passenger()

func _run() -> void:
	seed(723)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	assault = game.assault
	game.set_physics_process(false)
	game.environment_audio.set_process(false)
	assault.set_physics_process(false)
	game.player.alive = false
	await physics_frame
	for family: AsterBug.Kind in [Kind.FLYER, Kind.KAMIKAZE, Kind.TRANSPORTER]:
		_twins(family)
	current_scene = null
	game.queue_free()
	for i in 6:
		await process_frame
	print("ASTER FLIGHT JOINTS failures=", failures)
	quit(int(failures != 0))

func _pilot(family: AsterBug.Kind) -> AsterFlyingBug:
	var pilot: AsterFlyingBug = Pilot.new() if family == Kind.FLYER else Carrier.new()
	game.add_child(pilot)
	pilot.setup(game, family, Vector2.ZERO)
	pilot._phase = 2.
	pilot.set_physics_process(false)
	return pilot

func _same(a: AsterFlyingBug, b: AsterFlyingBug, tick: int) -> void:
	_check(not b._pending_flight, "unflushed read %d" % tick)
	for i in a._parts.size():
		var lhs := a._parts[i].visual
		var rhs := b._parts[i].visual
		_check(lhs.global_transform == rhs.global_transform and lhs.visible == rhs.visible,
			"kind %s tick %d part %d" % [a.kind, tick, i])

func _twins(family: AsterBug.Kind) -> void:
	var a := _pilot(family)
	var b := _pilot(family)
	var contacts := 0
	var pending := 0
	var held := 0
	b.set_physics_process(true)
	for tick in 160:
		var old_wing := b._wings[0].transform
		for pilot: AsterFlyingBug in [a, b]:
			pilot.global_position = Vector3(tick * .02, 13., 115. - tick * .07)
			pilot.rotation.y = .8 * sin(.09 * tick)
			pilot.velocity = Vector3(3., 4. * sin(.12 * tick), -5.)
			pilot._strike_left = .1 if tick % 19 < 5 else 0.
			pilot._launch_wait = .2 if tick < 8 else 0.
			pilot._flight_left = .1
			pilot.state = &"cruise"
			if tick < 8:
				pilot.state = &"launch"
			elif tick < 52:
				pilot.state = &"dive"
			elif family == Kind.FLYER and tick < 85:
				pilot.state = &"needle_aim"
			if family == Kind.TRANSPORTER:
				var carrier := pilot as AsterSpecialFlyer
				if tick == 16:
					var passenger := _spawn(8., 65., Kind.GROUND)
					passenger._phase = 2.
					carrier.carry_from_nest(passenger)
				if tick == 96:
					carrier._release(.3)
			pilot._physics_process(DT)
		pending += int(b._pending_flight)
		_check(not a._pending_flight and b._wings[0].transform == old_wing, "defer %d" % tick)
		_check(a._direct_area.global_transform == b._direct_area.global_transform, "proxy %d" % tick)
		_check(a._tail.global_transform == b._tail.global_transform, "tail %d" % tick)
		if family == Kind.FLYER:
			var tip := Vector3(0, .038, -.889)
			_check(a._needle.to_global(tip) == b._needle.to_global(tip), "release origin %d" % tick)
			if tick == 65:
				for pilot: AsterFlyingBug in [a, b]:
					pilot._flight_left = 0.
					var target := pilot.hit_point() - pilot.global_basis.z * 12.
					_check(pilot._needle_attack(game.player, target, DT), "attack")
					var shot := game.get_child(-1) as AsterBugProjectile
					_check(shot != null and shot._source == pilot.get_rid() and shot.global_position == pilot._needle.to_global(tip), "actual quill origin")
				_check(b._pending_flight, "quill does not depend on wing flush")
		elif family == Kind.TRANSPORTER:
			var ca := a as AsterSpecialFlyer
			var cb := b as AsterSpecialFlyer
			for i in ca._grips.size():
				_check(ca._talons[i].global_transform == cb._talons[i].global_transform, "grip %d" % tick)
			if tick >= 16 and tick < 96:
				held += 1
				_check(ca.has_passenger() and cb.has_passenger(), "holding")
				_check(ca._passenger._look.global_transform == cb._passenger._look.global_transform, "seat %d" % tick)
		if tick == 159:
			for pilot: AsterFlyingBug in [a, b]:
				pilot.damage(pilot.hp + 10., Vector3.INF, Vector3.UP, INF)
			_check(a.hp == 0. and b.hp == 0., "death")
			_same(a, b, tick)
		elif tick == 35:
			for pilot: AsterFlyingBug in [a, b]:
				pilot.damage(1., Vector3.INF, Vector3.UP, INF, 0)
			_same(a, b, tick)
		elif tick == 54:
			# Direct manual calls must supersede any pending pose, even here
			# inside a physics frame on an enabled body.
			a._update_pose(DT)
			b._update_pose(DT)
			_same(a, b, tick)
		elif tick % 16 == 7:
			b._process(DT)
			_same(a, b, tick)
		elif tick % 8 == 0:
			var center := a._shell.to_global(a._shell.get_aabb().get_center())
			var ray := Vector3.RIGHT * 4.
			var first := a.direct_contact(center - ray, center + ray)
			var second := b.direct_contact(center - ray, center + ray)
			contacts += int(not first.is_empty())
			_check(first.get("position") == second.get("position") and first.get("organ") == second.get("organ"), "impact %d" % tick)
			_same(a, b, tick)
	_check(pending == 160 and contacts > 0, "flight path exercised")
	_check(held == (80 if family == Kind.TRANSPORTER else 0), "seat path exercised")
	print("FLIGHT kind=", family, " pending=", pending, " contacts=", contacts, " held=", held)
	a.set_physics_process(false)
	b.set_physics_process(false)
