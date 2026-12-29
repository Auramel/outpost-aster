class_name AsterBattleDust
extends Node3D

const TRAIL_LIMIT := 32
const COMBAT_LIMIT := 56
const PUFF_LIMIT := 72
const DUST_SIZE := 64
const STORM_WIND := Vector3(12.5, 0.05, -2.2)
const SKY_CLEARANCE := 48.0
const SPREAD_START := 0.57
const SPREAD_END := 2.19
const STORM_HEIGHT := 1.55

static var _texture: ImageTexture
var quality := AsterGraphics.Quality.ULTRA
var _sprites: Array[Sprite3D] = []
var _age := PackedFloat32Array()
var _duration := PackedFloat32Array()
var _radius := PackedFloat32Array()
var _opacity := PackedFloat32Array()
var _cursor := 0
var _impact_cursor := TRAIL_LIMIT
var _storm_cursor := COMBAT_LIMIT
var _storm_delay := 0.0
var _impact_delay := 0.0
var _march_cursor := 0
var _march_delay := 0.0
var _rng := RandomNumberGenerator.new()
var _wind := Vector3(0.50, 0.0, -0.29)
var history := preload("res://scripts/ground_history.gd").new()
var _daylight: AsterDaylight
var _front: MeshInstance3D
var _mirage: MeshInstance3D
var _heat := ShaderMaterial.new()
var _cloud := ShaderMaterial.new()
var _cover_box := BoxShape3D.new()
var _cover_query := PhysicsShapeQueryParameters3D.new()

func setup(daylight: AsterDaylight, ground: Node3D) -> void:
	_daylight = daylight
	history.setup(ground)
	_cover_query.shape = _cover_box
	_cover_query.collision_mask = AsterArt.SOLID | AsterArt.ACCESS | AsterArt.TURRET_FIRE_COVER
	# Wind can skim the sand. Keep all other solids, including glazing,
	# overhangs, doors and the actual destructible wall sections.
	var sand: Array[RID] = []
	for body: StaticBody3D in ground.find_children("*", "StaticBody3D", true, false):
		sand.append(body.get_rid())
	_cover_query.exclude = sand

static func puff_texture() -> ImageTexture:
	if _texture == null:
		_texture = _make_texture()
	return _texture

func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_mirage = MeshInstance3D.new()
	_mirage.name = "ValleyRefraction"
	var sheet := PlaneMesh.new()
	sheet.size = Vector2(220.0, 260.0)
	sheet.subdivide_width = 43
	sheet.subdivide_depth = 51
	var grid := sheet.get_mesh_arrays()
	var points: PackedVector3Array = grid[Mesh.ARRAY_VERTEX]
	for index in points.size():
		var vertex := points[index]
		vertex.z += 158.0
		vertex.y = AsterTerrain.surface_height(vertex.x, vertex.z) + 1.2
		points[index] = vertex
	grid[Mesh.ARRAY_VERTEX] = points
	var field := ArrayMesh.new()
	field.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, grid)
	_mirage.mesh = field
	_heat.shader = preload("res://assets/art/canyon_heat.gdshader")
	_heat.render_priority = -12
	_mirage.material_override = _heat
	_mirage.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mirage.hide()
	add_child(_mirage)
	_front = MeshInstance3D.new()
	_front.name = "StormFront"
	var curtain := QuadMesh.new()
	curtain.size = Vector2(1800, 245)
	_cloud.shader = preload("res://assets/art/storm_front.gdshader")
	var billows := FastNoiseLite.new()
	billows.seed = 7521
	billows.frequency = .012
	billows.fractal_octaves = 6
	var layers := NoiseTexture2D.new()
	layers.noise = billows
	layers.seamless = true
	_cloud.set_shader_parameter(&"billows", layers)
	_front.mesh = curtain
	_front.material_override = _cloud
	_front.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_front.rotation.y = atan2(STORM_WIND.x, STORM_WIND.z)
	_front.hide()
	add_child(_front)
	var mask := puff_texture()
	for index in range(PUFF_LIMIT):
		var puff := Sprite3D.new()
		puff.name = "DustPuff"
		puff.texture = mask
		puff.pixel_size = 1.0 / DUST_SIZE
		puff.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		puff.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		puff.render_priority = -4
		puff.hide()
		add_child(puff)
		_sprites.append(puff)
		_age.append(0.0)
		_duration.append(0.0)
		_radius.append(0.0)
		_opacity.append(0.0)

func march(delta: float, enemies: Array, eye: Vector3, trial: Node = null) -> void:
	if _sprites.is_empty():
		return
	_impact_delay = maxf(0.0, _impact_delay - delta)
	var native: int = trial.pending if trial != null and trial.full_native else 0
	var total := enemies.size() + native
	if total == 0 or quality == AsterGraphics.Quality.LOW:
		return
	_march_delay -= delta
	if _march_delay > 0.0:
		return
	_march_delay = .23 if quality == AsterGraphics.Quality.MEDIUM else .13
	var count := mini(4, total)
	var samples := PackedVector3Array()
	if native:
		var cursor := _march_cursor % total
		samples = trial.pool.dust(cursor if cursor < native else 0, mini(count, native))
	var offset := 0
	for index in range(count):
		var slot := _march_cursor % total
		_march_cursor = slot + 1
		var place: Vector3
		var velocity: Vector3
		if slot < native:
			place = samples[offset]
			velocity = samples[offset + 1]
			offset += 2
		else:
			var bug: AsterBug = enemies[slot - native]
			place = bug.global_position
			velocity = bug.velocity
		if place.z > AsterTerrain.FRONT_Z - 0.5 and place.distance_squared_to(eye) < 6400.0 and absf(place.y - AsterTerrain.surface_height(place.x, place.z)) < 0.58:
			if AsterArt.horizontal(velocity).length_squared() > 1.0:
				var wake := -AsterArt.horizontal(velocity).normalized() * 0.68
				var drift := wake + Vector3(_rng.randf_range(-0.40, 0.40), 0.28, 0.0)
				_emit(place + drift, _rng.randf_range(0.68, 1.05), 0.29, _rng.randf_range(0.89, 1.58))

func _covered(bounds: AABB) -> bool:
	_cover_box.size = bounds.size + Vector3.UP * SKY_CLEARANCE
	_cover_query.transform = Transform3D(Basis.IDENTITY, bounds.position + _cover_box.size * .5)
	return not get_world_3d().direct_space_state.intersect_shape(_cover_query, 1).is_empty()

func _storm_path_clear(point: Vector3, radius: float, duration: float) -> bool:
	# Bound the entire expanding billboard, even if the player turns or
	# enters a shelter while this puff is alive. Include its vertical drift.
	var extent := .5 * radius * Vector2(SPREAD_END, STORM_HEIGHT).length()
	var path := AABB(point, Vector3.ZERO).expand(point + STORM_WIND * duration)
	path.size.y += .30 * duration
	return not _covered(path.grow(extent))

func storm(delta: float, camera: Camera3D) -> void:
	history.tick(delta, _daylight)
	if _front != null:
		_mirage.visible = _daylight.solar_heat > .01
		if _mirage.visible:
			_heat.set_shader_parameter(&"strength", _daylight.solar_heat)
		var clock := _daylight.storm_countdown()
		var arrival := clock.x - clock.y if _daylight.storm_active() else clock.x
		_front.visible = clock.y > 0.0 and arrival < 20.0 and arrival > -3.0
		if _front.visible:
			var heading := Vector3(STORM_WIND.x, 0, STORM_WIND.z).normalized()
			_front.global_position = Vector3(0, 87, 0) - heading * (arrival * 18.0 + 34.0)
			_cloud.set_shader_parameter(&"light", _daylight.sky_brightness)
			_cloud.set_shader_parameter(&"strength", smoothstep(-3.0, 0.0, arrival) * (1.0 - smoothstep(13.0, 20.0, arrival)))
	if _daylight.storm_strength <= 0.01:
		_daylight.sheltered = false
		_storm_delay = 0.0
		return
	_storm_delay -= delta
	if _storm_delay > 0.0:
		return
	_storm_delay = .24 if quality == AsterGraphics.Quality.LOW else .15 if quality == AsterGraphics.Quality.MEDIUM else .10
	var eye := camera.global_position
	_daylight.sheltered = _covered(AABB(eye - Vector3(.38, 0, .38), Vector3(.76, .1, .76)))
	if _sprites.is_empty():
		return
	var forward := AsterArt.horizontal(-camera.global_basis.z).normalized()
	for attempt in range(5):
		var radius := _rng.randf_range(3.3, 7.7)
		var duration := _rng.randf_range(1.0, 1.45)
		var point := eye + Vector3(_rng.randf_range(-10.0, 1.0), _rng.randf_range(-4.0, 1.8), _rng.randf_range(-12.0, 12.0))
		if not _daylight.sheltered and attempt >= 2:
			# Short gusts fit the gaps between buildings in an open courtyard.
			radius = _rng.randf_range(.55, 1.1)
			duration = _rng.randf_range(.23, .36)
			point = eye - STORM_WIND * duration * .5 + forward * _rng.randf_range(.7, 2.5)
			point += Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(.15, 1.35), _rng.randf_range(-3.0, 3.0))
		elif _daylight.sheltered or attempt > 0:
			# From a window or doorway the visible dust belongs beyond the opening.
			point += forward * _rng.randf_range(13.0, 29.0)
		if not _storm_path_clear(point, radius, duration):
			continue
		_place(_storm_cursor, point, radius, _daylight.storm_strength * .16, duration, Color("#d9a777"))
		_storm_cursor = COMBAT_LIMIT + (_storm_cursor + 1 - COMBAT_LIMIT) % (PUFF_LIMIT - COMBAT_LIMIT)
		break

# Concussion lifts loose sand off the firing deck without leaving a hit mark.
func belt_blast(at: Vector3) -> void:
	_emit(at + Vector3.UP * .085, .54, .24, .38, true)

func impact(point: Vector3) -> void:
	history.mark(point, .23)
	if _impact_delay == 0.0 and point.z > AsterTerrain.FRONT_Z - 0.5 and absf(point.y - AsterTerrain.surface_height(point.x, point.z)) < .24:
		_impact_delay = .115 if quality == AsterGraphics.Quality.LOW else .043
		_emit(point + Vector3.UP * 0.22, _rng.randf_range(0.62, 0.97), 0.64, 0.90, true)

func artillery(point: Vector3, radius := 3.0) -> void:
	history.mark(point, radius * .62)
	for index in range(5):
		var offset := Vector3(cos(index * TAU / 5), 0.38, sin(index * TAU / 5)) * 1.14
		_emit(point + offset, 2.2 + index * 0.23, 0.69, 1.7 + index * 0.16, true)

func defeated(point: Vector3) -> void:
	history.mark(point, 1.18, true)
	_emit(point + Vector3.UP * 0.41, 1.22, 0.61, 1.51, true)
	_emit(point + Vector3(-0.36, 0.21, 0.42), 0.89, 0.47, 1.08, true)

func _emit(point: Vector3, size: float, opacity: float, duration: float, impact_puff := false) -> void:
	if _sprites.is_empty():
		return
	var index := _impact_cursor if impact_puff else _cursor
	if impact_puff:
		_impact_cursor = TRAIL_LIMIT + (_impact_cursor + 1 - TRAIL_LIMIT) % (COMBAT_LIMIT - TRAIL_LIMIT)
	else:
		_cursor = (_cursor + 1) % TRAIL_LIMIT
	var color := Color(0.91, 0.79, 0.61) if impact_puff else Color(0.80, 0.69, 0.51)
	_place(index, point, size, opacity, duration, color)

func _place(index: int, point: Vector3, size: float, opacity: float, duration: float, color: Color) -> void:
	var puff := _sprites[index]
	puff.global_position = point
	puff.scale = Vector3.ONE * size
	# Sprite3D is unshaded. Dust without moonlight must not glow in the dark.
	var tint := Color("#50627c").lerp(Color.WHITE, _daylight.sky_brightness)
	puff.modulate = Color(color * tint, 0.0)
	_age[index] = 0.0
	_duration[index] = duration
	_radius[index] = size
	_opacity[index] = opacity
	puff.show()

func _process(delta: float) -> void:
	for index in range(_sprites.size()):
		var puff := _sprites[index]
		if not puff.visible:
			continue
		_age[index] += delta
		var life := _age[index] / _duration[index]
		if life >= 1.0:
			puff.hide()
			continue
		var wind := STORM_WIND if index >= COMBAT_LIMIT else _wind
		puff.position += (wind + Vector3.UP * (0.44 - 0.22 * life)) * delta
		var spread := lerpf(SPREAD_START, SPREAD_END, life)
		var lift := lerpf(.55, STORM_HEIGHT, life) if index >= TRAIL_LIMIT else 0.58 + 0.48 * life
		puff.scale = Vector3(spread, lift * (0.30 if index >= COMBAT_LIMIT else 1.0), spread) * _radius[index]
		puff.modulate.a = smoothstep(0.0, 0.14, life) * (1.0 - life) * _opacity[index]

static func _make_texture() -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 743
	noise.frequency = 0.095
	var image := Image.create_empty(DUST_SIZE, DUST_SIZE, false, Image.FORMAT_RGBA8)
	for row in range(DUST_SIZE):
		for column in range(DUST_SIZE):
			var offset := (Vector2(column + 0.5, row + 0.5) / DUST_SIZE - Vector2(0.5, 0.5)) * 2.0
			var at := Vector2(column, row)
			var body := noise.get_noise_2dv(at * 0.62)
			var grain := noise.get_noise_2dv(at * 1.78)
			var radius := offset.length() + body * 0.25 + grain * 0.09
			var mask := 1.0 - smoothstep(0.08, 0.96, radius)
			var shade := 0.87 + 0.14 * body + 0.06 * grain
			image.set_pixel(column, row, Color(shade, shade, shade, mask * mask * (0.82 + 0.18 * grain)))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
