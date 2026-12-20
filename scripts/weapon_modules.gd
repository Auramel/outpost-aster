extends Node
## Cumulative, independently mounted weapon upgrades for the player and preview.
## A cached weapon keeps one mount across loadout and tuning changes.

const SCENE := "res://assets/art/models/arsenal/operator_tuning.glb"
const SUPPORTED := [&"sniper", &"launcher", &"lmg", &"shotgun"]
# In AsterRifleTuning.Path order with the area branch added by weapon_tuning.gd.
const BRANCHES := ["Rate", "Damage", "Accuracy", "Recoil", "Penetration", "Magazine", "Reserve", "Range", "Radius"]

static var _meshes: Dictionary[StringName, Mesh] = {}

var _tuning: AsterTuning
var _id: StringName
var _layers: Array[Array] = []

static func sync(model: Node3D, id: StringName, tuning: AsterTuning) -> void:
	if not model or id not in SUPPORTED:
		return
	var modules := model.get_node_or_null("WeaponModules")
	if not modules:
		if not tuning:
			return
		modules = new()
		modules.name = "WeaponModules"
		model.add_child(modules)
	modules.bind_tuning(id, tuning)

func bind_tuning(id: StringName, tuning: AsterTuning) -> void:
	if _tuning != tuning:
		if _tuning:
			_tuning.upgraded.disconnect(_show_rank)
		_tuning = tuning
		if _tuning:
			_tuning.upgraded.connect(_show_rank)
	_id = id
	if _layers.is_empty():
		for path in BRANCHES.size():
			_layers.append([])
	for path in BRANCHES.size():
		_show_rank(path, _tuning.upgrade_level(path) if _tuning else 0)

func _show_rank(path: int, rank: int) -> void:
	var pieces := _layers[path]
	# No tuning meshes, materials or draw calls until the first completed upgrade.
	while pieces.size() < rank:
		pieces.append(_mount(path, pieces.size() + 1))
	for i in pieces.size():
		pieces[i].visible = i < rank

func _mount(path: int, rank: int) -> MeshInstance3D:
	if _meshes.is_empty():
		var art := (load(SCENE) as PackedScene).instantiate()
		for item: MeshInstance3D in art.find_children("*", "MeshInstance3D", true, false):
			var branch := String(item.name).get_slice("_", 1)
			if StringName(String(item.name).get_slice("_", 0)) in SUPPORTED and branch not in ["Damage", "Rate"]:
				_meshes[item.name] = item.mesh
		art.free()
	# The DK-12 extension sits on the fixed tube. The two detachable cassettes
	# carry their own bottom plates through the existing reload animation.
	var moving := path == AsterRifleTuning.Path.MAGAZINE and _id in [&"sniper", &"lmg"]
	var anchor := get_parent().find_child("Magazine" if moving else "Body", true, false) as MeshInstance3D
	var piece := MeshInstance3D.new()
	piece.name = "%s_%s_R%d" % [_id, BRANCHES[path], rank]
	piece.mesh = _meshes[piece.name]
	piece.layers = anchor.layers
	piece.cast_shadow = anchor.cast_shadow
	anchor.add_child(piece)
	return piece
