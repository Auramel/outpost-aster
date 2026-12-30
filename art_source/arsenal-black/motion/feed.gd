extends SceneTree
var path := OS.get_environment("W")+"/pkm/"
var root_mesh := MeshInstance3D.new()
var material := StandardMaterial3D.new()
var lib := AnimationLibrary.new()

func tf(a: Array) -> Transform3D:
	var q: Array = a[0]
	var p: Array = a[1]
	return Transform3D(Basis(Quaternion(-q[0],-q[1],q[2],q[3]).normalized()),Vector3(p[0],p[1],-p[2]))

func build(data: Array) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	var v := PackedFloat32Array(data[0]).to_byte_array().to_vector3_array()
	var n := PackedFloat32Array(data[1]).to_byte_array().to_vector3_array()
	for i in v.size():
		v[i].z *= -1.
		n[i] = Vector3(n[i].x,n[i].y,-n[i].z).normalized()
	var idx := PackedInt32Array(data[3])
	var score := 0.
	for i in range(0,idx.size(),3):
		var x := idx[i]
		var y := idx[i+1]
		var z := idx[i+2]
		score += (v[y]-v[x]).cross(v[z]-v[x]).dot(n[x]+n[y]+n[z])
	if score>0.:
		idx.reverse()
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_TEX_UV] = PackedFloat32Array(data[2]).to_byte_array().to_vector2_array()
	a[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
	mesh.surface_set_material(0,material)
	return mesh

func _initialize():
	var img := Image.create_from_data(4096,4096,true,Image.FORMAT_DXT1,FileAccess.get_file_as_bytes(path+"texture.dds").slice(128))
	print(img)
	material.albedo_texture = ImageTexture.create_from_image(img)
	material.metallic = .21
	material.roughness = .49
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var meshes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path+"meshes.json"))
	var poses: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path+"poses.json"))
	root_mesh.name = "Magazine"
	root_mesh.mesh = build(meshes.ammobox)
	var belt := Node3D.new()
	belt.name = "Belt"
	root_mesh.add_child(belt)
	belt.owner = root_mesh
	for key in meshes:
		if key=="ammobox":continue
		var m := MeshInstance3D.new()
		m.name = key
		m.mesh = build(meshes[key])
		var parent := root_mesh as Node3D if key in ["lock","box_cover"] else belt
		parent.add_child(m)
		m.owner = root_mesh
		m.transform = tf(poses.idle[0][key])
	for tag in poses:
		var clip := Animation.new()
		clip.resource_name = tag
		clip.step = 1./30.
		var count: int = poses[tag].size() if tag!="idle" else 1
		clip.length = count/30.
		for key in ["mount","palm"]+meshes.keys().slice(1):
			var track := clip.add_track(Animation.TYPE_POSITION_3D)
			clip.add_track(Animation.TYPE_ROTATION_3D)
			var node := NodePath(key if key in ["mount","palm","lock","box_cover"] else "Belt/"+key)
			for j in [track,track+1]:
				clip.track_set_path(j,node)
				clip.track_set_interpolation_loop_wrap(j,false)
			for i in count:
				var k := i
				if str(node).begins_with("Belt"):
					if tag=="reload_empty": k = maxi(k,128)
					if tag=="reload" and i>79: k = maxi(k,98)
				var pose := tf(poses[tag][k][key])
				if tag=="reload_empty" and k in range(260,265) and key in ["bullet_1","bullet_2"]:
					var next := tf(poses[tag][k]["bullet_3"]).origin
					var end := tf(poses[tag][k]["bullet_1"]).origin
					pose.origin = next + next.direction_to(end)*(.02035 if key=="bullet_2" else .0407)
				if tag=="reload_empty" and k>310:
					pose = pose.interpolate_with(tf(poses.idle[0][key]),smoothstep(310.,318.,k))
				clip.position_track_insert_key(track,i/30.,pose.origin)
				clip.rotation_track_insert_key(track+1,i/30.,pose.basis.get_rotation_quaternion())
		lib.add_animation(tag,clip)
	root_mesh.set_meta("motions",lib)
	var scene := PackedScene.new()
	print(scene.pack(root_mesh))
	print(ResourceSaver.save(scene,"res://assets/motion/pkm_feed.scn",ResourceSaver.FLAG_COMPRESS))
	root_mesh.free()
	quit()
