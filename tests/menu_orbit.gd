extends SceneTree
# --script tests/menu_orbit.gd -- --automated --settings-file PATH [--capture-dir DIR]
const MENU := preload("res://scenes/main_menu.tscn")
var menu: Control
var orbit: Node3D
var outlines := {}
var folder := ""
var checks := 0
var failed := {}

func _initialize() -> void:
	_run.call_deferred()

func _expect(condition: bool, label: String) -> void:
	checks += 1
	if not condition and not failed.has(label):
		failed[label] = orbit._elapsed
		printerr("FAIL ",label," at ",orbit._elapsed," s")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--settings-file" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	if "--capture-dir" in args and DisplayServer.get_name()!="headless":
		folder = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(folder)
	RenderingServer.render_loop_enabled = false
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	menu = MENU.instantiate()
	root.add_child(menu)
	current_scene = menu
	orbit = menu.get_node("Orbit")
	orbit.set_process(false)
	var wing := 0
	var drives := 0
	for ship in orbit._ships:
		var model: Mesh = ship.mesh.mesh
		drives += ship.jets.multimesh.instance_count
		if not outlines.has(model):
			outlines[model] = _outline(model)
		if ship.wing.is_finite():
			wing += 1
		_expect(ship.engines!=null and ship.engines.emission.b>ship.engines.emission.r,"cold exhaust")
	_expect(outlines.size()==6 and wing==3 and orbit._ships.size()==9,"six classes and a three-fighter flight")
	_expect(drives==33 and orbit._lights.size()==6,"all nozzles, local light on flagship only")
	orbit.apply_quality({"lighting":0, "shadows":0, "effects":0})
	_expect(not orbit._lights[0].visible and not orbit._environment.glow_enabled,"low light profile")
	menu._apply_graphics()
	for resolution in [Vector2i(1920,1080),Vector2i(3440,1440)]:
		root.content_scale_size = resolution
		for i in 8:
			await process_frame
			if not folder.is_empty():
				RenderingServer.force_draw(false)
		await _cycle(resolution)
		menu._options.pressed.emit()
		_expect(menu._settings.visible and not menu._home.visible,"options")
		menu._settings._back.pressed.emit()
		_expect(menu._home.visible and menu._start.has_focus(),"return to menu")
	current_scene = null
	menu.queue_free()
	for i in 8:
		await process_frame
	print("ASTER MENU ORBIT checks=",checks," failures=",failed.size())
	quit(int(not failed.is_empty()))

# Enclose each longitudinal slice separately. A whole-hull AABB includes
# empty space alongside the bow and would hide valid staggered formations.
func _outline(model: Mesh) -> PackedVector3Array:
	var bounds := model.get_aabb()
	var slices := {}
	for surface in model.get_surface_count():
		var vertices: PackedVector3Array = model.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for v in vertices:
			var key := int((v.z - bounds.position.z) * 12. / bounds.size.z)
			if not slices.has(key):
				slices[key] = AABB(v,Vector3.ZERO)
			slices[key] = slices[key].expand(v)
	var points := PackedVector3Array()
	for box: AABB in slices.values():
		for corner in 8:
			points.append(box.get_endpoint(corner))
	return points

func _cycle(resolution: Vector2i) -> void:
	var home: Rect2 = menu._home.get_global_rect()
	var screen := Rect2(Vector2.ZERO,resolution)
	var camera: Camera3D = orbit._camera
	_expect(camera.current and root.get_visible_rect()==screen,"camera and viewport")
	orbit._elapsed = 0.
	orbit._planet_angle = 0.
	orbit._wind = Vector2.ZERO
	orbit._process(0.)
	var previous := {}
	var first: MeshInstance3D = orbit._ships[0].mesh
	var sight := first.global_position.direction_to(camera.global_position)
	var facing := first.global_basis.orthonormalized()
	_expect(facing.z.dot(sight)>.35 and facing.y.dot(sight)>.25,"flagship stern and upper deck")
	# Sample three passes. The line's slower drift continues through the wrap.
	for step in range(3*int(orbit.FLIGHT_PERIOD)*5+1):
		if step>0:
			orbit._process(.2)
		var hulls: Array[PackedVector2Array] = []
		for i in orbit._ships.size():
			var ship = orbit._ships[i]
			var mesh: MeshInstance3D = ship.mesh
			var points := PackedVector2Array()
			for vertex in outlines[mesh.mesh]:
				points.append(camera.unproject_position(mesh.to_global(vertex)))
			var hull := Geometry2D.convex_hull(points)
			var rect := Rect2(hull[0],Vector2.ZERO)
			for point in hull:
				rect = rect.expand(point)
			if step==0 or not ship.wing.is_finite():
				_expect(screen.encloses(rect),"in frame %d" % i)
			_expect(not rect.intersects(home),"clear of controls %d" % i)
			for j in i:
				_expect(Geometry2D.intersect_polygons(hull,hulls[j]).is_empty(),"separate ships %d and %d" % [i,j])
			hulls.append(hull)
			if ship.wing.is_finite() and step>0:
				var last: Rect2 = previous[i]
				if screen.intersects(last) or screen.intersects(rect):
					_expect(rect.get_center().x>last.get_center().x,"continuous flypast %d" % i)
			previous[i] = rect
		if not folder.is_empty() and step in [0,20,55,110]:
			for i in 3:
				await process_frame
				RenderingServer.force_draw(false)
			var image := root.get_texture().get_image()
			var name := "%d-%02d.jpg" % [resolution.x,roundi(orbit._elapsed)]
			_expect(image.get_size()==resolution and image.save_jpg(folder.path_join(name),.95)==OK,name)
	print("Fleet ",resolution," checks=",checks," failures=",failed.size())
