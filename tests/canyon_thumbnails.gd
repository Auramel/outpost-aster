extends SceneTree
# Run with Metal and -- --automated --output-dir <assets/ui/codex>.
const Viewer = preload("res://scripts/codex_viewer.gd")
const Catalog = preload("res://scripts/codex_catalog.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--output-dir" in args or DisplayServer.get_name() == "headless":
		quit(2)
		return
	var folder := args[args.find("--output-dir") + 1]
	var booth := Viewer.new()
	booth.size = Vector2(904, 616)
	root.add_child(booth)
	await process_frame
	var group := Catalog.Group.BUGS if "--bugs" in args else Catalog.Group.EQUIPMENT
	for entry: Dictionary in Catalog.new(null).groups[group]:
		booth.exhibit(group, entry.key, Catalog.levels(entry.get("tuning")))
		booth._render()
		await process_frame
		await RenderingServer.frame_post_draw
		var shot := booth._view.get_texture().get_image()
		shot.convert(Image.FORMAT_RGBA8)
		var bounds := shot.get_used_rect()
		if bounds.size.x < 32 or bounds.size.y < 32:
			printerr("FAIL empty thumbnail ", entry.key)
			quit(1)
			return
		var cropped := shot.get_region(bounds)
		var scale := minf(304. / cropped.get_width(), 203. / cropped.get_height())
		cropped.resize(roundi(cropped.get_width() * scale), roundi(cropped.get_height() * scale), Image.INTERPOLATE_LANCZOS)
		cropped.fix_alpha_edges()
		if cropped.save_png(folder.path_join(String(entry.key) + ".png")) != OK:
			quit(1)
			return
		print("THUMB ", entry.key, " ", bounds)
	booth.queue_free()
	await process_frame
	await RenderingServer.frame_post_draw
	quit()
