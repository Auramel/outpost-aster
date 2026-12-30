class_name AsterTacticalMap
extends Control

signal selected(point: Vector2)
signal scale_changed

const BOUNDS := Rect2(Vector2(-AsterTerrain.ARENA_EDGE, -AsterTerrain.ARENA_EDGE),
	Vector2(AsterTerrain.ARENA_EDGE * 2.0, AsterTerrain.ARENA_EDGE + AsterTerrain.FAR_EDGE))
const GRID := Color("#d0d0d025")
const BASE := Color("#c1c3c5")
const CONTACT := Color("#ff807d")
const DESIGNATION := Color("#ffc375")
const FOOTPRINT := Color("#d7d7d739")
const CONTOURS := preload("res://assets/art/models/red_canyon/tactical_contours.res")

var game: Node
var contacts: Array = []
var swarm_air: Dictionary[int, bool] = {}
var swarm_kinds: Dictionary[int, int] = {}
var designation := Vector2.INF
var designation_radius := 0.0
var targeting := false
var zoom := 1.0
var marker_scale := 1.0
var _offset := Vector2.ZERO
var _drag_start := Vector2.INF
var _dragged := false
var _static_outlines: Array[Rect2] = []

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(func() -> void:
		_clamp_pan()
		queue_redraw())

func _plot() -> Rect2:
	var inside := size - Vector2(26, 26)
	var landscape := Vector2(BOUNDS.size.y, BOUNDS.size.x)
	var factor := minf(inside.x / landscape.x, inside.y / landscape.y)
	var dimensions := landscape * maxf(0.0, factor * zoom)
	return Rect2((size - dimensions) * 0.5 + _offset, dimensions)

func _pixel(at: Vector2, plot: Rect2) -> Vector2:
	var relative := (at - BOUNDS.position) / BOUNDS.size
	return plot.position + Vector2(relative.y, relative.x) * plot.size

func _world(at: Vector2, plot: Rect2) -> Vector2:
	var relative := (at - plot.position) / plot.size
	return BOUNDS.position + Vector2(relative.y, relative.x) * BOUNDS.size

func pixels_per_metre() -> float:
	return _plot().size.x / BOUNDS.size.y

func reset_view() -> void:
	_drag_start = Vector2.INF
	_dragged = false
	zoom = 1.0
	_offset = Vector2.ZERO
	scale_changed.emit()
	queue_redraw()

func step_zoom(up: bool) -> void:
	_zoom_at(1.25 if up else 0.8, size * 0.5)

func _zoom_at(factor: float, cursor: Vector2) -> void:
	var previous := zoom
	zoom = clampf(zoom * factor, 1.0, 7.0)
	_offset = (size * 0.5 + _offset - cursor) * zoom / previous + cursor - size * 0.5
	_clamp_pan()
	scale_changed.emit()
	queue_redraw()

func _clamp_pan() -> void:
	var limit := ((_plot().size - size) * 0.5).max(Vector2.ZERO)
	_offset = _offset.clamp(-limit, limit)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom_at(1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8, event.position)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_drag_start = event.position
				_dragged = false
			elif _drag_start.is_finite():
				var plot := _plot()
				if targeting and not _dragged and plot.has_point(event.position):
					selected.emit(_world(event.position, plot))
				_drag_start = Vector2.INF
			accept_event()
	elif event is InputEventMouseMotion and _drag_start.is_finite():
		_dragged = _dragged or event.position.distance_squared_to(_drag_start) >= 25.0
		if _dragged:
			_offset += event.relative
			_clamp_pan()
			queue_redraw()
		accept_event()

func _draw() -> void:
	if not is_instance_valid(game):
		return
	var plot := _plot()
	if plot.size.x <= 0.0:
		return
	if _static_outlines.is_empty():
		_build_outlines()
	draw_rect(Rect2(Vector2.ZERO, size), Color("#101112"))
	draw_texture_rect(CONTOURS, plot, false)
	draw_rect(plot, AsterUI.FRAME, false, 1.0)
	for x in range(-75, 76, 25):
		var row := _pixel(Vector2(x, BOUNDS.position.y), plot)
		draw_line(row, Vector2(plot.end.x, row.y), GRID, 1.0)
	for z in range(-75, 176, 25):
		var column := _pixel(Vector2(BOUNDS.end.x, z), plot)
		draw_line(column, Vector2(column.x, plot.position.y), GRID, 1.0)
	for outline in _static_outlines:
		_draw_bounds(outline, plot, FOOTPRINT, AsterUI.MUTED)
	_draw_walls(plot)
	var scale := pixels_per_metre()
	var bar := plot.position.max(Vector2(0, 0)) + Vector2(16, 29)
	draw_line(bar, bar + Vector2(25.0 * scale, 0), BASE, 2.0)
	draw_line(bar - Vector2(0, 4), bar + Vector2(0, 4), BASE, 1.0)
	draw_line(bar + Vector2(25.0 * scale, -4), bar + Vector2(25.0 * scale, 4), BASE, 1.0)
	draw_string(AsterUI.font(), bar + Vector2(2, -8), "25 м", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, BASE)
	var fort := _pixel(Vector2(-AsterTerrain.FRONT_HALF_WIDTH - 6, -30), plot)
	draw_string(AsterUI.font(&"UIHeading"), fort, "ФОРПОСТ АСТЕР", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, BASE)
	_draw_units(plot)
	if game.get("support") != null:
		game.support.draw_map(self, plot)
	if game.get("recon") != null:
		game.recon.draw_map(self, plot)
	if designation.is_finite():
		_draw_designation(plot)

func _draw_walls(plot: Rect2) -> void:
	for wall: AsterStructure in game.walls:
		var bounds: Rect2
		if wall.is_gate:
			var size_m := Vector2(wall._gate_leaf_width * 2.0, wall._gate_leaf_depth)
			bounds = Rect2(_horizontal(wall.global_position) - size_m * .5, size_m)
		else:
			var footprint := wall.global_transform * wall.authored_bounds
			bounds = Rect2(_horizontal(footprint.position), _horizontal(footprint.size))
		_draw_bounds(bounds, plot, FOOTPRINT, BASE if wall.blocking else CONTACT)

func _horizontal(at: Vector3) -> Vector2:
	return Vector2(at.x, at.z)

func _draw_bounds(bounds: Rect2, plot: Rect2, fill: Color, edge: Color) -> void:
	var rectangle := Rect2(_pixel(bounds.position, plot), Vector2.ZERO)
	rectangle = rectangle.expand(_pixel(bounds.end, plot))
	draw_rect(rectangle, fill)
	draw_rect(rectangle, edge, false, 1.0)

func _build_outlines() -> void:
	var fortress := game.get_node_or_null("RedCanyonFortress")
	if fortress != null:
		for part_name in ["R5/R5Depot_Room", "Clinic • Ward lining", "FlightDeck", "Spire_West", "Spire_Rear",
				"DRAGONFLY_07", "DRAGONFLY_08", "DRAGONFLY_09"]:
			var part := fortress.get_node_or_null(NodePath(part_name)) as MeshInstance3D
			if part != null:
				var outline := part.global_transform * part.get_aabb()
				_static_outlines.append(Rect2(_horizontal(outline.position), _horizontal(outline.size)))
	var room := AsterCommandLift.INTERIOR
	_static_outlines.append(Rect2(_horizontal(room.position), _horizontal(room.size)))
	var at := _horizontal(game.core.global_position)
	var half := _horizontal(AsterStructure.CORE_HALF)
	_static_outlines.append(Rect2(at - half, half * 2.0))

# Retain detected handles only. Resolve the current positions in one batch
# so a reused slot cannot inherit a marker between two detection scans.
func swarm_positions() -> Dictionary[int, Vector3]:
	var positions: Dictionary[int, Vector3] = {}
	swarm_kinds.clear()
	swarm_air.clear()
	if contacts.is_empty() or not contacts.back() is int:
		return positions
	var trial: Node = game.assault.battle_trial
	if trial != null and trial.full_native:
		var batch: Array = trial.pool.contacts(true)
		var ids: PackedInt64Array = batch[0]
		var points: PackedVector3Array = batch[7]
		for i in ids.size():
			positions[ids[i]] = points[i]
			swarm_kinds[ids[i]] = batch[3][i]
			swarm_air[ids[i]] = batch[6][i] != 0
	return positions

func _draw_units(plot: Rect2) -> void:
	for mount: AsterTurret in game.turrets:
		_draw_turret(mount.global_position, mount.tuning.type + 1, CONTACT if mount.rebuilding else BASE, plot)
	for site: AsterTurretSite in game.active_sites:
		_draw_turret(site.global_position, site.type + 1, DESIGNATION, plot)
	for gun: AsterDreadnought in game.dreadnoughts:
		_draw_turret(gun.global_position, 5, BASE, plot)
	if game.get("engineering") != null:
		for robot: AsterEngineer in game.engineering.robots:
			_draw_robot(robot, plot, AsterUI.READY)
		for drone: AsterAmmoDrone in game.ammo_fleet.drones:
			_draw_robot(drone, plot, DESIGNATION)
	var positions := swarm_positions()
	for contact in contacts:
		var bug: AsterBug
		var at: Vector2
		if contact is int:
			if not positions.has(contact):
				continue
			at = _horizontal(positions[contact])
		else:
			if not is_instance_valid(contact) or contact.hp <= 0.0:
				continue
			bug = contact
			at = _horizontal(bug.global_position)
		if AsterOrbitalStrike.in_map(at):
			_draw_enemy(_pixel(at, plot), bug.kind if bug != null else swarm_kinds[contact],
				bug.is_airborne() if bug != null else swarm_air[contact])
	var player := game.get("player") as AsterPlayer
	if is_instance_valid(player) and player.is_inside_tree():
		var own := _pixel(_horizontal(player.global_position), plot)
		draw_circle(own, 5.0 * marker_scale, Color("#101112"), true, -1.0, true)
		draw_arc(own, 5.3 * marker_scale, 0.0, TAU, 22, Color.WHITE, 2.0 * marker_scale, true)

func _draw_robot(robot: Node3D, plot: Rect2, ink: Color) -> void:
	var center := _pixel(_horizontal(robot.global_position), plot)
	var arm := 3.5 * marker_scale
	draw_line(center - Vector2.RIGHT * arm, center + Vector2.RIGHT * arm, ink, 2.0 * marker_scale)
	draw_line(center - Vector2.DOWN * arm, center + Vector2.DOWN * arm, ink, 2.0 * marker_scale)

func _draw_turret(at: Vector3, family: int, color: Color, plot: Rect2) -> void:
	var center := _pixel(_horizontal(at), plot)
	var corner := Vector2(4, 4) * marker_scale
	draw_rect(Rect2(center - corner, corner * 2.0), color, false, 1.5 * marker_scale)
	if zoom >= 1.5:
		draw_string(AsterUI.font(&"UIValue"), center + Vector2(6, -4), "Т-%d" % family, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)

func _draw_enemy(at: Vector2, kind: int, airborne: bool) -> void:
	if kind == AsterBug.Kind.SUPER_TANK:
		var rim := PackedVector2Array()
		for index in range(7):
			rim.append(at + Vector2.from_angle(PI * (float(index) / 3.0 - 0.5)) * 8.0)
		draw_polyline(rim, CONTACT, 2.1, true)
		draw_circle(at, 2.5, CONTACT)
	elif kind in [AsterBug.Kind.TANK, AsterBug.Kind.RAM, AsterBug.Kind.CATAPULT]:
		draw_colored_polygon(PackedVector2Array([at + Vector2(0, -6), at + Vector2(6, 0), at + Vector2(0, 6), at + Vector2(-6, 0)]), CONTACT)
	elif airborne:
		draw_colored_polygon(PackedVector2Array([at + Vector2(0, -6), at + Vector2(5, 4), at + Vector2(-5, 4)]), CONTACT)
	else:
		draw_circle(at, 3.5, CONTACT, true, -1.0, true)

func _draw_designation(plot: Rect2) -> void:
	var center := _pixel(designation, plot)
	var radius: float = (designation_radius if designation_radius > 0. else game.balance.orbital_radius) * pixels_per_metre()
	var disk := PackedVector2Array()
	for index in range(97):
		disk.append(center + Vector2.from_angle(index * TAU / 96.0) * radius)
	var outline := PackedVector2Array([plot.position, Vector2(plot.end.x, plot.position.y),
		plot.end, Vector2(plot.position.x, plot.end.y)])
	for band in Geometry2D.intersect_polygons(disk, outline):
		draw_colored_polygon(band, Color("#ffc37522"))
	for index in range(disk.size() - 1):
		if plot.has_point(disk[index]) and plot.has_point(disk[index + 1]):
			draw_line(disk[index], disk[index + 1], DESIGNATION, 1.4, true)
	draw_arc(center, 9.0, 0.0, TAU, 24, DESIGNATION, 2.0, true)
	draw_line(center - Vector2(16, 0), center + Vector2(16, 0), DESIGNATION, 1.0)
	draw_line(center - Vector2(0, 16), center + Vector2(0, 16), DESIGNATION, 1.0)
