extends Node3D
## Open weapons bay between the R5 depot's existing west wall uprights.

const Catalog := preload("res://scripts/weapon_tuning.gd")
const Kind := Catalog.Kind
const POSITION := Vector3(-.452, 7.477, -9.573)
const SIZE := Vector3(3.314, 1.996, .36)
const FACE := Vector3(0, 1.01, SIZE.z)
const RANGE_END := 6.5
const STEEL := Color("#9d8b72")
const GRAPHITE := Color("#3d4447")
const GASKET := Color("#1d2328")
const ENAMEL := Color("#efe2cc")
const OCHRE := Color("#ba854c")
# Each weapon stands muzzle up. The sockets and heel stops follow its own silhouette.
# [asset, catalog id, axis X, heel Y, display scale, clamp offset X, clamp Y, half span]
const SLOTS := [
	["carbine", Kind.RIFLE, -1.278, .674, 1.04, .046, 1.34, .084],
	["sniper", Kind.SNIPER, -.638, .454, .91, -.004, 1.258, .067],
	["launcher", Kind.LAUNCHER, 0., .681, 1.09, -.015, 1.411, .156],
	["lmg", Kind.LMG, .635, .513, 1., .045, 1.253, .058],
	["shotgun", Kind.SHOTGUN, 1.275, .653, 1.1, .033, 1.42, .105],
]

static var _mounts: ArrayMesh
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
	if not _mounts:
		_build_frame()
	var mounts := MeshInstance3D.new()
	mounts.name = "WallMounts"
	mounts.mesh = _mounts
	mounts.visibility_range_end = 17.
	add_child(mounts)
	_stamp("АРСЕНАЛ", 0., 1.925, .352, .00166, Color("#ffe4b4"))
	for slot: Array in SLOTS:
		_stow(slot[0], slot[2], slot[3], slot[4], true)
		var stamp: String = Catalog.CODES[slot[1]]
		_stamp(stamp.to_upper(), slot[2], slot[3] - .051, .349, .0009, Color("#e3f2f8"))
	_stow("knife", -.996, .072, 1.)
	_stow("frag", .929, .072, 1.)
	_stow("pulse", 1.156, .072, 1.)
	_stamp(Catalog.CODES[Kind.KNIFE], -.996, .029, .362, .00067, Color("#e3f2f8"))
	_stamp(Catalog.CODES[Kind.FRAG], .929, .029, .362, .00067, Color("#e3f2f8"))
	_stamp(Catalog.CODES[Kind.PULSE], 1.156, .029, .362, .00067, Color("#e3f2f8"))
	# Both bays share one cutoff, outside the aisle.
	_lamp("TaskLight", Vector3(-.82, 1.33, .91), Color("#ffefd8"), 1.36, 1.92)
	_lamp("TaskLightRight", Vector3(.82, 1.33, .91), Color("#ffefd8"), 1.36, 1.92)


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
		if part.name == &"Round":
			# The launcher comes with a separate round. Rest it in its own trough.
			round_mesh = part
			continue
		var box := Transform3D(pose, Vector3.ZERO) * (part.transform * part.get_aabb())
		bounds = bounds.merge(box) if bounds.has_volume() else box
	model.transform = Transform3D(pose, Vector3(x - bounds.get_center().x, heel - bounds.position.y, .209))
	if key == "knife":
		model.position.z = .283
	if round_mesh:
		# A smaller display round fits between the two heel stops, above the K-9.
		var cradle := Vector3(.016, .334, .206)
		var scale_basis := Basis.IDENTITY.scaled(Vector3.ONE * .69)
		var center := scale_basis * round_mesh.get_aabb().get_center()
		round_mesh.transform = model.transform.affine_inverse() * Transform3D(scale_basis, cradle - center)
	if key == "carbine":
		AsterCarbineModel.dress_display(model)
	else:
		preload("res://scripts/weapon_modules.gd").sync(model, key)
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.visibility_range_end = RANGE_END
	preload("res://scripts/factory_marks.gd").weapon(model, "rifle" if key == "carbine" else key)
	add_child(model)


func _build_frame() -> void:
	_metal = SurfaceTool.new()
	_light = SurfaceTool.new()
	_metal.begin(Mesh.PRIMITIVE_TRIANGLES)
	_light.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The stock R5 posts, sill and lintel form the outline. Keep the hardware
	# behind the front of the bay, without a second freestanding enclosure.
	_plate(0, .998, .026, SIZE.x, SIZE.y, .049, GRAPHITE, .022)
	_plate(0, .98, .055, 3.282, 1.854, .018, GASKET)
	for row in 21:
		_plate(0, .18 + row * .08, .066, 3.245, .009, .008, GRAPHITE, .003)
	for s in [-1.,1.]:
		_plate(s*1.647, .995, .143, .017, 1.99, .246, GRAPHITE, .006)
		_plate(s*1.647, 1.015, .27, .019, 1.736, .014, STEEL, .007)
	# Recess the strip light behind a narrow, stencilled cross-member.
	_plate(0, 1.926, .194, 3.309, .134, .31, GRAPHITE, .018)
	_plate(0, 1.847, .241, 3.11, .014, .096, ENAMEL, .004, true)
	for s in [-1., 1.]:
		_plate(s*.961, 1.925, .349, 1.10, .009, .006, STEEL, .003)
		for y in [1.894,1.956]:
			_plate(s*1.609, y, .35, .018, .018, .007, GASKET, .008)
	# The original wall sill carries the knife, the round and both grenades.
	_plate(0, .027, .187, 3.309, .053, .339, STEEL)
	_plate(0, .029, .357, 3.222, .048, .006, GASKET)
	for x in [.929,1.156]:
		_plate(x, .065, .212, .131, .022, .16, GASKET, .007)
		for s in [-1.,1.]:
			_plate(x + s*.056, .087, .209, .019, .042, .129, OCHRE, .008)
	for x in [-1.163,-.638]:
		_plate(x, .076, .28, .054, .047, .084, GRAPHITE, .006)
		_plate(x, .103, .282, .054, .013, .081, GASKET, .004)
	_plate(.016, .334, .078, .52, .143, .024, GRAPHITE)
	_plate(.016, .334, .092, .49, .113, .015, GASKET)
	for x in [-.085,.121]:
		_plate(x, .304, .143, .036, .037, .172, STEEL, .006)
		_plate(x, .309, .221, .04, .047, .03, GASKET, .006)
	for slot: Array in SLOTS:
		var x: float = slot[2]
		var y: float = slot[3]
		_plate(x, 1.095, .078, .104, 1.442, .02, GRAPHITE)
		_plate(x, 1.095, .089, .061, 1.411, .012, GASKET)
		_plate(x, y-.04, .218, .342, .08, .255, GRAPHITE)
		_plate(x, y-.05, .34, .319, .055, .013, GASKET)
		_plate(x, y-.004, .22, .299, .017, .211, GASKET)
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
	_mounts = ArrayMesh.new()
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
		tool.commit(_mounts)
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
