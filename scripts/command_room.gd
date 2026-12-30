class_name AsterCommandRoom
extends Node3D

const Plotter := preload("res://scripts/plotter.gd")
const TABLE_DIAMETER := 1.96
const SCREEN_ROW := AsterCommandDisplay.PIXELS.y + 2
const TERMINAL_INDEX := [0, 2, 1]

var table := Node3D.new()
var plotter := Plotter.new()
var _projection := SubViewport.new()
var _signals := MultiMesh.new()
var _previews: Array[AsterTerminalPreview] = []

func mount_stations(outpost: AsterOutpost) -> void:
	var atlas := outpost._command_atlas
	atlas.name = "CommandDisplayAtlas"
	atlas.size = Vector2i(AsterTerminalPreview.PIXELS.x * outpost.terminals.size(), SCREEN_ROW + AsterTerminalPreview.PIXELS.y)
	atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(atlas)
	for page in range(outpost.terminals.size()):
		_station(outpost, page)
	_status_bank(outpost)
	_mount_table(outpost)

func _mount_table(outpost: AsterOutpost) -> void:
	table.name = "TacticalTable"
	add_child(table)
	table.global_position = Vector3(16.64, 17.14, 4.616)
	AsterArt.collider(table, Vector3(1.86, .30, 1.86), Vector3.DOWN * .12, AsterArt.TARGET, table, true)
	_projection.size = Vector2i.ONE * Plotter.DIAMETER
	_projection.disable_3d = true
	_projection.transparent_bg = true
	_projection.render_target_update_mode = SubViewport.UPDATE_ONCE
	table.add_child(_projection)
	plotter.game = outpost
	_projection.add_child(plotter)
	var surface := Node3D.new()
	table.add_child(surface)
	surface.rotation.x = -PI * .5
	_screen(surface, _projection, Rect2(Vector2.ZERO, plotter.size), Vector3.ZERO, Vector2.ONE * TABLE_DIAMETER)
	# Raise the contacts above the relief so they remain visible at grazing angles.
	var light := StandardMaterial3D.new()
	light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light.albedo_color = AsterTacticalMap.CONTACT
	light.emission_enabled = true
	light.emission = Color("#fe3320")
	light.emission_energy_multiplier = 1.4
	var beacon := CylinderMesh.new()
	beacon.radial_segments = 6
	beacon.rings = 0
	beacon.bottom_radius = .003
	beacon.top_radius = .014
	beacon.height = 1.0
	beacon.material = light
	_signals.transform_format = MultiMesh.TRANSFORM_3D
	_signals.mesh = beacon
	var markers := MultiMeshInstance3D.new()
	markers.multimesh = _signals
	markers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	table.add_child(markers)

func update_table(contacts: Array, strike: Vector2) -> void:
	plotter.contacts = contacts
	var positions := plotter.swarm_positions()
	if _signals.instance_count < contacts.size():
		_signals.instance_count = nearest_po2(contacts.size())
	_signals.visible_instance_count = contacts.size()
	for index in contacts.size():
		_signals.set_instance_transform(index, _beacon_pose(contacts[index], positions))
	plotter.designation = strike
	plotter.queue_redraw()
	_projection.render_target_update_mode = SubViewport.UPDATE_ONCE

func _beacon_pose(contact: Variant, positions: Dictionary[int, Vector3]) -> Transform3D:
	var at: Vector3
	var height := .034
	if contact is int:
		at = positions[contact]
		if plotter.swarm_air[contact]:
			height = .095
		elif plotter.swarm_kinds[contact] in [AsterBug.Kind.TANK, AsterBug.Kind.SUPER_TANK, AsterBug.Kind.CATAPULT, AsterBug.Kind.RAM]:
			height = .055
	else:
		var bug: AsterBug = contact
		at = bug.global_position
		var heavy := bug.kind in [AsterBug.Kind.TANK, AsterBug.Kind.SUPER_TANK, AsterBug.Kind.CATAPULT, AsterBug.Kind.RAM]
		height = .095 if bug.is_airborne() else .055 if heavy else .034
	var point := plotter.local_point(at) * TABLE_DIAMETER
	var basis := Basis.from_scale(Vector3(1, height, 1))
	return Transform3D(basis, Vector3(point.x, height * .5, point.y))

func _station(outpost: AsterOutpost, page: int) -> void:
	var terminal := outpost.terminals[page]
	var index: int = TERMINAL_INDEX[page]
	var lateral := 1.0 - float(index)
	terminal.name = ["ArmoryTerminal", "BaseTerminal", "CommanderTerminal"][page]
	add_child(terminal)
	terminal.rotation.y = PI + lateral * .094
	var monitor := AsterRedCanyon.authored(Vector3(24.0 + lateral * 3.42, 32.80, 8.67))
	terminal.global_position = monitor - Vector3.UP * 1.12 - terminal.global_basis.z * .46
	var frame := Node3D.new()
	frame.position = Vector3(0, 1.12, .46)
	frame.rotation.x = -.108
	terminal.add_child(frame)
	var preview := AsterTerminalPreview.new()
	outpost._command_atlas.add_child(preview)
	preview.setup(outpost, page)
	preview.position = Vector2(page * AsterTerminalPreview.PIXELS.x, SCREEN_ROW)
	_previews.append(preview)
	# Active panels lie just ahead of the baked graphics on the inclined R4 consoles.
	# The interaction trigger stays at the near edge of the desk.
	var panel_center := Vector3(16.64 + lateral * 1.786, 17.085, 9.115)
	var size := Vector2(1.75 if index == 1 else 1.295, .515)
	_screen(frame, outpost._command_atlas, Rect2(preview.position, Vector2(AsterTerminalPreview.PIXELS)),
		frame.to_local(panel_center), size)
	AsterArt.collider(terminal, Vector3(size.x, size.y + .46, .26), frame.position,
		AsterArt.ACCESS | AsterArt.TARGET, terminal)

func _status_bank(outpost: AsterOutpost) -> void:
	for index in range(AsterCommandDisplay.TITLES.size()):
		var screen := Node3D.new()
		screen.name = "Status%d" % (index + 1)
		screen.rotation.y = PI
		add_child(screen)
		screen.global_position = AsterRedCanyon.authored(Vector3(24.0 + (3 - index) * 1.45, 33.924, 10.00))
		var display := AsterCommandDisplay.new()
		outpost._command_atlas.add_child(display)
		display.setup(AsterCommandDisplay.TITLES[index])
		display.position.x = index * AsterCommandDisplay.PIXELS.x
		display.reading(0.0, "—")
		outpost._command_screens.append(display)
		_screen(screen, outpost._command_atlas, Rect2(display.position, Vector2(AsterCommandDisplay.PIXELS)),
			Vector3.BACK * .021, Vector2(1.295, .743) * AsterRedCanyon.SOURCE_SCALE)

func refresh_previews() -> void:
	for preview in _previews:
		preview.refresh()

func _screen(parent: Node3D, atlas: SubViewport, region: Rect2, at: Vector3, dimensions: Vector2) -> void:
	var screen := Sprite3D.new()
	screen.name = "Display"
	screen.position = at
	screen.pixel_size = dimensions.x / region.size.x
	screen.scale.y = dimensions.y / (region.size.y * screen.pixel_size)
	screen.texture = atlas.get_texture()
	screen.region_enabled = true
	screen.region_rect = region
	screen.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(screen)
