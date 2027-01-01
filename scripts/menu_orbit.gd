extends Node3D

const CRUISER := preload("res://assets/art/menu/aster_menu_cruiser.glb")
const ESCORT := preload("res://assets/art/menu/aster_menu_escort.glb")
const CARRIER := preload("res://assets/art/menu/aster_menu_carrier.glb")
const FRIGATE := preload("res://assets/art/menu/aster_menu_frigate.glb")
const CORVETTE := preload("res://assets/art/menu/aster_menu_corvette.glb")
const FIGHTER := preload("res://assets/art/menu/aster_menu_fighter.glb")
# Mirror the drive centres and radii from art_source/build_cruiser.py.
const DRIVES := {
	CRUISER: [Vector4(5.5,.07,20.16,1.81), Vector4(1.94,.02,20.72,1.72), Vector4(3.86,2.29,19.1,.68)],
	CARRIER: [Vector4(0.,0.,16.8,1.35), Vector4(6.38,.06,18.03,1.86), Vector4(4.03,-.28,16.46,.63)],
	ESCORT: [Vector4(3.61,.12,10.,.79), Vector4(1.07,0.,10.29,.96)],
	FRIGATE: [Vector4(4.78,-.11,13.2,1.24), Vector4(1.22,-.02,13.16,1.12)],
	CORVETTE: [Vector4(.91,.04,7.28,.88), Vector4(2.42,.01,6.16,.47)],
	FIGHTER: [Vector4(.91,0.,2.46,.43)],
}
const FLIGHT_PERIOD := 24.
const CAMERA_REFERENCE_ASPECT := 16.0 / 9.0
const DUST_SPEED := Vector2(.0013, -.0009)

class Ship extends RefCounted:
	var mesh: MeshInstance3D
	var frame: Vector2
	var depth: float
	var heading: Vector3
	var phase: float
	var wing := Vector3.INF
	var glow := 1.
	var jets := MultiMeshInstance3D.new()
	# Keep the overrides alive until the renderer has detached the ship.
	var engines: StandardMaterial3D
	var navigation: StandardMaterial3D

@onready var _camera: Camera3D = $Camera
@onready var _backdrop: MeshInstance3D = $Backdrop
@onready var _sun: DirectionalLight3D = $Sun
@onready var _environment: Environment = $Environment.environment
var render_sample: AsterGraphics.BufferSample
var _material: ShaderMaterial
var _quad: QuadMesh
var _plasma := SphereMesh.new()
var _lights: Array[OmniLight3D] = []
var _ships: Array[Ship] = []
var _elapsed := 0.0
var _aspect := CAMERA_REFERENCE_ASPECT
var _field_height := 1.0
var _wind := Vector2.ZERO
var _planet_angle := 0.0

func _ready() -> void:
	_quad = _backdrop.mesh
	_material = _backdrop.material_override
	render_sample = AsterGraphics.attach_sample($Environment)
	_sun.look_at_from_position(Vector3(8, 8, -2), Vector3.ZERO)
	_sun.light_color = Color("#fff2e1")
	_sun.light_energy = 1.65
	$ReflectedLight.look_at_from_position(Vector3(-7, -1, 5), Vector3.ZERO)
	$ReflectedLight.light_energy = .61
	$ReflectedLight.light_specular = .45
	_prepare_exhaust()
	# Track the formation from above and behind the flagship.
	_add_ship(CRUISER, 0., Vector2(.734, .322), 87., 1.09, Vector3(.28, -1.028, -.52))
	_add_ship(CARRIER, 1.8, Vector2(.418, .138), 161., .83, Vector3(.279, -.74, -.58))
	_add_ship(ESCORT, 3.2, Vector2(.405, .442), 124., .83, Vector3(.236, -.76, -.52))
	_add_ship(FRIGATE, 4.7, Vector2(.514, .675), 138., .93, Vector3(.19, -.82, -.48))
	_add_ship(CORVETTE, 5.2, Vector2(.849, .549), 193., .85, Vector3(.21, -1.12, -.65))
	_add_ship(CORVETTE, 1.2, Vector2(.938, .453), 165., .84, Vector3(.16, -1.17, -.54))
	for side in [0, -1, 1]:
		var fighter := _add_ship(FIGHTER, 2.*side)
		fighter.wing = Vector3(-8.3*absf(side), 3.6*side, -2.7*side)
	get_viewport().size_changed.connect(_fit_view)
	_fit_view()

func apply_quality(profile: Dictionary) -> void:
	for light in _lights:
		light.visible = profile.lighting >= AsterGraphics.Quality.MEDIUM
	_sun.shadow_enabled = profile.shadows >= AsterGraphics.Quality.HIGH
	_environment.glow_enabled = profile.effects >= AsterGraphics.Quality.MEDIUM

func _add_ship(source: PackedScene, phase: float, frame := Vector2.ZERO,
		depth := 0., scale_factor := 1., heading := Vector3.ZERO) -> Ship:
	var ship := Ship.new()
	ship.mesh = MeshInstance3D.new()
	ship.mesh.mesh = AsterModels.mesh_from_scene(source)
	ship.mesh.scale = Vector3.ONE * scale_factor
	ship.mesh.lod_bias = 4.0
	add_child(ship.mesh)
	ship.frame = frame
	ship.depth = depth
	ship.heading = heading
	ship.phase = phase
	ship.glow = .8 if source == CRUISER else 1.
	for surface in range(ship.mesh.mesh.get_surface_count()):
		var material := ship.mesh.mesh.surface_get_material(surface) as StandardMaterial3D
		var finish := material.resource_name
		if finish not in ["IceLamp", "AmberLamp"]:
			continue
		var lamp := material.duplicate() as StandardMaterial3D
		lamp.emission_enabled = true
		ship.mesh.set_surface_override_material(surface, lamp)
		if finish == "IceLamp":
			ship.engines = lamp
			lamp.emission = Color("#3dacf9")
		else:
			ship.navigation = lamp
			lamp.emission = Color("#ffb56a")
	_light_drives(ship,source)
	_ships.append(ship)
	return ship

func _prepare_exhaust() -> void:
	_plasma.radius = 1.
	_plasma.height = 2.
	_plasma.radial_segments = 24
	_plasma.rings = 12
	var halo := ShaderMaterial.new()
	halo.shader = Shader.new()
	halo.shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
instance uniform float thrust = 1.0;
void fragment() {
	float chord = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	ALBEDO = vec3(.064,.435,1.) * (.23*pow(chord,5.) + .62*pow(chord,26.));
	ALPHA = thrust;
}
"""
	_plasma.material = halo

func _light_drives(ship: Ship, source: PackedScene) -> void:
	# All nozzles of one hull share a single draw. Only the close-up
	# drives need real point lighting on the metal rims and engine arms.
	ship.jets.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = _plasma
	var sockets: Array = DRIVES[source].duplicate()
	for socket: Vector4 in DRIVES[source]:
		if socket.x > 0.:
			sockets.append(Vector4(-socket.x,socket.y,socket.z,socket.w))
	instances.instance_count = sockets.size()
	for i in sockets.size():
		var socket: Vector4 = sockets[i]
		var center := Vector3(socket.x,socket.y,socket.z)
		var radius := socket.w
		var shape := Basis.from_scale(Vector3(1.33,1.33,1.68)*radius)
		instances.set_instance_transform(i, Transform3D(shape, center + Vector3.BACK*(.63*radius)))
		if source == CRUISER:
			var spill := OmniLight3D.new()
			spill.position = center + Vector3.BACK*(.94*radius)
			spill.omni_range = radius*2.7
			spill.light_color = Color("#58c3ff")
			spill.light_energy = 3.75*radius*radius*ship.glow
			ship.mesh.add_child(spill)
			_lights.append(spill)
	ship.jets.multimesh = instances
	ship.mesh.add_child(ship.jets)

func _fit_view() -> void:
	var viewport := get_viewport().get_visible_rect().size
	_aspect = viewport.x / maxf(1.0, viewport.y)
	_field_height = 2.0 * tan(deg_to_rad(_camera.fov) * .5)
	_quad.size = Vector2(_aspect, 1.0) * _field_height * -_backdrop.position.z * 1.02
	_material.set_shader_parameter(&"aspect", _aspect)
	_update_ships()

func _process(delta: float) -> void:
	_elapsed += delta
	_planet_angle += delta * .0025
	_wind += DUST_SPEED * delta
	_material.set_shader_parameter(&"rotation_angle", _planet_angle)
	_material.set_shader_parameter(&"wind", _wind)
	_update_ships()

func _station(frame: Vector2, depth: float) -> Vector3:
	var x := (frame.x - .5)*_aspect
	return Vector3(x*_field_height, (.5-frame.y)*_field_height, -1.) * depth

func _update_ships() -> void:
	# Common camera motion gives the near group a longer apparent sweep.
	var track := Vector3(1.43*sin(_elapsed*.105), .60*sin(_elapsed*.13), 1.35*sin(_elapsed*.084))
	var wide := clampf((_aspect-CAMERA_REFERENCE_ASPECT)/.61,0.,1.)
	# Both ends of the run are outside the frustum, including the wingmen.
	var entry := _station(Vector2(.393,1.243),54.)
	var exit := _station(Vector2(1.24,.477),116.)
	var t := fposmod(_elapsed/FLIGHT_PERIOD+.373,1.)
	var pass_by := entry.lerp(exit,t)
	var flight := Basis.looking_at(exit-entry,Vector3.UP) * Basis(Vector3.FORWARD,.55+.13*sin(t*TAU))
	for ship in _ships:
		var cycle := _elapsed * .16 + ship.phase
		if ship.wing.is_finite():
			ship.mesh.position = pass_by + ship.wing + track
			ship.mesh.basis = flight
		else:
			var frame := ship.frame
			frame.x -= .06*wide
			var drift := Vector3(sin(cycle)*.43, sin(cycle*.74)*.27, sin(cycle*.53)*.39)
			ship.mesh.position = _station(frame,ship.depth) + track + drift
			ship.mesh.rotation = ship.heading + Vector3(sin(cycle*.83)*.011, sin(cycle*.73)*.024, -sin(cycle)*.019)
		if ship.engines != null:
			var pulse := sin(_elapsed * 1.28 + ship.phase)
			ship.engines.emission_energy_multiplier = 3.45 + .28*pulse
			ship.jets.set_instance_shader_parameter(&"thrust", ship.glow*(.92 + .08*pulse))
		if ship.navigation != null:
			var flash := smoothstep(.91, .997, cos(_elapsed * 1.57 + ship.phase))
			ship.navigation.emission_energy_multiplier = .38 + flash * 1.4
