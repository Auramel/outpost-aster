extends Node3D
## Floor-mounted weapons locker in the first west bay of the R5 depot.
## The whole assembly stays between the lane stripe and the rank-five carrier.

const Catalog := preload("res://scripts/weapon_tuning.gd")
const Kind := Catalog.Kind
const POSITION := Vector3(.13, 7.116, -8.6155)
const SIZE := Vector3(1.61, 2.26, .378)
const FACE := Vector3(0, 1.26, SIZE.z)
const RANGE_END := 6.5
const STEEL := Color("#8295a1")
const GRAPHITE := Color("#374753")
const GASKET := Color("#15202b")
const ENAMEL := Color("#adc1c9")
const OCHRE := Color("#f39735")
const ICE := Color("#90eaff")
# Each weapon stands muzzle up. The sockets and heel stops follow its own silhouette.
# [asset, catalog id, axis X, heel Y, display scale, clamp offset X, clamp Y, half span]
const SLOTS := [
	["carbine", Kind.RIFLE, -.586, .765, .98, .043, 1.392, .079],
	["sniper", Kind.SNIPER, -.309, .57, .93, -.004, 1.392, .068],
	["launcher", Kind.LAUNCHER, .015, .789, .9, -.012, 1.392, .129],
	["lmg", Kind.LMG, .344, .625, .91, .041, 1.298, .053],
	["shotgun", Kind.SHOTGUN, .593, .765, .9, .027, 1.392, .086],
]

static var _cabinet: ArrayMesh
var _metal: SurfaceTool
var _light: SurfaceTool


func anchor() -> Vector3:
	return to_global(FACE)


func can_use(eye: Node3D, reach: float) -> bool:
	var origin := eye.global_position
	# Reject distant eyes before querying physics. Only the aisle side opens.
	var cutoff := reach + SIZE.length()
	if origin.distance_squared_to(anchor()) > cutoff * cutoff:
		return false
	var direction := -eye.global_basis.z
	if to_local(origin).z <= SIZE.z or direction.dot(global_basis.z) > -.22:
		return false
	var hit := AsterArt.ray(get_world_3d(), origin, origin + direction * reach, AsterArt.SOLID)
	return not hit.is_empty() and AsterArt.hit_target(hit.collider) == self


func mount(map: Node3D) -> void:
	name = "WeaponRack"
	position = POSITION
	rotation.y = PI / 2
	map.add_child(self)
	var body := AsterArt.collider(self, SIZE, Vector3(0, SIZE.y, SIZE.z) * .5, AsterArt.SOLID, self)
	body.set_meta(AsterArt.FOOTSTEP_SURFACE, &"metal")
	if not _cabinet:
		_build_frame()
	var cabinet := MeshInstance3D.new()
	cabinet.name = "Cabinet"
	cabinet.mesh = _cabinet
	cabinet.visibility_range_end = 17.
	add_child(cabinet)
	_stamp("АРСЕНАЛ", 0., 2.135, .354, .0022, Color("#ffe4b4"))
	var sign := _stamp("АРСЕНАЛ", -.811, 1.51, .201, .002, Color("#ffcf82"))
	sign.rotation = Vector3(0, -PI * .5, PI * .5)
	for slot: Array in SLOTS:
		_stow(slot[0], slot[2], slot[3], slot[4], true)
		var stamp: String = Catalog.NAMES[slot[1]]
		_stamp(stamp.to_upper(), slot[2], slot[3] - .051, .349, .00076, Color("#e3f2f8"))
	_stow("knife", -.271, .337, 1.)
	_stow("frag", .397, .337, 1.)
	_stow("pulse", .582, .337, 1.)
	# Fixed task light over the shelf. Distance fade also removes its cost in the courtyard.
	_lamp("TaskLight", Vector3(-.15, 1.66, 1.04), Color("#e0edff"), 1.4, 1.8)
	_lamp("TrayLight", Vector3(.26, .565, .715), Color("#ffdfb4"), .47, 1.28)


func _lamp(id: String, at: Vector3, tint: Color, strength: float, reach: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.name = id
	lamp.position = at
	lamp.light_color = tint
	lamp.light_energy = strength
	lamp.light_specular = .145
	lamp.omni_range = reach
	lamp.omni_attenuation = .8
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = RANGE_END - 1.
	lamp.distance_fade_length = 1.
	add_child(lamp)


func _stamp(words: String, x: float, y: float, z: float, scale_px: float, ink: Color) -> Label3D:
	var text := AsterArt.lettering(self, words, Vector3(x, y, z), 64, ink)
	text.pixel_size = scale_px
	text.outline_size = 0
	text.double_sided = false
	text.visibility_range_end = RANGE_END
	return text


func _stow(key: String, x: float, heel: float, factor: float, upright := false) -> void:
	var scene := AsterCarbineModel.SCENE
	if key != "carbine":
		scene = load("res://assets/art/models/arsenal/%s.glb" % key) as PackedScene
	var model := scene.instantiate() as Node3D
	model.name = key
	var facing := Basis(Vector3.BACK, -PI / 2) if upright else Basis.IDENTITY
	var pose := facing.scaled(Vector3.ONE * factor)
	var bounds := AABB()
	var round_mesh: MeshInstance3D
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.visibility_range_end = RANGE_END
		if part.name == &"Round":
			# The launcher comes with a separate round. Rest it in its own trough.
			round_mesh = part
			continue
		var box := Transform3D(pose, Vector3.ZERO) * (part.transform * part.get_aabb())
		bounds = bounds.merge(box) if bounds.has_volume() else box
	model.transform = Transform3D(pose, Vector3(x - bounds.get_center().x, heel - bounds.position.y, .209))
	if key == "knife":
		model.position.z = .314
	if round_mesh:
		# A smaller display round fits between the two heel stops, above the K-9.
		var cradle := Vector3(.016, .6, .206)
		var scale_basis := Basis.IDENTITY.scaled(Vector3.ONE * .69)
		var center := scale_basis * round_mesh.get_aabb().get_center()
		round_mesh.transform = model.transform.affine_inverse() * Transform3D(scale_basis, cradle - center)
	add_child(model)


func _build_frame() -> void:
	_metal = SurfaceTool.new()
	_light = SurfaceTool.new()
	_metal.begin(Mesh.PRIMITIVE_TRIANGLES)
	_light.begin(Mesh.PRIMITIVE_TRIANGLES)
	_plate(0, 1.13, .036, 1.604, 2.26, .07, GRAPHITE, .055)
	_plate(0, 1.11, .073, 1.52, 1.938, .03, ENAMEL, .036)
	for row in 19:
		_plate(0, .45 + row * .086, .09, 1.49, .009, .007, STEEL, .003)
	for s in [-1.,1.]:
		_plate(s*.765, 1.14, .195, .078, 2.19, .29, GRAPHITE, .036)
		_plate(s*.764, 1.22, .341, .06, 1.86, .026, STEEL)
		_plate(s*.764, 1.344, .357, .035, 1.14, .016, GASKET)
		_plate(s*.764, 1.484, .366, .014, .77, .006, ICE, .006, true)
		_plate(s*.801, 1.504, .201, .016, .725, .15, GASKET)
		for y in [.96,1.015,1.07,1.931,1.986,2.041]:
			_plate(s*.801, y, .201, .016, .029, .15, OCHRE)
		for y in [.34,.54,1.98]:
			_plate(s*.764, y, .36, .033, .033, .019, GASKET)
			_plate(s*.764, y, .371, .019, .019, .01, ENAMEL)
		_plate(s*.752, .178, .194, .106, .356, .36, STEEL, .035)
		_plate(s*.752, .195, .368, .072, .165, .019, OCHRE)
	# Deep hood, stamped header and narrow lamp behind its lower lip.
	_plate(0, 2.127, .187, 1.61, .266, .319, GRAPHITE, .057)
	_plate(0, 2.135, .343, 1.49, .194, .017, GASKET, .04)
	_plate(0, 1.998, .276, 1.409, .024, .128, ENAMEL, .01, true)
	for s in [-1.,1.]:
		for i in 3:
			_plate(s * (.492 + .075*i), 2.135, .354, .045, .088, .017, OCHRE)
	# Raised shelves leave a channel for the blade, loose round and grenade pair.
	_plate(0, .146, .185, 1.5, .286, .355, GRAPHITE, .037)
	_plate(0, .299, .193, 1.469, .04, .361, STEEL)
	_plate(0, .254, .364, 1.416, .03, .014, OCHRE)
	for x in [-.48,0.,.48]:
		_plate(x, .127, .365, .41, .166, .012, GASKET, .025)
		for i in 6:
			_plate(x + (i-2.5)*.056, .127, .374, .024, .096, .007, GRAPHITE)
	for x in [.397,.582]:
		_plate(x, .328, .212, .051, .02, .16, GASKET, .007)
	# Support the heel of the blade and the pommel on the front lip.
	for x in [-.438,.087]:
		_plate(x, .341, .311, .054, .047, .084, GRAPHITE, .006)
		_plate(x, .368, .313, .054, .013, .081, GASKET, .004)
	# Upper saddle for the display round, fixed to the slotted backboard.
	for x in [-.085,.121]:
		_plate(x, .57, .143, .036, .037, .172, STEEL, .006)
		_plate(x, .575, .221, .04, .047, .03, GASKET, .006)
	for slot: Array in SLOTS:
		var x: float = slot[2]
		var y: float = slot[3]
		_plate(x, 1.205, .097, .112, 1.406, .02, STEEL)
		_plate(x, 1.205, .105, .064, 1.374, .012, GRAPHITE)
		_plate(x, y-.04, .218, .24, .08, .255, GRAPHITE)
		_plate(x, y-.05, .34, .215, .055, .013, GASKET)
		_plate(x, y-.004, .22, .194, .017, .211, GASKET)
		# Two short jaws straddle the handguard, clear of the optics and folded bipod.
		var cx: float = x + slot[5]
		var cy: float = slot[6]
		var span: float = slot[7]
		_plate(cx, cy, .11, span*2+.024, .077, .03, GRAPHITE)
		for side in [-1,1]:
			var jaw: float = cx + side*span
			_plate(jaw, cy, .198, .024, .065, .16, STEEL)
			_plate(jaw, cy, .271, .027, .067, .036, OCHRE)
			_plate(jaw, cy, .29, .017, .017, .003, GRAPHITE, .006)
	_cabinet = ArrayMesh.new()
	for tool in [_metal, _light]:
		var finish := StandardMaterial3D.new()
		finish.vertex_color_use_as_albedo = true
		finish.vertex_color_is_srgb = true
		if tool == _light:
			finish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		else:
			finish.normal_enabled = true
			finish.normal_texture = AsterModels.PAINTED_NORMAL
			finish.normal_scale = .65
			finish.roughness_texture = AsterModels.PAINTED_ROUGHNESS
			finish.metallic = .34
		tool.set_material(finish)
		tool.generate_tangents()
		tool.index()
		tool.commit(_cabinet)
		tool.clear()
	_metal = null
	_light = null


# Octagonal rolled steel stampings. Batch the frame into two draw surfaces.
func _plate(x: float, y: float, z: float, w: float, h: float, d: float,
		tone: Color, cut := .012, lit := false) -> void:
	var tool := _light if lit else _metal
	tool.set_color(tone)
	var a := w * .5
	var b := h * .5
	var c := minf(cut, minf(a,b)*.72)
	var corners := [Vector2(-a+c,-b), Vector2(a-c,-b), Vector2(a,-b+c), Vector2(a,b-c),
		Vector2(a-c,b), Vector2(-a+c,b), Vector2(-a,b-c), Vector2(-a,-b+c)]
	var bevel := minf(.005, minf(c*.46, d*.31))
	for i in 8:
		var u: Vector2 = corners[i]
		var v: Vector2 = corners[(i+1)%8]
		var rear := Vector3(x,y,z-d*.5)
		var front := Vector3(x,y,z+d*.5)
		var p := Vector3(u.x,u.y,0)
		var q := Vector3(v.x,v.y,0)
		var e := p - Vector3(0,0,bevel)
		var f := q - Vector3(0,0,bevel)
		var g := p - Vector3(signf(p.x), signf(p.y), 0)*bevel
		var j := q - Vector3(signf(q.x), signf(q.y), 0)*bevel
		_face(tool, rear, rear+q, rear+p)
		_face(tool, rear+p, rear+q, front+f)
		_face(tool, rear+p, front+f, front+e)
		_face(tool, front+e, front+f, front+j)
		_face(tool, front+e, front+j, front+g)
		_face(tool, front, front+g, front+j)


func _face(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (b-a).cross(c-a).normalized()
	tool.set_normal(normal)
	var axis := normal.abs().max_axis_index()
	for point: Vector3 in [a,c,b]:
		tool.set_uv(Vector2(point[(axis+1)%3],point[(axis+2)%3]) * 1.4)
		tool.add_vertex(point)
