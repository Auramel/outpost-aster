extends RefCounted

# Pairs of upright centres measured on the upper rails in fortress_static.glb.
const ANCHORS := {
	"ClinicRoofScreen": [Vector3(-13.44, 14.78, -4.06), Vector3(-13.44, 14.78, 2.90)],
	"CommandRoofScreen": [Vector3(11.94, 18.66, -5.72), Vector3(14.46, 18.66, -5.75)],
}
const BOOT := Color(.045, .038, .034, .13)
const STEEL := Color(.26, .25, .21, .94)
const STRIPE := Color(.63, .28, .05, .27)
var material := ShaderMaterial.new()

func setup(fortress: Node3D) -> void:
	material.shader = preload("res://scripts/service_wire.gdshader")
	material.set_shader_parameter(&"downwind", AsterBattleDust.STORM_WIND.normalized())
	for label: String in ANCHORS:
		var frame := fortress.get_node_or_null(NodePath(label)) as MeshInstance3D
		if frame == null:
			continue
		var span: Array = ANCHORS[label]
		var piece := MeshInstance3D.new()
		piece.name = "ServiceLine"
		piece.mesh = _run(span[0], span[1])
		piece.material_override = material
		piece.extra_cull_margin = .5
		piece.visibility_range_end = 96.
		frame.add_child(piece)

func _run(a: Vector3, b: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for foot: Vector3 in [a, b]:
		var last := foot
		var previous := 0.
		# Swaged socket, sprung whip, insulated tip. All dimensions in metres.
		for section: Vector3 in [Vector3(.085, .083, .077), Vector3(.16, .077, .048),
				Vector3(.55, .044, .042), Vector3(.61, .055, .055), Vector3(.74, .049, .036),
				Vector3(.79, .04, .04), Vector3(1.05, .023, .021), Vector3(1.32, .021, .016),
				Vector3(1.60, .016, .014), Vector3(1.85, .014, .012), Vector3(1.94, .023, .019),
				Vector3(1.96, .019, .001)]:
			var end := foot + Vector3.UP * section.x
			var weight := .23 * pow(maxf(0., (section.x - .79) / 1.17), 2.)
			var color := STRIPE if section.x == .79 or section.x == 1.94 else STEEL if section.x <= .61 else BOOT
			_tube(st, last, end, section.y, section.z, color, previous, weight, foot.x + foot.z)
			last = end
			previous = weight
	for wire in 2:
		var offset := Vector3.UP * (.57 + wire * .126)
		var prev := a + offset
		var amount := 0.
		for i in range(1, 29):
			var t := float(i) / 28.
			var sag := 4. * t * (1. - t)
			var next := a.lerp(b, t) + offset - Vector3.UP * sag * (.37 - .055 * wire)
			var flex := sag * (.33 - .054 * wire)
			_tube(st, prev, next, .017, .017, BOOT, amount, flex, wire * .93)
			prev = next
			amount = flex
	st.index()
	return st.commit()

func _tube(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float,
		color: Color, w0: float, w1: float, phase: float) -> void:
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3.UP).normalized() if absf(axis.y) < .99 else Vector3.RIGHT
	st.set_color(color)
	for i in 12:
		var n0 := side.rotated(axis, TAU * i / 12.)
		var n1 := side.rotated(axis, TAU * (i+1) / 12.)
		for corner in [0, 1, 2, 0, 2, 3]:
			var n := n0 if corner < 2 else n1
			var top: bool = corner == 1 or corner == 2
			st.set_normal(n)
			st.set_uv(Vector2(w1 if top else w0, phase))
			st.add_vertex(b + n * r1 if top else a + n * r0)
