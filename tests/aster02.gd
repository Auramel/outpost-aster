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
			_check(node.global_transform.is_equal_approx(player._rifle_visual.get_node("carbine").global_transform), "authored transform " + str(node.name))
			_check(node.layers == AsterModels.VIEWMODEL_LAYER and node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "layer " + str(node.name))
			for surface in node.mesh.get_surface_count():
				var arrays := node.mesh.surface_get_arrays(surface)
				var mat := node.mesh.surface_get_material(surface) as BaseMaterial3D
				materials[mat] = true
				_check(not arrays[Mesh.ARRAY_NORMAL].is_empty() and not arrays[Mesh.ARRAY_TANGENT].is_empty() and not arrays[Mesh.ARRAY_TEX_UV].is_empty(), "attributes")
				_check(mat.normal_enabled and mat.roughness_texture != null and mat.metallic_texture != null and mat.albedo_texture.get_size() == Vector2(2048,2048), "PBR")
				total += int(arrays[Mesh.ARRAY_INDEX].size() / 3)
				if part.last == 5:
					surfaces += 1
		_check(seen.size() == 5, "five authored ranks per branch")
	_check(total == 212532, "all eight branches including the sight shields and reserve clips")
	print("ASTER GEOMETRY ", total, " triangles, ", surfaces, " active surfaces at R5")
	var lights := 0
	for mat: BaseMaterial3D in materials:
		lights += int(mat.emission_enabled)
		if directory.is_empty():
			continue
		for tex: Texture2D in [mat.albedo_texture, mat.normal_texture, mat.roughness_texture]:
			var img := tex.get_image()
			_check(img.has_mipmaps(), "mip chain " + mat.resource_name)
			print("ASTER MAP ", mat.resource_name, " ", img.get_size(), " format ", img.get_format(), " mips ", img.get_mipmap_count())
	_check(lights >= 3, "three emissive finishes")

func _state(levels: Array) -> void:
	# Replay completed ranks, including restoring a lower state between test cases.
	tuning._levels.fill(0)
	player._carbine.sync(tuning)
	for path in levels.size():
		tuning.visual_rank_changed.emit(path,0.)
		for i in levels[path]:
			tuning.apply_upgrade(path)
	var valid := true
	for path in player._carbine._branches.size():
		for part: AsterCarbineModel.Layer in player._carbine._branches[path]:
			valid = valid and part.mesh.visible == (part.first <= levels[path] and levels[path] <= part.last)
	var active: bool = levels[Path.ACCURACY] >= 3
	_check(valid and player._carbine._glass.visible == active and player._carbine._open_trim.visible != active, "state " + str(levels))
	player._update_aim(.4, true)
	_check((player.window_mark_alpha() > 0.0) == active, "mark " + str(levels))
	_check(player.eye.fov == game.balance.aim_fov and player._weapon_slot.position.is_equal_approx(AsterPlayer.AIM_POSITION), "presentation only")
	_optic(levels[Path.ACCURACY])
	const LIP_Z := [-.998215, -.998215, -.998215, -1.008001, -1.008001, -1.033997]
	var lip := player._rifle_visual.to_local(player._gun_flash.global_position)
	_check(absf(lip.z - LIP_Z[levels[Path.DAMAGE]]) < .00002 and player._gun_flash.position == AsterPlayer.MUZZLE,
		"visual lip follows the active damage rank " + str(levels))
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
	for rank in range(6):
		_state([rank,rank,rank,rank,rank,rank,rank,rank])
	for path in Path.size():
		for rank in range(1,6):
			var levels := [0,0,0,0,0,0,0,0]
			levels[path] = rank
			_state(levels)
	for levels in [[2,4,0,3,5,1,1,4],[5,2,3,1,0,4,2,5],[5,5,3,5,5,5,5,0],[5,5,2,5,5,5,5,2]]:
		_state(levels)

func _flight_ranges() -> void:
	# Fire into open air above the scene. The sight, muzzle and projectile are
	# those of the active player. Check the last 10 cm and actual expiry.
	player.global_position = Vector3(0, 400, 0)
	player.eye.rotation = Vector3.ZERO
	tuning._levels[Path.RANGE] = 0
	player._carbine.sync(tuning)
	var shots: AsterBallistics = game.ballistics
	for distance: float in [90., 96., 105., 117., 132., 150.]:
		_check(is_equal_approx(tuning.stat(Path.RANGE), distance), "range stat %s" % distance)
		player._shot_timer = 0.
		player.fire_rifle()
		var bullet: AsterBallistics.Round = shots._rounds.back()
		var launch := bullet.position
		_check(bullet.source == player and is_equal_approx(bullet.remaining, distance), "range at launch %s" % distance)
		shots.tick((distance - .1) / AsterBallistics.RIFLE_SPEED)
		_check(bullet in shots._rounds and absf(bullet.remaining - .1) < .001, "in flight %s" % distance)
		shots.tick(1. / 60.)
		_check(not bullet in shots._rounds and absf(launch.distance_to(bullet.position) - distance) < .001,
			"range at expiry %s" % distance)
		if distance < 150.:
			_check(tuning.apply_upgrade(Path.RANGE), "next range rank")

func _lip_cover() -> void:
	# Block only the final 3 mm of the new R5 collar, beyond the old heat skin.
	player.set_physics_process(false)
	player.clear_aim()
	var parent := player.get_parent_node_3d()
	var plane := player._gun_flash.global_position + Vector3.BACK * .002
	var wall := AsterArt.collider(parent, Vector3(.1, .1, .002), parent.to_local(plane), AsterArt.SOLID)
	await _frames(2)
	var origin := player._rifle.to_global(AsterPlayer.MUZZLE)
	_check(not player._muzzle_visible() and AsterArt.ray(player.get_world_3d(), player.eye.global_position,
		origin, AsterPlayer.WEAPON_COVER).is_empty(), "R5 cover reaches visual lip only")
	player._shot_timer = 0.
	player.fire_rifle()
	var bullet: AsterBallistics.Round = game.ballistics._rounds.back()
	_check(origin.is_equal_approx(bullet.position) and not bullet.operator_visible
		and not player._gun_flash.visible and not player._flash_light.visible,
		"blocked R5 collar preserves physical launch without flash")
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
	# Install three third ranks from the live armory.
	tuning._levels[Path.MAGAZINE] = 2
	tuning.visual_rank_changed.emit(Path.MAGAZINE, 2.)
	player._carbine.sync(tuning)
	panel.select_armory(5)
	await _frames(5)
	for path in [Path.ACCURACY, Path.MAGAZINE, Path.RANGE]:
		panel.card_for(tuning, path).button.pressed.emit()
	_check(tuning.remaining(Path.ACCURACY) > 0. and tuning.remaining(Path.MAGAZINE) > 0., "parallel installation")
	_check(tuning.remaining(Path.RANGE) > 0. and tuning.stat(Path.RANGE) == 105.0 and
		not player._rifle_visual.get_node("Range_R3").visible, "rangefinder pending")
	await _frames(15)
	await _shot("install")
	_check(not player._carbine._glass.visible and not player.has_window(), "no preview of installed glass")
	await _frames(ceili(tuning.remaining(Path.ACCURACY) * Engine.physics_ticks_per_second) + 3)
	_check(tuning.upgrade_level(Path.ACCURACY) == 3 and tuning.upgrade_level(Path.MAGAZINE) == 3, "both timers complete")
	_check(tuning.stat(Path.RANGE) == 117.0 and player._rifle_visual.get_node("Range_R3").visible, "rangefinder installed")
	_check(player._carbine._glass.visible and player.window_mark_alpha() == 0., "no mark on terminal")
	await _shot("installed")
	game.set_tuning(false)

func _play() -> void:
	player.damage(10000.)
	_check(not player.alive and player.window_mark_alpha() == 0., "death")
	game.respawn_left = .05
	await _frames(6)
	_check(player.alive and player.has_window() and player._carbine._glass.visible, "restored appearance")
	player.rotation = Vector3.ZERO
	player.eye.rotation = Vector3.ZERO
	if not directory.is_empty():
		for rank in range(6):
			_state([rank,rank,rank,rank,rank,rank,rank,rank])
			await _frames(3)
			await _shot("rank_%d" % rank)
			if rank in [3, 4]:
				Input.action_press(&"aim")
				await _frames(16)
				_check(player.window_mark_alpha() > .99, "settled ADS R%d" % rank)
				await _shot("ads_%d" % rank)
				Input.action_release(&"aim")
				await _frames(16)
	_state([5,5,5,5,5,5,5,5])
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
