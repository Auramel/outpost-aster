extends CompositorEffect

# Diagnostic only. Copy the native, single-sample, reverse-Z surface after
# opaque shading, before transparent wings or postprocessing. Keep the CPU
# readback and pipeline creation outside the measured frame intervals.
const COPY := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D camera_depth;
layout(set = 0, binding = 1, std430) writeonly buffer Result { float values[]; };
void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = textureSize(camera_depth, 0);
	if (all(lessThan(p, size))) {
		values[p.x + p.y * size.x] = texelFetch(camera_depth, p, 0).r;
	}
}
"""

var size := Vector2i.ZERO
var captured := PackedFloat32Array()
var finished := false
var _once := false

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_OPAQUE
	access_resolved_depth = true

func _publish(bytes: PackedByteArray) -> void:
	captured = bytes.to_float32_array()
	finished = true

func _render_callback(_kind: int, data: RenderData) -> void:
	if _once:
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers or buffers.get_internal_size() != size or buffers.get_msaa_3d() != Viewport.MSAA_DISABLED:
		return
	_once = true
	var rd := RenderingServer.get_rendering_device()
	var shader := RDShaderSource.new()
	shader.source_compute = COPY
	var code := rd.shader_compile_spirv_from_source(shader)
	if not code.compile_error_compute.is_empty():
		push_error(code.compile_error_compute)
		return
	var program := rd.shader_create_from_spirv(code)
	var pipeline := rd.compute_pipeline_create(program)
	var sampler := rd.sampler_create(RDSamplerState.new())
	var depth := RDUniform.new()
	depth.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	depth.binding = 0
	depth.add_id(sampler)
	depth.add_id(buffers.get_depth_layer(0))
	var target := rd.storage_buffer_create(size.x * size.y * 4)
	var output := RDUniform.new()
	output.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	output.binding = 1
	output.add_id(target)
	var bindings := rd.uniform_set_create([depth, output], program, 0)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, bindings, 0)
	rd.compute_list_dispatch(list, (size.x + 7) / 8, (size.y + 7) / 8, 1)
	rd.compute_list_end()
	# One-shot snapshot. This is intentionally a synchronizing probe, never
	# installed in the player viewport outside this standalone fixture.
	var bytes := rd.buffer_get_data(target)
	rd.free_rid(bindings)
	rd.free_rid(target)
	rd.free_rid(sampler)
	rd.free_rid(pipeline)
	rd.free_rid(program)
	_publish.call_deferred(bytes)
