extends SceneTree

# Upper bound for an unobstructed group of ordinary walkers. Only this
# diagnostic can display the static, coarsest-LOD pose or the sector batches.
const SIZE := Vector2i(3440,1440)
const SECTOR := 8
const COUNT := 40
const DEPTH := 160.0

class Stage extends Node3D:
	var balance := AsterBalance.new()

var world := Stage.new()
var moon := AsterDaylight.new()
var camera := Camera3D.new()
var bugs: Array[AsterBug] = []
var parts: Array[Array] = []
var batches: Array[MultiMeshInstance3D] = []
var baked: Array[MeshInstance3D] = []
var duration := .75
var output := ""
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(723)
	Engine.max_fps = 0
	var args := OS.get_cmdline_user_args()
	var size := Vector2i(1920,1080) if "--hd" in args else SIZE
	if "--capture-dir" in args:
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
	if "--seconds" in args:
		duration = maxf(.1,float(args[args.find("--seconds")+1]))
	await AsterDisplay.apply(root,AsterDisplay.Mode.WINDOWED if size != SIZE else AsterDisplay.Mode.FULLSCREEN,size)
	root.content_scale_size = size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	# Match run_probe.py even when launching the script directly.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	AsterSettings.graphics_quality = AsterGraphics.Quality.HIGH
	AsterSettings.graphics_overrides.clear()
	var profile := AsterSettings.profile()
	AsterGraphics.apply_profile(root,profile)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
	world.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(world)
	world.add_child(moon)
	moon.setup_weather(world.balance)
	moon.apply_graphics(profile)
	moon.set_view_distance(AsterSettings.DEFAULT_VIEW_DISTANCE)
	moon.set_clock(75.0)
	root.add_child(camera)
	camera.far = AsterCargoDrops.ORBIT_DRAW_DISTANCE
	camera.make_current()
	_view(DEPTH,1)
	for index in COUNT:
		var bug := AsterBug.new()
		world.add_child(bug)
		bug.position = Vector3((floori(float(index)/SECTOR)-2)*6.8 + (index%2-.5)*3.2,
			0,DEPTH + floori((index%SECTOR)*.5)*3.4)
		bug.setup(world,AsterBug.Kind.GROUND,Vector2.ZERO)
		bug._phase = 2.0
		bug._stride_phase = .43
		bug._stride_weight = 1.0
		bug.velocity = Vector3.FORWARD * world.balance.ground_speed
		bug._update_pose(1./60)
		bugs.append(bug)
		parts.append(bug._look.find_children("*","MeshInstance3D",true,false))
	await create_timer(.8).timeout
	if moon.render_sample == null or moon.render_sample.last.get("viewport") != size \
			or moon.render_sample.last.get("internal") != size or moon.render_sample.last.get("aa") != AsterGraphics.AA.SMAA \
			or moon.render_sample.last.get("upscale") != AsterGraphics.Upscale.NATIVE or DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED:
		printerr("FAIL unexpected rendering configuration, expected ",size," High, buffers ",
			moon.render_sample.last if moon.render_sample else {}, " vsync ",DisplayServer.window_get_vsync_mode())
		quit(1)
		return
	print("ASTER SWARM CONFIG ",moon.render_sample.last," driver ",RenderingServer.get_current_rendering_driver_name(),
		" method ",RenderingServer.get_current_rendering_method()," FOV ",camera.fov," camera ",camera.global_transform)
	var unique := {}
	for part: MeshInstance3D in parts.front():
		unique[part.mesh.get_rid()] = true
	# R2 adds a mirrored pair of lancets sharing the Fork mesh.
	if unique.size() != 8 or parts.front().size() != 13:
		printerr("FAIL ground model changed, meshes ",unique.size()," parts ",parts.front().size())
		quit(1)
		return
	# Compare the actual shared resources to the same surfaces with an
	# independent RID per mesh. Keep just the first sector for this check.
	for count: int in [0,1,8,40]:
		_show_rigs(count)
		await _measure("shared",count)
	_show_rigs(SECTOR)
	for index in SECTOR:
		for part: MeshInstance3D in parts[index]:
			part.mesh = part.mesh.duplicate()
	await _measure("split",SECTOR)
	for index in SECTOR:
		for slot in parts[index].size():
			parts[index][slot].mesh = parts.back()[slot].mesh
	await _measure("shared",SECTOR)
	var start := Time.get_ticks_usec()
	_build_batches()
	var sector_us := Time.get_ticks_usec() - start
	start = Time.get_ticks_usec()
	_build_pose()
	print("ASTER SWARM BUILD ",JSON.stringify({"sector_us":sector_us,"pose_us":Time.get_ticks_usec()-start,
		"meshes":unique.size(),"parts":parts.front().size(),
		"batches":batches.size(),"surfaces":baked[0].mesh.get_surface_count()}))
	var initial := _organ_hash()
	for mode: String in ["shared","sector","pose","pose","sector","shared"]:
		_select(mode)
		await _measure(mode,COUNT)
	_check(_organ_hash() == initial,"static switches changed organ transforms")
	# Zoom/partial-sector probes expose lost culling and unsuitable geometry.
	# Captures are outside timed windows. This camera has no screen overlays.
	for mode: String in ["shared","sector","pose"]:
		_select(mode)
		_view(DEPTH,1)
		await _capture(mode+"-far")
		_view(DEPTH,16)
		await _measure(mode+"-16",COUNT)
		await _capture(mode+"-16")
		camera.rotate_y(.13)
		await _measure(mode+"-edge",COUNT)
	_view(DEPTH,1)
	for mode: String in ["shared","sector","sector","shared"]:
		_select(mode)
		await _measure(mode+"-moving",COUNT,true)
	_select("shared")
	await _transitions()
	world.free()
	camera.free()
	quit(1 if failed else 0)

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL ",message)
		failed = true

func _view(distance: float, zoom: int) -> void:
	camera.fov = rad_to_deg(2.0*atan(tan(deg_to_rad(world.balance.hip_fov*.5))/zoom))
	camera.position = Vector3(0,distance*.15,DEPTH-distance)
	camera.look_at(Vector3(0,.67,DEPTH))

func _organ_hash() -> int:
	var transforms := []
	for bug in bugs:
		for organ in bug._organs:
			for piece in organ.visuals:
				transforms.append(piece.global_transform)
	return hash(transforms)

func _show_rigs(count: int) -> void:
	for index in bugs.size():
		bugs[index]._look.visible = index < count

func _select(mode: String) -> void:
	_show_rigs(COUNT if mode == "shared" else 0)
	for batch in batches:
		batch.visible = mode == "sector"
	for instance in baked:
		instance.visible = mode == "pose"

func _build_batches() -> void:
	# Separate mirrored axes. Each sector spans two columns and four rows.
	for base in range(0,COUNT,SECTOR):
		for part: MeshInstance3D in parts[base]:
			var group := MultiMeshInstance3D.new()
			group.cast_shadow = part.cast_shadow
			group.lod_bias = part.lod_bias
			var buffer := MultiMesh.new()
			buffer.transform_format = MultiMesh.TRANSFORM_3D
			buffer.mesh = part.mesh
			buffer.instance_count = SECTOR
			group.multimesh = buffer
			world.add_child(group)
			batches.append(group)
	_upload()

func _upload() -> void:
	var batch := 0
	for base in range(0,COUNT,SECTOR):
		for slot in parts[base].size():
			var buffer := batches[batch].multimesh
			for i in SECTOR:
				var part: MeshInstance3D = parts[base+i][slot]
				buffer.set_instance_transform(i,part.global_transform)
			batch += 1

func _build_pose() -> void:
	# A lower bound for the vertex/instance cost, not a replacement for
	# animation. Use one fixed pose with both material variants. Only the
	# original body casts a shadow. Preserve its geometry in a separate pass.
	var combined := ArrayMesh.new()
	var by_finish := {}
	var first := bugs[0]
	var shell := first._shell
	for part: MeshInstance3D in parts.front():
		var finish := part.get_active_material(0)
		if not by_finish.has(finish):
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			tool.set_material(finish)
			by_finish[finish] = tool
		var to_actor := first.global_transform.affine_inverse() * part.global_transform
		_append_lod(by_finish[finish],part.mesh,to_actor)
	for tool: SurfaceTool in by_finish.values():
		tool.index()
		tool.commit(combined)
	for bug in bugs:
		var instance := MeshInstance3D.new()
		instance.mesh = combined
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bug.add_child(instance)
		var shadow := MeshInstance3D.new()
		shadow.mesh = shell.mesh
		shadow.material_override = AsterFaunaModels.inside_finish(AsterBug.Kind.GROUND)
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		shadow.lod_bias = shell.lod_bias
		shadow.transform = first.global_transform.affine_inverse() * shell.global_transform
		instance.add_child(shadow)
		baked.append(instance)

func _append_lod(tool: SurfaceTool, mesh: Mesh, xform: Transform3D) -> void:
	var surfaces: Array = mesh.get("_surfaces")
	var lods: Array = surfaces[0].get("lods",[])
	var data := mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = data[Mesh.ARRAY_TANGENT]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	if not lods.is_empty():
		var packed: PackedByteArray = lods.back()
		var width := 2 if positions.size() <= 65536 else 4
		indices.resize(packed.size()/width)
		for i in indices.size():
			indices[i] = packed.decode_u16(i*2) if width == 2 else packed.decode_u32(i*4)
	var mirror := xform.basis.determinant() < 0
	for i in indices.size():
		var j := indices[i + (1 - 2*(i%3)) if mirror and i%3 < 2 else i]
		var tangent := Vector3(tangents[4*j],tangents[4*j+1],tangents[4*j+2])
		tool.set_normal(xform.basis * normals[j])
		tool.set_tangent(Plane(xform.basis * tangent, tangents[4*j+3] * (-1 if mirror else 1)))
		tool.set_uv(uv[j])
		tool.add_vertex(xform * positions[j])

func _capture(label: String) -> void:
	if output.is_empty():
		return
	for i in 5:
		await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.save_png(output.path_join(label+".png")) == OK,"saving "+label)

func _measure(label: String,count: int,moving := false) -> void:
	if moving:
		for index in COUNT:
			var bug := bugs[index]
			bug._phase = float((723+index*17)%37)
			bug._stride_phase = fmod(bug._phase*.27,1.0)
			bug._chassis_lift = .028
	for i in 8:
		await RenderingServer.frame_post_draw
	var view := root.get_viewport_rid()
	var frames := PackedFloat64Array()
	var cpu := PackedFloat64Array()
	var upload_us := 0
	var pose_us := 0
	var first := Time.get_ticks_usec()
	var prev := first
	while prev-first < duration * 1e6:
		if moving:
			var start := Time.get_ticks_usec()
			for bug in bugs:
				bug._stride_phase = fmod(bug._stride_phase + world.balance.ground_speed / 60.0 / 1.36,1.0)
				bug._stride_weight = 1.0
				bug._update_pose(1./60)
			pose_us += Time.get_ticks_usec()-start
			if batches[0].visible:
				start = Time.get_ticks_usec()
				_upload()
				upload_us += Time.get_ticks_usec()-start
		await RenderingServer.frame_post_draw
		var tick := Time.get_ticks_usec()
		frames.append((tick-prev)*.001)
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(view))
		prev = tick
	frames.sort()
	cpu.sort()
	var n := frames.size()
	print("ASTER SWARM ",JSON.stringify({"mode":label,"bounds_px":str(_screen_bounds()) if label.begins_with("shared") and count else "","actors":count,"zoom_fov":camera.fov,"frames":n,
		"avg_ms":(prev-first)*.001/n,"median_ms":frames[n>>1],"p95_ms":frames[ceili(.95*n)-1],
		"cpu_ms":cpu[n>>1],"pose_us":float(pose_us)/n,"upload_us":float(upload_us)/n,
		"calls":root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"objects":root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_OBJECTS_IN_FRAME),
		"primitives":root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
		"shadow_calls":root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"shadow_primitives":root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)}))

func _transitions() -> void:
	var bug := bugs[0]
	var rest := _organ_hash()
	var first := bug._organs[1]
	var close_view := false
	for weather: String in ["light","dark","storm"]:
		if weather == "dark":
			bug._damage_organ(first,first.hp)
		moon.storm_strength = 1.0 if weather == "storm" else 0.0
		moon.set_clock(370.0 if weather == "dark" else 75.0,true)
		for distance: float in [160,96,79,16,6.5,5,6.5,8,16,79,96,160]:
			_view(distance,1)
			camera.position.x = bug.position.x
			bug._process(0.0)
			close_view = camera.position.distance_squared_to(bug.position) < (49.0 if close_view else 36.0)
			var finish := bug._shell.get_active_material(0) as StandardMaterial3D
			_check((finish.cull_mode == BaseMaterial3D.CULL_DISABLED) == close_view,"shell culling")
			if distance == DEPTH:
				camera.rotate_y(PI)
				await RenderingServer.frame_post_draw
				camera.rotate_y(PI)
				camera.fov = rad_to_deg(2.0*atan(tan(deg_to_rad(world.balance.hip_fov*.5))/16.0))
			for i in 3:
				await RenderingServer.frame_post_draw
			_check(_organ_hash() == rest,"camera moved a hitbox")
			_check(first.visuals[0].is_visible_in_tree() == (weather == "light"),"limb visibility")
			_check((first.hp > 0.0) == (weather == "light"),"organ integrity")
			_check(bug._shell.is_visible_in_tree() and camera.is_position_in_frustum(bug.hit_point()),"missing body")
			print("ASTER SWARM VIEW ",JSON.stringify({"meters":distance,"fov":camera.fov,"weather":weather,
				"intact":first.hp>0,"bounds_px":str(_screen_bounds()),
				"calls":root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
				"shadows":root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)}))

func _screen_bounds() -> Vector2:
	var pixels := Rect2(camera.unproject_position(bugs[0].hit_point()),Vector2.ZERO)
	for part: MeshInstance3D in parts.front():
		if part.is_visible_in_tree():
			var box := part.get_aabb()
			for i in 8:
				pixels = pixels.expand(camera.unproject_position(part.global_transform*box.get_endpoint(i)))
	return pixels.size
