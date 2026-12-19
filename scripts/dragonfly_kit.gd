class_name AsterDragonflyKit
extends RefCounted

const KIND := AsterTurretTuning.Type.DRAGONFLY
const Ports = preload("res://assets/fx02/kit/ports.gd")
const Path = AsterTurretTuning.Path
const BRANCHES := {
	"rate": Path.RATE,
	"range": Path.RANGE,
	"ammo": Path.CAPACITY,
	"stability": Path.STABILITY,
}

var fixed_left: MeshInstance3D
var fixed_right: MeshInstance3D
var _ports: Array[MeshInstance3D] = []
var _upgrades: Dictionary[int, Dictionary] = {}
var _cassettes: Array[MeshInstance3D] = []
var _muzzles: Array[Marker3D] = []

func setup(base: Node3D, head: Node3D, carriage: Node3D) -> void:
	var left := Node3D.new()
	left.name = "GondolaLeft"
	carriage.add_child(left)
	var right := Node3D.new()
	right.name = "GondolaRight"
	carriage.add_child(right)
	var magazine := Node3D.new()
	magazine.name = "Magazine"
	head.add_child(magazine)
	var parents := {"base": base, "head": head, "left": left, "right": right, "magazine": magazine}
	for path: int in BRANCHES.values():
		_upgrades[path] = {}
	_cassettes.resize(2)
	for part: StringName in AsterTurretMeshes.dragonfly_parts():
		if part == &"fixed_base" or part == &"fixed_head":
			continue
		var tokens := String(part).split("_")
		match tokens[0]:
			"fixed":
				var piece := AsterTurretMeshes.attach(parents[tokens[1]], KIND, part)
				if part == &"fixed_left":
					fixed_left = piece
				elif part == &"fixed_right":
					fixed_right = piece
			"up":
				if not BRANCHES.has(tokens[1]):
					continue
				var path: int = BRANCHES[tokens[1]]
				var piece := AsterTurretMeshes.attach(parents[tokens[3]], KIND, part)
				_upgrades[path][piece] = tokens[2].to_int()
			"rank":
				_cassettes[tokens[2].to_int()] = AsterTurretMeshes.attach(magazine, KIND, part)
	_ports.append(Ports.mount(fixed_left, -1.0))
	_ports.append(Ports.mount(fixed_right, 1.0))
	for side: String in ["left", "right"]:
		for row: String in ["lower", "upper"]:
			var marker := Marker3D.new()
			marker.name = "muzzle_%s_%s" % [side, row]
			marker.position = AsterTurretMeshes.dragonfly_muzzle(marker.name)
			parents[side].add_child(marker)
			_muzzles.append(marker)

func set_fire_fx_visible(active: bool) -> void:
	for panel in _ports:
		panel.visible = active

func case_port(side: float) -> Transform3D:
	var piece := fixed_left if side < 0.0 else fixed_right
	return piece.global_transform.translated_local(Ports.exit_position(side))

func muzzle(side: float, upper: bool) -> Marker3D:
	var first := 0 if side < 0.0 else 2
	return _muzzles[first + int(upper)]

func update_rank(path: int, rank: int) -> void:
	if path == Path.SPECIAL_AMMO:
		for index in range(_cassettes.size()):
			_cassettes[index].visible = index == rank
		return
	var stages := _upgrades[path]
	for piece: MeshInstance3D in stages:
		piece.visible = rank >= stages[piece]
