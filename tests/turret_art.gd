extends SceneTree
## --family 1..5 verifies one family; --capture-dir saves the same installations from the main scene.

const Game := preload("res://scenes/outpost.tscn")
const Type = AsterTurretTuning.Type
const Path = AsterTurretTuning.Path
var _game: Node
var _camera: Camera3D
var _failures := 0
var _checks := 0
var _destination := ""
var _night := false
var _storm := false

func _initialize() -> void:
	call_deferred(&"_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_night = "--night" in args
	_storm = "--storm" in args
	var selection := args.find("--family")
	var kind := args[selection + 1].to_int() - 1 if selection >= 0 else -1
	var output := args.find("--capture-dir")
	if output >= 0:
		_destination = args[output + 1]
		DirAccess.make_dir_recursive_absolute(_destination)
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	_game = Game.instantiate()
	_game.balance = _game.balance.duplicate()
	_game.balance.initial_turrets = PackedInt32Array([6, 3, 6, 6])
	root.add_child(_game)
	_game.process_mode = Node.PROCESS_MODE_DISABLED
	if _destination != "":
		_camera = Camera3D.new()
		root.add_child(_camera)
		_camera.fov = 43.0
		_camera.make_current()
		if "--flashlight" in args:
			var inspection := (_game.player as AsterPlayer).flashlight.duplicate() as SpotLight3D
			_camera.add_child(inspection)
			inspection.show()
		_game.hud.hide()
	for index in range(AsterTurretMeshes.FILES.size()):
		if kind < 0 or index == kind:
			await _exercise(index)
	print("TURRET ART %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures else 0)

func _exercise(kind: int) -> void:
	var mount: Node3D
	if kind == Type.DREADNOUGHT:
		mount = _game.dreadnoughts[0]
	else:
		for candidate: AsterTurret in _game.turrets:
			if candidate.tuning.type != kind:
				continue
			if kind == Type.BULBA:
				if mount == null or candidate.global_position.x > mount.global_position.x:
					mount = candidate
			else:
				mount = candidate
				break
	_check(mount != null, "T-%d is mounted in the outpost" % (kind + 1))
	if mount == null:
		return
	var initial := _geometry(mount)
	_check(initial.size() >= 3, "stock turret has separately mounted shells")
	var baked := 0
	var posed_arms := 0
	for visual: MeshInstance3D in mount.find_children("*", "MeshInstance3D", true, false):
		if not visual.is_visible_in_tree():
			continue
		var finish := visual.mesh.surface_get_material(0) as StandardMaterial3D
		if finish and finish.albedo_texture and finish.normal_enabled and finish.roughness_texture \
				and finish.metallic_texture and finish.ao_enabled and finish.ao_texture:
			baked += 1
		if visual.get_parent() == (mount._barrels if kind == Type.DREADNOUGHT else mount._carriage):
			posed_arms += 1
	_check(baked >= 3 and posed_arms > 0, "the stock PBR shells follow the game pivots")
	var tuning: AsterTurretTuning = mount.tuning
	if kind == Type.THRESHER:
		_check_thresher(mount)
	await _capture(mount, kind, "stock")
	var ammo := -1 if kind == Type.DREADNOUGHT else Path.SPECIAL_AMMO
	for rank in range(1, AsterTuning.MAX_LEVEL + 1):
		for path in range(tuning.path_count()):
			if path == ammo or rank > tuning.level_cap(path):
				continue
			var previous := _geometry(mount)
			_check(tuning.apply_upgrade(path), "branch %d accepts rank %d" % [path, rank])
			_check(previous != _geometry(mount), "branch %d rank %d changes geometry" % [path, rank])
		if kind == Type.THRESHER:
			_check_thresher(mount)
		if rank < AsterTuning.MAX_LEVEL:
			await _capture(mount, kind, "rank%d" % rank)
	if ammo >= 0:
		var before := _geometry(mount)
		_check(tuning.apply_upgrade(ammo) and before != _geometry(mount), "special ammunition changes the cassette")
	await process_frame
	if kind == Type.STINGER:
		_check("_r5" in mount._base_model.mesh.resource_name, "all branches fit on the upgraded Stinger")
		_check(mount._stinger_muzzle.global_position.is_equal_approx(mount._carriage.to_global(AsterTurret.STINGER_MUZZLE)),
			"new Stinger barrel retains the effect origin")
	elif kind == Type.DREADNOUGHT:
		var guns := mount._barrels.get_node("dreadnought_barrels") as MeshInstance3D
		_check(absf(guns.get_aabb().position.z - AsterDreadnought.MUZZLE.z) < .02, "artillery barrels retain both muzzle origins")
	else:
		var part: StringName = AsterTurret.MODEL_PARTS[kind][2]
		var weapon: MeshInstance3D = mount._barrels[0] if kind == Type.THRESHER else mount._carriage.get_node(NodePath(part))
		_check(absf(weapon.get_aabb().position.z - mount._visual_muzzle(-1.0).z) <= .085, "turret barrel retains muzzle depth")
	await _capture(mount, kind, "max")
	if kind != Type.DREADNOUGHT:
		mount.destroy()
		_check(mount._wreck.is_visible_in_tree() and not mount._head.is_visible_in_tree(),
			"wreck replaces the intact moving assembly")
		_check(mount.repair(mount.max_hp) and mount._base_model.is_visible_in_tree(), "repair restores its upgraded installation")
	print("TURRET T-%d | %d stock meshes | %d upgraded meshes" % [kind + 1, initial.size(), _geometry(mount).size()])

func _check_thresher(mount: AsterTurret) -> void:
	var left: MeshInstance3D = mount._barrels[0]
	var right: MeshInstance3D = mount._barrels[1]
	var bounds_left := left.get_aabb()
	var bounds_right := right.get_aabb()
	_check(mount._barrels.size() == 2 and left.get_parent() == mount._carriage and right.get_parent() == mount._carriage,
		"T-1 retains two independent recoil meshes under the aim pivot")
	_check(bounds_left.end.x < 0 and bounds_right.position.x > 0
		and absf(bounds_left.get_center().x + bounds_right.get_center().x) < .001
		and absf(bounds_left.get_center().y - bounds_right.get_center().y) < .001
		and absf(bounds_left.position.z - mount._visual_muzzle(-1.0).z) < .012
		and absf(bounds_right.position.z - mount._visual_muzzle(1.0).z) < .012,
		"both T-1 gun tubes are horizontally symmetric and coincide with their firing depth")

	# The rear of the tubes is enclosed in the trunnion. Test the exposed
	# section forward of the lower cheek and the articulated muzzle.
	var cheeks := mount._head.get_node(^"turret_head") as MeshInstance3D
	var faces := cheeks.mesh.get_faces()
	for degrees in [-25.0, 0.0, 35.0]:
		var aim := Basis(Vector3.RIGHT, deg_to_rad(degrees))
		for side: float in [-1.0, 1.0]:
			var local_tip := mount._visual_muzzle(side)
			var start := aim * Vector3(local_tip.x, local_tip.y, -.81)
			var muzzle := aim * local_tip
			var clear := true
			for i in range(0, faces.size(), 3):
				if Geometry3D.segment_intersects_triangle(start, muzzle, faces[i], faces[i + 1], faces[i + 2]) != null:
					clear = false
					break
			_check(clear, "T-1 exposed bore clears stationary cheek armour at %s degrees" % degrees)

func _geometry(mount: Node3D) -> Array[String]:
	var result: Array[String] = []
	for visual: MeshInstance3D in mount.find_children("*", "MeshInstance3D", true, false):
		if visual.is_visible_in_tree():
			result.append(visual.mesh.resource_name + "/" + String(visual.name))
	result.sort()
	return result

func _capture(mount: Node3D, kind: int, state: String) -> void:
	if _camera == null:
		return
	if _storm:
		_game.daylight.storm_strength = 0.88
	_game.daylight.set_clock(388.0 if _night else 116.0)
	var scale := 2.25 if kind == Type.DREADNOUGHT else 1.0
	var facing := Vector3.BACK if kind == Type.DREADNOUGHT else (mount as AsterTurret).facing
	var center := mount.global_position + Vector3.UP * 0.88 * scale + facing * 0.42
	var side := facing.cross(Vector3.UP).normalized()
	var position := center + facing * 2.75 * scale - side * 3.25 * scale + Vector3.UP * 1.7 * scale
	if kind == Type.THRESHER:
		center = mount.global_position + Vector3.UP * 0.83 + facing * 0.16
		position = center + facing * 2.70 - side * 2.35 + Vector3.UP * 1.16
	_camera.look_at_from_position(position, center)
	for frame in range(3):
		await process_frame
		RenderingServer.force_draw(false)
	var file := _destination.path_join("t%d-%s.png" % [kind + 1, state])
	_check(root.get_texture().get_image().save_png(file) == OK, "saved " + file.get_file())

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL ", label)
