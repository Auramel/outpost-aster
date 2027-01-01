class_name AsterTurretKit
extends RefCounted

const DRONE_DOCK := -1
const DRONE_PAD := Vector3(0.74, 0.46, -1.04)
const KIND := AsterTurretTuning.Type.THRESHER
const Path = AsterTurretTuning.Path
const HEAVY_ROUND := preload("res://assets/fx01/kit/brass/heavy_round.glb")
const FEED_DISTANCE := 5.0
const FEED_DURATION := .065
const STOCK_BOX := Vector3(0, -.076, .61)
const EXTENDED_BOX := Vector3(0, -.058, .804)
const BRANCHES := ["rate", "range", "ammo", "stability", "incendiary"]

static var _feed_row: MultiMesh
static var _receiver: ArrayMesh
var _ports := MeshInstance3D.new()
var _reinforced := false
var _feed := MultiMeshInstance3D.new()
var _stroke := 0.0
var _feed_side := 0.0
var _ranked: Dictionary[int, Array] = {}
var _dock_arm := MeshInstance3D.new()
var _dock: MeshInstance3D
var _mounted_box := Node3D.new()
var _visible_layers := -1
var _round_layers: Array[Node3D] = []

func setup(head: Node3D, mount: Node3D, base: MeshInstance3D, elevation: Node3D,
		barrels: Array[MeshInstance3D]) -> void:
	var parents := {"base": base, "head": head, "elevation": elevation, "left": barrels[0], "right": barrels[1]}
	for branch in range(BRANCHES.size()):
		_ranked[branch] = []
		var limit := 1 if branch == Path.SPECIAL_AMMO else AsterTuning.MAX_LEVEL
		for rank in range(limit):
			_ranked[branch].append([])
	for part: StringName in AsterTurretMeshes.thresher_parts():
		var tokens := String(part).split("_")
		if tokens[0] != "up":
			continue
		var path := BRANCHES.find(tokens[1])
		if path < 0:
			continue
		var rank := tokens[2].to_int()
		var piece := AsterTurretMeshes.attach(parents[tokens[3]], KIND, part)
		piece.hide()
		_ranked[path][rank - 1].append(piece)

	_ports.name = "EjectionPorts"
	_ports.mesh = AsterTurretMeshes.thresher_ports(false)
	_ports.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ports.visibility_range_end = 17.0
	head.add_child(_ports)
	_mounted_box.position = STOCK_BOX
	head.add_child(_mounted_box)
	var layers := Node3D.new()
	_mounted_box.add_child(layers)
	_round_layers.append(layers)
	for level in range(5):
		AsterModels.attach(layers, &"turret_ammo_layer", Vector3(0, -0.047 + 0.016 * level, 0),
			Vector3(0.36, 0.36, 0.16), false)

	# Replace just the exposed row at inspection distance. The four lower
	# rows and the entire stack at a distance keep their original meshes.
	if _feed_row == null:
		_feed_row = MultiMesh.new()
		_feed_row.transform_format = MultiMesh.TRANSFORM_3D
		_feed_row.mesh = preload("res://assets/fx01/kit/brass.gd").patinated_mesh(HEAVY_ROUND)
		_feed_row.instance_count = 5
		var axis := Basis(Vector3.RIGHT, -PI * .5).scaled(Vector3.ONE * .30)
		for index in 5:
			_feed_row.set_instance_transform(index, Transform3D(axis, Vector3((index - 2) * .019, 0, 0)))
	_feed.name = "FeedRow"
	_feed.multimesh = _feed_row
	_feed.visibility_range_end = FEED_DISTANCE
	_feed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mounted_box.add_child(_feed)

	# The courier aims at DRONE_PAD above the receiver. Keep the arm in the
	# fixed site frame, below the lowered barrels and the descending parcel.
	_dock_arm.name = "DockArm"
	_dock_arm.position = Vector3(DRONE_PAD.x, .14, DRONE_PAD.z)
	_dock_arm.rotation.y = atan2(DRONE_PAD.x, DRONE_PAD.z)
	_dock_arm.mesh = _receiver_mesh()
	_dock_arm.hide()
	mount.add_child(_dock_arm)
	_dock = AsterTurretMeshes.attach(_dock_arm, KIND, &"thresher_dock")
	set_loaded(true, 1.0)

static func _receiver_mesh() -> ArrayMesh:
	if _receiver == null:
		var arm := preload("res://scripts/hardware_mesh.gd").new()
		arm.close_back = true
		arm.pose.basis = Basis(Vector3.RIGHT, -PI * .5)
		# The spine enters the fixed bearing even without the armour kit.
		arm.plate(Vector3(0, .35, -.076), Vector3(.186, .88, .11), Color("453c36"))
		arm.plate(Vector3(0, .43, -.027), Vector3(.15, .66, .032), Color("887967"))
		arm.plate(Vector3(0, 0, -.049), Vector3(.326, .382, .074), Color("7d6652"))
		for side: float in [-1., 1.]:
			arm.plate(Vector3(.108 * side, .335, -.055), Vector3(.043, .455, .083), Color("635246"), .018)
			for inset: float in [.24, .36]:
				arm.plate(Vector3(.108 * side, inset, -.012), Vector3(.022, .022, .01), Color("887967"), .009)
		_receiver = arm.finish()
	return _receiver

func set_loaded(loaded: bool, fraction: float) -> void:
	_mounted_box.visible = loaded
	var level := ceili(clampf(fraction, 0.0, 1.0) * 5.0) if loaded else 0
	if level == _visible_layers:
		return
	_visible_layers = level
	_stroke = 0.0
	_refresh_feed()

func _refresh_feed() -> void:
	var layers := _round_layers[0]
	_feed.visible = _ports.visible and _visible_layers > 0
	for index in layers.get_child_count():
		var row := layers.get_child(index) as MeshInstance3D
		row.visible = index < _visible_layers
		var exposed := index == _visible_layers - 1
		row.visibility_range_begin = FEED_DISTANCE if exposed and _feed.visible else 0.0
		if exposed:
			_feed.position = row.position + Vector3.BACK * .008

func feed(side: float) -> void:
	if _feed.visible:
		_stroke = FEED_DURATION
		_feed_side = side
		tick_feed(0.0)

func tick_feed(delta: float) -> void:
	if _stroke <= 0.0:
		return
	_stroke = maxf(0.0, _stroke - delta)
	var travel := smoothstep(0.0, FEED_DURATION, _stroke)
	_feed.position.x = _feed_side * .004 * travel
	_feed.position.z = .008 - .012 * travel

func set_fire_fx_visible(active: bool) -> void:
	_ports.visible = active
	_stroke = 0.0
	_refresh_feed()

func case_port(side: float) -> Vector3:
	var port := AsterTurretMeshes.thresher_cheek(_reinforced)
	# Half-width of the casing plus the bevel and launch clearance.
	port.x = (port.x + .040) * side
	return port

func update_rank(path: int, rank: float, limit: int) -> void:
	if path == DRONE_DOCK:
		_dock_arm.visible = rank > 0.0
		_dock.scale = Vector3.ONE * lerpf(1.0, 1.32, rank / limit)
		return
	var installed := clampi(floori(rank), 0, limit)
	if path == Path.RATE and _reinforced != (installed >= 3):
		_reinforced = installed >= 3
		_ports.mesh = AsterTurretMeshes.thresher_ports(_reinforced)
	elif path == Path.CAPACITY:
		# The third bin projects an extra 19.4 cm behind the head.
		_mounted_box.position = EXTENDED_BOX if installed >= 3 else STOCK_BOX
	var stages: Array = _ranked[path]
	for index in range(stages.size()):
		for piece: MeshInstance3D in stages[index]:
			piece.visible = index < installed
