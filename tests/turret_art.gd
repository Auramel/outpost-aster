extends SceneTree
## --family 1..5 verifies one family; --capture-dir saves the same installations from the main scene.

const Game := preload("res://scenes/outpost.tscn")
const Type = AsterTurretTuning.Type
const Path = AsterTurretTuning.Path
const STINGER_BRANCHES := ["penetration", "damage", "range", "ammo"]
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
	if kind == Type.STINGER:
		await _exercise_stinger(mount)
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
		var recoil: Node3D = mount._carriage if kind != Type.DREADNOUGHT else mount._barrels
		if kind == Type.THRESHER:
			recoil = mount._visual_carriage
		if visual.get_parent() == recoil:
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
	if kind == Type.DREADNOUGHT:
		var guns := mount._barrels.get_node("dreadnought_barrels") as MeshInstance3D
		_check(absf(guns.get_aabb().position.z - AsterDreadnought.MUZZLE.z) < .02, "artillery barrels retain both muzzle origins")
		var cradle := mount._elevation.get_node_or_null(^"dreadnought_cradle") as MeshInstance3D
		_check(cradle != null and cradle.mesh != null and cradle.is_visible_in_tree()
			and mount._barrels.get_parent() == cradle.get_parent(), "dreadnought guide shares elevation without taking recoil")
		if cradle != null and cradle.mesh != null:
			var guide := cradle.get_aabb()
			var slides := guns.get_aabb()
			_check(guide.position.z + .05 < slides.end.z and guide.end.z > slides.position.z + 1.05,
				"dreadnought barrel and guide spans overlap through the recoil stroke")
	elif kind != Type.THRESHER:
		var part: StringName = AsterTurret.MODEL_PARTS[kind][2]
		var weapon := mount._carriage.get_node(NodePath(part)) as MeshInstance3D
		_check(absf(weapon.get_aabb().position.z - mount._visual_muzzle(-1.0).z) <= .085, "turret barrel retains muzzle depth")
	else:
		_check_thresher(mount)
	await _capture(mount, kind, "max")
	if kind != Type.DREADNOUGHT:
		mount.destroy()
		_check(mount._wreck.is_visible_in_tree() and not mount._head.is_visible_in_tree(),
			"wreck replaces the intact moving assembly")
		_check(mount.repair(mount.max_hp) and mount._base_model.is_visible_in_tree(), "repair restores its upgraded installation")
	print("TURRET T-%d | %d stock meshes | %d upgraded meshes" % [kind + 1, initial.size(), _geometry(mount).size()])

func _exercise_stinger(mount: AsterTurret) -> void:
	var tuning := mount.tuning
	var ranks: Array[int] = [0, 0, 0, 0]
	var stock_meshes := _geometry(mount).size()
	var pieces := _stinger_pieces(mount)
	_check(mount.site.turret == mount and mount._base_model.get_parent() == mount
		and mount.global_position.is_equal_approx(mount.site.global_position), "Stinger sits on its original emplacement")
	_check_stinger_visibility(pieces, ranks, 0)
	if not pieces.has("up_base_1") or not pieces.has("rank_ap_1"):
		return
	_check_stinger_motion(mount)
	await _capture(mount, Type.STINGER, "stock")

	_check(tuning.queue_upgrade(0), "Stinger can queue the first penetration upgrade")
	tuning.advance_upgrades(tuning.upgrade_time(0) * .5)
	_check_stinger_visibility(pieces, ranks, 0)
	tuning.advance_upgrades(tuning.upgrade_time(0))
	ranks[0] = 1
	_check(tuning.upgrade_level(0) == 1, "Stinger completes the first penetration upgrade")
	_check_stinger_visibility(pieces, ranks, 0)
	while ranks[0] < 4:
		_upgrade_stinger(tuning, pieces, ranks, 0, 0)
		if ranks[0] == 3:
			_check(not pieces["up_base_1"][0].is_visible_in_tree(), "the Stinger base is rank 0 at 3/0/0/0")
	_check(pieces["up_base_1"][0].is_visible_in_tree(), "the Stinger base reaches rank 1 at 4/0/0/0")

	var mixed: Array[int] = [4, 2, 3, 1]
	for path in range(mixed.size()):
		while ranks[path] < mixed[path]:
			_upgrade_stinger(tuning, pieces, ranks, path, 0)
	_check(tuning.queue_upgrade(Path.SPECIAL_AMMO), "Stinger queues its AP upgrade in a mixed configuration")
	tuning.advance_upgrades(tuning.upgrade_time(Path.SPECIAL_AMMO) * .5)
	_check_stinger_visibility(pieces, ranks, 0)
	tuning.advance_upgrades(tuning.upgrade_time(Path.SPECIAL_AMMO))
	_check(tuning.upgrade_level(Path.SPECIAL_AMMO) == 1, "Stinger completes the AP upgrade")
	_check_stinger_visibility(pieces, ranks, 1)
	var ap := pieces["rank_ap_1"][0] as MeshInstance3D
	var blue_mark := false
	for surface in range(ap.mesh.get_surface_count()):
		var finish := ap.mesh.surface_get_material(surface) as StandardMaterial3D
		if finish != null and finish.emission_enabled and finish.albedo_color.b > .7 and finish.albedo_color.r < .5:
			blue_mark = true
	_check(blue_mark, "the AP cassette has its blue marking")
	await _capture(mount, Type.STINGER, "mixed")

	for path in range(ranks.size()):
		while ranks[path] < AsterTuning.MAX_LEVEL:
			_upgrade_stinger(tuning, pieces, ranks, path, 1)
	_check_stinger_motion(mount)
	await _capture(mount, Type.STINGER, "max")
	_check(mount.tuning.payload() == AsterTurretTuning.Payload.PIERCING, "Stinger still uses AP ammunition at full tuning")
	mount.destroy()
	_check(mount._wreck.is_visible_in_tree() and not mount._head.is_visible_in_tree()
		and not mount._base_model.is_visible_in_tree(), "the Stinger wreck replaces the moving assembly and base")
	_check(mount.repair(mount.max_hp) and mount._base_model.is_visible_in_tree(), "repair restores the upgraded Stinger installation")
	print("TURRET T-2 | %d stock meshes | %d upgraded meshes" % [stock_meshes, _geometry(mount).size()])

func _stinger_pieces(mount: AsterTurret) -> Dictionary[String, Array]:
	var pieces: Dictionary[String, Array] = {}
	for visual: MeshInstance3D in mount.find_children("*", "MeshInstance3D", true, false):
		var name := String(visual.name)
		if name.begins_with("fixed_"):
			if not pieces.has("fixed"):
				pieces["fixed"] = []
			pieces["fixed"].append(visual)
		elif name.begins_with("up_") or name.begins_with("rank_ap_"):
			var group := "_".join(name.split("_").slice(0, 3))
			if not pieces.has(group):
				pieces[group] = []
			pieces[group].append(visual)
	return pieces

func _upgrade_stinger(tuning: AsterTurretTuning, pieces: Dictionary[String, Array], ranks: Array[int], path: int, ap: int) -> void:
	ranks[path] += 1
	_check(tuning.apply_upgrade(path), "Stinger installs %s rank %d" % [STINGER_BRANCHES[path], ranks[path]])
	_check_stinger_visibility(pieces, ranks, ap)

func _check_stinger_visibility(pieces: Dictionary[String, Array], ranks: Array[int], ap: int) -> void:
	var expected := {"fixed": true, "rank_ap_0": ap == 0, "rank_ap_1": ap == 1}
	var base := floori(float(ranks[0] + ranks[1] + ranks[2] + ranks[3]) / 4.0)
	for rank in range(1, AsterTuning.MAX_LEVEL + 1):
		expected["up_base_%d" % rank] = rank <= base
		for path in range(STINGER_BRANCHES.size()):
			expected["up_%s_%d" % [STINGER_BRANCHES[path], rank]] = rank <= ranks[path]
	var errors: Array[String] = []
	for group: String in expected:
		if not pieces.has(group):
			errors.append(group + " is missing")
			continue
		for visual: MeshInstance3D in pieces[group]:
			if visual.is_visible_in_tree() != expected[group]:
				errors.append(String(visual.name))
	_check(errors.is_empty(), "Stinger visibility at %s, base %d, AP %d: %s" % [ranks, base, ap, errors])

func _check_stinger_motion(mount: AsterTurret) -> void:
	var head := mount._head.get_node_or_null(^"fixed_head") as MeshInstance3D
	var barrel := mount._carriage.get_node_or_null(^"fixed_carriage") as MeshInstance3D
	var sleeve := mount._elevation.get_node_or_null(^"fixed_elevation") as MeshInstance3D
	_check(head != null and barrel != null and sleeve != null and mount._carriage.get_parent() == mount._elevation
		and mount._stinger_muzzle.get_parent() == mount._carriage, "Stinger barrel and muzzle use the recoil pivot, its sleeve uses elevation")
	if head == null or barrel == null or sleeve == null:
		return
	var vertices := PackedVector3Array()
	var depth := INF
	for visual: MeshInstance3D in mount._carriage.find_children("*", "MeshInstance3D", true, false):
		if not visual.is_visible_in_tree():
			continue
		for vertex in visual.mesh.get_faces():
			var point := mount._carriage.to_local(visual.to_global(vertex))
			vertices.append(point)
			depth = minf(depth, point.z)
	var minimum := Vector3(INF, INF, depth)
	var maximum := Vector3(-INF, -INF, depth)
	for point in vertices:
		if point.z <= depth + .003:
			minimum.x = minf(minimum.x, point.x)
			minimum.y = minf(minimum.y, point.y)
			maximum.x = maxf(maximum.x, point.x)
			maximum.y = maxf(maximum.y, point.y)
	var lip := (minimum + maximum) * .5
	var previous_yaw := mount._head.rotation.y
	var previous_pitch := mount._elevation.rotation.x
	var sleeve_bounds: AABB = sleeve.transform * sleeve.get_aabb()
	var barrel_bounds: AABB = barrel.transform * barrel.get_aabb()
	var sleeve_root := Vector3(0, lip.y, sleeve_bounds.end.z - .01)
	var head_bounds: AABB = head.transform * head.get_aabb()
	var maximum_error := 0.0
	var minimum_overlap := INF
	var seated := true
	for yaw: float in [0.0, 0.5 * PI, PI, 1.5 * PI]:
		mount._head.rotation.y = yaw
		for pitch in range(-90, 91, 5):
			mount._set_elevation(deg_to_rad(pitch))
			seated = head_bounds.has_point(mount._head.to_local(mount._elevation.to_global(sleeve_root))) and seated
			for travel: float in [0.0, .029, .058, .21]:
				mount._pose_recoil(mount._carriage, travel)
				var bore := mount._carriage.to_global(lip)
				var round_origin := mount._carriage.to_global(mount._muzzle(1.0))
				var flash_origin := mount._carriage.to_global(mount._visual_muzzle(1.0))
				maximum_error = maxf(maximum_error, maxf(bore.distance_to(round_origin), bore.distance_to(flash_origin)))
				var slid: AABB = mount._carriage.transform * barrel_bounds
				var overlap := minf(slid.end.z, sleeve_bounds.end.z) - maxf(slid.position.z, sleeve_bounds.position.z)
				minimum_overlap = minf(minimum_overlap, overlap)
	_check(maximum_error < .004, "Stinger muzzle and effects follow the barrel lip through ±90 degrees and recoil, error %.4f m" % maximum_error)
	_check(minimum_overlap > .02, "Stinger barrel remains engaged in its sleeve throughout recoil, overlap %.3f m" % minimum_overlap)
	_check(seated, "Stinger sleeve root stays inside the yaw housing through the full elevation range")
	print("STINGER MOTION | 592 poses | bore error %.4f m | sleeve engagement %.3f m" % [maximum_error, minimum_overlap])
	mount._head.rotation.y = previous_yaw
	mount._set_elevation(previous_pitch)
	mount._pose_recoil(mount._carriage, mount._kick)

func _check_thresher(mount: AsterTurret) -> void:
	var left: MeshInstance3D = mount._barrels[0]
	var right: MeshInstance3D = mount._barrels[1]
	var bounds_left := left.get_aabb()
	var bounds_right := right.get_aabb()
	_check(mount._barrels.size() == 2 and left.get_parent() == mount._visual_carriage
		and right.get_parent() == mount._visual_carriage and mount._visual_carriage.get_parent() == mount._visual_elevation,
		"T-1 retains two independent recoil meshes under the aim pivot")
	_check(bounds_left.end.x < 0 and bounds_right.position.x > 0
		and absf(bounds_left.get_center().x + bounds_right.get_center().x) < .001
		and absf(bounds_left.get_center().y - bounds_right.get_center().y) < .001,
		"both T-1 gun tubes are horizontally symmetric")

	var cheeks := mount._head.get_node(^"turret_head") as MeshInstance3D
	var faces := cheeks.mesh.get_faces()
	var saved_pitch := mount._elevation.rotation.x
	var damage := mount.tuning.upgrade_level(Path.DAMAGE)
	for degrees in [-25.0, 0.0, 35.0]:
		mount._set_elevation(deg_to_rad(degrees))
		for side: float in [-1.0, 1.0]:
			var barrel := left if side < 0 else right
			var depth := barrel.get_aabb().position.z
			if damage == AsterTurretTuning.MAX_LEVEL:
				var name := ^"up_damage_5_left" if side < 0 else ^"up_damage_5_right"
				var fairing := barrel.get_node(name) as MeshInstance3D
				depth = fairing.get_aabb().position.z
			var light_position := mount._carriage.to_global(mount._visual_muzzle(side))
			var bore_position := barrel.to_global(Vector3(side * AsterTurret.THRESHER_VISUAL_MUZZLE.x, 0.0, depth))
			_check(light_position.distance_to(bore_position) < .003, "T-1 flash aligns with its barrel mouth")
			var start := mount._head.to_local(barrel.to_global(Vector3(side * AsterTurret.THRESHER_VISUAL_MUZZLE.x, 0.0, -.52)))
			var muzzle := mount._head.to_local(light_position)
			var clear := true
			for i in range(0, faces.size(), 3):
				if Geometry3D.segment_intersects_triangle(start, muzzle, faces[i], faces[i + 1], faces[i + 2]) != null:
					clear = false
					break
			_check(clear, "T-1 exposed bore clears stationary cheek armour at %s degrees" % degrees)
	mount._set_elevation(saved_pitch)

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
	if kind == Type.STINGER:
		await _capture_stinger(mount, state)
		return
	var scale := 2.25 if kind == Type.DREADNOUGHT else 1.0
	var facing := Vector3.BACK if kind == Type.DREADNOUGHT else (mount as AsterTurret).facing
	var center := mount.global_position + Vector3.UP * 0.88 * scale + facing * 0.42
	var side := facing.cross(Vector3.UP).normalized()
	var position := center + facing * 2.75 * scale - side * 3.25 * scale + Vector3.UP * 1.7 * scale
	if kind == Type.THRESHER:
		center = mount.global_position + Vector3.UP * 0.83 + facing * 0.16
		position = center + facing * 2.70 - side * 2.35 + Vector3.UP * 1.16
	_camera.look_at_from_position(position, center)
	await _save_capture("t%d-%s.png" % [kind + 1, state])

func _capture_stinger(mount: AsterTurret, state: String) -> void:
	var previous_clock: float = _game.daylight.elapsed
	_game.daylight.set_clock(388.0 if _night else 116.0)
	var facing := mount.facing
	var side := Vector3.UP.cross(facing).normalized()
	var center := mount.global_position + Vector3.UP * .74 + facing * .40
	var cameras := {
		"side": side * 4.72 + facing * .45 + Vector3.UP * 2.28,
		"three-quarter": facing * 3.42 + side * 3.68 + Vector3.UP * 2.35,
		"rear": facing * -4.25 + side * .56 + Vector3.UP * 2.60,
	}
	for view: String in cameras:
		_camera.look_at_from_position(center + cameras[view], center)
		await _save_capture("t2-%s-%s.png" % [state, view])
	_game.daylight.set_clock(previous_clock)

func _save_capture(name: String) -> void:
	for frame in range(3):
		await process_frame
		RenderingServer.force_draw(false)
	var file := _destination.path_join(name)
	_check(root.get_texture().get_image().save_png(file) == OK, "saved " + file.get_file())

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL ", label)
