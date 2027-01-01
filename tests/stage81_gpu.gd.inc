extends RefCounted

# Injected into the diagnostic Release only. Keep the CPU and G15
# boundaries intact. All additional fixed-pose draws follow BATTLE RESULT.
const SHADOW_OFF := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
const SHADOW_ONLY := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
const PREPASS := "rendering/driver/depth_prepass/enable"
const WARM := 12
const INTERVALS := 25
const SHELL := preload("res://scripts/swarm_shell.gdshader")
const JOINT := preload("res://scripts/swarm_joint.gdshader")
const FAN := preload("res://scripts/swarm_fan.gdshader")
const WING := preload("res://scripts/swarm_wings.gdshader")
const NO_MAPS := [preload("res://gpu81_shell.gdshader"), preload("res://gpu81_joint.gdshader")]

var mode := OS.get_environment("ASTER_GPU81")
var sequence := OS.get_environment("ASTER_GPU81_FREEZE").split(",", false)
var game: Node
var sim: Node
var window: Window
var edges := []
var shots := []
var changes := []
var materials := {}
var lost := 0
var touched := 0

func setup(scene: Node, battle: Node) -> void:
	game = scene
	sim = battle
	window = scene.get_window()
	_apply(mode)
	if mode in ["swarm", "swarm_color", "swarm_shadows", "wings", "maps", "unlit"]:
		sim.view.child_entered_tree.connect(_page.bind(mode))

func _put(target: Object, property: StringName, value: Variant) -> void:
	if target.get(property) == value:
		return
	if not sequence.is_empty():
		changes.append([target, property, target.get(property)])
	target.set(property, value)
	touched += 1

func _page(node: Node, kind: String) -> void:
	var page := node as MultiMeshInstance3D
	if not page:
		return
	match kind:
		"swarm":
			_put(page, &"visible", false)
		"swarm_shadows":
			_put(page, &"cast_shadow", SHADOW_OFF)
		"swarm_color":
			# Direct shadows-only probe. The independent, conditional
			# color cost is swarm_shadows minus swarm with no casters.
			if page.cast_shadow == SHADOW_OFF:
				_put(page, &"visible", false)
			else:
				_put(page, &"cast_shadow", SHADOW_ONLY)
		"maps", "unlit", "wings":
			var source := page.material_override as ShaderMaterial
			if not source:
				return
			if kind == "wings":
				if source.shader in [FAN, WING]:
					_put(page, &"visible", false)
			elif source.shader in [SHELL, JOINT]:
				var key := [source, kind]
				if not materials.has(key):
					if kind == "maps":
						var copy := source.duplicate() as ShaderMaterial
						copy.shader = NO_MAPS[int(source.shader == JOINT)]
						materials[key] = copy
					else:
						var flat := StandardMaterial3D.new()
						flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
						flat.cull_mode = BaseMaterial3D.CULL_BACK if source.shader == SHELL else BaseMaterial3D.CULL_DISABLED
						materials[key] = flat
				_put(page, &"material_override", materials[key])

func _apply(kind: String) -> void:
	touched = 0
	var sky: AsterDaylight = game.daylight
	var env: Environment = sky._environment
	var sun := sky._sun
	match kind:
		"full":
			pass
		"swarm", "swarm_color", "swarm_shadows", "wings", "maps", "unlit":
			for node in sim.view.get_children():
				_page(node, kind)
		"sun":
			_put(sky, &"gpu81_sun", false)
			_put(sun, &"visible", false)
		"cascade":
			_put(sun, &"directional_shadow_mode", DirectionalLight3D.SHADOW_ORTHOGONAL)
		"lamps":
			_put(sky, &"gpu81_lamps", false)
			for lamp in sky._fixtures:
				_put(lamp, &"visible", false)
		"shadows", "sun_shadows", "local_shadows":
			if kind != "local_shadows":
				_put(sun, &"shadow_enabled", false)
			if kind != "sun_shadows":
				for lamp in sky._fixtures:
					_put(lamp, &"shadow_enabled", false)
		"shafts":
			for lamp in sky._fixtures:
				if lamp.has_meta(&"red_canyon_shaft"):
					_put(lamp.get_meta(&"red_canyon_shaft"), &"visible", false)
		"ao", "aa", "ao_aa", "no_depth":
			if kind != "aa":
				_put(env, &"ssao_enabled", false)
			if kind != "ao":
				_put(window, &"screen_space_aa", Viewport.SCREEN_SPACE_AA_DISABLED)
			if kind == "no_depth":
				# Same diagnostic AA/AO-off state as ao_aa. Rebind depth
				# writes via the real settings path, without changing High.
				var settings := AsterSettings.profile()
				settings.ao = 0
				settings.aa = AsterGraphics.AA.OFF
				AsterGraphics.apply_profile(window, settings)
		"low100":
			# Only increase Low to native. Leave the existing page LODs fixed.
			_put(window, &"scaling_3d_scale", 1.)
		"texture":
			_put(window, &"texture_mipmap_bias", AsterGraphics.TEXTURE_BIAS[AsterGraphics.Quality.LOW])
			_put(window, &"anisotropic_filtering_level", Viewport.ANISOTROPY_2X)
		"glow":
			_put(env, &"glow_enabled", false)
		"film":
			_put(game.film, &"visible", false)
		"fog":
			_put(env, &"fog_enabled", false)
		"dust":
			_put(game.dust, &"visible", false)
		"fx":
			for branch in [game.effects, game.bug_fx, game.ballistics]:
				_put(branch, &"visible", false)
		"particles":
			for particle in game.find_children("*", "", true, false):
				if particle is GPUParticles3D or particle is CPUParticles3D:
					_put(particle, &"visible", false)
		"map", "fortress":
			var branch := game.get_node("RedCanyon" if kind == "map" else "RedCanyonFortress")
			for geometry in branch.find_children("*", "GeometryInstance3D", true, false):
				_put(geometry, &"visible", false)
		"crew":
			_put(game.garrison, &"visible", false)
		"crew_weapons":
			for member: Dictionary in game.garrison.roster:
				if not member.is_empty() and member.view and member.view.weapon:
					_put(member.view.weapon, &"visible", false)
		"weapon":
			_put(game.player._weapon_slot, &"visible", false)
		_:
			push_error("Unknown GPU81 variant: " + kind)

func _state(kind: String) -> Dictionary:
	var sky: AsterDaylight = game.daylight
	var env: Environment = sky._environment
	var cam := window.get_camera_3d()
	var lights := 0
	var lamps_cast := 0
	for light in sky._fixtures:
		if light.is_visible_in_tree():
			lights += 1
			lamps_cast += int(light.shadow_enabled)
	return {"variant":kind, "changes":touched, "step":sim.step, "pending":sim.pending,
		"clock":game.garrison.clock, "storm":sky.storm_strength, "eye":str(cam.global_transform),
		"fov":cam.fov, "far":cam.far, "focus":window.has_focus(), "hz":Engine.physics_ticks_per_second,
		"scale":Engine.time_scale, "cap":Engine.max_fps, "vsync":DisplayServer.window_get_vsync_mode(),
		"buffers":sky.render_sample.last.duplicate(), "ssao":env.ssao_enabled, "ssil":env.ssil_enabled,
		"ssr":env.ssr_enabled, "fog":env.fog_enabled, "volumetric":env.volumetric_fog_enabled,
		"glow":env.glow_enabled, "film":game.film.visible, "sun":sky._sun.is_visible_in_tree(),
		"sun_shadow":sky._sun.shadow_enabled, "cascades":sky._sun.directional_shadow_mode,
		"shadow_range":sky._sun.directional_shadow_max_distance, "lamps":lights, "local_shadow":lamps_cast,
		"depth":ProjectSettings.get_setting(PREPASS), "lod":window.mesh_lod_threshold,
		"texture_bias":window.texture_mipmap_bias, "swarm":sim.pool.view_metrics(),
		"draws":window.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"prim":window.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
		"shadow_draws":window.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"shadow":window.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
		"vram":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),
		"texture_mem":Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED),
		"buffer_mem":Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED)}

func edge() -> void:
	edges.append(_state(mode))

func _blurred() -> void:
	lost += 1

func finish() -> void:
	if sequence.is_empty():
		return
	var tree := game.get_tree()
	var was_paused := tree.paused
	tree.paused = true
	window.focus_exited.connect(_blurred)
	for kind in sequence:
		_apply(kind)
		for frame in WARM:
			await RenderingServer.frame_post_draw
		var raw := PackedInt64Array()
		var last := Time.get_ticks_usec()
		for frame in INTERVALS:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			raw.append(now - last)
			last = now
		var sample := _state(kind)
		sample["raw"] = raw
		shots.append(sample)
		changes.reverse()
		for change in changes:
			change[0].set(change[1], change[2])
		changes.clear()
		if kind == "no_depth":
			AsterGraphics.apply_profile(window, AsterSettings.profile())
	window.focus_exited.disconnect(_blurred)
	tree.paused = was_paused

func report() -> void:
	print("GPU81 ", JSON.stringify({"edges":edges, "shots":shots, "losses":lost,
		"page":preload("res://scripts/swarm_march_view.gd").PAGE, "warm":WARM, "intervals":INTERVALS}))
