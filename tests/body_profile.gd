extends "res://tests/operator_contact.gd"
## 60 Hz. Compare the same KZ-05 from both sides with the normal F2/F3
## transforms. Only the observer camera moves. See docs/OPERATOR.md.

const Crew := preload("res://scripts/garrison_view.gd")
const CloseScene := preload("res://tests/match_teardown.gd")
var observer: Camera3D
var worst := {}
var samples := 0


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--settings-file" not in args or "--no-garrison" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	Controls.install(Controls.DEFAULTS)
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
		root.content_scale_size = Vector2i(1280,720)
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
		RenderingServer.render_loop_enabled = false
	seed(727)
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.daylight.set_clock(72.,true)
	player = game.player
	await _frames(8)
	game.hud.hide()
	observer = Camera3D.new()
	game.add_child(observer)
	observer.cull_mask = player.view.chase.cull_mask
	var place := Vector3(0.,AsterTerrain.surface_height(0.,26.)+.04,26.)
	for id in [Kind.RIFLE,Kind.LMG,Kind.SNIPER,Kind.SHOTGUN,Kind.LAUNCHER]:
		await _ready_at(id,Mode.FREE,place)
		var label: String = Catalog.IDS[id]
		var rig := player.view.body
		for i in 106:
			if i == 12:
				Input.action_press("fire")
			if i == 15:
				Input.action_release("fire")
			if i == 38:
				Input.action_press("aim")
			if i == 76:
				Input.action_release("aim")
			await _frames(1)
			if not player.view.third:
				continue
			_sample(rig)
			if i in [8,17,68]:
				await _picture(player,rig,label+"-%d"%i)
		print("HERO ",label," ",worst)
		worst.clear()
	player.global_position.x += 8.
	game.set_physics_process(false)
	var body := CharacterBody3D.new()
	game.add_child(body)
	body.global_position = place
	var view := Crew.new()
	view.setup(game,body,3)
	observer.make_current()
	observer.fov = 4.
	observer.global_position = place+Vector3(1.,1.,0.)
	observer.look_at(place+Vector3.UP)
	for i in 272:
		var action := &"watch" if i < 36 else (&"fire" if i < 138 else &"reload")
		if i == 72:
			view.fire()
		var aim := body.to_global(Vector3(0.,1.4,-45.))
		view.tick(1./60.,action,aim,0.,clampf((i-138.)/126.,0.,1.))
		_sample(view.rig)
		if i in [35,69,75,155,183,212,246,270]:
			await _picture(body,view.rig,"crew-%d"%i)
	print("CREW ",worst)
	body.free()
	_check(samples>500,"full body samples")
	failures += await CloseScene.finish(self,game)
	print("BODY PROFILE samples=",samples," failures=",failures)
	quit(int(failures>0))


func _sample(rig: RefCounted) -> void:
	samples += 1
	for suffix in ["L","R"]:
		var joint: Vector3 = rig.skeleton.get_bone_global_pose(rig._bones["Lower"+suffix]).origin
		var wrist: Transform3D = rig.skeleton.get_bone_global_pose(rig._bones["Hand"+suffix])
		var middle: Vector3 = rig.skeleton.get_bone_global_pose(rig._bones["Middle"+suffix]).origin
		var local: Vector3 = rig._carrier.inverse()*joint
		var distance: float = Vector2(local.x,local.z).length() * rig.Config.BODY_SCALE
		worst["elbow"+suffix] = minf(distance,worst.get("elbow"+suffix,1.))
		_check(distance > .196,"elbow inside vest "+suffix+" frame "+str(samples))
		var bend := rad_to_deg((wrist.origin-joint).angle_to(middle-wrist.origin))
		worst[suffix] = maxf(worst.get(suffix,0.),bend)
		_check(wrist.is_finite() and is_finite(bend) and bend < 65.,"wrist "+suffix+" frame "+str(samples)+" angle "+str(bend))


func _picture(body: Node3D, rig: RefCounted, label: String) -> void:
	var points := {}
	for key in ["Pelvis","Head","UpperL","LowerL","HandL","UpperR","LowerR","HandR"]:
		points[key] = body.to_local(rig.skeleton.to_global(rig.skeleton.get_bone_global_pose(rig._bones[key]).origin))
	print("POSE ",label," ",points)
	if output.is_empty():
		return
	await process_frame
	var current := root.get_camera_3d()
	observer.make_current()
	game.hud.hide()
	for side in [-1,1]:
		observer.fov = 36.
		observer.global_position = body.to_global(Vector3(side*1.72,1.42,-.57))
		observer.look_at(body.to_global(Vector3(0.,1.26,-.285)))
		observer.force_update_transform()
		RenderingServer.force_draw(false)
		RenderingServer.force_draw(false)
		var frame := root.get_texture().get_image()
		_check(frame.save_jpg(output.path_join(label+"-"+str(side)+".jpg"),.95)==OK,label)
	current.make_current()
