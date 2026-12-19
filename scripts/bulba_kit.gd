class_name AsterBulbaKit
extends RefCounted

const KIND := AsterTurretTuning.Type.BULBA
const Path = AsterTurretTuning.BulbaPath
const PORTS_PER_POD := 6
const BRANCHES := {
	"pause": Path.SALVO_PAUSE,
	"range": Path.RANGE,
	"ammo": Path.CAPACITY,
	"radius": Path.BLAST_RADIUS,
	"salvo": Path.SALVO_SIZE,
}

var fixed_carriage: MeshInstance3D
var _upgrades: Dictionary[int, Dictionary] = {}
var _cassettes: Array[MeshInstance3D] = []
var _muzzles: Array[Marker3D] = []

func setup(base: Node3D, head: Node3D, carriage: Node3D) -> void:
	var magazine := Node3D.new()
	magazine.name = "Magazine"
	head.add_child(magazine)
	var parents := {"base": base, "head": head, "carriage": carriage, "magazine": magazine}
	for path: int in BRANCHES.values():
		_upgrades[path] = {}
	_cassettes.resize(2)
	for part: StringName in AsterTurretMeshes.bulba_parts():
		if part == &"fixed_base" or part == &"fixed_head":
			continue
		var tokens := String(part).split("_")
		match tokens[0]:
			"fixed":
				var piece := AsterTurretMeshes.attach(parents[tokens[1]], KIND, part)
				if part == &"fixed_carriage":
					fixed_carriage = piece
			"up":
				if not BRANCHES.has(tokens[1]):
					continue
				var path: int = BRANCHES[tokens[1]]
				var piece := AsterTurretMeshes.attach(parents[tokens[3]], KIND, part)
				_upgrades[path][piece] = tokens[2].to_int()
			"rank":
				_cassettes[tokens[2].to_int()] = AsterTurretMeshes.attach(magazine, KIND, part)
	for index in range(2 * PORTS_PER_POD):
		var marker := Marker3D.new()
		marker.name = "muzzle_%d" % index
		marker.position = AsterTurretMeshes.bulba_marker(marker.name)
		carriage.add_child(marker)
		_muzzles.append(marker)

func muzzle(side: float, cell: int) -> Marker3D:
	return _muzzles[2 * cell + int(side < 0.0)]

func update_rank(path: int, rank: int) -> void:
	if path == Path.SPECIAL_AMMO:
		for index in range(_cassettes.size()):
			_cassettes[index].visible = index == rank
		return
	var stages := _upgrades[path]
	for piece: MeshInstance3D in stages:
		piece.visible = rank >= stages[piece]
