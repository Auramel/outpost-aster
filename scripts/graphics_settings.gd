class_name AsterGraphics
extends RefCounted

enum Quality { LOW, MEDIUM, HIGH, ULTRA }
enum Upscale { NATIVE, BILINEAR, FSR, FSR2, METALFX_SPATIAL, METALFX_TEMPORAL, NEAREST }
enum AA { OFF, FXAA, TAA, MSAA_2X, MSAA_4X, MSAA_8X, SMAA, TEMPORAL_UPSCALER }
const AUTO := -1
const TITLES := ["Низкое", "Среднее", "Высокое", "Ультра"]
const UPSCALE_TITLES := ["Выкл.", "Билинейный", "FSR 1.0", "FSR 2.2", "MetalFX Spatial", "MetalFX Temporal", "Ближайший пиксель"]
const AA_TITLES := ["Выкл.", "FXAA", "TAA", "MSAA 2×", "MSAA 4×", "MSAA 8×", "SMAA", "Сглаживание апскейлера"]
const SCALE := [55, 70, 100, 100]
const UPSCALE := [Upscale.BILINEAR, Upscale.FSR, Upscale.NATIVE, Upscale.NATIVE]
const ANTIALIASING := [AA.OFF, AA.FXAA, AA.SMAA, AA.MSAA_4X]
const SHADOW_DISTANCE := [0.0, 58.0, 90.0, 115.0]
const LOCAL_SHADOW_ATLAS := [512, 512, 1024, 4096]
const SUN_SHADOW_ATLAS := [512, 1024, 2048, 4096]
const SHADOW_FILTER := [RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
	RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_ULTRA]
const LOD_THRESHOLD := [3.2, 2.0, 1.3, 1.0]
const TEXTURE_BIAS := [0.70, 0.30, 0.0, 0.0]
const QUALITY_FIELDS := [&"texture", &"shadows", &"lighting", &"effects", &"particles", &"models"]
const GIB := 1073741824

static var _recommended := AUTO
static var _multisampling: Array[int] = []
static var _msaa_checked := false

static func recommended_quality() -> Quality:
	if _recommended == AUTO:
		_recommended = Quality.ULTRA if DisplayServer.get_name() == "headless" else recommend_for(
			RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_type(),
			OS.get_processor_count(), int(OS.get_memory_info().get("physical", 0)))
	return _recommended as Quality

static func recommend_for(adapter_name: String, adapter_type: int, threads: int, memory_bytes: int) -> Quality:
	var adapter := adapter_name.to_lower()
	var small_memory := memory_bytes > 0 and memory_bytes < 8 * GIB
	if small_memory or (threads > 0 and threads <= 4) or adapter_type == RenderingDevice.DEVICE_TYPE_CPU:
		return Quality.LOW
	if "geforce gt " in adapter or "intel(r) hd graphics" in adapter or "intel(r) uhd graphics" in adapter:
		return Quality.LOW
	if adapter.begins_with("apple m"):
		return Quality.HIGH if memory_bytes >= 14 * GIB else Quality.MEDIUM
	if adapter_type != RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
		return Quality.MEDIUM
	if memory_bytes >= 14 * GIB and threads >= 8 and ("geforce rtx" in adapter or "radeon rx 6" in adapter or "radeon rx 7" in adapter or "radeon rx 9" in adapter):
		return Quality.HIGH
	return Quality.MEDIUM

static func effective_quality(selection: int) -> Quality:
	return recommended_quality() if selection == AUTO else clampi(selection, Quality.LOW, Quality.ULTRA) as Quality

static func forward_plus() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"

static func temporal(upscale: int) -> bool:
	return upscale == Upscale.FSR2 or upscale == Upscale.METALFX_TEMPORAL

static func upscalers(scale: int) -> Array[int]:
	var modes: Array[int] = []
	if scale == 100:
		modes.append(Upscale.NATIVE)
	else:
		modes.append_array([Upscale.BILINEAR, Upscale.NEAREST])
	if not forward_plus():
		return modes
	var device := RenderingServer.get_rendering_device()
	if scale < 100:
		modes.append(Upscale.FSR)
	modes.append(Upscale.FSR2)
	if device == null or RenderingServer.get_current_rendering_driver_name() != "metal":
		return modes
	if scale < 100 and device.has_feature(RenderingDevice.SUPPORTS_METALFX_SPATIAL):
		modes.append(Upscale.METALFX_SPATIAL)
	if device.has_feature(RenderingDevice.SUPPORTS_METALFX_TEMPORAL):
		var ratio := scale / 100.0
		var lower := device.limit_get(RenderingDevice.LIMIT_METALFX_TEMPORAL_SCALER_MIN_SCALE) / 1000000.0
		var upper := device.limit_get(RenderingDevice.LIMIT_METALFX_TEMPORAL_SCALER_MAX_SCALE) / 1000000.0
		if ratio >= lower and ratio <= upper:
			modes.append(Upscale.METALFX_TEMPORAL)
	return modes

static func antialiasing(upscale: int) -> Array[int]:
	if temporal(upscale):
		return [AA.TEMPORAL_UPSCALER]
	var modes: Array[int] = [AA.OFF, AA.FXAA]
	if forward_plus():
		modes.append_array([AA.SMAA, AA.TAA])
	modes.append_array(_msaa_modes())
	return modes

static func _msaa_modes() -> Array[int]:
	if _msaa_checked:
		return _multisampling
	var device := RenderingServer.get_rendering_device()
	if device == null:
		var available: Array[int] = []
		if DisplayServer.get_name() != "headless":
			available.append_array([AA.MSAA_2X, AA.MSAA_4X])
		return available
	_msaa_checked = true
	# Check the actual multisample attachment formats on this GPU. RD may return
	# a texture with fewer samples than requested on devices with a lower limit.
	for samples in [RenderingDevice.TEXTURE_SAMPLES_2, RenderingDevice.TEXTURE_SAMPLES_4, RenderingDevice.TEXTURE_SAMPLES_8]:
		if _sample_attachment(device, samples, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT) \
			and _sample_attachment(device, samples, RenderingDevice.DATA_FORMAT_D32_SFLOAT, RenderingDevice.TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT):
			_multisampling.append(AA.MSAA_2X + samples - RenderingDevice.TEXTURE_SAMPLES_2)
	return _multisampling

static func _sample_attachment(device: RenderingDevice, samples: RenderingDevice.TextureSamples,
		format_type: RenderingDevice.DataFormat, usage: int) -> bool:
	var format := RDTextureFormat.new()
	format.format = format_type
	format.width = 8
	format.height = 8
	format.samples = samples
	format.usage_bits = usage
	var attachment := device.texture_create(format, RDTextureView.new())
	if not attachment.is_valid():
		return false
	var supported := device.texture_get_format(attachment).samples == samples
	device.free_rid(attachment)
	return supported

static func valid_overrides(raw: Variant) -> Dictionary:
	var result := {}
	if raw is not Dictionary:
		return result
	for key: StringName in QUALITY_FIELDS:
		if raw.get(key) is int:
			result[key] = clampi(raw[key], Quality.LOW, Quality.ULTRA)
	for key: StringName in [&"ao", &"reflections"]:
		if raw.get(key) is int:
			result[key] = clampi(raw[key], 0, Quality.ULTRA + (1 if key == &"ao" else 0))
	if raw.get(&"scale") is int:
		result[&"scale"] = clampi(snappedi(raw[&"scale"], 5), 50, 100)
	if raw.get(&"upscale") is int and raw[&"upscale"] in range(UPSCALE_TITLES.size()):
		result[&"upscale"] = raw[&"upscale"]
	if raw.get(&"aa") is int and raw[&"aa"] in range(AA.TEMPORAL_UPSCALER):
		result[&"aa"] = raw[&"aa"]
	return result

static func profile(selection: int, overrides: Dictionary = {}) -> Dictionary:
	var quality := effective_quality(selection)
	var values := {
		&"scale": SCALE[quality], &"upscale": UPSCALE[quality], &"aa": ANTIALIASING[quality],
		&"ao": [0, 0, 2, 4][quality], &"reflections": 0
	}
	for field: StringName in QUALITY_FIELDS:
		values[field] = quality
	values.merge(overrides, true)
	var modes := upscalers(values.scale)
	if values.upscale not in modes:
		values.upscale = modes[0]
	var aa_modes := antialiasing(values.upscale)
	if values.aa not in aa_modes:
		values.aa = AA.MSAA_2X if values.aa == AA.MSAA_4X and AA.MSAA_2X in aa_modes else aa_modes[0]
	return values

static func preset_caption(selection: int, custom: bool) -> String:
	if custom:
		return "Пользовательская"
	var name: String = TITLES[effective_quality(selection)]
	return "Авто (%s)" % name if selection == AUTO else name

static func apply_profile(viewport: Viewport, values: Dictionary) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var modes := [Viewport.SCALING_3D_MODE_BILINEAR, Viewport.SCALING_3D_MODE_BILINEAR,
		Viewport.SCALING_3D_MODE_FSR, Viewport.SCALING_3D_MODE_FSR2, Viewport.SCALING_3D_MODE_METALFX_SPATIAL,
		Viewport.SCALING_3D_MODE_METALFX_TEMPORAL, Viewport.SCALING_3D_MODE_NEAREST]
	viewport.scaling_3d_mode = modes[values.upscale]
	viewport.scaling_3d_scale = values.scale / 100.0
	viewport.msaa_3d = (values.aa - AA.MSAA_2X + Viewport.MSAA_2X) as Viewport.MSAA if values.aa in [AA.MSAA_2X, AA.MSAA_4X, AA.MSAA_8X] else Viewport.MSAA_DISABLED
	viewport.use_taa = values.aa == AA.TAA
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if values.aa == AA.FXAA else (
		Viewport.SCREEN_SPACE_AA_SMAA if values.aa == AA.SMAA else Viewport.SCREEN_SPACE_AA_DISABLED)
	# On Apple tile GPUs the opaque depth pass can duplicate the entire
	# swarm. Forward+ still needs it for screen-space effects. Re-evaluate
	# the actual options on each profile change, including custom presets.
	if forward_plus() and RenderingServer.get_current_rendering_driver_name() == "metal":
		var needs_depth := int(values.ao) > 0 or int(values.reflections) > 0 or int(values.aa) != AA.OFF
		ProjectSettings.set_setting("rendering/driver/depth_prepass/enable", needs_depth)
	viewport.mesh_lod_threshold = LOD_THRESHOLD[values.models]
	viewport.anisotropic_filtering_level = (values.texture + Viewport.ANISOTROPY_2X) as Viewport.AnisotropicFiltering
	viewport.texture_mipmap_bias = TEXTURE_BIAS[values.texture]
	viewport.positional_shadow_atlas_size = LOCAL_SHADOW_ATLAS[values.shadows]
	# Light budget for the flashlight and authored local light fixtures.
	viewport.set_positional_shadow_atlas_quadrant_subdiv(0, Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_1 if values.shadows < Quality.HIGH else Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_4)
	RenderingServer.directional_shadow_atlas_set_size(SUN_SHADOW_ATLAS[values.shadows], true)
	# Keep these calls after the depth change even at the same shadow
	# quality. In Forward+ 4.7.2 they invalidate cached depth-write state.
	RenderingServer.directional_soft_shadow_filter_set_quality(SHADOW_FILTER[values.shadows])
	RenderingServer.positional_soft_shadow_filter_set_quality(SHADOW_FILTER[values.shadows])
	RenderingServer.environment_glow_set_use_bicubic_upscale(values.lighting >= Quality.HIGH)
	if forward_plus():
		RenderingServer.environment_set_ssao_quality(maxi(0, values.ao - 1) as RenderingServer.EnvironmentSSAOQuality,
			values.ao < 4, .5, 2, 50.0, 300.0)
		RenderingServer.environment_set_ssr_half_size(values.reflections < 3)

static func size_text(size: Vector2i) -> String:
	return "%d×%d" % [size.x, size.y]

static func frame_info(window: Window) -> Dictionary:
	# The layout-scaled ViewportTexture can differ from the actual render target.
	var target := window.size
	var ratio := window.scaling_3d_scale
	var mode := window.scaling_3d_mode
	var upscale: int = Upscale.NATIVE if is_equal_approx(ratio, 1.0) and mode not in [Viewport.SCALING_3D_MODE_FSR2, Viewport.SCALING_3D_MODE_METALFX_TEMPORAL] else mode + 1
	var aa_name: int = AA.OFF
	if window.use_taa:
		aa_name = AA.TAA
	elif window.msaa_3d != Viewport.MSAA_DISABLED:
		aa_name = AA.MSAA_2X + window.msaa_3d - Viewport.MSAA_2X
	elif window.screen_space_aa != Viewport.SCREEN_SPACE_AA_DISABLED:
		aa_name = AA.FXAA if window.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA else AA.SMAA
	var info := {"viewport": target, "internal": Vector2i(Vector2(target) * ratio), "scale": roundi(ratio * 100),
		"upscale": upscale, "aa": AA.TEMPORAL_UPSCALER if temporal(upscale) else aa_name}
	return info

# Queries Metal/Vulkan frame sizes without copying the rendered image back to the CPU.
class BufferSample extends CompositorEffect:
	var last := {}
	var _render_signature := []

	func _render_callback(_kind: int, data: RenderData) -> void:
		var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
		if buffers == null:
			return
		var signature := [buffers.get_target_size(), buffers.get_internal_size(), buffers.get_scaling_3d_mode(),
			buffers.get_msaa_3d(), buffers.get_screen_space_aa(), buffers.get_use_taa()]
		if signature != _render_signature:
			_render_signature = signature
			call_deferred(&"_publish", signature)

	func _publish(signature: Array) -> void:
		var upscale: int = Upscale.NATIVE if signature[2] == 255 else signature[2] + 1
		var aa_kind := AA.OFF
		if AsterGraphics.temporal(upscale):
			aa_kind = AA.TEMPORAL_UPSCALER
		elif signature[5]:
			aa_kind = AA.TAA
		elif signature[3] != Viewport.MSAA_DISABLED:
			aa_kind = (AA.MSAA_2X + signature[3] - Viewport.MSAA_2X) as AA
		elif signature[4] != Viewport.SCREEN_SPACE_AA_DISABLED:
			aa_kind = AA.FXAA if signature[4] == Viewport.SCREEN_SPACE_AA_FXAA else AA.SMAA
		last = {"viewport": signature[0], "internal": signature[1], "upscale": upscale, "aa": aa_kind}

static func attach_sample(world: WorldEnvironment) -> BufferSample:
	if not forward_plus() or DisplayServer.get_name() == "headless":
		return null
	var sample := BufferSample.new()
	sample.effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	var compositor := Compositor.new()
	compositor.compositor_effects = [sample]
	world.compositor = compositor
	return sample
