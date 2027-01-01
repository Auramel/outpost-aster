class_name AsterStructure
extends Node3D

signal destroyed(structure: AsterStructure)
signal foundation_ready

const Fortification = AsterFortificationTuning.Kind

const WALL_SCALE := 2.0
const OUTWORK_HEIGHT := 3.18
const WALL_HEIGHT := OUTWORK_HEIGHT * WALL_SCALE
const WALL_LENGTH := 4.0
const WALL_DEPTH := 3.70
const OUTER_FACE := 0.39
const CONTACT_MARGIN := 0.58
const WALL_CENTER := OUTER_FACE - WALL_DEPTH * 0.5
const INSIDE_CLEARANCE := WALL_DEPTH - OUTER_FACE + 0.74
const GATE_PANEL_DEPTH := 0.182
const GATE_TRAVEL_TIME := 1.10
const TURRET_BAY_Z := -.70
const OUTWORK_PLINTH := .31
const STINGER_DECK := Vector3(0, WALL_HEIGHT, 0.53)
const FIRING_BAY_DROP := 0.30
const CORE_HALF := Vector3(2.47, 0.0, 0.48)
const CORE_HEIGHT := 4.10

var title: String
var hp: float
var max_hp: float
var is_core: bool
var is_gate := false
var gate_open := false
var _auto_close_left := 0.0
var restoring := false
var blocking := true
var outward := Vector3.ZERO
var ceiling := WALL_HEIGHT
var is_outwork := false
var mounted_turrets: Array[AsterTurret] = []
var turret_bay_cover: StaticBody3D
var authored_section := ""
var authored_bounds := AABB()
var _balance: AsterBalance
var _solid: CollisionObject3D
var _repair_volumes: Array[PhysicsShapeQueryParameters3D] = []
var _repair_hulls: Array[PackedVector3Array] = []
var _body_visual := Node3D.new()
var _damage_visual := Node3D.new()
var _damage_stages: Array[Node3D] = []
var damage_stage := 0
var _rubble := Node3D.new()
var _cover_bodies: Array[CollisionObject3D] = []
var _cover := Node3D.new()
var _gate_leaves: Array[AnimatableBody3D] = []
var _gate_leaf_width := 0.0
var _gate_leaf_depth := 0.0
var _gate_fraction := 0.0
var _gate_motion := 0.0
var _cladding: Array[MeshInstance3D] = []
var _defense := preload("res://scripts/defense_kit.gd").new()
var _fortification: AsterFortificationTuning
var _fortification_kind: AsterFortificationTuning.Kind


func setup(settings: AsterBalance, label: String, direction: Vector3 = Vector3.ZERO, gate: bool = false, turret_bay: bool = false, firing_bay: bool = false, outwork := false) -> void:
	_balance = settings
	title = label
	outward = direction
	is_core = direction == Vector3.ZERO
	is_gate = gate
	is_outwork = outwork
	if is_outwork and authored_section.is_empty():
		ceiling = OUTWORK_HEIGHT
	max_hp = settings.core_hp if is_core else settings.wall_hp
	hp = max_hp
	add_child(_body_visual)
	add_child(_damage_visual)
	add_child(_rubble)
	add_child(_cover)
	if is_core:
		_build_core()
	elif is_gate:
		_build_gate()
	else:
		_build_wall()
	_damage_stages = AsterWallDamage.build(_damage_visual, is_gate or is_core, is_gate or not authored_section.is_empty())
	if not is_core:
		_damage_visual.scale.y = ceiling / OUTWORK_HEIGHT
	if authored_section.is_empty() and not is_core and not is_gate:
		_build_parapet(turret_bay, firing_bay)
		if is_outwork:
			AsterModels.refinish_perimeter(_cladding.front())
		else:
			for mesh in _cladding:
				AsterModels.refinish_perimeter(mesh)
			_build_lanterns()
	_refresh()

func setup_fortification(profile: AsterFortificationTuning) -> void:
	_fortification = profile
	_fortification_kind = Fortification.CORE if is_core else Fortification.GATE if is_gate else Fortification.WALL
	_defense.install_wall(self, profile, _fortification_kind)
	profile.upgraded.connect(_upgrade_fortification)
	profile.visual_rank_changed.connect(_show_fortification)

func _upgrade_fortification(path: int, level: int) -> void:
	if path == AsterFortificationTuning.branch(_fortification_kind, AsterFortificationTuning.Path.HP):
		var field := AsterFortificationTuning.Path.HP
		var increase := _fortification.stat_for(_fortification_kind, field, level) - _fortification.stat_for(_fortification_kind, field, level - 1)
		max_hp += increase
		if hp > 0.0 and not restoring:
			hp += increase
	_refresh()

func _show_fortification(path: int, _rank: float) -> void:
	var armor_path := AsterFortificationTuning.branch(_fortification_kind, AsterFortificationTuning.Path.ARMOR)
	var hp_path := AsterFortificationTuning.branch(_fortification_kind, AsterFortificationTuning.Path.HP)
	if path != armor_path and path != hp_path:
		return
	var armor := _fortification.visual_rank(armor_path) / AsterTuning.MAX_LEVEL
	var strength := _fortification.visual_rank(hp_path) / AsterTuning.MAX_LEVEL
	for mesh in _cladding:
		if is_gate or not authored_section.is_empty():
			mesh.set_instance_shader_parameter(&"reinforcement", Vector2(strength, armor))
			continue
		for surface in range(mesh.mesh.get_surface_count()):
			var base := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if base == null or base.resource_name not in ["BunkerArmor", "BunkerRim", "armor", "rim"]:
				continue
			var finish := mesh.get_surface_override_material(surface) as StandardMaterial3D
			if finish == null:
				finish = base.duplicate() as StandardMaterial3D
				mesh.set_surface_override_material(surface, finish)
			finish.albedo_color = base.albedo_color.lerp(Color("#879bb2"), strength * 0.50)
			finish.metallic = lerpf(base.metallic, 0.85, armor)
			finish.roughness = lerpf(base.roughness, 0.50, armor)

func _build_lanterns() -> void:
	for side: float in [-1, 1]:
		var face := (0.51 if side > 0 else -3.45) if not is_gate else (0.60 if side > 0 else -3.4)
		var at := Vector3(-1.72 if is_gate else 0.0, 2.80 * WALL_SCALE, face)
		AsterTerrain.floodlight(_body_visual if not is_gate else self, at, Vector3.BACK * side, at + Vector3(0, -2.4, side * 3.9), 2.65, 13.0, 50.0, 0.51)

func _build_wall() -> void:
	if not authored_section.is_empty():
		_build_authored_section()
		return
	var size := Vector3(WALL_LENGTH + 0.025, ceiling, WALL_DEPTH)
	_solid = AsterArt.collider(self, size, Vector3(0, ceiling * 0.5, WALL_CENTER), AsterArt.SOLID, self)
	AsterArt.collider(self, Vector3(3.91, 0.40, WALL_DEPTH + 0.24), Vector3(0, 0.27, WALL_CENTER), AsterArt.TARGET, self, true)
	_cladding.append(AsterModels.attach(_body_visual, &"wall", Vector3.ZERO, Vector3(1, ceiling / OUTWORK_HEIGHT, 1)))
	AsterModels.attach(_rubble, &"breach", Vector3(0, 0, WALL_CENTER), Vector3(1.0, 1.0, 3.6))
	AsterArt.box(self, Vector3(3.96, 0.095, WALL_DEPTH + 0.15), Vector3(0, 0.044, WALL_CENTER), AsterArt.DARK)

func _build_authored_section() -> void:
	var shell := AsterCanyonFortress.add_section(_body_visual, authored_section)
	_cladding.append(shell)
	var bounds := shell.global_transform * shell.get_aabb()
	authored_bounds = AABB(to_local(bounds.position), bounds.size)
	_solid = AsterCanyonFortress.add_collision(self, authored_section, &"concrete", self)
	var contact_size := Vector3(authored_bounds.size.x, .46, .52)
	AsterArt.collider(self, contact_size, Vector3(authored_bounds.get_center().x, .34, -.22), AsterArt.TARGET, self, true)
	if not is_core:
		AsterModels.attach(_rubble, &"breach", Vector3.ZERO,
			Vector3(minf(authored_bounds.size.x / WALL_LENGTH, 2.3), .8, 1.6))

func _build_gate() -> void:
	# The liners and lintels leave with the broken pair, not when it opens.
	var key := "OuterGateFrame" if is_outwork else "InnerGateFrame"
	var frame := get_parent().get_node_or_null("RedCanyonFortress/" + key) as MeshInstance3D
	if frame:
		frame.reparent(_body_visual)
		_solid = AsterCanyonFortress.add_collision(_cover, key, &"metal")
		_cover_bodies.append(_solid)
	for side: float in [-1, 1]:
		var leaf := AnimatableBody3D.new()
		leaf.sync_to_physics = false
		leaf.collision_layer = AsterArt.SOLID
		leaf.collision_mask = 0
		leaf.set_meta(&"target", self)
		_body_visual.add_child(leaf)
		var panel := AsterCanyonEntry.panel(leaf, side, is_outwork)
		_cladding.append(panel)
		# The source stores each leaf in its pocket. Shift it by one width
		# to close the aperture, then use that same distance for animation.
		var bounds := panel.transform * panel.get_aabb()
		panel.position.x -= side * bounds.size.x
		bounds.position.x -= side * bounds.size.x
		var shape := BoxShape3D.new()
		shape.size = bounds.size
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.position = bounds.get_center()
		leaf.add_child(collision)
		_gate_leaves.append(leaf)
		_gate_leaf_width = bounds.size.x
		_gate_leaf_depth = bounds.size.z
		ceiling = bounds.end.y
	AsterArt.collider(self, Vector3(_gate_leaf_width * 2.0, 0.40, 0.92), Vector3(0, 0.21, 0), AsterArt.TARGET, self, true)
	AsterModels.attach(_rubble, &"breach", Vector3.ZERO, Vector3(_gate_leaf_width * 2.0 / WALL_LENGTH, 1, 1))


func _build_parapet(turret_bay: bool, firing_bay: bool) -> void:
	if firing_bay:
		var floor_y := ceiling - FIRING_BAY_DROP
		var bay := AsterModels.attach(_cover, &"firing_bay", Vector3.UP * floor_y)
		_cladding.append(bay)
		_register_cover(bay, &"metal")
		_add_platform_sides(floor_y, 1.75, .94, .29)
		return
	if is_outwork:
		_build_outwork_bay()
		return
	var cover := AsterModels.attach(_cover, &"parapet_wings" if turret_bay else &"parapet_wall",
		Vector3(0, ceiling, OUTER_FACE - 0.11))
	_cladding.append(cover)
	_register_cover(cover)
	if not turret_bay:
		return
	var deck := AsterModels.attach(_cover, &"turret_platform", STINGER_DECK)
	_cladding.append(deck)
	_register_cover(deck, &"metal")
	var front_z := 2.16 if is_gate else 2.08
	var front := AsterModels.attach(_cover, &"parapet_wall", Vector3(0, ceiling, front_z),
		Vector3(.90, .34 if is_gate else .46, .31 if is_gate else .52))
	_cladding.append(front)
	turret_bay_cover = _register_cover(front)
	_add_platform_sides(ceiling, 1.66, 1.47, .34)

func _add_platform_sides(floor_y: float, edge: float, center_z: float, length_scale: float) -> void:
	for side: float in [-1.0, 1.0]:
		var rail := AsterModels.attach(_cover, &"parapet_wall", Vector3(side * edge, floor_y, center_z),
			Vector3(length_scale, .37, .50))
		rail.rotation.y = side * PI * .5
		_cladding.append(rail)
		_register_cover(rail)

func _build_outwork_bay() -> void:
	var plinth := AsterModels.attach(_cover, &"stinger_base", Vector3(0, ceiling, TURRET_BAY_Z),
		Vector3(.86, OUTWORK_PLINTH / .64, .86))
	_cladding.append(plinth)
	_register_cover(plinth, &"metal")


func add_outwork_bearing(at: Vector3) -> void:
	var bearing := AsterCanyonFortress.add_post(_cover, "OutworkBearing", at)
	_cladding.append(bearing)
	_register_cover(bearing, &"metal")

func _register_cover(mesh: MeshInstance3D, surface := &"concrete") -> StaticBody3D:
	var solid := AsterTerrain._rock_collision(mesh, AsterArt.SOLID, surface)
	solid.set_meta(&"target", self)
	solid.set_meta(&"wall_cover", mesh)
	_cover_bodies.append(solid)
	return solid

func _build_core() -> void:
	ceiling = CORE_HEIGHT
	if not authored_section.is_empty():
		_build_authored_section()
		return
	var size := Vector3(CORE_HALF.x * 2.0, ceiling, CORE_HALF.z * 2.0)
	_solid = AsterArt.collider(self, size, Vector3.UP * ceiling * 0.5, AsterArt.SOLID, self)
	AsterModels.attach(self, &"gate_frame", Vector3.ZERO, Vector3(1.40, 1.31, 1.0))
	_cladding.append(AsterModels.attach(_body_visual, &"gate_panels", Vector3.ZERO, Vector3(1.40, 1.32, 1.0)))
	AsterModels.attach(_rubble, &"breach", Vector3.ZERO, Vector3(1.40, 1.1, 1.15))
	_damage_visual.scale = Vector3(1.4, 1.32, 1.0)
	for side: float in [-1.0, 1.0]:
		AsterArt.box(self, Vector3(0.105, 0.48, 0.04), Vector3(side * 2.62, 2.62, 0.61), AsterArt.AMBER, true)

func closest_point(point: Vector3) -> Vector3:
	var local := to_local(point)
	if not authored_section.is_empty():
		return to_global(local.clamp(authored_bounds.position, authored_bounds.end))
	var half_width := CORE_HALF.x if is_core else (_gate_leaf_width if is_gate else WALL_LENGTH * 0.5)
	var half_depth := CORE_HALF.z if is_core else (_gate_leaf_depth if is_gate else WALL_DEPTH) * 0.5
	var center := 0.0 if is_gate or is_core else WALL_CENTER
	return to_global(Vector3(clampf(local.x, -half_width, half_width), clampf(local.y, 0.0, ceiling),
		clampf(local.z, center - half_depth, center + half_depth)))

func armor_rating() -> float:
	return _fortification.stat_for(_fortification_kind, AsterFortificationTuning.Path.ARMOR)

func damage(amount: float, penetration := 0.0) -> void:
	if hp <= 0.0 or amount <= 0.0:
		return
	var armor := armor_rating()
	hp = maxf(0.0, hp - AsterDamage.after_armor(amount, armor, penetration))
	if hp == 0.0:
		restoring = not is_core
		gate_open = false
		_gate_motion = 0.0
		_gate_fraction = 0.0
		_set_blocking(false)
		for turret in mounted_turrets:
			turret.destroy()
		destroyed.emit(self)
	_refresh()

func repair(amount: float) -> bool:
	if hp >= max_hp or (is_core and hp <= 0.0):
		return false
	hp = minf(max_hp, hp + amount)
	if hp == max_hp:
		restoring = false
	_refresh()
	return true

func nearest_turret(point: Vector3) -> AsterTurret:
	var nearest: AsterTurret
	var distance := INF
	for turret in mounted_turrets:
		if turret.hp <= 0.0:
			continue
		var candidate := point.distance_squared_to(turret.global_position)
		if candidate < distance or (candidate == distance and turret.site.ordinal < nearest.site.ordinal):
			nearest = turret
			distance = candidate
	return nearest

func supports_turret() -> bool:
	return (blocking or (is_gate and (gate_open or _gate_motion != 0.0))) and hp >= max_hp * _balance.turret_foundation_fraction

func tick(delta: float) -> bool:
	if is_gate and _gate_motion != 0.0:
		if _gate_motion < 0.0 and not _volume_clear():
			_gate_motion = 1.0
		_gate_fraction = clampf(_gate_fraction + _gate_motion * delta / GATE_TRAVEL_TIME, 0.0, 1.0)
		_place_gate_leaves()
		if _gate_fraction == 0.0 or _gate_fraction == 1.0:
			gate_open = _gate_fraction == 1.0
			_auto_close_left = _balance.gate_auto_close_delay if gate_open else 0.0
			_gate_motion = 0.0
			_set_blocking(not gate_open)
			_refresh()
	elif gate_open:
		_auto_close_left = maxf(0.0, _auto_close_left - delta)
		if _auto_close_left == 0.0:
			return toggle_gate()
	elif not is_core and not gate_open and not blocking and hp >= max_hp * _balance.wall_collision_fraction and _volume_clear():
		if is_gate:
			_place_gate_leaves()
		_set_blocking(true)
		_refresh()
	return false

func _place_gate_leaves() -> void:
	var slide := smoothstep(0.0, 1.0, _gate_fraction)
	for index in range(_gate_leaves.size()):
		var side := -1.0 if index == 0 else 1.0
		_gate_leaves[index].position = Vector3.RIGHT * side * slide * _gate_leaf_width

# The collision mesh is a shell. An actor can fit entirely inside a fallen
# outwork without touching any triangle. Fill the connected foundation pieces
# separately so the raked wall leaves room for the repair robot underneath.
func _prepare_repair_volumes() -> void:
	var collider := _solid.get_child(0) as CollisionShape3D
	var faces := (collider.shape as ConcavePolygonShape3D).get_faces()
	var neighbors := {}
	for i in range(0, faces.size(), 3):
		neighbors.get_or_add(faces[i], []).append(faces[i + 1])
		neighbors.get_or_add(faces[i + 1], []).append(faces[i + 2])
		neighbors.get_or_add(faces[i + 2], []).append(faces[i])
	var upper := PackedVector3Array()
	for start: Vector3 in neighbors.keys():
		if not neighbors.has(start):
			continue
		var piece := PackedVector3Array()
		var frontier: Array[Vector3] = [start]
		var bottom := start.y
		while not frontier.is_empty():
			var point: Vector3 = frontier.pop_back()
			if not neighbors.has(point):
				continue
			frontier.append_array(neighbors[point])
			neighbors.erase(point)
			piece.append(point)
			bottom = minf(bottom, point.y)
		# Group raised trim and parapets above head height into a single query.
		if bottom >= 2.0:
			upper.append_array(piece)
		else:
			_add_repair_volume(piece, collider.global_transform)
	if not upper.is_empty():
		_add_repair_volume(upper, collider.global_transform)

func _add_repair_volume(points: PackedVector3Array, pose: Transform3D) -> void:
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = hull
	query.transform = pose
	query.collision_mask = AsterArt.PLAYER | AsterArt.ENEMY | AsterArt.ENGINEER | AsterArt.CREW
	_repair_volumes.append(query)

func _frame_clear() -> bool:
	# Preserve the free space in front of the centre for the repairer.
	# Group each jamb separately from the beams across the opening.
	if _repair_volumes.is_empty():
		var collider := _solid.get_child(0) as CollisionShape3D
		var faces := (collider.shape as ConcavePolygonShape3D).get_faces()
		var groups: Array[Dictionary] = [{}, {}, {}]
		for i in range(0, faces.size(), 3):
			var top := minf(faces[i].y, minf(faces[i+1].y, faces[i+2].y)) > 3.
			var side := 0 if faces[i].x < 0 else 1
			var group := groups[2 if top else side]
			for vertex in range(i, i + 3):
				group[faces[vertex]] = true
		for group in groups:
			var points := PackedVector3Array(group.keys())
			_add_repair_volume(points, collider.global_transform)
			_repair_hulls.append(collider.global_transform * points)
	var world := get_world_3d()
	for query in _repair_volumes:
		if not world.direct_space_state.intersect_shape(query, 1).is_empty():
			return false
	if world.has_meta(&"swarm_routes"):
		var swarm: AsterSwarmMarch = world.get_meta(&"swarm_routes").get_ref()
		if swarm != null and not swarm.route_clear(global_transform, Vector3.ZERO, 0., outward, 0., _repair_hulls):
			return false
	return true

func _volume_clear() -> bool:
	if not authored_section.is_empty():
		if _repair_volumes.is_empty():
			_prepare_repair_volumes()
		var space := get_world_3d().direct_space_state
		for query in _repair_volumes:
			if not space.intersect_shape(query, 1).is_empty():
				return false
	var world := get_world_3d()
	if world.has_meta(&"swarm_routes"):
		var swarm: AsterSwarmMarch = world.get_meta(&"swarm_routes").get_ref()
		if swarm != null:
			if _repair_hulls.is_empty():
				for query in _repair_volumes:
					_repair_hulls.append(query.transform * (query.shape as ConvexPolygonShape3D).points)
			var extents := Vector3(_gate_leaf_width + .55 if is_gate else 2.53, ceiling + .04,
				(_gate_leaf_depth if is_gate else WALL_DEPTH) * .5 + CONTACT_MARGIN)
			if not swarm.route_clear(global_transform, extents, 0. if is_gate else WALL_CENTER, outward,
					OUTER_FACE + CONTACT_MARGIN, [] if is_gate else _repair_hulls):
				return false
	# Preserve the existing safety clearance at the combat contact and gates.
	for actor: Node3D in get_tree().get_nodes_in_group(&"wall_occupants"):
		var point := to_local(actor.global_position)
		var center := 0.0 if is_gate else WALL_CENTER
		var depth := _gate_leaf_depth if is_gate else WALL_DEPTH
		var width := _gate_leaf_width + 0.55 if is_gate else 2.53
		if absf(point.x) < width and absf(point.z - center) < depth * 0.5 + CONTACT_MARGIN and point.y < ceiling + 0.04 and point.y > -1.2:
			# Canyon meshes are baked in world axes. Clip only the extra margin
			# at the actual front plane so flank attackers can stand outside it.
			if not authored_section.is_empty() and outward.dot(actor.global_position - global_position) >= OUTER_FACE + CONTACT_MARGIN:
				continue
			return false
	if is_gate and _solid != null and not blocking and not gate_open and _gate_motion == 0.:
		return _frame_clear()
	return true

func _set_blocking(value: bool) -> void:
	blocking = value
	var layer := AsterArt.SOLID if value else 0
	if is_gate:
		for leaf in _gate_leaves:
			leaf.set_deferred(&"collision_layer", layer)
	elif not authored_section.is_empty() and not is_core:
		# Publish the wall in the same physics tick as the occupancy check,
		# before later actors can step back into the opening.
		_solid.collision_layer = layer
	else:
		_solid.set_deferred(&"collision_layer", layer)
	for cover in _cover_bodies:
		cover.set_deferred(&"collision_layer", AsterArt.SOLID if value or gate_open or _gate_motion != 0.0 else 0)

func _refresh() -> void:
	_body_visual.visible = blocking or (is_gate and (gate_open or _gate_motion != 0.0))
	_cover.visible = _body_visual.visible
	for turret in mounted_turrets:
		turret.set_foundation_visible(_body_visual.visible)
	_rubble.visible = not _body_visual.visible
	var fraction := hp / max_hp
	damage_stage = 4 if hp <= 0.0 else 0
	if hp > 0.0:
		if fraction <= 0.27:
			damage_stage = 3
		elif fraction <= 0.55:
			damage_stage = 2
		elif fraction <= 0.83:
			damage_stage = 1
	_defense.condition(fraction)
	_damage_visual.visible = blocking and damage_stage > 0 and _gate_motion == 0.0
	for index in range(_damage_stages.size()):
		_damage_stages[index].visible = index < damage_stage
	if supports_turret():
		foundation_ready.emit()

func toggle_gate() -> bool:
	if not is_gate or _gate_motion != 0.0 or (not gate_open and not blocking):
		return false
	if gate_open and not _volume_clear():
		return false
	_gate_motion = -1.0 if gate_open else 1.0
	gate_open = false
	_set_blocking(true)
	_refresh()
	return true
