extends "res://tests/body_profile.gd"
# --fixed-fps 60 --script tests/rifle_wrist.gd -- --automated --no-garrison --settings-file ... [--capture-dir ...]
var _last := {}
var _peak := {}

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--settings-file" not in args or "--no-garrison" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	Controls.install(Controls.DEFAULTS)
	if "--capture-dir" in args and DisplayServer.get_name() != "headless":
		output = args[args.find("--capture-dir")+1]
		root.content_scale_size = Vector2i(960,540)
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
	observer = Camera3D.new()
	game.add_child(observer)
	var place := Vector3(0.,AsterTerrain.surface_height(0.,26.)+.04,26.)
	for mode in [Mode.FIRST,Mode.FOLLOW]:
		await _ready_at(Kind.RIFLE,mode,place)
		var label := "F1" if mode == Mode.FIRST else "F2"
		var rig := player.view.body
		_last.clear()
		for i in 224*4:
			match i%224:
				8: Input.action_press("aim")
				35: Input.action_press("fire")
				38: Input.action_release("fire")
				41: Input.action_release("aim")
				72: _physical(KEY_R,true)
				75: _physical(KEY_R,false)
			await _frames(1)
			_record(rig,label,i)
			if i%224 == 119:
				_check(player.reload_left > 0.,"reload active "+label)
			if i in [5,33,119,150]:
				_draw(player,label+"-"+str(i),true)
		_check(player.magazine>0 and player.reload_left<=0.,"reload "+label)
	game.hud.hide()
	player.global_position.x += 8.
	game.set_physics_process(false)
	var body := CharacterBody3D.new()
	game.add_child(body)
	body.global_position = place
	body.rotation.y=PI
	var view := Crew.new()
	view.setup(game,body,3)
	_check(view.weapon._key == &"rifle","crew carries A-02")
	observer.make_current()
	observer.fov = 4.
	observer.global_position = place+Vector3(1.,1.,0.)
	observer.look_at(place+Vector3.UP)
	_last.clear()
	for tick in 250*4:
		var i:=tick%250
		var action := &"watch" if i < 36 else (&"fire" if i < 96 or i>222 else &"reload")
		if i == 72:
			view.fire()
		var aim := body.to_global(Vector3(0.,1.4,-45.))
		view.tick(1./60.,action,aim,0.,clampf((i-96.)/126.,0.,1.))
		_record(view.rig,"crew",i)
		if tick in [35,69,143,174]:
			await process_frame
			_draw(body,"crew-"+str(i),false)
	body.free()
	for key in _peak:
		print("MAX ",key," bend, forearm, wrist, step, sleeve in degrees ",_peak[key])
	failures += await CloseScene.finish(self,game)
	print("RIFLE WRIST samples=",samples," failures=",failures)
	quit(int(failures>0))

func _draw(actor:Node3D,label:String,live:bool) -> void:
	if output.is_empty(): return
	var old := root.get_camera_3d()
	var transform := observer.global_transform
	var fov := observer.fov
	var mask := observer.cull_mask
	if live:
		game.hud.show()
		game.hud._update()
		game.hud._sync_optic(player)
		RenderingServer.force_draw(false)
		RenderingServer.force_draw(false)
		_check(root.get_texture().get_image().save_jpg(output.path_join(label+"-live.jpg"),.94)==OK,label)
		game.hud.hide()
		observer.cull_mask = old.cull_mask | AsterModels.VIEWMODEL_LAYER | player.view.body.SLEEVE_LAYER | player.view.body.LEGS_LAYER
	observer.make_current()
	observer.fov=32.
	for side: int in [-1,0,1]:
		observer.global_position = actor.to_global(Vector3(side*1.35,1.35,-.53 if side else -1.72))
		observer.look_at(actor.to_global(Vector3(0.,1.34,-.32)))
		observer.force_update_transform()
		RenderingServer.force_draw(false)
		RenderingServer.force_draw(false)
		_check(root.get_texture().get_image().save_jpg(output.path_join(label+"-"+str(side)+".jpg"),.94)==OK,label)
	observer.global_transform=transform
	observer.fov=fov
	observer.cull_mask=mask
	old.make_current()
	if live: game.hud.show()

func _record(rig:RefCounted,label:String,tick:int) -> void:
	samples+=1
	rig.skeleton.force_update_all_bone_transforms()
	for i in 2:
		var suffix := "L" if i==0 else "R"
		var joints := {}
		var deformations := {}
		for key in ["Lower","ForearmRoll","Hand","Middle"]:
			var bind:Transform3D=rig._rest[key+suffix]
			var pose:Transform3D=rig.skeleton.get_bone_global_pose(rig._bones[key+suffix])
			joints[key]=pose.origin
			deformations[key]=pose.basis.orthonormalized()*bind.basis.orthonormalized().transposed()
		var axis:Vector3=rig._rest["Lower"+suffix].origin.direction_to(rig._rest["Hand"+suffix].origin)
		var angle:float=rad_to_deg(joints.Lower.direction_to(joints.Hand).angle_to(joints.Hand.direction_to(joints.Middle)))
		var data := [angle]
		for pair in [["Lower","ForearmRoll"],["ForearmRoll","Hand"]]:
			var q:Quaternion=(deformations[pair[0]].transposed()*deformations[pair[1]]).get_rotation_quaternion()
			data.append(rad_to_deg(wrapf(2.*atan2(Vector3(q.x,q.y,q.z).dot(axis),q.w),-PI,PI)))
		var rot:Quaternion=deformations.ForearmRoll.get_rotation_quaternion()
		var step:float=rad_to_deg(_last.get(suffix,rot).angle_to(rot))
		_last[suffix]=rot
		var sleeve: float = rad_to_deg(.87*rig._roll[i]+rig._extra_roll[i])
		data.append_array([step,sleeve])
		var key := label+suffix
		if not _peak.has(key):
			_peak[key] = [0.,0.,0.,0.,0.]
		# Regression bounds for the actual imported rig at 60 Hz. The
		# last bound covers the unwrapped axial turn, including full laps.
		var limits := [60.,76.,38.,36.,154.]
		for j in data.size():
			_peak[key][j] = maxf(_peak[key][j],absf(data[j]))
			_check(absf(data[j]) <= limits[j], "%s %d axis %d = %.2f" % [key,tick,j,data[j]])
