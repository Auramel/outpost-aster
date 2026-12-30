class_name AsterCanyonEntry
extends RefCounted

const SOURCE_AXIS := -8.0
const SOURCE_SILL := 0.103
const LEAVES := preload("res://assets/art/models/red_canyon/gate_leaves.glb")

static var _panels: Dictionary[StringName, Mesh] = {}

static func anchor(is_outer: bool) -> Vector3:
	return AsterRedCanyon.authored(_source_anchor(is_outer))

static func _source_anchor(is_outer: bool) -> Vector3:
	return Vector3(SOURCE_AXIS, SOURCE_SILL, 22.16 if is_outer else 15.20)

static func panel(parent: Node3D, side: float, is_outer: bool) -> MeshInstance3D:
	if _panels.is_empty():
		var pack := LEAVES.instantiate()
		for child in pack.get_children():
			var source := child as MeshInstance3D
			if source != null:
				_panels[source.name] = source.mesh
		pack.free()
	var key := StringName("Entry%s_%s" % ["Outer" if is_outer else "Inner", "L" if side < 0 else "R"])
	var attached := MeshInstance3D.new()
	attached.name = key
	attached.mesh = _panels[key]
	attached.scale = Vector3.ONE * AsterRedCanyon.SOURCE_SCALE
	attached.position = -_source_anchor(is_outer) * AsterRedCanyon.SOURCE_SCALE
	parent.add_child(attached)
	AsterCanyonFortress.Finish.apply(attached)
	return attached
