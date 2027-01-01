extends "res://tests/bridge_shift.gd"
# --fixed-fps 60 --script tests/depot_upgrades.gd -- --automated --garrison
# --native-swarm --settings-file PATH [--capture-dir PATH --size 1920x1080]
func _run() -> void:
	if not await _setup():
		return
	player.input_enabled = false
	camera.fov = 49.
	_picture("gallery",Vector3(-15.55,15.95,12.41),Vector3(-15.55,13.43,5.61))
	_picture("gate",Vector3(0,12.23,20.56),Vector3(0,10.64,12.42))
	_picture("upper",Vector3(-13.74,16.9,1.63),Vector3(-15.55,13.49,5.61))
	_picture("forward",Vector3(0,11.43,9.82),Vector3(0,10.73,15.62))
	camera.fov = 56.
	var store: AsterSupply = game.warehouse
	for stage in ["base","full"]:
		if stage=="full":
			for rank in range(1,AsterTuning.MAX_LEVEL+1):
				for path in store.path_count():
					if rank<=store.level_cap(path):
						_check(store.apply_upgrade(path),"rank")
				await physics_frame
				await physics_frame
				_check_depot(rank)
		else:
			_check_depot(0)
		_picture(stage+"Front", Vector3(3.83,10.38,.05),Vector3(1.56,8.71,-6.7))
		_picture(stage+"Roof", Vector3(-4.83,20.,-3.1),Vector3(1.56,15.5,-9.41))
		_picture(stage+"Wide", Vector3(-4.25,12.56,1.56),Vector3(1.56,10.9,-8.8))
		_picture(stage+"Room", Vector3(1.53,8.84,-6.93),Vector3(1.54,8.47,-12.63))
		_picture(stage+"Aisle", Vector3(1.16,8.71,-8.17),Vector3(3.38,8.32,-10.28))
	failures += await Close.finish(self,game)
	print("DEPOT checks=",checks," failures=",failures)
	quit(int(failures>0))


func _check_depot(rank: int) -> void:
	var depot: AsterRedCanyonDepot = game.depot
	var fill: float = game.warehouse.fill_fraction()
	_check(depot._meter.visible_instance_count==roundi(fill*depot.SEGMENTS)
		and depot._reading.text=="ЗАПАС  %d%%" % roundi(fill*100.),"physical inventory %d" % rank)
	_check(depot._links.visible_instance_count==rank*2,"capacity modules %d" % rank)
	for i in range(1,AsterTuning.MAX_LEVEL+1):
		_check(depot._visuals["R5Depot_C%d_Header" % i].visible==(i<=rank)
			and depot._collisions["R5Depot_Physics_Rank%d" % i].disabled==(i>rank),"depot bay %d at %d" % [i,rank])
	var query := PhysicsShapeQueryParameters3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.,1.30,1.)
	query.shape = shape
	query.collision_mask = AsterArt.SOLID
	var deck: Node3D = game.cargo_drops._deck
	for x: float in [-2.4,2.4]:
		for z: float in [-1.37,1.37]:
			query.transform = Transform3D(Basis.IDENTITY,deck.to_global(Vector3(x,.69,z)))
			_check(deck.get_world_3d().direct_space_state.intersect_shape(query,1).is_empty(),
				"clear freight bay %.2f/%.2f at %d" % [x,z,rank])
