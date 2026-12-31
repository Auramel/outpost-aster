extends SceneTree

# Instrumented headless battle. No snapshots in the Release FPS windows.
# Run with python3 tests/swarm_density.py. The independent geometry check
# reads actual poses, including the narrower cave profile of a Bastion.
class Probe extends "res://scripts/swarm_battle.gd":
	const STAGES := ["incoming","front","approach","cross","inside","return_to_transit","ramp","ledge","drop"]
	var limit := 1020
	var period := 30
	var scenario := ""
	var output: FileAccess
	var timeline := PackedInt64Array()
	var interval := PackedInt64Array()
	var last_begin := 0
	var observed := 0
	var paths: Array[PackedVector3Array] = []
	var confined := PackedInt32Array()
	var frontage: AsterStructure
	var waiting := {}
	var blocked := 0
	var surfaced := 0
	var released_at := 0

	# Clear the crowded emergence strip with test mine blasts. Use the
	# production hit path so the buried generation must survive damage,
	# surface in a free place and only then become a valid target.
	func _clear_strip() -> void:
		if step == 1200:
			var data := pool.contacts()
			for i in data[0].size():
				if data[5][i] and data[7][i].z <= AsterTerrain.FLANK_PASS_Z + 1.05:
					waiting[data[0][i]] = true
			blocked = waiting.size()
		for id in waiting.keys():
			var state := pool.recon(id)
			if state.is_empty():
				_fail("buried handle lost before emerging")
				return
			if not state.buried:
				waiting.erase(id)
				surfaced += 1
				released_at = step
		if not waiting.is_empty() and step % 120 == 0:
			for x in range(-24,25,8):
				var z := AsterTerrain.FLANK_PASS_Z + 1.
				var center := Vector3(x,AsterTerrain.surface_height(x,z) + 1.,z)
				splash(center,Vector3.UP,100000.,6.,10000.,game.support,true)


	# Stalled positions recorded on the approaches. Approach the
	# nearest surveyed pin there and keep the original downstream path.
	func _resume_route(x: float, z: float) -> bool:
		var point := Vector3(x, AsterTerrain.surface_height(x,z) + .025, z)
		var distance := INF
		var path := PackedVector3Array()
		for mouth in AsterRedCanyon.ground_size():
			var guide := assault._cave_route(mouth)
			for j in range(1,guide.size()-1):
				var gap := Vector2(guide[j].x-x,guide[j].z-z).length_squared()
				if gap < distance:
					distance = gap
					path = guide.slice(j)
		if path.is_empty():
			return false
		path.insert(0,point)
		paths.append(path)
		confined.append(0)
		return true

	func _populate() -> bool:
		# A stalled service robot can divert incoming fire and change the
		# last observation by several ticks. Match the field probe's seeds.
		var sequence := 0
		for gun in game.turrets + game.dreadnoughts:
			sequence += 1
			gun.fault.rng.seed = trial_key + 100 + sequence
		for bot in game.engineering.robots + game.ammo_fleet.drones:
			sequence += 1
			bot.sand._rng.seed = trial_key + 200 + sequence
		if scenario in ["west", "east", "gate", "caves", "ramp", "recover", "frontage", "outcrops", "switchback"]:
			count = 120 if scenario == "gate" else 360
			if scenario == "ramp":
				# Isolate the behaviour of one long shell and two escorts
				# at the gate. The large-wave tests keep the guns active.
				count = 3
				for gun: AsterTurret in game.turrets:
					gun.rounds = 0
			if scenario == "frontage":
				count = 48
				for wall: AsterStructure in game.walls:
					if wall.name == &"Outwork05":
						frontage = wall
				if not is_instance_valid(frontage):
					return false
				for gun: AsterTurret in game.turrets:
					gun.rounds = 0
			if scenario == "recover":
				count = 9
				for p in [Vector2(-55.4,472.3),Vector2(-48.2,491.4),Vector2(-47.8,488.6),
						Vector2(-74.3,228.3),Vector2(-75.6,228.3),Vector2(-75.2,229.8)]:
					if not _resume_route(p.x,p.y):
						return false
				for gun: AsterTurret in game.turrets:
					gun.rounds = 0
			if scenario == "switchback":
				# Replay the real column at tick 9240 of heavy-71, as
				# two rams turn across the western rock shoulder.
				for p in [Vector2(-50.66,120.26), Vector2(-48.29,118.37),
						Vector2(-49.28,120.40), Vector2(-50.51,121.89), Vector2(-48.82,121.68),
						Vector2(-47.98,119.67), Vector2(-52.11,122.92), Vector2(-46.99,120.32),
						Vector2(-47.09,122.18), Vector2(-48.54,116.13), Vector2(-45.95,119.34)]:
					if not _resume_route(p.x,p.y):
						return false
				count = paths.size()
				for gun: AsterTurret in game.turrets:
					gun.rounds = 0
			if scenario == "outcrops":
				# Replay the occupied eastern shelf, the lower Wadi rock
				# screens and the western switchback from field surveys.
				for p in [Vector2(74.58,161.56),Vector2(74.2,162.5),Vector2(77.1,163.9),
						Vector2(74.7,163.5),Vector2(76.2,164.3),Vector2(77.2,164.2),Vector2(77.6,164.5),
						Vector2(-6.81,78.16),Vector2(18.34,81.2),Vector2(18.2,82.1),
						Vector2(-53.1,473.8),Vector2(-48.2,115.2),Vector2(-50.2,118.1),Vector2(-36.7,78.5)]:
					if not _resume_route(p.x,p.y):
						return false
				count = paths.size() + 2
				for gun: AsterTurret in game.turrets:
					gun.rounds = 0
			if scenario == "caves":
				# One column per real entrance, from the throat to the
				# adjacent slope. Retain all subsequent surveyed bends.
				for mouth in AsterRedCanyon.ground_size():
					var guide := assault._cave_route(mouth)
					var throat := assault._cave_throat_points(guide)
					var cursor := 1
					var p := guide[0]
					for j in 25:
						var path := guide.slice(cursor)
						path.insert(0,p)
						paths.append(path)
						confined.append(maxi(0, throat + 1 - cursor))
						var distance := 3.2
						while p.distance_to(guide[cursor]) <= distance:
							distance -= p.distance_to(guide[cursor])
							p = guide[cursor]
							cursor += 1
							if cursor >= guide.size():
								return false
						p = p.move_toward(guide[cursor], distance)
				count = paths.size()
			ground.kinds.resize(count)
			if scenario in ["recover", "frontage", "outcrops", "switchback"]:
				ground.kinds.fill(AsterBug.Kind.GROUND)
			if scenario == "switchback":
				for i in [0,1]:
					ground.kinds[i] = AsterBug.Kind.RAM
				ground.kinds[6] = AsterBug.Kind.SHOOTER
			if scenario == "outcrops":
				for i in [0,1,5,6,9]:
					ground.kinds[i] = AsterBug.Kind.SHOOTER
			if scenario == "recover":
				ground.kinds[3] = AsterBug.Kind.RAM
				ground.kinds[4] = AsterBug.Kind.RAM
			if scenario == "ramp":
				ground.kinds = PackedInt32Array([AsterBug.Kind.GROUND, AsterBug.Kind.RAM, AsterBug.Kind.GROUND])
			ground.capacities.fill(0)
			for k in ground.kinds:
				ground.capacities[k] += 1
		if not super._populate():
			return false
		if scenario == "caves":
			var guides: Array[PackedVector3Array] = []
			for mouth in AsterRedCanyon.ground_size():
				guides.append(assault._cave_route(mouth))
			pool.route_valley(guides, AsterRedCanyon.CAVE_THROAT_DEPTH)
		for i in paths.size():
			if not pool.role_entry(pool.handle(i), paths[i].slice(1), confined[i]):
				return false
		return true

	func install_native(starts: PackedVector3Array, rates: PackedFloat32Array) -> bool:
		# Dispatch from both sides of the actual Wadi and through the
		# central defile. Keep the assigned formation, gaits and hitboxes.
		if scenario in ["west", "east", "gate", "ramp"]:
			var sign_x := -1. if scenario == "west" else 1.
			for i in starts.size():
				var p := starts[i]
				if scenario == "ramp":
					p.x = (i - 1) * 1.23
					p.z = 19.85 if i == 1 else 21.60
				elif scenario == "gate":
					p.x = (i % 10 - 4.5) * 1.65
					p.z = 33. + (i / 10) * 1.70
				else:
					p.x += sign_x * 13.
					p.z += 34.
				p.y = AsterTerrain.surface_height(p.x, p.z) + .025
				starts[i] = p
				goals[i].x = clampf(p.x * .60, -AsterTerrain.FLANK_PASS_X, AsterTerrain.FLANK_PASS_X)
		if scenario == "outcrops":
			# Two early passengers at a screen in front of the gate.
			# Their lateral gate correction is shorter than one metre.
			for i in [14,15]:
				var p := Vector3(-1.19,0,82.54) if i == 14 else Vector3(-1.31,0,81.18)
				p.y = AsterTerrain.surface_height(p.x,p.z) + .025
				starts[i] = p
				goals[i] = p
		if scenario == "frontage":
			# The eastern outwork had a queue behind its centre in the
			# full battle. Start six ranks and open that exact section.
			for i in starts.size():
				var p := frontage.global_position
				p.x += (i % 8 - 3.5) * 1.22
				p.z += 3.4 + (i / 8) * 1.26
				p.y = AsterTerrain.surface_height(p.x,p.z) + .025
				starts[i] = p
				goals[i].x = p.x
		if scenario == "recover":
			# Early releases on the bank resume FRONT without a cave path.
			for i in [6,7]:
				var p := Vector3(-14.9,0,98.3) if i == 6 else Vector3(-14.4,0,99.)
				p.y = AsterTerrain.surface_height(p.x,p.z) + .025
				starts[i] = p
				goals[i] = p
			# Sloping rock notch recorded on the opposite approach.
			starts[8] = Vector3(15.6225,AsterTerrain.surface_height(15.6225,85.05)+.025,85.05)
			goals[8] = Vector3(19.25,0,AsterTerrain.FLANK_PASS_Z)
		for i in paths.size():
			starts[i] = paths[i][0]
			goals[i] = paths[i][1]
		return super.install_native(starts, rates)

	func _begin_step() -> void:
		super._begin_step()
		if not active:
			return
		if (scenario == "recover" and step == 1) or (scenario == "outcrops" and step == 2):
			var points := pool.positions()
			var passengers := [6,7] if scenario == "recover" else [14,15]
			for i in passengers:
				if not pool.route_resume(pool.handle(i),points[i],-1):
					_fail("early landing resume")
					return
		if scenario == "unblock" and step >= 1200:
			_clear_strip()
		if scenario == "frontage" and step == 420 and frontage.hp > 0.:
			frontage.damage(1e6, INF)
		if scenario == "gate" and step == 240:
			game.outer_gate.damage(1e6, INF)
			game.gate.damage(1e6, INF)
		if scenario == "ramp":
			if step == 90:
				game.outer_gate.damage(1e6, INF)
			if step == 150:
				game.gate.damage(1e6, INF)
		if last_begin and step > WARM:
			interval.append(full_clock - last_begin)
		last_begin = full_clock

	func _drawn() -> void:
		# The base headless stopwatch always stops at 960 steps. This
		# instrumented run may continue longer, until the match ends.
		pass

	func finish_step() -> void:
		if not active:
			return
		if step >= WARM:
			timeline.append(Time.get_ticks_usec() - full_clock)
		super.finish_step()
		if not active:
			return
		if not mixed and step == WARM:
			pool.role_profile(true)
		if step == 1 or step % period == 0 or step == limit or game.lost or (scenario == "orbital" and step in [120,247]) or (scenario == "frontage" and step <= 420 and step % 6 == 0):
			_snapshot()
			last_begin = 0
		if step >= limit or game.lost:
			output.close()
			timeline.sort()
			interval.sort()
			print("DENSITY RESULT ", JSON.stringify({"scenario":scenario, "step":step,
				"lost":game.lost, "roster":ground.capacities if mixed else [count], "samples":observed, "seed":trial_key,
				"outwork":frontage.get_instance_id() if frontage else 0,
				"native_us":pool.role_costs(), "physics_us":_summary(timeline), "interval_us":_summary(interval),
				"breach":breach_step, "kills":game.kills, "reserves":reserves,
				"queued":blocked, "surfaced":surfaced, "last_exit":released_at,
				"pool":pending, "hits":native_hits, "events":ground.events}))
			active = false
			_shutdown.call_deferred()

	func _summary(values: PackedInt64Array) -> Array:
		if values.is_empty():
			return []
		var total := 0
		for t in values:
			total += t
		return [float(total) / values.size(), values[ceili(.95 * values.size()) - 1], values[ceili(.99 * values.size()) - 1]]

	func _snapshot() -> void:
		var data := pool.contacts()
		var poses := pool.instances()
		var ids: PackedInt64Array = data[0]
		if poses.size() % 16:
			_fail("pose alignment")
			return
		var live := {}
		if not mixed:
			if game.player.alive:
				live[game.player.get_instance_id()] = 0
			if game.core.hp > 0.:
				live[game.core.get_instance_id()] = 1
			for wall: AsterStructure in game.walls:
				if wall.hp > 0.:
					live[wall.get_instance_id()] = 2
			for gun: AsterTurret in game.turrets:
				if gun.hp > 0. and not gun.rebuilding:
					live[gun.get_instance_id()] = 3
			for robot: Node3D in game.engineering.robots + game.ammo_fleet.drones:
				if robot.hp > 0.:
					live[robot.get_instance_id()] = 5
		for j in ground.roles._ids.size():
			var flags := ground.roles._snapshot[j * 5 + 3]
			if flags.y:
				live[ground.roles._ids[j]] = int(flags.x)
		var rows := []
		var buried := []
		var flying := 0
		var carried := 0
		var at := 0
		for i in ids.size():
			# Unsorted pool.instances retains death poses until the fall
			# finishes. Their last component is 1 (zero remaining hp).
			while at < poses.size() and poses[at + 15] == 1.:
				at += 16
			if at >= poses.size():
				_fail("incomplete pose stream")
				return
			var axis := Vector3(poses[at + 2], 0, poses[at + 10]).normalized()
			at += 16
			var p: Vector3 = data[7][i]
			var id := ids[i]
			if data[5][i]:
				buried.append([id,p.x,p.z])
				continue
			if data[6][i]:
				flying += 1
				continue
			var nav := pool.recon(id)
			if nav.off_ground or nav.stage == 8:
				carried += 1
				continue
			var info := pool.role_info(id)
			if not mixed:
				var timing := pool.route_info(pool.resolve(id))
				info = {"capsule":AsterRedCanyon.SandStep.STANDARD, "target":nav.target,
					"state":STAGES[nav.stage], "windup":timing.y, "strike_left":timing.z, "entry_index":0}
			var c: Vector4 = info.capsule
			var target: int = info.target
			var kind: int = data[3][i]
			if not p.is_finite() or not c.is_finite() or c.x <= 0. or (c.w and axis.is_zero_approx()):
				_fail("invalid ground capsule")
				return
			var goal: Vector3 = nav.path[0] if not nav.path.is_empty() else p
			var priority := 0
			if kind == AsterBug.Kind.RAM and info.state == "ram_approach":
				for gate: AsterStructure in [game.outer_gate,game.gate]:
					if live.has(gate.get_instance_id()) and p.z >= gate.global_position.z - .12:
						priority = gate.get_instance_id()
						break
			rows.append([id,kind,p.x,p.y,p.z,c.x,c.y,c.z,c.w,axis.x,axis.z,
				info.state,nav.stage,nav.wall,target,live.get(target,-1),
				info.windup > 0. or info.strike_left > 0.,goal.x,goal.z,info.entry_index,priority])
		output.store_line(JSON.stringify([step,game.outer_gate.hp,game.gate.hp,game.core.hp,rows,
			buried,flying,carried,ids.size()], "", false, true))
		observed += 1

func _initialize() -> void:
	var probe := Probe.new()
	probe.args = OS.get_cmdline_user_args()
	probe.bench = true
	probe.full_native = true
	probe.native = true
	probe.scenario = OS.get_environment("ASTER_DENSITY_CASE")
	probe.limit = int(OS.get_environment("ASTER_DENSITY_STEPS"))
	probe.period = int(OS.get_environment("ASTER_DENSITY_PERIOD"))
	probe.output = FileAccess.open(OS.get_environment("ASTER_DENSITY_FILE"), FileAccess.WRITE)
	if not probe.output or probe.period <= 0 or probe.limit <= 60:
		probe.free()
		printerr("Run python3 tests/swarm_density.py")
		quit(1)
		return
	root.add_child.call_deferred(probe)
