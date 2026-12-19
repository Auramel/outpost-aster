class_name AsterCanyonFloodlights
extends RefCounted

const HARDWARE := preload("res://assets/art/models/red_canyon/floodlights.glb")
const SHAFT := preload("res://assets/art/canyon_floodlight_beam.gdshader")
const PRACTICALS := preload("res://scripts/canyon_practicals.gd")
# Per-lamp cone and source energy from the GLB KHR_lights_punctual entries.
# Published beam lengths from Source/sources.glsl are in the authored frame.
const CONE_ANGLE := [0.219036609, 0.205561727, 0.338885963, 0.323045164, 0.244870454, 0.264576197, 0.288274139]
const BEAM_LENGTH := [61.49822, 63.43915, 33.32776, 34.81470, 45.90111, 45.75023, 44.29506]
const SOURCE_INTENSITY := [10.416759, 12.911248, 3.882791, 4.423256, 6.310642, 6.248866, 5.673620]
const EXPOSURE_GAIN := 0.74
const SPOT_TINT := Color(0.692, 0.852, 1.0)
const DUST_TINT := Color(0.51, 0.748, 1.0)
const HIGH_SHADOW := [true, false, true, true, false, true, false]

static func install(parent: Node3D) -> Node3D:
	PRACTICALS.install(parent)
	var rig := HARDWARE.instantiate() as Node3D
	rig.name = "RedCanyonFloodlights"
	rig.position = AsterRedCanyon.SOURCE_ORIGIN
	rig.scale = Vector3.ONE * AsterRedCanyon.SOURCE_SCALE
	parent.add_child(rig)
	for index in range(BEAM_LENGTH.size()):
		_install_lamp(rig, index)
	return rig

static func _install_lamp(rig: Node3D, index: int) -> void:
	var lamp := rig.get_node("Lamp%02d" % (index + 1)) as Node3D
	var hinge := lamp.find_child("Hinge*", false, false) as Node3D
	var emitter := hinge.find_child("Emitter*", false, false) as Node3D
	var optic := hinge.find_child("Optic*", false, false) as MeshInstance3D
	optic.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var glass := _lens_material(optic)
	var beam_length: float = BEAM_LENGTH[index] * AsterRedCanyon.SOURCE_SCALE
	if index == 0:
		# Keep the original patch of sand lit from the shortened west drum.
		var direction := -emitter.global_basis.z.normalized()
		var target := emitter.global_position + direction * beam_length
		lamp.position.y = AsterCanyonFortress.west_crown_source_height(lamp.position.y)
		var aim := Quaternion(direction, hinge.global_position.direction_to(target))
		hinge.global_basis = Basis(aim) * hinge.global_basis
		beam_length = emitter.global_position.distance_to(target)
	AsterOperatorSurface.stationary(lamp.find_child("Mount*", true, false) as MeshInstance3D)
	AsterOperatorSurface.stationary(optic)
	var frame := Transform3D(emitter.global_basis.orthonormalized(), emitter.global_position)
	var light := SpotLight3D.new()
	light.name = "CanyonFlood%02d" % (index + 1)
	light.top_level = true
	light.light_color = SPOT_TINT.linear_to_srgb()
	light.light_energy = SOURCE_INTENSITY[index] * EXPOSURE_GAIN
	light.light_specular = 0.45
	light.spot_range = beam_length * 1.55
	light.spot_angle = rad_to_deg(CONE_ANGLE[index])
	light.spot_attenuation = 0.86
	light.spot_angle_attenuation = 1.26
	light.shadow_enabled = true
	light.shadow_bias = 0.08
	light.shadow_normal_bias = 0.72
	light.shadow_blur = 1.24
	rig.add_child(light)
	light.global_transform = frame
	light.set_meta(&"red_canyon_high_shadow", HIGH_SHADOW[index])
	light.set_meta(&"red_canyon_target", frame.origin - frame.basis.z * beam_length)
	light.set_meta(&"red_canyon_shaft", _add_shaft(light))
	AsterDaylight.fixture(light)
	if glass != null:
		light.set_meta(&"night_glass", glass)
		light.set_meta(&"night_glass_strength", glass.emission_energy_multiplier)

static func _lens_material(optic: MeshInstance3D) -> StandardMaterial3D:
	for surface in range(optic.mesh.get_surface_count()):
		var authored := optic.mesh.surface_get_material(surface) as StandardMaterial3D
		if authored == null or authored.resource_name != "Xenon":
			continue
		var glass := authored.duplicate() as StandardMaterial3D
		optic.set_surface_override_material(surface, glass)
		return glass
	return null

static func _add_shaft(light: SpotLight3D) -> MeshInstance3D:
	var length := light.spot_range
	var tip := 0.60 * AsterRedCanyon.SOURCE_SCALE
	var spread := tan(deg_to_rad(light.spot_angle))
	var air := CylinderMesh.new()
	air.height = length
	air.bottom_radius = tip * 1.05
	air.top_radius = (tip + spread * length) * 1.05
	air.radial_segments = 16
	air.rings = 0
	var beam := MeshInstance3D.new()
	beam.name = "DustShaft"
	beam.set_meta(&"aster_map_ignore", true)
	beam.mesh = air
	beam.position.z = -length * 0.5
	beam.rotation.x = -PI * 0.5
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = SHAFT
	material.set_shader_parameter(&"beam_tint", DUST_TINT.linear_to_srgb())
	material.set_shader_parameter(&"beam_origin", light.global_position)
	material.set_shader_parameter(&"beam_axis", -light.global_basis.z.normalized())
	material.set_shader_parameter(&"beam_length", length)
	material.set_shader_parameter(&"tip_radius", tip)
	material.set_shader_parameter(&"spread", spread)
	beam.material_override = material
	beam.visible = false
	light.add_child(beam)
	return beam
