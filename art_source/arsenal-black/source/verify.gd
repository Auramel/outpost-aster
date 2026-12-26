extends SceneTree
# Run in a disposable Godot project containing models/*.glb and checks/*.json after --import.
var problems := 0

func check(ok: bool, message: String) -> void:
    if not ok:
        push_error(message)
        problems += 1

func _init() -> void:
    print("Godot ", Engine.get_version_info().string, " | GLB scene check")
    for item in ["rifle", "lmg", "launcher", "shotgun", "sniper"]:
        var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://checks/%s.json" % item))
        var asset: PackedScene = load("res://models/%s.glb" % item)
        check(asset != null, item + " load")
        if not asset:
            continue
        var root3d := asset.instantiate() as Node3D
        var tri := 0
        var surfaces := 0
        var checked := 0
        for field in ["pivots", "sockets"]:
            for key in manifest[field]:
                var node := root3d.find_child(key,true,false) as Node3D
                check(node != null, item + "/" + key)
                if not node:
                    continue
                var arr: Array = manifest[field][key]
                var pos := Vector3(arr[0],arr[1],arr[2])
                check(node.position.distance_to(pos) < 0.00002, item+" origin "+key)
                check(node.transform.basis.is_equal_approx(Basis.IDENTITY),item+" rotation or scale "+key)
                checked += 1
                if field == "sockets":
                    continue
                var mi := node as MeshInstance3D
                check(mi and mi.mesh != null, item+" mesh "+key)
                if not mi or not mi.mesh:
                    continue
                var box := mi.get_aabb()
                check(box.size.length() > 0.001 and box.size.length() < 2.0, item+" AABB "+key)
                for idx in mi.mesh.get_surface_count():
                    var arrays := mi.mesh.surface_get_arrays(idx)
                    check(arrays[Mesh.ARRAY_VERTEX] != null and arrays[Mesh.ARRAY_TEX_UV] != null, item+" UV "+key)
                    check(arrays[Mesh.ARRAY_NORMAL] != null and arrays[Mesh.ARRAY_TANGENT] != null,item+" normals "+key)
                    check(arrays[Mesh.ARRAY_COLOR] != null, item+" patina "+key)
                    var mat := mi.mesh.surface_get_material(idx) as StandardMaterial3D
                    check(mat != null and mat.albedo_texture != null and mat.normal_texture != null and mat.roughness_texture != null and mat.metallic_texture != null, item+" PBR "+key)
                    if arrays[Mesh.ARRAY_INDEX] != null:
                        tri += int(arrays[Mesh.ARRAY_INDEX].size()/3.0)
                    else:
                        tri += int(arrays[Mesh.ARRAY_VERTEX].size()/3.0)
                    surfaces += 1
        check(root3d.find_children("*","MeshInstance3D",true,false).size()==manifest.pivots.size(),item+" extra mesh")
        check(root3d.find_child("Muzzle",true,false).position.x < 0.0, item+" forward")
        var expected := {"rifle":Vector3(-.5994,.0756,0),"lmg":Vector3(-.6885,.03204,0),"shotgun":Vector3(-.4815,.0531,0),"sniper":Vector3(-.9576,.0405,0),"launcher":Vector3(-.486,.0819,0)}
        var tip := root3d.find_child("Muzzle",true,false) as Node3D
        check(tip.position.distance_to(expected[item])<.00001,item+" muzzle")
        for key in ["Body","Magazine","Bolt"]:
            if key != "Body" and item=="launcher": continue
            var piece := root3d.find_child(key,true,false) as MeshInstance3D
            check(piece != null and piece.transform.is_equal_approx(Transform3D.IDENTITY),item+" "+key)
        if item == "rifle":
            for key in ["LegL","LegR","Foregrip","Silencer"]:
                check(not root3d.find_child(key,true,false), item+" unexpected "+key)
            check(root3d.find_child("Optic",true,false) != null, "rifle optic")
        if item == "sniper":
            for key in ["LegL","LegR","Scope","BoltGrip","Glass"]:
                check(root3d.find_child(key,true,false) != null, item+" "+key)
        if item == "lmg":
            var case_box: Node3D = root3d.find_child("Magazine", true, false)
            var belt: Node3D = root3d.find_child("Belt",true,false)
            check(belt.get_parent()==case_box, item+" belt parent")
            for key in ["Body","Bolt","Magazine","LegL","LegR"]:
                var part: Node3D = root3d.find_child(key,true,false)
                check(part.transform.is_equal_approx(Transform3D.IDENTITY),item+" identity "+key)
            var before := case_box.transform * belt.position
            case_box.position.y -= .16
            check((case_box.transform * belt.position).is_equal_approx(before + Vector3.DOWN * .16), "reload link")
            case_box.transform=Transform3D.IDENTITY
            var hold := root3d.find_child("Foregrip",true,false) as MeshInstance3D
            hold.visible = false
            check(not hold.visible and case_box.visible and belt.visible, "auxiliary grip")
            var muzzle: Node3D = root3d.find_child("Muzzle",true,false)
            check(muzzle.position.distance_to(Vector3(-.6885,.03204,0)) < .00001,"M-75 view origin")
        if item == "launcher":
            check(root3d.find_child("Tube",true,false) != null and not root3d.find_child("Round",true,false),item+" tube")
            check(not root3d.find_child("Magazine",true,false) and not root3d.find_child("Cassette",true,false),"launcher geometry")
        if item == "shotgun":
            check(not root3d.find_child("Pump",true,false) and root3d.find_child("Magazine",true,false) != null,"shotgun geometry")
        print("%s | nodes %s | surfaces %s | imported triangles %s" % [item,checked,surfaces,tri])
        root3d.free()
    print("Failed checks: ", problems)
    quit(1 if problems else 0)

