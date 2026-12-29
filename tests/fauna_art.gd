extends SceneTree
## Inspect the actual enemies mounted in the main game scene. --capture-dir enables Metal snapshots.

const Game := preload("res://scenes/outpost.tscn")
const Kind = AsterBug.Kind
const Zone = AsterDamage.Zone
const SUBJECTS := [Kind.GROUND, Kind.FLYER, Kind.CATAPULT, Kind.KAMIKAZE,
	Kind.RAM, Kind.SHOOTER, Kind.TANK, Kind.TRANSPORTER, Kind.SUPER_TANK]
const AIR := [Kind.FLYER, Kind.KAMIKAZE, Kind.TRANSPORTER]
const REVIEW_Z := AsterTerrain.FRONT_Z + 13.0
var _game: Node
var _camera: Camera3D
var _flashlight: SpotLight3D
var _dir := ""
var _weather := "day"
var _checks := 0
var _failures := 0
var _membrane: Material

func _initialize() -> void:
	call_deferred(&"_run")

func _run() -> void:
	var arguments := OS.get_cmdline_user_args()
	var output := arguments.find("--capture-dir")
	if output >= 0:
		_dir = arguments[output + 1]
		DirAccess.make_dir_recursive_absolute(_dir)
	if "--night" in arguments:
		_weather = "night"
	if "--storm" in arguments:
		_weather = "storm"
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	_game = Game.instantiate()
	root.add_child(_game)
	_game.process_mode = Node.PROCESS_MODE_DISABLED
	if _dir != "":
		_camera = Camera3D.new()
		_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		root.add_child(_camera)
		_camera.make_current()
		_flashlight = (_game.player as AsterPlayer).flashlight.duplicate() as SpotLight3D
		_camera.add_child(_flashlight)
		_game.hud.hide()

	# Frozen damage effects from specimen checks can obscure the group shots.
	if _dir != "" and _weather == "day":
		await _lineup()
		await _carry()
		await process_frame
	for kind: int in SUBJECTS:
		var actor := _place(kind, 3.0, REVIEW_Z)
		_check(actor != null, "spawn " + AsterBug.Kind.keys()[kind])
		if actor == null:
			continue
		_check_specimen(actor)
		_check_surfaces(actor)
		_prepare(actor)
		_check_surfaces(actor)
		if _weather == "storm" and actor is AsterFlyingBug:
			actor.ground_in_storm()
			_check(actor.hp == 0.0 and actor not in _game.assault.enemies, "no live flyer in a storm")
			if kind != Kind.KAMIKAZE:
				actor.process_mode = Node.PROCESS_MODE_ALWAYS
				var height := actor.global_position.y
				for tick in 16:
					await physics_frame
				actor.set_physics_process(false)
				_check(actor.global_position.y < height, "storm review depicts the falling body")
		await _capture(AsterFaunaModels.FAMILIES[kind], [actor])
		if actor is AsterFlyingBug and _weather != "storm":
			_check_wings(actor)
		_remove(actor)
		await process_frame

	print("FAUNA ART %d/%d checks [%s]" % [_checks - _failures, _checks, _weather])
	quit(1 if _failures > 0 else 0)

func _place(kind: int, x: float, z: float, altitude := 2.4) -> AsterBug:
	_game.daylight.storm_strength = 0.0
	var ground := AsterTerrain.surface_height(x, z)
	var bug: AsterBug = _game.assault.spawn_enemy(Vector3(x, ground + (altitude if kind in AIR else .037), z), kind)
	if bug == null:
		return null
	bug.set_physics_process(false)
	bug.rotation.y = 0.0
	return bug

func _prepare(actor: AsterBug) -> void:
	actor._phase = TAU * .035 if actor is AsterFlyingBug else .06
	actor._update_pose(1.0 / 60.0)
	if actor.kind == Kind.CATAPULT:
		var catapult := actor as AsterSpecialBug
		catapult._rock.position = catapult._look.to_local(catapult._scoop_socket.global_position)
		catapult._rock.show()

func _check_specimen(actor: AsterBug) -> void:
	var part := actor._shell
	var finish := part.mesh.surface_get_material(0) as StandardMaterial3D
	_check(part.mesh.get_surface_count() == 1 and finish.albedo_texture != null and finish.normal_enabled \
		and finish.roughness_texture != null and finish.ao_enabled and finish.ao_texture != null \
		and is_zero_approx(finish.metallic), "single dielectric PBR body surface")
	_check(actor._jaws.size() == 2, "independent jaws")
	if actor is not AsterFlyingBug:
		_check(actor._legs.size() == 6, "six existing grounded limb hinges")
	var expected_parts := {}
	match actor.kind:
		Kind.GROUND:
			expected_parts[Zone.TAIL] = [4]
		Kind.FLYER, Kind.KAMIKAZE, Kind.TRANSPORTER:
			expected_parts[Zone.WING] = [2, 2]
			if actor.kind == Kind.TRANSPORTER:
				expected_parts[Zone.GRIP] = [2, 2, 2, 2]
		Kind.SUPER_TANK:
			expected_parts[Zone.LEG] = [2, 1, 1, 2, 1, 1]
		Kind.RAM:
			var head := (actor as AsterSpecialBug)._prow
			_check(actor._jaws[0].get_parent() == head and actor._jaws[1].get_parent() == head, "both jaws follow the ram prow")
	for zone: int in expected_parts:
		var counts := []
		for organ in actor._organs:
			if organ.zone == zone:
				counts.append(organ.visuals.size())
		_check(counts == expected_parts[zone], "coherent detachable modules for " + AsterDamage.Zone.keys()[zone])
	if actor.kind == Kind.CATAPULT:
		_check((actor as AsterSpecialBug)._scoop_socket.position == Vector3(0, .19, .18), "rock launch socket")
	elif actor.kind == Kind.SHOOTER:
		_check((actor as AsterSpecialBug)._quill_origin().is_equal_approx(actor.to_global(Vector3(.10, .78, -.34))),
			"quill launch socket")
	elif actor.kind == Kind.SUPER_TANK:
		_check(actor._look.scale == Vector3.ONE * _game.balance.super_tank_scale, "existing super tank scale")

func _check_surfaces(actor: AsterBug) -> void:
	# Isolate each mesh. The largest triangle can be embedded in the shell.
	# hit_silhouette checks depth order with all parts present.
	var parts: Array[MeshInstance3D] = []
	for mesh: MeshInstance3D in actor._look.find_children("*", "MeshInstance3D", true, false):
		if mesh.is_visible_in_tree():
			parts.append(mesh)
			mesh.hide()
	for mesh in parts:
		mesh.show()
		var faces := mesh.mesh.get_faces()
		var normal := Vector3.ZERO
		var center := Vector3.ZERO
		for i in range(0, faces.size(), 3):
			var cross := (faces[i+1] - faces[i]).cross(faces[i+2] - faces[i])
			if cross.length_squared() > normal.length_squared():
				normal = cross
				center = (faces[i] + faces[i+1] + faces[i+2]) / 3.0
		var offset := normal.normalized() * .004
		var hit := actor.direct_contact(mesh.to_global(center + offset), mesh.to_global(center - offset))
		var organ := -1
		for i in actor._organs.size():
			if mesh in actor._organs[i].visuals:
				organ = i
		_check(not hit.is_empty() and hit.surface == mesh and hit.organ == organ \
			and mesh.to_local(hit.position).distance_to(center) <= .0041, "posed surface " + mesh.name)
		mesh.hide()
	for mesh in parts:
		mesh.show()

func _check_wings(flyer: AsterFlyingBug) -> void:
	var tested := false
	for organ: AsterBug.Organ in flyer._organs:
		if organ.zone == Zone.WING:
			var pane := organ.visuals[0].mesh.surface_get_material(0) as StandardMaterial3D
			_check(pane.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and pane.normal_texture != null,
				"transparent veined wing material")
			if _membrane == null:
				_membrane = pane
			_check(_membrane == pane, "winged families share the same texture set")
			flyer.damage(organ.hp, Vector3.INF, Vector3.UP, INF, flyer._organs.find(organ))
			_check(flyer.hp == 0.0 and not organ.visuals.any(func(piece: MeshInstance3D) -> bool: return piece.visible),
				"breaking a wing kills the flyer and hides all membranes on that side")
			for piece in organ.visuals:
				var center := piece.to_global(piece.mesh.get_aabb().get_center())
				var hit := flyer.direct_contact(center + Vector3.UP * 2, center - Vector3.UP * 2)
				_check(hit.is_empty() or hit.organ != flyer._organs.find(organ), "lost membrane passes direct fire")
			tested = true
			break
	_check(tested, "wing organ tested")

func _lineup() -> void:
	var lineup: Array[AsterBug] = []
	var ground_kinds := [Kind.GROUND, Kind.RAM, Kind.CATAPULT, Kind.SHOOTER, Kind.TANK, Kind.SUPER_TANK]
	var positions := [-11.8, -8.7, -5.3, -1.7, 3.3, 10.1]
	var row_z := REVIEW_Z + 3.8
	for index in range(ground_kinds.size()):
		var bug := _place(ground_kinds[index], positions[index], row_z)
		_prepare(bug)
		lineup.append(bug)
	for index in range(AIR.size()):
		var bug := _place(AIR[index], [-8.7, -1.2, 7.6][index], row_z + 2.8, 4.6)
		_prepare(bug)
		lineup.append(bug)
	await _capture("lineup", lineup, Vector3(-.08, .42, -1))
	for enemy in lineup:
		_remove(enemy)
	await process_frame

func _carry() -> void:
	var flyer := _place(Kind.TRANSPORTER, 3.0, REVIEW_Z, 3.8) as AsterSpecialFlyer
	var ground := _place(Kind.GROUND, 3.0, REVIEW_Z)
	flyer._phase = -.052
	flyer._passenger = ground
	ground.transport = flyer
	ground.begin_carry()
	flyer.state = &"transport_delivery"
	flyer._hold_passenger()
	for index in range(15):
		flyer._update_pose(1.0 / 60.0)
		ground._update_pose(1.0 / 60.0)
	_check(ground.global_position.is_equal_approx(flyer.global_position + Vector3.DOWN * 1.43 + flyer.global_basis.z * .05),
		"passenger keeps the gameplay anchor through the carry pose")
	await _capture("transporter-with-passenger", [flyer, ground], Vector3(-.65, .14, -1))
	flyer._release(1.2)
	_check(ground.state == &"transport_fall" and ground.transport == null, "existing emergency release")
	_remove(flyer)
	_remove(ground)

func _remove(enemy: AsterBug) -> void:
	if enemy in _game.assault.enemies:
		_game.assault.enemies.erase(enemy)
		if enemy is AsterFlyingBug:
			_game.assault.flyer_count -= 1
	enemy.queue_free()

func _capture(label: String, subjects: Array[AsterBug], angle := Vector3(-.80, .24, -1)) -> void:
	if _camera == null:
		return
	_game.daylight.storm_strength = .86 if _weather == "storm" else 0.0
	_game.daylight.set_clock(385.0 if _weather == "night" else AsterDaylight.LIGHT_NIGHT_LENGTH * 0.5)
	_flashlight.visible = _weather == "night"
	if subjects.size() == 1 and subjects[0] is AsterFlyingBug:
		angle = Vector3(-.57, .34, -1)
	var points := PackedVector3Array()
	var limits := AABB()
	for subject in subjects:
		for piece: MeshInstance3D in subject._look.find_children("*", "MeshInstance3D", true, false):
			if not piece.is_visible_in_tree():
				continue
			for i in range(8):
				var corner := piece.global_transform * piece.get_aabb().get_endpoint(i)
				limits = AABB(corner, Vector3.ZERO) if points.is_empty() else limits.expand(corner)
				points.append(corner)
	if points.is_empty() and subjects.size() == 1 and subjects[0].kind == Kind.KAMIKAZE:
		var radius: Vector3 = Vector3.ONE * _game.balance.kamikaze_radius
		limits = AABB(subjects[0].hit_point() - radius, 2.0 * radius)
		for index in 8:
			points.append(limits.get_endpoint(index))
	var center := limits.get_center()
	var camera_distance := minf(limits.get_longest_axis_size() + 2.6, 9.0)
	_camera.look_at_from_position(center + angle.normalized() * camera_distance, center)
	var inverse := _camera.global_transform.affine_inverse()
	var projection := AABB(inverse * points[0], Vector3.ZERO)
	for corner in points:
		projection = projection.expand(inverse * corner)
	var ratio := root.get_texture().get_size().aspect()
	_camera.size = maxf(projection.size.y * 1.18, projection.size.x / ratio * 1.13)
	_camera.position += _camera.global_basis.x * projection.get_center().x \
		+ _camera.global_basis.y * projection.get_center().y
	await process_frame
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var output := _dir.path_join(label + ".png")
	_check(root.get_texture().get_image().save_png(output) == OK, "saved " + label)

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL ", label)
