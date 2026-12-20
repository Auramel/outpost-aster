extends SceneTree

# Run with Godot --script art_source/arsenal/src/rack_portraits.gd
# Bake transparent weapon cards directly from the game meshes.
func _initialize() -> void:
	_render.call_deferred()

func _render() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(832, 304)
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.environment = Environment.new()
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color("#d0d5df")
	camera.environment.ambient_light_energy = .68
	camera.position.z = 3.0
	viewport.add_child(camera)
	for entry in [[Vector3(-38, -28, 0), 1.42, Color("#fff1d8")], [Vector3(-46, 160, 0), 2.9, Color("#a3d8ff")], [Vector3(23, 45, 0), .56, Color("#cbdeed")]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = entry[0]
		light.light_energy = entry[1]
		light.light_color = entry[2]
		viewport.add_child(light)
	for item in ["rifle", "sniper", "launcher", "lmg", "shotgun", "knife", "frag", "pulse"]:
		var requested := OS.get_cmdline_user_args()
		if not requested.is_empty() and item not in requested:
			continue
		var path := "res://assets/art/models/arsenal/%s.glb" % item
		if item == "rifle":
			path = "res://assets/art/models/aster-02/carbine.glb"
		var model := (load(path) as PackedScene).instantiate() as Node3D
		if item == "rifle":
			AsterCarbineModel.dress_display(model)
		else:
			preload("res://scripts/weapon_modules.gd").sync(model, item)
		viewport.add_child(model)
		model.rotation_degrees = Vector3(12, 19, -4)
		var bounds := AABB()
		for piece: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			var box := piece.global_transform * piece.get_aabb()
			bounds = box if not bounds.has_volume() else bounds.merge(box)
		preload("res://scripts/factory_marks.gd").weapon(model, item)
		model.position = -bounds.get_center()
		camera.size = maxf(bounds.size.y, bounds.size.x * viewport.size.y / viewport.size.x) * 1.07
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		image.fix_alpha_edges()
		var result := image.save_png("res://assets/ui/armory/%s.png" % item)
		assert(result == OK)
		model.free()
	viewport.free()
	quit()
