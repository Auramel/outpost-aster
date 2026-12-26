extends SceneTree
# Godot with a renderer, --script tests/barkhan_gallery.gd -- --automated --capture-dir DIR
# One preview, the encyclopedia's own lights and two fixed orthographic scales.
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
	figure = Body.preview(booth._pivot, 0, false)
	booth._camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	booth._camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_check_switches()
	if failed == 0:
		for rank in range(6):
			Body.fit(figure, rank, false)
			await _turn("armor-%d" % rank)
		for sealed in [false, true]:
			Body.fit(figure, 5, sealed, 5, true)
			await _turn("full-sealed" if sealed else "full-cloth")
			for thermal in [false, true]:
				Body.fit(figure, 5, sealed, 5, thermal)
				var label := "sealed" if sealed else "cloth"
				if thermal:
					label += "-thermal"
				await _capture("face-" + label, PI, true)
				await _capture("cheek-" + label, PI*.78, true)
		await _capture("nape", 0., true)
	booth.free()
	await process_frame
	print("ASTER BARKHAN images=", count, " failures=", failed)
	quit(int(failed > 0 or count != 33))

func _check_switches() -> void:
	var keys := ["Helmet", "Cuirass", "Arms", "Lowerbody", "LeftSleeve", "LeftGuard",
			"Seal", "WristSeal", "Balaclava", "Thermal", "ThighGuard"]
	for i in range(1, 6):
		keys.append("Rank%d" % i)
		keys.append("Medical%d" % i)
	var meshes := {}
	for key: String in keys:
		var mesh := figure.find_child(key, true, false) as MeshInstance3D
		_expect(mesh != null and mesh.skin != null and mesh.mesh != null, key + " skinned")
		meshes[key] = mesh
	var rigs := figure.find_children("*", "Skeleton3D", true, false)
	_expect(rigs.size() == 1 and rigs[0].get_bone_count() == 43, "skeleton")
	_expect(figure.find_children("FactoryMark", "MeshInstance3D", true, false).size() == 1, "nape stamp")
	if failed:
		return
	for rank in range(6):
		for medical in range(6):
			for sealed in [false, true]:
				for thermal in [false, true]:
					Body.fit(figure, rank, sealed, medical, thermal)
					for i in range(1, 6):
						_expect(meshes["Rank%d" % i].visible == (rank >= i), "armor")
						_expect(meshes["Medical%d" % i].visible == (medical >= i), "medical")
					_expect(meshes.Helmet.visible and meshes.Balaclava.visible != sealed, "goggles and cloth")
					_expect(meshes.Seal.visible == sealed and meshes.WristSeal.visible == sealed, "seal")
					_expect(meshes.Thermal.visible == thermal, "thermal")
					_expect(meshes.LeftGuard.visible == (rank >= 4), "left guard")
					_expect(meshes.ThighGuard.visible == (rank >= 5), "thigh guard")

func _turn(label: String) -> void:
	for key: String in ANGLES:
		await _capture(label + "-" + key, ANGLES[key], false)

func _capture(label: String, angle: float, detail: bool) -> void:
	booth._pivot.rotation.y = angle
	booth._camera.position.y = 1.56 if detail else .845
	booth._camera.size = .45 if detail else 1.86
	for i in 3:
		booth._view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await process_frame
		RenderingServer.force_draw(false)
	var image := booth._view.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	var bounds := image.get_used_rect()
	_expect(image.get_size() == SIZE and bounds.size.y > 640, label + " image")
	if not detail:
		_expect(Rect2i(Vector2i.ONE, SIZE - Vector2i(2, 2)).encloses(bounds), label + " crop")
	var card := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	card.fill(Color("#20242c"))
	card.blend_rect(image, Rect2i(Vector2i.ZERO, SIZE), Vector2i.ZERO)
	_expect(card.save_jpg(folder.path_join(label + ".jpg"), .97) == OK, label + " save")
	count += 1
