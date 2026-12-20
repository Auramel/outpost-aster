extends SceneTree

# Run from the project with --fixed-fps 60 --script tests/aster02.gd -- --automated.
const GAME := preload("res://scenes/outpost.tscn")
const Path = AsterRifleTuning.Path
var game: Node
var player: AsterPlayer
var tuning: AsterRifleTuning
var checks := 0
var failures := 0
var directory := ""

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _frames(count: int) -> void:
	for i in count:
		await physics_frame

func _shot(label: String) -> void:
	if directory.is_empty():
		return
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.get_size() == root.content_scale_size, "actual resolution")
	_check(image.save_png(directory.path_join(label + ".png")) == OK, "capture " + label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		printerr("Use --automated to isolate player input.")
		quit(2)
		return
	if "--capture-dir" in args:
		directory = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(directory)
		root.content_scale_size = Vector2i(3440,1440) if "--wide" in args else Vector2i(1920,1080)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-ranks-%d.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	player = game.player
	tuning = player.rifle_tuning
	await _frames(6)
	_art()
	_states()
	await _terminal()
	await _play()
	_flight_ranges()
	await _lip_cover()
	current_scene = null
	game.free()
	# As in smoke.gd, allow the audio thread to release the last voices.
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER RANKS ", checks, " checks ", failures, " failures")
	quit(int(failures > 0))

func _art() -> void:
	var total := 0
	var surfaces := 0
	var materials := {}
	var magazine := player._rifle_magazine.get_node("MagazineMesh") as MeshInstance3D
	_check(magazine.mesh.get_faces().size() == (13574 + 2160 + 880) * 3, "screws and paired red rails travel with the magazine")
	_check(player._carbine._skins[0].piece.get_aabb().end.x < 0., "barrel heat stays clear of the receiver screws")
	var branches := player._carbine._branches
	_check(branches.size() == Path.size() and branches[Path.RESERVE].size() == 5, "five reserve clips on the stock")
	for path in branches.size():
		var seen := {}
		for part: AsterCarbineModel.Layer in branches[path]:
			var node := part.mesh
			var moving := path == Path.MAGAZINE
			seen[part.first] = true
			_check(node.get_parent() == (player._rifle_magazine if moving else player._rifle_visual), str(node.name))
			var expected: Transform3D = player._rifle_visual.get_node("carbine").global_transform
			if path == Path.ACCURACY:
				expected *= Transform3D(Basis.from_scale(Vector3.ONE * 1.35), AsterCarbineModel.OPTIC_ANCHOR * (1. - 1.35))
			_check(node.global_transform.is_equal_approx(expected), "authored transform " + str(node.name))
			_check(node.layers == AsterModels.VIEWMODEL_LAYER and node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "layer " + str(node.name))
			for surface in node.mesh.get_surface_count():
				var arrays := node.mesh.surface_get_arrays(surface)
				var mat := node.mesh.surface_get_material(surface) as BaseMaterial3D
				materials[mat] = true
				_check(not arrays[Mesh.ARRAY_NORMAL].is_empty() and not arrays[Mesh.ARRAY_TANGENT].is_empty() and not arrays[Mesh.ARRAY_TEX_UV].is_empty(), "attributes")
				_check(mat.normal_enabled and mat.roughness_texture != null and mat.metallic_texture != null and mat.albedo_texture.get_size() == Vector2(2048,2048), "PBR")
				total += int(arrays[Mesh.ARRAY_INDEX].size() / 3)
				if part.first <= 3 and part.last >= 3:
					surfaces += 1
		_check(seen.size() == (0 if path in [Path.RATE, Path.DAMAGE] else 5), "only active branches have art")
	_check(total == 156580, "six branches including the sight shields and reserve clips")
	print("ASTER GEOMETRY ", total, " triangles, ", surfaces, " active surfaces at R3")
	var lights := 0
	for mat: BaseMaterial3D in materials:
		lights += int(mat.emission_enabled)
		if directory.is_empty():
			continue
		for tex: Texture2D in [mat.albedo_texture, mat.normal_texture, mat.roughness_texture]:
			var img := tex.get_image()
			_check(img.has_mipmaps(), "mip chain " + mat.resource_name)
			print("ASTER MAP ", mat.resource_name, " ", img.get_size(), " format ", img.get_format(), " mips ", img.get_mipmap_count())
	_check(lights == 2, "blue glass and ice light remain on active branches")

func _state() -> void:
	player._carbine.sync(tuning)
	for path in player._carbine._branches.size():
		var grade := 0 if path in [Path.RATE, Path.DAMAGE] else 3
		_check(tuning.visual_rank(path) == grade and tuning.upgrade_level(path) == 0, "fixed presentation " + str(path))
		for part: AsterCarbineModel.Layer in player._carbine._branches[path]:
			_check(part.mesh.visible == (part.first <= grade and grade <= part.last), "fixed art " + part.mesh.name)
	_check(player._carbine._glass.visible and not player._carbine._open_trim.visible, "factory optic")
	player._update_aim(.4, true)
	_check(player.window_mark_alpha() > 0.0, "factory mark")
	_check(player.eye.fov == game.balance.aim_fov and player._weapon_slot.position.is_equal_approx(AsterPlayer.AIM_POSITION), "presentation only")
	_optic(3)
	const LIP_Z := -.998215
	var lip := player._rifle_visual.to_local(player._gun_flash.global_position)
	_check(absf(lip.z - LIP_Z) < .00002 and player._gun_flash.position == AsterPlayer.MUZZLE, "factory muzzle")
	player.clear_aim()

func _optic(rank: int) -> void:
	var model := player._carbine
	var frame := model._open_trim.transform
	var seat := frame * AsterCarbineModel.OPTIC_ANCHOR
	var fitted := rank >= AsterCarbineModel.WINDOW_RANK
	var scale := AsterCarbineModel.SCALE * (1.35 if fitted else 1.0)
	var aligned := true
	for part: AsterCarbineModel.Layer in model._branches[Path.ACCURACY]:
		var pose := part.mesh.transform
		aligned = aligned and pose.basis.get_scale().is_equal_approx(Vector3.ONE * scale)
		aligned = aligned and (pose * AsterCarbineModel.OPTIC_ANCHOR).is_equal_approx(seat)
	_check(aligned, "common rail seat and uniform optic scale R%d" % rank)
	if not fitted:
		return
	var size := (model._glass.mesh as QuadMesh).size
	var original := Vector2(.034, .024) if rank == 3 else Vector2(.042, .023)
	_check(size.is_equal_approx(original * scale), "larger transparent window R%d" % rank)
	var centre := player.eye.to_local(model._glass.global_position)
	_check(absf(centre.x) < .0001 and absf(centre.y) < .0016, "ADS centre including idle sway R%d" % rank)
	var radius := 13.0 if rank == 3 else 19.0
	_check(player.window_lower_edge() * 1080.0 > radius + 1.0, "ring clears the front trim R%d" % rank)

func _states() -> void:
	player.global_position = Vector3(0, AsterTerrain.surface_height(0,26) + .065, 26)
	player._walk_phase = 0.
	_state()
	for path in Path.size():
		_check(not tuning.queue_upgrade(path) and not tuning.apply_upgrade(path), "retired branch " + str(path))
	_state()
	tuning.enhanced = true
	_state()
	tuning.enhanced = false

func _flight_ranges() -> void:
	# Fire into open air above the scene. The sight, muzzle and projectile are
	# those of the active player. Check the last 10 cm and actual expiry.
	player.global_position = Vector3(0, 400, 0)
	player.eye.rotation = Vector3.ZERO
	var shots: AsterBallistics = game.ballistics
	for enhanced in [false, true]:
		tuning.enhanced = enhanced
		var distance := 120.
		_check(is_equal_approx(tuning.stat(Path.RANGE), distance), "fixed range, enhanced=" + str(enhanced))
		player._shot_timer = 0.
		player.fire_rifle()
		var bullet: AsterBallistics.Round = shots._rounds.back()
		var end := bullet.position + bullet.direction * distance - Vector3.UP * (.5 * AsterBallistics.GRAVITY * (distance / AsterBallistics.RIFLE_SPEED) ** 2)
		_check(bullet.source == player and is_equal_approx(bullet.remaining, distance), "range at launch %s" % distance)
		shots.tick((distance - .1) / AsterBallistics.RIFLE_SPEED)
		_check(bullet in shots._rounds and absf(bullet.remaining - .1) < .001, "in flight %s" % distance)
		shots.tick(1. / 60.)
		_check(not bullet in shots._rounds and end.distance_to(bullet.position) < .001,
			"range at expiry %s" % distance)
	tuning.enhanced = false

func _lip_cover() -> void:
	# The stock barrel stays unchanged. Cover at the lip suppresses the flash.
	player.set_physics_process(false)
	player.clear_aim()
	var parent := player.get_parent_node_3d()
	var plane := player._gun_flash.global_position + Vector3.BACK * .002
	var wall := AsterArt.collider(parent, Vector3(.1, .1, .002), parent.to_local(plane), AsterArt.SOLID)
	await _frames(2)
	_check(not player._muzzle_visible(), "cover reaches the barrel")
	player._shot_timer = 0.
	player.fire_rifle()
	var bullet: AsterBallistics.Round = game.ballistics._rounds.back()
	_check(not bullet.operator_visible
		and not player._gun_flash.visible and not player._flash_light.visible,
		"blocked barrel suppresses flash")
	wall.free()

func _terminal() -> void:
	var station: Node3D = game.terminals[AsterTuningPanel.Page.ARMORY]
	player.global_position = Vector3(station.global_position.x, AsterCommandLift.FLOOR_Y + .08, station.global_position.z) + station.global_basis.z * 1.85
	player.velocity = Vector3.ZERO
	await _frames(4)
	var direction := player.eye.global_position.direction_to(player.interaction.anchor(station))
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(direction.y)
	await _frames(5)
	Input.action_press(&"interact")
	await _frames(6)
	Input.action_release(&"interact")
	_check(game.tuning_open, "reached armory")
	game.set_test_funds()
	var panel: AsterTuningPanel = game.hud._tuning
	panel.select_armory(AsterTuningPanel.AMMO_TAB)
	await _frames(5)
	var before: int = game.combat_points
	for path in Path.size():
		_check(panel.card_for(tuning, path) == null, "no rifle tuning card " + str(path))
		_check(not tuning.queue_upgrade(path) and tuning.remaining(path) == 0., "no installation " + str(path))
	_check(before == game.combat_points and player._rifle_visual.get_node("Range_R3").visible, "factory rangefinder")
	_check(player._carbine._glass.visible and player.window_mark_alpha() == 0., "no mark on terminal")
	await _shot("ammunition")
	game.set_tuning(false)

func _play() -> void:
	player.damage(10000.)
	_check(not player.alive and player.window_mark_alpha() == 0., "death")
	game.respawn_left = .05
	await _frames(6)
	_check(player.alive and player.has_window() and player._carbine._glass.visible, "restored appearance")
	player.rotation = Vector3.ZERO
	player.eye.rotation = Vector3.ZERO
	_state()
	if not directory.is_empty():
		await _frames(3)
		await _shot("factory")
		Input.action_press(&"aim")
		await _frames(16)
		_check(player.window_mark_alpha() > .99, "settled ADS")
		await _shot("factory-ads")
		Input.action_release(&"aim")
		await _frames(16)
	await _frames(4)
	Input.action_press(&"forward")
	await _frames(8)
	await _shot("walk")
	Input.action_press(&"sprint")
	await _frames(12)
	_check(player.sprinting and player.window_mark_alpha() == 0., "sprint")
	await _shot("sprint")
	Input.action_release(&"forward")
	Input.action_release(&"sprint")
	Input.action_press(&"aim")
	await _frames(16)
	_check(player.window_mark_alpha() > .99, "settled after sprint")
	await _shot("ads")
	var start := player.magazine
	Input.action_press(&"fire")
	await _frames(2)
	await _shot("fire")
	await _frames(12)
	Input.action_release(&"fire")
	Input.action_release(&"aim")
	_check(player.magazine < start, "live fire")
	player.reload_rifle()
	await _frames(36)
	_check(player.reload_left > 0 and player.window_mark_alpha() == 0., "reload")
	var seat := player._rifle_magazine
	var expected := AsterCarbineModel.ORIGIN - AsterPlayer.MAGAZINE_SEAT
	for layer: AsterCarbineModel.Layer in player._carbine._branches[Path.MAGAZINE]:
		_check(layer.mesh.global_transform.is_equal_approx(seat.get_node("MagazineMesh").global_transform) and layer.mesh.position.is_equal_approx(expected), "moving art")
	await _shot("reload")
	await _frames(45)
	_check(seat.position.is_equal_approx(AsterPlayer.MAGAZINE_SEAT), "return after reload")
	for tool in [2,5]:
		player._update_aim(.4,true)
		player.set_tool(tool)
		_check(player.window_mark_alpha() == 0. and player._rifle_visual.position.y == 0., "tool reset")
		player.set_tool(1)
	player._update_aim(.4,true)
	game.set_paused(true)
	_check(player.window_mark_alpha() == 0., "pause")
	game.set_paused(false)
