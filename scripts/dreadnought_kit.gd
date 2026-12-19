class_name AsterDreadnoughtKit
extends RefCounted

const MODEL := preload("res://assets/art/models/turrets/dreadnought_t5.glb")
const Path = AsterTurretTuning.SupportPath
const BRANCHES := {"Salvos": Path.RELOAD, "Range": Path.RANGE, "Radius": Path.BLAST_RADIUS}

var fixed_recoil: MeshInstance3D
var _upgrades: Dictionary[int, Dictionary] = {}
var _warning: MeshInstance3D

func setup(ring: Node3D, head: Node3D, elevation: Node3D, recoil: Node3D) -> void:
	var parents := {"Ring": ring, "Head": head, "Elevation": elevation, "Recoil": recoil, "Warning": head}
	for path: int in BRANCHES.values():
		_upgrades[path] = {}
	var model := MODEL.instantiate()
	for piece: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var part := String(piece.name)
		if part.begins_with("Damage"):
			continue
		AsterTurretMeshes.apply_fortress_finish(piece.mesh as ArrayMesh)
		for mount: String in parents:
			if part.ends_with(mount):
				piece.owner = null
				piece.reparent(parents[mount], false)
				if part == "FixedRecoil":
					fixed_recoil = piece
				elif mount == "Warning":
					_warning = piece
				break
		for branch: String in BRANCHES:
			if part.begins_with(branch):
				_upgrades[BRANCHES[branch]][piece] = part.substr(branch.length(), 2).to_int()
				break
	model.free()

func update_rank(path: int, rank: int) -> void:
	var stages := _upgrades[path]
	for piece: MeshInstance3D in stages:
		piece.visible = rank >= stages[piece]

func set_warning(active: bool) -> void:
	_warning.material_override = AsterArt.material(AsterArt.RED, true) if active else null
