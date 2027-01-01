extends SceneTree

# Snapshot of animation and organ collision transforms for comparison between
# builds. Does not advance the director or depend on allocated instance IDs.
const GAME := preload("res://scenes/outpost.tscn")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game := GAME.instantiate()
	root.add_child(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var actors: Array[AsterBug] = []
	for kind in AsterBug.Kind.values():
		var bug: AsterBug = game.assault.spawn_enemy(Vector3(kind-4,2,43),kind)
		bug._phase = float(kind*3)
		bug._stride_phase = .43
		bug._stride_weight = .63
		if bug is AsterFlyingBug:
			bug._turn_side = 1.0
		actors.append(bug)
	var poses := []
	for bug in actors:
		var solids := bug.find_children("*","MeshInstance3D",true,false)
		var organs := bug.find_children("*","Area3D",true,false)
		var pose := []
		for tick in 120:
			bug.velocity = Vector3(sin(tick*.1),0,1.5)
			bug._strike_left = .19 if tick % 23 < 10 else .0
			bug._flash = .09 if tick % 29 == 0 else .0
			bug._update_pose(1./60)
			var values := []
			for part: Node3D in solids:
				values.append(part.global_transform)
			for area: Area3D in organs:
				values.append(area.global_transform)
			pose.append(hash(values))
		poses.append(hash(pose))
		var group: Array = bug._organs
		for organ in group:
			for part: MeshInstance3D in organ.visuals:
				var key: StringName = part.get_meta(AsterFaunaModels.ORGAN_SOURCE,&"")
				if key != &"" and AsterModels.bounds(key) != AsterModels._get_mesh(key).get_aabb():
					printerr("FAIL legacy organ ",key)
					quit(1)
					return
	game.assault._rebuild_grid()
	var steer := []
	for bug in actors:
		steer.append(game.assault.spacing_velocity(bug,Vector3.FORWARD))
		bug.position.x += .4
		steer.append(game.assault.spacing_velocity(bug,Vector3.FORWARD))
	print("POSE ",poses," STEERING ",hash(steer))
	for radius in [1.01,2.1,3.8,14.6]:
		var groups: Dictionary = game.assault.ground_clusters(actors,radius*radius)
		for a in actors:
			if a.is_airborne():
				continue
			var count := 0
			for b in actors:
				if not b.is_airborne() and a.global_position.distance_squared_to(b.global_position) < radius*radius:
					count += 1
			if groups.get(a,0) != count:
				printerr("FAIL group ",a.kind," ",radius)
				quit(1)
				return
	if "--expired" in OS.get_cmdline_user_args():
		var shooter: AsterSpecialBug = actors[AsterBug.Kind.SHOOTER]
		var target := AsterEngineer.new()
		shooter._target = target
		shooter.state = &"shooter_aim"
		shooter._march_state = &"front"
		target.free()
		shooter._move_shooter(1./60)
		if shooter.state != &"front":
			printerr("FAIL expired target")
			quit(1)
			return
	print("ASTER POSE CHECKS OK")
	game.free()
	quit()
