# Injected in Release captures only. A fixed physics tick and measured eye
# must agree across both exports before any pair is put in the gallery.
func _take81(key: String) -> void:
	await RenderingServer.frame_post_draw
	var eye := get_viewport().get_camera_3d()
	var path := OS.get_environment("ASTER_MARCH_DIR").path_join(key+".png")
	var g: Node = game.garrison
	print("CAMERA81 ", JSON.stringify([key,step,str(eye.global_transform),eye.fov,
			game.daylight.render_sample.last,pending,game.kills,g.active,g.transport.phase,g.arrivals]))
	if get_window().get_texture().get_image().save_png(path) != OK:
		_fail("gallery write")


func _preview() -> void:
	for action in InputMap.get_actions():
		if not action.begins_with("ui_"):
			InputMap.action_erase_events(action)
	var camera := Camera3D.new()
	add_child(camera)
	var g: Node = game.garrison
	if not g or g.active != 19:
		_fail("staff")
		return
	print("STAFF81 ",g.active)
	if "--album-kinds" in args:
		game.hud.hide()
		for i in 4:
			await get_tree().physics_frame
		camera.make_current()
		camera.fov = 52.
		for slot in AsterBug.Kind.size():
			var k: int = ground.kinds[slot]
			var dist: float = [4.9,5.7,6.6,4.2,3.5,7.4,4.,3.7,12.6,6.5,8.9,9.3][k]
			var height: float = 0. if k in ground.air.FLYING else ground.stats[k].aim_y
			height += [.54,.5,0.,0.,.26,.15,0.,.02,.16,.03,.87,.15][k]
			for i in 3:
				await get_tree().physics_frame
				var target: Vector3 = pool.positions()[slot] + Vector3.UP*height
				camera.position = target + Vector3(-.57,.31,-.82)*dist
				camera.look_at(target)
			await _take81("species%02d" % k)
	else:
		var blast := Vector3(1., AsterTerrain.surface_height(1.,56.)+.12,56.)
		for i in 420:
			await get_tree().physics_frame
			if i == 30:
				game.hud.hide()
				camera.position = Vector3(5, 28, -50)
				camera.look_at(Vector3(0,0,95))
				camera.make_current()
			if i == 62:
				camera.position = Vector3(-9., 7., 35.)
				camera.look_at(Vector3(0.,8.,80.))
			if i >= 90 and i < 180:
				camera.position = Vector3(-2,20,45).lerp(Vector3(2,2.8,63), (i-90.)/89.)
				camera.look_at(Vector3(0,1.1,83.))
			if i == 185:
				camera.position = blast + Vector3(-7.,3.,-10.)
				camera.look_at(blast + Vector3.UP*1.1)
			if i == 196:
				game.effects.rocket_impact(blast,Vector3.UP,5.)
			if i == 220:
				camera.position = Vector3(4.,14.,2.)
				camera.look_at(Vector3(0.,3.,53.))
			if i == 294:
				game.hud.show()
				game.player.eye.make_current()
			if i in [20,45,75,92,104,116,128,140,152,164,176,179,199,210,234,258,312,419]:
				await _take81("%03d" % i)
	_shutdown.call_deferred()
