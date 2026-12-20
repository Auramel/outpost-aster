class_name AsterCarbineModel
extends RefCounted

const Heat = preload("res://assets/fx01/kit/heat.gd")
const MASKS := "res://assets/fx01/masks/"
const SCENE := preload("res://assets/art/models/aster-02/carbine.glb")
const LAYERS := preload("res://assets/art/models/aster-02/tuning.glb")
const GLASS := preload("res://assets/art/models/aster-02/window.gdshader")
const SCALE := 1.54
const ORIGIN := Vector3(0, -0.03398, -0.22775)
const Path = AsterRifleTuning.Path
# Indexed by AsterRifleTuning.Path, including the reserve clips on the stock.
const PREFIXES := ["Rate", "Damage", "Accuracy", "Recoil", "Penetration", "Magazine", "Reserve", "Range"]
const WINDOW_RANK := 3
# Scale the complete optic around its forward rail seat, in glTF coordinates.
# Keep the exposed forward end behind the rangefinder's rear lens.
const OPTIC_ANCHOR := Vector3(.110, .088, 0)
const OPTIC_SCALE := 1.35
const WINDOW_SIZE := Vector2(.034, .024)
const WINDOW_CENTER := Vector3(.173, .1195, 0)

class Layer:
	var mesh: MeshInstance3D
	var first: int
	var last: int

var _branches: Array[Array] = []
var _skins: Array[Heat] = []
var muzzle_offset := Node3D.new()
var _open_trim: MeshInstance3D
var _glass: MeshInstance3D

func _mount_heat(parent: MeshInstance3D, label: String) -> void:
	var skin := Heat.new()
	skin.mount(parent, load(MASKS + label + ".res"))
	_skins.append(skin)
	# Keep the flash at the fixed factory lip.
	var points: PackedVector3Array = parent.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var front := skin.piece.get_aabb().position.x
	for point in points:
		front = minf(front, point.x)
	muzzle_offset.position.z = minf(0.0, ORIGIN.z + SCALE * front - AsterPlayer.MUZZLE.z)

func update_heat(temperature: float, permitted: bool) -> void:
	for skin in _skins:
		skin.update(temperature, permitted and skin.piece.get_parent_node_3d().visible)

func attach(rifle: Node3D, magazine: Node3D, bolt: Node3D, tuning: AsterRifleTuning) -> void:
	Heat.prepare()
	rifle.add_child(muzzle_offset)
	var source := SCENE.instantiate()
	var body := _mount(source.find_child("Body", true, false), rifle, &"carbine")
	preload("res://scripts/factory_marks.gd").rifle(body)
	_mount_heat(body, "Body")
	_open_trim = _mount(source.find_child("OpenTrim", true, false), rifle, &"OpenTrim")
	_mount(source.find_child("Magazine", true, false), magazine, &"MagazineMesh", magazine.position)
	_mount(source.find_child("Bolt", true, false), bolt, &"BoltMesh", bolt.position)
	source.free()
	# Match the original grazing reflection on both sections of the body.
	var finish := body.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
	finish.roughness = 1.4
	body.set_surface_override_material(0, finish)
	_open_trim.set_surface_override_material(0, finish)

	for prefix in PREFIXES:
		_branches.append([])
	var art := LAYERS.instantiate()
	for mesh: MeshInstance3D in art.find_children("*", "MeshInstance3D", true, false):
		# e.g. Accuracy_R3_Until3 is the plaque superseded by the R4 frame.
		var fields := mesh.name.split("_")
		var path := PREFIXES.find(fields[0])
		assert(path >= 0)
		if tuning.visual_rank(path) == 0:
			continue
		var layer := Layer.new()
		layer.first = fields[1].trim_prefix("R").to_int()
		layer.last = fields[2].trim_prefix("Until").to_int() if fields.size() > 2 else AsterTuning.MAX_LEVEL
		var moving := path == Path.MAGAZINE
		layer.mesh = _mount(mesh, magazine if moving else rifle, mesh.name, magazine.position if moving else Vector3.ZERO)
		_branches[path].append(layer)
	art.free()

	_glass = _make_glass()
	_glass.layers = AsterModels.VIEWMODEL_LAYER
	rifle.add_child(_glass)
	sync(tuning)

# The rack and portrait generator use the unscaled glTF chassis. Reuse the
# exact factory layer selection, seat and glass of the first-person model.
static func dress_display(model: Node3D) -> void:
	var trim := model.find_child("OpenTrim", true, false) as MeshInstance3D
	trim.visible = false
	var art := LAYERS.instantiate()
	for mesh: MeshInstance3D in art.find_children("*", "MeshInstance3D", true, false):
		var fields := mesh.name.split("_")
		var path := PREFIXES.find(fields[0])
		var rank := AsterRifleTuning.model_rank(path)
		if rank < fields[1].trim_prefix("R").to_int() or (fields.size() > 2 and rank > fields[2].trim_prefix("Until").to_int()):
			continue
		mesh.owner = null
		mesh.reparent(model, false)
		mesh.transform = trim.transform * (_optic_frame() if path == Path.ACCURACY else Transform3D.IDENTITY)
	art.free()
	var window := _make_glass()
	var pane := window.mesh as QuadMesh
	pane.size = WINDOW_SIZE * OPTIC_SCALE
	window.transform = trim.transform * Transform3D(Basis(Vector3.UP, PI * .5), _optic_frame() * WINDOW_CENTER)
	model.add_child(window)

static func _optic_frame() -> Transform3D:
	return Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * OPTIC_SCALE), OPTIC_ANCHOR * (1.0 - OPTIC_SCALE))

static func _make_glass() -> MeshInstance3D:
	var pane := QuadMesh.new()
	var coating := ShaderMaterial.new()
	coating.shader = GLASS
	pane.material = coating
	var window := MeshInstance3D.new()
	window.mesh = pane
	window.name = "WindowGlass"
	window.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return window

func sync(tuning: AsterRifleTuning) -> void:
	for path in PREFIXES.size():
		_show_rank(path, roundi(tuning.visual_rank(path)))

func _show_rank(path: int, installed: int) -> void:
	for layer: Layer in _branches[path]:
		layer.mesh.visible = layer.first <= installed and installed <= layer.last
	if path == Path.ACCURACY:
		_open_trim.visible = installed < WINDOW_RANK
		_glass.visible = installed >= WINDOW_RANK
		# The R1 foot and R2 cheeks remain installed under the larger window.
		# Transform them together with the hood, using the unscaled seat on
		# every sync so upgrades and respawns never compound the magnification.
		var frame := _open_trim.transform
		if _glass.visible:
			frame *= _optic_frame()
		for layer: Layer in _branches[path]:
			layer.mesh.transform = frame
		if _glass.visible:
			# Dimensions and centre in the unscaled glTF frame, X along the model.
			var pane := _glass.mesh as QuadMesh
			pane.size = WINDOW_SIZE * SCALE * OPTIC_SCALE
			_glass.position = frame * WINDOW_CENTER

func optic_lift(sight_height: float) -> float:
	return sight_height - _glass.position.y

func window_clear(eye: Camera3D, rank: int) -> bool:
	var local := _glass.global_transform.affine_inverse() * eye.get_camera_transform()
	var axis := local.basis.z
	if axis.z <= 0.0:
		return false
	var centre := local.origin - axis * (local.origin.z / axis.z)
	var compact := rank == WINDOW_RANK
	var margin := (.006 if compact else .009) * OPTIC_SCALE
	var half := (_glass.mesh as QuadMesh).size * .5
	return absf(centre.x) + margin < half.x and absf(centre.y) + margin < half.y

# Project the raised front trim into the HUD during recoil. Only occlude ink
# below that edge, so a clear centre never blinks when the lower arc is covered.
func lower_edge(eye: Camera3D) -> float:
	var top := Vector3(0, .10801, -.37)
	var point := eye.get_camera_transform().affine_inverse() * _glass.get_parent_node_3d().to_global(ORIGIN + top * SCALE)
	return point.y / (point.z * 2.0 * tan(deg_to_rad(eye.fov * .5)))

static func _mount(mesh: MeshInstance3D, parent: Node3D, label: StringName, seat := Vector3.ZERO) -> MeshInstance3D:
	mesh.owner = null
	mesh.get_parent().remove_child(mesh)
	mesh.name = label
	var basis := Basis(Vector3.UP, -PI * 0.5).scaled(Vector3.ONE * SCALE)
	mesh.transform = Transform3D(basis, ORIGIN - seat)
	mesh.layers = AsterModels.VIEWMODEL_LAYER
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh)
	return mesh
