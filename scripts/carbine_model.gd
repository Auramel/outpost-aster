class_name AsterCarbineModel
extends RefCounted

const SCENE := preload("res://assets/art/models/aster-02/carbine.glb")
const SCALE := 1.54
const ORIGIN := Vector3(0, -0.03398, -0.22775)

static func attach(rifle: Node3D, magazine: Node3D, bolt: Node3D) -> void:
	var source := SCENE.instantiate()
	var basis := Basis(Vector3.UP, -PI * 0.5).scaled(Vector3.ONE * SCALE)
	_mount(source, "Body", rifle, &"carbine", basis, ORIGIN)
	_mount(source, "Magazine", magazine, &"MagazineMesh", basis, ORIGIN - magazine.position)
	_mount(source, "Bolt", bolt, &"BoltMesh", basis, ORIGIN - bolt.position)
	source.free()

static func _mount(source: Node, part: String, parent: Node3D, label: StringName,
		basis: Basis, offset: Vector3) -> void:
	var mesh := source.find_child(part, true, false) as MeshInstance3D
	mesh.owner = null
	mesh.get_parent().remove_child(mesh)
	mesh.name = label
	mesh.transform = Transform3D(basis, offset)
	mesh.layers = AsterModels.VIEWMODEL_LAYER
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if part == "Body":
		# Soften the moon reflection at the grazing angle of the first-person sight.
		var finish := mesh.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
		finish.roughness = 1.4
		mesh.set_surface_override_material(0, finish)
	parent.add_child(mesh)
