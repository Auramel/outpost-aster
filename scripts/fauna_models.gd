class_name AsterFaunaModels
extends RefCounted

# Slots follow AsterBug.Kind.
const FAMILIES := ["ground", "flyer", "tank", "catapult", "kamikaze",
	"transporter", "ram", "shooter", "super_tank", "reaper",
	"starbreaker", "thunderwing", "stormcaller"]
const DIRECTORY := "res://assets/art/models/fauna"
const JAWS := [
	Vector3(.141, .427, -.793), Vector3(.114, .433, -.668),
	Vector3(.315, .585, -1.43), Vector3(.151, .393, -.831),
	Vector3(.104, .407, -.573), Vector3(.222, .464, -1.027),
	Vector3(.209, .331, -1.04), Vector3(.146, .396, -.776), Vector3(.315, .585, -1.43),
]
const SHELLS := [&"Body", &"Sting", &"Tail", &"Quills", &"Scoop"]
const ORGAN_SOURCE := &"legacy_organ_bounds"

static var _cache: Dictionary[int, Dictionary] = {}
static var _inside: Dictionary[int, StandardMaterial3D] = {}
static var _membrane_finish: StandardMaterial3D

# Schedule each family once, ahead of the first possible encounter.
# Only the loader reads assets off-thread. The main thread builds the parts.
static var _requested: Dictionary[int, String] = {}

static func request(kind: int) -> void:
	if _cache.has(kind) or _requested.has(kind):
		return
	# DummyMesh allocation can race scene construction in a headless match.
	if DisplayServer.get_name() == "headless":
		parts(kind)
		return
	var path := DIRECTORY.path_join(FAMILIES[kind] + ".glb")
	if ResourceLoader.load_threaded_request(path,"PackedScene") == OK:
		_requested[kind] = path

static func finish_requests() -> void:
	# A match may finish before the first spawn. Balance every threaded request.
	for path: String in _requested.values():
		ResourceLoader.load_threaded_get(path)
	_requested.clear()

static func _load_parts(kind: int) -> Dictionary:
	var source: PackedScene
	if _requested.has(kind):
		source = ResourceLoader.load_threaded_get(_requested[kind]) as PackedScene
		_requested.erase(kind)
	if source == null:
		source = load(DIRECTORY.path_join(FAMILIES[kind] + ".glb")) as PackedScene
	var assembly := source.instantiate()
	var meshes := {}
	var shell: StandardMaterial3D
	for member: MeshInstance3D in assembly.find_children("*", "MeshInstance3D", true, false):
		var name := String(member.name).trim_suffix("Mesh")
		meshes[StringName(name)] = member.mesh
		var finish := member.mesh.surface_get_material(0) as StandardMaterial3D
		if name.begins_with("Wing"):
			# All three winged families bake the same venation texture set.
			if _membrane_finish == null:
				_membrane_finish = finish
				# Keep veins visible against sunlit sand. The preview material uses
				# emission for transmitted light, while Godot has backlighting.
				_membrane_finish.emission_enabled = false
				_membrane_finish.albedo_color = Color("#805633")
				_membrane_finish.backlight_enabled = true
				_membrane_finish.backlight = Color("#422d1a")
				_membrane_finish.metallic_specular = .21
			member.mesh.surface_set_material(0, _membrane_finish)
		else:
			finish.metallic_specular = .35
			# Only closed, non-mirrored shells. Limbs, membranes and jaws
			# retain the imported two-sided finish, including negative scales.
			if StringName(name) in SHELLS:
				if shell == null:
					_inside[kind] = finish
					shell = finish.duplicate() as StandardMaterial3D
					shell.cull_mode = BaseMaterial3D.CULL_BACK
				member.mesh.surface_set_material(0,shell)
	assembly.free()
	return meshes

static func inside_finish(kind: int) -> StandardMaterial3D:
	return _inside[kind]

static func parts(kind: int) -> Dictionary:
	if not _cache.has(kind):
		_cache[kind] = _load_parts(kind)
	return _cache[kind]

static func attach(kind: int, parent: Node3D, module: StringName, node_name: StringName,
		position := Vector3.ZERO, size := Vector3.ONE, casts_shadow := true,
		legacy := &"") -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = node_name
	part.mesh = parts(kind)[module]
	part.position = position
	part.scale = size
	if not casts_shadow:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif module in SHELLS:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	if legacy != &"":
		part.set_meta(ORGAN_SOURCE, legacy)
	parent.add_child(part)
	return part
