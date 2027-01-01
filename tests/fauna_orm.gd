extends SceneTree
# Run with the headless Godot editor binary after --editor --import.
const Importer := preload("res://scripts/import_fauna_orm.gd")
const View := preload("res://scripts/swarm_march_view.gd")
const FAMILIES := ["ground", "flyer", "tank", "catapult", "kamikaze", "transporter", "ram", "shooter", "super_tank"]
var failed := 0

func _check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		push_error(label)

func _texture(image: Image) -> PortableCompressedTexture2D:
	var texture := PortableCompressedTexture2D.new()
	texture.keep_compressed_buffer = true
	texture.create_from_image(image, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
	return texture

func _regeneration() -> void:
	var image := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.GREEN)
	image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.ao_enabled = true
	material.roughness_texture = _texture(image)
	material.ao_texture = _texture(image)
	Importer.share_orm(material)
	_check(material.ao_texture == material.roughness_texture, "Identical encoded mip chains stayed separate")
	var changed := image.get_data()
	changed[-4] = 255
	var different := _texture(Image.create_from_data(8, 8, true, Image.FORMAT_RGBA8, changed))
	material.ao_texture = different
	Importer.share_orm(material)
	_check(material.ao_texture == different, "An update confined to the final mip was lost")
	var empty := PortableCompressedTexture2D.new()
	material.roughness_texture = PortableCompressedTexture2D.new()
	material.ao_texture = empty
	Importer.share_orm(material)
	_check(material.ao_texture == empty, "Empty buffers were treated as a certificate")
	material.roughness_texture = _texture(image)
	material.ao_texture = _texture(image)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	Importer.share_orm(material)
	_check(material.ao_texture != material.roughness_texture, "Translucent material was modified")

func _finish(view: View, source: StandardMaterial3D, shell: bool, family: String) -> void:
	var surface := ShaderMaterial.new()
	surface.shader = View.SHELL if shell else View.JOINT
	view._finish(surface, source)
	var regular := surface.shader
	view._surfaces.append(surface)
	view.thermal(ShaderMaterial.new())
	var hot := View.HOT_SHELL if shell else View.HOT_JOINT
	_check(surface.shader == hot, family + " thermal selection")
	view.thermal(null)
	_check(surface.shader == regular and surface.get_shader_parameter("finish") == source.roughness_texture and
		surface.get_shader_parameter("paint") == source.albedo_texture and surface.get_shader_parameter("detail") == source.normal_texture,
		family + " material after thermal")
	view._surfaces.clear()

func _initialize() -> void:
	_regeneration()
	var view := View.new()
	view._pool = self
	var opaque := 0
	var wings := 0
	for family: String in FAMILIES:
		var kind := AsterFaunaModels.FAMILIES.find(family)
		var parts := AsterFaunaModels.parts(kind)
		for name: StringName in parts:
			var mesh: Mesh = parts[name]
			var source := mesh.surface_get_material(0) as StandardMaterial3D
			if String(name).begins_with("Wing"):
				wings += 1
				_check(source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED, family + " wing")
				continue
			opaque += 1
			_check(source.ao_enabled and source.roughness_texture != null and source.ao_texture == source.roughness_texture,
				family + "/" + String(name) + " missing shared ORM, check the import")
		var outside := (parts[&"Body"] as Mesh).surface_get_material(0) as StandardMaterial3D
		var inside := AsterFaunaModels.inside_finish(kind)
		_check(inside.ao_texture == outside.roughness_texture, family + " inside shell")
		_finish(view, outside, true, family)
		_finish(view, inside, false, family)
	view.free()
	_check(wings > 0 and opaque >= FAMILIES.size() * 2, "Incomplete material coverage")
	print("FAUNA ORM families=", FAMILIES.size(), " opaque=", opaque, " wings=", wings, " failed=", failed)
	quit(1 if failed else 0)
