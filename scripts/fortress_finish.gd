extends RefCounted

const COATING := preload("res://scripts/fortress_finish.gdshader")
const PLATE := preload("res://assets/art/materials/fortification/blue_metal_plate_diff_2k.jpg")
const SAND := preload("res://assets/art/materials/approach/gravelly_sand_diff_2k.jpg")

# Dry colour in Source/finish.py, exposed alloy or enamel, metallic, roughness.
const FINISH := {
	"shale": ["51453e", "39434a", .64, .50],
	"crete": ["62564e", "535f65", .71, .42],
	"stone": ["726052", "687477", .69, .41],
	"soot": ["413a36", "363e42", .55, .51],
	"light": ["827161", "909794", .72, .40],
	"armor": ["584f47", "44525b", .76, .38],
	"shell": ["776655", "6a797e", .75, .38],
	"iron": ["383636", "303940", .70, .44],
	"steel": ["897d6b", "98a2a3", .83, .34],
	"rim": ["302d2b", "252e35", .68, .42],
	"ceramic": ["978776", "b3afa0", .23, .53],
	"rust": ["883f22", "934122", .32, .56],
	"vermilion": ["ba4925", "ba4925", .28, .51],
	"olive": ["61563c", "646349", .32, .57],
}

static var _finishes: Dictionary[String, ShaderMaterial] = {}
static var _wind: ImageTexture

# One small, repeatable field for both scales of wind-driven dust. Keep the
# match RNG untouched and let the sampler interpolate the four neighbours.
static func _wind_field() -> ImageTexture:
	if _wind == null:
		var random := RandomNumberGenerator.new()
		random.seed = 723
		var bytes := PackedByteArray()
		bytes.resize(128 * 128)
		for i in range(0, bytes.size(), 4):
			bytes.encode_u32(i, random.randi())
		_wind = ImageTexture.create_from_image(Image.create_from_data(128, 128, false, Image.FORMAT_R8, bytes))
	return _wind

static func apply(part: MeshInstance3D) -> void:
	var mesh := part.mesh as ArrayMesh
	if mesh == null or part.material_override != null:
		return
	for i in mesh.get_surface_count():
		var base := mesh.surface_get_material(i) as StandardMaterial3D
		if base == null or not base.resource_name.begins_with("Oxide | "):
			continue
		if (mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_CUSTOM0) == 0:
			continue
		# The destructible wall pack appends 2 to its duplicate material names.
		var key := base.resource_name.trim_prefix("Oxide | ").trim_suffix("2")
		if not FINISH.has(key):
			continue
		if not _finishes.has(key):
			_finishes[key] = _make(key)
		part.set_surface_override_material(i, _finishes[key])

static func _make(key: String) -> ShaderMaterial:
	var profile: Array = FINISH[key]
	var finish := ShaderMaterial.new()
	finish.shader = COATING
	finish.resource_name = "Fortress | " + key
	finish.set_shader_parameter(&"paint", Color(profile[1]))
	finish.set_shader_parameter(&"dry_red", Color(profile[0]).srgb_to_linear().r)
	finish.set_shader_parameter(&"alloy", Vector2(profile[2], profile[3]))
	finish.set_shader_parameter(&"reinforced", key in ["armor", "rim"])
	finish.set_shader_parameter(&"plate", PLATE)
	finish.set_shader_parameter(&"wind_field", _wind_field())
	finish.set_shader_parameter(&"scars", AsterModels.CANYON_ARMOR)
	finish.set_shader_parameter(&"relief", AsterModels.CANYON_ARMOR_NORMAL)
	finish.set_shader_parameter(&"abraded", AsterModels.CANYON_ARMOR_ROUGHNESS)
	finish.set_shader_parameter(&"sediment", SAND)
	return finish
