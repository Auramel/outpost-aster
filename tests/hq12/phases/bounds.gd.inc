
# One series of non-overlapping intervals. Timers never force GPU completion.
var _h12_running := false
var _h12_stamps := []
var _h12_gpu := []
var _h12_frames := []
var _h12_stream := []
var _h12_previous := -1
var _h12_rd: RenderingDevice
var _h12_serial := 0

func _h12_mark(event: int) -> void:
	var record: PackedInt64Array = assault._spacing.hq12_clock()
	_h12_stamps.append([event, record[0], record[1], record[2], record[3], Engine.get_physics_frames()])

func _h12_physics() -> void:
	_h12_mark(1)

func _physics_process(_dt: float) -> void:
	if _h12_running:
		_h12_mark(2)

func _h12_idle() -> void:
	_h12_mark(3)

func _process(_dt: float) -> void:
	if _h12_running:
		_h12_mark(4)

func _h12_before_draw() -> void:
	_h12_mark(5)
	if _h12_rd != null:
		_h12_rd.capture_timestamp("H12_start_" + str(_h12_serial))

func _h12_after_draw() -> void:
	_h12_mark(6)
	if _h12_rd != null:
		_h12_rd.capture_timestamp("H12_end_" + str(_h12_serial))
		var frame := _h12_rd.get_captured_timestamps_frame()
		if frame != _h12_previous:
			_h12_previous = frame
			var count := _h12_rd.get_captured_timestamps_count()
			_h12_stream.append([frame, count])
			for i in count:
				var label := _h12_rd.get_captured_timestamp_name(i)
				if label.begins_with("H12_"):
					_h12_gpu.append([frame, label, _h12_rd.get_captured_timestamp_gpu_time(i)])
	var viewport := get_viewport().get_viewport_rid()
	_h12_frames.append([RenderingServer.viewport_get_measured_render_time_cpu(viewport),
		RenderingServer.viewport_get_measured_render_time_gpu(viewport),
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS),
		Performance.get_monitor(Performance.TIME_PROCESS)])
	_h12_serial += 1

func _h12_start() -> void:
	process_priority = 2000000000
	process_physics_priority = 2000000000
	if RenderingServer.is_on_render_thread():
		_h12_rd = RenderingServer.get_rendering_device()
	get_tree().physics_frame.connect(_h12_physics)
	get_tree().process_frame.connect(_h12_idle)
	RenderingServer.frame_pre_draw.connect(_h12_before_draw)
	_h12_running = true
	_h12_mark(0)

func _h12_stop() -> void:
	_h12_running = false
	get_tree().physics_frame.disconnect(_h12_physics)
	get_tree().process_frame.disconnect(_h12_idle)
	RenderingServer.frame_pre_draw.disconnect(_h12_before_draw)
	var path := out + ".phases"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"stamps":_h12_stamps,"gpu":_h12_gpu,"stream":_h12_stream,
		"rd":_h12_rd != null, "frames":_h12_frames}))
	file.close()
	print("HQ12 CLOCKS ", _h12_stamps.size(), " draws=", _h12_serial)
