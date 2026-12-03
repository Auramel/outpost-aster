class_name AsterTurretKit
extends RefCounted

const DRONE_DOCK := -1
const DRONE_PAD := Vector3(0.74, 0.46, -1.04)
const KIND := AsterTurretTuning.Type.THRESHER
const Path = AsterTurretTuning.Path
const BRANCHES := ["rate", "damage", "range", "ammo", "stability", "incendiary"]
const CARRIAGE_CLEARANCE := 0.1705

var _ranked: Dictionary[int, Array] = {}
var _dock: MeshInstance3D
var _mounted_box := Node3D.new()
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
		var rank := tokens[2].to_int()
		var piece := AsterTurretMeshes.attach(parents[tokens[3]], KIND, part)
		piece.hide()
		_ranked[path][rank - 1].append(piece)

	_mounted_box.position = Vector3(0, -0.085, 0.61)
	head.add_child(_mounted_box)
	var layers := Node3D.new()
	_mounted_box.add_child(layers)
	_round_layers.append(layers)
	for level in range(5):
		AsterModels.attach(layers, &"turret_ammo_layer", Vector3(0, -0.047 + 0.016 * level, 0),
			Vector3(0.36, 0.36, 0.16), false)

	_dock = AsterTurretMeshes.attach(mount, KIND, &"thresher_dock", DRONE_PAD)
	_dock.hide()
	set_loaded(true, 1.0)

func set_loaded(loaded: bool, fraction: float) -> void:
	_mounted_box.visible = loaded
	var layers := _round_layers[0]
	var level := ceili(fraction * 5.0)
	for index in range(layers.get_child_count()):
		layers.get_child(index).visible = index < level

func set_pitch(pitch: float) -> void:
	for piece: MeshInstance3D in _ranked[Path.DAMAGE][2]:
		piece.position.z = -CARRIAGE_CLEARANCE * maxf(0.0, sin(pitch))

func update_rank(path: int, rank: float, limit: int) -> void:
	if path == DRONE_DOCK:
		_dock.visible = rank > 0.0
		_dock.scale = Vector3.ONE * lerpf(1.0, 1.32, rank / limit)
		return
	var installed := clampi(floori(rank), 0, limit)
	var stages: Array = _ranked[path]
	for index in range(stages.size()):
		for piece: MeshInstance3D in stages[index]:
			piece.visible = index < installed
