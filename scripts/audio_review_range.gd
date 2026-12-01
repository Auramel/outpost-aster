class_name AsterAudioReviewRange
extends Node3D

enum Space { OPEN, ROOM, CANYON }
const DISTANCES := [1, 5, 10, 25, 50, 100, 200]
const SOURCE := Vector3(0, 1.65, 0)

var sound := AsterSound.new()
var camera := Camera3D.new()
var distance := 5.0
var orbit := 0.0
var source_position := SOURCE
var listener_yaw := 0.0
var emitter_yaw := 0.0
var cover := false
var space := Space.CANYON
var _wall := Node3D.new()
var _room := Node3D.new()
var _canyon := Node3D.new()
var _source := Node3D.new()

func _ready() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48, -32, 0)
	light.light_energy = 1.05
	add_child(light)
	var ambient := WorldEnvironment.new()
	ambient.environment = Environment.new()
	ambient.environment.background_mode = Environment.BG_COLOR
	ambient.environment.background_color = Color("#13202a")
	ambient.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	ambient.environment.ambient_light_color = Color("#add0db")
	ambient.environment.ambient_light_energy = 0.66
	add_child(ambient)
	var ground := StandardMaterial3D.new()
	ground.albedo_color = Color("#3d4d55")
	_mesh(self, Vector3(1080, 0.20, 1080), Vector3(0, -0.10, 0), ground)
	var guide_material := _material(Color("#546e78"))
	for metre: int in DISTANCES:
		# Two short rulers at either side of the emitter avoid covering the floor.
		for side in [-1.0, 1.0]:
			_mesh(self, Vector3(0.85, 0.022, 0.075), Vector3(1.65 * side, 0.02, metre), guide_material)
	add_child(_source)
	_source.position = SOURCE
	var emitter := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.29
	sphere.height = 0.58
	sphere.material = _material(Color("#f2ad62"), true)
	emitter.mesh = sphere
	_source.add_child(emitter)
	_mesh(_source, Vector3(0.095, 0.09, 0.82), Vector3(0, 0, 0.62), _material(Color("#fcdbac"), true))
	_mesh(_source, Vector3(0.10, 1.56, 0.10), Vector3.DOWN * 0.82, _material(Color("#af7949")))
	add_child(_wall)
	_mesh(_wall, Vector3(3.2, 2.45, 0.30), Vector3(0, 1.2, 0), _material(Color("#8d7160")))
	AsterArt.collider(_wall, Vector3(3.2, 2.45, 0.30), Vector3(0, 1.2, 0), AsterArt.SOLID)
	add_child(_room)
	_mesh(_room, Vector3(11, 3.5, 0.30), Vector3(0, 1.75, -4.5), _material(Color("#63747b")))
	for side in [-1.0, 1.0]:
		_mesh(_room, Vector3(0.35, 3.5, 14), Vector3(side * 5.5, 1.75, 2.5), _material(Color("#52646e")))
	_mesh(_room, Vector3(11, 14, 0.20), Vector3(0, 3.55, 2.5), _material(Color("#485762"))).rotation.x = PI * 0.5
	add_child(_canyon)
	for side in [-1.0, 1.0]:
		for index in 6:
			var wall := _mesh(_canyon, Vector3(6 + index, 9.0 + index * 2.2, 32),
				Vector3(side * (12.5 + index * 1.5), 2.6, index * 25.0 - 20.0), _material(Color("#685346")))
			wall.rotation_degrees.z = side * (-18.0 + index * 1.7)
	add_child(camera)
	camera.fov = 58.0
	camera.far = 600.0
	camera.current = true
	sound.audition_only = true
	add_child(sound)
	update_view()

func update_view() -> void:
	var line := Vector3.BACK.rotated(Vector3.UP, deg_to_rad(orbit))
	_source.position = source_position
	camera.position = source_position + line * distance
	camera.look_at(source_position, Vector3.UP)
	camera.rotate_y(deg_to_rad(listener_yaw))
	_source.rotation.y = deg_to_rad(emitter_yaw)
	_wall.position = Vector3(source_position.x, 0, source_position.z) + line * clampf(distance * 0.50, 0.15, 9.0)
	_wall.rotation.y = deg_to_rad(orbit)
	_wall.visible = cover
	_wall.process_mode = Node.PROCESS_MODE_INHERIT if cover else Node.PROCESS_MODE_DISABLED
	_room.visible = space == Space.ROOM
	_canyon.visible = space == Space.CANYON
	sound.audition_open_air = space == Space.OPEN
	sound.set_environment(0.0, 0.0, space == Space.ROOM, float(space == Space.ROOM))
	sound._occlusion_cache.clear()
	for slot in sound._world:
		if slot.world.playing:
			slot.point = source_position
			slot.facing = facing()
			slot.world.global_position = source_position
			slot.world.bus = sound._spatial_route(slot.cue.bus, source_position)

func facing() -> Vector3:
	return _source.basis.z

static func _material(color: Color, emissive := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if emissive:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material

static func _mesh(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	node.position = at
	node.mesh = mesh
	parent.add_child(node)
	return node
