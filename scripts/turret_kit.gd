class_name AsterTurretKit
extends RefCounted

const DRONE_DOCK := -1
const DRONE_PAD := Vector3(0.74, 0.46, -1.04)
const KIND := AsterTurretTuning.Type.THRESHER
const Path = AsterTurretTuning.Path
const PAYLOAD_MARKS := ["", "INC", "AP", "FRAG", "CLST"]

var _parts: Dictionary = {}
var _ranked: Dictionary[int, Array] = {}
var _mounted_box: MeshInstance3D
var _ammo_boxes: Array[Node3D] = []
var _capacity_rank := 0.0
var _round_layers: Array[Node3D] = []

func setup(head: Node3D, mount: Node3D, base: MeshInstance3D, hull: MeshInstance3D,
		cradle: MeshInstance3D, barrels: Array[MeshInstance3D]) -> void:
	var sight := AsterTurretMeshes.attach(head, KIND, &"thresher_sight")
	var saddle := AsterTurretMeshes.attach(head, KIND, &"thresher_feed")
	_ranked[Path.RATE] = [hull]
	_ranked[Path.DAMAGE] = [cradle, barrels[0], barrels[1]]
	_ranked[Path.RANGE] = [sight]
	_ranked[Path.CAPACITY] = [saddle]
	_ranked[Path.STABILITY] = [base]

	var service_hatch := _part(Path.RATE, head, Vector3(0, 0.435, 0.602))
	AsterTurretMeshes.attach(service_hatch, KIND, &"thresher_dock", Vector3.ZERO, Vector3(1.38, 1.0, 0.70))
	_mounted_box = AsterTurretMeshes.attach(head, KIND, &"thresher_cartridge", Vector3(0, -0.058, 0.545))
	_add_round_layers(_mounted_box)

	var storage_rack := _part(Path.CAPACITY, head)
	storage_rack.show()
	for side: float in [-1, 1]:
		var storage := Node3D.new()
		storage_rack.add_child(storage)
		_ammo_boxes.append(storage)
		var shield := &"thresher_drum_left" if side < 0.0 else &"thresher_drum_right"
		AsterTurretMeshes.attach(storage, KIND, shield)
		var crate := AsterTurretMeshes.attach(storage, KIND, &"thresher_cartridge",
			Vector3(side * 0.43, -0.147, 0.66), Vector3(0.75, 0.78, 0.81))
		_add_round_layers(crate)

	var dock := _part(DRONE_DOCK, mount, DRONE_PAD)
	AsterTurretMeshes.attach(dock, KIND, &"thresher_dock")
	set_loaded(true, 1.0)

func _part(path: int, parent: Node3D, position := Vector3.ZERO) -> Node3D:
	var module := Node3D.new()
	module.position = position
	module.hide()
	parent.add_child(module)
	_parts[path] = module
	return module

func _add_round_layers(crate: Node3D) -> void:
	var layers := Node3D.new()
	crate.add_child(layers)
	_round_layers.append(layers)
	for level in range(5):
		AsterModels.attach(layers, &"turret_ammo_layer", Vector3(0, -0.090 + 0.044 * level, 0), Vector3.ONE, false)

func mark_special_ammo(payload: AsterTurretTuning.Payload, progress: float) -> void:
	for layers in _round_layers:
		var crate: Node3D = layers.get_parent()
		var cap := crate.get_node_or_null("thresher_payload") as MeshInstance3D
		if cap == null:
			cap = AsterTurretMeshes.attach(crate, KIND, &"thresher_payload")
		AsterTuning.reveal_piece(cap, progress)
		mark_cartridge(crate, payload, progress)

static func mark_cartridge(crate: Node3D, payload: AsterTurretTuning.Payload, progress: float) -> void:
	var label := crate.get_node_or_null(^"AmmoMark") as Label3D
	if label == null:
		label = AsterArt.lettering(crate, PAYLOAD_MARKS[payload], Vector3(0, 0.062, 0.280), 32, AsterTurretTuning.PAYLOAD_COLORS[payload])
		label.name = "AmmoMark"
		label.pixel_size = 0.0019
		label.outline_size = 3
		label.outline_modulate = Color("#15171a")
	label.modulate.a = clampf(progress, 0.0, 1.0)

func set_loaded(loaded: bool, fraction: float) -> void:
	_mounted_box.visible = loaded
	for index in range(_ammo_boxes.size()):
		var progress := clampf(_capacity_rank - index * 2.0, 0.0, 1.0) if loaded else 0.0
		AsterTuning.reveal_piece(_ammo_boxes[index], progress)
	var level := ceili(fraction * 5.0)
	for layers in _round_layers:
		for index in range(layers.get_child_count()):
			layers.get_child(index).visible = index < level

func update_rank(path: int, rank: float, limit: int) -> void:
	var installed := clampi(floori(rank), 0, limit)
	if path in _ranked:
		for piece: MeshInstance3D in _ranked[path]:
			AsterTurretMeshes.set_rank(piece, KIND, installed)
	match path:
		Path.RATE:
			var hatch: Node3D = _parts[Path.RATE]
			hatch.visible = rank > 0.0
			var opening := lerpf(0.22, 1.0, smoothstep(0.0, 1.0, rank))
			hatch.scale = Vector3(1.0, opening, 1.0) * lerpf(0.94, 1.06, rank / limit)
		Path.CAPACITY:
			_capacity_rank = rank
		DRONE_DOCK:
			var dock: Node3D = _parts[DRONE_DOCK]
			dock.visible = rank > 0.0
			dock.scale = Vector3.ONE * lerpf(1.0, 1.32, rank / limit)
