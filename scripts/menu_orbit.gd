extends Node3D

const CRUISER := preload("res://assets/art/menu/aster_menu_cruiser.glb")
const ESCORT := preload("res://assets/art/menu/aster_menu_escort.glb")
const CARRIER := preload("res://assets/art/menu/aster_menu_carrier.glb")
const CAMERA_REFERENCE_ASPECT := 16.0 / 9.0
const DUST_SPEED := Vector2(.0013, -.0009)

class Ship extends RefCounted:
	var mesh: MeshInstance3D
	var frame: Vector2
	var depth: float
	var heading: Vector3
	var phase: float
	# Keep the overrides alive until the renderer has detached the ship.
	var plates: Array[StandardMaterial3D] = []
	var engines: StandardMaterial3D
	var navigation: StandardMaterial3D

@onready var _camera: Camera3D = $Camera
@onready var _backdrop: MeshInstance3D = $Backdrop
@onready var _sun: DirectionalLight3D = $Sun
@onready var _environment: Environment = $Environment.environment
var render_sample: AsterGraphics.BufferSample
var _material: ShaderMaterial
var _quad: QuadMesh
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
	_sun.look_at_from_position(Vector3(8, 6, 3), Vector3.ZERO)
	$ReflectedLight.look_at_from_position(Vector3(-5, -2, 4), Vector3.ZERO)
	_add_ship(CRUISER, Vector2(.724, .317), 93.0, 1.11, Vector3(.19, -1.51, .12), .0)
	_add_ship(ESCORT, Vector2(.437, .370), 146.0, .66, Vector3(.18, -1.39, .03), 1.4)
	_add_ship(CARRIER, Vector2(.478, .553), 173.0, .73, Vector3(.17, -1.40, .12), 2.7)
	_add_ship(ESCORT, Vector2(.898, .580), 152.0, .60, Vector3(.14, -1.49, .10), 4.6)
	get_viewport().size_changed.connect(_fit_view)
	_fit_view()

func apply_quality(profile: Dictionary) -> void:
	_sun.shadow_enabled = profile.shadows >= AsterGraphics.Quality.HIGH
	_environment.glow_enabled = profile.effects >= AsterGraphics.Quality.MEDIUM

func _add_ship(source: PackedScene, frame: Vector2, depth: float, scale_factor: float, heading: Vector3, phase: float) -> void:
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
	for surface in range(ship.mesh.mesh.get_surface_count()):
		var material := ship.mesh.mesh.surface_get_material(surface) as StandardMaterial3D
		var finish := material.resource_name
		if finish in ["BunkerArmor", "BunkerRim", "Alloy", "CarbineAccent"]:
			var plate := material.duplicate() as StandardMaterial3D
			plate.albedo_color = Color("#76716b") if finish in ["BunkerRim", "CarbineAccent"] else Color("#626970")
			ship.plates.append(plate)
			ship.mesh.set_surface_override_material(surface, plate)
			continue
		if finish not in ["IceLamp", "AmberLamp"]:
			continue
		var lamp := material.duplicate() as StandardMaterial3D
		lamp.emission_enabled = true
		ship.mesh.set_surface_override_material(surface, lamp)
		if finish == "IceLamp":
			ship.engines = lamp
			lamp.emission = Color("#a8d7fc")
		else:
			ship.navigation = lamp
			lamp.emission = Color("#ffb56a")
	_ships.append(ship)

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

func _update_ships() -> void:
	for ship in _ships:
		var cycle := _elapsed * .16 + ship.phase
		var framing := (ship.frame - Vector2(.5, .5)) * Vector2(_aspect, -1.0)
		var drift := Vector3(sin(cycle) * .56, sin(cycle * .74) * .30, sin(cycle * .53) * .38)
		ship.mesh.position = Vector3(framing.x, framing.y, 0) * _field_height * ship.depth
		ship.mesh.position += drift + Vector3(0, 0, -ship.depth)
		var attitude := ship.heading + Vector3(sin(cycle * .83) * .010, sin(cycle * .73) * .016, sin(cycle) * .008)
		ship.mesh.rotation = (Basis.from_euler(attitude) * Basis(Vector3.FORWARD, .49)).get_euler()
		if ship.engines != null:
			ship.engines.emission_energy_multiplier = 1.65 + .22 * sin(_elapsed * 1.28 + ship.phase)
		if ship.navigation != null:
			var flash := smoothstep(.91, .997, cos(_elapsed * 1.57 + ship.phase))
			ship.navigation.emission_energy_multiplier = .38 + flash * 1.4
