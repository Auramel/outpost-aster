class_name AsterStructure
extends Node3D

signal destroyed(structure: AsterStructure)

const Fortification = AsterFortificationTuning.Kind

const WALL_SCALE := 2.0
const OUTWORK_HEIGHT := 3.18
const WALL_HEIGHT := OUTWORK_HEIGHT * WALL_SCALE
const WALL_LENGTH := 4.0
const WALL_DEPTH := 3.70
const OUTER_FACE := 0.39
const WALL_CENTER := OUTER_FACE - WALL_DEPTH * 0.5
const INSIDE_CLEARANCE := WALL_DEPTH - OUTER_FACE + 0.74
const GATE_PANEL_DEPTH := 0.78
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
var support
var turret_bay_cover: StaticBody3D
var _balance: AsterBalance
var _solid: CollisionObject3D
var _body_visual := Node3D.new()
var _damage_visual := Node3D.new()
var _damage_stages: Array[Node3D] = []
var damage_stage := 0
var _rubble := Node3D.new()
var _cover_bodies: Array[CollisionObject3D] = []
var _cover := Node3D.new()
var _gate_leaves: Array[AnimatableBody3D] = []
var _gate_fraction := 0.0
var _gate_motion := 0.0
var _cladding: Array[MeshInstance3D] = []
var _gate_lights: Array[MeshInstance3D] = []
var _fortification: AsterFortificationTuning
var _fortification_kind: AsterFortificationTuning.Kind

var audio: AsterSound

func setup(settings: AsterBalance, label: String, direction: Vector3 = Vector3.ZERO, gate: bool = false, turret_bay: bool = false, firing_bay: bool = false, outwork := false) -> void:
	_balance = settings
	title = label
	outward = direction
	is_core = direction == Vector3.ZERO
	is_gate = gate
	is_outwork = outwork
	if is_outwork:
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
	_damage_stages = AsterWallDamage.build(_damage_visual, is_gate or is_core)
	if not is_core:
		_damage_visual.scale.y = ceiling / OUTWORK_HEIGHT
	if not is_core:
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
		for surface in range(mesh.mesh.get_surface_count()):
			var base := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if base == null or base.resource_name not in ["BunkerArmor", "BunkerRim"]:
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
	var size := Vector3(WALL_LENGTH + 0.025, ceiling, WALL_DEPTH)
	_solid = AsterArt.collider(self, size, Vector3(0, ceiling * 0.5, WALL_CENTER), AsterArt.SOLID, self)
	_solid.set_meta(&"footstep_deck", true)
	AsterArt.collider(self, Vector3(3.91, 0.40, WALL_DEPTH + 0.24), Vector3(0, 0.27, WALL_CENTER), AsterArt.TARGET, self, true)
	_cladding.append(AsterModels.attach(_body_visual, &"wall", Vector3.ZERO, Vector3(1, ceiling / OUTWORK_HEIGHT, 1)))
	AsterModels.attach(_rubble, &"breach", Vector3(0, 0, WALL_CENTER), Vector3(1.0, 1.0, 3.6))
	AsterArt.box(self, Vector3(3.96, 0.095, WALL_DEPTH + 0.15), Vector3(0, 0.044, WALL_CENTER), AsterArt.DARK)

func _build_gate() -> void:
	var half_width := WALL_LENGTH * 0.5
	var lintel_size := Vector3(WALL_LENGTH - 0.018, 0.29 * WALL_SCALE, WALL_DEPTH)
	var lintel_center := Vector3(0, WALL_HEIGHT - lintel_size.y * 0.5, WALL_CENTER)
	# Keep the visual lintel below the turret platform where the decks overlap.
	var deck_recess := Vector3.UP * 0.02
	var lintel := AsterArt.box(self, lintel_size - deck_recess, lintel_center - deck_recess * 0.5, AsterArt.METAL)
	lintel.material_override = AsterModels.perimeter_deck()
	AsterArt.collider(self, lintel_size, lintel_center, AsterArt.SOLID, self).set_meta(&"footstep_deck", true)
	for side: float in [-1, 1]:
		var leaf := AnimatableBody3D.new()
		leaf.sync_to_physics = false
		leaf.collision_layer = AsterArt.SOLID
		leaf.collision_mask = 0
		leaf.set_meta(&"target", self)
		_body_visual.add_child(leaf)
		var panel := AsterModels.attach(leaf, &"gate_leaf", Vector3.ZERO, Vector3(side, 0.92 * WALL_SCALE, 1))
		_cladding.append(panel)
		var shape := BoxShape3D.new()
		shape.size = Vector3(1.98, 2.96 * WALL_SCALE, GATE_PANEL_DEPTH)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.position = Vector3(side * 0.99, 1.48 * WALL_SCALE, 0)
		leaf.add_child(collision)
		_gate_leaves.append(leaf)
	AsterArt.collider(self, Vector3(3.91, 0.40, 0.92), Vector3(0, 0.21, 0), AsterArt.TARGET, self, true)
	var frame := AsterModels.attach(self, &"gate_frame", Vector3.ZERO, Vector3(1, 0.82 * WALL_SCALE, 1))
	AsterModels.refinish_perimeter(frame)
	AsterModels.attach(_rubble, &"breach")
	for side: float in [-1.0, 1.0]:
		var pillar_x := side * (half_width - 0.13)
		var post := Vector3(pillar_x, 1.70 * WALL_SCALE, 0)
		AsterArt.collider(self, Vector3(0.26, WALL_HEIGHT, 1.06), post - Vector3.UP * 0.11 * WALL_SCALE, AsterArt.SOLID, self)
		_gate_lights.append(AsterArt.box(self, Vector3(0.092, 0.28, 1.126), Vector3(pillar_x, 1.77, 0), AsterArt.AMBER, true))

func _build_parapet(turret_bay: bool, firing_bay: bool) -> void:
	if firing_bay:
		var floor_y := ceiling - FIRING_BAY_DROP
		var bay := AsterModels.attach(_cover, &"firing_bay", Vector3.UP * floor_y)
		_cladding.append(bay)
		_register_cover(bay)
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
	_register_cover(deck)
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
	_register_cover(plinth)
	for side: float in [-1.0, 1.0]:
		var guard := AsterModels.attach(_cover, &"parapet_wall", Vector3(side * 1.86, ceiling, -1.31),
			Vector3(.66, .27, .72))
		guard.rotation.y = side * PI * .5
		_cladding.append(guard)
		_register_cover(guard)


func _register_cover(mesh: MeshInstance3D) -> StaticBody3D:
	var solid := AsterTerrain._rock_collision(mesh, AsterArt.SOLID)
	solid.set_meta(&"footstep_deck", true)
	solid.set_meta(&"target", self)
	_cover_bodies.append(solid)
	return solid

func _build_core() -> void:
	ceiling = CORE_HEIGHT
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
	var half_width := CORE_HALF.x if is_core else WALL_LENGTH * 0.5
	var half_depth := CORE_HALF.z if is_core else (GATE_PANEL_DEPTH if is_gate else WALL_DEPTH) * 0.5
	var center := 0.0 if is_gate or is_core else WALL_CENTER
	return to_global(Vector3(clampf(local.x, -half_width, half_width), clampf(local.y, 0.0, ceiling),
		clampf(local.z, center - half_depth, center + half_depth)))

func armor_rating() -> float:
	return _fortification.stat_for(_fortification_kind, AsterFortificationTuning.Path.ARMOR)

func damage(amount: float, penetration := 0.0) -> void:
	if hp <= 0.0 or amount <= 0.0:
		return
	var armor := armor_rating()
	var previous := hp
	hp = maxf(0.0, hp - AsterDamage.after_armor(amount, armor, penetration))
	if audio and hp > 0.0 and ((previous > max_hp * 0.65 and hp <= max_hp * 0.65) or (previous > max_hp * 0.28 and hp <= max_hp * 0.28)):
		audio.emit_event(&"structure_crack", global_position + Vector3.UP * 1.3, 1.08 if is_gate or is_core else 1.0, 1.0, Vector3.ZERO, self)
	if hp == 0.0:
		if audio:
			audio.end_motion(AsterSound.emitter_key(self))
			audio.emit_event(&"structure_break", global_position + Vector3.UP * 1.3, 1.16 if is_gate or is_core else 1.0, 1.0, Vector3.ZERO, self)
		restoring = not is_core
		gate_open = false
		_gate_motion = 0.0
		_gate_fraction = 0.0
		_set_blocking(false)
		if is_instance_valid(support):
			support.destroy()
		destroyed.emit(self)
	_refresh()

func repair(amount: float) -> bool:
	if hp >= max_hp or (is_core and hp <= 0.0):
		return false
	hp = minf(max_hp, hp + amount)
	if hp == max_hp:
		if audio:
			audio.emit_event(&"work_done", global_position + Vector3.UP * 1.25, 1.0 if restoring else 0.65, 1.0, Vector3.ZERO, self)
		restoring = false
	_refresh()
	return true

func supports_turret() -> bool:
	return (blocking or (is_gate and (gate_open or _gate_motion != 0.0))) and hp >= max_hp * _balance.turret_foundation_fraction

func tick(delta: float) -> bool:
	if is_gate and _gate_motion != 0.0:
		var drive_point := global_position + Vector3.UP * 1.25
		if audio:
			audio.mechanism(&"gate_motor", self, 0, drive_point, 1.0, 0.94 if _gate_motion < 0.0 else 1.0)
		if _gate_motion < 0.0 and not _volume_clear():
			_gate_motion = 1.0
			if audio:
				audio.emit_event(&"gate_start", drive_point, 0.78, 1.0, Vector3.ZERO, self)
		_gate_fraction = clampf(_gate_fraction + _gate_motion * delta / GATE_TRAVEL_TIME, 0.0, 1.0)
		_place_gate_leaves()
		if _gate_fraction == 0.0 or _gate_fraction == 1.0:
			gate_open = _gate_fraction == 1.0
			_auto_close_left = _balance.gate_auto_close_delay if gate_open else 0.0
			_gate_motion = 0.0
			if audio:
				audio.end_motion(AsterSound.emitter_key(self))
				audio.emit_event(&"gate_stop", drive_point, 1.0, 1.0, Vector3.ZERO, self)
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
		_gate_leaves[index].position = Vector3(side * slide * 1.91, 0, -0.20 * smoothstep(0.0, 0.20, _gate_fraction))

func _volume_clear() -> bool:
	for actor: Node3D in get_tree().get_nodes_in_group(&"wall_occupants"):
		var point := to_local(actor.global_position)
		var center := 0.0 if is_gate else WALL_CENTER
		var depth := GATE_PANEL_DEPTH if is_gate else WALL_DEPTH
		if absf(point.x) < 2.53 and absf(point.z - center) < depth * 0.5 + 0.58 and point.y < ceiling + 0.04 and point.y > -1.2:
			return false
	return true

func _set_blocking(value: bool) -> void:
	blocking = value
	var layer := AsterArt.SOLID if value else 0
	if is_gate:
		for leaf in _gate_leaves:
			leaf.set_deferred(&"collision_layer", layer)
	else:
		_solid.set_deferred(&"collision_layer", layer)
	for cover in _cover_bodies:
		cover.set_deferred(&"collision_layer", AsterArt.SOLID if value or gate_open or _gate_motion != 0.0 else 0)

func _refresh() -> void:
	_body_visual.visible = blocking or (is_gate and (gate_open or _gate_motion != 0.0))
	_cover.visible = _body_visual.visible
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
	_damage_visual.visible = blocking and damage_stage > 0 and _gate_motion == 0.0
	for index in range(_damage_stages.size()):
		_damage_stages[index].visible = index < damage_stage
	if is_gate:
		var color := AsterArt.PALE if _gate_motion != 0.0 else (AsterArt.CYAN if gate_open else (AsterArt.AMBER if blocking else AsterArt.RED))
		for lamp in _gate_lights:
			lamp.material_override = AsterArt.material(color, true)

func toggle_gate() -> bool:
	if not is_gate or _gate_motion != 0.0 or (not gate_open and not blocking):
		return false
	if gate_open and not _volume_clear():
		return false
	_gate_motion = -1.0 if gate_open else 1.0
	if audio:
		audio.emit_event(&"gate_start", global_position + Vector3.UP * 1.25, 1.0, 0.94 if gate_open else 1.0, Vector3.ZERO, self)
	gate_open = false
	_set_blocking(true)
	_refresh()
	return true
