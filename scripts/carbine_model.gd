class_name AsterCarbineModel
extends RefCounted

const Heat = preload("res://assets/fx01/kit/heat.gd")
const SCENE := preload("res://assets/art/models/aster-02/carbine.glb")
const GLASS := preload("res://assets/art/models/aster-02/window.gdshader")
const SCALE := 1.54
const ORIGIN := Vector3(0, -.089424, -.074924)
const FRAME := Transform3D(Basis(Vector3(0, 0, SCALE), Vector3(0, SCALE, 0), Vector3(-SCALE, 0, 0)), ORIGIN)
const WINDOW_RANK := 3
const WINDOW_SIZE := Vector2(.041, .043)

var _skins: Array[Heat] = []
var muzzle_offset := Node3D.new()
var _optic: MeshInstance3D
var _glass: MeshInstance3D
var _eject: Vector3
var _trigger: MeshInstance3D
var _rest: Basis
var pad: Node3D

func pull(value: float) -> void:
	if _trigger:
		_trigger.basis = _rest * Basis(Vector3.BACK, .24 * value)

func update_heat(temperature: float, permitted: bool) -> void:
	for skin in _skins:
		skin.update(temperature, permitted)

func attach(rifle: Node3D, magazine: Node3D, bolt: Node3D, _tuning: AsterRifleTuning) -> void:
	Heat.prepare()
	var source := SCENE.instantiate() as Node3D
	preload("res://scripts/weapon_modules.gd").sync(source, &"rifle")
	muzzle_offset.position = FRAME * (source.get_node("Muzzle") as Node3D).position - AsterPlayer.MUZZLE
	rifle.add_child(muzzle_offset)
	_eject = FRAME * (source.get_node("Eject") as Node3D).position
	var body := _mount(source.get_node("Body"), rifle, &"carbine")
	# Keep the atlas location available to the codex inspector. Lettering
	# already belongs to Body, whose source transform is the identity.
	var mark := source.get_node("Mark") as Node3D
	mark.owner = null
	mark.reparent(body, false)
	_trigger = _mount(source.get_node("Trigger"), rifle, &"Trigger")
	_rest = _trigger.basis
	pad = _trigger.get_node("TriggerPad")
	for point in ["Grip_L", "Grip_R", "Butt", "BoltGrip", "MagSeat"]:
		var anchor := source.get_node(point) as Node3D
		anchor.owner = null
		anchor.reparent(rifle, false)
		anchor.transform = FRAME * anchor.transform
	var skin := Heat.new()
	skin.mount(body, preload("res://assets/fx01/masks/Body.tres"))
	_skins.append(skin)
	_mount(source.get_node("Magazine"), magazine, &"MagazineMesh", magazine.position)
	_mount(source.get_node("Bolt"), bolt, &"BoltMesh", bolt.position)
	_optic = _mount(source.get_node("Optic"), rifle, &"Optic")
	_glass = _make_glass(source, SCALE)
	_glass.position = FRAME * _glass.position
	_glass.layers = AsterModels.VIEWMODEL_LAYER
	rifle.add_child(_glass)
	source.free()

func ejection_port() -> Vector3:
	return muzzle_offset.get_parent_node_3d().to_global(_eject)

static func dress_display(model: Node3D) -> void:
	preload("res://scripts/weapon_modules.gd").sync(model, &"rifle")
	var window := _make_glass(model, 1.)
	window.rotation.y = PI * .5
	model.add_child(window)

static func _make_glass(model: Node3D, magnification: float) -> MeshInstance3D:
	var pane := QuadMesh.new()
	pane.size = WINDOW_SIZE * magnification
	var coating := ShaderMaterial.new()
	coating.shader = GLASS
	pane.material = coating
	var window := MeshInstance3D.new()
	window.mesh = pane
	window.name = "WindowGlass"
	window.position = (model.get_node("Glass") as Node3D).position
	window.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return window

func sync(_tuning: AsterRifleTuning) -> void:
	# The factory optic stays installed when ammunition changes.
	_glass.visible = _optic.visible

func optic_lift(sight_height: float) -> float:
	return sight_height - _glass.position.y

func window_clear(eye: Camera3D, _rank: int) -> bool:
	var local := _glass.global_transform.affine_inverse() * eye.get_camera_transform()
	var axis := local.basis.z
	if axis.z <= 0.0:
		return false
	var centre := local.origin - axis * (local.origin.z / axis.z)
	var half := WINDOW_SIZE * (.5 * SCALE)
	return absf(centre.x) + .008 < half.x and absf(centre.y) + .008 < half.y

func lower_edge(eye: Camera3D) -> float:
	# The rear seal sits 3 mm below the optical axis.
	var edge := Vector3(0, -.017, .029) * SCALE
	var point := eye.get_camera_transform().affine_inverse() * _glass.to_global(edge)
	return point.y / (point.z * 2.0 * tan(deg_to_rad(eye.fov * .5)))

static func _mount(mesh: MeshInstance3D, parent: Node3D, label: StringName, seat := Vector3.ZERO) -> MeshInstance3D:
	mesh.owner = null
	mesh.get_parent().remove_child(mesh)
	mesh.name = label
	mesh.transform = FRAME * mesh.transform
	mesh.position -= seat
	mesh.layers = AsterModels.VIEWMODEL_LAYER
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh)
	return mesh
