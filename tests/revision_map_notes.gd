extends SceneTree

const MAP := "res://scenes/map_review.tscn"
var failures := 0

func _initialize() -> void:
	call_deferred(&"_run")

func _check(condition: bool, words: String) -> void:
	print(("PASS " if condition else "FAIL ") + words)
	if not condition:
		failures += 1

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var file_arg := args.find("--map-notes-file")
	if file_arg < 0 or file_arg == args.size() - 1:
		quit(2)
		return
	var path := args[file_arg + 1]
	var notes := AsterMapNotes.new(path)
	var expected_path := "res://.tools/map_notes.json" if OS.has_feature("editor") else "user://map_notes.json"
	_check(AsterMapNotes.new().path == ProjectSettings.globalize_path(expected_path), "default note path matches editor or export")
	var kept := {"position": Vector3(2, 1, 4), "normal": Vector3.UP, "camera_position": Vector3(20, 12, 31),
		"camera_rotation_degrees": Vector3(-24, 21, 0), "comment": "Сохранённая метка"}
	if "--read-notes" in args:
		_check(notes.load_notes() == OK and notes.notes == [kept], "a separate start restores the one retained note and its exact view")
		quit(failures)
		return
	if FileAccess.file_exists(path):
		quit(2)
		return
	var removed := kept.duplicate()
	removed.position.x += 3
	removed.comment = "Метка для удаления"
	_check(notes.save_note(0, removed) == OK and notes.save_note(1, kept) == OK, "seed two independent notes")
	var map: Node = load(MAP).instantiate()
	root.add_child(map)
	await process_frame
	map._open_note(0, false)
	map._delete.pressed.emit()
	_check(map._confirm_delete.visible and map._pins.size() == 2 and map._list.item_count == 2, "delete requires confirmation")
	map._confirm_delete.hide()
	_check(map._pins.size() == 2 and map._notes.notes.size() == 2, "canceling the confirmation leaves saved data")
	map._confirm_delete.confirmed.emit()
	_check(map._pins.size() == 1 and map._list.item_count == 1 and map._notes.notes == [kept], "confirming deletion updates world, list and notes")
	map._open_note(0, true)
	_check(map._camera.position == kept.camera_position and map._camera.rotation_degrees.is_equal_approx(kept.camera_rotation_degrees), "retained camera still restores")
	map._close_edit()
	var start := FileAccess.get_file_as_string(path)
	var preview := kept.duplicate()
	preview.comment = ""
	map._preview = map._pin(preview, 1, AsterUI.MUTED)
	map._begin_edit(1, preview)
	_check(not map._delete.visible, "an unsaved preview only offers save or cancel")
	map._close_edit()
	_check(start == FileAccess.get_file_as_string(path) and map._preview == null, "canceling a new mark leaves storage unchanged")
	_check(notes.remove_note(0) == ERR_BUSY and start == FileAccess.get_file_as_string(path), "a stale editor cannot erase the retained comment")
	quit(failures)
