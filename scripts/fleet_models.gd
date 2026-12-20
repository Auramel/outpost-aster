extends RefCounted
## Mesh resources remain shared. Every joint, payload and rank strip belongs to its own rig.

const Config := preload("res://scripts/fleet_config.gd")
enum Kind { KSM, LOADER, SCOUT, ORBITAL }
const KEYS := ["ksm", "loader", "scout", "orbital_courier"]
const FILES := [
	preload("res://assets/art/models/canyon_fleet/01-KSM.glb"),
	preload("res://assets/art/models/canyon_fleet/02-Loader.glb"),
	preload("res://assets/art/models/canyon_fleet/03-Scout.glb"),
	preload("res://assets/art/models/canyon_fleet/04-Orbital.glb")
]

static func build(parent: Node3D, kind: int, ranks: Array = []) -> Node3D:
	var rig := FILES[kind].instantiate() as Node3D
	rig.name = KEYS[kind].to_pascal_case()
	rig.rotation.y = PI
	rig.scale = Vector3.ONE * Config.HULL_SCALE[kind]
	for distant: MeshInstance3D in rig.find_children("Distant*", "MeshInstance3D", true, false):
		var detail := distant.get_parent() as MeshInstance3D
		detail.visibility_range_end = Config.DETAIL_RANGE[kind]
		distant.visibility_range_begin = detail.visibility_range_end
	if parent:
		parent.add_child(rig)
	for path in ranks.size():
		show_rank(rig, kind, path, ranks[path])
	return rig

static func bind(rig: Node3D, kind: int, tuning: AsterTuning) -> void:
	for path in tuning.path_count():
		show_rank(rig, kind, path, tuning.visual_rank(path))
	# Freeing the aircraft also disconnects its signal receiver.
	var update := func(path: int, rank: float) -> void:
		if is_instance_valid(rig):
			show_rank(rig, kind, path, rank)
	tuning.visual_rank_changed.connect(update)
	rig.tree_exiting.connect(tuning.visual_rank_changed.disconnect.bind(update), CONNECT_ONE_SHOT)

static func show_rank(rig: Node3D, kind: int, path: int, rank: float) -> void:
	var ratio := rank / AsterTuning.MAX_LEVEL
	match kind:
		Kind.KSM:
			match path:
				AsterEngineeringTuning.Robot.SPEED:
					_plate(rig, path, Vector3(0.127, 0.005, -0.352), Vector3(0.224, 0.098, 0.029), AsterArt.METAL, ratio)
				AsterEngineeringTuning.Robot.REPAIR:
					rig.get_node("Boom/Claw").scale.z = 1.0 + .28 * ratio
				AsterEngineeringTuning.Robot.HP:
					_plate(rig, path, Vector3(0.264, 0.131, 0.035), Vector3(0.205, 0.066, 0.023), AsterArt.CYAN, ratio)
				AsterEngineeringTuning.Robot.ARMOR:
					_plate(rig, path, Vector3(0.263, -0.035, 0.112), Vector3(0.267, 0.153, 0.036), AsterArt.METAL, ratio)
		Kind.LOADER:
			match path:
				AsterDroneTuning.Path.PAYLOAD:
					rig.get_node("Parcel").scale.y = 1.0 + .58 * ratio
				AsterDroneTuning.Path.SPEED:
					_plate(rig, path, Vector3(0.766, 0.274, -0.11), Vector3(0.217, 0.111, 0.036), AsterArt.CYAN, ratio)
				AsterDroneTuning.Path.RELOAD:
					_plate(rig, path, Vector3(0.724, -0.327, -0.02), Vector3(0.216, 0.102, 0.027), AsterArt.AMBER, ratio)
				AsterDroneTuning.Path.HP:
					_plate(rig, path, Vector3(0.747, 0.106, 0.114), Vector3(0.18, 0.065, 0.028), AsterArt.CYAN, ratio)
				AsterDroneTuning.Path.ARMOR:
					_plate(rig, path, Vector3(0.748, -0.082, 0.002), Vector3(0.354, 0.217, 0.037), AsterArt.METAL, ratio)
		Kind.ORBITAL:
			match path:
				AsterOrbitalTuning.Path.CAPACITY:
					_plate(rig, path, Vector3(0.772, -0.324, 0.232), Vector3(0.336, 0.143, 0.04), AsterArt.METAL, ratio)
				AsterOrbitalTuning.Path.FLIGHT:
					_plate(rig, path, Vector3(1.302, -0.07, -0.108), Vector3(0.283, 0.106, 0.037), AsterArt.CYAN, ratio)
				AsterOrbitalTuning.Path.UNLOAD:
					_plate(rig, path, Vector3(0.33, 0.218, 0.081), Vector3(0.364, 0.099, 0.042), AsterArt.AMBER, ratio)

static var _hardware: Dictionary[Vector3, ArrayMesh] = {}

# The local outer skin is sampled from each hull in prepare.py source coordinates.
# Matching pairs sit on a permanent mounting foot, while the top cover grows with rank.
static func _plate(rig: Node3D, path: int, at: Vector3, dimensions: Vector3, tint: Color, ratio: float) -> void:
	var group := rig.get_node_or_null("Rank%d" % path) as Node3D
	if not group and ratio > 0.0:
		group = Node3D.new()
		group.name = "Rank%d" % path
		rig.add_child(group)
		if not _hardware.has(dimensions):
			var hardware := preload("res://scripts/hardware_mesh.gd").new()
			var w := dimensions.x
			var h := dimensions.y
			var depth := dimensions.z
			var cap := Color("#b39769") if tint == AsterArt.METAL else Color("#81705a")
			hardware.plate(Vector3(0, 0, -.006), Vector3(w, h, depth + .039), Color("#393834"), h * .19)
			hardware.plate(Vector3(0, 0, depth * .64), Vector3(w * .92, h * .84, depth * .69), cap, h * .18)
			for side: float in [-1, 1]:
				for y: float in [-.24, .24]:
					hardware.plate(Vector3(side * w * .371, y * h, depth), Vector3(.012, .012, .005), Color("#443c31"), .005)
			for slot in 5:
				hardware.plate(Vector3((slot - 2) * w * .113, 0, depth), Vector3(w * .063, h * .48, .007),
					tint, .007, -.116)
			_hardware[dimensions] = hardware.finish()
		for side: float in [-1, 1]:
			var plate := MeshInstance3D.new()
			plate.mesh = _hardware[dimensions]
			plate.position = Vector3(at.x * side, at.y, at.z)
			plate.rotation.y = side * PI * .5
			plate.visibility_range_end = 42.0
			group.add_child(plate)
	if group:
		for plate: MeshInstance3D in group.get_children():
			plate.scale = Vector3(lerpf(.36, 1.0, ratio), lerpf(.69, 1.0, ratio), 1.0)
		group.visible = ratio > 0.0

static func berth(parent: Node3D, at: Vector3, width: float, length: float) -> void:
	var slab := AsterArt.box(parent, Vector3(width, .037, length), at, AsterArt.METAL)
	slab.name = "Berth"
	slab.material_override = AsterModels.deck_finish()
	AsterOperatorSurface.equipment(slab)
	for side in [-1, 1]:
		var strip := AsterArt.box(slab, Vector3(.045, .007, length * .67), Vector3(side * width * .43, .021, 0), AsterArt.AMBER, true)
		strip.visibility_range_end = 42.0

static func lamp(parent: Node3D, at: Vector3, direction: Vector3, reach: float) -> void:
	var bracket := AsterArt.box(parent, Vector3(.074, 1.76, .081), at + Vector3.UP * .88, AsterArt.METAL)
	var hood := AsterArt.box(bracket, Vector3(.132, .196, .424), Vector3.UP * .876, AsterArt.METAL)
	var lens := AsterArt.box(hood, Vector3(.02, .113, .372), direction * .074, AsterArt.PALE)
	var light := OmniLight3D.new()
	hood.add_child(light)
	light.position = direction * .215
	light.light_energy = 1.63
	light.light_color = Color("#dbeaff")
	light.omni_range = reach
	light.distance_fade_enabled = true
	light.distance_fade_begin = 54.
	light.distance_fade_length = 12.
	AsterDaylight.fixture(light, lens)
