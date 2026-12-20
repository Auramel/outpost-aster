extends SceneTree

const STEP := 1.0 / 60.0
const SUPPORT := AsterArt.OPERATOR_BARRIER
var game: Node3D
var player: AsterPlayer
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-support-%d.cfg" % OS.get_process_id())
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player = game.player
	await _frames(3)
	await _cables()
	await _defenses()
	await _drone_ride()
	await _machines()
	print("JUMP SURFACES checks=", checks, " failures=", failures)
	current_scene = null
	game.queue_free()
	for frame in 8:
		OS.delay_msec(12)
		await process_frame
	quit(int(failures != 0))


func _ray(at: Vector3, height: float, mask := SUPPORT) -> Dictionary:
	return AsterArt.ray(game.get_world_3d(), at + Vector3.UP * height, at, mask)


func _on(owner: Node3D, at: Vector3, height: float) -> bool:
	var hit := _ray(at, height)
	return not hit.is_empty() and owner.is_ancestor_of(hit.collider)


func _standing_on(owner: Node3D) -> bool:
	# At an edge the capsule often rests on a corner beside the central
	# downward ray. Verify contact with the actual player shape instead.
	var contact := KinematicCollision3D.new()
	if not player.is_on_floor() or not player.test_move(player.global_transform, Vector3.DOWN * .05, contact):
		return false
	return owner.is_ancestor_of(contact.get_collider()) and contact.get_normal().y >= cos(player.floor_max_angle) - .001


func _land(feet: Vector3) -> void:
	player.velocity = Vector3.ZERO
	player.global_position = feet + Vector3.UP * .20
	await _frames(24)


func _jump_to(at: Vector3) -> void:
	var direction := AsterArt.horizontal(at - player.global_position)
	player.rotation.y = atan2(-direction.x, -direction.z)
	var steps := roundi(direction.length() / (game.balance.player_speed * STEP))
	Input.action_press(&"forward")
	Input.action_press(&"jump")
	await physics_frame
	Input.action_release(&"jump")
	await _frames(steps - 1)
	Input.action_release(&"forward")
	await _frames(42)


func _cables() -> void:
	var lines := game.get_node("RedCanyonFortress/FreightStructures") as Node3D
	for z in [9.136, 9.844]:
		var at := Vector3(-12.95, 11.2, z)
		_expect(_on(lines, at, .76), "overhead cable at " + str(at))
		var hit := _ray(at, .76)
		if not hit.is_empty():
			await _land(hit.position)
			_expect(player.is_on_floor() and absf(player.global_position.y - hit.position.y) < .05
				and AsterPlayerMovementAudio.support_surface(player) == &"metal",
				"operator lands on individual cable " + str(player.global_position))
	_expect(_ray(Vector3(-12.95, 11.2, 9.49), .76).is_empty(), "open gap between the two cables")


func _defenses() -> void:
	for id in ["THRESHER_01", "STINGER_01", "DRAGONFLY_03", "BULBA_01", "DREADNOUGHT_01"]:
		var site := game.get_node(id) as AsterTurretSite
		var point := site.global_position
		if site.can_order():
			_expect(not _on(site, point, 3.0), id + " empty socket has no frame")
			site.begin()
			site.repair(game.balance.construction_work[site.type] * .5)
			await _frames(2)
			_expect(_on(site, point, 3.0), id + " frame supports the operator")
			site.repair(game.balance.construction_work[site.type])
		await _frames(3)
		var gun: Node3D = site.turret if site.turret != null else site.dreadnought
		_expect(_on(gun, point, 3.0), id + " completed turret surface")
		var top := _ray(point, 3.0)
		if not top.is_empty():
			await _land(top.position)
			_expect(_standing_on(gun) and player.global_position.y >= top.position.y - .04,
				id + " can stand on top at " + str(player.global_position))
		if id == "THRESHER_01":
			await _land(Vector3(-14.50, 3.24, 20.60))
			_expect(player.is_on_floor() and player.global_position.y > 2.90, "takeoff from low parapet")
			await _jump_to(point + Vector3.RIGHT * .37)
			_expect(_standing_on(gun) and player.global_position.y > point.y + .97,
				"normal jump from parapet onto T-1 " + str(player.global_position))
			await _land(AsterTerrain.DRONE_STRIP + Vector3.BACK * 5)
			site.turret.destroy()
			await _frames(2)
			_expect(_on(gun, point, 1.6) and _ray(point + Vector3.UP * .9, .8).is_empty(),
				"T-1 wreck replaces the head")
			site.turret.repair(site.turret.max_hp)
			await _frames(2)
			_expect(_on(gun, point + Vector3.UP * .9, .8), "repair restores the turret surface")
			site.wall.damage(100000.0, INF)
			await _frames(2)
			_expect(not _on(gun, point, 1.8), "no invisible turret in a breach")


func _drone_ride() -> void:
	var drone: AsterAmmoDrone = game.ammo_fleet.drones[0]
	var dock := drone.global_position
	await _land(dock + Vector3.BACK * 2.10)
	await _jump_to(dock)
	_expect(_standing_on(drone),
		"normal jump onto parked charger " + str(player.global_position))
	var target: AsterTurret = game.turrets[1]
	drone.dispatch(target)
	for i in 106:
		drone.tick(STEP)
		await physics_frame
	var offset := player.global_position - drone.global_position
	_expect(AsterArt.horizontal(drone.global_position - dock).length() > 3.0 and player.is_on_floor()
		and AsterArt.horizontal(offset).length() < .36 and absf(offset.y - .385) < .08,
		"charger carries player through lift and horizontal flight " + str(offset))
	Input.action_press(&"jump")
	await physics_frame
	Input.action_release(&"jump")
	await _frames(3)
	_expect(not player.is_on_floor() and player.velocity.y > 0.0, "jump away from moving drone")
	drone.damage(100000.0, INF)
	await _frames(2)
	_expect(not is_instance_valid(drone), "drone and support removed on destruction")
	var fast: AsterAmmoDrone = game.ammo_fleet.drones[0]
	for rank in AsterTuning.MAX_LEVEL:
		fast.upgrades.apply_upgrade(AsterDroneTuning.Path.SPEED)
	await _land(fast.global_position + Vector3.UP * .385)
	fast.dispatch(target)
	var riding := true
	for i in 35:
		fast.tick(STEP)
		await physics_frame
		riding = riding and player.is_on_floor()
	await _frames(3)
	var horizontal := AsterArt.horizontal(player.global_position - fast.global_position)
	_expect(riding and _standing_on(fast) and horizontal.length() < .36,
		"max-speed charger contact through change of direction " + str(player.global_position - fast.global_position))
	# The delivery route itself ignores obstacles. The passenger must not.
	var before := fast.global_position
	var post := AsterArt.collider(game, Vector3(.2, 2.4, 2), before + Vector3(1.7, 1, 0), AsterArt.SOLID)
	fast._route = PackedVector3Array([before + Vector3.RIGHT * 6])
	fast._waypoint = 0
	for tick in 7:
		fast.tick(STEP)
		await physics_frame
	_expect(player.global_position.x < before.x + 1.32 and fast.global_position.x > before.x + 4
		and not player.is_on_floor(), "obstacle dismounts passenger without rerouting charger")
	post.queue_free()


func _machines() -> void:
	var robot: AsterEngineer = game.engineering.robots[0]
	await _land(robot.global_position + Vector3.UP * .92)
	var start := robot.global_position
	robot.set_task(null, false, PackedVector3Array([start + Vector3.UP * 3]))
	for i in 36:
		robot.tick(STEP)
		await physics_frame
	var offset := player.global_position - robot.global_position
	_expect(robot.global_position.y > start.y + 1 and player.is_on_floor() and absf(offset.y - .92) < .09,
		"engineer carries operator during takeoff " + str(offset))
	var drops: AsterCargoDrops = game.cargo_drops
	_expect(not _on(drops, drops._landing, 1.7), "unoccupied cargo pad")
	drops._courier.show()
	drops._arrive()
	await _frames(3)
	_expect(_on(drops, drops._landing, 1.7), "orbital drone after touchdown")
	drops._park_on_ship()
	await _frames(3)
	_expect(not _on(drops, drops._landing, 1.7), "landing pad free after departure")


func _frames(count: int) -> void:
	for frame in count:
		await physics_frame


func _expect(condition: bool, label: String) -> void:
	checks += 1
	failures += int(not condition)
	print("%s %s" % ["PASS" if condition else "FAIL", label])
