extends SceneTree
# Godot --headless --fixed-fps 60 --script tests/operator_live.gd -- --automated

const Kind := preload("res://scripts/weapon_tuning.gd").Kind
const Config := preload("res://scripts/operator_config.gd")
var game: Node
var player: AsterPlayer
var checks := 0
var failures := 0
var capture_dir := ""


func _initialize() -> void:
	_run.call_deferred()


func _check(success: bool, label: String) -> void:
	checks += 1
	if not success:
		failures += 1
		printerr("FAIL ", label)


func _frames(count := 3) -> void:
	for i in count:
		await physics_frame


func _capture(label: String) -> void:
	if capture_dir.is_empty():
		return
	for i in 4:
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(capture_dir.path_join(label + ".png"))


func _measure(label: String) -> void:
	if capture_dir.is_empty():
		return
	for i in 12:
		await RenderingServer.frame_post_draw
	var start := Time.get_ticks_usec()
	for i in 36:
		await RenderingServer.frame_post_draw
	var micros := Time.get_ticks_usec() - start
	print("METAL ", label, " ", root.get_texture().get_size(), " 36 frames %.1f FPS, %.2f ms" % [
		36000000. / micros, micros / 36000.])


func _angle(label: String, local_eye: Vector3, local_target: Vector3) -> void:
	if capture_dir.is_empty():
		return
	var current := root.get_camera_3d()
	var reverse := Camera3D.new()
	game.add_child(reverse)
	reverse.cull_mask = player.view.chase.cull_mask
	reverse.fov = 43.
	reverse.global_position = player.to_global(local_eye)
	reverse.look_at(player.to_global(local_target))
	reverse.make_current()
	game.hud.hide()
	await _capture(label)
	game.hud.show()
	current.make_current()
	reverse.queue_free()


func _warp(spot: Vector3, yaw := PI) -> void:
	player.clear_aim()
	player.global_position = spot + Vector3.UP * .014
	player.rotation.y = yaw
	player.eye.rotation.x = 0.
	player.velocity = Vector3.ZERO
	await _frames(5)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() != "headless" and args.has("--capture-dir"):
		capture_dir = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(capture_dir)
		if args.has("--hd") or args.has("--wide"):
			root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
			root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
			root.content_scale_size = Vector2i(3440, 1440) if args.has("--wide") else Vector2i(1920, 1080)
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	player = game.player
	await _frames(5)
	if "--reel" in args and capture_dir != "":
		await _pose_reel()
		current_scene = null
		game.free()
		quit(int(failures > 0))
		return
	await _body()
	await _shelter()
	await _rests()
	await _emplacements()
	await _thermal_at_post()
	await _reserve_and_courier()
	await _flight_limit()
	await _support_loss()
	print("ASTER OPERATOR checks=", checks, " failures=", failures)
	current_scene = null
	game.free()
	for frame in 6:
		await process_frame
		OS.delay_msec(20)
	quit(int(failures != 0))


func _view_key(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _frames(2)


func _check_views() -> void:
	var view := player.view
	var direction := player.eye.global_basis
	var rounds := player.magazine
	var stats: bool = game.hud._fps.visible
	await _view_key(KEY_F3)
	await _frames(14)
	_check(view.orbiting and view.chase.current and game.hud._fps.visible == stats, "F3 opens orbit without toggling FPS")
	var initial := view.chase.global_position
	player.look(Vector2(2.42, -.14) / player.sensitivity)
	await _frames(15)
	_check(player.eye.global_basis.is_equal_approx(direction) and view.chase.global_position.distance_to(initial) > 2.,
		"orbit changes the viewpoint without rotating the weapon")
	_check(view.chase.global_basis.z.dot(direction.z) < -.45 and view.body.model.is_visible_in_tree(), "orbit sees operator from front")
	await _capture("02-orbit")
	Input.action_press(&"fire")
	await _frames(9)
	_check(view.orbiting and player.magazine < rounds and view.chase.global_basis.z.dot(direction.z) < -.45, "shoot forward without rotating the orbit")
	Input.action_release(&"fire")
	await _frames()
	await _view_key(KEY_F3)
	Input.action_press(&"aim")
	await _frames(14)
	_check(view.orbiting and view.chase.global_basis.z.dot(direction.z) > .98 and player.aim_amount == 1., "aim from the shoulder within F3")
	Input.action_release(&"aim")
	await _frames(14)
	_check(view.orbiting and view.chase.global_basis.z.dot(direction.z) < -.45,"release restores orbit")
	rounds = player.magazine
	await _view_key(KEY_F1)
	_check(player.eye.current and not view.requested and view.body.model.visible
		and (player.eye.cull_mask & Config.BODY_LAYER) == 0, "F1 retains legs and hides helmet")
	await _view_key(KEY_F1)
	_check(player.eye.current and not view.requested, "F1 does not toggle")
	await _view_key(KEY_F3)
	# Inject both actions on the same physics tick. Buffered key events
	# arrive a tick later than action_press and would fire in free view.
	await process_frame
	Input.action_press(&"fire")
	Input.action_press(&"view_follow")
	await _frames(2)
	Input.action_release(&"view_follow")
	_check(view.chase.current and view.third and not view.inspecting, "F2 restores shoulder from orbit")
	_check(rounds == player.magazine, "simultaneous click and F2 leave the magazine untouched")
	Input.action_release(&"fire")
	await _frames()
	await _view_key(KEY_V)
	_check(player.eye.current and not view.requested, "V still returns to first person")
	await _view_key(KEY_V)
	_check(view.third and not view.inspecting, "V still selects shoulder view")


# Trace through the actual skinned suit. A projected joint by itself can
# be off screen or completely buried under the plate carrier.
func _suit_faces(part: MeshInstance3D, rig: Skeleton3D, faces: PackedVector3Array, zones: PackedByteArray) -> void:
	if not part.is_visible_in_tree() or not (part.layers & player.eye.cull_mask):
		return
	var pose: Array[Transform3D] = []
	for i in part.skin.get_bind_count():
		var bone := rig.find_bone(part.skin.get_bind_name(i))
		pose.append(rig.global_transform * rig.get_bone_global_pose(bone) * part.skin.get_bind_pose(i))
	for surface in part.mesh.get_surface_count():
		var data := part.mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var joints: PackedInt32Array = data[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
		var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		var stride := joints.size()/points.size()
		var skin := PackedVector3Array()
		skin.resize(points.size())
		for j in points.size():
			var p := Vector3.ZERO
			for i in range(j*stride,(j+1)*stride):
				if weights[i] > 0.:
					p += (pose[joints[i]] * points[j]) * weights[i]
			skin[j] = p
		for i in range(0,indices.size(),3):
			var a := indices[i]
			var b := indices[i+1]
			var c := indices[i+2]
			faces.append(skin[a])
			faces.append(skin[b])
			faces.append(skin[c])
			var center := (points[a]+points[b]+points[c])/3.
			var zone := 0
			if part.name == &"Lowerbody":
				if center.y > .97:
					zone = 1
				else:
					zone = 2 if center.y > .66 else (4 if center.y > .30 else 6)
					zone += int(center.x > 0.)
			zones.append(zone)


func _check_boot_projection() -> void:
	var body := player.view.body
	var faces := PackedVector3Array()
	var zones := PackedByteArray()
	for key in ["Cuirass","Lowerbody"]:
		_suit_faces(body.model.find_child(key,true,false), body.skeleton, faces, zones)
	var suit := TriangleMesh.new()
	if faces.is_empty() or not suit.create_from_faces(faces):
		_check(false, "visible suit triangles")
		return
	var labels := ["vest","belt","thigh L","thigh R","knee L","knee R","boot L","boot R"]
	var coverage := [0,0,0,0,0,0,0,0]
	var screen := player.eye.get_viewport().get_visible_rect()
	var eye := player.eye.global_position
	var gap := 0
	var longest := 0
	var started := false
	for row in range(30,100):
		var occupied := 0
		for column in range(-48,49):
			var pixel := screen.get_center() + Vector2(column,row-50)*screen.size.y*.01
			if not screen.has_point(pixel):
				continue
			var ray := player.eye.project_ray_normal(pixel)
			var hit := suit.intersect_segment(eye+ray*player.eye.near,eye+ray*2.)
			if hit:
				coverage[zones[hit.face_index]] += 1
				occupied += 1
		if occupied > 1:
			started = true
			longest = maxi(longest,gap)
			gap = 0
		elif started:
			gap += 1
	print("F1 suit ",player.eye.rotation.x," ",coverage," gap=",longest)
	for i in labels.size():
		_check(coverage[i] >= 5, "visible "+labels[i])
	_check(longest < 2, "continuous silhouette between boots and vest")


func _check_trigger() -> void:
	var view := player.view
	var body := view.body
	var pad := player.trigger_pad()
	_check(pad != null, "working trigger %d" % player.weapons.primary)
	if pad:
		var rest := pad.global_position
		for pressure: float in [0., .5, 1., 0.]:
			player._set_trigger(pressure)
			view.tick(0.)
			var tip := body.skeleton.get_bone_global_pose(body._bones.TipIndexR)
			var finger := body.skeleton.to_global(tip * (Vector3.UP*.017))
			var distance := finger.distance_to(pad.global_position)
			_check(distance < .022, "index tracks trigger pad %d d=%.4f" % [player.weapons.primary, distance])
			_check((rest.distance_to(pad.global_position) > .0001) == (pressure > 0.), "trigger displacement and return")


# Stage 1 visual samples. Do not bind inputs, change collisions, advance
# the ammo clock or require an actual malfunction for the demonstration.
func _poses() -> void:
	var simulation := player.is_physics_processing()
	player.set_physics_process(false)
	var view := player.view
	view.tick(0.)
	var body := view.body
	var legs := body.model.find_child("Lowerbody", true, false) as MeshInstance3D
	var sleeve := body.model.find_child("LeftSleeve", true, false) as MeshInstance3D
	var right := body.model.find_child("Arms", true, false) as MeshInstance3D
	_check((player.eye.cull_mask & legs.layers) != 0 and (player.eye.cull_mask & sleeve.layers) != 0
		and right.layers == sleeve.layers and player._support_hand.mesh == null, "one skinned pair and lower body in F1")
	var grip := body.skeleton.get_bone_global_pose(body._bones.HandL)
	_check_trigger()
	for pitch: float in [-1.32, -1.51]:
		player.eye.rotation.x = pitch
		view.tick(0.)
		_check_boot_projection()
		await _capture("01-feet" if pitch > -1.4 else "01-feet-limit")
	player.eye.rotation.x = 0.
	for value: float in [.2, .5, .8]:
		body.wipe_progress = value
		view.tick(0.)
		var knuckle := body.skeleton.get_bone_global_pose(body._bones.MiddleL).origin
		var uv := player.eye.unproject_position(body.skeleton.to_global(knuckle)) / player.eye.get_viewport().get_visible_rect().size
		_check((sleeve.layers & player.eye.cull_mask) != 0 and player._support_hand.mesh == null
			and uv.distance_to(body.Stroke.center(value)) < .045, "glove follows glass contact")
		_check(body.skeleton.get_bone_global_pose(body._bones.HandL).is_finite(), "visor IK")
		await _capture("01-wipe-%d" % roundi(value*100.))
	body.wipe_progress = 0.
	view.tick(0.)
	_check((sleeve.layers & player.eye.cull_mask) != 0 and grip.is_equal_approx(body.skeleton.get_bone_global_pose(body._bones.HandL)), "normal grip after wipe")
	player.gesture_progress = .5
	view.tick(0.)
	var pip: int = body._bones.PipMiddleL
	var pinky: int = body._bones.PipLittleL
	_check(body.skeleton.get_bone_pose_rotation(pip).angle_to(body.skeleton.get_bone_rest(pip).basis.get_rotation_quaternion()) > 1.
		and body.skeleton.get_bone_pose_rotation(pinky).angle_to(body.skeleton.get_bone_rest(pinky).basis.get_rotation_quaternion()) < .2, "shaka finger articulation")
	# Last joint to fingertip lengths from the glove pattern in bind space.
	var thumb := body.skeleton.get_bone_global_pose(body._bones.TipThumbL) * (Vector3.UP*.036)
	var little := body.skeleton.get_bone_global_pose(body._bones.TipLittleL) * (Vector3.UP*.022)
	var thumb_uv := player.eye.unproject_position(body.skeleton.to_global(thumb))
	var little_uv := player.eye.unproject_position(body.skeleton.to_global(little))
	_check(thumb.distance_to(little) > .19
		and little_uv.x - thumb_uv.x > player.eye.get_viewport().get_visible_rect().size.y*.27,
		"shaka thumb and little fingertip separation in hand and screen space")
	await _capture("01-gesture")
	player.gesture_progress = 0.
	view.tick(0.)
	_check(grip.is_equal_approx(body.skeleton.get_bone_global_pose(body._bones.HandL)), "normal grip after gesture")
	var rounds := player.magazine
	body.prone_amount = 1.
	player.eye.position.y = .42
	view.tick(0.)
	_check(body.skeleton.get_bone_global_pose(body._bones.Pelvis).origin.y < .28, "prone pose")
	await _angle("01-prone", Vector3(-1.64,.73,-.84), Vector3(0,.29,.25))
	player.eye.position.y = player.STAND_EYE
	body.prone_amount = 0.
	for level in [1, 2, 3]:
		body.jam_severity = level
		body.jam_progress = .53
		player._update_aim(0., false)
		view.tick(0.)
		_check(player.magazine == rounds and player._support_hand.position.is_finite(), "visual jam %d" % level)
		await _capture("01-jam-%d" % level)
	body.jam_progress = 0.
	body.jam_severity = 1
	player._update_aim(0., false)
	view.tick(0.)
	var specimen := preload("res://scripts/codex_equipment.gd").specimen(&"operator", [])
	var lamp := body._lamp_lens
	_check(lamp != null, "lamp surface on helmet")
	var preview_helmet: MeshInstance3D = specimen.find_child("Helmet",true,false)
	if lamp:
		var was_lit := player.flashlight.visible
		for lit in [true, false, was_lit]:
			player.flashlight.visible = lit
			view.tick(1./60.)
			_check(lamp.emission_enabled == lit, "helmet follows flashlight")
		for idx in preview_helmet.mesh.get_surface_count():
			_check(preview_helmet.get_active_material(idx) != lamp, "emission isolated from preview")
	for key in ["Helmet", "Cuirass", "Arms", "Lowerbody", "LeftSleeve"]:
		_check(specimen.find_child(key, true, false).visible, "codex equipment " + key)
	specimen.free()
	player.set_physics_process(simulation)


func _body() -> void:
	await _warp(Vector3(31.3, 16.193, 5.96))
	_check(player.eye.current and not player.view.requested, "first person on entry")
	# Allow the simulated 180-degree teleport turn to settle before the resting projection.
	await _frames(42)
	await _measure("visor")
	await _capture("01-visor")
	await _poses()
	await _view_key(KEY_F2)
	_check(player.view.third and not player.view.inspecting, "F2 selects shoulder camera")
	await _frames()
	var body := player.view.body
	_check(player.view.chase.current and body.model.visible and body.skeleton.get_bone_count() == 59, "rig in chase mode")
	_check((player.view.chase.cull_mask & body.SLEEVE_LAYER) != 0 and player._support_hand.mesh == null, "no duplicate sleeves")
	var finger := body.skeleton.find_bone("TipIndexL")
	var first := body.skeleton.get_bone_pose(finger)
	for frame in 20:
		player.view.tick(0.)
	_check(first.is_equal_approx(body.skeleton.get_bone_pose(finger)), "finger rotation does not accumulate")
	await _measure("third")
	await _capture("02-third")
	await _check_views()
	await _angle("02-front", Vector3(-1.3,1.53,-1.62), Vector3(0,1.1,-.17))
	for key in ["WristSeal","Thermal","LeftGuard","Medical5","Rank5","ThighGuard"]:
		_check(body.model.find_child(key,true,false) == null, "removed " + key)
	await _capture("03-standard")
	await _angle("03-armor", Vector3(-1.06,1.58,-1.23), Vector3(0,1.23,-.17))
	Input.action_press(&"crouch")
	await _frames(26)
	player.view.tick(.1)
	_check(player.crouching and body.skeleton.get_bone_global_pose(body._bones.Pelvis).origin.y < .56, "crouched IK")
	await _capture("04-crouch")
	await _angle("04-legs",Vector3(1.7,.67,-.38),Vector3(0,.52,-.1))
	Input.action_release(&"crouch")
	await _frames(24)
	Input.action_press(&"jump")
	await _frames(5)
	Input.action_release(&"jump")
	player.view.tick(.1)
	_check(body._airborne > .5, "jump")
	await _frames(65)
	for kind in [Kind.SNIPER, Kind.SHOTGUN, Kind.LAUNCHER, Kind.LMG, Kind.RIFLE]:
		player.weapons.issue(kind)
		await _frames(ceili(player.motion.draw_time*60.)+2)
		player.view.tick(.1)
		_check(player.weapons.primary == kind and player.view.third, "third person primary %d" % kind)
		_check_trigger()
		player.magazine -= 1
		player.reload_rifle()
		player._advance_reload(player._reload_duration * .52)
		player._update_aim(.1, false)
		player.view.tick(.1)
		_check(player.reload_left > 0. and body.skeleton.get_bone_global_pose(body._bones.HandL).is_finite(), "magazine IK %d" % kind)
		await _capture("05-reload-%d" % kind)
		await _angle("05-side-%d" % kind, Vector3(-1.38,1.35,-.66),Vector3(0,1.27,-.23))
		player._advance_reload(5.)
	for slot in [2, 3, 4, 5, 6, 1]:
		player.set_tool(slot)
		player.view.tick(.1)
		_check(player.tool == slot and player.view.third, "third person tool %d" % slot)
		await _capture("06-tool-%d" % slot)
		await _angle("06-grip-%d" % slot, Vector3(1.17,1.5,-1.),Vector3(0,1.27,-.23))
	player.set_remote(true)
	player.view.tick(.1)
	_check(body.model.is_visible_in_tree() and not player._weapon_slot.visible, "remote operator")
	player.set_remote(false)
	player.view.tick(.1)
	_check(player._weapon_slot.visible and player.view.chase.current, "return from console")
	var wall := AsterArt.collider(game, Vector3(2., 2., .1), player.global_position + Vector3(0, 1., -.51), AsterArt.SOLID)
	await _frames(2)
	player.view.tick(.1)
	_check(player.eye.current and not player.view.third and body.model.visible
		and (player.eye.cull_mask & Config.BODY_LAYER) == 0, "near wall retracts chase without clipping helmet")
	await _view_key(KEY_F3)
	_check(player.view.inspecting and not player.view.orbiting and player.eye.current, "orbit cannot cross a close wall")
	wall.queue_free()
	await _frames()
	player.view.tick(.1)
	_check(player.view.orbiting, "orbit resumes after wall clears")
	await _view_key(KEY_F2)
	_check(player.view.third, "chase resumes in the open")
	# With a vertical strip crossing the muzzle but not the offset camera,
	# the trace must stop against it on the player's side.
	player.set_physics_process(false)
	var muzzle := player._rifle.to_global(player.MUZZLE)
	var blocker := AsterArt.collider(game, Vector3(.28, .42, .04), player.eye.global_position.lerp(muzzle, .72), AsterArt.SOLID)
	await _frames()
	player._shot_timer = 0.
	player.fire_rifle()
	var bullet: AsterBallistics.Round = game.ballistics._rounds.back()
	_check(bullet.launch.z < blocker.global_position.z and bullet.launch.z > player.eye.global_position.z
		and not bullet.operator_visible, "chase obstruction launch")
	game.ballistics.tick(.05)
	_check(not game.ballistics._rounds.has(bullet), "projectile caught by cover")
	blocker.queue_free()
	player.set_physics_process(true)
	player.view.toggle()
	_check(player.eye.current and (player.eye.cull_mask & body.SLEEVE_LAYER) != 0 and player._support_hand.mesh == null, "hands restored")


func _shelter() -> void:
	var state := player.weather
	var open := Vector3(31.3, 16.193, 5.96)
	for spot: Vector3 in [AsterCommandLift.CENTER, game.field_hospital.global_position,
			Vector3(1.13, 7.02, -9.56), AsterCommandLift.LIFT_BASE]:
		player.global_position = spot
		_check(state.roof(player), "roof at %s" % spot)
	await _warp(open)
	_check(not state.roof(player), "open drone deck")
	var cable := AsterArt.collider(game, Vector3(2., .03, .04), open + Vector3.UP * 2.6, AsterArt.SOLID)
	await _frames()
	_check(not state.roof(player), "thin cable")
	cable.queue_free()
	var before := player.hp
	player.set_remote(true)
	game.daylight._storm_left = 4.
	await _frames(64)
	_check(absf(before - player.hp - Config.STORM_DPS*64./60.) < .009, "storm hits operator during remote control")
	player.set_remote(false)
	var canopy := AsterArt.collider(game, Vector3(2., .165, 2.), open + Vector3.UP * 2.6, AsterArt.SOLID)
	await _frames(23)
	var protected_hp := player.hp
	await _frames(50)
	_check(state.sheltered and is_equal_approx(player.hp, protected_hp), "confirmed roof stops damage")
	canopy.queue_free()
	await _frames(19)
	_check(not state.sheltered, "leaving roof")
	var outdoor_hp := player.hp
	await _frames(69)
	_check(absf(outdoor_hp-player.hp-Config.STORM_DPS*69./60.) < .009 and "ОЗ/МИН" in state.label, "visor does not grant immunity")
	game.daylight._storm_left = 0.
	await _frames()
	_check(state.label.is_empty(), "storm ends")
	await _capture("06-seal-first")


func _rests() -> void:
	player.weapons.issue(Kind.LMG)
	await _warp(Vector3(-15, 12.324, 5.72))
	Input.action_press(&"aim")
	await _frames(26)
	_check(not player.bipod.active, "parapet too low for standing")
	_lmg_range()
	Input.action_release(&"aim")
	Input.action_press(&"crouch")
	await _frames(29)
	Input.action_press(&"aim")
	await _frames(ceili(Config.BIPOD_SET*60.)+2)
	_check(player.bipod.active and player.bipod.feet.size() == 2, "crouched at gallery parapet")
	Input.action_release(&"crouch")
	Input.action_release(&"aim")
	await _frames(14)
	player._set_stance(false, true)
	for kind in [Kind.RIFLE, Kind.SNIPER, Kind.LMG, Kind.SHOTGUN, Kind.LAUNCHER]:
		player.weapons.issue(kind)
		await _warp(Vector3(-15, 12.324, 4.84))
		_check(player._legs_clear(player.global_transform), "prone footprint fits gallery")
		Input.action_press(&"aim")
		await _frames(26)
		_check(not player.bipod.active, "gallery parapet blocks muzzle %d" % kind)
		Input.action_release(&"aim")
		await _frames(20)
		await _warp(Vector3(-14.5, 7.0117, 6.75))
		await _frames(20)
		Input.action_press(&"aim")
		await _frames(ceili(Config.BIPOD_SET*60.)+2)  # Sample after the stock settles.
		var capable: bool = kind in [Kind.SNIPER, Kind.LMG]
		_check(player.bipod.active == capable, "terrace support eligibility %d" % kind)
		if capable:
			_check(player.bipod.feet.size() == 2, "both pads %d" % kind)
			player.look(Vector2(1700, 650))
			_check(absf(angle_difference(PI, player.rotation.y)) <= deg_to_rad(Config.BIPOD_YAW)+.001, "sector %d" % kind)
			player.rotation.y = PI
			player.eye.rotation.x = 0.
			player._shot_timer = 0.
			player.fire_rifle()
			_check(player._view_kick == 0. and (player._recoil > 0.) == (kind == Kind.LMG), "supported impulse %d" % kind)
			await _capture("07-rest-%d" % kind)
			Input.action_press(&"left")
			await _frames(2)
			_check(not player.bipod.active and player.velocity.x > 0., "movement releases %d" % kind)
			Input.action_release(&"left")
		Input.action_release(&"aim")
		await _frames(14)
	player.weapons.issue(Kind.SNIPER)
	player.view.toggle()
	# The scout's rear landing cradle now occupies the sweep behind a
	# prone operator on the centreline. Retain the bipod through the
	# fallback, then verify F2 over the clear outer strip of the same deck.
	await _warp(Vector3(31.3, 16.193, 3.28))
	Input.action_press(&"aim")
	await _frames(26)
	_check(player.bipod.active and not player.view.third, "bipod held beside scout cradle in close view")
	Input.action_release(&"aim")
	await _frames(14)
	await _warp(Vector3(32.83, 16.193, 3.28))
	Input.action_press(&"aim")
	await _frames(26)
	_check(player.bipod.active and player.view.third, "flight deck height and third person rest")
	await _capture("07-chase-ads")
	await _angle("07-legs",Vector3(-1.14,.76,-.65), Vector3(0,.35,-.41))
	player.view.toggle()
	Input.action_release(&"aim")
	await _warp(Vector3(31.3, 16.193, 3.28))
	Input.action_press(&"aim")
	await _frames(18)
	_check(player.bipod.active, "flat floor without ledge")
	Input.action_release(&"aim")
	var ledge := AsterArt.collider(game, Vector3(1.7, .10, .28), player.global_position + Vector3(0, .065, .81), AsterArt.SOLID)
	await _frames()
	Input.action_press(&"aim")
	await _frames(19)
	_check(player.bipod.active, "portable ledge")
	ledge.queue_free()
	await _frames()
	_check(not player.bipod.active, "lost support")
	Input.action_release(&"aim")
	player.weapons.issue(Kind.RIFLE)
	player._set_stance(false)
	await _frames()



func _lmg_range() -> void:
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = AsterArt.SOLID | AsterArt.ACCESS
	var world := player.get_world_3d()
	var speed: float = AsterBallistics.OPERATOR_SPEEDS[&"lmg"]
	var reach := player.weapons.active().stat(AsterRifleTuning.Path.RANGE)
	var from := player._weapon_slot.to_global(player.weapon_view.muzzle())
	var clear := PackedInt32Array()
	for metres in range(10, 127, 2):
		var target := Vector3(-15, AsterTerrain.surface_height(-15., 6.384 + metres) + .75, 6.384 + metres)
		var aim := AsterBallistics.intercept(from, target, Vector3.ZERO, speed)
		if from.distance_to(aim) <= reach and AsterBallistics.clear_path(world, query, from, aim, speed):
			clear.append(metres)
	print("M75 gallery front ", clear)
	_check(clear.size() > 5, "M75 clear flight paths")


func _trajectories(gun: Node3D, index: int) -> void:
	# Two-metre terrain samples at torso height. Count a reachable sample only
	# if the barrel clears the parapet and the curved flight clears cover.
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = AsterArt.SOLID | AsterArt.ACCESS
	var world := gun.get_world_3d()
	var speed: float = AsterBallistics.OPERATOR_SPEEDS[&"hmg"]
	var total := 0
	var bands: Array[String] = []
	for turn: float in [-40., -20., 0., 20., 40.]:
		gun.fork.rotation.y = deg_to_rad(turn)
		var heading: Vector3 = -gun.fork.global_basis.z
		var distances := PackedInt32Array()
		for metres in range(10, int(Config.HMG_RANGE) + 1, 2):
			var target: Vector3 = gun.global_position + heading * metres
			target.y = AsterTerrain.surface_height(target.x, target.z) + .75
			var start: Vector3 = gun.gun.to_global(gun.MUZZLE)
			var aim := AsterBallistics.intercept(start, target, Vector3.ZERO, speed)
			var pitch := asin(start.direction_to(aim).y)
			if pitch < -deg_to_rad(Config.HMG_DOWN) or pitch > deg_to_rad(Config.HMG_UP):
				continue
			gun.cradle.rotation.x = pitch
			if not gun.clear_bore():
				continue
			start = gun.gun.to_global(gun.MUZZLE)
			aim = AsterBallistics.intercept(start, target, Vector3.ZERO, speed)
			if start.distance_to(aim) <= Config.HMG_RANGE and AsterBallistics.clear_path(world, query, start, aim, speed):
				distances.append(metres)
		total += distances.size()
		bands.append("none" if distances.is_empty() else "%d-%d (%d)" % [distances[0], distances[-1], distances.size()])
	print("HMG ", index, ": ", bands, "  sum ", total)
	_check(total > 30, "clear curved trajectories %d" % index)
	gun.fork.rotation.y = 0.
	gun.cradle.rotation.x = 0.


func _emplacements() -> void:
	_check(player.emplacements.size() == 4, "four emplacements")
	game.recon.flight.buy()
	await _frames()
	for index in player.emplacements.size():
		var gun := player.emplacements[index]
		await _warp(gun.to_global(Vector3(0, 0, 1.65)))
		player.interaction.refresh()
		_check(gun.supported and player.interaction.usable == gun, "reachable gun %d" % index)
		_check("КП-12 «Заслон» ×3" in player.interaction.action_hint(), "3x boarding prompt %d" % index)
		_check(not gun.trigger(true) and not gun.needs_drone_ammo(80), "unattended %d" % index)
		player.interaction.start()
		player.interaction.tick(game.balance.terminal_access_time + .05)
		_check(player.mounted == gun and gun.camera.current, "interact boards %d" % index)
		if not player.mounted:
			continue
		_trajectories(gun, index)
		_check(gun._heat != null, "barrel material %d" % index)
		var stock: int = game.warehouse.stock(gun.AMMO)
		var used: int = gun.rounds
		_check(used == 1000 and gun.reserve == 10000 and gun.belt.visible, "issued belt and reserve %d" % index)
		_check(gun.load_from_stock() == 0 and not gun.needs_drone_ammo(80), "no resupply at full load %d" % index)
		var magazine := player.magazine
		player.fire_rifle()
		_check(magazine == player.magazine, "handheld blocked %d" % index)
		gun.look(Vector2(0, 130), player.sensitivity)
		if index == 0:
			await _measure("HMG")
		await _capture("08-emplacement-%d" % index)
		await _angle("08-support-%d" % index,Vector3(-2.28,1.35,-2.62), Vector3(0,.8,-1.67))
		var origin: Vector3 = gun.gun.to_global(gun.MUZZLE)
		var fired: bool = gun.trigger(true)
		_check(fired and gun.rounds == used - 1 and gun._barrel.heat > 0., "live shot %d" % index)
		if fired:
			var round_: AsterBallistics.Round = game.ballistics._rounds.back()
			_check(round_.operator_id == &"hmg" and round_.launch.is_equal_approx(origin)
				and round_.initial_velocity.length() > 179. and round_.damage == Config.HMG_DAMAGE
				and round_.remaining == 250. and is_equal_approx(round_.duration, 250. / round_.speed),
				"muzzle and profile %d" % index)
		_check(not gun.trigger(true), "fire interval %d" % index)
		gun.trigger(false)
		_check(gun.load_from_stock() == 1 and gun.reserve == 9999, "one spent round %d" % index)
		_check(not gun.trigger(true) and gun.load_from_stock() == 0, "exclusive reload %d" % index)
		gun._physics_process(Config.HMG_RELOAD)
		_check(gun.rounds == gun.capacity() and game.warehouse.stock(gun.AMMO) == stock, "local belt change %d" % index)
		# Keep the same traverse angle as the original 2x grip inspection.
		gun.look(Vector2(525., 135.), player.sensitivity)
		_check(is_equal_approx(gun.fork.rotation.y, -525. * player.sensitivity / 3.), "3x aim sensitivity %d" % index)
		player.view.tick(.1)
		_check(absf(gun.fork.rotation.y) > .3 and player.view.body.model.visible, "operator follows grips %d" % index)
		await _angle("08-grips-%d" % index,Vector3(-1.78,1.51,-.74),Vector3(0,1.13,-.69))
		gun.leave()
		_check(player.eye.current and not player.mounted and player._weapon_slot.visible, "exit %d" % index)
	var one := player.emplacements[0]
	await _warp(one.to_global(Vector3(0, 0, 1.5)))
	one.board()
	player.damage(100000., INF)
	_check(not player.mounted and not player.alive and not one.occupied, "death clears seat")
	player.respawn(Vector3(31.3, 16.193, 5.96))
	_check(player.eye.current and player._weapon_slot.visible and not player.bipod.active, "respawn resets view")


func _thermal_key() -> void:
	Input.action_press(&"thermal")
	await _frames(2)
	Input.action_release(&"thermal")
	await _frames(4)


func _thermal_at_post() -> void:
	var gun := player.emplacements[2]
	await _warp(gun.to_global(Vector3(0, 0, 1.65)))
	if not gun.board():
		_check(false, "board with standard helmet")
		return
	await _thermal_key()
	_check(player.thermal_enabled and game.hud._thermal_view.visible, "mounted visor available without purchase")
	await _thermal_key()
	_check(not player.thermal_enabled, "mounted visor switches off")
	gun.leave()
	game.ballistics.tick(1.)
	await _thermal_key()
	_check(player.thermal_enabled and game.hud._thermal_view.is_visible_in_tree(), "visor active before boarding")
	if not gun.board():
		_check(false, "board with hot visor")
		return
	await _frames()
	_check(gun.camera.current and game.hud._thermal_view.is_visible_in_tree(), "boarding retains thermal postprocess")
	var at := gun.global_position + Vector3.BACK * 36.
	at.y = AsterTerrain.surface_height(at.x, at.z)
	var bug: AsterBug = game.assault.spawn_enemy(at)
	bug.set_physics_process(false)
	bug.global_position = at
	for i in 2:
		gun.cradle.rotation.x = asin(gun.camera.global_position.direction_to(at + Vector3.UP * .78).y)
	_check(bug._thermal, "new target has a thermal signature at the gun")
	await _thermal_key()
	_check(not bug._thermal and not player.thermal_enabled and not game.hud._thermal_view.visible, "switch off at the gun")
	await _thermal_key()
	_check(bug._thermal and player.thermal_enabled and game.hud._weapon.text.ends_with("ИК"), "switch on at the gun")
	await _capture("09-hmg-thermal")
	var health := bug.hp
	_check(gun.trigger(true) and player.hit_flash == 0., "no confirmation until contact")
	gun.trigger(false)
	game.ballistics.tick(.30)
	_check(bug.hp < health and player.hit_flash > 0., "actual mounted impact confirms damage")
	await _capture("09-hmg-hit")
	await _frames(12)
	_check(player.hit_flash == 0., "mounted hit confirmation expires")
	gun.leave()
	await _frames()
	_check(player.thermal_enabled and game.hud._thermal_view.is_visible_in_tree(), "leaving retains active visor")
	await _thermal_key()


func _reserve_and_courier() -> void:
	var gun := player.emplacements[0]
	await _warp(gun.to_global(Vector3(0, 0, 1.65)))
	if not gun.board():
		_check(false, "board for supply check")
		return
	var personal := Vector2i(player.magazine, player.reserve)
	var stock: int = game.warehouse.stock(gun.AMMO)
	gun.rounds = 970
	gun.reserve = 17
	Input.action_press(&"reload")
	await _frames(2)
	Input.action_release(&"reload")
	_check(gun.reload_left > 0. and gun.rounds == 970 and gun.reserve == 0, "R takes the remaining reserve once")
	gun.leave()
	gun._physics_process(Config.HMG_RELOAD)
	_check(gun.rounds == 987 and not gun.needs_drone_ammo(100), "partial belt completes unattended")
	_check(gun.board() and gun.reserve == 0 and gun.rounds == 987, "no refill on re-entry")
	_check(game.warehouse.stock(gun.AMMO) == stock, "no depot draw while using the reserve")
	game.ammo_fleet.tick(.25)
	var courier: AsterAmmoDrone = gun.delivery_drone
	_check(courier != null, "low reserve requests courier")
	if courier:
		for tick in 600:
			courier.tick(.1)
			if courier.payload > 0:
				break
		_check(courier.payload > 0 and gun.load_from_stock() == 0, "no double loading during delivery")
		_check(game.warehouse.stock(gun.AMMO) == stock - courier.payload, "exact pickup")
		courier.cancel_delivery()
		_check(game.warehouse.stock(gun.AMMO) == stock and gun.delivery_drone == null, "cancel returns cargo")
	_check(gun.load_from_stock() == 13 and gun.load_from_stock() == 0, "emergency draw for partial belt")
	gun._physics_process(Config.HMG_RELOAD)
	_check(game.warehouse.stock(gun.AMMO) == stock - 13 and gun.rounds == 1000 and gun.reserve == 0,
		"emergency draw spends only missing cartridges")
	# A full belt must not prevent a delivery. The courier is limited by its own cargo capacity.
	gun.reserve = 3334
	_check(not gun.needs_drone_ammo(100), "above request threshold")
	gun.reserve = 3333
	for level in AsterTuning.MAX_LEVEL:
		game.drone_tuning.apply_upgrade(AsterDroneTuning.Path.PAYLOAD)
	for tick in 600:
		game.ammo_fleet.tick(.1)
		if gun.reserve > 3333:
			break
	var delivered: int = game.drone_tuning.payload_for(gun.AMMO)
	_check(gun.reserve == 3333 + delivered and gun.rounds == 1000 and gun.reload_left == 0., "courier fills reserve only")
	_check(game.warehouse.stock(gun.AMMO) == stock - 13 - delivered, "depot accounts for both sources")
	gun.leave()
	_check(Vector2i(player.magazine, player.reserve) == personal, "personal ammunition untouched")


func _flight_limit() -> void:
	# Two plates on the actual bore path, just inside and outside range.
	# Position them after trigger() so dispersion cannot turn a range check
	# into a lateral miss. The projectile, gravity and collision code are live.
	var ammo: AsterBallistics = game.ballistics
	ammo.tick(3.)
	for index in player.emplacements.size():
		var gun := player.emplacements[index]
		await _warp(gun.to_global(Vector3(0, 0, 1.65)))
		if not gun.board():
			_check(false, "range seat %d" % index)
			continue
		gun.cradle.rotation.x = deg_to_rad(4.)
		for distance: float in [249., 251.]:
			await _frames(6)
			if not gun.trigger(true):
				_check(false, "range shot %d" % index)
				break
			gun.trigger(false)
			var round_: AsterBallistics.Round = ammo._rounds.back()
			var center := round_.point_at(distance / round_.initial_velocity.z)
			var plate := AsterArt.collider(game, Vector3(.3, .3, .02), center, AsterArt.SOLID)
			await _frames(2)
			ammo.tick(126. / 180.)
			_check(ammo._rounds.has(round_) and round_.position.z - round_.launch.z > 125., "past old flight limit")
			ammo.tick(122. / 180.)
			_check(ammo._rounds.has(round_) and absf(round_.remaining - 2.) < .001, "two metres left")
			ammo.tick(3. / 180.)
			_check(not ammo._rounds.has(round_), "round retired")
			if distance == 249.:
				_check(round_.position.distance_to(center) < .02 and round_.remaining > 0., "hit at 249 m")
			else:
				_check(round_.position.z < center.z - 1. and round_.remaining == 0.
					and absf(round_.flight_age - 250. / 180.) < .00001, "expired before 251 m")
			print("KP-12 ", index + 1, " plate=", distance, " forward=", round_.position.z - round_.launch.z,
				" flight=", round_.flight_age, " left=", round_.remaining)
			plate.free()
		gun.leave()


func _support_loss() -> void:
	var gun := player.emplacements[1]
	await _warp(gun.to_global(Vector3(0,0,1.52)))
	gun.board()
	_check(gun.occupied, "seat before support loss")
	gun.global_position += Vector3.UP * 1.1
	await _frames(3)
	_check(not gun.supported and not gun.occupied and player.eye.current, "lost support releases camera")

# Demonstration of the pose controls, independent of the storm's random faults.
func _pose_reel() -> void:
	await _warp(Vector3(31.3, 16.193, 5.96))
	game.daylight.set_clock(116., true)
	player.set_physics_process(false)
	var body := player.view.body
	var side := Camera3D.new()
	game.add_child(side)
	side.cull_mask = player.view.chase.cull_mask
	side.fov = 65.
	side.global_position = player.to_global(Vector3(-1.64, .9, -.84))
	side.look_at(player.to_global(Vector3(0, .82, .21)))
	for frame in 240:
		var t := frame / 24.
		if frame == 0:
			player.weather.deposits = Vector3(.91,.82,.52)
		if frame < 60:
			var progress := clampf((t - .5) / 1.45, 0., 1.)
			body.wipe_progress = progress
			if frame <= 47:
				player.weather.wipe_lens(progress)
		elif frame < 108:
			player.eye.rotation.x = -1.48 * sin(PI * (frame - 60.) / 48.)
		elif frame < 180:
			if frame == 108:
				player.eye.rotation.x = 0.
				player.weather.reset_lens()
				game.hud.hide()
			body.prone_amount = smoothstep(4.5, 5.5, t) * (1. - smoothstep(6.4, 7.45, t))
			player.eye.position.y = lerpf(player.STAND_EYE, .42, body.prone_amount)
		else:
			if frame == 180:
				player.eye.make_current()
				game.hud.show()
			body.jam_severity = 3
			body.jam_progress = clampf((t - 7.5) / 2.45, 0., 1.)
		player._update_aim(1./24., false)
		player.view.tick(1./24.)
		if frame >= 108 and frame < 180:
			side.look_at(player.to_global(Vector3(0, lerpf(.82, .29, body.prone_amount), .24)))
			side.make_current()
		game.hud._update()
		await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		_check(shot.save_jpg(capture_dir.path_join("%04d.jpg" % frame), .94) == OK, "reel frame")
	print("POSE REEL checks=", checks, " failures=", failures)
