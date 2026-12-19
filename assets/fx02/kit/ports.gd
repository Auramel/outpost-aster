## Visual cheek inserts for dragonfly_strekoza.glb, local to fixed_left/fixed_right.
## Profile of the actual armour surface over the entire 0.19 by 0.096 panel.
extends RefCounted

const PLANE := 1.13507
const SLOPE := -.01704
const HEIGHT := .125
const REACH := 1.17
const RIM := [
	Vector2(-.030, -.094), Vector2(.030, -.094), Vector2(.048, -.076), Vector2(.048, .076),
	Vector2(.030, .094), Vector2(-.030, .094), Vector2(-.048, .076), Vector2(-.048, -.076),
]
const PROFILE := [
	Vector2(1.0, -.0009), Vector2(.95, .0045), Vector2(.89, .006),
	Vector2(.81, .006), Vector2(.75, .0020), Vector2(0, .0020),
]
static var _mesh: Array[ArrayMesh] = [null, null]

static func prepare() -> void:
	if _mesh[0] != null:
		return
	var finish := StandardMaterial3D.new()
	finish.vertex_color_use_as_albedo = true
	finish.metallic = .54
	finish.roughness = .48
	for index in 2:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)
		st.set_material(finish)
		var side := 1.0 if index else -1.0
		var colors := [Color(.035,.025,.021),Color(.19,.142,.094),Color(.085,.075,.059),
			Color(.019,.015,.013),Color(.003,.003,.004)]
		for band in colors.size():
			st.set_color(colors[band])
			for edge in RIM.size():
				var order := [0,1,2] if band == 4 else [0,1,2,2,1,3]
				if index == 1:
					order.reverse()
				for vertex in order:
					var profile: Vector2 = PROFILE[band + (vertex >> 1)]
					var uv: Vector2 = RIM[(edge + (vertex & 1)) % 8] * profile.x
					var x := PLANE + uv.y * SLOPE + profile.y
					st.add_vertex(Vector3(side * x, HEIGHT + uv.x, uv.y))
		st.generate_normals()
		st.index()
		_mesh[index] = st.commit()

static func mount(gondola_mesh: MeshInstance3D, side: float) -> MeshInstance3D:
	prepare()
	var panel := MeshInstance3D.new()
	panel.mesh = _mesh[int(side > 0.0)]
	panel.name = "Fx02Port"
	panel.layers = gondola_mesh.layers
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	panel.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	panel.visibility_range_end = 17.0
	gondola_mesh.add_child(panel)
	return panel

## A casing starts with its long axis parallel to local Z. World-space contact
## and spin are still handled by AsterBallistics. Never use as a muzzle.
static func exit_position(side: float) -> Vector3:
	return Vector3(REACH if side > 0.0 else -REACH, HEIGHT, 0)
