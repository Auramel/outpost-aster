extends RefCounted
## Local coordinates, +Z faces the inspector, +Y points up. Parts, not billboards.
const Layout = preload("res://scripts/stamp_layout.gd")
const Atlas = preload("res://assets/art/markings/imprint.png")
const Metal = preload("res://scripts/nameplate.gdshader")
const SERIES := {"thresher": 31, "stinger": 42, "dragonfly": 53, "bulba": 64, "dreadnought": 75, "hmg": 86}
const TILE := Vector2(480, 264)
const NAME := &"FactoryMark"
static var _steel: ShaderMaterial
static var _plates: Dictionary[String, ArrayMesh] = {}

static func serial(key: String, slot: int) -> String:
	# Slot 0 is a demonstrator. Production runs occupy disjoint 10,000-number bands.
	assert(slot >= 0 and slot < 100)
	return "%06d" % (int(SERIES[key]) * 10000 + 137 + slot * 73)

static func _origin(key: String) -> Vector2:
	var i := Layout.STAMPS.keys().find(key)
	assert(i >= 0)
	return Vector2(16 + i % 4 * 512, 16 + floori(i / 4.0) * 320)

static func _mount(parent: Node3D, key: String, mesh: ArrayMesh, center: Vector3,
		normal: Vector3, up: Vector3, width: float, distance: float) -> MeshInstance3D:
	var mark := MeshInstance3D.new()
	mark.name = NAME
	mark.set_meta(&"product_key", key)
	mark.mesh = mesh
	var front := normal.normalized()
	var right := up.cross(front).normalized()
	mark.transform = Transform3D(Basis(right, front.cross(right), front).scaled(Vector3.ONE * width), center)
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark.visibility_range_end = distance
	if parent is VisualInstance3D:
		mark.layers = parent.layers
	parent.add_child(mark)
	return mark

static func plate(parent: Node3D, key: String, slot: int, center: Vector3, normal: Vector3,
		up: Vector3, width: float, distance := 32.0) -> MeshInstance3D:
	var number := serial(key, slot)
	if not _plates.has(number):
		_plates[number] = _machine(key, number)
	var mark := _mount(parent, key, _plates[number], center, normal, up, width, distance)
	mark.set_meta(&"serial", number)
	mark.set_meta(&"slot", slot)
	return mark

static func _point(st: SurfaceTool, p: Vector3, normal: Vector3, uv: Vector2, part: float) -> void:
	st.set_normal(normal)
	st.set_tangent(Plane(Vector3.RIGHT, -1.0))
	st.set_color(Color(part, 0, 0))
	st.set_uv(uv / 2048.0)
	st.set_uv2(Vector2(p.x, p.y))
	st.add_vertex(p)

static func _face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, part: float) -> void:
	var n := (c - a).cross(b - a).normalized()
	for pos: Vector3 in [a, b, c, a, c, d]:
		_point(st, pos, n, Vector2.ZERO, part)

static func _rect(st: SurfaceTool, source: Vector2, rect: Rect2) -> void:
	var lo := rect.position
	var hi := rect.end
	var tr := Vector2(hi.x, lo.y)
	var bl := Vector2(lo.x, hi.y)
	for corner: Vector2 in [lo, tr, hi, lo, hi, bl]:
		var p := (corner - TILE * .5) / TILE.x
		_point(st, Vector3(p.x, -p.y, .029), Vector3.BACK, source + corner - lo, 1.)

static func _machine(key: String, number: String) -> ArrayMesh:
	if not _steel:
		_steel = ShaderMaterial.new()
		_steel.shader = Metal
		_steel.set_shader_parameter("atlas", Atlas)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_steel)
	var source := _origin(key)
	# Cut a single strip out of the face for six UV cells. All digits share a
	# single texture and coplanar vertices, with no second layer behind them.
	for rect: Rect2 in [Rect2(0,0,480,180), Rect2(0,180,160,50), Rect2(340,180,140,50), Rect2(0,230,480,34)]:
		_rect(st, source + rect.position, rect)
	for i in 6:
		_rect(st, Vector2(27 + int(number[i])*64, 1630), Rect2(160+i*30,180,30,50))
	# Rolled rim and four recessed fasteners, in the same draw as the face.
	var last: Array[Vector3] = []
	for section: Vector2 in [Vector2(0,.029),Vector2(.009,.021),Vector2(.009,0)]:
		var x := .5 + section.x
		var y := .275 + section.x
		var ring: Array[Vector3] = [Vector3(-x,y,section.y),Vector3(x,y,section.y),
			Vector3(x,-y,section.y),Vector3(-x,-y,section.y)]
		if not last.is_empty():
			for j in 4:
				var k := (j + 1) % 4
				_face(st, last[j],ring[j],ring[k],last[k],0.)
		last = ring
	for x: float in [-.443,.443]:
		for y: float in [-.212,.212]:
			var center := Vector3(x,y,0.)
			for j in 12:
				var u := Vector3.RIGHT.rotated(Vector3.BACK, -TAU*j/12.)
				var v := Vector3.RIGHT.rotated(Vector3.BACK, -TAU*(j+1)/12.)
				var base := center + Vector3.BACK * .029
				var cap := center + Vector3.BACK * .036
				_face(st, cap + .019*u,base + .033*u,base + .033*v,cap + .019*v,.42)
				for p: Vector3 in [cap, cap + .019*u, cap + .019*v]:
					_point(st, p, Vector3.BACK, Vector2.ZERO,.62)
	st.index()
	return st.commit()

const Cut = preload("res://scripts/engraving.gdshader")
static var _etch: ShaderMaterial
static var _cuts: Dictionary[String, ArrayMesh] = {}

static func _film() -> SurfaceTool:
	if not _etch:
		_etch = ShaderMaterial.new()
		_etch.shader = Cut
		_etch.set_shader_parameter("atlas", Atlas)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_etch)
	return st

static func _ink(st: SurfaceTool, origin: Vector2, uv: Vector2, p: Vector3, n: Vector3, t: Vector3) -> void:
	st.set_normal(n)
	st.set_tangent(Plane(t, -1.))
	st.set_uv((origin + uv*TILE)/2048.)
	st.set_uv2(uv)
	st.add_vertex(p)

# Flat etch or paint rolled around a saddle. Normal and tangent rotate with the stripe.
static func _stamp(parent: Node3D, key: String, center: Vector3, normal: Vector3,
		size: Vector2, pale: bool, radius := 0.0, up := Vector3.UP) -> MeshInstance3D:
	if not _cuts.has(key):
		var st := _film()
		st.set_color(Color(1. if pale else 0., 1. if radius > 0 else 0., 0.))
		var source := _origin(key)
		var count := 12 if radius > 0 else 1
		var r := radius / size.x
		for i in count:
			for corner in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ZERO, Vector2.ONE, Vector2.DOWN]:
				var uv := Vector2((i+corner.x)/count, corner.y)
				var p := Vector3(uv.x - .5,(.5 - uv.y)*size.y/size.x,0)
				var angle := p.x/r if r > 0 else 0.
				if r > 0.:
					p.x = r*sin(angle)
					p.z = r*(cos(angle)-1.)
				_ink(st, source, uv, p, Vector3(sin(angle),0,cos(angle)), Vector3(cos(angle),0,-sin(angle)))
		st.index()
		_cuts[key] = st.commit()
	return _mount(parent,key,_cuts[key],center,normal,up,size.x,9.)

# One shared surface on the mine mesh. Polar coordinates track the sloping
# mat between the bolts and the luminous ring, including the 24-sided profile.
static func mine(mesh: ArrayMesh) -> ArrayMesh:
	var st := _film()
	st.set_color(Color(0.,1.,0.))
	var source := _origin("mine")
	for i in 16:
		for corner in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ZERO, Vector2.ONE, Vector2.DOWN]:
			var uv := Vector2((i + corner.x)/16., corner.y)
			var angle := PI/8. + (uv.x - .5)*.56
			var radial := Vector3(sin(angle),0,cos(angle))
			var r := lerpf(.250,.310,uv.y)
			var side := TAU/24.
			var inset := cos(side*.5)/cos(fposmod(angle,side)-side*.5)
			var point := radial * (r*inset) + Vector3.UP*(.121 - (r-.24)*.0625)
			_ink(st,source,uv,point,(Vector3.UP+radial*.0625).normalized(),Vector3(cos(angle),0,-sin(angle)))
	st.index()
	st.commit(mesh)
	mesh.set_meta(&"product_key","mine")
	return mesh

# A narrow machined land for the new engraving. The underside sits inside
# the housing. The shoulder joins it to the rolled edge without an air gap.
static func _land(parent: Node3D, key: String, center: Vector3, size: Vector2, depth: float, normal := Vector3.BACK) -> MeshInstance3D:
	if not _cuts.has(key):
		if not _steel:
			_steel = ShaderMaterial.new()
			_steel.shader = Metal
			_steel.set_shader_parameter("atlas", Atlas)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(_steel)
		var lo := _origin(key)
		var half := Vector2(.5,.5*size.y/size.x)
		var corners := [Vector2(-1,1),Vector2.ONE,Vector2(1,-1),-Vector2.ONE]
		for index in [0,1,2,0,2,3]:
			var v: Vector2 = corners[index]
			var uv := lo + (v * Vector2(1,-1) + Vector2.ONE) * TILE * .5
			_point(st,Vector3(v.x*half.x,v.y*half.y,0),Vector3.BACK,uv,1.)
		var rise := depth/size.x
		for i in 4:
			var a: Vector2 = corners[i]
			var b: Vector2 = corners[(i+1)%4]
			var front := Vector3(a.x*half.x,a.y*half.y,0.)
			var end := Vector3(b.x*half.x,b.y*half.y,0.)
			var rim := front + Vector3(.012*a.x,.012*a.y,-.014)
			var stop := end + Vector3(.012*b.x,.012*b.y,-.014)
			_face(st,front,rim,stop,end,0.)
			_face(st,rim,rim+Vector3.FORWARD*rise,stop+Vector3.FORWARD*rise,stop,.42)
		st.index()
		_cuts[key] = st.commit()
	return _mount(parent,key,_cuts[key],center,normal,Vector3.UP,size.x,9.)

static func rifle(receiver: MeshInstance3D) -> void:
	# The rear bevel above the fixed receiver is clear of the tallest sight
	# and the recoil sleeve. Orient the cut across the shoulder towards the eye.
	_land(receiver,"rifle",Vector3(.282,.0828,.001),Vector2(.043,.027),.016,Vector3(.42,1.,0.))

# Measurements refer to the unscaled GLB nodes. The front caps of the
# grenade saddles are only a few mm tall, immediately above the indicators.
static func weapon(model: Node3D, key: String) -> void:
	var body := model.find_child("Blade" if key == "knife" else "Body", true, false) as MeshInstance3D
	match key:
		"rifle": rifle(body)
		"sniper": _stamp(body,key,Vector3(.2585,.045,.03720),Vector3.BACK,Vector2(.086,.033),false)
		"shotgun": _stamp(body,key,Vector3(.213,.0615,.03256),Vector3.BACK,Vector2(.048,.019),true)
		"launcher": _stamp(body,key,Vector3(.1,-.0165,.04022),Vector3.BACK,Vector2(.050,.019),true)
		"lmg": _stamp(body,key,Vector3(-.197,.0065,.03145),Vector3.BACK,Vector2(.059,.025),true)
		"knife": _stamp(body,key,Vector3(-.104,-.007,.00640),Vector3.BACK,Vector2(.044,.018),false)
		"frag": _stamp(body,key,Vector3(0,-.00623,.03551),Vector3.BACK,Vector2(.013,.0057),true,.099)
		"pulse": _stamp(body,key,Vector3(0,-.00165,.03006),Vector3.BACK,Vector2(.0122,.0052),true,.098)

static func repair(body: MeshInstance3D) -> void:
	_stamp(body,"repair",Vector3(-.10488,.0489,.022),Vector3.LEFT,Vector2(.096,.040),true)

static func helmet(rig: Skeleton3D) -> void:
	var mount := BoneAttachment3D.new()
	mount.name = "Nape"
	rig.add_child(mount)
	mount.bone_name = "Head"
	var bind := Node3D.new()
	mount.add_child(bind)
	bind.transform = rig.get_bone_global_rest(rig.find_bone("Head")).affine_inverse()
	_land(bind,"operator",Vector3(0,1.752,.1183),Vector2(.055,.025),.008)
