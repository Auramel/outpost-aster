extends SceneTree
# --fixed-fps 60 --script tests/mark_gallery.gd -- --automated --capture-dir DIR [--wide] [--only key,key]
# Use the actual book and its drag/wheel controls. No camera or mesh replacement.
const Book = preload("res://scripts/codex.gd")
const Layout = preload("res://scripts/stamp_layout.gd")
var book: Book
var out: String
var failed := 0
var count := 0
var resolution := Vector2i(1920,1080)

func _initialize() -> void:
	_run.call_deferred()

func _expect(condition: bool, label: String) -> void:
	if not condition:
		failed += 1
		printerr("FAIL ", label)

func _capture(label: String) -> void:
	for frame in 4:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	_expect(image.get_size() == resolution and image.save_jpg(out.path_join(label + ".jpg"), .96) == OK, label)
	count += 1

func _drag(left: bool, by: Vector2) -> void:
	var mouse := InputEventMouseMotion.new()
	mouse.button_mask = MOUSE_BUTTON_MASK_LEFT if left else MOUSE_BUTTON_MASK_RIGHT
	mouse.relative = by
	book._viewer._gui_input(mouse)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--capture-dir" not in args or DisplayServer.get_name() == "headless":
		quit(2)
		return
	if "--wide" in args:
		resolution = Vector2i(3440,1440)
	out = args[args.find("--capture-dir")+1]
	var subset := args[args.find("--only")+1].split(",") if "--only" in args else PackedStringArray()
	DirAccess.make_dir_recursive_absolute(out)
	AsterSettings.config_path = out.path_join("profile.cfg")
	root.content_scale_size = resolution
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	RenderingServer.render_loop_enabled = false
	var menu := preload("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	for frame in 5:
		await process_frame
	menu._codex_button.pressed.emit()
	await process_frame
	book = menu.get_child(-1) as Book
	for group in [1,2,3]:
		book.select_group(group)
		for index in book._items.size():
			var key := String(book._catalog.groups[group][index].key)
			if not subset.is_empty() and not key in subset:
				continue
			book.select_entry(index)
			await _capture("base-" + key)
			await _inspect(key, "stamp-")
			if book._max_button.is_visible_in_tree() and key in Layout.STAMPS:
				book._max_button.set_pressed_no_signal(true)
				book._toggle_maximum()
				await _capture("max-" + key)
				await _inspect(key, "tuned-")
	book.queue_free()
	current_scene = null
	menu.queue_free()
	for frame in 8:
		await process_frame
		OS.delay_msec(15)
	print("ASTER GALLERY ",resolution, " images=", count," failures=",failed)
	quit(int(failed != 0))

func _inspect(key: String, prefix: String) -> void:
	var v := book._viewer
	var marks := v._specimen.find_children("FactoryMark", "MeshInstance3D", true, false)
	if key not in Layout.STAMPS:
		_expect(marks.is_empty(), "clean hull " + key)
		return
	var xy := Vector3.ZERO
	var width := 0.
	var normal := Vector3.ZERO
	if key in ["rifle", "sniper", "lmg", "shotgun", "launcher"]:
		var anchor := v._specimen.find_child("Mark", true, false) as Node3D
		_expect(marks.is_empty() and anchor != null, "integral stamp " + key)
		if not anchor:
			return
		xy = anchor.global_position
		normal = anchor.global_basis.z.normalized()
		width = anchor.global_basis.x.length() * (.134 if key == "launcher" else .082)
	elif key == "mine":
		var charge := v._specimen.get_child(0) as MeshInstance3D
		_expect(charge.mesh.has_meta(&"product_key"), "mine has stencil")
		xy = charge.to_global(Vector3(.107,.12,.258))
		normal = Vector3(0.,1.,.18)
		width = charge.global_basis.x.length() * .15
	else:
		_expect(marks.size() == 1, "one stamp " + key)
		if marks.size() != 1:
			return
		var mark := marks[0] as MeshInstance3D
		_expect(mark.is_visible_in_tree() and mark.get_meta(&"product_key") == key, "visible " + key)
		xy = mark.to_global(mark.get_aabb().get_center())
		normal = mark.global_basis.z.normalized()
		width = mark.global_basis.x.length() * mark.get_aabb().size.x
	var local_point := v._pivot.to_local(xy)
	normal = v._pivot.basis.inverse() * normal
	var angle := Vector2(atan2(-normal.x, normal.z) + .09, asin(normal.normalized().y) + .055)
	if key == "mine":
		angle = Vector2(-PI/8.,1.43)
	_drag(true, (angle - v._orbit) * Vector2(1.,-1.)/.009)
	var point := v._pivot.to_global(local_point)
	var height := maxf(v._frame.x / v.size.aspect(), v._frame.y)
	var zoom := minf(23., maxf(1., .96 * height / maxf(.001, width)))
	var wheel := InputEventMouseButton.new()
	wheel.position = v.size*.5
	wheel.pressed = true
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.factor = log(zoom)/log(1.14)
	v._gui_input(wheel)
	_drag(false, Vector2(-point.x,point.y)*v.size.y/height*v._zoom)
	print(prefix, key, " zoom=", snappedf(v._zoom,.01), " pan=", v._pan, " center=",point)
	await _capture(prefix+key)
	v.reset_view()
