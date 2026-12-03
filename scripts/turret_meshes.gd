class_name AsterTurretMeshes
extends RefCounted

const DIRECTORY := "res://assets/art/models/turrets"
const DETAIL_DIRECTORY := "res://assets/art/materials/fleet"
const THRESHER_V2 := "res://assets/art/models/turrets/thresher_v2.glb"
const STINGER_ZHALO := "res://assets/art/models/turrets/stinger_zhalo.glb"
const DRAGONFLY_STREKOZA := "res://assets/art/models/turrets/dragonfly_strekoza.glb"
const BULBA_T4 := "res://assets/art/models/turrets/bulba_t4.glb"
const FILES := ["thresher_naval", "stinger", "dragonfly", "bulba", "dreadnought"]
const FLEET := ["thresher", "stinger", "dragonfly", "bulba", "dreadnought"]
const THRESHER_SERVICE := ["thresher_dock", "thresher_wreck", "turret_damage_light", "turret_damage_heavy"]
static var _families: Dictionary[int, Dictionary] = {}
static var _service_parts: Dictionary[int, Dictionary] = {}
static var _dragonfly_muzzles: Dictionary[StringName, Vector3] = {}
static var _bulba_markers: Dictionary[StringName, Vector3] = {}

static func _load_meshes(path: String, allowed: Array = []) -> Dictionary:
	var scene := (load(path) as PackedScene).instantiate()
	var meshes := {}
	for visual: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var part := String(visual.name).trim_suffix("Mesh")
		if allowed.is_empty() or part in allowed:
			meshes[StringName(part)] = visual.mesh
	if path == DRAGONFLY_STREKOZA:
		for marker: Node3D in scene.find_children("muzzle_*", "Node3D", true, false):
			_dragonfly_muzzles[marker.name] = marker.position
	elif path == BULBA_T4:
		for marker: Node3D in scene.find_children("muzzle_*", "Node3D", true, false):
			_bulba_markers[marker.name] = marker.position
		_bulba_markers[&"pitch_pivot"] = (scene.get_node(^"pitch_pivot") as Node3D).position
	scene.free()
	return meshes

static func _load_fleet(kind: int) -> Dictionary:
	var family: String = FLEET[kind]
	var meshes := _load_meshes(DIRECTORY.path_join("fleet").path_join(family + ".glb"))
	var mask_path := DETAIL_DIRECTORY.path_join(family + "_detail_mask.png")
	var albedo_path := DETAIL_DIRECTORY.path_join("detail_albedo.png")
	var normal_path := DETAIL_DIRECTORY.path_join("detail_normal.png")
	if not (ResourceLoader.exists(mask_path) and ResourceLoader.exists(albedo_path)
			and ResourceLoader.exists(normal_path)):
		return meshes
	var mask := load(mask_path) as Texture2D
	var albedo := load(albedo_path) as Texture2D
	var normal := load(normal_path) as Texture2D
	var finishes: Dictionary[StandardMaterial3D, StandardMaterial3D] = {}
	for mesh: ArrayMesh in meshes.values():
		for surface in range(mesh.get_surface_count()):
			var original := mesh.surface_get_material(surface) as StandardMaterial3D
			if original == null:
				continue
			if not finishes.has(original):
				var finish := original.duplicate() as StandardMaterial3D
				finish.detail_enabled = true
				finish.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
				finish.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
				finish.detail_mask = mask
				finish.detail_albedo = albedo
				finish.detail_normal = normal
				finish.uv2_triplanar = true
				finish.uv2_world_triplanar = false
				finish.uv2_scale = Vector3.ONE * .73
				finish.uv2_triplanar_sharpness = 5.0
				finish.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				finishes[original] = finish
			mesh.surface_set_material(surface, finishes[original])
	return meshes

static func _family_meshes(kind: int) -> Dictionary:
	if not _families.has(kind):
		match kind:
			AsterTurretTuning.Type.THRESHER:
				_families[kind] = _load_meshes(THRESHER_V2)
			AsterTurretTuning.Type.STINGER:
				_families[kind] = _load_meshes(STINGER_ZHALO)
			AsterTurretTuning.Type.DRAGONFLY:
				_families[kind] = _load_meshes(DRAGONFLY_STREKOZA)
			AsterTurretTuning.Type.BULBA:
				_families[kind] = _load_meshes(BULBA_T4)
			_:
				_families[kind] = _load_fleet(kind)
	return _families[kind]

static func thresher_parts() -> Array:
	return _family_meshes(AsterTurretTuning.Type.THRESHER).keys()

static func stinger_parts() -> Array:
	return _family_meshes(AsterTurretTuning.Type.STINGER).keys()

static func dragonfly_parts() -> Array:
	return _family_meshes(AsterTurretTuning.Type.DRAGONFLY).keys()

static func dragonfly_muzzle(name: StringName) -> Vector3:
	return _dragonfly_muzzles[name]

static func bulba_parts() -> Array:
	return _family_meshes(AsterTurretTuning.Type.BULBA).keys()

static func bulba_marker(name: StringName) -> Vector3:
	return _bulba_markers[name]

static func get_mesh(kind: int, part: StringName) -> Mesh:
	var family := _family_meshes(kind)
	if family.has(part):
		return family[part]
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
