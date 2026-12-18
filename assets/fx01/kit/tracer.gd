## Warm tapered tracer, using the existing shot's local -Z axis.
## Reuse the game's colorized MultiMesh path and _tracer_pose().
extends RefCounted

static func build(length: float, diameter: float) -> ArrayMesh:
	assert(length > 0.0 and diameter > 0.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(mat)
	var rings: Array[Vector3] = [
		Vector3(0, .17, .96), Vector3(.09, 1, 1),
		Vector3(.34, .78, .91), Vector3(1, .018, .42)]
	# Opaque silhouette, no large additive cards stretching across the horizon.
	for j in 4:
		for i in 3:
			for corner in [0,1,2,0,2,3]:
				var ring := rings[i + int(corner >= 2)]
				var phi := PI * .5 * (j + int(corner in [1,2])) + PI * .25
				var rad := diameter * ring.y * .5
				st.set_color(Color(ring.z,ring.z,ring.z,1.0))
				st.add_vertex(Vector3(cos(phi)*rad,sin(phi)*rad,length*(ring.x-.5)))
	st.index()
	return st.commit()
