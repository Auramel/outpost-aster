class_name AsterEnvironmentFortifications
extends RefCounted

const MODELS := {
	&"wall": preload("res://assets/art/models/environment_01/fortification/wall.glb"),
	&"wall_outwork": preload("res://assets/art/models/environment_01/fortification/wall_outwork.glb"),
	&"parapet_wall": preload("res://assets/art/models/environment_01/fortification/parapet_wall.glb"),
	&"parapet_wings": preload("res://assets/art/models/environment_01/fortification/parapet_wings.glb"),
	&"gate_frame": preload("res://assets/art/models/environment_01/fortification/gate_frame.glb"),
	&"core_frame": preload("res://assets/art/models/environment_01/fortification/core_frame.glb"),
	&"gate_leaf": preload("res://assets/art/models/environment_01/fortification/gate_leaf.glb"),
	&"gate_panels": preload("res://assets/art/models/environment_01/fortification/gate_panels.glb"),
	&"freight_gantry": preload("res://assets/art/models/environment_01/fortification/freight_gantry.glb"),
	&"freight_leaf": preload("res://assets/art/models/environment_01/fortification/freight_leaf.glb"),
	&"corner_stile": preload("res://assets/art/models/environment_01/fortification/corner_stile.glb"),
	&"canyon_bastion": preload("res://assets/art/models/environment_01/fortification/canyon_bastion.glb"),
	&"breach": preload("res://assets/art/models/environment_01/fortification/breach.glb"),
	&"plinth": preload("res://assets/art/models/environment_01/fortification/plinth.glb"),
	&"stinger_seat": preload("res://assets/art/models/environment_01/fortification/stinger_seat.glb"),
	&"dragonfly_deck": preload("res://assets/art/models/environment_01/fortification/dragonfly_deck.glb"),
	&"bulba_deck": preload("res://assets/art/models/environment_01/fortification/bulba_deck.glb"),
	&"turret_platform": preload("res://assets/art/models/environment_01/fortification/turret_platform.glb"),
	&"firing_bay": preload("res://assets/art/models/environment_01/fortification/firing_bay.glb"),
	&"upper_service_deck": preload("res://assets/art/models/environment_01/fortification/upper_service_deck.glb"),
	&"ramp": preload("res://assets/art/models/environment_01/fortification/ramp.glb"),
}
const CONCRETE := [
	preload("res://assets/art/materials/fortification/concrete_wall_007_diff_2k.jpg"),
	preload("res://assets/art/materials/fortification/concrete_wall_007_nor_gl_2k.jpg"),
	preload("res://assets/art/materials/fortification/concrete_wall_007_arm_2k.jpg"),
]
const STEEL := [
	preload("res://assets/art/materials/fortification/blue_metal_plate_diff_2k.jpg"),
	preload("res://assets/art/materials/fortification/blue_metal_plate_nor_gl_2k.jpg"),
	preload("res://assets/art/materials/fortification/blue_metal_plate_arm_2k.jpg"),
]

static var _meshes: Dictionary = {}
static var _materials: Dictionary = {}


static func install(world: Node3D) -> void:
	# Terrain has already constructed its authoritative colliders and resolved fixture mounts.
	# Each replacement keeps the old render node and transform, including dynamic leaves.
	for visual: MeshInstance3D in world.find_children("*", "MeshInstance3D", true, false):
		var part := _variant(visual)
		if MODELS.has(part):
			visual.mesh = _load_mesh(part)
			visual.set_meta(&"environment_fortification", part)
	for wall: AsterStructure in world.walls:
		_install_matching_ramp(world, wall)
	for site: AsterTurretSite in world.turret_sites:
		if site.type == AsterTurretTuning.Type.STINGER and is_instance_valid(site.wall):
			var cover := site.wall._cover
			_attach(cover, &"stinger_seat", cover.to_local(site.global_position))


static func _variant(visual: MeshInstance3D) -> StringName:
	var part: StringName = visual.get_meta(&"model_part", &"")
	var parent := visual.get_parent()
	match part:
		&"wall":
			return &"wall_outwork" if visual.scale.y < 1.1 else part
		&"gate_frame":
			if parent is AsterStructure and parent.is_core:
				return &"core_frame"
		&"stinger_base":
			# The accepted turret can reference the same historical key. The only
			# replacement is the stationary plinth under an exterior wall site.
			var owner := parent.get_parent() as AsterStructure
			return &"plinth" if owner != null and owner.is_outwork and parent == owner._cover else &""
	return part


static func _install_matching_ramp(world: Node3D, wall: AsterStructure) -> void:
	if wall.is_gate or wall.is_outwork:
		return
	const START := AsterTerrain.RAMP_START
	const END := AsterTerrain.RAMP_END
	var halfway := AsterTerrain.ramp_point(wall, (START + END) * .5)
	for node in world.get_children():
		var support := node as Node3D
		if support == null or absf(support.rotation.x) < .3 or not support.global_position.is_equal_approx(halfway):
			continue
		for child in support.get_children():
			if child is MeshInstance3D:
				child.hide()
		var ramp := _attach(support, &"ramp")
		ramp.scale.z = Vector2(wall.ceiling, START - END).length()
		return


static func _attach(parent: Node3D, part: StringName, center := Vector3.ZERO) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = String(part)
	visual.position = center
	visual.mesh = _load_mesh(part)
	visual.set_meta(&"environment_fortification", part)
	parent.add_child(visual)
	return visual


static func _load_mesh(part: StringName) -> ArrayMesh:
	if not _meshes.has(part):
		var scene: PackedScene = MODELS[part]
		var instance := scene.instantiate()
		var geometry := instance as MeshInstance3D
		if geometry == null:
			geometry = instance.find_children("*", "MeshInstance3D", true, false).front() as MeshInstance3D
		var mesh := geometry.mesh.duplicate() as ArrayMesh
		for surface in range(mesh.get_surface_count()):
			var material := mesh.surface_get_material(surface) as StandardMaterial3D
			mesh.surface_set_material(surface, _finish(material))
		instance.free()
		_meshes[part] = mesh
	return _meshes[part]


static func _finish(base: StandardMaterial3D) -> StandardMaterial3D:
	var title := base.resource_name
	if title in [&"EnvHazard", &"EnvSeal", &"EnvReflector"]:
		return base
	if not _materials.has(title):
		var material := base.duplicate() as StandardMaterial3D
		var stone := title.begins_with("EnvConcrete")
		var maps: Array = CONCRETE if stone else STEEL
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		material.albedo_texture = maps[0]
		material.normal_enabled = true
		material.normal_texture = maps[1]
		material.normal_scale = .68 if stone else .60
		material.ao_enabled = true
		material.ao_texture = maps[2]
		material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		material.roughness_texture = maps[2]
		material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		if not stone:
			material.metallic_texture = maps[2]
			material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		_materials[title] = material
	return _materials[title]
