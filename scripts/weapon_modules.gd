extends RefCounted
## Assemble the same factory equipment in hand, on the wall and in catalog views.

const Catalog := preload("res://scripts/weapon_tuning.gd")
const SCENE := "res://assets/art/models/arsenal/operator_tuning.glb"
const SUPPORTED := [&"sniper", &"launcher", &"lmg", &"shotgun"]
# In AsterRifleTuning.Path order with the area branch added by weapon_tuning.gd.
const BRANCHES := ["Rate", "Damage", "Accuracy", "Recoil", "Penetration", "Magazine", "Reserve", "Range", "Radius"]

static var _meshes: Dictionary[StringName, Mesh] = {}

static func sync(model: Node3D, id: StringName) -> void:
	if not model or id not in SUPPORTED or model.has_meta(&"factory_modules"):
		return
	if _meshes.is_empty():
		var art := (load(SCENE) as PackedScene).instantiate()
		for item: MeshInstance3D in art.find_children("*", "MeshInstance3D", true, false):
			var fields := String(item.name).split("_")
			var weapon := Catalog.IDS.find(StringName(fields[0]))
			var path := BRANCHES.find(fields[1])
			if fields[2].trim_prefix("R").to_int() <= Catalog.model_rank(weapon, path):
				_meshes[item.name] = item.mesh
		art.free()
	var kind := Catalog.IDS.find(id)
	for path in BRANCHES.size():
		for i in Catalog.model_rank(kind, path):
			_mount(model, id, path, i + 1)
	model.set_meta(&"factory_modules", true)

static func _mount(model: Node3D, id: StringName, path: int, rank: int) -> void:
	# The DK-12 extension sits on the fixed tube. The two detachable cassettes
	# carry their own bottom plates through the existing reload animation.
	var moving := path == AsterRifleTuning.Path.MAGAZINE and id in [&"sniper", &"lmg"]
	var anchor := model.find_child("Magazine" if moving else "Body", true, false) as MeshInstance3D
	var piece := MeshInstance3D.new()
	piece.name = "%s_%s_R%d" % [id, BRANCHES[path], rank]
	piece.mesh = _meshes[piece.name]
	piece.layers = anchor.layers
	piece.cast_shadow = anchor.cast_shadow
	anchor.add_child(piece)
