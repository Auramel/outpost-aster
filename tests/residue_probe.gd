extends RefCounted

# A single encounter, mesh stack and viewpoint. Diagnostic changes never
# enter the resource pack. Only compare with controls bracketing the trial.
var _material: ShaderMaterial
var _source: Shader
var _shaders := {}
var _full := false

func prepare(material: ShaderMaterial) -> void:
	_material = material
	_source = material.shader

func apply(label: String) -> void:
	if label == "mark_full":
		if _material.get_shader_parameter(&"eyepiece") != true:
			push_error("Expected active eyepiece before the control")
			return
		_material.set_shader_parameter(&"eyepiece",false)
		_full = true
		return
	if not _shaders.has(label):
		var code := _source.code
		match label:
			"mark_early":
				code = code.replace("discard;", "/* zero alpha */")
			"mark_flat":
				code = code.replace("float noise_at(vec2 p) {","float noise_at(vec2 p) { return 0.5; }\nfloat unused_noise(vec2 p) {")
			"mark_unlit":
				code = code.replace("render_mode cull_disabled", "render_mode unshaded, cull_disabled")
			"mark_depth":
				code = code.replace("void fragment() {", "uniform sampler2D solid : hint_depth_texture, repeat_disable, filter_nearest;\nvoid fragment() {\n if (FRAGCOORD.z + 0.000001 < textureLod(solid,SCREEN_UV,0.0).r) {discard;}")
			"mark_rim":
				code = code.replace("void fragment() {", "void fragment() {\n vec2 uv = abs(SCREEN_UV - vec2(0.5)); uv.x = uv.x * VIEWPORT_SIZE.x / VIEWPORT_SIZE.y - 0.17; if (dot(uv, uv) > 0.18) { discard; }")
			_:
				push_error("Unknown material: " + label)
				return
		if code == _source.code:
			push_error("No shader substitution for " + label)
		var shader := Shader.new()
		shader.code = code
		_shaders[label] = shader
	_material.shader = _shaders[label]

func restore() -> void:
	if _full:
		_material.set_shader_parameter(&"eyepiece",true)
		_full = false
		return
	_material.shader = _source
