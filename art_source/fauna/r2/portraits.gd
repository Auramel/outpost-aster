extends SceneTree
# Godot --script art_source/fauna/r2/portraits.gd -- --capture-dir <absolute directory>
# Reuse the codex light rig, camera, membrane finish and actual multipart specimens.
const Viewer := preload("res://scripts/codex_viewer.gd")
const Kind = AsterBug.Kind
const LIMIT := Vector2i(290, 195)

func _initialize() -> void:
	_render.call_deferred()

func _pose(booth: Viewer) -> void:
	var bug := booth._specimen as AsterBug
	var angle := Vector2(.93, .26)
	match bug.kind:
		Kind.GROUND:
			angle = Vector2(.77, .31)
		Kind.TANK, Kind.SUPER_TANK:
			angle = Vector2(.74, .29)
		Kind.CATAPULT:
			var thrower := bug as AsterSpecialBug
			thrower._rock.position = thrower._look.to_local(thrower._scoop_socket.global_position)
			thrower._rock.show()
			angle = Vector2(.94, .30)
		Kind.FLYER, Kind.KAMIKAZE, Kind.TRANSPORTER:
			angle = Vector2(.63, .30)
			if bug.kind == Kind.KAMIKAZE:
				angle = Vector2(.82, .31)
		Kind.THUNDERWING:
			bug.rig.pose(.06)
			angle = Vector2(.52, .065)
		Kind.STORMCALLER:
			bug.rig.pose(2.)
			angle = Vector2(.38, .20)
		Kind.STARBREAKER:
			bug.rig.pose(.98)
			angle = Vector2(.87, .23)
		Kind.REAPER:
			angle = Vector2(.80, .16)
	booth._orbit = Vector2(PI - angle.x, angle.y)
	booth._render()
	# Reduce foreshortening of the closest legs and claws in the small icons.
	booth._pivot.scale = Vector3.ONE * .54

# Fit the complete posed silhouette, including legs, wing tips and the sling.
# The tight alpha crop below is independent of empty corners in the mesh boxes.
func _frame(booth: Viewer) -> bool:
	var camera := booth._camera
	var half_height := 0.
	for piece in (booth._specimen as AsterBug)._parts:
		var mesh: MeshInstance3D = piece.visual
		if not mesh.is_visible_in_tree() or not mesh.mesh:
			return false
		var placement := camera.global_transform.affine_inverse() * mesh.global_transform
		var bounds := mesh.get_aabb()
		for i in 8:
			var corner := placement * bounds.get_endpoint(i)
			var extent := maxf(absf(corner.y), absf(corner.x) / LIMIT.aspect())
			half_height = maxf(half_height, extent / -corner.z)
	camera.fov = rad_to_deg(2. * atan(half_height * 1.03))
	return half_height > 0.

func _portrait(booth: Viewer, path: String) -> bool:
	if not _frame(booth):
		return false
	booth._view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for frame in 3:
		await RenderingServer.frame_post_draw
	var image := booth._view.get_texture().get_image()
	var box := image.get_used_rect()
	if not box.has_area() or not Rect2i(Vector2i.ZERO, image.get_size()).encloses(box.grow(2)):
		return false
	image = image.get_region(box.grow(2))
	image.fix_alpha_edges()
	var ratio := minf(float(LIMIT.x) / image.get_width(), float(LIMIT.y) / image.get_height())
	image.resize(roundi(ratio * image.get_width()), roundi(ratio * image.get_height()), Image.INTERPOLATE_LANCZOS)
	print(path.get_file(), " ", image.get_size())
	return image.save_png(path) == OK

func _render() -> void:
	var args := OS.get_cmdline_user_args()
	var index := args.find("--capture-dir")
	if DisplayServer.get_name() == "headless" or index < 0 or index + 1 >= args.size():
		printerr("A renderer and --capture-dir <absolute directory> are required.")
		quit(1)
		return
	var folder := args[index + 1]
	if not folder.is_absolute_path() or DirAccess.make_dir_recursive_absolute(folder) != OK:
		printerr("Cannot open portrait directory ", folder)
		quit(1)
		return
	var booth := Viewer.new()
	booth.size = LIMIT * 6
	booth.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(booth)
	booth._camera.environment.tonemap_exposure = .61
	for key: String in AsterFaunaModels.FAMILIES:
		booth.exhibit(0, key, [])
		_pose(booth)
		if not await _portrait(booth, folder.path_join(key + ".png")):
			printerr("Incomplete portrait ", key)
			booth.free()
			quit(1)
			return
	booth.free()
	quit()
