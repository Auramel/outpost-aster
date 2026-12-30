extends SceneTree
# Godot with a renderer, --script tests/barkhan_gallery.gd -- --automated --capture-dir DIR
# One preview, the encyclopedia's own lights and fixed orthographic scales.
const Body = preload("res://scripts/operator_body.gd")
const Viewer = preload("res://scripts/codex_viewer.gd")
const ANGLES := {"front": PI, "side": PI*.5, "back": 0.}
const SIZE := Vector2i(1080, 1440)
var booth := Viewer.new()
var figure: Node3D
var folder := ""
var failed := 0
var count := 0

func _initialize() -> void:
	_run.call_deferred()

func _expect(condition: bool, label: String) -> void:
	if not condition:
		failed += 1
		printerr("FAIL ", label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var flag := args.find("--capture-dir")
	if "--automated" not in args or flag < 0 or flag+1 >= args.size() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	folder = args[flag+1]
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		quit(2)
		return
	RenderingServer.render_loop_enabled = false
	booth.size = Vector2(SIZE)
	booth.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(booth)
	await process_frame
	figure = Body.preview(booth._pivot)
	booth._camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	booth._camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_check_kit()
	if failed == 0:
		await _turn("standard")
		await _capture("face", PI, true)
		await _capture("cheek", PI*.78, true)
		await _capture("nape", 0., true)
		await _capture("full-carrier", PI - .48, false, true)
		await _capture("back-detail", -.64, false, true)
	booth.free()
	await process_frame
	print("ASTER BARKHAN images=", count, " failures=", failed)
	quit(int(failed > 0 or count != 8))

func _check_kit() -> void:
	var keys := ["Helmet", "Cuirass", "Arms", "Lowerbody", "LeftSleeve"]
	for mesh in figure.find_children("*", "MeshInstance3D", true, false):
		if mesh.skin:
			_expect(String(mesh.name) in keys and mesh.visible, "only fixed kit " + mesh.name)
	var meshes := {}
	for key: String in keys:
		var mesh := figure.find_child(key, true, false) as MeshInstance3D
		_expect(mesh != null and mesh.skin != null and mesh.mesh != null, key + " skinned")
		meshes[key] = mesh
	var rigs := figure.find_children("*", "Skeleton3D", true, false)
	_expect(rigs.size() == 1 and rigs[0].get_bone_count() == 59, "skeleton")
	_expect(figure.find_children("FactoryMark", "MeshInstance3D", true, false).size() == 1, "nape stamp")
	if failed:
		return
	# Bind-space extents before the common body scale, including the final armor.
	_expect(meshes.Cuirass.mesh.get_aabb().end.z <= .1801, "carrier depth")
	_expect(meshes.Helmet.mesh.get_aabb().end.y < 1.90, "no raised tubes")

func _turn(label: String) -> void:
	for key: String in ANGLES:
		await _capture(label + "-" + key, ANGLES[key], false)

func _capture(label: String, angle: float, detail: bool, torso := false) -> void:
	booth._pivot.rotation.y = angle
	booth._camera.position.y = 1.56 if detail else .845
	booth._camera.size = .45 if detail else 1.86
	if torso:
		booth._camera.position.y = 1.18
		booth._camera.size = 1.30
	for i in 3:
		booth._view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await process_frame
		RenderingServer.force_draw(false)
	var image := booth._view.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	var bounds := image.get_used_rect()
	_expect(image.get_size() == SIZE and bounds.size.y > 640, label + " image")
	if torso:
		_expect(bounds.position.x > 0 and bounds.end.x < SIZE.x and bounds.position.y > 0, label + " crop")
	elif not detail:
		_expect(Rect2i(Vector2i.ONE, SIZE - Vector2i(2, 2)).encloses(bounds), label + " crop")
	var card := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	card.fill(Color("#20242c"))
	card.blend_rect(image, Rect2i(Vector2i.ZERO, SIZE), Vector2i.ZERO)
	_expect(card.save_jpg(folder.path_join(label + ".jpg"), .97) == OK, label + " save")
	count += 1
