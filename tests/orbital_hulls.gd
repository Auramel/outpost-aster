extends SceneTree
# --script tests/orbital_hulls.gd -- --automated --settings-file FILE [--capture-dir DIR]
const CLASSES := ["cruiser","carrier","frigate","escort","corvette","fighter"]
var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--settings-file" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	var output := ""
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
		root.content_scale_size = Vector2i(1600,900)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		root.msaa_3d = Viewport.MSAA_4X
		RenderingServer.render_loop_enabled = false
	var stage := Node3D.new()
	root.add_child(stage)
	var camera := Camera3D.new()
	stage.add_child(camera)
	camera.fov = 22.
	camera.environment = Environment.new()
	var env := camera.environment
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#070c16")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#c7dbff")
	env.ambient_light_energy = .29
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	var sun := DirectionalLight3D.new()
	stage.add_child(sun)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 145.
	sun.shadow_bias = .028
	sun.light_energy = 1.12
	sun.light_color = Color("#fff1de")
	var model := MeshInstance3D.new()
	stage.add_child(model)
	for key: String in CLASSES:
		var outer := AABB()
		for close in [false,true]:
			var path := ("res://assets/art/menu/aster_menu_" if close else "res://assets/art/models/aster_orbital_")+key+".glb"
			var source := load(path) as PackedScene
			var mesh := AsterModels.mesh_from_scene(source)
			var box := mesh.get_aabb()
			var count := 0
			var painted := 0
			var lamps := 0
			_check(mesh.get_surface_count() <= 4,path+" materials")
			for i in mesh.get_surface_count():
				var material := mesh.surface_get_material(i) as StandardMaterial3D
				count += mesh.surface_get_array_index_len(i)/3
				if material.resource_name == "OrbitalPaint":
					_check(material.vertex_color_use_as_albedo and material.normal_enabled and material.albedo_texture.get_image().get_mipmap_count() == 10,path+" plating")
					var colors: PackedColorArray = mesh.surface_get_arrays(i)[Mesh.ARRAY_COLOR]
					for color in colors:
						if color.r > color.g*2.:
							painted += 1
				if material.resource_name == "IceLamp" and material.emission_enabled:
					lamps += 1
			_check(lamps == 1 and painted>0,path+" illuminated drives and painted markings")
			_check(count > 250 and count < (28000 if close else 6800),path+" triangle budget")
			if close:
				_check((box.size-outer.size).length() < box.size.length()*.065,key+" comparable silhouettes")
			else:
				outer = box
			print(key," detail=",close," dimensions=",box.size," triangles=",count," red vertices=",painted)
			if not output.is_empty():
				model.mesh = mesh
				for angle: String in (["bow","stern","keel"] if close else ["flight"]):
					var below := angle == "keel" or angle == "flight"
					var side := -1. if below else 1.
					var eye := Vector3(1.,side*.72,1.30 if angle=="stern" else -.95)
					var target := box.get_center()-Vector3.UP*box.size.y*.04
					camera.look_at_from_position(target+eye.normalized()*box.size.z*1.91,target)
					sun.look_at_from_position(Vector3(.45,side*.8,-.52),Vector3.ZERO)
					await process_frame
					RenderingServer.force_draw(false)
					RenderingServer.force_draw(false)
					var file := output.path_join(key+"-"+angle+".jpg")
					_check(root.get_texture().get_image().save_jpg(file,.96) == OK,file)
	stage.free()
	await process_frame
	print("ORBITAL HULLS checks=",checks," failures=",failures)
	quit(int(failures!=0))

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		print("FAIL ",message)
		failures += 1
