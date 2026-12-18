## Visuals only. All event timing uses game seconds. This helper never fires a shot.
extends RefCounted

const ATLAS: Texture2D = preload("combustion.png")
const VARIANTS := 4
const ADS_OFFSET := 4
const HEAVY_OFFSET := 8
const DISTANT_OFFSET := 12
const INCENDIARY_OFFSET := 16
const DISTANT_HOT_OFFSET := 20
static var _cache: Array[ArrayMesh] = []
static var _texture: StandardMaterial3D

## Per real barrel, not per muzzle puff. Keep a single object for the rifle and
## two distinct objects per Thresher. A free-standing flash NEVER applies heat.
class Barrel:
	var heat := 0.0
	var idle := 60.0
	var variant := 0
	var _tail := false
	var _gas_lock := 0.0
	var _seed := 1
	var _heavy: bool

	func _init(heavy := false, phase := 11) -> void:
		_heavy = heavy
		_seed = (phase & 0x7fffffff) | 1

	func fired() -> void:
		# Local deterministic sequence. Never sample Godot's gameplay RNG.
		_seed = (1103515245 * _seed + 12345) & 0x7fffffff
		variant = (variant + 1 + ((_seed >> 12) % 3)) % 4
		idle = 0.0
		heat = minf(1.0, heat + (.047 if _heavy else .030))
		_tail = not _heavy and heat >= .63

	## Request a single weak puff, not one transparent plane per round.
	## Call even when idle or reloading. True once per hot rifle burst.
	func tick(delta: float) -> bool:
		if delta <= 0.0:
			return false
		var before := idle
		idle += delta
		_gas_lock = maxf(0.0, _gas_lock - delta)
		var delay := .32 if _heavy else .17
		var cooling := maxf(0.0, idle - maxf(before, delay))
		heat = maxf(0.0, heat - cooling / (9.0 if _heavy else 7.0))
		if _tail and idle >= .20:
			_tail = false
			# Do not replay a missed wisp after a stall.
			return idle < .48 and heat > .50
		return false

	func reset() -> void:
		heat = 0.0
		idle = 60.0
		_gas_lock = 0.0
		_tail = false

## One shared limiter for this package, in addition to the game's Fume pool.
## A quota for player gas remains available even at a fully staffed wall.
class GasBudget:
	var _rifle := 2.0
	var _wall := 3.0
	func tick(delta: float) -> void:
		_rifle = minf(2.0, _rifle + maxf(delta, 0.0) * 6.0)
		_wall = minf(3.0, _wall + maxf(delta, 0.0) * 10.0)

	## A low reserve staggers requests. An unseen or denied burst cannot
	## consume its emitter's cooldown. Pass distinct stable cosmetic phases.
	func offer(state: Barrel, distance_squared: float, visible: bool, ads := false) -> bool:
		if state._gas_lock > .00001:
			return false
		if state._heavy and _wall < 2.8 and ((state._seed >> 17) & 7) > 0:
			return false
		if not request(state._heavy, distance_squared, visible):
			return false
		state._gas_lock = .31 if state._heavy else (.26 if ads else .17)
		return true

	func request(heavy: bool, distance_squared: float, visible: bool) -> bool:
		if not visible:
			return false
		if heavy:
			if distance_squared > 19.0 * 19.0 or _wall < 1.0:
				return false
			_wall -= 1.0
		else:
			if _rifle < 1.0:
				return false
			_rifle -= 1.0
		return true

## Persists across scene reloads. Prepare at loading time, never in the fire loop.
static func prepare() -> void:
	if not _cache.is_empty():
		return
	_texture = StandardMaterial3D.new()
	_texture.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_texture.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_texture.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_texture.cull_mode = BaseMaterial3D.CULL_DISABLED
	_texture.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_texture.vertex_color_use_as_albedo = true
	_texture.albedo_texture = ATLAS
	_texture.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_texture.texture_repeat = false
	for group in 6:
		for variant in VARIANTS:
			_cache.append(_build(group, variant))

## Designed for the current AsterEffects flash node, with its normal scale.
static func select(variant: int, heavy := false, ads := false, distant := false, incendiary := false) -> ArrayMesh:
	var offset := ADS_OFFSET if ads else 0
	if heavy:
		if incendiary:
			offset = DISTANT_HOT_OFFSET if distant else INCENDIARY_OFFSET
		else:
			offset = DISTANT_OFFSET if distant else HEAVY_OFFSET
	return _cache[offset + (variant & 3)]

static func _build(group: int, v: int) -> ArrayMesh:
	var aimed := group == 1
	var heavy := group >= 2
	var far := group == 3 or group == 5
	var hot := group >= 4
	var src := SurfaceTool.new()
	src.begin(Mesh.PRIMITIVE_TRIANGLES)
	src.set_material(_texture)
	var len_scale: float = [.94, 1.07, .83, 1.00][v]
	var reach := (.42 if heavy else (.255 if aimed else .34)) * len_scale
	var radius := .137 if heavy else (.061 if aimed else .095)
	var tint := Color(1.0, .56, .28) if hot else Color.WHITE
	var tile := (4 if heavy else 0) + v
	var weight := .48 if aimed else (.89 if far else .77)
	var angle := v * 1.921
	var origin := Vector3.FORWARD * .0008
	var end := Vector3.FORWARD * reach
	for i in (1 if far else 2):
		var a := angle + i * PI * .5
		var normal := Vector3(cos(a), sin(a), 0.0)
		var half_w := normal * radius
		_card(src, tile, origin - half_w, origin + half_w, end + half_w, end - half_w,
			Color(tint, weight))
	# Keep the front view clear through the red-dot sight.
	var front := origin + Vector3.FORWARD * (.045 if heavy else .034)
	var cross_width := .108 if heavy else (.036 if aimed else .070)
	var right := Vector3(cos(angle), sin(angle), 0) * cross_width
	var up := Vector3(-sin(angle), cos(angle), 0) * cross_width
	_card(src, 8 + ((v + 1) & 3), front - right + up, front + right + up,
		front + right - up, front - right - up, Color(tint, .36 if aimed else .72))
	return src.commit()

static func _card(st: SurfaceTool, tile: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	var base := Vector2(tile % 4, tile >> 2) * .25
	var pad := 1.0 / 256.0
	var lo := base + Vector2.ONE * pad
	var hi := base + Vector2.ONE * (.25 - pad)
	var uv := [lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)]
	var points := [a, b, c, d]
	for index in [0, 1, 2, 0, 2, 3]:
		st.set_color(tint)
		st.set_uv(uv[index])
		st.add_vertex(points[index])

## Apply to an already claimed Sprite3D in the shared game pool.
## Alpha over life is the caller's existing curve. Use a much smaller world size.
static func gas_card(sprite: Sprite3D, variant: int) -> void:
	sprite.texture = ATLAS
	sprite.hframes = 4
	sprite.vframes = 4
	sprite.frame = 12 + posmod(variant, 3)
	sprite.pixel_size = 4.0 / ATLAS.get_width()

## IMPORTANT for a ring shared with explosions and impact dust.
static func restore_card(sprite: Sprite3D, dust: Texture2D) -> void:
	if sprite.texture != ATLAS:
		return
	sprite.frame = 0
	sprite.hframes = 1
	sprite.vframes = 1
	sprite.texture = dust
	sprite.pixel_size = 1.0 / dust.get_width()
