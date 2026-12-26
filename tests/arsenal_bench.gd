extends SceneTree
# Matched foreground sample. Run with a renderer and --disable-vsync, without --fixed-fps.
const GAME := preload("res://scenes/outpost.tscn")
const Catalog := preload("res://scripts/weapon_tuning.gd")
var game: Node
var player: AsterPlayer

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args or not "--settings-file" in args or DisplayServer.get_name() == "headless":
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file") + 1]
	root.content_scale_size = Vector2i(1920,1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.set_physics_process(false)
	game.daylight.set_clock(72., true)
	player = game.player
	player.rotation.y = PI
	player.eye.rotation.x = .035
	for i in 45:
		await RenderingServer.frame_post_draw
	print("ASTER BENCH ", root.get_texture().get_size(), " ", RenderingServer.get_video_adapter_name())
	for pass_id in 2:
		for id in Catalog.Kind.KNIFE:
			var start := Time.get_ticks_usec()
			player.weapons.issue(id)
			var cost := Time.get_ticks_usec() - start
			for i in 24:
				await RenderingServer.frame_post_draw
			var times := PackedFloat64Array()
			var last := Time.get_ticks_usec()
			for i in 90:
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				times.append((now - last) * .001)
				last = now
			times.sort()
			var rig: Node3D = player._rifle_visual if not id else player.weapon_view._model
			var materials := {}
			for part: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
				if part.is_visible_in_tree() and part.mesh:
					for surface in part.mesh.get_surface_count():
						materials[part.get_active_material(surface)] = true
			print("BENCH %d %s p50=%.2f p95=%.2f calls=%d primitives=%d mats=%d issue_us=%d" % [
				pass_id, Catalog.IDS[id], times[44], times[85], Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), materials.size(), cost])
	await _rack_cost()
	current_scene = null
	game.free()
	for i in 5:
		await process_frame
	quit()

func _rack_cost() -> void:
	var rack: Node3D = game.weapon_rack
	var camera := Camera3D.new()
	game.add_child(camera)
	player.set_physics_process(false)
	player._weapon_slot.hide()
	game.hud.hide()
	camera.make_current()
	for distance in [2.4, 8.0]:
		camera.global_position = rack.anchor() + rack.global_basis.z * distance
		camera.look_at(rack.anchor())
		for shown in [true, false]:
			for key in ["carbine", "sniper", "launcher", "lmg", "shotgun"]:
				rack.get_node(key).visible = shown
			for i in 28:
				await RenderingServer.frame_post_draw
			print("RACK distance=%.1f shown=%s calls=%d primitives=%d" % [distance, shown,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
