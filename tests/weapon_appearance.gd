extends SceneTree
# Godot with a renderer, --script tests/weapon_appearance.gd -- --automated [--capture-dir DIR]
# A visible node can be buried under the receiver. Compare the rendered result
# of the factory assembly at obsolete preview ranks, and every repair upgrade.

const Viewer = preload("res://scripts/codex_viewer.gd")
const Weapons = preload("res://scripts/codex_weapons.gd")
const GROUP := preload("res://scripts/codex_catalog.gd").Group.WEAPONS
const VIEW_SIZE := Vector2(1280, 532)
const ANGLES := [Vector2(1.81, .21), Vector2(-1.28, -.16)]
var booth := Viewer.new()
var checks := 0
var failures := 0
var folder := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args or DisplayServer.get_name() == "headless":
		printerr("Use a renderer and --automated for the frame comparisons.")
		quit(2)
		return
	if "--capture-dir" in args:
		folder = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(folder)
	RenderingServer.render_loop_enabled = false
	booth.size = VIEW_SIZE
	root.add_child(booth)
	await process_frame
	for key: StringName in preload("res://scripts/weapon_tuning.gd").IDS:
		await _inspect(key)
	await _inspect(&"repair")
	booth.free()
	print("ASTER APPEARANCE ", checks, " appearance checks, ", failures, " failures")
	# Eight fixed items × five legacy ranks, five visible assemblies, eleven repair upgrades.
	quit(int(failures > 0 or checks != 56))

func _render(angle: Vector2) -> Image:
	booth._orbit = angle
	booth._render()
	# Flush camera, pivot and newly attached children's transforms on the tree.
	await process_frame
	RenderingServer.force_draw(false)
	var image := booth._view.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	return image

func _capture(image: Image, label: String) -> void:
	if folder.is_empty():
		return
	var canvas := Image.create_empty(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8)
	canvas.fill(Color("#20242c"))
	canvas.blend_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ZERO)
	if canvas.save_jpg(folder.path_join(label + ".jpg"), .96) != OK:
		failures += 1

func _different(a: PackedByteArray, b: PackedByteArray) -> bool:
	# Ignore small shading noise. Require multiple changed pixels, sampling
	# one in four in the green and alpha channels for a silhouette or finish change.
	var changed := 0
	for i in range(1, a.size(), 16):
		if absi(a[i] - b[i]) > 12 or absi(a[i+2] - b[i+2]) > 20:
			changed += 1
			if changed >= 5:
				return true
	return false

func _inspect(key: StringName) -> void:
	var tuning := Weapons.make_tuning(key, booth.balance)
	var height := 1.49
	if key in [&"frag", &"pulse"]:
		height = 3.8
	elif key == &"repair":
		height = 2.45
	elif key == &"launcher":
		height = 1.77
	var ranks := []
	ranks.resize(tuning.path_count())
	ranks.fill(0)
	booth.exhibit(GROUP, key, ranks)
	booth._frame.y = height
	var fixed := booth._specimen.transform
	await _render(ANGLES[0])
	var base := [await _render(ANGLES[0]), await _render(ANGLES[1])]
	if not _different(base[0].get_data(), base[1].get_data()):
		printerr("FAIL identical camera angles ", key)
		failures += 1
	var repeat := await _render(ANGLES[1])
	if _different(base[1].get_data(), repeat.get_data()):
		printerr("FAIL unstable reference frame ", key)
		failures += 1
	_capture(base[0], key + "-base")
	_capture(base[1], key + "-back-base")
	if key != &"repair":
		# Old preview data must never add, remove or scale a factory module.
		for rank in range(1, AsterTuning.MAX_LEVEL + 1):
			ranks.fill(rank)
			booth.exhibit(GROUP, key, ranks)
			booth._frame.y = height
			checks += 1
			for i in ANGLES.size():
				var image := await _render(ANGLES[i])
				if _different(base[i].get_data(), image.get_data()):
					printerr("FAIL preview changed fixed weapon ", key, " at ", rank)
					failures += 1
		if key in [&"knife", &"frag", &"pulse"]:
			return
		var changed := false
		var retired := booth._specimen.find_children("*_R*", "MeshInstance3D", true, false)
		if not retired.is_empty():
			printerr("FAIL obsolete overlays ", key)
			failures += 1
		var witness := {&"rifle":"Optic", &"sniper":"Scope", &"shotgun":"Magazine", &"lmg":"Foregrip", &"launcher":"Sling"}
		var fitted := booth._specimen.find_child(witness[key], true, false) as MeshInstance3D
		if fitted:
			fitted.hide()
		for i in ANGLES.size():
			var image := await _render(ANGLES[i])
			changed = changed or _different(base[i].get_data(), image.get_data())
		checks += 1
		if not changed:
			printerr("FAIL no visible factory modules ", key)
			failures += 1
		return
	for path in tuning.path_count():
		ranks.fill(0)
		var prev := base.duplicate()
		for rank in range(1, tuning.level_cap(path) + 1):
			ranks[path] = rank
			booth.exhibit(GROUP, key, ranks)
			booth._specimen.transform = fixed
			booth._frame.y = height
			var changed := false
			for i in ANGLES.size():
				var image := await _render(ANGLES[i])
				if not changed:
					changed = _different(prev[i].get_data(), image.get_data())
				prev[i] = image
			checks += 1
			if not changed:
				printerr("FAIL no visible change ", key, " branch ", path, " rank ", rank)
				failures += 1
		await process_frame
	for rank in range(1, AsterTuning.MAX_LEVEL + 1):
		for path in tuning.path_count():
			ranks[path] = mini(rank, tuning.level_cap(path))
		booth.exhibit(GROUP, key, ranks)
		booth._frame.y = height
		_capture(await _render(ANGLES[0]), "%s-r%d" % [key, rank])
		_capture(await _render(ANGLES[1]), "%s-back-r%d" % [key, rank])
