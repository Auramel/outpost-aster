class_name AsterStingerKit
extends RefCounted

const KIND := AsterTurretTuning.Type.STINGER
const Stinger = AsterTurretTuning.StingerPath
const Path = AsterTurretTuning.Path
const BRANCHES := ["penetration", "range", "ammo", "base"]

var fixed_carriage: MeshInstance3D
var _upgrades: Dictionary[MeshInstance3D, Vector2i] = {}
var _cassettes: Array[MeshInstance3D] = []

func setup(base: Node3D, head: Node3D, elevation: Node3D, carriage: Node3D, magazine: Node3D) -> void:
	var parents := {"base": base, "head": head, "elevation": elevation, "carriage": carriage, "magazine": magazine}
	_cassettes.resize(2)
	for part: StringName in AsterTurretMeshes.stinger_parts():
		if part == &"fixed_base" or part == &"fixed_head":
			continue
		var tokens := String(part).split("_")
		match tokens[0]:
			"fixed":
				var piece := AsterTurretMeshes.attach(parents[tokens[1]], KIND, part)
				if part == &"fixed_carriage":
					fixed_carriage = piece
			"up":
				var branch := BRANCHES.find(tokens[1])
				if branch < 0:
					continue
				var piece := AsterTurretMeshes.attach(parents[tokens[3]], KIND, part)
				_upgrades[piece] = Vector2i(branch, tokens[2].to_int())
			"rank":
				_cassettes[tokens[2].to_int()] = AsterTurretMeshes.attach(magazine, KIND, part)

func update_ranks(tuning: AsterTurretTuning) -> void:
	var levels: Array[int] = []
	var total := 0
	for path in range(Stinger.size()):
		var level := tuning.upgrade_level(path)
		levels.append(level)
		total += level
	levels.append(floori(float(total) / Stinger.size()))
	for piece: MeshInstance3D in _upgrades:
		var gate := _upgrades[piece]
		piece.visible = levels[gate.x] >= gate.y
	var ap := tuning.upgrade_level(Path.SPECIAL_AMMO)
	for rank in range(_cassettes.size()):
		_cassettes[rank].visible = rank == ap
