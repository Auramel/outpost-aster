## One draw per visible flash on a claimed AsterEffects._gun_jets slot.
## Arc ribbons and flash cards are built once. The existing FX01 atlas supplies
## all texture samples, including the pale streak of the electromagnetic pulse.
extends RefCounted
const Salvo = preload("salvo.gd")
const FAR_SQ := 24.0 * 24.0
const GAUSS_LIFE := .064
const FLAK_LIFE := .043
static var _atlas: Texture2D
static var _material: StandardMaterial3D
static var _meshes: Array[ArrayMesh] = []

static func prepare(atlas: Texture2D) -> void:
	if not _meshes.is_empty():
		assert(_atlas == atlas)
		return
	_atlas = atlas
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_material.vertex_color_use_as_albedo = true
	_material.albedo_texture = atlas
	_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_material.texture_repeat = false
	for i in 32:
		_meshes.append(_build(bool(i & 16), bool(i & 8), bool(i & 4), i & 3))

static func select(gauss: bool, special: bool, far: bool, variant: int) -> ArrayMesh:
	return _meshes[16 * int(gauss) + 8 * int(special) + 4 * int(far) + (variant & 3)]

static func lifetime(gauss: bool) -> float:
	return GAUSS_LIFE if gauss else FLAK_LIFE

## The T3 caller supplies the one legacy randf_range(.79, 1.14) result even
## when rendering is disabled. T2 has no such roll. Use 1.0 for T2.
static func write_jet(jet: MeshInstance3D, state: Salvo, special: bool,
		point: Vector3, direction: Vector3, distance_sq: float, scale_roll: float) -> void:
	var axis := direction.normalized()
	assert(not axis.is_zero_approx())
	jet.mesh = select(state.gauss, special, distance_sq > FAR_SQ, state.variant)
	jet.material_override = null
	var basis := Basis.looking_at(axis, Vector3.RIGHT if absf(axis.y) >= .98 else Vector3.UP)
	jet.global_transform = Transform3D(basis.scaled(Vector3.ONE * (1.0 if state.gauss else scale_roll)), point)
	jet.show()

## Caller first checks frustum/cover, then state.request_gas, then _claim_fume(false).
## FX01 Gas.opacity and Burst.restore_card remain responsible for fade and reuse.
static func write_gas(slot, state: Salvo, point: Vector3, direction: Vector3, wind := Vector3.ZERO) -> void:
	var axis := direction.normalized()
	var gauss := state.gauss
	var sprite: Sprite3D = slot.sprite
	sprite.texture = _atlas
	sprite.hframes = 4
	sprite.vframes = 4
	sprite.frame = 12 + state.variant % 3
	sprite.pixel_size = 4.0 / _atlas.get_width()
	sprite.global_position = point + axis * (.18 if gauss else .105)
	sprite.modulate = Color(.72, .87, 1.0, 0) if gauss else Color(.87, .86, .84, 0)
	slot.velocity = axis * (3.85 if gauss else 2.85) + Vector3.UP * .38 + wind.limit_length(1.0) * .32
	slot.size = .40 if gauss else .28
	slot.duration = .24 if gauss else .185
	slot.peak = .24 if gauss else .33
	slot.age = 0.0
	sprite.scale = Vector3.ONE * slot.size * .48
	sprite.show()

static func _build(gauss: bool, special: bool, far: bool, variant: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_material)
	var angle := variant * 1.921 + .25
	var len_scale: float = [.94, 1.09, .90, 1.0][variant]
	var reach := (.95 if gauss else .34) * len_scale
	var tint := Color("#e5ff96") if special else Color.WHITE
	if gauss:
		tint = Color("#67d7ff") if special else Color("#c6e7ff")
	var tile := 15 if gauss else 4 + variant
	for i in (1 if far else 2):
		var a := angle + i * PI * .5
		var normal := Vector3(cos(a), sin(a), 0.0)
		var half_w := normal * (.19 if gauss else .117)
		var end := Vector3.FORWARD * reach
		_quad(st, tile, -half_w, half_w, end + half_w, end - half_w, Color(tint, .93 if far else .77))
		if gauss and not far:
			# Short, thin and irregular. Keep all electric filaments local to the muzzle.
			_arc(st, normal, reach, variant * 2 + i, tint)
		elif special and not gauss and not far:
			# Preserve the pale green FRAG rim, but keep the compact center hot.
			var core := normal * .045
			_quad(st, 15, -core, core, end * .61 + core, end * .61 - core, Color(1.0, .98, .93, .73))
	var face := Vector3.FORWARD * (.095 if gauss else .045)
	var x := Vector3(cos(angle), sin(angle), 0) * (.25 if gauss else .115)
	var y := Vector3(-x.y, x.x, 0)
	_quad(st, 8 + ((variant + 1) & 3), face - x + y, face + x + y, face + x - y, face - x - y,
		Color(tint, .85 if gauss else .66))
	st.index()
	return st.commit()

static func _arc(st: SurfaceTool, normal: Vector3, reach: float, phase: int, tint: Color) -> void:
	var a := Vector3.FORWARD * .006 + normal * .049
	var radius := normal * .005
	for i in 7:
		var t := float(i + 1) / 7.0
		var wave := sin(phase * 2.7 + i * 4.2) * .048 + .078
		var radius_end := normal * lerpf(.005, .0007, t)
		var b := Vector3.FORWARD * reach * t * .66 + normal * wave * (1.0 - t)
		_quad(st, 15, a - radius, a + radius, b + radius_end, b - radius_end,
			Color(tint, .85 - .32 * t), true)
		a = b
		radius = radius_end

static func _quad(st: SurfaceTool, tile: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		tint: Color, core := false) -> void:
	var base := Vector2(tile % 4, tile >> 2) * .25
	var lo := base + (Vector2(.115, .034) if core else Vector2.ONE * .00390625)
	var hi := base + (Vector2(.135, .111) if core else Vector2.ONE * .24609375)
	var uv := [lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)]
	var points := [a, b, c, d]
	for index in [0, 1, 2, 0, 2, 3]:
		st.set_color(tint)
		st.set_uv(uv[index])
		st.add_vertex(points[index])
