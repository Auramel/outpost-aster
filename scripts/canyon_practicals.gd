class_name AsterCanyonPracticals
extends RefCounted

const SOURCE := preload("res://assets/art/models/red_canyon/night_practicals.tres")
const WATT_GAIN := 0.0031

static func install(outpost: Node3D) -> void:
	var practicals := Node3D.new()
	practicals.name = "AuthoredNightPracticals"
	outpost.add_child(practicals)
	for source: Dictionary in SOURCE.get_meta(&"emitters"):
		var tint: Color = source.color
		var watts: float = source.watts
		var diameter: float = source.diameter * AsterRedCanyon.SOURCE_SCALE
		# The original disks use compact unshadowed cones in real time. The
		# size term keeps the large cliff bounce from acting as a point source.
		var light := SpotLight3D.new()
		light.name = source.name
		var at: Vector3 = source.position
		if source.name == "Tower • lower ring":
			at.y = AsterCanyonFortress.west_crown_source_height(at.y)
		light.position = AsterRedCanyon.authored(at)
		light.quaternion = source.rotation
		light.light_color = tint.linear_to_srgb()
		light.light_energy = WATT_GAIN * watts / (1.0 + pow(diameter / 5.0, 2.0))
		light.light_size = diameter * 0.5
		light.light_specular = 0.18
		light.spot_range = 2.9 + sqrt(watts) * 0.15 + diameter * 2.0
		light.spot_angle = rad_to_deg(float(source.spread) * 0.5)
		light.spot_attenuation = 1.1
		light.spot_angle_attenuation = 1.15
		practicals.add_child(light)
		if source.name == "Moon • cliff bounce":
			light.set_meta(&"moon_bounce", light.light_energy)
			light.hide()
		else:
			AsterDaylight.fixture(light)
