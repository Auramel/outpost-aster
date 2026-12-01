extends SceneTree
## Run with the graphical Godot executable and --script res://art_source/bake_terminal_models.gd.

const OUTPUT := "res://assets/art/terminal"
const TURRET_OUTPUT := "res://assets/art/turrets"
const TURRET_VIEWS := [Vector3(0.9, 0.47, -1), Vector3(1, 0.54, -0.75),
	Vector3(0.72, 0.55, -1), Vector3(0.66, 0.64, -1), Vector3(0.85, 0.57, -1)]
const VIEWS := {
	&"rifle": Vector3(1, 0.52, -0.52),
	&"repair": Vector3(1, 0.65, -0.58),
	&"operator": Vector3(0.82, 0.56, -1),
	&"drone": Vector3(0.84, 1.12, -1),
	&"robot": Vector3(0.76, 0.67, -1),
	&"depot": Vector3(0.72, 0.56, 1),
	&"warehouse": Vector3(0.72, 0.56, 1),
	&"wall": Vector3(0.74, 0.62, 1),
	&"gate": Vector3(0.62, 0.49, 1),
	&"bunker_gate": Vector3(0.62, 0.50, 1),
	&"crate": Vector3(0.84, 0.78, -1),
}

var _viewport := SubViewport.new()
var _stage := Node3D.new()
var _camera := Camera3D.new()

func _initialize() -> void:
	call_deferred(&"_bake")

func _bake() -> void:
	root.add_child(_viewport)
	_viewport.size = Vector2i(288, 192)
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.add_child(_stage)
	_viewport.add_child(_camera)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.far = 120
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("#a9bbcf")
	environment.environment.ambient_light_energy = 0.92
	_viewport.add_child(environment)
	_light(Vector3(-40, 138, 0), Color("#fff0da"), 2.30)
	_light(Vector3(-42, -33, 0), Color("#b3d9ff"), 1.40)
	var arguments := OS.get_cmdline_user_args()
	if "--turret-icons" in arguments or "--stinger-icon" in arguments or "--thresher-icon" in arguments:
		for kind in range(AsterTurretMeshes.FILES.size()):
			if "--stinger-icon" in arguments and kind != AsterTurret.Type.STINGER:
				continue
			if "--thresher-icon" in arguments and kind != AsterTurret.Type.THRESHER:
				continue
			_preview_turret(kind)
			var output := TURRET_OUTPUT.path_join("turret_%d.png" % (kind + 1))
			if not await _save_model(TURRET_VIEWS[kind], output):
				quit(1)
				return
		quit()
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for name in VIEWS:
		match name:
			&"rifle":
				AsterModels.attach(_stage, &"carbine")
				AsterModels.attach(_stage, &"carbine_magazine", AsterPlayer.MAGAZINE_SEAT)
			&"operator":
				AsterModels.attach(_stage, &"operator_armor")
			&"robot":
				AsterEngineer.build_model(_stage)
			&"depot":
				AsterModels.attach(_stage, &"engineer_garage")
				AsterEngineer.build_model(_stage).position = Vector3(0.85, 0, 1.47)
			&"warehouse":
				AsterModels.attach(_stage, &"supply")
			&"gate", &"bunker_gate":
				var bunker: bool = name == &"bunker_gate"
				AsterModels.attach(_stage, &"gate_frame", Vector3.ZERO, Vector3(1.4, 1.31, 1) if bunker else Vector3(1, 0.82, 1))
				AsterModels.attach(_stage, &"gate_panels", Vector3.ZERO, Vector3(1.4, 1.32, 1) if bunker else Vector3(1, 0.92, 1))
			&"crate":
				AsterModels.attach(_stage, &"turret_cartridge")
			_:
				AsterModels.attach(_stage, name)
		if not await _save_model(VIEWS[name], OUTPUT.path_join(String(name) + ".png")):
			quit(1)
			return
	quit()

func _preview_turret(kind: int) -> void:
	var head := Node3D.new()
	var carriage := Node3D.new()
	_stage.add_child(head)
	head.add_child(carriage)
	if kind == AsterTurret.Type.DREADNOUGHT:
		head.position.y = 0.72
		carriage.position = Vector3(0, 0.56, -0.47)
		AsterTurretMeshes.attach(_stage, kind, &"dreadnought_ring")
		AsterTurretMeshes.attach(head, kind, &"dreadnought_housing")
		AsterTurretMeshes.attach(carriage, kind, &"dreadnought_barrels")
		AsterTurretMeshes.attach(head, kind, &"dreadnought_optic")
		return
	var parts: Array = AsterTurret.MODEL_PARTS[kind]
	head.position.y = AsterTurret.HEAD_HEIGHTS[kind]
	carriage.rotation_degrees.x = AsterTurret.REST_ELEVATIONS[kind]
	AsterTurretMeshes.attach(_stage, kind, parts[0])
	AsterTurretMeshes.attach(head, kind, parts[1])
	AsterTurretMeshes.attach(carriage, kind, parts[2])
	if kind == AsterTurret.Type.STINGER:
		AsterTurretMeshes.attach(carriage, kind, &"stinger_breech")
	if kind == AsterTurret.Type.THRESHER:
		AsterTurretMeshes.attach(head, kind, &"thresher_sight")
		AsterTurretMeshes.attach(head, kind, &"thresher_feed")
		AsterTurretMeshes.attach(carriage, kind, &"thresher_left")
		AsterTurretMeshes.attach(carriage, kind, &"thresher_right")
	else:
		var family: String = AsterTurretMeshes.FLEET[kind]
		AsterTurretMeshes.attach(head, kind, StringName(family + "_optic"))
		AsterTurretMeshes.attach(head, kind, StringName(family + "_supply"), Vector3(0, 0.02, 0.74))

func _save_model(direction: Vector3, output: String) -> bool:
	_frame(direction)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var thumbnail := _viewport.get_texture().get_image()
	thumbnail.resize(144, 96, Image.INTERPOLATE_LANCZOS)
	var saved := thumbnail.save_png(output) == OK
	if not saved:
		printerr("Could not save ", output)
	for child in _stage.get_children():
		child.free()
	return saved

func _light(angles: Vector3, tint: Color, strength: float) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = angles
	light.light_color = tint
	light.light_energy = strength
	_viewport.add_child(light)

func _frame(direction: Vector3) -> void:
	_camera.look_at_from_position(direction.normalized() * 36.0, Vector3.ZERO)
	var camera_basis := _camera.basis
	var camera_bounds := AABB()
	var framed := false
	for mesh: MeshInstance3D in _stage.find_children("*", "MeshInstance3D", true, false):
		var bounds := mesh.get_aabb()
		for corner in range(8):
			var point := camera_basis.inverse() * (mesh.global_transform * bounds.get_endpoint(corner))
			camera_bounds = camera_bounds.expand(point) if framed else AABB(point, Vector3.ZERO)
			framed = true
	_camera.position += camera_basis * camera_bounds.get_center()
	_camera.size = maxf(camera_bounds.size.y, camera_bounds.size.x * 2.0 / 3.0) * 1.10
