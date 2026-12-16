func _occluder() -> void:
	var start := Time.get_ticks_usec()
	var vertices := PackedVector3Array()
	var faces := PackedInt32Array()
	for obj: MeshInstance3D in game.get_node("RedCanyonFortress").find_children("*","MeshInstance3D",true,false):
		if not obj.visible or obj.name.begins_with("R5Depot_") or obj.material_override != null:
			continue
		var world := obj.global_transform
		for i in obj.mesh.get_surface_count():
			var mat := obj.get_active_material(i) as StandardMaterial3D
			if mat == null or mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				continue
			var arrays := obj.mesh.surface_get_arrays(i)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for j in range(0,indices.size(),3):
				var a := world * points[indices[j]]
				var b := world * points[indices[j+1]]
				var c := world * points[indices[j+2]]
				if (b-a).cross(c-a).length_squared() < 1.0:
					continue
				var m := (a+b+c)/3
				for p: Vector3 in [a,b,c]:
					faces.append(vertices.size())
					vertices.append(p.lerp(m,.01))
	var oc := OccluderInstance3D.new()
	var shape := ArrayOccluder3D.new()
	shape.set_arrays(vertices,faces)
	oc.occluder = shape
	game.add_child(oc)
	print("OCCLUDER ",faces.size()/3," faces ",Time.get_ticks_usec()-start," us")

func _tech(labels: String) -> void:
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var mats := {}
	var bodies := {}
	var old := {}
	var tinted := {}
	var cam: Camera3D = game.player.eye
	for kind in AsterFaunaModels._cache:
		var meshes: Dictionary = AsterFaunaModels._cache[kind]
		for part in meshes:
			var mesh: ArrayMesh = meshes[part]
			var mat := mesh.surface_get_material(0) as StandardMaterial3D
			if not mats.has(mat):
				print("MATERIAL ",kind," ",part," cull=",mat.cull_mode," transparency=",mat.transparency," orm=",mat.roughness_texture == mat.ao_texture," metal=",mat.metallic," tex=",mat.metallic_texture != null)
				mats[mat]=mat.metallic_texture
			if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				continue
			old[mesh]=mat
			if not tinted.has(mat):
				var copy := mat.duplicate() as StandardMaterial3D
				copy.cull_mode = BaseMaterial3D.CULL_BACK
				tinted[mat]=copy
			if part in [&"Body",&"Tail",&"Sting",&"Scoop",&"Quills",&"Rock"]:
				bodies[mesh]=mat
	var view := cam.get_frustum()
	var dynamic := []
	var local := []
	var cones := []
	for lamp: Light3D in game.daylight._fixtures:
		if lamp is SpotLight3D and not lamp.shadow_enabled and not lamp.has_meta(&"red_canyon_shaft"):
			if lamp.get_parent() is AsterCanyonPracticals:
				if AsterCanyonPracticals._intersects(view,lamp.global_position,lamp.global_basis.z,lamp.spot_range,deg_to_rad(lamp.spot_angle)):
					cones.append(lamp)
					print("HIT ",lamp.name," ",cam.global_position.distance_to(lamp.global_position)," ",lamp.spot_range," ",lamp.spot_angle)
			elif not AsterCanyonPracticals._intersects(view,lamp.global_position,lamp.global_basis.z.normalized(),lamp.spot_range,deg_to_rad(lamp.spot_angle)):
				dynamic.append(lamp)
		if lamp is OmniLight3D:
			for plane in view:
				if plane.distance_to(lamp.global_position) > lamp.omni_range+.05:
					local.append(lamp)
					break
	print("LAMPS ",cones.size()," intersecting moving=",dynamic.size()," omni=",local.size())
	if "occ" in labels:
		_occluder()
	for label in labels.split(","):
		var cull := old if label=="full" else bodies
		var hidden := []
		match label:
			"hybrid","full":
				for mesh: ArrayMesh in cull:
					mesh.surface_set_material(0,tinted[cull[mesh]])
			"metal":
				for mat: StandardMaterial3D in mats:
					if mat.metallic==0.0:
						mat.metallic_texture=null
			"dyn": hidden=dynamic
			"omni": hidden=local
			"fixed": hidden=cones
			"occ": root.use_occlusion_culling=true
			"zero","all","static","approx","bug": _mask(cones,label)
			"base":
				if "zero" in labels:
					_mask(cones,"off")
			_: printerr("FAIL unknown option ",label)
		for lamp: Light3D in hidden:
			RenderingServer.instance_set_visible(lamp.get_instance(),false)
		for i in 25:
			await RenderingServer.frame_post_draw
		var frames := 0
		var counts := Vector3.ZERO
		var start := Time.get_ticks_usec()
		while Time.get_ticks_usec()-start<4000000:
			await RenderingServer.frame_post_draw
			frames+=1
			counts+=_render_counts()
		print("TECH ",JSON.stringify([label,frames,(Time.get_ticks_usec()-start)/(1000.0*frames),counts.x/frames,counts.y/frames,counts.z/frames]))
		await _capture("tech-"+label)
		if label in ["full","hybrid"]:
			for mesh: ArrayMesh in cull:
				mesh.surface_set_material(0,cull[mesh])
		if label=="metal":
			for mat: StandardMaterial3D in mats:
				mat.metallic_texture=mats[mat]
		for lamp: Light3D in hidden:
			RenderingServer.instance_set_visible(lamp.get_instance(),true)
		if label=="occ":
			root.use_occlusion_culling=false

func _band(z: float) -> int:
	return clampi(floori((z + 4.0) / 2.0),0,17)

func _depth(a: float,b: float) -> int:
	return (1 << (_band(b)+2)) - (1 << (_band(a)+1))

func _mask(lights: Array, mode: String) -> void:
	for lamp: SpotLight3D in lights:
		var dir := -lamp.global_basis.z
		var distance := lamp.spot_range
		var angle := deg_to_rad(lamp.spot_angle)
		var lower := lamp.global_position.z - distance * maxf(0,cos(maxf(0,acos(clampf(-dir.z,-1,1))-angle)))
		var upper := lamp.global_position.z + distance * maxf(0,cos(maxf(0,acos(clampf(dir.z,-1,1))-angle)))
		var mask := _depth(lower-.1,upper+.1) | 1 | (1 << 19)
		if mode=="off":
			mask=0xfffff
		if mode=="zero":
			mask=0
		lamp.light_cull_mask=mask
	for piece: MeshInstance3D in game.find_children("*","MeshInstance3D",true,false):
		if piece.layers==AsterModels.VIEWMODEL_LAYER or not piece.mesh:
			continue
		var bug := false
		var static_part := false
		var node: Node = piece
		var center := Vector3.ZERO
		while node!=game and node!=null:
			if node is AsterBug:
				bug=true
				center=node.global_position
				break
			if node.name=="RedCanyon" or node.name=="RedCanyonFortress":
				static_part=true
				break
			node=node.get_parent()
		var box: AABB=piece.global_transform * piece.get_aabb()
		var layer := _depth(box.position.z-.2,box.end.z+.2)
		if mode=="all" or (mode=="static" and static_part):
			piece.layers=layer
		elif mode=="approx" and (static_part or bug):
			piece.layers=layer if static_part else _depth(center.z-3,center.z+3)
		elif mode=="bug" and bug:
			piece.layers=layer
		else:
			piece.layers=1
