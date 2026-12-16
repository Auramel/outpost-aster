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
# Linear albedo averaged by surface area in the R4 fortress. The metallic
# and roughness factors come from the corresponding Oxide materials.
const SHELL := {"albedo": Color(.20333, .13411, .08472), "metallic": .61, "roughness": .50}
const ARMOR := {"albedo": Color(.1257, .0834, .0608), "metallic": .62, "roughness": .50}
const SOCKET_IRON := {"albedo": Color(.0597, .0452, .0373), "metallic": .63, "roughness": .49}
const STEEL := {"albedo": Color(.2454, .1922, .1350), "metallic": .69, "roughness": .43}
const FORTRESS_PAINT := {
	"Окрашенная броня": SHELL,
	"Графитовые панели": ARMOR,
	"Матовый тёмный сплав": SOCKET_IRON,
	"Тёмный сплав": SOCKET_IRON,
	"Сатинированный серый сплав": STEEL,
	"Сатинированный сплав": STEEL,
}
# T-1 and T-2 use the same weathering maps. Compensate their mean values
# so the wear remains visible at the same finish as the untextured kits.
const WEATHERING_ALBEDO := 0.7472
const WEATHERING_ROUGHNESS := 0.7791
const WEATHERING_METALLIC := 0.9504
const THRESHER_SERVICE := ["thresher_dock", "thresher_wreck", "turret_damage_light", "turret_damage_heavy"]
static var _families: Dictionary[int, Dictionary] = {}
static var _service_parts: Dictionary[int, Dictionary] = {}
static var _dragonfly_muzzles: Dictionary[StringName, Vector3] = {}
static var _bulba_markers: Dictionary[StringName, Vector3] = {}
static var _fortress_finishes: Dictionary[StandardMaterial3D, StandardMaterial3D] = {}

# Read the frame assets as the terrain builds. Only completed mounts need
# wreck and service parts, so other kits wait until the first order.
static var _pending_meshes: Dictionary[String, bool] = {}

const FRAME_PATHS := [THRESHER_V2, STINGER_ZHALO, DRAGONFLY_STREKOZA, BULBA_T4]

static func request_frames() -> void:
	for kind in FRAME_PATHS.size():
		if not _families.has(kind):
			_request(FRAME_PATHS[kind])

static func request_service(kind: int) -> void:
	if kind == AsterTurretTuning.Type.DREADNOUGHT or _service_parts.has(kind):
		return
	_request(DIRECTORY.path_join(FILES[kind] + ".glb"))

static func _request(path: String) -> void:
	if not _pending_meshes.has(path) and ResourceLoader.load_threaded_request(path, "PackedScene") == OK:
		_pending_meshes[path] = true

static func finish_requests() -> void:
	# A cancelled order may never reach get_mesh().
	for path: String in _pending_meshes:
		ResourceLoader.load_threaded_get(path)
	_pending_meshes.clear()

static func _load_meshes(path: String, allowed: Array = []) -> Dictionary:
	var source: PackedScene
	if _pending_meshes.erase(path):
		source = ResourceLoader.load_threaded_get(path) as PackedScene
	if source == null:
		source = load(path) as PackedScene
	var scene := source.instantiate()
	var meshes := {}
	for visual: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var part := String(visual.name).trim_suffix("Mesh")
		if allowed.is_empty() or part in allowed:
			if path in [THRESHER_V2, STINGER_ZHALO, DRAGONFLY_STREKOZA, BULBA_T4]:
				apply_fortress_finish(visual.mesh as ArrayMesh)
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

static func apply_fortress_finish(mesh: ArrayMesh) -> void:
	if mesh.has_meta(&"aster_fortress_finish"):
		return
	for surface in range(mesh.get_surface_count()):
		var original := mesh.surface_get_material(surface) as StandardMaterial3D
		if original == null:
			continue
		var paint := original.resource_name.get_slice(" · ", 1)
		if not FORTRESS_PAINT.has(paint):
			continue
		if not _fortress_finishes.has(original):
			var finish := original.duplicate() as StandardMaterial3D
			var profile: Dictionary = FORTRESS_PAINT[paint]
			var coat: Color = profile.albedo
			if original.albedo_texture != null:
				coat = Color(coat.r / WEATHERING_ALBEDO, coat.g / WEATHERING_ALBEDO, coat.b / WEATHERING_ALBEDO)
			finish.albedo_color = coat.linear_to_srgb()
			finish.metallic = profile.metallic / (WEATHERING_METALLIC if original.metallic_texture else 1.0)
			finish.roughness = profile.roughness / (WEATHERING_ROUGHNESS if original.roughness_texture else 1.0)
			_fortress_finishes[original] = finish
		mesh.surface_set_material(surface, _fortress_finishes[original])
	mesh.set_meta(&"aster_fortress_finish", true)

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
		_families[kind] = _load_meshes(FRAME_PATHS[kind]) if kind < FRAME_PATHS.size() else _load_fleet(kind)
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
