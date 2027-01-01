extends RefCounted
## Small hard-surface fittings baked into one indexed, vertex-painted mesh.
static var _finish: ShaderMaterial
var _tool := SurfaceTool.new()

func _init() -> void:
	_tool.begin(Mesh.PRIMITIVE_TRIANGLES)

func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	_tool.set_color(color)
	_tool.set_normal((c - a).cross(b - a).normalized())
	for v in [a, b, c, a, c, d]:
		_tool.add_vertex(v)

func band(at: Vector3, bottom: Vector2, top: Vector2, paint: Color, sides := 24, stripe := false) -> void:
	var last := Vector3.RIGHT
	for i in sides:
		var step := Vector3.RIGHT.rotated(Vector3.UP, (i + 1.) * TAU / sides)
		var color := Color("342e26") if stripe and i % 4 < 2 else paint
		quad(at + last * bottom.x + Vector3.UP * bottom.y, at + last * top.x + Vector3.UP * top.y,
			at + step * top.x + Vector3.UP * top.y, at + step * bottom.x + Vector3.UP * bottom.y, color)
		last = step

func finish() -> ArrayMesh:
	_tool.index()
	if not _finish:
		_finish = ShaderMaterial.new()
		_finish.shader = preload("res://scripts/hardware_finish.gdshader")
	_tool.set_material(_finish)
	return _tool.commit()

var pose := Transform3D.IDENTITY
# Inset hardware normally faces outward. Freestanding panels can be seen
# from behind and need a cap on the mounting side too.
var close_back := false

func plate(center: Vector3, size: Vector3, paint: Color, chamfer := .045, tilt := 0.) -> void:
	var local := pose * Transform3D(Basis(Vector3.BACK, tilt), center)
	var x := size.x * .5
	var y := size.y * .5
	var z := size.z * .5
	var cut := minf(chamfer, minf(x,y) * .68)
	var bevel := minf(cut * .34, z * .68)
	var outer := [Vector2(-x, cut-y), Vector2(-x, y-cut), Vector2(cut-x,y), Vector2(x-cut,y),
		Vector2(x,y-cut), Vector2(x,cut-y), Vector2(x-cut,-y), Vector2(cut-x,-y)]
	var back := PackedVector3Array()
	var rim := PackedVector3Array()
	var face := PackedVector3Array()
	for v: Vector2 in outer:
		back.append(local * Vector3(v.x, v.y, -z))
		rim.append(local * Vector3(v.x, v.y, z-bevel))
		face.append(local * Vector3(v.x - signf(v.x)*bevel, v.y - signf(v.y)*bevel, z))
	for i in 8:
		var j := (i+1) % 8
		quad(back[i],back[j],rim[j],rim[i],paint.darkened(.29))
		quad(rim[i],rim[j],face[j],face[i],paint.lightened(.17))
	quad(face[0],face[1],face[2],face[3],paint)
	quad(face[0],face[3],face[4],face[5],paint)
	quad(face[0],face[5],face[6],face[7],paint)
	if close_back:
		quad(back[3],back[2],back[1],back[0],paint)
		quad(back[5],back[4],back[3],back[0],paint)
		quad(back[7],back[6],back[5],back[0],paint)
