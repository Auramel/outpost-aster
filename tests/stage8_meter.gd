extends Node
# Appended only to the isolated release driver. Leave presentation, profiler
# exports and all I/O outside the scene callback measurement.
var cpu_begin := 0
var physics_begin := 0
var physics_us := 0
var draw_begin := 0
var view_us := 0
var frames := PackedInt64Array()

var edges := PackedInt64Array()
var focused := true

# Both boundaries are sampled after the viewport's frame_post_draw.
# Menus, skipped rendering in field warmup and teardown can be any length.
func cpu_edge() -> void:
	edges.append(frames.size() / 3)
	focused = focused and get_window().has_focus()

func _ready() -> void:
	# The battle freezes the tree on its two boundary frames. Keep just
	# this observer running and leave the game's pause inheritance alone.
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100000
	process_physics_priority = 100000
	get_tree().physics_frame.connect(_tick_start)
	get_tree().process_frame.connect(_draw_start)

func _tick_start() -> void:
	physics_begin = Time.get_ticks_usec()
	if not cpu_begin:
		cpu_begin = physics_begin

func _physics_process(_delta: float) -> void:
	if physics_begin:
		physics_us += Time.get_ticks_usec() - physics_begin
		physics_begin = 0

func _draw_start() -> void:
	draw_begin = Time.get_ticks_usec()
	if not cpu_begin:
		cpu_begin = draw_begin

func _process(_delta: float) -> void:
	if cpu_begin and draw_begin and RenderingServer.render_loop_enabled:
		frames.append(Time.get_ticks_usec() - cpu_begin)
		frames.append(physics_us)
		frames.append(view_us)
	cpu_begin = 0
	physics_us = 0
	view_us = 0

func _exit_tree() -> void:
	if not edges.is_empty():
		print("CPU_RANGE ", JSON.stringify([edges, focused]))
	print("CPU_US ", JSON.stringify(frames))
