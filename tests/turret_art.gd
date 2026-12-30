extends SceneTree
## --family 1..5 verifies one family; --capture-dir saves the same installations from the main scene.

const Game := preload("res://scenes/outpost.tscn")
const Type = AsterTurretTuning.Type
const Path = AsterTurretTuning.Path
const Bulba = AsterTurretTuning.BulbaPath
const Support = AsterTurretTuning.SupportPath
const STINGER_BRANCHES := ["penetration", "range", "ammo"]
const DRAGONFLY_BRANCHES := ["rate", "range", "ammo", "stability"]
const BULBA_BRANCHES := ["pause", "range", "ammo", "radius", "cluster", "salvo"]
const DREADNOUGHT_BRANCHES := ["Salvos", "Range", "Radius"]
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
	_game.balance.initial_turrets = PackedInt32Array([13, 4, 7, 4])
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
	_game.free()
	# As in smoke.gd, allow the audio thread to release the last voices.
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("TURRET ART %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures else 0)

func _exercise(kind: int) -> void:
	var mount: Node3D
	if kind == Type.DREADNOUGHT:
		for site: AsterTurretSite in _game.turret_sites:
			if site.type == Type.DREADNOUGHT:
				_check(site.dreadnought == null and site.begin() and site.repair(_game.balance.construction_work[kind]),
					"T-5 art fixture builds an available gun at " + String(site.name))
		if not _game.dreadnoughts.is_empty():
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
	var expected := [16.0, 83.0, 6.5, 79.0, 460.0]
	_check(is_equal_approx(mount.tuning.damage(), expected[kind]), "T-%d starts with its base shot damage" % (kind + 1))
	_check(mount.find_child("up_damage_*", true, false) == null and mount.find_child("Damage*Recoil", true, false) == null,
		"T-%d has no damage rank meshes" % (kind + 1))
	_check_fortress_finish(mount, kind)
	if kind == Type.STINGER:
		await _exercise_stinger(mount)
		return
	if kind == Type.DRAGONFLY:
		await _exercise_dragonfly(mount)
		return
	if kind == Type.BULBA:
		await _exercise_bulba(mount)
		return
	if kind == Type.DREADNOUGHT:
		await _exercise_dreadnought(mount)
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
		var recoil: Node3D = mount._carriage
		if kind == Type.THRESHER:
			recoil = mount._visual_carriage
		if visual.get_parent() == recoil:
			posed_arms += 1
	_check(baked >= 3 and posed_arms > 0, "the stock PBR shells follow the game pivots")
	var tuning: AsterTurretTuning = mount.tuning
	if kind == Type.THRESHER:
		_check_thresher(mount)
	await _capture(mount, kind, "stock")
	var ammo := Path.SPECIAL_AMMO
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
	if kind != Type.THRESHER:
		var part: StringName = AsterTurret.MODEL_PARTS[kind][2]
		var weapon := mount._carriage.get_node(NodePath(part)) as MeshInstance3D
		_check(absf(weapon.get_aabb().position.z - mount._visual_muzzle(-1.0).z) <= .085, "turret barrel retains muzzle depth")
	else:
		_check_thresher(mount)
	await _capture(mount, kind, "max")
	_check(is_equal_approx(tuning.damage(), 16.0), "Thresher upgrades preserve fixed shot damage")
	mount.destroy()
	_check(mount._wreck.is_visible_in_tree() and not mount._head.is_visible_in_tree(),
		"wreck replaces the intact moving assembly")
	_check(mount.repair(mount.max_hp) and mount._base_model.is_visible_in_tree(), "repair restores its upgraded installation")
	print("TURRET T-%d | %d stock meshes | %d upgraded meshes" % [kind + 1, initial.size(), _geometry(mount).size()])

func _check_fortress_finish(mount: Node3D, kind: int) -> void:
	var profiles := {}
	var errors: Array[String] = []
	var textured := kind in [Type.THRESHER, Type.STINGER]
	# Include the hidden modules for every upgrade rank.
	for part: MeshInstance3D in mount.find_children("*", "MeshInstance3D", true, false):
		# The bearing acquires its mesh on a defense purchase or a hit.
		if not part.mesh:
			_check(mount is AsterTurret and part in mount._defense._panels and not part.visible,
				"T-%d only inactive defense panels may lack a mesh (%s)" % [kind + 1, part.name])
			continue
		for surface in part.mesh.get_surface_count():
			var material := part.get_active_material(surface) as StandardMaterial3D
			if not material:
				continue
			var paint := material.resource_name.get_slice(" · ", 1)
			if not AsterTurretMeshes.FORTRESS_PAINT.has(paint):
				continue
			profiles[paint] = true
			var profile: Dictionary = AsterTurretMeshes.FORTRESS_PAINT[paint]
			var albedo := material.albedo_color.srgb_to_linear()
			var metallic := material.metallic
			var roughness := material.roughness
			if textured:
				if not (material.albedo_texture and material.normal_enabled and material.normal_texture
						and material.ao_enabled and material.ao_texture and material.roughness_texture and material.metallic_texture):
					errors.append("%s missing wear maps" % part.name)
				albedo *= Color(.7472, .7472, .7472)
				metallic *= .9504
				roughness *= .7791
			if not (albedo.is_equal_approx(profile.albedo) and is_equal_approx(metallic, profile.metallic)
					and is_equal_approx(roughness, profile.roughness) and not material.emission_enabled):
				errors.append("%s %s" % [part.name, paint])
	_check(profiles.size() == 4 and errors.is_empty(), "T-%d R4 finishes and wear maps %s" % [kind + 1, errors])

func _exercise_dreadnought(mount: AsterDreadnought) -> void:
	var tuning := mount.tuning
	var ranks: Array[int] = [0, 0, 0]
	var stock_meshes := _geometry(mount).size()
	var pivots_match: bool = _game.dreadnoughts.size() == 2
	var warnings_match := true
	for gun: AsterDreadnought in _game.dreadnoughts:
		pivots_match = pivots_match and gun.tuning == tuning and gun._head.get_parent() == gun \
			and gun._elevation.get_parent() == gun._head and gun._barrels.get_parent() == gun._elevation
		var lenses := gun._kit._warning
		gun.tick(0.0, .6)
		warnings_match = warnings_match and gun._red_glow.is_visible_in_tree() and lenses != null \
			and lenses.is_visible_in_tree() and lenses.material_override == AsterArt.material(AsterArt.RED, true)
		gun.tick(0.0, 0.0)
		warnings_match = warnings_match and not gun._red_glow.is_visible_in_tree() and lenses.material_override == null
	_check(pivots_match, "both Dreadnoughts share tuning and keep separate yaw, elevation and recoil pivots")
	_check(warnings_match, "both warning lenses and the red glow on every Dreadnought follow the battery alert")
	_check_dreadnought_visibility(ranks)
	await _capture(mount, Type.DREADNOUGHT, "stock")
	_check_dreadnought_fire(mount, false)

	for destination: Array in [[1, 0, 2], [4, 5, 2], [5, 5, 5]]:
		for path in range(ranks.size()):
			while ranks[path] < destination[path]:
				var duration := tuning.upgrade_time(path)
				_check(tuning.queue_upgrade(path), "Dreadnought queues %s rank %d" % [DREADNOUGHT_BRANCHES[path], ranks[path] + 1])
				tuning.advance_upgrades(duration * .5)
				_check_dreadnought_visibility(ranks)
				tuning.advance_upgrades(duration)
				ranks[path] += 1
				_check(tuning.upgrade_level(path) == ranks[path], "Dreadnought installs %s rank %d" % [DREADNOUGHT_BRANCHES[path], ranks[path]])
				_check_dreadnought_visibility(ranks)
		await _capture(mount, Type.DREADNOUGHT, "max" if ranks[Support.RELOAD] == 5 else "mixed-%d" % ranks[Support.RELOAD])
	_check_dreadnought_fire(mount, true)
	_check(is_equal_approx(tuning.damage(), 460.0), "Dreadnought upgrades preserve fixed shot damage")
	print("TURRET T-5 | %d stock meshes | %d upgraded meshes | 15 rank transitions on 2 mounts" % [stock_meshes, _geometry(mount).size()])

func _check_dreadnought_visibility(ranks: Array[int]) -> void:
	var errors: Array[String] = []
	for gun: AsterDreadnought in _game.dreadnoughts:
		var mounts: Array[Node3D] = [gun, gun._head, gun._elevation, gun._barrels]
		var fixed := ["FixedRing", "FixedHead", "FixedElevation", "FixedRecoil"]
		for index in range(fixed.size()):
			var part := mounts[index].get_node_or_null(NodePath(fixed[index])) as MeshInstance3D
			if part == null or part.mesh == null or not part.is_visible_in_tree():
				errors.append("%d/%s" % [gun.ordinal, fixed[index]])
		var parents: Array[Node3D] = [gun._head, gun._head, gun._head, gun]
		var suffixes := ["Head", "Head", "Head", "Ring"]
		for index in range(parents.size()):
			var path := index if index < ranks.size() else Support.RELOAD
			for rank in range(1, AsterTuning.MAX_LEVEL + 1):
				var label := "%s%02d%s" % [DREADNOUGHT_BRANCHES[path], rank, suffixes[index]]
				var part := parents[index].get_node_or_null(NodePath(label)) as MeshInstance3D
				if part == null or part.mesh == null or part.is_visible_in_tree() != (rank <= ranks[path]):
					errors.append("%d/%s" % [gun.ordinal, label])
	_check(errors.is_empty(), "Dreadnought visibility on both mounts at %s: %s" % [ranks, errors])

func _dreadnought_rims(mount: AsterDreadnought, part: MeshInstance3D) -> PackedVector3Array:
	var rims := PackedVector3Array()
	if part == null or part.mesh == null:
		return rims
	var points := PackedVector3Array()
	var depth := INF
	for vertex in part.mesh.get_faces():
		var point := mount._barrels.to_local(part.to_global(vertex))
		points.append(point)
		depth = minf(depth, point.z)
	for side: float in [-1.0, 1.0]:
		var low := Vector3(INF, INF, depth)
		var high := Vector3(-INF, -INF, depth)
		for point in points:
			if point.x * side > 0.0 and point.z <= depth + .008:
				low.x = minf(low.x, point.x)
				low.y = minf(low.y, point.y)
				high.x = maxf(high.x, point.x)
				high.y = maxf(high.y, point.y)
		if high.x - low.x > .46 and high.y - low.y > .40:
			rims.append((low + high) * .5)
	return rims

func _check_dreadnought_fire(mount: AsterDreadnought, upgraded: bool) -> void:
	var part := mount._barrels.get_node_or_null(^"FixedRecoil") as MeshInstance3D
	var rims := _dreadnought_rims(mount, part)
	_check(rims.size() == 2, "both Dreadnought barrels have thick, separate muzzle rims")
	if rims.size() != 2:
		return
	var original_yaw := mount._head.rotation.y
	var original_pitch := mount._elevation.rotation.x
	var original_shots := mount.shots_fired
	mount._head.rotation.y = 0.0
	mount._elevation.rotation.x = 0.0
	var neutral := mount.to_local(mount._barrels.to_global(rims[0]))
	_check(absf(neutral.z + 5.17) < .004 and absf(neutral.y - 1.28) < .004
		and absf(rims[0].distance_to(rims[1]) - 1.46) < .004, "Dreadnought muzzle reach, height and spacing match the bastion fit")
	var ballistics: AsterBallistics = _game.ballistics
	var effects: AsterEffects = _game.effects
	var flash_error := 0.0
	var ballistic_error := 0.0
	var fixed_damage := true
	var recoil_returns := true
	var cradle := mount._elevation.get_node_or_null(^"FixedElevation") as MeshInstance3D
	var barrels := mount._barrels.get_node_or_null(^"FixedRecoil") as MeshInstance3D
	var sleeve := cradle.transform * cradle.get_aabb() if cradle != null else AABB()
	var minimum_overlap := INF
	for pose: Vector3 in [Vector3(PI, 0.0, 0.0), Vector3(PI + .5, -.11, .52), Vector3(PI - .38, .28, 1.05)]:
		mount._head.rotation.y = pose.x
		mount._elevation.rotation.x = pose.y
		mount.aim_point = mount._elevation.to_global(Vector3(0, 0, -55.0))
		mount._kick = pose.z
		mount.tick(0.0, 0.0)
		var slide := mount._barrels.transform * barrels.transform * barrels.get_aabb() if barrels != null else AABB()
		minimum_overlap = minf(minimum_overlap, minf(sleeve.end.z, slide.end.z) - maxf(sleeve.position.z, slide.position.z))
		var flash_start := effects._next
		var target := mount.aim_point
		for index in range(rims.size()):
			mount.aim_point = target
			mount.cooldown = 0.0
			var before := ballistics._rounds.size()
			mount.fire()
			_check(ballistics._rounds.size() == before + 1 and mount.cooldown > 0.0, "one projectile from the selected bore")
			var shell: AsterBallistics.Round = ballistics._rounds.back()
			fixed_damage = fixed_damage and is_equal_approx(shell.damage, 460.0)
			var flash := effects._gun_jets[(flash_start + index) % AsterEffects.COUNT]
			var rim := mount._barrels.to_global(rims[index])
			var muzzle := AsterDreadnought.MUZZLE
			muzzle.x = signf(rims[index].x) * muzzle.x
			_check(flash.visible and mount.charge.last_bore == index and shell.fx03
				and -flash.global_basis.z.normalized().dot(shell.direction) > .9999, "Dreadnought jet and heat follow the firing bore")
			flash_error = maxf(flash_error, flash.global_position.distance_to(rim))
			ballistic_error = maxf(ballistic_error, shell.position.distance_to(mount._barrels.to_global(muzzle)))
		mount.tick(0.0, 0.0)
		recoil_returns = recoil_returns and is_equal_approx(mount._barrels.position.z, 1.05)
		mount.tick(1.0, 0.0)
		recoil_returns = recoil_returns and is_zero_approx(mount._barrels.position.z)
	_check(flash_error < .004 and ballistic_error < .004, "Dreadnought flashes track the rims while the original projectile origins hold through yaw, pitch and recoil")
	_check(fixed_damage, "Dreadnought fires the fixed 460 damage per shell")
	_check(recoil_returns and minimum_overlap > .05, "the Dreadnought barrels stay engaged through 1.05 m of recoil and return on the stock travel curve")
	print("DREADNOUGHT FIRE | %s | flash error %.4f m | ballistic origin error %.4f m | guide overlap %.3f m" %
		["max" if upgraded else "stock", flash_error, ballistic_error, minimum_overlap])
	effects._process(3.0)
	mount.aim_point = Vector3.INF
	mount._head.rotation.y = original_yaw
	mount._elevation.rotation.x = original_pitch
	mount.shots_fired = original_shots
	mount.rounds = mount.capacity()
	mount.cooldown = 0.0

func _exercise_stinger(mount: AsterTurret) -> void:
	var tuning := mount.tuning
	var ranks: Array[int] = [0, 0, 0]
	var stock_meshes := _geometry(mount).size()
	var pieces := _ranked_pieces(mount, "ap")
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
	while ranks[0] < 3:
		_upgrade_stinger(tuning, pieces, ranks, 0, 0)
		if ranks[0] == 2:
			_check(not pieces["up_base_1"][0].is_visible_in_tree(), "the Stinger base is rank 0 at 2/0/0")
	_check(pieces["up_base_1"][0].is_visible_in_tree(), "the Stinger base reaches rank 1 at 3/0/0")

	var mixed: Array[int] = [4, 3, 1]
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
	_check(is_equal_approx(tuning.damage(), 119.0), "Stinger piercing branch raises shot damage")
	mount.destroy()
	_check(mount._wreck.is_visible_in_tree() and not mount._head.is_visible_in_tree()
		and not mount._base_model.is_visible_in_tree(), "the Stinger wreck replaces the moving assembly and base")
	_check(mount.repair(mount.max_hp) and mount._base_model.is_visible_in_tree(), "repair restores the upgraded Stinger installation")
	print("TURRET T-2 | %d stock meshes | %d upgraded meshes" % [stock_meshes, _geometry(mount).size()])

func _ranked_pieces(mount: AsterTurret, payload: String) -> Dictionary[String, Array]:
	var pieces: Dictionary[String, Array] = {}
	for visual: MeshInstance3D in mount.find_children("*", "MeshInstance3D", true, false):
		var name := String(visual.name)
		if name.begins_with("fixed_"):
			if not pieces.has("fixed"):
				pieces["fixed"] = []
			pieces["fixed"].append(visual)
		elif name.begins_with("up_") or name.begins_with("rank_%s_" % payload):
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
	var base := floori(float(ranks[0] + ranks[1] + ranks[2]) / 3.0)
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

func _exercise_dragonfly(mount: AsterTurret) -> void:
	var tuning := mount.tuning
	var ranks: Array[int] = [0, 0, 0, 0, 0]
	var pieces := _ranked_pieces(mount, "frag")
	var stock_meshes := _geometry(mount).size()
	_check(mount.site.turret == mount and mount._base_model.get_parent() == mount
		and mount.global_position.is_equal_approx(mount.site.global_position), "Dragonfly sits on its original emplacement")
	_check_dragonfly_visibility(pieces, ranks)
	_check_dragonfly_motion(mount)
	await _capture(mount, Type.DRAGONFLY, "stock")

	_check(tuning.queue_upgrade(Path.STABILITY), "Dragonfly queues its first stability upgrade")
	tuning.advance_upgrades(tuning.upgrade_time(Path.STABILITY) * .5)
	_check_dragonfly_visibility(pieces, ranks)
	tuning.advance_upgrades(tuning.upgrade_time(Path.STABILITY))
	ranks[Path.STABILITY] = 1
	_check(tuning.upgrade_level(Path.STABILITY) == 1, "Dragonfly completes the first stability upgrade")
	_check_dragonfly_visibility(pieces, ranks)
	var mixed: Array[int] = [2, 1, 1, 4, 0]
	_dragonfly_upgrade_to(tuning, pieces, ranks, mixed)
	await _capture(mount, Type.DRAGONFLY, "mixed-standard")

	_check(tuning.queue_upgrade(Path.SPECIAL_AMMO), "Dragonfly queues its FRAG upgrade in a mixed configuration")
	tuning.advance_upgrades(tuning.upgrade_time(Path.SPECIAL_AMMO) * .5)
	_check_dragonfly_visibility(pieces, ranks)
	tuning.advance_upgrades(tuning.upgrade_time(Path.SPECIAL_AMMO))
	ranks[Path.SPECIAL_AMMO] = 1
	_check(tuning.upgrade_level(Path.SPECIAL_AMMO) == 1, "Dragonfly completes the FRAG upgrade")
	_check_dragonfly_visibility(pieces, ranks)
	var green_mark := false
	for cassette: MeshInstance3D in pieces.get("rank_frag_1", []):
		for surface in range(cassette.mesh.get_surface_count()):
			var finish := cassette.mesh.surface_get_material(surface) as StandardMaterial3D
			green_mark = green_mark or (finish != null and finish.emission_enabled
				and finish.albedo_color.g > .75 and finish.albedo_color.b < .5)
	_check(green_mark, "the FRAG cassette has its light green marking")
	mixed = [4, 5, 2, 4, 1]
	_dragonfly_upgrade_to(tuning, pieces, ranks, mixed)
	await _capture(mount, Type.DRAGONFLY, "mixed-frag")

	var full: Array[int] = [5, 5, 5, 5, 1]
	_dragonfly_upgrade_to(tuning, pieces, ranks, full)
	_check_dragonfly_motion(mount)
	await _capture(mount, Type.DRAGONFLY, "max")
	_check(is_equal_approx(tuning.damage(), 6.5), "Dragonfly upgrades preserve fixed shot damage")
	await _check_dragonfly_fire(mount)
	var upgraded := _geometry(mount)
	mount.destroy()
	_check(mount._wreck.is_visible_in_tree() and not mount._head.is_visible_in_tree()
		and not mount._base_model.is_visible_in_tree(), "the Dragonfly wreck replaces the moving assembly and base")
	_check(mount.site.repair(mount.max_hp) and mount._base_model.is_visible_in_tree()
		and not mount._wreck.is_visible_in_tree(), "repair through the original emplacement restores the Dragonfly")
	mount._refresh_visual()
	_check_dragonfly_visibility(pieces, ranks)
	_check(upgraded == _geometry(mount), "repair restores the fully upgraded Dragonfly geometry and FRAG cassette")
	print("TURRET T-3 | %d stock meshes | %d upgraded meshes | %d rank transitions" % [stock_meshes, upgraded.size(), ranks.reduce(func(sum: int, rank: int) -> int: return sum + rank, 0)])

func _dragonfly_upgrade_to(tuning: AsterTurretTuning, pieces: Dictionary[String, Array], ranks: Array[int], destination: Array[int]) -> void:
	for path in range(DRAGONFLY_BRANCHES.size()):
		while ranks[path] < destination[path]:
			ranks[path] += 1
			_check(tuning.apply_upgrade(path), "Dragonfly installs %s rank %d" % [DRAGONFLY_BRANCHES[path], ranks[path]])
			_check_dragonfly_visibility(pieces, ranks)

func _check_dragonfly_visibility(pieces: Dictionary[String, Array], ranks: Array[int]) -> void:
	var frag := ranks[Path.SPECIAL_AMMO]
	var expected := {"fixed": true, "rank_frag_0": frag == 0, "rank_frag_1": frag == 1}
	for path in range(DRAGONFLY_BRANCHES.size()):
		for rank in range(1, AsterTuning.MAX_LEVEL + 1):
			expected["up_%s_%d" % [DRAGONFLY_BRANCHES[path], rank]] = rank <= ranks[path]
	var errors: Array[String] = []
	for group: String in expected:
		if not pieces.has(group):
			errors.append(group + " is missing")
			continue
		for visual: MeshInstance3D in pieces[group]:
			if visual.is_visible_in_tree() != expected[group]:
				errors.append(String(visual.name))
	_check(errors.is_empty(), "Dragonfly visibility at %s: %s" % [ranks, errors])

func _check_dragonfly_motion(mount: AsterTurret) -> void:
	var wings: Array[Node3D] = []
	var lips: Array[Vector3] = []
	for side: float in [-1.0, 1.0]:
		var wing := mount._dragonfly_kit.muzzle(side, false).get_parent() as Node3D
		var name := ^"fixed_left" if side < 0.0 else ^"fixed_right"
		var shell := wing.get_node_or_null(name) as MeshInstance3D
		_check(shell != null and wing.get_parent() == mount._visual_carriage,
			"each Dragonfly gondola and its two bores have a common moving pivot")
		if shell == null:
			return
		wings.append(wing)
		var faces := shell.mesh.get_faces()
		var depth := shell.get_aabb().position.z
		var tip := AABB()
		var has_tip := false
		for vertex in faces:
			if vertex.z <= depth + .001:
				tip = tip.expand(vertex) if has_tip else AABB(vertex, Vector3.ZERO)
				has_tip = true
		var rings: Array[AABB] = [AABB(), AABB()]
		var has_ring: Array[bool] = [false, false]
		for vertex in faces:
			if vertex.z <= depth + .001:
				var row := int(vertex.y > tip.get_center().y)
				rings[row] = rings[row].expand(vertex) if has_ring[row] else AABB(vertex, Vector3.ZERO)
				has_ring[row] = true
		_check(has_ring[0] and has_ring[1], "each Dragonfly gondola has two vertical muzzle rings")
		for ring in rings:
			lips.append(shell.transform * ring.get_center())
	_check(wings[0] != wings[1] and mount._visual_carriage.get_parent() == mount._visual_elevation
		and mount._visual_elevation.get_parent() == mount._head, "both gondolas follow yaw, elevation and recoil")
	var previous_yaw := mount._head.rotation.y
	var previous_pitch := mount._elevation.rotation.x
	var previous_shots := mount.shots_fired
	var maximum_error := 0.0
	var muzzle_poses := 0
	for yaw: float in [0.0, PI * .5, PI, PI * 1.5]:
		mount._head.rotation.y = yaw
		for pitch: float in [-25.0, 0.0, 15.0, 35.0, 65.0, 75.0, 85.0, 90.0]:
			mount._set_elevation(deg_to_rad(pitch))
			for travel: float in [0.0, .058, .21]:
				mount._pose_recoil(mount._carriage, travel)
				mount._pose_recoil(mount._visual_carriage, travel)
				for shot in range(4):
					mount.shots_fired = shot
					var wing := 1 - shot % 2
					var expected := wings[wing].to_global(lips[2 * wing + shot / 2])
					var flash := mount._carriage.to_global(mount._visual_muzzle(1.0 if wing == 1 else -1.0))
					maximum_error = maxf(maximum_error, flash.distance_to(expected))
					muzzle_poses += 1
	_check(maximum_error < .004, "Dragonfly flash origins match all four visible bores, error %.4f m" % maximum_error)
	print("DRAGONFLY MOTION | %d muzzle poses | bore error %.4f m" % [muzzle_poses, maximum_error])
	mount._head.rotation.y = previous_yaw
	mount._set_elevation(previous_pitch)
	mount._pose_recoil(mount._carriage, mount._kick)
	mount._pose_recoil(mount._visual_carriage, mount._kick)
	mount.shots_fired = previous_shots

func _check_dragonfly_fire(mount: AsterTurret) -> void:
	var daylight: AsterDaylight = _game.daylight
	var storm := daylight.storm_strength
	daylight.storm_strength = 0.0
	var start_yaw := mount._head.rotation.y
	var start_pitch := mount._elevation.rotation.x
	var side := Vector3.UP.cross(mount.facing).normalized()
	var target := mount.global_position + mount.facing * 22.0 + side * 8.0 + Vector3.UP * 14.0
	var flyer: AsterBug = _game.assault.spawn_enemy(target, AsterBug.Kind.FLYER)
	_check(flyer != null, "spawned a flyer for the Dragonfly firing check")
	if flyer == null:
		daylight.storm_strength = storm
		return
	flyer.set_physics_process(false)
	flyer.hp = 10000.0
	for organ in flyer._organs:
		organ.max_hp = flyer.hp
		organ.hp = flyer.hp
	for turret: AsterTurret in _game.turrets:
		turret.rounds = 0
	mount.rounds = 12
	_game.assault.set_physics_process(false)
	_game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	_game.process_mode = Node.PROCESS_MODE_INHERIT
	var effects: AsterEffects = _game.effects
	var ballistics: AsterBallistics = _game.ballistics
	# A slow render frame must not recycle a 43 ms jet before inspection.
	effects.set_process(false)
	var shots := 0
	var flash_error := 0.0
	var ballistic_error := 0.0
	var valid_payload := true
	for frame in range(90):
		var pre_kick := maxf(0.0, mount._kick - 2.6 / Engine.physics_ticks_per_second)
		await physics_frame
		if mount.shots_fired == shots:
			continue
		var shot_side := 1.0 if shots % 2 == 0 else -1.0
		var upper := shots / 2 % 2 == 1
		var marker := mount._dragonfly_kit.muzzle(shot_side, upper)
		mount._pose_recoil(mount._carriage, pre_kick)
		mount._pose_recoil(mount._visual_carriage, pre_kick)
		var flash_origin := marker.global_position
		var count := mount.shots_fired
		mount.shots_fired = shots
		var round_origin := mount._carriage.to_global(mount._muzzle(shot_side))
		mount.shots_fired = count
		mount._pose_recoil(mount._carriage, mount._kick)
		mount._pose_recoil(mount._visual_carriage, mount._kick)
		var bullet: AsterBallistics.Round = ballistics._rounds.back()
		var slot := posmod(effects._next - 1, AsterEffects.COUNT)
		var flash := effects._gun_jets[slot]
		flash_error = maxf(flash_error, flash.global_position.distance_to(flash_origin))
		ballistic_error = maxf(ballistic_error, bullet.position.distance_to(round_origin))
		_check(mount._salvo.last_bore == [2, 0, 3, 1][shots % 4] and flash.visible and not effects._muzzles[slot].visible
			and -flash.global_basis.z.normalized().dot(bullet.direction) > .9999, "Dragonfly selects one jet for shot %d" % shots)
		var colors: PackedColorArray = flash.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		valid_payload = (valid_payload and bullet.source == mount and bullet.payload == AsterTurretTuning.Payload.FRAGMENTATION
			and is_equal_approx(bullet.damage, 6.5) and not colors.is_empty()
			and colors[0].to_html(false) == AsterTurretTuning.PAYLOAD_COLORS[bullet.payload].to_html(false))
		shots = mount.shots_fired
		if shots == 12:
			break
	_game.process_mode = Node.PROCESS_MODE_DISABLED
	effects._process(3.0)
	effects.set_process(true)
	daylight.storm_strength = storm
	_check(absf(angle_difference(start_yaw, mount._head.rotation.y)) > .1 and absf(start_pitch - mount._elevation.rotation.x) > .1,
		"Dragonfly yaws and elevates while tracking a flying beetle in the game scene")
	_check(shots == 12 and mount.rounds == 0 and valid_payload, "Dragonfly fires three full cycles with its FRAG tint and payload")
	_check(flash_error < .004, "Dragonfly jets originate on the visible muzzle markers")
	_check(ballistic_error < .004, "Dragonfly rounds originate at the pre-shot ballistic positions")
	print("DRAGONFLY FIRE | %d rounds | flash error %.4f m | ballistic origin error %.4f m" % [shots, flash_error, ballistic_error])

func _exercise_bulba(mount: AsterTurret) -> void:
	_check(mount._bulba_kit != null and mount.site.turret == mount and mount._base_model.get_parent() == mount
		and mount.global_position.is_equal_approx(mount.site.global_position), "Bulba sits on its original emplacement")
	if mount._bulba_kit == null:
		return
	var tuning := mount.tuning
	var pieces := _ranked_pieces(mount, "cluster")
	var stock := _geometry(mount)
	_check_bulba_visibility(tuning, pieces)
	_check_bulba_motion(mount)
	await _capture(mount, Type.BULBA, "stock")

	for target: Array in [[2, 1, 2, 4, 0, 1], [4, 2, 3, 4, 1, 2], [5, 5, 5, 5, 1, 2]]:
		for path in BULBA_BRANCHES.size():
			while tuning.upgrade_level(path) < target[path]:
				var rank := tuning.upgrade_level(path) + 1
				var label := "%s rank %d" % [BULBA_BRANCHES[path], rank]
				if (path == Bulba.BLAST_RADIUS and rank == 1) or path == Bulba.SPECIAL_AMMO:
					if not tuning.queue_upgrade(path):
						_check(false, "Bulba queues " + label)
						return
					var duration := tuning.upgrade_time(path)
					tuning.advance_upgrades(duration * .5)
					_check_bulba_visibility(tuning, pieces)
					tuning.advance_upgrades(duration)
				elif not tuning.apply_upgrade(path):
					_check(false, "Bulba installs " + label)
					return
				_check(tuning.upgrade_level(path) == rank, "Bulba installs " + label)
				_check_bulba_visibility(tuning, pieces)
		if target[Bulba.SALVO_SIZE] == 1:
			await _capture(mount, Type.BULBA, "mixed-standard")
		elif target[Bulba.SALVO_PAUSE] == 4:
			await _capture(mount, Type.BULBA, "mixed-cluster")

	var left := mount._visual_carriage.get_node_or_null(^"up_salvo_1_carriage") as MeshInstance3D
	var right := mount._visual_carriage.get_node_or_null(^"up_salvo_2_carriage") as MeshInstance3D
	_check(left != null and right != null and left.position.x + left.get_aabb().get_center().x > 0.0
		and right.position.x + right.get_aabb().get_center().x < 0.0, "Bulba adds the left block first and the right block second")
	var marking := false
	for cassette: MeshInstance3D in pieces.get("rank_cluster_1", []):
		for surface in range(cassette.mesh.get_surface_count()):
			var finish := cassette.mesh.surface_get_material(surface) as StandardMaterial3D
			marking = marking or (finish != null and "CLST" in finish.resource_name and finish.emission_enabled)
	_check(marking, "the cluster cassette has its emissive CLST marking")
	_check_bulba_motion(mount)
	await _capture(mount, Type.BULBA, "max")
	_check(is_equal_approx(tuning.damage(), 79.0), "Bulba upgrades preserve fixed shot damage")
	await _check_bulba_fire(mount)
	_check(mount.charge._skins[0].piece.is_visible_in_tree(), "last launched port is still hot")
	# The heat overlay is transient. Compare hardware independently of its temperature.
	mount.set_fire_fx_visible(false)
	var upgraded := _geometry(mount)
	_check(tuning.apply_upgrade(Bulba.AIR_MISSILES) and mount.air_pod and upgraded == _geometry(mount),
		"air ammunition uses the existing twelve ports and keeps the cluster cassette")
	mount.damage(mount.max_hp * .25, mount.max_hp)
	var panel := mount._defense._panels[0]
	_check(panel.is_visible_in_tree() and panel.mesh != null and panel.mesh.get_surface_count() > 0,
		"damaged Bulba displays the impact on its bearing")
	var damaged := _geometry(mount)
	if panel.mesh:
		damaged.erase(panel.mesh.resource_name + "/" + String(panel.name))
	_check(is_equal_approx(mount.hp, mount.max_hp * .75) and upgraded == damaged,
		"damage leaves Bulba's intact assembly and installed parts visible")
	mount.set_fire_fx_visible(true)
	mount.damage(mount.max_hp * 2.0, mount.max_hp)
	_check(mount.charge.last_bore == -1 and not mount.charge._skins[0].piece.visible
		and not mount.charge._skins[1].piece.visible, "destroyed Bulba cools both blocks")
	_check(mount._wreck.is_visible_in_tree() and not mount._head.is_visible_in_tree()
		and not mount._base_model.is_visible_in_tree(), "Bulba wreck replaces the moving assembly and base")
	_check(mount.site.repair(mount.max_hp) and mount._base_model.is_visible_in_tree()
		and not mount._wreck.is_visible_in_tree(), "repair through the original emplacement restores Bulba")
	mount._refresh_visual()
	_check_bulba_visibility(tuning, pieces)
	_check(upgraded == _geometry(mount), "repair restores the fully upgraded assembly and CLST cassette")
	print("TURRET T-4 | %d stock meshes | %d upgraded meshes | 24 rank transitions" % [stock.size(), upgraded.size()])

func _check_bulba_visibility(tuning: AsterTurretTuning, pieces: Dictionary[String, Array]) -> void:
	var ranks: Array[int] = []
	var expected := {"fixed": true}
	for path in BULBA_BRANCHES.size():
		var rank := tuning.upgrade_level(path)
		ranks.append(rank)
		if path == Bulba.SPECIAL_AMMO:
			expected["rank_cluster_0"] = rank == 0
			expected["rank_cluster_1"] = rank == 1
		else:
			for index in range(1, tuning.level_cap(path) + 1):
				expected["up_%s_%d" % [BULBA_BRANCHES[path], index]] = index <= rank
	var errors: Array[String] = []
	for group: String in expected:
		if not pieces.has(group):
			errors.append(group + " is missing")
			continue
		for visual: MeshInstance3D in pieces[group]:
			if visual.is_visible_in_tree() != expected[group]:
				errors.append(String(visual.name))
	var size := 6. if tuning.dual_launch() else 3.0 + ranks[Bulba.SALVO_SIZE]
	_check(errors.is_empty() and tuning.stat(Bulba.SALVO_SIZE) == size,
		"Bulba visibility and salvo size at %s: %s" % [ranks, errors])

func _bulba_rim_centers(mount: AsterTurret, markers: Array[Marker3D]) -> Array[Vector3]:
	var carriage := mount._visual_carriage
	var vertices := PackedVector3Array()
	for piece: MeshInstance3D in carriage.find_children("*", "MeshInstance3D", true, false):
		if not piece.is_visible_in_tree():
			continue
		var transform := carriage.global_transform.affine_inverse() * piece.global_transform
		for surface in range(piece.mesh.get_surface_count()):
			var finish := piece.mesh.surface_get_material(surface)
			if finish == null or "Сатинированный сплав" not in finish.resource_name:
				continue
			for vertex: Vector3 in piece.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
				vertices.append(transform * vertex)
	var centres: Array[Vector3] = []
	var radius := markers[0].position.distance_to(markers[2].position) * .49
	for marker in markers:
		var center := marker.position
		var vertices_near_rim := PackedVector3Array()
		var front := INF
		for vertex in vertices:
			if Vector2(vertex.x - center.x, vertex.y - center.y).length() < radius and absf(vertex.z - center.z) < .02:
				vertices_near_rim.append(vertex)
				front = minf(front, vertex.z)
		var low := Vector3(INF, INF, front)
		var high := Vector3(-INF, -INF, front)
		for vertex in vertices_near_rim:
			if vertex.z <= front + .001:
				low.x = minf(low.x, vertex.x)
				low.y = minf(low.y, vertex.y)
				high.x = maxf(high.x, vertex.x)
				high.y = maxf(high.y, vertex.y)
		if vertices_near_rim.is_empty():
			return []
		centres.append((low + high) * .5)
	return centres

func _check_bulba_motion(mount: AsterTurret) -> void:
	var markers: Array[Marker3D] = []
	var carriage := mount._visual_carriage
	for shot in range(12):
		var side := 1.0 if shot % 2 == 0 else -1.0
		var marker := mount._bulba_kit.muzzle(side, shot / 2)
		if marker != null and marker.get_parent() == carriage and marker not in markers:
			markers.append(marker)
	_check(markers.size() == 12 and carriage.get_parent() == mount._visual_elevation
		and mount._visual_elevation.get_parent() == mount._head, "Bulba has twelve individual muzzle markers on its pitching carriage")
	if markers.size() != 12:
		return
	var rims := _bulba_rim_centers(mount, markers)
	_check(rims.size() == 12, "both Bulba cassettes have six open rims at the muzzle plane")
	if rims.size() != 12:
		return
	var previous_yaw := mount._head.rotation.y
	var previous_pitch := mount._elevation.rotation.x
	var previous_shots := mount.shots_fired
	var maximum_error := 0.0
	var poses := 0
	var body := mount._bulba_kit.fixed_carriage
	var vertices := PackedVector3Array()
	for surface in body.mesh.get_surface_count():
		vertices.append_array(body.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX])
	var clearance := INF
	for degrees in range(int(AsterBulbaKit.REST_DEGREES), 71):
		mount._set_elevation(deg_to_rad(degrees))
		mount._pose_recoil(carriage, .21)
		var relative := mount._base_model.global_transform.affine_inverse() * body.global_transform
		var top := mount._base_model.get_aabb().end.y
		for vertex in vertices:
			clearance = minf(clearance, (relative * vertex).y - top)
	_check(clearance > .005 and clearance < INF, "Bulba clears the base through full pitch and recoil by %.4f m" % clearance)
	for yaw: float in [0.0, PI * .5, PI, PI * 1.5]:
		mount._head.rotation.y = yaw
		for pitch: float in [19.0, 30.0, 45.0, 56.0, 60.0, 65.0, 70.0]:
			mount._set_elevation(deg_to_rad(pitch))
			for travel: float in [0.0, .13, .21]:
				mount._pose_recoil(mount._carriage, travel)
				mount._pose_recoil(carriage, travel)
				for shot in range(rims.size()):
					mount.shots_fired = shot
					var side := 1.0 if shot % 2 == 0 else -1.0
					var flash := mount._carriage.to_global(mount._visual_muzzle(side))
					maximum_error = maxf(maximum_error, flash.distance_to(carriage.to_global(rims[shot])))
					poses += 1
	_check(maximum_error < .004, "Bulba flash origins match all twelve visible rims, error %.4f m" % maximum_error)
	print("BULBA MOTION | %d muzzle poses | rim error %.4f m" % [poses, maximum_error])
	mount._head.rotation.y = previous_yaw
	mount._set_elevation(previous_pitch)
	mount._pose_recoil(mount._carriage, mount._kick)
	mount._pose_recoil(carriage, mount._kick)
	mount.shots_fired = previous_shots

func _check_bulba_fire(mount: AsterTurret) -> void:
	var daylight: AsterDaylight = _game.daylight
	var storm := daylight.storm_strength
	daylight.storm_strength = 0.0
	var start_yaw := mount._head.rotation.y
	var start_pitch := mount._elevation.rotation.x
	var start_visual_pitch := mount._visual_elevation.rotation.x
	var x := mount.global_position.x - 22.0
	var z := AsterTerrain.FRONT_APPROACH_Z + 66.0
	var target: AsterBug = _game.assault.spawn_enemy(Vector3(x, AsterTerrain.surface_height(x, z), z))
	target.set_physics_process(false)
	target.hp = 10000.0
	for turret: AsterTurret in _game.turrets:
		turret.rounds = 0
	mount.rounds = 7
	var pause := mount.tuning.stat(Bulba.SALVO_PAUSE)
	_game.assault.set_physics_process(false)
	_game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	_game.process_mode = Node.PROCESS_MODE_INHERIT
	var shots := 0
	var flash_error := 0.0
	var ballistic_error := 0.0
	var valid_payload := true
	var complete_salvo := false
	var first_salvo_end := -1
	var second_salvo_start := -1
	var returned := false
	var max_step := 0.
	for frame in range(960):
		var pre_kick := maxf(0.0, mount._kick - 2.6 / Engine.physics_ticks_per_second)
		var pitch := mount._visual_elevation.rotation.x
		await physics_frame
		max_step = maxf(max_step, absf(pitch - mount._visual_elevation.rotation.x))
		if shots == 5 and is_equal_approx(mount._visual_elevation.rotation.x, start_visual_pitch):
			returned = true
		if mount.shots_fired == shots:
			continue
		var side := 1.0 if shots % 2 == 0 else -1.0
		var cell := (shots / 2) % 6
		var marker := mount._bulba_kit.muzzle(side, cell)
		mount._pose_recoil(mount._visual_carriage, pre_kick)
		var visual_origin := marker.global_position
		mount._pose_recoil(mount._visual_carriage, mount._kick)
		var rocket: AsterBallistics.Round = _game.ballistics._rounds.back()
		var effects: AsterEffects = _game.effects
		var flash := effects._gun_jets[posmod(effects._next - 1, AsterEffects.COUNT)]
		_check(flash.visible and mount.charge.last_bore == shots % 12 and rocket.fx03
			and flash.global_basis.z.normalized().dot(marker.global_basis.z.normalized()) > .9999
			and rocket.marker_point.distance_to(visual_origin) < .004, "Bulba snapshots the selected port and heats it")
		flash_error = maxf(flash_error, flash.global_position.distance_to(visual_origin))
		ballistic_error = maxf(ballistic_error, rocket.position.distance_to(visual_origin))
		var launch := rocket.initial_velocity.normalized()
		_check(rocket.launch == rocket.marker_point and launch.dot(-marker.global_basis.z.normalized()) > .999999
			and launch.y >= sin(AsterBulbaKit.MIN_PITCH) - .00001 and launch.y <= sin(AsterBulbaKit.MAX_PITCH) + .00001,
			"Bulba starts on the elevated tube axis")
		valid_payload = valid_payload and rocket.source == mount and rocket.payload == AsterTurretTuning.Payload.CLUSTER \
			and is_equal_approx(rocket.blast_radius, mount.tuning.rocket_radius())
		shots = mount.shots_fired
		if shots == 5:
			complete_salvo = mount.rounds == 2 and is_equal_approx(mount._shot_timer, pause)
			first_salvo_end = frame
		elif shots == 6:
			second_salvo_start = frame
		elif shots == 7:
			break
	_game.process_mode = Node.PROCESS_MODE_DISABLED
	daylight.storm_strength = storm
	var yaw_change := absf(angle_difference(start_yaw, mount._head.rotation.y))
	var pitch_change := absf(start_pitch - mount._elevation.rotation.x)
	var visual_pitch_change := absf(start_visual_pitch - mount._visual_elevation.rotation.x)
	_check(yaw_change > .1 and pitch_change > .025 and visual_pitch_change > .005,
		"Bulba yaws and elevates while tracking a ground target in the game scene")
	_check(complete_salvo and shots == 7 and mount.rounds == 0 and valid_payload
		and second_salvo_start - first_salvo_end >= floori(pause * Engine.physics_ticks_per_second),
		"Bulba fires a complete five-rocket salvo and a partial two-rocket salvo with the post-launch pause")
	_check(returned and max_step <= _game.balance.turret_turn_speed * .68 / Engine.physics_ticks_per_second + .00001,
		"Bulba raises smoothly, lowers between salvos and slews at the mount rate")
	_check(flash_error < .004 and ballistic_error < .004, "live Bulba flashes and rockets share the physical rim")
	print("BULBA FIRE | %d rounds | yaw %.1f° | pitch %.1f° | visual pitch %.1f° | flash error %.4f m | ballistic origin error %.4f m" %
		[shots, rad_to_deg(yaw_change), rad_to_deg(pitch_change), rad_to_deg(visual_pitch_change), flash_error, ballistic_error])
	target.queue_free()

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
	for degrees in [-25.0, 0.0, 35.0]:
		mount._set_elevation(deg_to_rad(degrees))
		for side: float in [-1.0, 1.0]:
			var barrel := left if side < 0 else right
			var depth := barrel.get_aabb().position.z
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
	_game.daylight.set_clock(388.0 if _night else AsterDaylight.LIGHT_NIGHT_LENGTH * 0.5)
	if kind == Type.STINGER:
		await _capture_stinger(mount, state)
		return
	if kind == Type.DRAGONFLY:
		await _capture_dragonfly(mount, state)
		return
	if kind == Type.BULBA:
		await _capture_bulba(mount, state)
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
	_game.daylight.set_clock(388.0 if _night else AsterDaylight.LIGHT_NIGHT_LENGTH * 0.5)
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

func _capture_dragonfly(mount: AsterTurret, state: String) -> void:
	var facing := mount.facing
	var side := Vector3.UP.cross(facing).normalized()
	var center := mount.global_position + Vector3.UP * 1.06 + facing * .26
	var cameras := {
		"front": facing * 4.65 + Vector3.UP * 1.65,
		"three-quarter": facing * 3.40 + side * 3.45 + Vector3.UP * 1.92,
		"rear": facing * -4.18 + side * .66 + Vector3.UP * 1.63,
	}
	for view: String in cameras:
		_camera.look_at_from_position(center + cameras[view], center)
		await _save_capture("t3-%s-%s.png" % [state, view])

func _capture_bulba(mount: AsterTurret, state: String) -> void:
	var facing := mount.facing
	var side := Vector3.UP.cross(facing).normalized()
	var center := mount.global_position + Vector3.UP * .80
	var cameras := {
		"front": facing * 4.0 + Vector3.UP * 1.67,
		"three-quarter": facing * 2.98 + side * 3.02 + Vector3.UP * 1.88,
		"rear": facing * -3.76 + side * .24 + Vector3.UP * 1.65,
	}
	var prior_fov := _camera.fov
	_camera.fov = 36.0
	for view: String in cameras:
		if state.begins_with("mixed") and view == "front":
			continue
		_camera.look_at_from_position(center + cameras[view], center)
		await _save_capture("t4-%s-%s.png" % [state, view])
	_camera.fov = prior_fov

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
