class_name AsterCommandRoom
extends Node3D

const SCREEN_ROW := AsterCommandDisplay.PIXELS.y + 2
const TERMINAL_INDEX := [0, 2, 1]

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
