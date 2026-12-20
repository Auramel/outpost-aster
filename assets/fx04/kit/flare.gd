## Geometry in camera-slot metres, local -Z forward. Reuse the view's sole flash and light.
extends RefCounted

const Salvo = preload("salvo.gd")
const Kind = Salvo.Profile
const LENGTH := [.49, .47, .36, .32]
const RADIUS := [.088, .112, .078, .150]
const ENERGY := [4.1, 3.8, 3.1, 4.0]
const COLOR := [Color("#80dfff"), Color("#ff9d59"), Color("#ffc18a"), Color("#ffb271")]
const FUME_SIZE := [.144, .245, .167, .226]
const FUME_LIFE := [.142, .23, .169, .203]
const FUME_ALPHA := [.20, .31, .28, .32]
static var _material: StandardMaterial3D
static var _meshes: Array[ArrayMesh] = []

static func prepare(atlas: Texture2D) -> void:
	if not _meshes.is_empty():
		assert(_material.albedo_texture == atlas)
		return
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
		_meshes.append(_build(i >> 3, (i & 4) != 0, i & 3))

static func select(state: Salvo) -> ArrayMesh:
	return _meshes[8 * state.profile + 4 * int(state.aimed) + state.variant]

## WeaponView has already placed the mesh at the active channel.
static func show_jet(state: Salvo, jet: MeshInstance3D, light: OmniLight3D) -> void:
	jet.mesh = select(state)
	jet.scale = Vector3.ONE
	light.light_color = COLOR[state.profile]
	sync(state, jet, light)

static func sync(state: Salvo, jet: MeshInstance3D, light: OmniLight3D) -> void:
	if not state.visible:
		jet.hide()
		light.hide()
		light.light_energy = 0.
		return
	var f := 1. - smoothstep(.08, 1., state.age / state.lifetime())
	jet.scale = Vector3.ONE * (.62 + .38 * f)
	jet.show()
	light.light_energy = float(ENERGY[state.profile]) * f * f * (.31 if state.aimed else 1.)
	light.show()

## Write into AsterEffects._claim_fume(true) immediately after request_gas returned true.
static func write_gas(state: Salvo, slot, point: Vector3, direction: Vector3, wind := Vector3.ZERO) -> void:
	var p := state.profile
	var axis := direction.normalized()
	assert(not axis.is_zero_approx())
	var sprite := slot.sprite as Sprite3D
	var size := float(FUME_SIZE[p]) * (.64 if state.aimed else 1.)
	sprite.texture = _material.albedo_texture
	sprite.hframes = 4
	sprite.vframes = 4
	sprite.frame = 12 + state.variant % 3
	sprite.pixel_size = 4.0 / sprite.texture.get_width()
	sprite.global_position = point + axis * (.077 if state.aimed else .10)
	sprite.scale = Vector3.ONE * size * .48
	sprite.modulate = Color(.72, .87, .96, 0) if p == Kind.SNIPER else Color(.87, .86, .84, 0)
	slot.size = size
	slot.velocity = axis * (2.92 if p == Kind.LAUNCHER else 2.45) + Vector3.UP * .24 + wind.limit_length(1.) * .32
	slot.duration = FUME_LIFE[p]
	slot.peak = float(FUME_ALPHA[p]) * (.35 if state.aimed else 1.)
	slot.age = 0.
	sprite.show()

static func _build(p: int, aim: bool, v: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_material)
	var shift: float = [.94, 1.08, .89, 1.][v]
	var reach := float(LENGTH[p]) * shift * (.66 if aim else 1.)
	var w := float(RADIUS[p]) * (.46 if aim else 1.)
	var angle := v * 1.921 + .13
	var forward := Vector3.FORWARD
	var tip := forward * reach
	var start := forward * .0008
	var cold := p == Kind.SNIPER
	var tile := 15 if cold else v + (4 if p == Kind.SHOTGUN else 0)
	var tint := Color(.25, .75, 1.) if cold else (Color(1., .73, .49) if p == Kind.LAUNCHER else Color.WHITE)
	var gain := .36 if aim else .81
	for i in 2:
		var a := angle + i * PI * .5
		var r := Vector3(cos(a), sin(a), 0)
		var width := r * w
		_card(st, tile, start - width, start + width, tip + width, tip - width, Color(tint, gain))
		if p != Kind.LMG:
			var core := width * (.16 if cold else .31)
			var end := tip * (.92 if cold else .74)
			_card(st, 15, start - core, start + core, end + core, end - core, Color(1., .97, .87, gain))
		if not aim and p == Kind.SHOTGUN:
			for side in [-1., 1.]:
				var spur := forward * .083 + width * float(side)
				var offset := forward * .042
				_card(st, (v + i) % 4, start, start + offset, spur + offset, spur - offset, Color(1., .85, .66, .53))
	# Keep the halo below the sight. Cold shots use the white atlas core.
	var centre := forward * (.022 if aim else .041)
	var x := Vector3(cos(angle), sin(angle), 0) * w * (.49 if aim else .78)
	var y := Vector3(-x.y, x.x, 0)
	_card(st, (15 if cold else 8 + ((v + 1) & 3)), centre - x + y, centre + x + y,
		centre + x - y, centre - x - y, Color(tint, .26 if aim else .63))
	return st.commit()

static func _card(st: SurfaceTool, tile: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	var low := Vector2(tile % 4, tile >> 2) * .25
	var lo := low + Vector2.ONE * .00390625
	var hi := low + Vector2.ONE * (.25 - .00390625)
	var uv := [lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)]
	var points := [a, b, c, d]
	for index in [0, 1, 2, 0, 2, 3]:
		st.set_color(tint)
		st.set_uv(uv[index])
		st.add_vertex(points[index])
