extends SceneTree

const Type = AsterTurretTuning.Type
# Fixed ground points just inside the former blind spots, in world metres.
# Use the same point when a mount moves so the range comparison stays useful.
const CLOSE_TARGETS := {
	"THRESHER_01": Vector2(-18.110, 35.642),
	"THRESHER_02": Vector2(21.587, 37.077),
	"THRESHER_03": Vector2(-31.606, 29.927),
	"THRESHER_04": Vector2(41.164, 29.301),
	"THRESHER_05": Vector2(-8.576, 38.725),
	"THRESHER_06": Vector2(5.964, 40.019),
	"THRESHER_07": Vector2(-17.120, 41.646),
	"THRESHER_08": Vector2(5.409, 37.070),
	"THRESHER_09": Vector2(-39.715, 36.119),
	"THRESHER_10": Vector2(45.756, 31.199),
	"THRESHER_11": Vector2(-29, 42),
	"THRESHER_12": Vector2(10, 42),
	"THRESHER_13": Vector2(31, 42),
	"STINGER_01": Vector2(0, 58.081),
	"STINGER_02": Vector2(-18.257, 30.097),
	"STINGER_03": Vector2(13.729, 38.052),
	"STINGER_04": Vector2(0, 58.081),
}

var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-wall-sockets-%d.cfg" % OS.get_process_id())
	var game := load("res://scenes/outpost.tscn").instantiate() as AsterOutpost
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	for site in game.turret_sites:
		if site.type <= Type.DRAGONFLY and not is_instance_valid(site.turret):
			game._install_turret(site)
	var bug: AsterBug = game.assault.spawn_enemy(Vector3(0, 0, 40))
	bug.set_physics_process(false)
	for i in 4:
		await physics_frame
	for id: String in CLOSE_TARGETS:
		var site := game.get_node(id) as AsterTurretSite
		var gun := site.turret
		_check(_supported(gun), id + " deck under base and barrels")
		if id in ["STINGER_01", "STINGER_02", "STINGER_04"]:
			_check(_guarded(gun, 2.453 if id == "STINGER_02" else 2.123), id + " open bore, protected walkway")
		var at: Vector2 = CLOSE_TARGETS[id]
		bug.global_position = Vector3(at.x, AsterTerrain.surface_height(at.x, at.y), at.y)
		for frame in 30:
			gun.tick(1.0 / 60.0, [bug])
			if gun.shots_fired > 0:
				break
		_check(gun.shots_fired > 0, id + " fires on the near approach")
	var flyer: AsterBug = game.assault.spawn_enemy(Vector3(0, 34, 36), AsterBug.Kind.FLYER)
	flyer.set_physics_process(false)
	for site in game.turret_sites:
		if site.type != Type.DRAGONFLY:
			continue
		var gun := site.turret
		for frame in 60:
			gun.tick(1.0 / 60.0, [flyer])
			if gun.shots_fired > 0:
				break
		_check(gun.shots_fired > 0, site.name + " fires on the aerial approach")
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(12)
	print("Wall mounts checked=", CLOSE_TARGETS.size(), " failures=", failures)
	quit(int(failures != 0))

func _supported(gun: AsterTurret) -> bool:
	var world := gun.get_world_3d()
	# Just outside the actual base, the deck must still be flat. A ray through
	# the socket alone cannot tell if the socket itself hangs past the edge.
	var center := gun.global_position
	var radius := .76 if gun.tuning.type == Type.THRESHER else 1.14
	if gun.wall.is_outwork and center.y > gun.wall.ceiling + .1:
		# Check the wall below the raised bearing. The socket itself is sampled in red_canyon_access.
		center.y = gun.wall.ceiling + .012
		radius = 1.05
		var support := AsterArt.ray(world, center + Vector3.UP * .05, center - Vector3.UP * .05, AsterArt.SOLID)
		if support.is_empty() or support.collider != gun.wall._solid:
			return false
	for ray in 72:
		var point := center + Vector3.RIGHT.rotated(Vector3.UP, TAU * ray / 72) * radius
		var hit := AsterArt.ray(world, point + Vector3.UP * .15, point - Vector3.UP * .05, AsterArt.SOLID)
		if hit.is_empty() or absf(hit.position.y - point.y + .012) > .002:
			return false
	for side: float in [-1.0, 1.0]:
		var tip := gun._carriage.to_global(gun._visual_muzzle(side))
		if AsterArt.ray(world, tip, tip + Vector3.DOWN * 1.65, AsterArt.SOLID).is_empty():
			return false
		if gun.tuning.type == Type.STINGER:
			break
	return true

func _guarded(gun: AsterTurret, depth: float) -> bool:
	var center := gun.global_position + gun.facing * depth
	var world := gun.get_world_3d()
	var capsule := CapsuleShape3D.new()
	capsule.radius = AsterPlayer.BODY_RADIUS
	capsule.height = AsterPlayer.CROUCH_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = AsterArt.SOLID
	query.transform.origin = center + Vector3.UP * (.10 + capsule.height * .5)
	if world.direct_space_state.intersect_shape(query, 1).is_empty():
		return false
	for height: float in [.23, .27, .48, .55]:
		var bore := center + Vector3.UP * height
		if not AsterArt.ray(world, bore - gun.facing * .1, bore + gun.facing * .1, AsterArt.SOLID).is_empty():
			return false
	return true

func _check(passed: bool, label: String) -> void:
	if not passed:
		printerr("FAIL ", label)
		failures += 1
