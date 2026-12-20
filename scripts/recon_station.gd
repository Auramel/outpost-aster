extends Node3D
## Six small, staggered views of the same playfield. No off-screen wall of live viewports.

const Config := preload("res://scripts/fleet_config.gd")
const DISPLAY_LAYER := 1 << 15
var previews: Array[SubViewport] = []
var screens: Array[Sprite3D] = []
var _cursor := 0
var _delay := 0.0
var frames := 0

static func channel(camera: Camera3D, index: int) -> void:
	var source: Array = Config.CHANNELS[index]
	camera.global_position = source[1]
	camera.look_at(source[2])
	camera.fov = source[3]
	camera.far = AsterCargoDrops.ORBIT_DRAW_DISTANCE
	camera.cull_mask &= ~(DISPLAY_LAYER | AsterModels.VIEWMODEL_LAYER)

func setup() -> void:
	name = "Surveillance"
	global_position = Config.RACK
	rotation.y = PI * .5
	var size := Vector3(3.21, 2.32, 1.08)
	var center := Vector3(0, -.10, -.692)
	AsterArt.box(self, size, center, Color("#323a40"))
	AsterArt.collider(self, size, center, AsterArt.SOLID)
	AsterArt.collider(self, Vector3(3.12, 1.62, .096), Vector3(0, .13, -.059), AsterArt.ACCESS | AsterArt.TARGET, self, true)
	for x: float in [-1.604, 1.604]:
		AsterArt.box(self, Vector3(.068, 2.32, .69), Vector3(x, -.10, -.392), AsterArt.PALE)
		AsterArt.box(self, Vector3(.035, 1.76, .03), Vector3(x, .12, -.038), AsterArt.CYAN, true)
	AsterArt.box(self, Vector3(3.205, .128, .59), Vector3(0, -.682, -.362), AsterArt.DARK)
	AsterArt.box(self, Vector3(3.20, .177, .092), Vector3(0, .953, -.126), AsterArt.DARK)
	var caption := AsterArt.lettering(self, "КП    /    ВИДЕОНАБЛЮДЕНИЕ", Vector3(0, .944, -.067), 27, AsterUI.INK)
	caption.pixel_size = .004
	for bank in range(3):
		var x := (bank - 1) * 1.042
		AsterArt.box(self, Vector3(.997, .446, .099), Vector3(x, -.975, -.135), AsterArt.DARK)
		for vent in range(5):
			AsterArt.box(self, Vector3(.66, .023, .026), Vector3(x - .096, -.851 - .06 * vent, -.085), AsterArt.METAL)
		for indicator in range(3):
			AsterArt.box(self, Vector3(.062, .034, .032), Vector3(x + .351, -.854 - .07 * indicator, -.08),
				AsterArt.CYAN if indicator == 0 else AsterArt.AMBER, true)
	for i in Config.CHANNELS.size():
		var view := SubViewport.new()
		view.size = Config.PREVIEW_SIZE
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		view.gui_disable_input = true
		view.audio_listener_enable_3d = false
		view.positional_shadow_atlas_size = 512
		add_child(view)
		var camera := Camera3D.new()
		view.add_child(camera)
		channel(camera, i)
		camera.current = true
		previews.append(view)
		var at := Vector3((i % 3 - 1) * 1.042, .527 - floorf(i / 3.0) * .728, -.067)
		AsterArt.box(self, Vector3(1.021, .703, .097), at + Vector3.FORWARD * .041, AsterArt.DARK)
		var display := Sprite3D.new()
		display.texture = view.get_texture()
		display.pixel_size = .971 / Config.PREVIEW_SIZE.x
		display.layers = DISPLAY_LAYER
		display.position = at + Vector3.UP * .043 + Vector3.BACK * .012
		display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(display)
		screens.append(display)
		var label := AsterArt.lettering(self, "%02d   /   %s" % [i + 1, Config.CHANNELS[i][0]],
			at + Vector3.DOWN * .288 + Vector3.BACK * .012, 21, AsterUI.INK)
		label.pixel_size = .00425
		label.layers = DISPLAY_LAYER

func tick(delta: float, viewer: Camera3D, blocked: bool) -> void:
	if blocked or viewer == null or not _in_sight(viewer):
		_delay = 0.0
		for view in previews:
			if view.render_target_update_mode != SubViewport.UPDATE_DISABLED:
				view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	_delay -= delta
	if _delay > 0.0:
		return
	_delay = Config.PREVIEW_INTERVAL
	for i in previews.size():
		var index := _cursor
		_cursor = (index + 1) % previews.size()
		if viewer.is_position_in_frustum(screens[index].global_position):
			previews[index].render_target_update_mode = SubViewport.UPDATE_ONCE
			frames += 1
			break

func _in_sight(viewer: Camera3D) -> bool:
	var eye := viewer.global_position
	if not AsterCommandLift.INTERIOR.has_point(eye) or eye.x < global_position.x:
		return false
	if eye.distance_squared_to(global_position) > Config.PREVIEW_DISTANCE ** 2:
		return false
	return AsterArt.ray(get_world_3d(), eye, global_position, AsterArt.SOLID).is_empty()
