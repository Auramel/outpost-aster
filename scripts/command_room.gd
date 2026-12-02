class_name AsterCommandRoom
extends Node3D

const LIGHT_LAYER := 1 << 17
const DESK_WIDTH := 6.96
const DESK_DEPTH := 1.09
const DESK_HEIGHT := .96
const DESK_Z := 1.61
const SCREEN_ROW := AsterCommandDisplay.PIXELS.y + 2
const COOL := Color("#e6edf2")
const WARM := Color("#ffe3c3")

var _steel := AsterModels.perimeter_deck().duplicate() as StandardMaterial3D
var _seal := AsterArt.material(Color("#171a1d"))
var _finishes: Dictionary[StandardMaterial3D, StandardMaterial3D] = {}
var _previews: Array[AsterTerminalPreview] = []
var _lighting: Node3D

func build() -> RID:
	name = "Interior"
	_steel.albedo_color = Color("#717473")
	_steel.metallic = .21
	_steel.normal_scale = .43
	_fit(self, &"command_room_deck", Vector3.ZERO, Vector3.ONE)
	_bulkhead(Vector3(0, 2.90, 0), Vector3(8.86, .26, 4.70))
	_bulkhead(Vector3(0, 1.42, -2.24), Vector3(8.70, 2.86, .18))
	for x: float in [-2.89, 0.0, 2.89]:
		var lining := _fit(self, &"gate_panels", Vector3(x, 2.825, -2.26), Vector3(.831, 1.422, .20))
		lining.rotation.x = PI * .5
	for side: float in [-1.0, 1.0]:
		_build_side(side)
	var window := _build_window()
	_lighting = Node3D.new()
	_lighting.name = "ServiceLighting"
	add_child(_lighting)
	for side: float in [-1.0, 1.0]:
		var x := side * 2.44
		_luminaire(self, Vector3(x, 2.69, -.47), Vector3(.19, .10, 3.36),
			Vector3(.066, .026, 3.20), COOL, Vector3.DOWN * .057)
		_light(Vector3(x, 2.52, -.38), COOL, 2.70, 4.65)
		_luminaire(self, Vector3(side * 4.10, 1.67, 1.28), Vector3(.105, .78, .18),
			Vector3(.032, .65, .072), WARM, Vector3.LEFT * side * .059)
	_light(Vector3(0, 2.15, 1.79), WARM, .72, 4.15)
	_light(Vector3(0, .35, .63), WARM, .23, 2.20)
	return window

func _build_side(side: float) -> void:
	var x := side * 4.31
	_bulkhead(Vector3(x, 1.43, 0), Vector3(.22, 2.86, 4.55))
	_plate(self, Vector3(x - side * .13, .154, 0), Vector3(.25, .31, 4.48), _seal)
	_plate(self, Vector3(x - side * .14, 2.68, 0), Vector3(.29, .20, 4.55), _steel)
	for z: float in [-1.13, 1.13]:
		_fit(self, &"gate_panels", Vector3(x - side * .09, .018, z),
			Vector3(.65, .848, .24), -side * PI * .5)
	for z: float in [-1.88, 1.84]:
		var upright := _plate(self, Vector3(x - side * .20, 1.37, z), Vector3(.32, 2.88, .29), _steel)
		upright.rotation.z = side * -.08
	_fit(self, &"gate_panels", Vector3(side * 2.78, .02, -2.14), Vector3(.86, .84, .20))
	var strut := _plate(self, Vector3(side * 3.04, -1.72, -1.01), Vector3(.42, 3.70, .55), _steel, true)
	strut.rotation.x = .60

func _build_window() -> RID:
	var front := AsterCommandLift.INTERIOR.size.z * .5
	_bulkhead(Vector3(0, .447, front), Vector3(8.8, .894, .24))
	_bulkhead(Vector3(0, 2.64, front), Vector3(8.85, .49, .27))
	_fit(self, &"gate_frame", Vector3(0, 0, front - .16), Vector3(2.15, .785, .44), PI)
	_plate(self, Vector3(0, .935, front - .08), Vector3(8.42, .12, .31), _seal)
	_plate(self, Vector3(0, 2.15, front - .09), Vector3(8.42, .13, .31), _seal)
	for x: float in [-4.02, -2.68, -.94, .94, 2.68, 4.02]:
		_bulkhead(Vector3(x, 1.55, front - .06), Vector3(.115, 1.31, .23))
	var tint := AsterArt.material(Color(.72, .79, .84, .064)).duplicate() as StandardMaterial3D
	tint.roughness = .29
	tint.metallic_specular = .34
	var center := Vector3(0, 1.648, front)
	var dimensions := Vector3(8.46, 1.516, .076)
	_plate(self, center, dimensions, tint)
	for x: float in [-2.42, 0.0, 2.42]:
		_luminaire(self, Vector3(x, 2.106, front - .34), Vector3(.638, .10, .22),
			Vector3(.52, .026, .085), WARM, Vector3.DOWN * .053)
	return AsterArt.collider(self, dimensions, center, AsterArt.SOLID).get_rid()

func _bulkhead(at: Vector3, dimensions: Vector3) -> void:
	_plate(self, at, dimensions, _steel, true)
	AsterArt.collider(self, dimensions, at, AsterArt.SOLID)

func mount_stations(outpost: AsterOutpost) -> void:
	var desk := Node3D.new()
	desk.name = "CommandDesk"
	desk.position.z = DESK_Z
	add_child(desk)
	_plate(desk, Vector3(0, .456, .06), Vector3(DESK_WIDTH - .13, .88, .88), _seal, true)
	_plate(desk, Vector3(0, .901, 0), Vector3(DESK_WIDTH, .122, DESK_DEPTH), _steel, true)
	_plate(desk, Vector3(0, .825, -.535), Vector3(DESK_WIDTH - .09, .10, .048), _steel)
	AsterArt.collider(desk, Vector3(DESK_WIDTH, DESK_HEIGHT, DESK_DEPTH),
		Vector3(0, DESK_HEIGHT * .5, 0), AsterArt.SOLID)
	for x: float in [-2.365, 0.0, 2.365]:
		var wide := 3.0 if is_zero_approx(x) else 1.97
		_fit(desk, &"gate_panels", Vector3(x, .008, -.429), Vector3(wide / 3.46, .268, .172), PI)
	for x: float in [-3.35, -1.40, 1.40, 3.35]:
		var rib := _plate(desk, Vector3(x, .423, -.488), Vector3(.225, .84, .22), _steel)
		rib.rotation.x = -.105
		_luminaire(desk, Vector3(x, .27, -.615), Vector3(.156, .175, .05),
			Vector3(.089, .104, .019), WARM, Vector3.FORWARD * .03)
	for x: float in [-2.42, 0.0, 2.42]:
		_luminaire(desk, Vector3(x, .107, -.552), Vector3(.627, .097, .082),
			Vector3(.486, .028, .021), WARM, Vector3.FORWARD * .050)
	var atlas := outpost._command_atlas
	atlas.name = "CommandDisplayAtlas"
	atlas.disable_3d = true
	atlas.size = Vector2i(AsterTerminalPreview.PIXELS.x * outpost.terminals.size(), SCREEN_ROW + AsterTerminalPreview.PIXELS.y)
	atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
	desk.add_child(atlas)
	for page in range(outpost.terminals.size()):
		_station(outpost, desk, page)
	_status_bank(outpost)

func _station(outpost: AsterOutpost, desk: Node3D, page: int) -> void:
	var terminal := outpost.terminals[page]
	terminal.name = ["ArmoryTerminal", "BaseTerminal", "CommanderTerminal"][page]
	terminal.position = Vector3([2.42, -2.42, 0.0][page], .38, .24)
	terminal.rotation.y = PI
	desk.add_child(terminal)
	var main := page == AsterTuningPanel.Page.COMMANDER
	var projection := Vector3(1.75, .934, .88) if main else Vector3(1.20, .79, .78)
	var rest := Vector3(0, .114 if main else .122, -.034)
	var station := _fit(terminal, &"wall_terminal", rest, projection)
	station.name = "station"
	var frame := Node3D.new()
	frame.position = rest + Vector3(0, 1.182 * projection.y, .584 * projection.z)
	frame.rotation.x = -.072
	terminal.add_child(frame)
	var area := Vector2(2.30, .71) if main else Vector2(1.61, .545)
	_plate(frame, Vector3.ZERO, Vector3(area.x + .086, area.y + .071, .054), _steel)
	_plate(frame, Vector3.BACK * .032, Vector3(area.x + .032, area.y + .03, .014), _seal)
	var preview := AsterTerminalPreview.new()
	outpost._command_atlas.add_child(preview)
	preview.setup(outpost, page)
	preview.position = Vector2(page * AsterTerminalPreview.PIXELS.x, SCREEN_ROW)
	_previews.append(preview)
	_screen(frame, outpost._command_atlas, Rect2(preview.position, Vector2(AsterTerminalPreview.PIXELS)),
		Vector3.BACK * .041, area)
	AsterArt.collider(terminal, Vector3(1.73 if main else 1.58, .98, .48),
		Vector3(0, 1.03, .27), AsterArt.ACCESS | AsterArt.TARGET, terminal)
	var plaque := Vector3(0, .302, .845)
	_plate(terminal, plaque, Vector3(1.63 if main else 1.50, .164, .034), _steel)
	_plate(terminal, plaque + Vector3.BACK * .019, Vector3(1.58 if main else 1.45, .125, .011), _seal)
	var label := AsterArt.lettering(terminal, AsterOutpost.TERMINAL_TITLES[page].to_upper(),
		plaque + Vector3.BACK * .029, 42, AsterUI.INK)
	label.pixel_size = .00167
	label.outline_size = 0
	_luminaire(terminal, rest + Vector3(0, 1.64 * projection.y, .234), Vector3(.58, .070, .11),
		Vector3(.47, .029, .019), COOL, Vector3.BACK * .060)
	for x: float in [-.48, .48]:
		_fit(terminal, &"operator_interface", Vector3(x, .593, .675), Vector3(4.3, 1.0, 2.25))

func _status_bank(outpost: AsterOutpost) -> void:
	var bank := Node3D.new()
	bank.name = "StatusBank"
	bank.position = Vector3(0, 2.455, 2.011)
	add_child(bank)
	_plate(bank, Vector3(0, .006, .081), Vector3(7.565, .664, .235), _steel)
	_plate(bank, Vector3(0, .330, .015), Vector3(7.68, .067, .28), _steel)
	_plate(bank, Vector3(0, -.338, .015), Vector3(7.69, .065, .27), _steel)
	for index in range(AsterCommandDisplay.TITLES.size()):
		var screen := Node3D.new()
		screen.name = "Status%d" % (index + 1)
		screen.position.x = (3 - index) * 1.071
		screen.rotation.y = PI
		bank.add_child(screen)
		_plate(screen, Vector3(0, 0, .065), Vector3(1.041, .630, .145), _steel)
		_plate(screen, Vector3(0, 0, .143), Vector3(.998, .592, .036), _seal)
		for x: float in [-.452, .452]:
			_plate(screen, Vector3(x, -.281, .163), Vector3(.087, .016, .018), _steel)
		var display := AsterCommandDisplay.new()
		outpost._command_atlas.add_child(display)
		display.setup(AsterCommandDisplay.TITLES[index])
		display.position.x = index * AsterCommandDisplay.PIXELS.x
		display.reading(0.0, "—")
		outpost._command_screens.append(display)
		_screen(screen, outpost._command_atlas, Rect2(display.position, Vector2(AsterCommandDisplay.PIXELS)),
			Vector3(0, 0, .165), Vector2(.962, .560))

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

func fit_lift(door: Node3D) -> void:
	_fit(door, &"gate_frame", Vector3.ZERO, Vector3(.60, .75, .44))
	_fit(door, &"gate_panels", Vector3.ZERO, Vector3(.60, .74, .43))
	var sign := AsterArt.lettering(door, "ЛИФТ", Vector3(0, 2.59, .295), 39, AsterUI.INK)
	sign.pixel_size = .00188
	sign.outline_size = 1
	_luminaire(door, Vector3(.895, 1.33, .38), Vector3(.13, .32, .057),
		Vector3(.045, .195, .021), COOL, Vector3.BACK * .034)

func _fit(parent: Node3D, part: StringName, at: Vector3, dimensions: Vector3, yaw := 0.0) -> MeshInstance3D:
	var mesh := AsterModels.attach(parent, part, at, dimensions, false)
	mesh.rotation.y = yaw
	mesh.layers |= LIGHT_LAYER
	for surface in range(mesh.mesh.get_surface_count()):
		var original := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
		if not _finishes.has(original):
			var finish := original.duplicate() as StandardMaterial3D
			match original.resource_name:
				"BunkerArmor", "BunkerRim":
					finish.albedo_color = Color("#8f8c85") if original.resource_name == "BunkerRim" else Color("#706d66")
					finish.albedo_texture = AsterModels.PARKERIZED
					finish.normal_texture = AsterModels.PARKERIZED_NORMAL
					finish.roughness_texture = AsterModels.PARKERIZED_ROUGHNESS
					finish.normal_scale = .48
				"AsterCommandDeck":
					finish.albedo_color = Color("#a5a39b")
					finish.roughness = .74
					finish.metallic_specular = .38
					finish.normal_scale = .37
				"Hazard":
					finish.albedo_color = Color("#75604a")
				"Ceramic":
					finish.albedo_color = Color("#74716b")
				"IceLamp", "AmberLamp":
					finish.albedo_color = COOL
					finish.emission = COOL
					finish.emission_energy_multiplier = .53
			_finishes[original] = finish
		mesh.set_surface_override_material(surface, _finishes[original])
	return mesh

func _plate(parent: Node3D, at: Vector3, dimensions: Vector3, finish: StandardMaterial3D, shadow := false) -> MeshInstance3D:
	var mesh := AsterArt.box(parent, dimensions, at, AsterArt.METAL)
	mesh.material_override = finish
	mesh.layers |= LIGHT_LAYER
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mesh

func _luminaire(parent: Node3D, at: Vector3, dimensions: Vector3, lens: Vector3, tint: Color, offset: Vector3) -> void:
	_plate(parent, at, dimensions, _seal)
	var finish := AsterArt.material(tint, true)
	_plate(parent, at + offset, lens, finish)

func _light(at: Vector3, tint: Color, energy: float, reach: float) -> void:
	var fixture := OmniLight3D.new()
	fixture.position = at
	fixture.light_cull_mask = LIGHT_LAYER
	fixture.light_color = tint
	fixture.light_energy = energy
	fixture.omni_range = reach
	fixture.omni_attenuation = 1.18
	_lighting.add_child(fixture)
