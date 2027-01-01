extends SceneTree
# --fixed-fps 60 --script tests/knife_wrist.gd -- --automated --settings-file PATH [--capture-dir DIR]
const Mode := preload("res://scripts/operator_view.gd").Mode
const MARKS := {28:"hold", 40:"slice", 69:"thrust", 141:"run"}
var player: AsterPlayer
var game: Node
var folder := ""
var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--settings-file" not in args or "--automated" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	if "--capture-dir" in args and DisplayServer.get_name()!="headless":
		folder = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(folder)
		root.content_scale_size = Vector2i(1280,720)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	RenderingServer.render_loop_enabled = false
	game = load("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.hud.hide()
	game.daylight.set_clock(72.,true)
	player = game.player
	for i in 8:
		await physics_frame
	for mode in [Mode.FIRST,Mode.FOLLOW]:
		await _cycle(mode)
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("KNIFE checks=",checks," failures=",failures)
	quit(int(failures>0))

func _point(name: String) -> Vector3:
	var rig := player.view.body.skeleton
	return rig.to_global(rig.get_bone_global_pose(rig.find_bone(name+"R")).origin)

func _cycle(mode: int) -> void:
	player.respawn(Vector3(0.,AsterTerrain.surface_height(0,26)+.065,26.),true)
	player.rotation.y = PI
	player.eye.rotation.x = -.07
	player.view.select(mode)
	player.set_tool(AsterPlayer.KNIFE_SLOT)
	var tag := "F%d-" % (mode+1)
	var peak := 0.
	var clearance := INF
	var rolled := 0.
	var motion := 0.
	var previous := Quaternion.IDENTITY
	var elbow_jump := 0.
	var last_elbow := Vector3.ZERO
	var low := INF
	var high := 0.
	var thumb := 0.
	var baseline := Vector3.ZERO
	var slip := 0.
	var last_cuff := Quaternion.IDENTITY
	var cuff_step := 0.
	for frame in 286:
		if frame>=166:
			# Sweep through the old half-turn while cutting up and down.
			player.eye.rotation.x = -.07 + .49*sin((frame-166)*TAU/120.)
		match frame:
			30, 185, 245: player.weapon_view.strike(false)
			60: player.weapon_view.strike(true)
			96: Input.action_press(&"forward")
			112: Input.action_press(&"sprint")
			155:
				Input.action_release(&"sprint")
				Input.action_release(&"forward")
		await physics_frame
		if frame<18:
			continue
		var model: Node3D = player.weapon_view._model
		var seat := Transform3D(model.global_basis.orthonormalized(),model.to_global(Vector3(.092,-.002,0.)))
		var wrist := _point("Hand")
		var forearm := _point("Lower").direction_to(wrist)
		var palm := wrist.direction_to(_point("Middle"))
		var angle := rad_to_deg(forearm.angle_to(palm))
		var across := _point("Index").direction_to(_point("Little"))
		var slant := rad_to_deg(across.angle_to(seat.basis.x))
		peak = maxf(peak,angle)
		var body := player.view.body
		var rig := body.skeleton
		var local: Vector3 = body._carrier.affine_inverse()*rig.to_local(wrist)-body._rest.Chest.origin
		clearance = minf(clearance,-local.z)
		var hand: Basis = rig.get_bone_global_pose(body._bones.HandR).basis*body._rest.HandR.basis.transposed()
		var cuff: Basis = rig.get_bone_global_pose(body._bones.ForearmRollR).basis*body._rest.ForearmRollR.basis.transposed()
		var orientation := hand.get_rotation_quaternion()
		var sleeve := cuff.get_rotation_quaternion()
		var elbow := rig.to_local(_point("Lower"))
		rolled = maxf(rolled,rad_to_deg(orientation.angle_to(sleeve)))
		if frame>18:
			cuff_step = maxf(cuff_step,rad_to_deg(sleeve.angle_to(last_cuff)))
			motion = maxf(motion,rad_to_deg(orientation.angle_to(previous)))
			elbow_jump = maxf(elbow_jump,elbow.distance_to(last_elbow))
		previous = orientation
		last_cuff = sleeve
		last_elbow = elbow
		var inv := seat.affine_inverse()
		if frame==18:
			baseline = inv*wrist
		slip = maxf(slip,baseline.distance_to(inv*wrist))
		_check(slant<15.,tag+"finger row follows handle")
		# Opposing pads touch the oval grip between the guard and pommel.
		for digit in ["Index","Middle","Ring","Little"]:
			var joint := inv*_point("Pip"+digit)
			var tip := inv*_point("Tip"+digit)
			var edge := Geometry3D.get_closest_point_to_segment(Vector3.ZERO,Vector3(0,joint.y,joint.z),Vector3(0,tip.y,tip.z))
			low = minf(low,edge.length())
			high = maxf(high,edge.length())
			_check(absf(joint.x)<.045 and absf(tip.x)<.045 and joint.z>0.,tag+digit+" on grip")
		var opposed := inv*_point("TipThumb")
		thumb = maxf(thumb,Vector2(opposed.y,opposed.z).length())
		_check(opposed.z<0. and absf(opposed.x)<.045,tag+"opposed thumb")
		if frame==165:
			_check(peak<60. and rolled<75.,tag+"wrist and sleeve at rest, strike and sprint")
			_check(clearance>.17,tag+"wrist in front of vest")
			print(tag," level peak=",peak," cuff=",rolled," clearance=",clearance)
		if MARKS.has(frame):
			var label: String = tag+MARKS[frame]
			_check(player.view.third==(mode==Mode.FOLLOW),label+" camera")
			if frame==40 or frame==69:
				var strike := player.weapon_view.blade_pose(0.)
				_check(strike.origin.length()>.30 and player.weapon_view._stabbing==(frame==69),label+" strike")
				_check(player.weapon_view.blade_pose(.36)==Transform3D.IDENTITY,label+" recovery")
			if frame==141:
				_check(player.sprinting,label+" sprint")
			print(label," bend=",angle," slant=",slant," shoulder clearance=",-local.z)
			if not folder.is_empty():
				_capture(label,seat)
	print(tag," max bend=",peak," cuff=",rolled," cuff step=",cuff_step," step=",motion," elbow=",elbow_jump," clearance=",clearance," pads=",low,"..",high," thumb=",thumb," slip=",slip)
	_check(peak<92.,tag+"wrist flexion")
	_check(rolled<100. and cuff_step<32.,tag+"cuff rotation")
	_check(elbow_jump<.10 and motion<30.,tag+"smooth elbow and hand")
	_check(low>.016 and high<.026 and thumb>.020 and thumb<.033,tag+"finger contact")
	_check(slip<.001,tag+"stable grip")

func _capture(label: String, seat: Transform3D) -> void:
	var original := root.get_camera_3d()
	_save(label)
	var detail := Camera3D.new()
	game.add_child(detail)
	detail.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	detail.fov = 34.
	detail.near = .008
	detail.cull_mask = original.cull_mask
	detail.make_current()
	for side in [-1,1]:
		var aim := seat.origin + player.global_basis*Vector3(0,-.015,.035)
		detail.global_position = aim + player.global_basis*Vector3(.34*side,.025,-.18)
		detail.look_at(aim)
		detail.reset_physics_interpolation()
		RenderingServer.camera_set_transform(detail.get_camera_rid(),detail.global_transform)
		_save(label+("-left" if side<0 else "-right"))
	original.make_current()
	detail.free()

func _save(label: String) -> void:
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	_check(image.save_jpg(folder.path_join(label+".jpg"),.93)==OK,label)
