## Заимствует текстуру FX01. Все варианты строятся один раз до входа в бой.
extends RefCounted
const Charge = preload("charge.gd")
const FAR_SQ := 30.0 * 30.0
const ROCKET_LIFE := .095
const ARTILLERY_LIFE := .13
static var _atlas: Texture2D
static var _material: StandardMaterial3D
static var _meshes: Array[ArrayMesh] = []
static var engine: ArrayMesh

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
	engine = _build_engine()

static func select(rocket: bool, special: bool, far: bool, variant: int) -> ArrayMesh:
	return _meshes[16 * int(rocket) + 8 * int(special) + 4 * int(far) + (variant & 3)]

static func lifetime(rocket: bool) -> float:
	return ROCKET_LIFE if rocket else ARTILLERY_LIFE

## Получаем из AsterEffects прежний единственный бросок размера Т4. Для Т5 передать 1.0.
static func write_jet(jet: MeshInstance3D, state: Charge, special: bool,
		point: Vector3, direction: Vector3, distance_sq: float, scale_roll: float) -> void:
	var axis := direction.normalized()
	assert(not axis.is_zero_approx())
	jet.mesh = select(state.rocket, special, distance_sq > FAR_SQ, state.variant)
	jet.material_override = null
	var basis := Basis.looking_at(axis, Vector3.RIGHT if absf(axis.y) >= .98 else Vector3.UP)
	jet.global_transform = Transform3D(basis.scaled(Vector3.ONE * (scale_roll if state.rocket else 1.0)), point)
	jet.show()

## Только после одобрения бюджета, в полученный от _claim_fume(false) слот.
static func write_gas(slot, state: Charge, point: Vector3, direction: Vector3, wind := Vector3.ZERO) -> void:
	var axis := direction.normalized()
	var rocket := state.rocket
	var drift := axis * (1.35 if rocket else 5.75) + Vector3.UP * (.52 if rocket else .86)
	_puff(slot, point + axis * (.12 if rocket else .46), drift, state.variant, wind,
		.59 if rocket else 1.55, .32 if rocket else .43, .32 if rocket else .38)

## Точка отсчёта позы совпадает с носом ракеты. Отступ назад ведёт к соплу.
static func write_trail(slot, pose: Transform3D, variant: int, wind := Vector3.ZERO) -> void:
	_puff(slot, pose.origin + pose.basis.z * .78, pose.basis.z * .44 + Vector3.UP * .58,
		variant, wind, .42, .38, .25)

static func _puff(slot, point: Vector3, drift: Vector3, variant: int, wind: Vector3,
		size: float, life: float, peak: float) -> void:
	var sprite: Sprite3D = slot.sprite
	sprite.texture = _atlas
	sprite.hframes = 4
	sprite.vframes = 4
	sprite.frame = 12 + posmod(variant, 3)
	sprite.pixel_size = 4.0 / _atlas.get_width()
	sprite.global_position = point
	sprite.modulate = Color(.87, .85, .82, 0)
	sprite.scale = Vector3.ONE * size * .48
	slot.velocity = drift + wind.limit_length(1.0) * .32
	slot.size = size
	slot.duration = life
	slot.peak = peak
	slot.age = 0.0
	sprite.show()

static func _build(rocket: bool, special: bool, far: bool, variant: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_material)
	var angle := variant * 1.921 + .19
	var stretch: float = [.94, 1.08, .89, 1.0][variant]
	var reach := (.65 if rocket else 2.45) * stretch
	var tint := Color.WHITE
	if special:
		tint = Color("#ffb77d") if rocket else Color("#ff7244")
	for i in (1 if far else 2):
		var a := angle + i * PI * .5
		var normal := Vector3(cos(a), sin(a), 0.0)
		var half_w := normal * (.16 if rocket else .79)
		var end := Vector3.FORWARD * reach
		_quad(st, (0 if rocket else 4) + variant, -half_w, half_w, end + half_w, end - half_w,
			Color(tint, .93 if far else .77))
		if not far:
			var core := normal * (.058 if rocket else .29)
			var tip := end * (.69 if rocket else .79)
			_quad(st, 15, -core, core, tip + core, tip - core, Color(1.0, .98, .83, .78))
			if not rocket:
				# Короткие боковые языки у среза тяжёлого ствола.
				var root := Vector3.FORWARD * .12
				var side := normal * (1.0 + .11 * cos(variant + i)) + Vector3.FORWARD * .89
				var w := Vector3.FORWARD * .30
				_quad(st, (variant + i) & 3, root, root + w, side + w, side - w, Color(tint, .64))
	var face := Vector3.FORWARD * (.06 if rocket else .32)
	var x := Vector3(cos(angle), sin(angle), 0) * (.145 if rocket else .75)
	var y := Vector3(-x.y, x.x, 0)
	_quad(st, 8 + ((variant + 1) & 3), face - x + y, face + x + y, face + x - y, face - x - y,
		Color(tint, .72 if rocket else .92))
	st.index()
	return st.commit()

## В локальных координатах позы полёта ось +Z направлена за ракету.
static func _build_engine() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_material)
	for v in 2:
		var normal := Vector3.RIGHT if v == 0 else Vector3.UP
		var edge := normal * .092
		var core := normal * .044
		var end := Vector3.BACK
		_quad(st, v, -edge, edge, end + edge, end - edge, Color(1, .63, .32, .94))
		_quad(st, 15, -core, core, end * .68 + core, end * .68 - core, Color(1, .98, .78, .92))
	var u := Vector3.RIGHT * .10
	var w := Vector3.UP * .10
	_quad(st, 9, -u + w, u + w, u - w, -u - w, Color(1, .69, .36, .86))
	st.index()
	return st.commit()

static func _quad(st: SurfaceTool, tile: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	var base := Vector2(tile % 4, tile >> 2) * .25
	var lo := base + Vector2.ONE * .00390625
	var hi := base + Vector2.ONE * .24609375
	var uv := [lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)]
	var points := [a, b, c, d]
	for index in [0, 1, 2, 0, 2, 3]:
		st.set_color(tint)
		st.set_uv(uv[index])
		st.add_vertex(points[index])
