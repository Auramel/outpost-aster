extends SceneTree
# --fixed-fps 60 --script tests/garrison_haul.gd -- --automated --garrison
# --native-swarm --settings-file FILE
# Drive the real native orders, arrival tolerances and view in the loaded depot.

const Director := preload("res://scripts/garrison_director.gd")
const View := preload("res://scripts/garrison_view.gd")
const Close := preload("res://tests/match_teardown.gd")
var failures := {}
var samples := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		if not failures.has(label):
			printerr("HAUL ",label," at tick ",samples)
		failures[label] = failures.get(label,0)+1


func _supported(ledge: MeshInstance3D, box: MeshInstance3D) -> bool:
	# The physics shape finishes below the bevel. Verify the four corners
	# against the actual horizontal face, including the front edge.
	var triangles := ledge.mesh.get_faces()
	for side in [-1,1]:
		for end in [-1,1]:
			var corner := box.get_aabb().get_center()+box.get_aabb().size*Vector3(side,-1,end)*.5
			var foot := ledge.to_local(box.to_global(corner))
			var found := false
			for i in range(0,triangles.size(),3):
				if absf(triangles[i].y-foot.y) > .001:
					continue
				var hit = Geometry3D.segment_intersects_triangle(foot+Vector3.UP*.001,foot-Vector3.UP*.001,
						triangles[i],triangles[i+1],triangles[i+2])
				if hit != null:
					found = true
					break
			if not found:
				return false
	return true


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--settings-file" not in args or "--automated" not in args or "--garrison" not in args \
			or "--native-swarm" not in args or Engine.physics_ticks_per_second != 60:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	var headless := DisplayServer.get_name() == "headless"
	seed(727)
	var game := load("res://scenes/outpost.tscn").instantiate() as Node3D
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	game.hud.hide()
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.make_current()
	camera.fov = 4. if headless else 65.
	camera.global_position = Vector3(1.33,8.66,-7.2)
	camera.look_at(Vector3(2.84,7.99,-9.41))
	var staff: Director = game.garrison
	var worker: Dictionary = staff.roster[8]
	if headless:
		worker.view = View.new()
		worker.view.setup(game,worker.body,8)
	var view: View = worker.view
	var store: AsterSupply = game.warehouse
	var ledge := game.get_node("RedCanyonFortress/R5/R5Depot_Carriers") as MeshInstance3D
	var world := game.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var shape := BoxShape3D.new()
	shape.size = View.CRATE
	query.shape = shape
	query.collision_mask = AsterArt.SOLID
	var previous := Vector3.INF
	await physics_frame
	await physics_frame
	for rank in range(AsterTuning.MAX_LEVEL+1):
		if rank:
			for path in store.path_count():
				if rank <= store.level_cap(path):
					_check(store.apply_upgrade(path),"upgrade")
			await physics_frame
			await physics_frame
		var placements := []
		var directions := 0
		for i in 860:
			staff.tick(1./60.)
			samples += 1
			var box := view.crate
			var center := box.to_global(box.get_aabb().get_center())
			query.transform = Transform3D(box.global_basis.orthonormalized(),center)
			_check(world.intersect_shape(query,1).is_empty(),"cargo intersects depot")
			_check(not previous.is_finite() or previous.distance_to(center)<.09,"cargo jumps")
			previous = center
			_check(worker.body.is_on_floor() and absf(worker.pos.y-7.111)<.003,"unsupported body")
			_check(worker.job==Director.Job.HAUL and box.visible,"interrupted cycle")
			var rig := view.rig.skeleton
			for side in ["L","R"]:
				var shin := rig.to_global(rig.get_bone_global_pose(view.rig._bones["Shin"+side]).origin)
				var toe := rig.to_global(rig.get_bone_global_pose(view.rig._bones["Toe"+side]).origin)
				_check(shin.x+.087<3.207 and toe.x+.08<3.207,"boot or knee at ledge")
				_check(toe.y>7.111,"toe below floor")
				var hand := rig.to_global(rig.get_bone_global_pose(view.rig._bones["Hand"+side]).origin)
				var palm := (query.transform.affine_inverse()*hand).abs()-View.CRATE*.5
				_check(maxf(palm.x,maxf(palm.y,palm.z))>.012,"wrist inside cargo")
			if not worker.at:
				_check(view._held,"empty carry")
				directions |= 1 if worker.goal == 8 else 2
			elif not view._held:
				_check(center.distance_to(staff.looks[worker.goal]+Vector3.UP*View.CRATE.y*.5)<.001,"wrong shelf")
				if placements.is_empty() or placements.back()!=worker.goal:
					_check(_supported(ledge,box),"unsupported corner")
					placements.append(worker.goal)
					if placements.size()==3:
						break
		_check(placements==[8,119,8] and directions==3,"incomplete cycle rank %d" % rank)
		print("HAUL rank=",rank," shelves=",placements," ticks=",samples)
	_check(await Close.finish(self,game)==0,"teardown")
	print("GARRISON HAUL samples=",samples," failures=",failures)
	quit(int(not failures.is_empty()))
