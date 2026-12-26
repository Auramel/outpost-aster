extends RefCounted
## The factory equipment is integral to each GLB. Add the transparent pane once
## in model space so the hand, rack and codex share the same sight axis.

const SUPPORTED := [&"sniper", &"launcher", &"lmg", &"shotgun"]

# The supplied GLBs embed byte-identical normal, base color and ORM maps.
# Share their fixed finish only. Heat, ammunition and glass are per-instance.
static var _finish: StandardMaterial3D

static func sync(model: Node3D, id: StringName) -> void:
	if not model or (id != &"rifle" and id not in SUPPORTED):
		return
	for piece: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if not piece.mesh is ArrayMesh:
			continue
		var material := piece.mesh.surface_get_material(0) as StandardMaterial3D
		if not material or material.resource_name != "Aster_%s_black" % id:
			continue
		if not _finish:
			_finish = material
		elif _finish != material:
			piece.mesh.surface_set_material(0, _finish)
	if id not in [&"lmg", &"sniper"]:
		return
	var optic := model.get_node("Scope" if id == &"sniper" else "Optic") as MeshInstance3D
	if optic.has_node("WindowGlass"):
		return
	var center := (model.get_node("Glass") as Node3D).position
	var aim := (model.get_node("Aim") as Node3D).position
	var pane := QuadMesh.new()
	pane.size = Vector2.ONE * (.027 if id == &"sniper" else .0265)
	var coating := ShaderMaterial.new()
	coating.shader = preload("res://assets/art/models/aster-02/window.gdshader")
	pane.material = coating
	var window := MeshInstance3D.new()
	window.name = "WindowGlass"
	window.mesh = pane
	window.transform = optic.transform.affine_inverse() * Transform3D(Basis.looking_at(center - aim), center)
	window.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	window.layers = optic.layers
	optic.add_child(window)
