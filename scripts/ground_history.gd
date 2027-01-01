extends RefCounted

# A bounded RGBA atlas follows the terrain mesh. One texel covers 25 cm.
const SIZE := Vector2i(1024, 2048)
const START := Vector2(-128.0, 0.0)
const SCALE := 4.0
const INTERVAL := .25
var _image: Image
var _texture: ImageTexture
var _material := ShaderMaterial.new()
var _tiles: Array[MeshInstance3D] = []
var _dirty := false
var _refresh := 0.0
var deposited := 0.0
var gust := 0.0
var _clock := 0.0

func setup(ground: Node3D) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_image = Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	_material.shader = preload("res://assets/art/ground_history.gdshader")
	_material.set_shader_parameter(&"start", START)
	_material.set_shader_parameter(&"uv_scale", Vector2.ONE * SCALE / Vector2(SIZE))
	var field := Rect2(START, Vector2(SIZE) / SCALE)
	for tile: MeshInstance3D in ground.find_children("*", "MeshInstance3D", true, false):
		if not String(tile.name).begins_with("Sand • Wadi"):
			continue
		var b := tile.global_transform * tile.get_aabb()
		if field.intersects(Rect2(Vector2(b.position.x, b.position.z), Vector2(b.size.x, b.size.z))):
			_tiles.append(tile)

func tick(delta: float, sky: AsterDaylight) -> void:
	if not _image:
		return
	_clock += delta
	_refresh -= delta
	gust = smoothstep(.91, 1.0, sin(_clock * .36) * .63 + sin(_clock * .91) * .37)
	deposited = clampf(deposited + delta * (sky.storm_strength * .036 - gust * .12), 0.0, 1.0)
	if _refresh > 0.0:
		return
	_refresh = INTERVAL
	# Until the first stain or storm, every overlay pixel has alpha zero.
	# Install the overlay on its original update boundary, never per mark.
	if _texture == null:
		if not _dirty and deposited == 0. and sky.storm_strength == 0.:
			return
		_texture = ImageTexture.create_from_image(_image)
		_material.set_shader_parameter(&"history", _texture)
		for tile in _tiles:
			tile.material_overlay = _material
		_tiles.clear()
		_dirty = false
	_material.set_shader_parameter(&"sand", deposited)
	_material.set_shader_parameter(&"wind", sky.storm_strength)
	if _dirty:
		_texture.update(_image)
		_dirty = false

func mark(point: Vector3, radius: float, blood := false) -> void:
	if not _image or point.z < 17.0 or absf(point.y - AsterTerrain.surface_height(point.x, point.z)) > 1.1:
		return
	var center := (Vector2(point.x, point.z) - START) * SCALE
	var width := clampf(radius * SCALE, 1.25, 32.0)
	var bounds := Rect2i(Vector2i(center.floor()), Vector2i.ONE).grow(ceili(width)).intersection(Rect2i(Vector2i.ZERO, SIZE))
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var distance := (Vector2(x, y) + Vector2(.5, .5)).distance_to(center) / width
			if distance >= 1.0:
				continue
			var weight := 1.0 - smoothstep(.26, 1.0, distance)
			var value := _image.get_pixel(x, y)
			if blood:
				value.r = maxf(value.r, weight)
			else:
				value.g = maxf(value.g, weight)
				if width >= 5.0:
					value.b = maxf(value.b, smoothstep(.44, .68, distance) * (1.0 - smoothstep(.68, .87, distance)))
			value.a = deposited
			_image.set_pixel(x, y, value)
			_dirty = true
