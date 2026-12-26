extends SceneTree

# --script tests/arsenal.gd -- --automated [--capture-dir DIR] [--wide]
const GAME := preload("res://scenes/outpost.tscn")
const PARTS := {
	"sniper": ["Body", "Trigger", "Magazine", "Bolt", "Scope", "LegL", "LegR"],
	"launcher": ["Body", "Trigger", "Cover", "Sling", "FrontSight", "RearSight"],
	"lmg": ["Body", "Trigger", "Magazine", "Bolt", "LegL", "LegR", "Handle", "FeedCover", "Belt", "Foregrip", "Optic"],
	"shotgun": ["Body", "Trigger", "Bolt", "Magazine"],
	"knife": ["Body", "Blade"],
	"frag": ["Body", "Lever", "Pin"],
	"pulse": ["Body", "Lever", "Pin"],
	"repair": ["Body"]
}

var game: Node
var player: AsterPlayer
var captures := ""
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1

func _wait(count: int) -> void:
	for tick in count:
		await physics_frame

func _capture(label: String) -> void:
	if captures.is_empty():
		return
	for frame in 4:
		await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size, "resolution %s" % image.get_size())
	_check(image.save_png(captures.path_join(label + ".png")) == OK, label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		printerr("Use --automated to isolate player input.")
		quit(2)
		return
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-art-%d.cfg" % OS.get_process_id())
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		captures = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(captures)
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72., true)
	await _wait(8)
	player.set_tool(2)
	await _wait(10)
	var tool := player._repair_tool
	var body := tool.get_node("repair") as MeshInstance3D
	_check(tool.visible and not player._rifle.visible, "selected RM-4")
	player.view.tick(0.)
	var rig := player.view.body.skeleton
	var sleeve := player.view.body.model.find_child("Arms", true, false) as MeshInstance3D
	var wrist := rig.get_bone_global_pose(rig.find_bone("HandR")).origin
	var knuckle := rig.get_bone_global_pose(rig.find_bone("MiddleR")).origin
	var palm := rig.to_global(wrist.lerp(knuckle,.7))
	_check(sleeve.is_visible_in_tree() and (sleeve.layers & player.eye.cull_mask) != 0
		and palm.distance_to(tool.to_global(AsterPlayer.FIRING_GRIP)) < .024, "skinned glove on RM-4 grip")
	_check(body.layers == AsterModels.VIEWMODEL_LAYER and body.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "layer")
	_check(absf(body.get_aabb().position.z - AsterPlayer.REPAIR_TIP.z) < .001, "emitter plane")
	_check(body.get_aabb().grow(.001).has_point(AsterPlayer.REPAIR_TIP), "beam origin")
	_check(body.mesh.get_surface_count() == 2, "body plus emitters")
	await _capture("RM-4")
	var tuning := player.repair_tuning
	for path in tuning.path_count():
		var addon := tuning._modules[path]
		_check(addon.mesh.get_surface_count() == 2, "module with indicators")
		_check(addon.layers == AsterModels.VIEWMODEL_LAYER and addon.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "module layer")
		_check(not addon.visible, "initial addon visibility")
		for level in tuning.level_cap(path):
			_check(tuning.apply_upgrade(path), "install addon %d" % path)
			_check(addon.visible and body.get_aabb().intersects(addon.transform * addon.get_aabb()), "attached addon %d" % path)
	await _capture("RM-4-max")
	if not captures.is_empty():
		var begin := Time.get_ticks_usec()
		for frame in 45:
			await RenderingServer.frame_post_draw
		print("RM-4 mean wall time ms per frame (45 rendered frames) ", (Time.get_ticks_usec() - begin)/45000.0)
	player.set_tool(AsterPlayer.BINOCULAR_SLOT)
	_check(not tool.visible and player._binoculars.visible, "binoculars")
	player.set_tool(1)
	_check(not tool.visible and player._rifle.visible, "carbine")
	player.set_tool(2)
	await _wait(7)
	await _repair()
	player.global_position = game.SPAWN
	player.velocity = Vector3.ZERO
	player.eye.rotation.x = 0.
	await _wait(6)
	# Temporarily exhibit the complete assemblies in the play scene.
	player._weapon_slot.hide()
	game.hud.hide()
	for key: String in PARTS:
		await _assembly(key)
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER ARSENAL ", checks, " checks, ", failures, " failures")
	quit(int(failures > 0))

func _repair() -> void:
	for site: AsterTurretSite in game.turret_sites:
		if not is_instance_valid(site.turret) or site.service_point.is_finite():
			continue
		for side: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.RIGHT, Vector3.LEFT]:
			player.position = site.position + side * 2.45 + Vector3.UP * .08
			player.velocity = Vector3.ZERO
			await _wait(8)
			var direction := player.eye.global_position.direction_to(site.turret.attack_position())
			player.rotation.y = atan2(-direction.x, -direction.z)
			player.eye.rotation.x = asin(direction.y)
			player.interaction.refresh()
			if player.interaction.aimed not in [site, site.turret]:
				continue
			site.turret.damage(25.0, INF)
			var before := site.turret.hp
			player.repair_target(1.0 / 60.0)
			_check(site.turret.hp > before and player._repair_effect_left > 0.0, "hit points and beam")
			await _capture("RM-4-beam")
			return
	_check(false, "accessible repair position")

func _assembly(key: String) -> void:
	var path := "res://assets/art/models/arsenal/%s.glb" % key
	if key == "repair":
		path = AsterModels.PARTS[&"repair"]
	var packed := load(path) as PackedScene
	_check(packed != null, path)
	if not packed:
		return
	var model := packed.instantiate() as Node3D
	var bounds := AABB()
	var count := 0
	var leds := 0
	var surfaces := 0
	for part: String in PARTS[key]:
		var piece := model.find_child(part, true, false) as MeshInstance3D
		_check(piece != null, key + "/" + part)
		if not piece:
			continue
		piece.layers = AsterModels.VIEWMODEL_LAYER
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var box := piece.transform * piece.get_aabb()
		bounds = box if not bounds.has_volume() else bounds.merge(box)
		for index in piece.mesh.get_surface_count():
			var arrays := piece.mesh.surface_get_arrays(index)
			var mat := piece.mesh.surface_get_material(index) as StandardMaterial3D
			surfaces += 1
			leds += int(mat.emission_enabled)
			count += int(arrays[Mesh.ARRAY_INDEX].size()/3)
			_check(not arrays[Mesh.ARRAY_NORMAL].is_empty() and not arrays[Mesh.ARRAY_TANGENT].is_empty() and not arrays[Mesh.ARRAY_TEX_UV].is_empty(), key + " tangent space")
			_check(mat.normal_enabled and mat.normal_texture and mat.roughness_texture and mat.metallic_texture and mat.albedo_texture, key + " PBR")
			if not captures.is_empty():
				for tex: Texture2D in [mat.albedo_texture, mat.normal_texture, mat.roughness_texture]:
					_check(tex.get_image().has_mipmaps(), key + " mipmaps")
	print("ASTER MODEL ", key, " triangles ", count, " surfaces ", surfaces, " AABB ", bounds)
	if model.has_node("Mark"):
		_check(count > 0 and leds == 0 and model.has_node("Muzzle"), key + " factory finish")
	else:
		_check(count > 0 and leds > 0, key + " emissive accents")
	if not captures.is_empty():
		var rotation := Basis.from_euler(Vector3(.19, .29, .10))
		if key == "repair":
			rotation *= Basis(Vector3.UP, PI/2)
		var scale_factor := minf(1.02/bounds.size.y, 1.56/bounds.size[bounds.get_longest_axis_index()])
		var basis := rotation.scaled(Vector3.ONE * scale_factor)
		model.transform = Transform3D(basis, Vector3(0,0,-1.03) - basis * bounds.get_center())
		player.eye.add_child(model)
		await _capture(key)
	model.free()
