class_name AsterGraphics
extends RefCounted

enum Quality { LOW, MEDIUM, HIGH, ULTRA }
const AUTO := -1
const TITLES := ["Низкое", "Среднее", "Высокое", "Ультра"]
const RENDER_SCALE := [.55, .72, .88, 1.0]
const SHADOW_DISTANCE := [0.0, 58.0, 90.0, 115.0]
const LOCAL_SHADOW_ATLAS := [512, 512, 1024, 2048]
const SUN_SHADOW_ATLAS := [512, 1024, 2048, 2048]
const LOD_THRESHOLD := [3.2, 2.0, 1.3, 1.0]
const GIB := 1073741824

static var _recommended := AUTO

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

static func apply_viewport(viewport: Viewport, quality: Quality) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var forward_plus := RenderingServer.get_current_rendering_method() == "forward_plus"
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if forward_plus and quality in [Quality.MEDIUM, Quality.HIGH] else Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = RENDER_SCALE[quality]
	viewport.msaa_3d = Viewport.MSAA_2X if quality == Quality.ULTRA else Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality in [Quality.MEDIUM, Quality.HIGH] else Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.mesh_lod_threshold = LOD_THRESHOLD[quality]
	viewport.positional_shadow_atlas_size = LOCAL_SHADOW_ATLAS[quality]
	# Low and medium only use local shadows for the player's flashlight.
	viewport.set_positional_shadow_atlas_quadrant_subdiv(0, Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_1 if quality < Quality.HIGH else Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_4)
	RenderingServer.directional_shadow_atlas_set_size(SUN_SHADOW_ATLAS[quality], true)
