extends SceneTree

# The occluder is a subset of the actual opaque structure, never its physics hull.
const DIRECTORY := "res://assets/art/models/red_canyon/"
const TARGET := DIRECTORY + "fortress_occlusion.res"
const STATIC := ["CentralCourt","TerraceDecks","FlightDeck","CommandLiftShell","TowersEast","TowersWest",
	"WestGallery","EastApron_CliffAnnex","Junction_EastPlenum","Junction_StoneSpur","Clinic • Original cut shell",
	"RearWall","BridgeStructure","StairServicePlinths","WestGalleryReturn","R5WestPass"]
var vertices := PackedVector3Array()
var indices := PackedInt32Array()
var levels := 0
var inspected := 0

func _initialize() -> void:
	_bake.call_deferred()

func _bake() -> void:
	var used := {}
	for file in ["fortress_static.glb","fortress_r5.glb"]:
		var scene := load(DIRECTORY+file) as PackedScene
		var world := scene.instantiate()
		root.add_child(world)
		for obj: MeshInstance3D in world.find_children("*","MeshInstance3D",true,false):
			if String(obj.name) not in STATIC or not obj.is_visible_in_tree() or obj.material_override:
				continue
			var start := indices.size()
			var data: Array = obj.mesh.get("_surfaces")
			for i in obj.mesh.get_surface_count():
				var mat := obj.get_active_material(i) as StandardMaterial3D
				if mat == null or mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or mat.cull_mode != BaseMaterial3D.CULL_DISABLED:
					continue
				_surface(obj.global_transform,obj.mesh.surface_get_arrays(i),data[i].get("lods",[]))
			used[obj.name] = (indices.size()-start)/3
		world.free()
	print("OCCLUSION ",indices.size()/3," faces from ",inspected," triangles, ",levels," additional LODs ",used)
	if indices.is_empty() or levels == 0:
		printerr("FAIL missing occluder geometry or LOD data")
		quit(1)
		return
	if "--bake" in OS.get_cmdline_user_args():
		var shape := ArrayOccluder3D.new()
		shape.set_arrays(vertices,indices)
		quit(ResourceSaver.save(shape,TARGET,ResourceSaver.FLAG_COMPRESS))
		return
	var reference := load(TARGET) as ArrayOccluder3D
	if reference == null or reference.vertices != vertices or reference.indices != indices:
		printerr("FAIL regenerate fortress occlusion")
		quit(1)
		return
	print("ASTER OCCLUSION OK")
	quit()

func _face(a: int, b: int, c: int) -> Vector3i:
	if a < b and a < c:
		return Vector3i(a,b,c)
	return Vector3i(b,c,a) if b<c else Vector3i(c,a,b)

func _surface(world: Transform3D, arrays: Array, lods: Array) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	inspected += faces.size()/3
	var candidates := {}
	for j in range(0,faces.size(),3):
		var face := _face(faces[j],faces[j+1],faces[j+2])
		var a := world * points[face.x]
		var b := world * points[face.y]
		var c := world * points[face.z]
		var area := (b-a).cross(c-a).length()
		if area < 1.0:
			continue
		var height := area / maxf(a.distance_to(b),maxf(b.distance_to(c),c.distance_to(a)))
		if height < .12:
			continue
		var inset := maxf(.01,.015/height)
		var center := (a+b+c)/3.0
		candidates[face] = [a.lerp(center,inset),b.lerp(center,inset),c.lerp(center,inset)]
	# Only retain triangles present at every imported LOD. The serialized
	# surface stores alternating edge lengths and packed index buffers.
	var width := 2 if points.size() <= 65536 else 4
	for i in range(1,lods.size(),2):
		levels += 1
		var packed: PackedByteArray = lods[i]
		var found := {}
		for j in range(0,packed.size(),3*width):
			var face := _face(packed.decode_u16(j),packed.decode_u16(j+2),packed.decode_u16(j+4)) if width==2 else _face(packed.decode_u32(j),packed.decode_u32(j+4),packed.decode_u32(j+8))
			if candidates.has(face):
				found[face] = true
		for face in candidates.keys():
			if not found.has(face):
				candidates.erase(face)
	for triangle: Array in candidates.values():
		for p: Vector3 in triangle:
			indices.append(vertices.size())
			vertices.append(p)
