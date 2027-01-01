extends "res://tests/bipod_motion.gd"
# --fixed-fps 60 --script tests/garrison_ship.gd -- --automated --no-garrison
# --settings-file <profile> --capture-dir <directory> [--ship-preview]

const Close := preload("res://tests/match_teardown.gd")
const Transport := preload("res://scripts/garrison_transport.gd")
const Models := preload("res://scripts/fleet_models.gd")
const Fleet := preload("res://scripts/fleet_config.gd")
const SHIP := "res://assets/art/models/canyon_fleet/05-Garrison.glb"
const SIZE := Vector2i(1920,1080)
const SITE := Vector2(-3.,118.)
var _lens: Camera3D
var _transport: Transport
var _site := Vector3.ZERO


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--automated" not in args or "--no-garrison" not in args or "--settings-file" not in args \
			or args.find("--settings-file")+1 >= args.size() or "--capture-dir" not in args \
			or args.find("--capture-dir")+1 >= args.size() or DisplayServer.get_name() == "headless":
		printerr("Ship photographs require the graphical renderer and isolated settings.")
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	output = args[args.find("--capture-dir")+1]
	if output.is_empty() or DirAccess.make_dir_recursive_absolute(output) != OK:
		printerr("Cannot create ship capture directory")
		quit(2)
		return
	seed(727)
	root.content_scale_size = SIZE
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	RenderingServer.render_loop_enabled = false
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	player = game.player
	game.set_physics_process(false)
	player.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(86.,true)
	await _frames(8)
	game.hud.hide()
	_lens = Camera3D.new()
	game.add_child(_lens)
	_lens.far = AsterCargoDrops.ORBIT_DRAW_DISTANCE
	_lens.cull_mask &= ~AsterModels.VIEWMODEL_LAYER
	_lens.make_current()
	_transport = Transport.new()
	game.add_child(_transport)
	_transport.setup(game)
	_site = _ground(SITE)
	await _photos()
	failures += await Close.finish(self,game)
	print("ASTER GARRISON SHIP checks=%d failures=%d" % [checks,failures])
	quit(int(failures > 0))


func _ground(point: Vector2) -> Vector3:
	return Vector3(point.x,AsterTerrain.surface_height(point.x,point.y),point.y)


func _place(landed: float, opened: float, height := 0.) -> void:
	_transport.preview(landed,opened)
	_transport.global_transform = Transform3D(Basis.IDENTITY,_site+Vector3.UP*height)
	_transport.force_update_transform()


func _photos() -> void:
	_place(1.,0.)
	var original := false
	for child: Node in _transport.find_children("*","Node3D",true,false):
		if child.scene_file_path == SHIP:
			original = true
			break
	_check(original and _transport.is_visible_in_tree(),"new passenger airframe")
	var points := _sample(_transport)
	_check(not points.is_empty(),"visible passenger geometry")
	if points.is_empty():
		return
	# Both silhouettes share a focal plane. The courier faces +Z in the
	# asset, then Models.build turns it to -Z before this quarter turn.
	var courier := Models.build(game,Models.Kind.ORBITAL)
	courier.rotation.y += PI*.5
	courier.global_position = _ground(SITE+Vector2(4.95,5.63)) + Vector3.UP*.833*Fleet.HULL_SCALE[Models.Kind.ORBITAL]
	_check(courier.global_basis.z.normalized().dot(Vector3.LEFT) > .999,"parallel noses")
	_check(is_equal_approx(courier.scale.x,Fleet.HULL_SCALE[Models.Kind.ORBITAL]),"stock courier scale")
	var pair := points.duplicate()
	pair.append_array(_sample(courier))
	_check(pair.size() > points.size(),"stock geometry alongside")
	await _photo("pair",_site+Vector3(-11.4,6.52,14.2),_site+Vector3(1.76,1.52,2.01),pair)
	courier.free()
	await _photo("aircraft",_site+Vector3(-8.34,4.32,8.86),_site+Vector3.UP*1.72,points)
	await _photo("rear",_site+Vector3(7.84,7.44,8.92),_site+Vector3.UP*1.68,points)
	var left := _transport.find_child("DoorL",true,false) as Node3D
	var right := _transport.find_child("DoorR",true,false) as Node3D
	var ramp := _transport.find_child("Ramp",true,false) as Node3D
	_check(left != null and right != null and ramp != null,"bay joints")
	var gap := left.position.distance_to(right.position) if left and right else 0.
	var stowed := ramp.transform if ramp else Transform3D.IDENTITY
	_place(1.,1.)
	if left and right and ramp:
		_check(left.position.distance_to(right.position) > gap+1.5,"clear side opening")
		_check(not ramp.transform.is_equal_approx(stowed),"ramp lowered")
	await _photo("bay",_site+Vector3(-.58,1.48,6.12),_site+Vector3(.04,1.05,1.27),PackedVector3Array(),37.5)
	_place(0.,0.,12.)
	if left and right and ramp:
		_check(is_equal_approx(left.position.distance_to(right.position),gap),"sealed in flight")
		_check(ramp.transform.is_equal_approx(stowed),"flight ramp stowed")
	var air := _transport.global_position
	await _photo("flight",air+Vector3(-10.6,6.11,9.52),air+Vector3.UP*1.6,_sample(_transport))
	await _photo("front",air+Vector3(-11.92,2.29,3.8),air+Vector3.UP*1.6,_sample(_transport))
	await _photo("approach",air+Vector3(-6.34,-5.78,7.54),air+Vector3.UP*1.29,_sample(_transport))


# A rotated bounding box would include the large empty corners between
# the wings and cockpit. Sample only the visible close meshes instead.
func _sample(branch: Node3D) -> PackedVector3Array:
	var points := PackedVector3Array()
	for part: MeshInstance3D in branch.find_children("*","MeshInstance3D",true,false):
		if not part.is_visible_in_tree() or part.name.begins_with("Distant") or not part.mesh:
			continue
		var frame := part.global_transform
		for surface in part.mesh.get_surface_count():
			var vertices: PackedVector3Array = part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			var stride := maxi(1,ceili(float(vertices.size())/700.))
			for index in range(0,vertices.size(),stride):
				points.append(frame*vertices[index])
	return points


func _photo(label: String, eye: Vector3, focus: Vector3, points: PackedVector3Array, angle := 32.) -> void:
	_lens.make_current()
	_lens.global_position = eye
	_lens.look_at(focus)
	if not points.is_empty():
		# Recenter in perspective, preserving the relative scale in the pair.
		var aspect := float(SIZE.x)/SIZE.y
		for pass_index in 3:
			var view := _lens.global_transform.affine_inverse()
			var low := Vector2.INF
			var high := -Vector2.INF
			for point in points:
				var p := view*point
				var projected := Vector2(p.x,p.y)/maxf(.01,-p.z)
				low = low.min(projected)
				high = high.max(projected)
			if pass_index < 2:
				var center := (low+high)*.5
				_lens.look_at(_lens.to_global(Vector3(center.x,center.y,-1.)))
			else:
				var extent := high.max(-low)
				angle = rad_to_deg(2.*atan(maxf(extent.x/aspect,extent.y)/.873))
		_check(angle > 8. and angle < 75.,label+" perspective")
	_lens.fov = angle
	_lens.force_update_transform()
	await process_frame
	RenderingServer.force_draw(false)
	_capture(label,false)
