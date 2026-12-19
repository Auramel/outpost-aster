extends SceneTree
# Run with Godot --script art_source/build_codex_previews.gd, then --headless --import.
const Viewer = preload("res://scripts/codex_viewer.gd")
const FOLDER := "res://assets/ui/codex/"
const GROUPS := [AsterFaunaModels.FAMILIES, ["repair"], AsterTurretMeshes.FLEET]

func _initialize() -> void:
	_render_icons.call_deferred()

func _render_icons() -> void:
	if DisplayServer.get_name() == "headless":
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	var model := Viewer.new()
	model.size = Vector2(428, 292)
	root.add_child(model)
	var requested := OS.get_cmdline_user_args()
	for group in GROUPS.size():
		for key: String in GROUPS[group]:
			if not requested.is_empty() and key not in requested:
				continue
			model.exhibit(group, key, [])
			await process_frame
			for i in 3:
				model._view.render_target_update_mode = SubViewport.UPDATE_ONCE
				RenderingServer.force_draw(false)
			var image := model._view.get_texture().get_image()
			if not image or not image.get_used_rect().has_area():
				printerr("No model for ", key)
				quit(1)
				return
			image.resize(214, 146, Image.INTERPOLATE_LANCZOS)
			if image.save_png(FOLDER + key + ".png") != OK:
				quit(1)
				return
	model.free()
	quit(0)
