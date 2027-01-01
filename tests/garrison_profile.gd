extends "res://tests/barkhan_gallery.gd"
## Orthographic inspection in the same booth as KZ-05. No perspective
## shortening. Use --capture-dir with an absolute path and --automated.

const Pose := preload("res://scripts/garrison_view_pose.gd")
const STEP := 1./60.


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--capture-dir" not in args or DisplayServer.get_name() == "headless":
		quit(2)
		return
	folder = args[args.find("--capture-dir")+1]
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		quit(2)
		return
	RenderingServer.render_loop_enabled = false
	booth.size = Vector2(SIZE)
	root.add_child(booth)
	await process_frame
	booth._camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	booth._camera.keep_aspect = Camera3D.KEEP_HEIGHT
	for slot in [0,8,9,10]:
		var body := CharacterBody3D.new()
		booth._pivot.add_child(body)
		var rig := Pose.new()
		rig.bind(body,slot)
		figure = rig.model
		for i in 60:
			_pose(body,rig,i,0.)
		await _turn(String(rig.role))
		booth._pivot.rotation.y = 0.
		# Keep the observer fixed relative to the moving subject, while
		# foot anchors are stored in the booth's world coordinates.
		if slot in [0,10]:
			var frame := 0
			for i in 168:
				var speed := 1.24 if i < 96 else 5.292
				body.position.z -= speed*STEP
				_pose(body,rig,i,speed)
				if i%3 != 0:
					continue
				booth._pivot.rotation.y = PI*.5
				booth._camera.position.x = body.position.z
				booth._camera.position.y = .85
				booth._camera.size = 2.
				for draw in 2:
					booth._view.render_target_update_mode = SubViewport.UPDATE_ONCE
					await process_frame
					RenderingServer.force_draw(false)
				var shot := booth._view.get_texture().get_image()
				shot.convert(Image.FORMAT_RGBA8)
				shot.resize(540,720,Image.INTERPOLATE_LANCZOS)
				var card := Image.create_empty(540,720,false,Image.FORMAT_RGBA8)
				card.fill(Color("#20242c"))
				card.blend_rect(shot,Rect2i(0,0,540,720),Vector2i.ZERO)
				_expect(card.save_jpg(folder.path_join("%s-%02d.jpg"%[rig.role,frame]),.95)==OK,"save")
				frame += 1
				booth._camera.position.x = 0.
				booth._pivot.rotation.y = 0.
		body.free()
	booth.free()
	await process_frame
	print("CREW PROFILES ",count," failures=",failed)
	quit(int(failed>0 or count!=12))


func _pose(body: CharacterBody3D, rig: Pose, tick: int, speed: float) -> void:
	rig.travel(speed*STEP,speed,STEP)
	rig.solve(body,&"walk" if speed else &"watch",Vector3.INF,tick*STEP,STEP,false,false)
	for i in 2:
		rig.hand(i,Vector3.INF,Vector3.FORWARD,Vector3.DOWN,Vector4(.24,.35,.40,.45),true)
