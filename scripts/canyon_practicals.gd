class_name AsterCanyonPracticals
extends Node3D

const SOURCE := preload("res://assets/art/models/red_canyon/night_practicals.tres")
const WATT_GAIN := 0.0031
# Low-specular bounce over the circulation routes between narrow lamp cones.
# Coordinates are in the assembled R5 fortress, in metres.
const DECK_FILL := [
	Vector3(-29, 11.6, 2), Vector3(-15, 11.6, 1), Vector3(0, 11.6, 0), Vector3(9, 11.4, -5.5), Vector3(29, 10.6, 3),
	Vector3(-23, 7.6, 15), Vector3(-6, 7.6, 15), Vector3(10, 7.6, 15), Vector3(27, 7.6, 15),
	Vector3(30, 20.6, 0), Vector3(15, 20.6, -1), Vector3(-15, 16.6, -6),
	Vector3(-22, 20.6, -23), Vector3(-4, 20.6, -23), Vector3(14, 20.6, -23), Vector3(31, 20.6, -23)
]

static func install(outpost: Node3D) -> void:
	var practicals := AsterCanyonPracticals.new()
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
			if not light.name.begins_with("Technical district"):
				light.light_energy *= 1.75
			AsterDaylight.fixture(light)
			light.visibility_changed.connect(practicals._invalidate)
			practicals._lights.append(light)
			var angle := deg_to_rad(light.spot_angle)
			practicals._sector.append(Vector2(cos(angle), sin(angle)))
	for point: Vector3 in DECK_FILL:
		var fill := OmniLight3D.new()
		fill.name = "DeckFill%d" % practicals.get_child_count()
		fill.position = point
		fill.light_color = Color("#d3e6ff")
		fill.light_energy = 4.65
		fill.omni_range = 11.2
		fill.omni_attenuation = .70
		fill.light_specular = .06
		practicals.add_child(fill)
		AsterDaylight.fixture(fill)
	if DisplayServer.get_name() != "headless":
		RenderingServer.frame_pre_draw.connect(practicals._cull_cones)

# Only the fixed, unshadowed authored spotlights share this camera. The
# moon bounce, moving lamps and shadow maps stay on their normal path.
var _lights: Array[SpotLight3D] = []
var _sector := PackedVector2Array()
var _previous: Array[Plane] = []

var _submitted := PackedByteArray()

func _invalidate() -> void:
	_previous.clear()
	_submitted.clear()

func _cull_cones() -> void:
	if not is_inside_tree():
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null or not camera.is_inside_tree():
		return
	var planes := camera.get_frustum()
	if planes == _previous:
		return
	_previous = planes
	var reset := _submitted.size() != _lights.size()
	if reset:
		_submitted.resize(_lights.size())
	for i in _lights.size():
		var light := _lights[i]
		var in_view := light.is_visible_in_tree() and _intersects(planes, light.global_position,
			light.global_basis.z, light.spot_range, _sector[i])
		# The game still sees a powered fixture. Only the renderer skips it.
		if reset or int(in_view) != _submitted[i]:
			RenderingServer.instance_set_visible(light.get_instance(), in_view)
			_submitted[i] = int(in_view)

static func _intersects(planes: Array[Plane], origin: Vector3, back: Vector3, reach: float, sector: Vector2) -> bool:
	# A spot's lit region is contained in the intersection of its range
	# sphere and cone. Discard only if the entire sector lies past a plane.
	for plane in planes:
		var outside := plane.distance_to(origin) - .05
		if outside <= 0.0:
			continue
		if outside > reach:
			return false
		# cos(separation - angle) without inverse trig. Round outward.
		var c := clampf(back.dot(plane.normal), -1.0, 1.0)
		if c >= sector.x:
			continue
		var support := c * sector.x + sqrt(1.0 - c * c) * sector.y
		if outside > reach * (support + .000001):
			return false
	return true
