class_name AsterTurretMeshes
extends RefCounted

const DIRECTORY := "res://assets/art/models/turrets"
const FILES := ["thresher_naval", "stinger", "dragonfly", "bulba", "dreadnought"]
const FLEET := ["thresher", "stinger", "dragonfly", "bulba", "dreadnought"]
const THRESHER_SERVICE := ["thresher_cartridge", "thresher_dock", "thresher_drum_left",
	"thresher_drum_right", "thresher_feed", "thresher_feed_r1", "thresher_feed_r2",
	"thresher_feed_r3", "thresher_feed_r4", "thresher_feed_r5", "thresher_payload",
	"thresher_wreck", "turret_damage_light", "turret_damage_heavy"]
static var _families: Dictionary[int, Dictionary] = {}
static var _service_parts: Dictionary[int, Dictionary] = {}

static func _load_meshes(path: String, allowed: Array = []) -> Dictionary:
	var scene := (load(path) as PackedScene).instantiate()
	var meshes := {}
	for visual: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var part := String(visual.name).trim_suffix("Mesh")
		if allowed.is_empty() or part in allowed:
			meshes[StringName(part)] = visual.mesh
	scene.free()
	return meshes

static func get_mesh(kind: int, part: StringName) -> Mesh:
	if not _families.has(kind):
		_families[kind] = _load_meshes(DIRECTORY.path_join("fleet").path_join(FLEET[kind] + ".glb"))
	if _families[kind].has(part):
		return _families[kind][part]
	# Legacy logistics, damage overlays and wreck parts remain compatible.
	if not _service_parts.has(kind):
		var prefix: String = FLEET[kind]
		var allowed: Array = THRESHER_SERVICE if kind == AsterTurretTuning.Type.THRESHER \
			else [prefix + "_payload", prefix + "_wreck"]
		_service_parts[kind] = _load_meshes(DIRECTORY.path_join(FILES[kind] + ".glb"), allowed)
	return _service_parts[kind][part]

static func set_rank(instance: MeshInstance3D, kind: int, rank: int) -> void:
	var key := instance.name if rank == 0 else StringName("%s_r%d" % [instance.name, rank])
	var variant := get_mesh(kind, key)
	if instance.mesh != variant:
		instance.mesh = variant

static func attach(parent: Node3D, kind: int, part: StringName, offset := Vector3.ZERO,
		dimensions := Vector3.ONE, casts_shadow := true) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = part
	instance.mesh = get_mesh(kind, part)
	instance.position = offset
	instance.scale = dimensions
	if not casts_shadow:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance
