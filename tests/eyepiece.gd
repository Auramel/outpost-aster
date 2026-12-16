extends SceneTree

# Repeat overlapping terrain marks from the late 16x capture on both exports.
# This intentionally isolates shading and never substitutes for live combat.
const GAME := preload("res://scenes/outpost.tscn")
const SITES := [
	Vector2(-10.116,29.752), Vector2(-7.307,29.155), Vector2(-9.829,29.510),
	Vector2(-9.070,29.348), Vector2(-7.913,29.775), Vector2(-7.500,28.721),
	Vector2(-7.825,29.469), Vector2(-7.460,29.261), Vector2(-9.299,29.093),
	Vector2(-9.194,28.504), Vector2(-8.770,36.061), Vector2(-8.774,35.924),
	Vector2(-9.251,36.050), Vector2(-9.933,34.970), Vector2(-10.253,36.114),
	Vector2(-9.134,36.145),
]
var game: Node
var args := OS.get_cmdline_user_args()
var directory: String
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	Engine.max_fps = 0
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-eyepiece-%d.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	var hd := "--hd" in args
	var size := Vector2i(1920,1080) if hd else Vector2i(3440,1440)
	await AsterDisplay.apply(root, AsterDisplay.Mode.WINDOWED if hd else AsterDisplay.Mode.FULLSCREEN,size)
	root.content_scale_size = size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	directory = args[args.find("--capture-dir")+1]
	DirAccess.make_dir_recursive_absolute(directory)
	game = GAME.instantiate()
	root.add_child(game)
	paused = true
	game.daylight.set_clock(56.0,true)
	var player: AsterPlayer = game.player
	player.set_tool(AsterPlayer.BINOCULAR_SLOT)
	player.rotation.y = PI + .25
	player.eye.rotation.x = -.19
	player.eye.global_position = Vector3(-14.59697,3.978656,17.30684)
	await physics_frame
	await physics_frame
	var fx: AsterEffects = game.effects
	seed(723)
	for index in SITES.size():
		var at: Vector2 = SITES[index]
		var floor_hit := AsterArt.ray(fx.get_world_3d(),Vector3(at.x,4,at.y),Vector3(at.x,-6,at.y),AsterArt.SOLID | AsterArt.ACCESS)
		if floor_hit.is_empty():
			printerr("FAIL missing ground ",at)
			quit(1)
			return
		fx._ground_residue(floor_hit.position + Vector3.UP*.1,6.496,true)
		if fx._scorches.size() != index+1:
			printerr("FAIL missing mark ",index)
			quit(1)
			return
		fx._scorches.back().set_instance_shader_parameter(&"heat", float(index%4) / 3.0)
	for i in 12:
		await RenderingServer.frame_post_draw
	var actual: Dictionary = game.daylight.render_sample.last
	if actual.internal != size or actual.viewport != size or actual.aa != 6 or actual.upscale != 0:
		printerr("FAIL buffers ",actual)
		quit(1)
		return
	print("ASTER LENS SETUP ",JSON.stringify(actual))
	for zoom in [1,2,4,8,16]:
		player._binocular_step = AsterPlayer.BINOCULAR_ZOOMS.find(zoom)
		player._update_binocular_fov()
		await _frame("lens-%d" % zoom,zoom > 1,zoom in [1,4,16])
	game.hud.hide()
	await _frame("no-hud-16",false,false)
	game.hud.show()
	await _frame("again-16",true,true)
	game.paused = true
	await _frame("pause-16",false,false)
	game.paused = false
	player.rotation.y -= PI
	await _frame("turn-16",true,false)
	player.rotation.y = PI + .25
	for clock in [384.,56.]:
		game.daylight.storm_strength = float(clock < 100.)
		game.daylight.set_clock(clock,true)
		await _frame("dark-16" if clock > 100. else "storm-16",true,false)
	game.daylight.storm_strength = 0.0
	game.daylight.set_clock(56.,true)
	player._binocular_step = 0
	player._update_binocular_fov()
	await _frame("hands",false,false)
	paused = false
	game.free()
	quit(int(failed))

func _frame(label: String, covered: bool, timed: bool) -> void:
	for i in 12:
		await RenderingServer.frame_post_draw
	var hud: AsterHUD = game.hud
	var material: ShaderMaterial = game.effects._residue
	var switch_on: bool = material.get_shader_parameter(&"eyepiece") == true if "--candidate" in args else false
	if hud._binocular_mask.is_visible_in_tree() != covered or ("--candidate" in args and switch_on != covered):
		printerr("FAIL lens state ",label," ",switch_on)
		failed = true
	var stats := {"name":label,"overlay":covered,"clip":switch_on,"marks":game.effects._scorches.size(),"fov":game.player.eye.fov}
	if timed:
		var times := PackedFloat64Array()
		var start := Time.get_ticks_usec()
		var prev := start
		while prev-start < 1800000:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			times.append((now-prev)/1000.0)
			prev = now
		times.sort()
		stats.frames = times.size()
		stats.ms = (prev-start) / (1000.0*times.size())
		stats.p95 = times[ceili(.95*times.size())-1]
	if root.get_texture().get_image().save_png(directory.path_join(label+".png")) != OK:
		printerr("FAIL capture ", label)
		failed = true
	print("ASTER LENS ",JSON.stringify(stats))
